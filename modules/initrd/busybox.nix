# Kernel + initrd for the LibreToy live shell, without the NixOS module system.
#
# Same output tree as ./systemd-live.nix and ./lean-systemd.nix:
#
#   $out/libretoy/boot/bzImage
#   $out/libretoy/boot/initrd
#   $out/libretoy/boot/kernel-params
#
# Why no NixOS: the live system needs no udev, no systemd and no stage 2. It
# mounts /dev, /proc and /sys, prints the marker and starts a shell on the VGA
# and on the serial console. `makeInitrd` copies the busybox closure and writes
# a reproducible, compressed archive; `init` comes from a prepended archive.
{ pkgs, extraTools ? [ ], profile ? "base", firmware ? null, shellPackage ? null, name ? "libretoy", readme ? "" }:
let
  inherit (pkgs) lib;

  marker = "LIBRETOY-LIVE-READY";

  # Dependency profiles are measured through the same initrd: the tools are
  # linked into `/tools` and put on PATH, but no production script is added.
  # This keeps "dependency available" separate from "script written".
  tools = pkgs.buildEnv {
    name = "libretoy-tools";
    paths = extraTools;
    pathsToLink = [ "/bin" "/sbin" "/share" "/libexec" "/etc" "/lib" ];
    ignoreCollisions = true;
  };

  hasTools = extraTools != [ ];
  # `/bin` carries the libretoy-* helpers written into the initrd tree.
  # `/kmod/bin` comes first: busybox's `modprobe` passes the compressed
  # `.ko.xz` bytes to the kernel's buffer-based `init_module`, which rejects
  # them with "invalid ELF header magic: != ELF". kmod's modprobe decompresses
  # in userspace (and `finit_module` lets CONFIG_MODULE_DECOMPRESS help).
  path = "/kmod/bin:/busybox/bin:/bin" + lib.optionalString hasTools ":/tools/bin:/tools/sbin";

  kernelParams = [
    # tty0 last => primary console: systemd status/kernel messages visible on VGA/SDL.
    # ttyS0 still receives kernel messages; our debug scripts also write to ttyS0 explicitly.
    # NOTE(debug): if serial needs live systemd/journal status too, add an optional
    # log mirror to /dev/ttyS0 later (tradeoff: duplicate output).
    "console=ttyS0,115200"
    "console=tty0"
    "loglevel=4"
    # Keyboard of Fujitsu Lifebooks, carried over from the NixOS stage 1.
    "i8042.nomux=1"
    "i8042.reset=1"
  ];

  # Static: no libc to carry, and the same binary works for every applet.
  busybox = pkgs.pkgsStatic.busybox;

  # The hardware profile decides which modules and firmware go into the
  # initrd. `base` is the keyboard baseline (D21); `iwlwifi` adds storage,
  # vfat and the Intel WLAN driver.
  # One kernel pin for all variants; see ./kernel.nix.
  kernelPin = import ./kernel.nix { inherit pkgs; };
  kernel = kernelPin.kernel;

  profiles = import ./profiles.nix { inherit pkgs firmware; };
  profileData = profiles.${profile} or (throw "unknown profile: ${profile}");

  modulesClosure =
    if profileData ? moduleTree
    then profileData.moduleTree
    else pkgs.makeModulesClosure {
      kernel = kernel.modules;
      # `null` would become the string "null"; the profile uses an empty
      # directory for "no firmware".
      firmware = profileData.firmware;
      rootModules = profileData.closure;
    };

  # Loaded by init at boot. WLAN stays late (C3d) and is loaded by hand.
  bootModules = lib.concatStringsSep " " profileData.bootLoad;

  debugSummary = import ./debug-summary.nix {
    inherit lib profile marker;
    variant = "busybox";
  };
  debugScript = pkgs.writeScript "libretoy-debug" ("#!/bin/sh\n" + debugSummary);
  tmuxDebugScript = pkgs.writeScript "libretoy-tmux-debug"
    ("#!/bin/sh\n" + import ./tmux-debug.nix { } + "\nlibretoy_tmux_debug\n");
  hardwareDebugScript = import ./hardware-debug.nix { inherit pkgs; };
  e2eProof = import ./e2e-proof.nix { inherit lib profile; };
  e2eScript = pkgs.writeScript "libretoy-e2e" ("#!/bin/sh\n" + e2eProof);
  udhcpcScript = pkgs.writeScript "udhcpc-default.script" ''
    #!/bin/sh
    case "$1" in
      bound|renew)
        /busybox/bin/ip addr flush dev "$interface" 2>/dev/null || true
        /busybox/bin/ip addr add "$ip/''${mask:-24}" dev "$interface" 2>/dev/null || true
        [ -n "$router" ] && /busybox/bin/ip route add default via "$router" dev "$interface" 2>/dev/null || true
        if [ -n "$dns" ]; then
          : > /etc/resolv.conf
          for ns in $dns; do echo "nameserver $ns" >> /etc/resolv.conf; done
        fi
        ;;
    esac
  '';

  # Non-blocking DHCP (see ./network-script.sh): one quick attempt at boot,
  # then a background retry. A missing server must not delay the shell prompt.
  networkScript = (import ./network-script.nix { inherit pkgs busybox; })
    .mkScript "/bin/libretoy-network";

  shellPkg = if shellPackage != null then shellPackage else import ./libretoy-shell.nix {
    inherit pkgs profile;
    attachViaPty = true;
  };

  useNetworkManager = profile != "base";

  dbusConf = pkgs.writeText "dbus-system.conf" ''
    <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
     "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
    <busconfig>
      <type>system</type>
      <user>root</user>
      <listen>unix:path=/run/dbus/system_bus_socket</listen>
      <auth>EXTERNAL</auth>
      <policy context="default">
        <allow user="*"/>
        <deny own="*"/>
        <deny send_type="method_call"/>
        <allow send_type="signal"/>
        <allow send_requested_reply="true" send_type="method_return"/>
        <allow send_requested_reply="true" send_type="error"/>
        <allow receive_type="method_call"/>
        <allow receive_type="method_return"/>
        <allow receive_type="error"/>
        <allow receive_type="signal"/>
        <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus"/>
        <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus.Introspectable"/>
        <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus.Properties"/>
        <allow send_destination="org.freedesktop.DBus" send_interface="org.freedesktop.DBus.ObjectManager"/>
      </policy>
      <policy user="root">
        <allow own="*"/>
        <allow send_type="method_call"/>
      </policy>
      <includedir>/etc/dbus-1/system.d</includedir>
      <!-- Where dbus looks for D-Bus-activatable services (wpa_supplicant). -->
      <servicedir>/usr/share/dbus-1/system-services</servicedir>
    </busconfig>
  '';

  nmConf = pkgs.writeText "NetworkManager.conf" ''
    [main]
    dns=default
    rc-manager=file
    plugins=keyfile

    [logging]
    level=INFO

    [device]
    # Manage every udev-initialized device (loopback is never managed by NM).
    managed=1
    wifi.backend=wpa_supplicant
  '';

  nmSupport = import ./nm-support.nix { inherit pkgs; };

  # Everything that is not a store path: `init` and the applet links. Built as
  # an uncompressed cpio because that is what `makeInitrd` prepends.
  tree = pkgs.runCommand "libretoy-initrd-tree" {
    nativeBuildInputs = [ pkgs.cpio ];
  } ''
    mkdir -p root/bin root/etc/udhcpc
    for applet in sh mount mkdir setsid sleep ip udhcpc hostname; do
      ln -s /busybox/bin/$applet root/bin/$applet
    done

    # Identity of this initrd: matches the GRUB entry name.
    printf '%s\n' '${name}' > root/etc/hostname
    printf '%s\n' ${lib.escapeShellArg readme} > root/README

    cp ${udhcpcScript} root/etc/udhcpc/default.script
    chmod 0755 root/etc/udhcpc/default.script
    cp ${debugScript} root/bin/libretoy-debug
    chmod 0755 root/bin/libretoy-debug
    cp ${tmuxDebugScript} root/bin/libretoy-tmux-debug
    chmod 0755 root/bin/libretoy-tmux-debug
    cp ${hardwareDebugScript}/bin/libretoy-hardware-debug root/bin/libretoy-hardware-debug
    chmod 0755 root/bin/libretoy-hardware-debug
    cp ${e2eScript} root/bin/libretoy-e2e
    chmod 0755 root/bin/libretoy-e2e
    cp ${networkScript} root/bin/libretoy-network
    chmod 0755 root/bin/libretoy-network
    cp ${shellPkg} root/bin/libretoy-shell
    chmod 0755 root/bin/libretoy-shell

    # dbus-daemon/NM need passwd/group in minimal initrd.
    printf '%s\n' 'root:x:0:0:root:/root:/bin/sh' 'messagebus:x:18:18:messagebus:/run/dbus:/bin/false' 'nobody:x:65534:65534:nobody:/var/empty:/bin/false' > root/etc/passwd
    printf '%s\n' 'root:x:0:' 'messagebus:x:18:' 'nobody:x:65534:' > root/etc/group


    ${lib.optionalString useNetworkManager ''
    mkdir -p root/etc/dbus-1/system.d root/etc/NetworkManager/conf.d root/etc/NetworkManager/system-connections root/run/dbus root/var/lib/NetworkManager root/var/run root/etc/udev
    # systemdMinimal links /lib/systemd/systemd-udevd -> ../../bin/udevadm;
    # /tools/lib is on the buildEnv paths, /tools/lib/systemd is not on PATH.
    ln -s /tools/lib/systemd/systemd-udevd root/bin/systemd-udevd
    cp ${dbusConf} root/etc/dbus-1/system.conf
    cp ${pkgs.networkmanager}/share/dbus-1/system.d/org.freedesktop.NetworkManager.conf root/etc/dbus-1/system.d/
    cp ${nmConf} root/etc/NetworkManager/NetworkManager.conf
    # NM dlopens its device plugins from the compiled-in PKGLIBDIR; that dir is
    # not in the closure of `bin/NetworkManager`, so without it the WLAN device
    # stays "unmanaged" and nmcli reports "plugin missing".
    mkdir -p "root${nmSupport.pluginDir}"
    cp -a ${nmSupport.plugins}/. "root${nmSupport.pluginDir}/"
    # glibc's built-in locale path; NM/tmux warn "setlocale: No such file"
    # otherwise (LOCALE_ARCHIVE is only set later by the shell).
    mkdir -p root/usr/lib/locale
    cp ${pkgs.glibcLocalesUtf8}/lib/locale/locale-archive root/usr/lib/locale/locale-archive
    # D-Bus activation for wpa_supplicant (NM wifi.backend=wpa_supplicant).
    # Missing file -> "couldn't initialize supplicant interface" / unavailable.
    mkdir -p root/usr/share/dbus-1/system-services root/etc/dbus-1/system.d
    cp ${pkgs.wpa_supplicant}/share/dbus-1/system-services/fi.w1.wpa_supplicant1.service root/usr/share/dbus-1/system-services/
    cp ${pkgs.wpa_supplicant}/share/dbus-1/system.d/dbus-wpa_supplicant.conf root/etc/dbus-1/system.d/
    printf '0123456789abcdef0123456789abcdef\n' > root/etc/machine-id
    ''}

    cat > root/init <<'EOF'
    #!/busybox/bin/sh
    export PATH=${path}

    log() {
      echo "$*" > /dev/ttyS0 2>/dev/null || true
      echo "$*" > /dev/tty1 2>/dev/null || true
    }
    fatal() {
      log "FATAL: $*"
      /bin/sleep 5 2>/dev/null || sleep 5 2>/dev/null || true
      exit 1
    }

    /bin/mount -t devtmpfs devtmpfs /dev || fatal "mount /dev failed"
    /bin/mkdir -p /dev/pts /tmp /run || fatal "mkdir /dev/pts /tmp /run failed"
    if /bin/mount -t devpts devpts /dev/pts 2>/run/mount-devpts.err; then
      :
    else
      rc=$?
      log "WARN: mount devpts /dev/pts failed (rc=$rc) -- tmux/PTY may be broken"
      log "WARN: mount-devpts: $({ /bin/cat /run/mount-devpts.err 2>/dev/null || true; } | /busybox/bin/tr '\n' ' ' | /busybox/bin/sed 's/ *$//')"
    fi
    /bin/mount -t proc proc /proc || fatal "mount /proc failed"
    /bin/mount -t sysfs sysfs /sys || fatal "mount /sys failed"
    if /bin/mount -t tmpfs tmpfs /tmp 2>/run/mount-tmp.err; then
      :
    else
      rc=$?
      log "WARN: mount tmpfs /tmp failed (rc=$rc) -- continuing with rootfs /tmp"
      log "WARN: mount-tmpfs: $({ /bin/cat /run/mount-tmp.err 2>/dev/null || true; } | /busybox/bin/tr '\n' ' ' | /busybox/bin/sed 's/ *$//')"
      /bin/mkdir -p /tmp || fatal "mkdir /tmp failed after tmpfs mount failure"
    fi
    log "libretoy-trace: after-mount tmp=$(test -d /tmp && echo yes || echo no) run=$(test -d /run && echo yes || echo no) tmpfs=$( { /bin/grep -q ' /tmp tmpfs ' /proc/mounts 2>/dev/null && echo yes; } || echo no)"

    # Set the hostname from the build-time entry name (also in /etc/hostname).
    /bin/hostname '${name}' 2>/dev/null || true

    # Profile modules: keyboard baseline plus profile storage/vfat/ethernet.
    # modprobe resolves dependencies from /lib/modules; a missing module must
    # not kill init.
    for module in ${bootModules}; do
      /kmod/bin/modprobe "$module" 2>/dev/null || true
    done

    log "libretoy-net: start ifaces=$(ls /sys/class/net 2>/dev/null | tr '\n' ' ')"
    /bin/ip link set lo up 2>/dev/null || true
    ${if useNetworkManager then ''
    # NetworkManager + dbus (T1-T4). Replaces udhcpc.
    mkdir -p /run/dbus /run/NetworkManager /run/udev /var/lib/NetworkManager /var/run
    if [ ! -s /etc/machine-id ]; then echo 0123456789abcdef0123456789abcdef > /etc/machine-id; fi
    echo "libretoy-net: start-udev" > /dev/ttyS0 2>/dev/null || true
    /tools/lib/systemd/systemd-udevd --daemon --resolve-names=never >/dev/ttyS0 2>&1 || true
    /tools/bin/udevadm trigger --action=add >/dev/ttyS0 2>&1 || true
    /tools/bin/udevadm settle --timeout=10 >/dev/ttyS0 2>&1 || true
    log "libretoy-net: udev-ready"
    log "libretoy-net: start-dbus"
    dbus-daemon --config-file=/etc/dbus-1/system.conf --nofork --nopidfile --address=unix:path=/run/dbus/system_bus_socket >> /dev/ttyS0 2>&1 &
    _dbus_wait=1
    while [ "$_dbus_wait" -le 20 ]; do
      [ -S /run/dbus/system_bus_socket ] && break
      /bin/sleep 1
      _dbus_wait=$((_dbus_wait + 1))
    done
    log "libretoy-net: dbus-ready=$_dbus_wait socket=$([ -S /run/dbus/system_bus_socket ] && echo yes || echo no)"
    NetworkManager --no-daemon --log-level=INFO >/dev/ttyS0 2>&1 &
    _nm_wait=1
    while [ "$_nm_wait" -le 10 ]; do
      if nmcli -t -f RUNNING general 2>/dev/null | grep -qx running; then
        log "libretoy-net: nm-running wait=$_nm_wait"
        break
      fi
      /bin/sleep 1
      _nm_wait=$((_nm_wait + 1))
    done
    # Bring up every non-loopback device. With udev running, NM manages them all
    # (managed=1 in NetworkManager.conf); loopback stays outside NM.
    # udhcpc remains only a last-resort fallback if NM does not obtain an address.
    for i in /sys/class/net/*; do
      n="''${i##*/}"; [ "$n" = "lo" ] && continue
      /bin/ip link set "$n" up 2>/dev/null || true
      nmcli device set "$n" managed yes >/dev/null 2>&1 || true
      nmcli device connect "$n" >/dev/null 2>&1 || true
    done
    _ip_wait=1
    while [ "$_ip_wait" -le 5 ]; do
      if /bin/ip -4 -o addr show scope global 2>/dev/null | grep -q 'inet '; then break; fi
      /bin/sleep 1
      _ip_wait=$((_ip_wait + 1))
    done
    # Last-resort fallback: udhcpc if NM did not obtain an address
    if ! /bin/ip -4 -o addr show scope global 2>/dev/null | grep -q 'inet '; then
      for i in /sys/class/net/*; do
        n="''${i##*/}"; [ "$n" = "lo" ] && continue
        _st=$(nmcli -t -f DEVICE,STATE device status 2>/dev/null | grep "^$n:" | head -1 || true)
        log "libretoy-net: dhcp-fallback iface=$n state=$_st"
        /bin/udhcpc -i "$n" -n -q -t 3 -T 1 -s /etc/udhcpc/default.script >>/run/libretoy-net.log 2>&1 && break || true
      done
    fi
    _ip_wait=1
    while [ "$_ip_wait" -le 5 ]; do
      if /bin/ip -4 -o addr show scope global 2>/dev/null | grep -q 'inet '; then
        _ipinfo="$(/bin/ip -4 -o addr show scope global 2>/dev/null | tr '\n' ' ')"
        _dnsinfo="$(grep nameserver /etc/resolv.conf 2>/dev/null | tr '\n' ' ')"
        log "libretoy-net: ok ip=$_ipinfo dns=$_dnsinfo"
        break
      fi
      /bin/sleep 1
      _ip_wait=$((_ip_wait + 1))
    done
    if [ "$_ip_wait" -gt 5 ]; then
      log "libretoy-net: giving-up ifaces=$(ls /sys/class/net 2>/dev/null | tr '\n' ' ') ip=$(/bin/ip -4 -o addr show scope global 2>/dev/null | tr '\n' ' ')"
      /bin/libretoy-network --nm-hint >/run/libretoy-nm-hint.log 2>&1 || true
      /bin/libretoy-network --retry >/dev/null 2>&1 &
    fi
    _ns="$(awk '/^nameserver/{print $2; exit}' /etc/resolv.conf 2>/dev/null)"
    if [ -n "$_ns" ]; then
      if ! /busybox/bin/ping -c 1 -W 2 "$_ns" >/dev/null 2>&1; then
        log "WARN: nameserver $_ns not pingable"
      fi
    else
      log "WARN: no nameserver in /etc/resolv.conf"
    fi
    '' else ''
    # DHCP must not block the boot: one quick attempt, then a background retry
    # (real hardware may have no server or no cable yet). The script is
    # re-runnable by hand; tty1 explains how when no lease is obtained.
    /bin/libretoy-network --boot >/run/libretoy-network.out 2>&1 || true
    ''}

    /bin/mkdir -p /tmp /run || fatal "mkdir /tmp /run failed (late)"
    log "libretoy-trace: before-debug tmp=$(test -d /tmp && echo yes || echo no) run=$(test -d /run && echo yes || echo no)"
    # Debug summary before prompt (serial + tty).
    /bin/libretoy-debug > /dev/ttyS0 2>&1 || true
    /bin/libretoy-debug > /dev/tty1 2>&1 || true

    # One marker per console: the check reads ttyS0, a human reads tty1.
    for console in /dev/tty1 /dev/ttyS0 /dev/console; do
      echo ${marker} > "$console" 2>/dev/null || true
    done

    # Optional tmux debug mode (off by default; no-op unless fw_cfg/cmdline enables it).
    # Creates detached session early so tty1 can attach without polling/race.
    /bin/libretoy-shell --tmux-setup >/run/tmux-setup.log 2>&1 || true
    if [ -s /run/tmux-setup.log ]; then
      while IFS= read -r _l; do log "$_l"; done < /run/tmux-setup.log
    fi

    # A shell per console. The serial one stays in the background so a headless
    # machine is usable even when nobody is at the screen. Without a VT there is
    # no tty1, and init must not die: fall back to the kernel console.
    # -c: make the TTY the controlling terminal (job control / interactive input).
    # Serial stays plain shell even in tmux mode (run-tool/e2e protocol); tty1 attaches.
    setsid -c /bin/libretoy-shell </dev/ttyS0 >/dev/ttyS0 2>&1 &
    if [ -c /dev/tty1 ]; then
      exec setsid -c /bin/libretoy-shell </dev/tty1 >/dev/tty1 2>&1
    else
      exec setsid -c /bin/libretoy-shell </dev/console >/dev/console 2>&1
    fi
    EOF
    chmod 0755 root/init

    (cd root && find . -print0 | sort -z \
      | cpio --quiet -o -H newc -R +0:+0 --reproducible --null) > $out
  '';

  initrd = pkgs.makeInitrd {
    name = "libretoy-initrd-busybox";
    compressor = "zstd";
    contents = [
      { object = busybox; symlink = "/busybox"; }
      { object = "${modulesClosure}/lib"; symlink = "/lib"; }
      { object = pkgs.kmod; symlink = "/kmod"; }
    ] ++ lib.optional hasTools { object = tools; symlink = "/tools"; };
    prepend = [ tree ];
  };

  params = lib.concatStringsSep " " kernelParams;
in
(pkgs.runCommand "libretoy-live-busybox" { } ''
  mkdir -p $out/libretoy/boot

  cp ${kernel}/bzImage $out/libretoy/boot/bzImage
  cp ${initrd}/initrd                     $out/libretoy/boot/initrd

  printf '%s\n' ${lib.escapeShellArg params} > $out/libretoy/boot/kernel-params
'') // {
  kernelParams = params;
}

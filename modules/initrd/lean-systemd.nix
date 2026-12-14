# Kernel + initrd with systemd as PID 1, without the NixOS module system.
#
# Contract (same as `./busybox.nix` and `./systemd-live.nix`):
#
#   $out/libretoy/boot/bzImage
#   $out/libretoy/boot/initrd
#   $out/libretoy/boot/kernel-params
#
# Difference to `./systemd-live.nix`: that one evaluates the NixOS stage-1
# modules; this one ships the `systemdMinimal` binary and writes the few units
# by hand. It is the second, independent implementation to compare against.
{ pkgs, extraTools ? [ ], profile ? "base", firmware ? null, shellPackage ? null, name ? "libretoy", readme ? "" }:
let
  inherit (pkgs) lib;

  profiles = import ./profiles.nix { inherit pkgs firmware; };
  profileData = profiles.${profile} or (throw "unknown profile: ${profile}");

  marker = "LIBRETOY-LIVE-READY";

  # Optional tools for measurement/debug payloads (same shape as busybox/systemd).
  tools = pkgs.buildEnv {
    name = "libretoy-tools";
    paths = extraTools;
    pathsToLink = [ "/bin" "/sbin" "/share" "/libexec" "/etc" "/lib" ];
    ignoreCollisions = true;
  };

  hasTools = extraTools != [ ];
  # `systemdMinimal` is the package actually shipped as `/systemd`; the plain
  # `systemd` path was a dangling PATH entry (it is not in the initrd store).
  # `/kmod/bin` first: busybox's modprobe cannot decompress `.ko.xz` (kernel:
  # "invalid ELF header magic: != ELF"), kmod's modprobe can.
  path = "/kmod/bin:/busybox/bin:/bin:${pkgs.systemdMinimal}/bin" + lib.optionalString hasTools ":/tools/bin:/tools/sbin";

  kernelParams = [
    # tty0 last => primary console: systemd status/kernel messages visible on VGA/SDL.
    # ttyS0 still receives kernel messages; our debug scripts also write to ttyS0 explicitly.
    # NOTE(debug): if serial needs live systemd/journal status too, add an optional
    # journal/log mirror to /dev/ttyS0 later (tradeoff: duplicate output).
    "console=ttyS0,115200"
    "console=tty0"
    "systemd.unit=libretoy.target"
    "loglevel=4"
    # Keyboard of Fujitsu Lifebooks, same as the other variants.
    "i8042.nomux=1"
    "i8042.reset=1"
  ];

  # The hardware profile decides modules and firmware, exactly as in the other
  # two implementations.
  kernelPin = import ./kernel.nix { inherit pkgs; };
  kernel = kernelPin.kernel;

  modulesClosure =
    if profileData ? moduleTree
    then profileData.moduleTree
    else pkgs.makeModulesClosure {
      kernel = kernel.modules;
      firmware = profileData.firmware;
      rootModules = profileData.closure;
    };

  # Loaded by the modules unit at boot. WLAN stays late (C3d).
  bootModules = lib.concatStringsSep " " profileData.bootLoad;

  debugSummary = import ./debug-summary.nix {
    inherit lib profile marker;
    variant = "lean-systemd";
  };
  debugScript = pkgs.writeScript "libretoy-debug" ("#!/bin/sh\n" + debugSummary);
  tmuxDebugScript = pkgs.writeScript "libretoy-tmux-debug"
    ("#!/bin/sh\n" + import ./tmux-debug.nix { } + "\nlibretoy_tmux_debug\n");
  hardwareDebugScript = import ./hardware-debug.nix { inherit pkgs; };
  e2eProof = import ./e2e-proof.nix { inherit lib profile; };
  e2eScript = pkgs.writeScript "libretoy-e2e" ("#!/bin/sh\n" + e2eProof);

  # Non-blocking DHCP (see ./network-script.sh): one quick attempt at boot,
  # then a background retry. A missing server must not delay the prompt.
  networkScript = (import ./network-script.nix { inherit pkgs; busybox = pkgs.pkgsStatic.busybox; })
    .mkScript "/bin/libretoy-network";
  udhcpcScript = pkgs.writeScript "udhcpc-default.script" ''
    #!/bin/sh
    case "$1" in
      bound|renew)
        /busybox/bin/ip addr flush dev "$interface" 2>/dev/null || true
        /busybox/bin/ip addr add "$ip/''${mask:-24}" dev "$interface" 2>/dev/null || true
        [ -n "$router" ] && /busybox/bin/ip route add default via "$router" dev "$interface" 2>/dev/null || true
        ;;
    esac
  '';

  shellPkg = if shellPackage != null then shellPackage else import ./libretoy-shell.nix { inherit pkgs profile; };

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
    wifi.backend=wpa_supplicant
  '';

  nmSupport = import ./nm-support.nix { inherit pkgs; };

  # Everything that is not a store path. `/init` is a symlink to the systemd
  # binary; the units are plain files because there is no NixOS generator.
  tree = pkgs.runCommand "libretoy-initrd-lean-systemd-tree" {
    nativeBuildInputs = [ pkgs.cpio ];
  } ''
    mkdir -p root/bin root/etc/systemd/system root/etc/udhcpc root/tmp root/var/tmp

    ln -s /systemd/lib/systemd/systemd root/init
    ln -s /busybox/bin/sh root/bin/sh
    ln -s /busybox/bin/hostname root/bin/hostname

    # Identity of this initrd: matches the GRUB entry name. systemd applies
    # /etc/hostname early, so no extra unit is needed.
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


    # systemd wants a machine-id; a fixed one keeps the image reproducible.
    echo 0123456789abcdef0123456789abcdef > root/etc/machine-id

    ${lib.optionalString useNetworkManager ''
    mkdir -p root/etc/dbus-1/system.d root/etc/NetworkManager/conf.d root/etc/NetworkManager/system-connections root/var/lib/NetworkManager root/var/run
    cp ${dbusConf} root/etc/dbus-1/system.conf
    cp ${pkgs.networkmanager}/share/dbus-1/system.d/org.freedesktop.NetworkManager.conf root/etc/dbus-1/system.d/
    cp ${nmConf} root/etc/NetworkManager/NetworkManager.conf
    # NM dlopens its device plugins from its compiled-in PKGLIBDIR, which is not
    # in the closure of `bin/NetworkManager`; without it the WLAN device stays
    # "unmanaged" (`nmcli`: "plugin missing").
    mkdir -p "root${nmSupport.pluginDir}"
    cp -a ${nmSupport.plugins}/. "root${nmSupport.pluginDir}/"
    # glibc's built-in locale path (setlocale warnings from NM/tmux).
    mkdir -p root/usr/lib/locale
    cp ${pkgs.glibcLocalesUtf8}/lib/locale/locale-archive root/usr/lib/locale/locale-archive
    # D-Bus activation for wpa_supplicant (NM wifi.backend=wpa_supplicant).
    # Missing file -> "couldn't initialize supplicant interface" / unavailable.
    mkdir -p root/usr/share/dbus-1/system-services root/etc/dbus-1/system.d
    cp ${pkgs.wpa_supplicant}/share/dbus-1/system-services/fi.w1.wpa_supplicant1.service root/usr/share/dbus-1/system-services/
    cp ${pkgs.wpa_supplicant}/share/dbus-1/system.d/dbus-wpa_supplicant.conf root/etc/dbus-1/system.d/
    ''}

    # `systemd.unit=` on the kernel command line already selects the target;
    # the symlink keeps the image bootable without that parameter.
    ln -s /etc/systemd/system/libretoy.target root/etc/systemd/system/default.target

    cat > root/etc/systemd/system/libretoy.target <<'EOF'
[Unit]
Description=LibreToy live target
DefaultDependencies=no
Wants=libretoy-modules.service ${if useNetworkManager then "systemd-udevd.service systemd-udev-trigger.service dbus.service wpa_supplicant.service NetworkManager.service libretoy-nm-wait.service" else "libretoy-network.service"} libretoy-debug.service libretoy-tmux.service libretoy-serial.service libretoy-tty1.service
After=libretoy-modules.service ${if useNetworkManager then "systemd-udevd.service systemd-udev-trigger.service dbus.service wpa_supplicant.service NetworkManager.service libretoy-nm-wait.service" else "libretoy-network.service"} libretoy-debug.service libretoy-tmux.service
AllowIsolate=yes
EOF

    cat > root/etc/systemd/system/libretoy-modules.service <<'EOF'
[Unit]
Description=Load LibreToy profile modules
DefaultDependencies=no
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c 'for m in ${bootModules}; do /kmod/bin/modprobe "$m" 2>/dev/null || true; done'
EOF

    ${if useNetworkManager then ''
    cat > root/etc/systemd/system/systemd-udevd.service <<'EOF'
[Unit]
Description=Rule-based Manager for Device Events and Files
DefaultDependencies=no
After=libretoy-modules.service
Before=dbus.service NetworkManager.service
[Service]
Type=simple
ExecStartPre=/busybox/bin/mkdir -p /run/udev
ExecStart=${pkgs.systemd}/lib/systemd/systemd-udevd
Restart=on-failure
EOF

    cat > root/etc/systemd/system/systemd-udev-trigger.service <<'EOF'
[Unit]
Description=Coldplug All udev Devices
DefaultDependencies=no
After=systemd-udevd.service
Before=NetworkManager.service
Wants=systemd-udevd.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=${pkgs.systemd}/bin/udevadm trigger --action=add
ExecStart=${pkgs.systemd}/bin/udevadm settle --timeout=10
EOF

    cat > root/etc/systemd/system/dbus.service <<'EOF'
[Unit]
Description=D-Bus System Message Bus
DefaultDependencies=no
After=libretoy-modules.service systemd-udevd.service
Before=NetworkManager.service
[Service]
Type=simple
ExecStartPre=/busybox/bin/mkdir -p /run/dbus
ExecStart=/tools/bin/dbus-daemon --nofork --nopidfile --address=unix:path=/run/dbus/system_bus_socket --config-file=/etc/dbus-1/system.conf
Restart=on-failure
EOF

    cat > root/etc/systemd/system/wpa_supplicant.service <<EOF
[Unit]
Description=WPA supplicant (D-Bus)
DefaultDependencies=no
After=dbus.service
Wants=dbus.service
Before=NetworkManager.service
[Service]
# Type=dbus would add an implicit Requires/After on dbus.socket, which this
# initrd does not have (only a hand-written dbus.service). Keep it simple:
# the process stays in the foreground, dbus activates it via the .service
# file when NM asks for fi.w1.wpa_supplicant1.
Type=simple
ExecStart=${pkgs.wpa_supplicant}/sbin/wpa_supplicant -u
Restart=on-failure
EOF

    cat > root/etc/systemd/system/NetworkManager.service <<'EOF'
[Unit]
Description=NetworkManager
DefaultDependencies=no
After=dbus.service libretoy-modules.service wpa_supplicant.service
Wants=dbus.service wpa_supplicant.service
Before=libretoy-nm-wait.service
[Service]
Type=simple
# NM execs wpa_supplicant (not linked) and needs kmod/ip on PATH.
Environment=PATH=${nmSupport.path}
ExecStart=/tools/bin/NetworkManager --no-daemon --log-level=INFO
Restart=on-failure
EOF

    cat > root/etc/systemd/system/libretoy-nm-wait.service <<'EOF'
[Unit]
Description=Wait for NetworkManager connectivity
DefaultDependencies=no
After=NetworkManager.service dbus.service
Before=libretoy-debug.service libretoy-serial.service
[Service]
Type=oneshot
RemainAfterExit=yes
Environment=PATH=${path}
ExecStart=/bin/sh -c 'for i in $(/busybox/bin/seq 1 10); do /tools/bin/nmcli -t -f RUNNING general 2>/dev/null | /busybox/bin/grep -qx running && break; /busybox/bin/sleep 1; done; for i in $(/busybox/bin/seq 1 5); do /busybox/bin/ip -4 -o addr show scope global 2>/dev/null | /busybox/bin/grep -q inet && break; /busybox/bin/sleep 1; done; if ! /busybox/bin/ip -4 -o addr show scope global 2>/dev/null | /busybox/bin/grep -q inet; then /bin/libretoy-network --nm-hint; fi; echo "libretoy-net: nm=$(/tools/bin/nmcli -t -f RUNNING general 2>/dev/null) ip=$(/busybox/bin/ip -4 -o addr show scope global 2>/dev/null | /busybox/bin/tr "\n" " ") dns=$(/busybox/bin/grep nameserver /etc/resolv.conf 2>/dev/null | /busybox/bin/tr "\n" " ")" > /dev/ttyS0 2>&1 || true'
EOF
    '' else ''
    # The DHCP work lives in /bin/libretoy-network (plain shell, --boot = one
    # quick attempt + background retry); the unit only wires it before the
    # debug summary so a normal lease is visible on the debug screen.
    cat > root/etc/systemd/system/libretoy-network.service <<'EOF'
[Unit]
Description=LibreToy minimal DHCP (quick attempt, background retry)
DefaultDependencies=no
After=libretoy-modules.service
Before=libretoy-debug.service libretoy-serial.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/libretoy-network --boot
TimeoutStartSec=120
EOF
    ''}

    cat > root/etc/systemd/system/libretoy-tmux.service <<'EOF'
[Unit]
Description=LibreToy tmux debug session setup (optional)
DefaultDependencies=no
After=libretoy-modules.service
Before=libretoy-serial.service libretoy-tty1.service
[Service]
Type=oneshot
RemainAfterExit=yes
Environment=PATH=${path}
ExecStart=/bin/sh -c '/bin/libretoy-shell --tmux-setup >/run/libretoy-tmux-setup.log 2>&1 || true; [ -s /run/libretoy-tmux-setup.log ] && /busybox/bin/cat /run/libretoy-tmux-setup.log >/dev/ttyS0 2>&1 || true; [ -s /run/libretoy-tmux-setup.log ] && /busybox/bin/cat /run/libretoy-tmux-setup.log >/dev/tty1 2>&1 || true; true'
EOF

    cat > root/etc/systemd/system/libretoy-debug.service <<'EOF'
[Unit]
Description=LibreToy debug summary
DefaultDependencies=no
After=libretoy-modules.service ${if useNetworkManager then "dbus.service NetworkManager.service libretoy-nm-wait.service" else "libretoy-network.service"}
Before=libretoy-serial.service libretoy-tty1.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c '/bin/libretoy-debug > /dev/ttyS0 2>&1 || true; /bin/libretoy-debug > /dev/tty1 2>&1 || true'
EOF

    cat > root/etc/systemd/system/libretoy-serial.service <<'EOF'
[Unit]
Description=LibreToy serial shell
DefaultDependencies=no
After=libretoy-modules.service libretoy-debug.service libretoy-tmux.service
[Service]
Type=simple
ExecStart=/bin/sh -c 'echo ${marker}; exec /bin/libretoy-shell'
StandardInput=tty-force
StandardOutput=tty
StandardError=tty
TTYPath=/dev/ttyS0
TTYReset=yes
TTYVHangup=yes
Restart=no
Environment=TERM=dumb
Environment=PATH=${path}
Environment=TERMINFO_DIRS=/ncurses/share/terminfo
Environment=SYSTEMD_PAGER=cat
Environment=PAGER=cat
EOF

    cat > root/etc/systemd/system/libretoy-tty1.service <<'EOF'
[Unit]
Description=LibreToy VGA shell
DefaultDependencies=no
After=libretoy-modules.service libretoy-debug.service libretoy-tmux.service
[Service]
Type=simple
ExecStart=/bin/libretoy-shell
StandardInput=tty-force
StandardOutput=tty
StandardError=tty
TTYPath=/dev/tty1
TTYReset=yes
TTYVHangup=yes
TTYVTDisallocate=yes
Restart=no
Environment=TERM=linux
Environment=PATH=${path}
Environment=TERMINFO_DIRS=/ncurses/share/terminfo
Environment=SYSTEMD_PAGER=cat
Environment=PAGER=cat
EOF

    (cd root && find . -print0 | sort -z \
      | cpio --quiet -o -H newc -R +0:+0 --reproducible --null) > $out
  '';

  initrd = pkgs.makeInitrd {
    name = "libretoy-initrd-lean-systemd";
    compressor = "zstd";
    contents = [
      { object = pkgs.systemdMinimal; symlink = "/systemd"; }
      { object = pkgs.pkgsStatic.busybox; symlink = "/busybox"; }
      { object = pkgs.kmod; symlink = "/kmod"; }
      # Terminfo database: systemd tools/pagers need TERM entries.
      { object = pkgs.ncurses; symlink = "/ncurses"; }
      { object = "${modulesClosure}/lib"; symlink = "/lib"; }
    ] ++ lib.optional hasTools { object = tools; symlink = "/tools"; };
    prepend = [ tree ];
  };

  params = lib.concatStringsSep " " kernelParams;
in
(pkgs.runCommand "libretoy-live-lean-systemd" { } ''
  mkdir -p $out/libretoy/boot

  cp ${kernel}/bzImage $out/libretoy/boot/bzImage
  cp ${initrd}/initrd                   $out/libretoy/boot/initrd

  printf '%s\n' ${lib.escapeShellArg params} > $out/libretoy/boot/kernel-params
'') // {
  kernelParams = params;
}

# Kernel + initrd for the systemd live shell.
#
# Contract (same as `./busybox.nix`):
#
#   $out/libretoy/boot/bzImage
#   $out/libretoy/boot/initrd
#   $out/libretoy/boot/kernel-params   (one line, space separated, `-append` ready)
#
# The derivation also exposes `kernelParams` as a string, so the image module
# can render the GRUB entry without reading the file back (no IFD).
#
# This is deliberately the smallest systemd stage 1 that boots to a shell:
# no repartitioning, no network, no stage 2. Those are separate feature slices.
{ pkgs, extraTools ? [ ], profile ? "base", firmware ? null, shellPackage ? null, name ? "libretoy", readme ? "" }:
let
  lib = pkgs.lib;

  profiles = import ./profiles.nix { inherit pkgs firmware; };
  profileData = profiles.${profile} or (throw "unknown profile: ${profile}");
  nmSupport = import ./nm-support.nix { inherit pkgs; };
  useNetworkManager = profile != "base";

  # One kernel pin for all variants; see ./kernel.nix.
  kernelPin = import ./kernel.nix { inherit pkgs; };

  debugSummary = import ./debug-summary.nix {
    inherit lib profile;
    variant = "nixos-systemd";
    marker = "LIBRETOY-LIVE-READY";
  };

  debugScript = pkgs.writeShellScript "libretoy-debug" debugSummary;
  hardwareDebugScript = import ./hardware-debug.nix { inherit pkgs; };
  e2eProof = import ./e2e-proof.nix { inherit lib profile; };
  e2eScript = pkgs.writeShellScript "libretoy-e2e" e2eProof;
  udhcpcScript = pkgs.writeShellScript "udhcpc-default.script" ''
    case "$1" in
      bound|renew)
        ${pkgs.iproute2}/bin/ip addr flush dev "$interface" 2>/dev/null || true
        ${pkgs.iproute2}/bin/ip addr add "$ip/''${mask:-24}" dev "$interface" 2>/dev/null || true
        [ -n "$router" ] && ${pkgs.iproute2}/bin/ip route add default via "$router" dev "$interface" 2>/dev/null || true
        ;;
    esac
  '';
  # Non-blocking DHCP (plain shell, see ./network-script.sh): one quick attempt
  # at boot plus a background retry. `base` uses it directly; the
  # NetworkManager profiles use it for the readable `--nm-hint` on tty1 and as
  # a manual DHCP fallback, so it is present in every variant.
  networkScript = (import ./network-script.nix { inherit pkgs; busybox = pkgs.busybox; })
    .mkScript "/etc/libretoy-network";
  debugRunScript = pkgs.writeShellScript "libretoy-debug-run" ''
    # Network runs in the background; if there is no address yet (or it was
    # never attempted), start the retry without blocking the debug summary.
    if ! ${pkgs.iproute2}/bin/ip -4 -o addr show scope global | grep -q .; then
      ${if useNetworkManager then "${pkgs.busybox}/bin/busybox true" else "/etc/libretoy-network --retry"} >/dev/null 2>&1 &
    fi
    /etc/libretoy-debug > /dev/ttyS0 2>&1 || true
    /etc/libretoy-debug > /dev/tty1 2>&1 || true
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

  shellPkg = if shellPackage != null then shellPackage else import ./libretoy-shell.nix { inherit pkgs profile; fallbackShell = "${pkgs.bash}/bin/bash"; };

  nixos = import (pkgs.path + "/nixos/lib/eval-config.nix") {
    system = pkgs.stdenv.hostPlatform.system;
    modules = [
      ./systemd-live/stage1.nix
      { _module.args.libretoyShellPackage = shellPkg; }
      {
        nixpkgs.pkgs = pkgs;
        system.stateVersion = "24.05";
        # `ncurses` ships the terminfo database; `${pkgs.systemd}/bin` in the
        # shell PATH provides systemctl/journalctl inside the initrd store.
        boot.initrd.systemd.initrdBin = extraTools ++ [ pkgs.busybox pkgs.iproute2 pkgs.kmod pkgs.ncurses hardwareDebugScript ]
          ++ lib.optionals useNetworkManager [ pkgs.dbus pkgs.wpa_supplicant ];

        # Manual dbus (avoid makeDBusConf missing NM policy; keep control like B).
        boot.initrd.systemd.users.messagebus = lib.mkIf useNetworkManager { };
        boot.initrd.systemd.groups.messagebus = lib.mkIf useNetworkManager { };

        # Same kernel as every other variant: the image ships one bzImage
        # (from the first variant), so the initrd's modules must match it.
        boot.kernelPackages = kernelPin.packages;

        # The profile decides modules and firmware; stage1.nix keeps only the
        # systemd-specific parts.
        boot.initrd.availableKernelModules = profileData.closure;
        boot.initrd.kernelModules = profileData.bootLoad;
        hardware.firmware =
          lib.optional (profileData.hasFirmware && !(profileData ? moduleTree)) profileData.firmware;
        # Firmware source may already be compressed (e.g. `*-zstd`). Recompressing
        # with compressFirmwareZstd would produce double extensions like
        # `.zst.zst`, which the kernel cannot find. `none` keeps files as-is.
        hardware.firmwareCompression = "none";

        # Identity of this initrd: matches the GRUB entry name. NixOS already
        # writes /etc/hostname from `networking.hostName` (default "nixos");
        # setting the file again would concatenate both lines, so set the
        # option instead of the file.
        networking.hostName = name;
        boot.initrd.systemd.contents = {
          "/README".text = readme;
          "/etc/libretoy-debug".source = debugScript;
          "/etc/libretoy-debug-run".source = debugRunScript;
          "/etc/libretoy-e2e".source = e2eScript;
          # Present in every variant: `--nm-hint`/manual DHCP fallback for the
          # NetworkManager profiles, the only network path for `base`.
          "/etc/libretoy-network".source = networkScript;
          "/etc/udhcpc/default.script".source = udhcpcScript;
        } // lib.optionalAttrs (profile != "base") {
          # tmux/manual-debug needs a UTF-8 locale archive inside the initrd.
          "/etc/locale/locale-archive".source = "${pkgs.glibcLocalesUtf8}/lib/locale/locale-archive";

          # `initrdBin` only puts binaries in stage 1; tmux also needs the
          # ncurses terminfo database (lean: /ncurses, busybox: /tools).
          "/ncurses".source = pkgs.ncurses;
        } // (if useNetworkManager then {
          "/etc/dbus-1/system.conf".source = dbusConf;
          "/etc/dbus-1/system.d/org.freedesktop.NetworkManager.conf".source = "${pkgs.networkmanager}/share/dbus-1/system.d/org.freedesktop.NetworkManager.conf";
          "/etc/NetworkManager/NetworkManager.conf".source = nmConf;
          "/etc/NetworkManager/conf.d/.keep".text = "";
          "/etc/NetworkManager/system-connections/.keep".text = "";
          "/var/lib/NetworkManager/.keep".text = "";
          "/etc/libretoy-nm-wait".source = pkgs.writeShellScript "libretoy-nm-wait" ''
            for i in $(${pkgs.busybox}/bin/busybox seq 1 10); do
              ${pkgs.networkmanager}/bin/nmcli -t -f RUNNING general 2>/dev/null | ${pkgs.busybox}/bin/busybox grep -qx running && break
              ${pkgs.busybox}/bin/busybox sleep 1
            done
            for i in $(${pkgs.busybox}/bin/busybox seq 1 5); do
              ${pkgs.iproute2}/bin/ip -4 -o addr show scope global 2>/dev/null | ${pkgs.busybox}/bin/busybox grep -q inet && break
              ${pkgs.busybox}/bin/busybox sleep 1
            done
            if ! ${pkgs.iproute2}/bin/ip -4 -o addr show scope global 2>/dev/null | ${pkgs.busybox}/bin/busybox grep -q inet; then
              /etc/libretoy-network --nm-hint || true
            fi
            echo "libretoy-net: nm=$(${pkgs.networkmanager}/bin/nmcli -t -f RUNNING general 2>/dev/null) ip=$(${pkgs.iproute2}/bin/ip -4 -o addr show scope global 2>/dev/null | ${pkgs.busybox}/bin/busybox tr '\n' ' ') dns=$(${pkgs.busybox}/bin/busybox grep nameserver /etc/resolv.conf 2>/dev/null | ${pkgs.busybox}/bin/busybox tr '\n' ' ')" > /dev/ttyS0 2>&1 || true
          '';
        } else {
          # DHCP comes from /etc/libretoy-network (installed in every variant).
        }) // lib.optionalAttrs (profileData ? moduleTree) {
          # Profiles with a `moduleTree` (iwlwifi, full-hw) bypass NixOS' shrunk
          # module closure: modules and firmware come from profiles.nix (the
          # shrinker would drop the runtime-requested iwlwifi blobs too).
          # `mkForce` wins over the stage-1 definition of `/lib`.
          "/lib".source = lib.mkForce "${profileData.moduleTree}/lib";
        };

        # NM Wi-Fi plugin + glibc locale at the exact paths NM/glibc expect.
        # Delivered as a prepend cpio (no store-path-shaped Nix attr name).
        # `initrdBin` copies only bin/sbin/lib; lspci resolves pci.ids under
        # the original pciutils store path. Add the database explicitly for
        # non-base profiles (base deliberately has no PCI database).
        boot.initrd.systemd.storePaths = lib.optionals (profile != "base") [
          "${pkgs.pciutils}/share/pci.ids"
        ];

        boot.initrd.prepend = lib.optionals useNetworkManager [ "${nmSupport.prepend}" ];

        boot.initrd.systemd.services.libretoy-network = lib.mkIf (!useNetworkManager) {
          description = "LibreToy minimal DHCP (QEMU/common ethernet)";
          wantedBy = [ "initrd.target" "libretoy.target" ];
          before = [ "libretoy-debug.service" "libretoy-ttyS0.service" "libretoy-tty1.service" ];
          after = [ "systemd-modules-load.service" ];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "/etc/libretoy-network --boot";
            TimeoutStartSec = "120";
          };
        };

        boot.initrd.systemd.services.dbus = lib.mkIf useNetworkManager {
          description = "D-Bus System Message Bus";
          wantedBy = [ "initrd.target" "libretoy.target" ];
          before = [ "NetworkManager.service" ];
          after = [ "systemd-modules-load.service" ];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "simple";
            ExecStartPre = "${pkgs.busybox}/bin/busybox mkdir -p /run/dbus";
            ExecStart = "${pkgs.dbus}/bin/dbus-daemon --config-file=/etc/dbus-1/system.conf --nofork --nopidfile --address=unix:path=/run/dbus/system_bus_socket";
            Restart = "on-failure";
          };
        };

        # D-Bus-activatable wpa_supplicant for NM (wifi.backend=wpa_supplicant).
        # NM asks dbus for fi.w1.wpa_supplicant1; without this, wifi stays
        # "unavailable" ("couldn't initialize supplicant interface").
        boot.initrd.systemd.services.wpa_supplicant = lib.mkIf useNetworkManager {
          description = "WPA supplicant (D-Bus)";
          wantedBy = [ "initrd.target" "libretoy.target" ];
          before = [ "NetworkManager.service" ];
          after = [ "dbus.service" ];
          wants = [ "dbus.service" ];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            # Type=dbus adds an implicit Requires/After on dbus.socket. Keep
            # this initrd self-contained: only dbus.service exists here, and
            # D-Bus activation goes through the .service file in servicedir.
            Type = "simple";
            ExecStart = "${pkgs.wpa_supplicant}/sbin/wpa_supplicant -u";
            Restart = "on-failure";
          };
        };

        boot.initrd.systemd.services.NetworkManager = lib.mkIf useNetworkManager {
          description = "NetworkManager";
          wantedBy = [ "initrd.target" "libretoy.target" ];
          before = [ "libretoy-debug.service" "libretoy-ttyS0.service" "libretoy-tty1.service" ];
          after = [ "dbus.service" "systemd-modules-load.service" "wpa_supplicant.service" ];
          wants = [ "dbus.service" "wpa_supplicant.service" ];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "simple";
            # NM execs wpa_supplicant from PATH (no link reference), so the
            # unit needs an explicit PATH; why the plugin dir is separate: see
            # ./nm-support.nix.
            Environment = "PATH=${nmSupport.path}";
            ExecStart = "${pkgs.networkmanager}/bin/NetworkManager --no-daemon --log-level=INFO";
            Restart = "on-failure";
          };
        };

        boot.initrd.systemd.services.libretoy-nm-wait = lib.mkIf useNetworkManager {
          description = "Wait for NetworkManager connectivity";
          wantedBy = [ "initrd.target" "libretoy.target" ];
          before = [ "libretoy-debug.service" "libretoy-ttyS0.service" "libretoy-tty1.service" ];
          after = [ "NetworkManager.service" ];
          requires = [ "NetworkManager.service" ];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # Use /etc path (in initrd contents) so script is guaranteed present in stage1.
            ExecStart = "/etc/libretoy-nm-wait";
          };
        };

        boot.initrd.systemd.services.libretoy-tmux = {
          description = "LibreToy tmux debug session setup (optional)";
          wantedBy = [ "initrd.target" "libretoy.target" ];
          before = [ "libretoy-debug.service" "libretoy-ttyS0.service" "libretoy-tty1.service" ];
          after = [ "systemd-modules-load.service" ];
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pkgs.bash}/bin/bash -c 'export PATH=/run/current-system/sw/bin:${pkgs.systemd}/bin:${pkgs.coreutils}/bin:${pkgs.util-linux}/bin:${pkgs.iproute2}/bin:/bin:/sbin:$PATH; ${shellPkg} --tmux-setup >/run/libretoy-tmux-setup.log 2>&1 || true; if [ -s /run/libretoy-tmux-setup.log ]; then ${pkgs.coreutils}/bin/cat /run/libretoy-tmux-setup.log >/dev/ttyS0 2>&1 || true; ${pkgs.coreutils}/bin/cat /run/libretoy-tmux-setup.log >/dev/tty1 2>&1 || true; fi; true'";
          };
        };

        boot.initrd.systemd.services.libretoy-debug = {
          description = "LibreToy debug summary";
          wantedBy = [ "initrd.target" ];
          requiredBy = [ "libretoy-ttyS0.service" "libretoy-tty1.service" ];
          before = [ "libretoy-ttyS0.service" "libretoy-tty1.service" ];
          after = [ "systemd-modules-load.service" "libretoy-tmux.service" ]
            ++ (if useNetworkManager then [ "NetworkManager.service" "libretoy-nm-wait.service" ] else [ "libretoy-network.service" ]);
          unitConfig.DefaultDependencies = false;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # Use /etc path (in initrd contents) so script is guaranteed present in stage1.
            ExecStart = "/etc/libretoy-debug-run";
          };
        };

        # Make shell services wait for debug summary and tmux setup.
        boot.initrd.systemd.services.libretoy-ttyS0.after = [ "libretoy-debug.service" "libretoy-tmux.service" ];
        boot.initrd.systemd.services.libretoy-tty1.after = [ "libretoy-debug.service" "libretoy-tmux.service" ];
      }
    ];
  };

  kernelParams = lib.concatStringsSep " " nixos.config.boot.kernelParams;
in
(pkgs.runCommand "libretoy-live-systemd" { } ''
  mkdir -p $out/libretoy/boot

  cp ${nixos.config.system.build.kernel}/bzImage       $out/libretoy/boot/bzImage
  cp ${nixos.config.system.build.initialRamdisk}/initrd $out/libretoy/boot/initrd

  printf '%s\n' ${lib.escapeShellArg kernelParams} > $out/libretoy/boot/kernel-params
'') // {
  inherit kernelParams;
}

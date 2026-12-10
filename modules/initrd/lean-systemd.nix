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
{ pkgs, extraTools ? [ ], profile ? "base", firmware ? null }:
let
  inherit (pkgs) lib;

  profiles = import ./profiles.nix { inherit pkgs firmware; };
  profileData = profiles.${profile} or (throw "unknown profile: ${profile}");

  marker = "LIBRETOY-LIVE-READY";

  # Optional tools for measurement/debug payloads (same shape as busybox/systemd).
  tools = pkgs.buildEnv {
    name = "libretoy-tools";
    paths = extraTools;
    pathsToLink = [ "/bin" "/sbin" ];
    ignoreCollisions = true;
  };

  hasTools = extraTools != [ ];
  path = "/busybox/bin:/kmod/bin" + lib.optionalString hasTools ":/tools/bin:/tools/sbin";

  kernelParams = [
    "console=tty0"
    "console=ttyS0,115200"
    "systemd.unit=libretoy.target"
    "loglevel=4"
    # Keyboard of Fujitsu Lifebooks, same as the other variants.
    "i8042.nomux=1"
    "i8042.reset=1"
  ];

  # The hardware profile decides modules and firmware, exactly as in the other
  # two implementations.
  modulesClosure =
    if profileData.allModules or false
    then profileData.moduleTree
    else pkgs.makeModulesClosure {
      kernel = pkgs.linuxPackages.kernel.modules;
      firmware = profileData.firmware;
      rootModules = profileData.closure;
    };

  # Loaded by the modules unit at boot. WLAN stays late (C3d).
  bootModules = lib.concatStringsSep " " profileData.bootLoad;

  # Everything that is not a store path. `/init` is a symlink to the systemd
  # binary; the units are plain files because there is no NixOS generator.
  tree = pkgs.runCommand "libretoy-initrd-lean-systemd-tree" {
    nativeBuildInputs = [ pkgs.cpio ];
  } ''
    mkdir -p root/bin root/etc/systemd/system

    ln -s /systemd/lib/systemd/systemd root/init
    ln -s /busybox/bin/sh root/bin/sh

    # systemd wants a machine-id; a fixed one keeps the image reproducible.
    echo 0123456789abcdef0123456789abcdef > root/etc/machine-id

    # `systemd.unit=` on the kernel command line already selects the target;
    # the symlink keeps the image bootable without that parameter.
    ln -s /etc/systemd/system/libretoy.target root/etc/systemd/system/default.target

    cat > root/etc/systemd/system/libretoy.target <<'EOF'
[Unit]
Description=LibreToy live target
DefaultDependencies=no
Wants=libretoy-modules.service libretoy-serial.service libretoy-tty1.service
After=libretoy-modules.service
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

    cat > root/etc/systemd/system/libretoy-serial.service <<'EOF'
[Unit]
Description=LibreToy serial shell
DefaultDependencies=no
After=libretoy-modules.service
[Service]
Type=simple
ExecStart=/bin/sh -c 'echo ${marker}; exec /bin/sh -i'
StandardInput=tty-force
StandardOutput=tty
StandardError=tty
TTYPath=/dev/ttyS0
TTYReset=yes
TTYVHangup=yes
Restart=no
Environment=TERM=dumb
Environment=PATH=${path}
EOF

    cat > root/etc/systemd/system/libretoy-tty1.service <<'EOF'
[Unit]
Description=LibreToy VGA shell
DefaultDependencies=no
After=libretoy-modules.service
[Service]
Type=simple
ExecStart=/bin/sh -c 'exec /bin/sh -i'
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
      { object = "${modulesClosure}/lib"; symlink = "/lib"; }
    ] ++ lib.optional hasTools { object = tools; symlink = "/tools"; };
    prepend = [ tree ];
  };

  params = lib.concatStringsSep " " kernelParams;
in
(pkgs.runCommand "libretoy-live-lean-systemd" { } ''
  mkdir -p $out/libretoy/boot

  cp ${pkgs.linuxPackages.kernel}/bzImage $out/libretoy/boot/bzImage
  cp ${initrd}/initrd                   $out/libretoy/boot/initrd

  printf '%s\n' ${lib.escapeShellArg params} > $out/libretoy/boot/kernel-params
'') // {
  kernelParams = params;
}

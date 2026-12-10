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
{ pkgs, extraTools ? [ ], profile ? "base", firmware ? null }:
let
  inherit (pkgs) lib;

  marker = "LIBRETOY-LIVE-READY";

  # Dependency profiles are measured through the same initrd: the tools are
  # linked into `/tools` and put on PATH, but no production script is added.
  # This keeps "dependency available" separate from "script written".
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
  profiles = import ./profiles.nix { inherit pkgs firmware; };
  profileData = profiles.${profile} or (throw "unknown profile: ${profile}");

  modulesClosure =
    if profileData.allModules or false
    then profileData.moduleTree
    else pkgs.makeModulesClosure {
      kernel = pkgs.linuxPackages.kernel.modules;
      # `null` would become the string "null"; the profile uses an empty
      # directory for "no firmware".
      firmware = profileData.firmware;
      rootModules = profileData.closure;
    };

  # Loaded by init at boot. WLAN stays late (C3d) and is loaded by hand.
  bootModules = lib.concatStringsSep " " profileData.bootLoad;

  # Everything that is not a store path: `init` and the applet links. Built as
  # an uncompressed cpio because that is what `makeInitrd` prepends.
  tree = pkgs.runCommand "libretoy-initrd-tree" {
    nativeBuildInputs = [ pkgs.cpio ];
  } ''
    mkdir -p root/bin
    for applet in sh mount setsid sleep; do
      ln -s /busybox/bin/$applet root/bin/$applet
    done

    cat > root/init <<'EOF'
    #!/busybox/bin/sh
    export PATH=${path}

    /bin/mount -t devtmpfs devtmpfs /dev
    /bin/mount -t proc proc /proc
    /bin/mount -t sysfs sysfs /sys

    # Profile modules: keyboard baseline plus the profile's storage/vfat.
    # modprobe resolves dependencies from /lib/modules; a missing module must
    # not kill init.
    for module in ${bootModules}; do
      /kmod/bin/modprobe "$module" 2>/dev/null || true
    done

    # One marker per console: the check reads ttyS0, a human reads tty1.
    for console in /dev/tty1 /dev/ttyS0 /dev/console; do
      echo ${marker} > "$console" 2>/dev/null || true
    done

    # Diagnose dump (serial-first). Goal: make tty/shell/input failures visible
    # without relying on interactive shell. Uses busybox applets directly.
    (
      echo "LIBRETOY-DEBUG-BEGIN variant=lean-busybox-base"
      echo "==uname=="; /busybox/bin/busybox uname -a 2>&1 || true
      echo "==cmdline=="; /busybox/bin/busybox cat /proc/cmdline 2>&1 || true
      echo "==consoles=="; /busybox/bin/busybox cat /proc/consoles 2>&1 || true
      echo "==tty=="; /busybox/bin/busybox ls -l /dev/tty* /dev/console /dev/null 2>&1 || true
      echo "==lsmod=="; /busybox/bin/busybox lsmod 2>&1 || true
      echo "==dmesg=="; /busybox/bin/busybox dmesg 2>&1 || true
      echo "LIBRETOY-DEBUG-END variant=lean-busybox-base"
    ) > /dev/ttyS0 2>&1 || true

    # A shell per console. The serial one stays in the background so a headless
    # machine is usable even when nobody is at the screen. Without a VT there is
    # no tty1, and init must not die: fall back to the kernel console.
    # -c: make the TTY the controlling terminal (job control / interactive input).
    setsid -c sh -i </dev/ttyS0 >/dev/ttyS0 2>&1 &
    if [ -c /dev/tty1 ]; then
      exec setsid -c sh -i </dev/tty1 >/dev/tty1 2>&1
    else
      exec setsid -c sh -i </dev/console >/dev/console 2>&1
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

  cp ${pkgs.linuxPackages.kernel}/bzImage $out/libretoy/boot/bzImage
  cp ${initrd}/initrd                   $out/libretoy/boot/initrd

  printf '%s\n' ${lib.escapeShellArg params} > $out/libretoy/boot/kernel-params
'') // {
  # Rendered into the GRUB entry by the image module. A string, like the other
  # variants: the image interpolates it as is.
  kernelParams = params;
}

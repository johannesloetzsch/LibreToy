# Hardware profiles shared by every initrd implementation.
#
# `base` is the keyboard baseline (D21) plus the storage and ethernet stack a
# real machine needs to see disks, USB sticks and NICs. `iwlwifi` adds the
# Intel WLAN driver. `full-hw` adds all loadable modules plus the firmware they
# reference (debug/comparison profile, not the deliverable).
#
# Firmware: default comes from nixpkgs (pure/reproducible) so `nix flake check`
# works without --impure. A specific firmware package can be passed in for
# tests or pinning.
# TODO(firmware): pin an explicit firmware source/revision for bit-stable size
# and content (nixpkgs linux-firmware is uncompressed here; see
# .tmp/artifacts.md 2026-12-05).
{ pkgs, firmware ? null }:
let
  firmware' = if firmware == null then pkgs.linux-firmware else firmware;

  # One kernel pin for all variants; see ./kernel.nix.
  kernelPin = import ./kernel.nix { inherit pkgs; };
  kernel = kernelPin.kernel;

  keyboard = [
    "xhci-pci" "ehci-pci" "ohci-pci"       # USB host controllers
    "usbhid" "hid" "hid-generic"           # external USB keyboard
    "i8042" "atkbd" "serio" "libps2"       # built-in ThinkPad/Fujitsu keyboard
  ];
  # USB/NVMe/SATA disks must be visible without udev rules: the same set is
  # used to partition and mount real hardware. The partition-table parsers
  # (msdos, gpt/efi) are built into this kernel -- there are no
  # `block/partitions` modules -- so no extra module is needed for the kernel to
  # recognize USB-stick partitions.
  #
  # This is the *minimal* set used by `base`. `iwlwifi` will later add an
  # extended set (`storage_extended`: more filesystems such as btrfs/zfs and
  # newer ext variants) that `base` does not need.
  storage = [ "nvme" "nvme-core" "ahci" "sd_mod" "usb-storage" "uas" "scsi_mod" ];  # base-minimal; future storage_extended (btrfs/zfs/ext-N) = iwlwifi only
  vfat = [ "fat" "vfat" "nls_cp437" "nls_iso8859_1" ];  # base-minimal
  # Read support for the usual removable-media filesystems (the `base`/minimal
  # set; the future `storage_extended` for `iwlwifi` may add btrfs/zfs/etc.).
  filesystems = [ "ext4" "ext2" "exfat" "isofs" "udf" "nls_utf8" ];  # base-minimal; future storage_extended may add btrfs/zfs/etc. for iwlwifi
  ethernet = [
    "af_packet"
    "e1000" "e1000e" "igb" "igc" "tg3" "forcedeth"   # common on-board NICs
    "r8169" "8139cp" "8139too"                        # Realtek (Acer/SL510)
    "virtio_net" "virtio_pci"                         # QEMU
  ];
  # `iwlmld` (MLD, Wi-Fi 7) exists only from kernel 6.13 on; listing it while
  # pinned to 6.12 makes the module closure fail (modprobe: Module iwlmld not
  # found). Re-add it in the same change as the kernel decision
  # (`kernel-pin-6-12` in .tmp/batch/.../STATE.md).
  wlan = [ "iwlwifi" "iwlmvm" "iwldvm" ];

  # iwlwifi builds some firmware file names at runtime; `modinfo` only lists
  # the newest API. The Acer N19Q7 (QuZ-a0-hr-b0) asks for the -77 file while
  # this kernel advertises -100, which the current linux-firmware does not
  # ship yet. Carry the whole QuZ-a0-hr-b0 family explicitly.
  #
  # Guard inside the derivation: the copy loop below uses a glob, so a
  # missing/renamed upstream file would silently produce an empty
  # `$out/lib/firmware` and only fail later in the guest (fw=0). The explicit
  # `test -f` turns that into a loud build failure with the missing name.
  # `-f` follows the symlink that linux-firmware ships at the top level.
  # The guard pins the runtime-requested `-77` name; revisit it when the
  # kernel or the linux-firmware input changes (documented trade-off while the
  # hardware bring-up is the priority).
  iwlwifiQuzFirmware = pkgs.runCommand "libretoy-iwlwifi-quz-firmware" { } ''
    # Fail loudly if the runtime-requested blob disappears from linux-firmware.
    # The glob below would otherwise copy nothing and leave a silently empty overlay.
    test -f "${firmware'}/lib/firmware/iwlwifi-QuZ-a0-hr-b0-77.ucode" || {
      echo "missing iwlwifi-QuZ-a0-hr-b0-77.ucode in ${firmware'}" >&2
      exit 1
    }
    mkdir -p $out/lib/firmware
    for src in ${firmware'}/lib/firmware/iwlwifi-QuZ-a0-hr-b0-*; do
      [ -e "$src" ] || continue
      cp -L "$src" "$out/lib/firmware/"
    done
  '';

  # cfg80211 asks for `regulatory.db`/`regulatory.db.p7s` at runtime; `modinfo`
  # never lists them, so the modinfo-driven copy below misses them. Without the
  # file the kernel logs
  #   "platform regulatory.0: Direct firmware load for regulatory.db failed with
  #    error -2"
  # and no regulatory domain is applied (affects scan/usable channels).
  # nixpkgs' wireless-regdb ships both zstd-compressed; the kernel firmware
  # loader may lack zstd, so decompress at build time.
  regulatoryFirmware = pkgs.runCommand "libretoy-regulatory-firmware" {
    nativeBuildInputs = [ pkgs.zstd ];
  } ''
    mkdir -p $out/lib/firmware
    for f in regulatory.db regulatory.db.p7s; do
      if [ -f "${pkgs.wireless-regdb}/lib/firmware/$f" ]; then
        cp -L "${pkgs.wireless-regdb}/lib/firmware/$f" "$out/lib/firmware/$f"
      elif [ -f "${pkgs.wireless-regdb}/lib/firmware/$f.zst" ]; then
        zstd -d -c "${pkgs.wireless-regdb}/lib/firmware/$f.zst" > "$out/lib/firmware/$f"
      else
        echo "missing $f in ${pkgs.wireless-regdb}" >&2
        exit 1
      fi
    done
    test -s $out/lib/firmware/regulatory.db
  '';

  # `full-hw`: all loadable modules plus the firmware those modules request.
  # Copying all of linux-firmware (~832 MiB) made the initrd too large to
  # unpack in a small guest; `modinfo -F firmware` keeps only what a driver
  # can ask for. The busybox and lean-systemd initrds symlink `/lib` to it;
  # the NixOS stage 1 replaces its shrunk closure with it.
  fullTree = pkgs.runCommand "libretoy-full-tree" {
    nativeBuildInputs = [ pkgs.kmod ];
  } ''
    mkdir -p $out/lib/modules $out/lib/firmware
    cp -a ${kernel.modules}/lib/modules/. $out/lib/modules/

    # Firmware a driver can ask for that `modinfo` does not list: newer
    # kernels advertise only the newest API per family, while the device may
    # request an older file (see firmware-analyse.md). Do this *before* the
    # modinfo loop, and dereference: the package keeps the top-level name as a
    # symlink to intel/iwlwifi/. `--remove-destination` is required because
    # `cp` keeps the source mode (0444); writing through an existing
    # read-only file fails with EACCES.
    for src in ${firmware'}/lib/firmware/iwlwifi-QuZ-a0-hr-b0-*; do
      [ -e "$src" ] || continue
      cp -L --remove-destination "$src" "$out/lib/firmware/"
    done

    # Runtime-requested, not listed by modinfo (see regulatoryFirmware above).
    cp -Lr ${regulatoryFirmware}/lib/firmware/. $out/lib/firmware/

    find $out/lib/modules \( -name '*.ko' -o -name '*.ko.xz' -o -name '*.ko.zst' \) -print0 \
      | while IFS= read -r -d "" mod; do
          modinfo -F firmware "$mod" 2>/dev/null || true
        done \
      | grep -v '^name:' \
      | sort -u \
      | while IFS= read -r fw; do
          [ -n "$fw" ] || continue
          for name in "$fw" "$fw.xz" "$fw.zst"; do
            src="${firmware'}/lib/firmware/$name"
            if [ -e "$src" ] || [ -L "$src" ]; then
              mkdir -p "$out/lib/firmware/$(dirname "$fw")"
              rm -f "$out/lib/firmware/$name"
              cp -a "$src" "$out/lib/firmware/$name"
              # If it's a symlink, also materialize the target so the link is not broken.
              if [ -L "$src" ]; then
                link_target="$(readlink "$src")"
                if [ "''${link_target#/}" = "$link_target" ]; then
                  # relative target: place real file where the symlink points
                  out_target_dir="$(dirname "$out/lib/firmware/$name")"
                  mkdir -p "$out_target_dir/$(dirname "$link_target")"
                  rm -f "$out_target_dir/$link_target"
                  cp -L "$src" "$out_target_dir/$link_target" 2>/dev/null || true
                else
                  rm -f "$out/lib/firmware/$name"
                  cp -L "$src" "$out/lib/firmware/$name"
                fi
              fi
              break
            fi
          done
        done
  '';

  # The iwlwifi profile still uses the shrunk closure, but overlays the
  # runtime-only firmware. buildEnv merges `/lib/firmware` without copying the
  # (large) module tree again.
  iwlwifiClosure = pkgs.buildEnv {
    name = "libretoy-modules-iwlwifi";
    paths = [
      (pkgs.makeModulesClosure {
        kernel = kernel.modules;
        firmware = firmware';
        rootModules = keyboard ++ storage ++ vfat ++ filesystems ++ ethernet ++ wlan ++ [ "qemu_fw_cfg" ];
      })
      iwlwifiQuzFirmware
      regulatoryFirmware
    ];
    pathsToLink = [ "/lib" ];
    ignoreCollisions = true;
  };

  # `base`: real module tree plus the firmware the keyboard/ethernet/storage
  # modules request (rtl_nic + tigon, ~119 KiB; verified against linux-firmware).
  # Storage modules are already in `closure`/`bootLoad`, so USB stick partitions
  # are recognized; firmware was the only gap to `iwlwifi`. A `moduleTree`
  # (like iwlwifi/full-hw) keeps nixos-systemd's stage-1 firmware shrinker from
  # pulling in all of linux-firmware.
  baseClosure = pkgs.makeModulesClosure {
    kernel = kernel.modules;
    firmware = firmware';
    rootModules = keyboard ++ storage ++ vfat ++ filesystems ++ ethernet;
  };
in
{
  base = {
    # Everything the initrd must be able to load.
    closure = keyboard ++ storage ++ vfat ++ filesystems ++ ethernet;
    # What init loads at boot: keyboard, storage, vfat and the read-only
    # filesystem modules, so USB sticks mount without a manual modprobe.
    bootLoad = keyboard ++ storage ++ vfat ++ filesystems ++ ethernet;
    firmware = firmware';
    hasFirmware = true;
    moduleTree = baseClosure;  # base ships ethernet/keyboard firmware (~119 KiB); ist-soll-gap to iwlwifi = WLAN only
  };

  iwlwifi = {
    closure = keyboard ++ storage ++ vfat ++ filesystems ++ ethernet ++ wlan ++ [ "qemu_fw_cfg" ];
    # WLAN loads during boot (was late/C3d): driver + firmware are in the tree,
    # so NM must see the device without a manual `modprobe iwlwifi`. In the
    # busybox variants there is still no udev to coldplug it (STATE.md TODO).
    bootLoad = keyboard ++ storage ++ vfat ++ filesystems ++ ethernet ++ wlan;
    firmware = firmware';
    hasFirmware = true;
    moduleTree = iwlwifiClosure;
  };

  # Debug/comparison variant: every loadable module plus the firmware those
  # modules reference. Not the deliverable (that stays the extended middle
  # column, D28/D38). The shared tree keeps the three implementations on the
  # same module/firmware basis.
  full-hw = {
    closure = keyboard ++ storage ++ vfat ++ filesystems ++ ethernet ++ wlan ++ [ "qemu_fw_cfg" ];
    bootLoad = keyboard ++ storage ++ vfat ++ filesystems ++ ethernet ++ wlan;
    firmware = firmware';
    hasFirmware = true;
    allModules = true;
    moduleTree = fullTree;
  };
}

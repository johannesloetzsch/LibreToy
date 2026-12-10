# The live variant: one kernel, one initrd per variant, one GRUB entry per
# variant, all on the ESP. This module contributes the whole `grub.cfg`, so no
# other module fights over `set default`.
{ pkgs, lib, config, ... }:
let
  variants = import ./variants.nix { inherit pkgs; };
  first = builtins.head variants;

  # TODO(option): fixed for now. A second consumer would justify an option.
  bootDir = "/libretoy/boot";

  entries = map (v: v // { initrdDir = v.name; extraKernelParams = v.extraKernelParams or ""; }) variants;

  # One boot tree: the kernel once, then one directory per variant. Sharing the
  # kernel keeps the ESP small (one `bzImage`, not one per entry).
  bootTree = pkgs.runCommand "libretoy-boot" { } ''
    mkdir -p $out${bootDir}
    cp ${first.initrd}/libretoy/boot/bzImage $out${bootDir}/bzImage

    ${lib.concatMapStringsSep "\n" (v: ''
      mkdir -p $out${bootDir}/${v.name}
      cp ${v.initrd}/libretoy/boot/initrd $out${bootDir}/${v.name}/initrd
      cp ${v.initrd}/libretoy/boot/kernel-params $out${bootDir}/${v.name}/kernel-params
    '') variants}
  '';

  menuEntries = lib.concatMapStringsSep "\n" (v: ''
    menuentry "${v.title}" {
      insmod fat
      insmod part_gpt
      search --no-floppy --set=root --file ${bootDir}/bzImage
      linux ${bootDir}/bzImage ${v.initrd.kernelParams}${lib.optionalString (v.extraKernelParams != "") " ${v.extraKernelParams}"}
      initrd ${bootDir}/${v.initrdDir}/initrd
    }
  '') entries;
in
{
  libretoy.image = {
    # Measured 2026-12-05: the nine initrds need 2.120 GiB; with kernel, GRUB
    # and FAT overhead the image uses ~2.3 GiB. 3.5 GiB keeps headroom for
    # future profiles and stays below the 4 GiB vfat limit (D35).
    partitions.ESP.size = lib.mkForce (3584 * 1024 * 1024);

    partitions.ESP.contents = [ bootTree ];

    bootloader.grubConfig = ''
      # Serial console for the checks and for headless machines; VGA stays on.
      # TODO(decision): `serial` on hardware without a COM port prints one error
      # line on the console. Harmless, but worth a proper option later.
      serial --unit=0 --speed=115200
      terminal_input console serial
      terminal_output console serial

      # The first variant is the default entry.
      set default="${first.title}"
      set timeout=5

      ${menuEntries}
    '';
  };
}

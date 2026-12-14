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

  # README shown only by GRUB: no ESP file, no initrd change. The content is
  # `echo`ed by a menu entry so this single module option is the whole change.
  # The same text is embedded into each initrd (see ./readme.nix and
  # variants.nix); the generic image README is disabled below.
  readmeText = (import ./readme.nix { inherit lib; }) { };
  readmeEntry = ''
    menuentry "README — about this image" {
      clear
      ${lib.concatMapStringsSep "\n" (l: "echo \"${l}\"") readmeText}
      echo ""
      echo "Press ESC to return to this menu."
      sleep --interruptible 300
    }
  '';
in
{
  libretoy.image = {
    # Measured 2026-12-14: the nine compressed initrds need 1.61 GiB; with
    # kernel, GRUB and FAT overhead the ESP uses ~1.64 GiB. 1844 MiB (~1.8 GiB)
    # leaves ~165 MiB for building and keeps download/flash small; enlarge again
    # if a future profile outgrows it (D35: stay below the 4 GiB vfat limit).
    partitions.ESP.size = lib.mkForce (1844 * 1024 * 1024);

    partitions.ESP.contents = [ bootTree ];

    # This module contributes its own README entry (below); suppress the
    # generated generic "Info / README" so only one is shown.
    bootloader.readme.enable = false;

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

      ${readmeEntry}
    '';
  };
}

# Builds the GRUB images and the tree that goes onto the EFI system partition.
#
# The result contains:
#   bios/boot.img  - 512 bytes, of which the first 440 go into the MBR
#   bios/core.img  - the BIOS core image, placed into the BIOS boot partition
#   esp/           - EFI/BOOT/BOOTX64.EFI, grub/grub.cfg and the module trees
#
# GRUB is patched with the one-line change from grub-iso-multiboot
# (https://github.com/mpolitzer/grub-iso-multiboot,
# modules/bootloader/grub/isoboot/grub-iso-multiboot/): the syslinux parser
# appends `$linux_extra` to every `linux` line it generates. That is the clean
# channel for isolinux/syslinux ISOs and makes the `iso_path` hack unnecessary,
# where kernel arguments are smuggled through a variable that the foreign
# config happens to interpolate unquoted.
{ pkgs }:
{
  grubConfig,
  filesystems ? [ ],
  extraModules ? [ ],
}:
let
  inherit (pkgs) lib;

  # GRUB names: vfat is `fat`, ext2/3/4 share `ext2`.
  fsModule = fs:
    if fs == "vfat" then "fat"
    else if fs == "ext2" || fs == "ext4" then "ext2"
    else fs;
  derivedModules = lib.unique (map fsModule filesystems);

  # `search_fs_file` is needed by the `search --file` in early.cfg.
  baseBios = [ "biosdisk" "part_gpt" "fat" "normal" "configfile" "search" "search_fs_file" ];
  baseEfi = [ "disk" "part_gpt" "fat" "normal" "configfile" "search" "search_fs_file" ];

  biosModules = lib.unique (baseBios ++ derivedModules ++ extraModules);
  efiModules = lib.unique (baseEfi ++ derivedModules ++ extraModules);

  # Runs before any filesystem is read: find the device that holds our
  # grub.cfg and fix the prefix, so the stick may be hd0 or hd1.
  earlyCfg = pkgs.writeText "early.cfg" ''
    search --no-floppy --set=root --file /grub/grub.cfg
    set prefix=($root)/grub
  '';

  grubCfg = pkgs.writeText "grub.cfg" grubConfig;

  # Both GRUB variants carry the `linux_extra` patch; see patched-grub.nix,
  # which lives next to the patch itself.
  grubPatched = import ../../modules/bootloader/grub/isoboot/grub-iso-multiboot/patched-grub.nix {
    inherit pkgs;
  };
  inherit (grubPatched) grub2 grub2_efi;
in
pkgs.runCommand "libretoy-grub" { } ''
  mkdir -p $out/bios $out/esp/EFI/BOOT $out/esp/grub/i386-pc $out/esp/grub/x86_64-efi

  ${grub2}/bin/grub-mkimage -O i386-pc -p /grub -c ${earlyCfg} \
    -d ${grub2}/lib/grub/i386-pc -o $out/bios/core.img \
    ${lib.concatStringsSep " " biosModules}

  ${grub2_efi}/bin/grub-mkimage -O x86_64-efi -p /grub -c ${earlyCfg} \
    -d ${grub2_efi}/lib/grub/x86_64-efi -o $out/esp/EFI/BOOT/BOOTX64.EFI \
    ${lib.concatStringsSep " " efiModules}

  cp ${grub2}/lib/grub/i386-pc/boot.img $out/bios/boot.img

  # GRUB loads the remaining modules from $prefix at runtime. The .lst files
  # tell it which commands and dependencies exist.
  # Default: copy *all* modules of both builds (≈4.0 MiB i386-pc + ≈5.6 MiB
  # x86_64-efi). Pruning to a per-image set is a later optimisation; a missing
  # runtime module fails only after the image already looked green
  # (loopback/iso9660/multiboot2 are the expensive cases).
  cp ${grub2}/lib/grub/i386-pc/*.mod ${grub2}/lib/grub/i386-pc/*.lst $out/esp/grub/i386-pc/
  cp ${grub2_efi}/lib/grub/x86_64-efi/*.mod ${grub2_efi}/lib/grub/x86_64-efi/*.lst $out/esp/grub/x86_64-efi/

  cp ${grubCfg} $out/esp/grub/grub.cfg
''

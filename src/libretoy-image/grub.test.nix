# Tests for grub.nix. Collected by checks/default.nix.
{ pkgs }:
let
  grubPatched = import ../../modules/bootloader/grub/isoboot/grub-iso-multiboot/patched-grub.nix {
    inherit pkgs;
  };
  grub = (import ./grub.nix { inherit pkgs; }) {
    grubConfig = "menuentry 'test' { true }\n";
    filesystems = [ "vfat" "ext4" "exfat" ];
    extraModules = [ "serial" ];
  };
in
pkgs.runCommand "test-grub" { } ''
  test "$(stat -c %s ${grub}/bios/boot.img)" -eq 512
  test "$(stat -c %s ${grub}/bios/core.img)" -le 1048576
  test -f ${grub}/esp/EFI/BOOT/BOOTX64.EFI
  grep -q "menuentry 'test'" ${grub}/esp/grub/grub.cfg

  for m in ext2 exfat serial; do
    test -f ${grub}/esp/grub/i386-pc/$m.mod
    test -f ${grub}/esp/grub/x86_64-efi/$m.mod
  done

  # Default: the runtime tree carries *all* modules of the GRUB build, not just
  # the embedded base set. Otherwise a menu entry can fail only at runtime
  # (e.g. loopback/iso9660 for ISO boot) after the image looked green.
  # Cost: ~4.0 MiB (i386-pc) + ~5.6 MiB (x86_64-efi) on the ESP.
  test "$(ls ${grub}/esp/grub/i386-pc/*.mod | wc -l)" \
    -eq "$(ls ${grubPatched.grub2}/lib/grub/i386-pc/*.mod | wc -l)"
  test "$(ls ${grub}/esp/grub/x86_64-efi/*.mod | wc -l)" \
    -eq "$(ls ${grubPatched.grub2_efi}/lib/grub/x86_64-efi/*.mod | wc -l)"
  for m in loopback iso9660 ext2 fat part_gpt search serial multiboot2 gfxterm all_video; do
    test -f ${grub}/esp/grub/i386-pc/$m.mod
  done

  touch $out
''

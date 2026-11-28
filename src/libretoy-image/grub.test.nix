# Tests for grub.nix. Collected by checks/default.nix.
{ pkgs }:
let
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

  touch $out
''

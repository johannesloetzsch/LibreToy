# Convenience wrapper: build the same run-test for both BIOS and UEFI.
# Keeps firmware-specific overrides explicit while sharing all common arguments.
{ pkgs }:
{ name
, mkQemuTest ? import ./mk-qemu-test.nix { inherit pkgs; }
, bios ? { }
, uefi ? { }
, ...
}@args:
let
  common = removeAttrs args [ "name" "mkQemuTest" "bios" "uefi" ];
  mk = firmwareName: firmware: extra:
    mkQemuTest ({ name = name firmwareName; inherit firmware; } // common // extra);
in
{
  ${name "bios"} = mk "bios" "bios" bios;
  ${name "uefi"} = mk "uefi" "efi" uefi;
}

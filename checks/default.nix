# Checks.
# - Unit tests: every *.test.nix next to the code (unit-*).
# - Static: image structure/reproducibility checks (static-*).
# - Run: BIOS+UEFI QEMU boot tests per image/initrd/feature variant (run-*).
# - Deprecated: kept visible/tested until replacement coverage is complete (deprecated-*).
{ pkgs, image, imageFull }:
let
  inherit (pkgs) lib;

  collect = prefix: dir:
    lib.concatMapAttrs
      (name: type:
        if type == "directory" then
          collect "${prefix}${name}-" (dir + "/${name}")
        else if lib.hasSuffix ".test.nix" name then
          {
            "${prefix}${lib.removeSuffix ".test.nix" name}" =
              import (dir + "/${name}") { inherit pkgs; };
          }
        else
          { })
      (builtins.readDir dir);

  unit = lib.foldl' (acc: more: acc // more) { } [
    (collect "unit-lib-" ../lib)
    (collect "unit-modules-" ../modules)
    (collect "unit-src-" ../src)
  ];
in
unit
// (import ./static/structure.nix { inherit pkgs image; })
// (import ./static/reproducibility.nix { inherit pkgs image; })
// (import ./static/full-image.nix { inherit pkgs; image = imageFull; })
// (import ./static/readme-hostname.nix { inherit pkgs; })
// (import ./static/initrd-content-3x3-wip.nix { inherit pkgs; })
// (import ./run { inherit pkgs; image = imageFull; })

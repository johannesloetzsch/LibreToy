# Every *.test.nix next to the code becomes a check, plus the integration
# checks that look at the finished image.
#
# `image-structure` and `image-reproducibility` inspect the passed image; the
# boot checks build their own, because they need a serial console marker.
{ pkgs, image }:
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
    (collect "lib-" ../lib)
    (collect "modules-" ../modules)
    (collect "src-" ../src)
  ];
in
unit
// (import ./structure.nix { inherit pkgs image; })
// (import ./reproducibility.nix { inherit pkgs image; })
// (import ./boot.nix { inherit pkgs; })

# Tests for patched-grub.nix. Collected by checks/default.nix.
#
# Only inspects the derivations; building GRUB is left to the image checks.
{ pkgs }:
let
  inherit (pkgs) lib;

  grubPatched = import ./patched-grub.nix { inherit pkgs; };

  hasPatch = p: lib.any
    (q: lib.hasInfix "syslinux-linux-extra.patch" (toString q))
    (p.patches or [ ]);
in
assert hasPatch grubPatched.grub2;
assert hasPatch grubPatched.grub2_efi;
pkgs.runCommand "test-patched-grub" { } ''
  touch $out
''

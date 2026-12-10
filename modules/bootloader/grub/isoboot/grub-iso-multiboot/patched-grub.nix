# GRUB packages with the `linux_extra` patch applied.
#
# The patch is the one-line change from grub-iso-multiboot; see
# ./syslinux-linux-extra.patch and ./README.md. Both variants are patched so
# that BIOS and EFI images behave the same.
#
# Kept separate from grub.nix so the patched packages can be built and pinned
# on their own: they are the expensive part of an image build.
{ pkgs }:
let
  patchGrub = p: p.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./syslinux-linux-extra.patch ];
  });
  grub2 = patchGrub pkgs.grub2;
  grub2_efi = patchGrub pkgs.grub2_efi;
in
{
  inherit grub2 grub2_efi;
  # Link-farm wrapper for gc-pinning the patched GRUB packages.
  gcroot = pkgs.linkFarm "grub-patched" [
    { name = "grub2"; path = grub2; }
    { name = "grub2_efi"; path = grub2_efi; }
  ];
}

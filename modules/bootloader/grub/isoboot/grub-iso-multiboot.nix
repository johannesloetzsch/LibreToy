# Adds an entry that scans the stick for ISO images and boots them.
#
# The script comes from grub-iso-multiboot; the menu entry is a grubConfig
# contribution and the script itself is a payload for the ESP.
{ pkgs, ... }:
let
  grub-iso-multiboot = pkgs.fetchFromGitHub {
    owner = "mpolitzer";
    repo = "grub-iso-multiboot";
    rev = "cd01b5c066080ab821d50bfbd61a568f3dc2a68f";
    sha256 = "sha256-mF/i8VPbOsNE7Pqeq3esIAoTaumHbSPUa5twyrGOC0s=";
  };

  files = pkgs.runCommand "grub-iso-multiboot" { } ''
    mkdir -p $out/grub
    cp ${grub-iso-multiboot}/boot/grub/script/autoiso.cfg $out/grub/autoiso.cfg
  '';
in
{
  libretoy.image.bootloader.grubConfig = ''
    menuentry "Scan ISOs (using grub-iso-multiboot)" "/grub/autoiso.cfg" {
      savedefault
      set iso_dirs="/ /iso"
      export iso_dirs
      configfile "$2"
    }
  '';

  libretoy.image.partitions.ESP.contents = [ files ];
}

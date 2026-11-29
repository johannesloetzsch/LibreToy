# Adds entries that scan the stick for ISO images and boot them.
#
# Two entries share the same scan: the vendored development (first, default)
# and the unmodified upstream release. The upstream one is kept because it is
# known to work for some distributions, and it is the reference to compare
# against. See ./README.md.
#
# The scripts are GRUB payloads on the ESP; the menu entries are grubConfig
# contributions.
{ pkgs, lib, config, ... }:
let
  # Unmodified upstream release.
  original = pkgs.fetchFromGitHub {
    owner = "mpolitzer";
    repo = "grub-iso-multiboot";
    rev = "cd01b5c066080ab821d50bfbd61a568f3dc2a68f";
    sha256 = "sha256-mF/i8VPbOsNE7Pqeq3esIAoTaumHbSPUa5twyrGOC0s=";
  };

  vendored = pkgs.writeText "autoiso.cfg" (import ./autoiso.cfg.nix {
    inherit (config.libretoy.image.bootloader) autoisoExtra;
  });

  files = pkgs.runCommand "grub-iso-multiboot" { } ''
    mkdir -p $out/grub
    cp ${vendored} $out/grub/autoiso.cfg
    cp ${original}/boot/grub/script/autoiso.cfg $out/grub/autoiso-original.cfg
  '';

  # `linux_extra` is only meaningful here: the patched syslinux parser appends
  # it to the kernel line of every ISO this entry boots. Rendering it in the
  # module keeps it out of images that do not scan for ISOs.
  kernelArgs = (import ./linux-extra.nix { inherit lib; }) {
    inherit (config.libretoy.image.bootloader) linuxExtra kernelParams;
  };

  # `$2` is the script path passed as the second menuentry argument.
  scanEntry = title: script: ''
    menuentry "${title}" "${script}" {
      savedefault
      set iso_dirs="/ /iso"
      export iso_dirs
      configfile "$2"
    }
  '';
in
{
  libretoy.image.bootloader.grubConfig = kernelArgs + ''
    # The vendored entry is the one we extend, so it is the default.
    set default="Scan ISOs (libretoy)"

    ${scanEntry "Scan ISOs (libretoy)" "/grub/autoiso.cfg"}
    ${scanEntry "Scan ISOs (grub-iso-multiboot original)" "/grub/autoiso-original.cfg"}
  '';

  libretoy.image.partitions.ESP.contents = [ files ];
}

# Dependency profiles shared by both initrd variants.
#
# These are the dependencies the old installer PoC needed. Repartitioning is
# still out of scope: the scripts are not ported here. The profiles exist so
# both initrds can be built with the same tool set and measured.
{ pkgs }:
let
  comfort = with pkgs; [
    bash
    kbd
    util-linuxMinimal
  ];

  repartitionRuntime = with pkgs; [
    dosfstools
    e2fsprogs.bin
    exfat
    fatresize
    gptfdisk
    jq
    systemd
  ];
in
{
  # Only what the current shell needs.
  minimal = [ ];

  # Interactive tools for manual use.
  inherit comfort;

  # The old PoC's runtime inputs, for measurement and design decisions.
  inherit repartitionRuntime;

  # Final target: comfort plus the full installer dependency set.
  installer = comfort ++ repartitionRuntime;
}

{ pkgs, image }:
import ../../lib/mk-bios-uefi-test.nix { inherit pkgs; } {
  name = fw: "run-image-full-${fw}-nixos-systemd-base";
  inherit image;
  marker = "LIBRETOY-LIVE-READY";
  expectedGrub = "LibreToy live nixos-systemd (base)";
  grubDowns = 1;
  shellCmd = ''echo "__E2E_PWD__$(pwd)__"'';
  expect = "__E2E_PWD__/";
  uefi = {
    timeoutSec = 300;
    failFastSilenceSec = 180;
  };
}

{ pkgs, image }:
import ../../lib/mk-bios-uefi-test.nix { inherit pkgs; } {
  name = fw: "run-image-full-${fw}-nixos-systemd-base";
  inherit image;
  marker = "LIBRETOY-LIVE-READY";
  expectedGrub = "LibreToy live nixos-systemd (base)";
  grubDowns = 1;
  shellCmd = ''/etc/libretoy-e2e'';
  expect = "sc=1;jc=1;__E2E__k=1;ip=1;w=0;dbg=1;pwd=/__";
  uefi = {
    timeoutSec = 300;
    failFastSilenceSec = 180;
  };
}

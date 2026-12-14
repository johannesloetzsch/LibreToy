{ pkgs, image }:
import ../../lib/mk-bios-uefi-test.nix { inherit pkgs; } {
  name = fw: "run-image-full-${fw}-lean-busybox-base";
  inherit image;
  marker = "LIBRETOY-LIVE-READY";
  expectedGrub = "LibreToy live lean-busybox (base)";
  grubDowns = 0;
  shellCmd = ''/bin/libretoy-e2e'';
  expect = "__E2E__k=1;ip=1;w=0;dbg=1;pwd=/__";
  uefi = {
    timeoutSec = 300;
    failFastSilenceSec = 180;
  };
}

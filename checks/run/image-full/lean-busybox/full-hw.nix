{ pkgs, image }:
import ../../lib/mk-bios-uefi-test.nix { inherit pkgs; } {
  name = fw: "run-image-full-${fw}-lean-busybox-full-hw";
  inherit image;
  marker = "LIBRETOY-LIVE-READY";
  expectedGrub = "LibreToy live lean-busybox (full-hw)";
  grubDowns = 6;
  shellCmd = ''/bin/libretoy-e2e'';
  expect = "__E2E__k=1;ip=1;w=1;mod=1;fw=1;sgdisk=1;nmr=1;nmd=1;nmm=1;dns=1;ntc=1;tmx=1;dbg=1;pwd=/__";
  memory = 4096;
}

{ pkgs, image }:
import ../../lib/mk-bios-uefi-test.nix { inherit pkgs; } {
  name = fw: "run-image-full-${fw}-nixos-systemd-iwlwifi";
  inherit image;
  marker = "LIBRETOY-LIVE-READY";
  expectedGrub = "LibreToy live nixos-systemd (iwlwifi)";
  grubDowns = 4;
  memory = 2048;
  shellCmd = ''/etc/libretoy-e2e'';
  expect = "sc=1;jc=1;__E2E__k=1;ip=1;w=1;mod=1;fw=1;sgdisk=1;nmr=1;nmd=1;nmm=1;dns=1;ntc=1;tmx=1;dbg=1;pwd=/__";
}

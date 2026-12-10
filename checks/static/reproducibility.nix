# Builds the image a second time under a different derivation name and compares
# the bytes. Catches wall-clock stamps, readdir order and other build-time
# non-determinism.
{ pkgs, image }:
let
  second = image.overrideAttrs (o: { name = "${o.name}-rebuild"; });
in
{
  static-image-minimal-reproducibility = pkgs.runCommand "static-image-minimal-reproducibility" { } ''
    a=$(sha256sum ${image}/LibreToy-minimal.img | cut -d' ' -f1)
    b=$(sha256sum ${second}/LibreToy-minimal.img | cut -d' ' -f1)
    if [ "$a" != "$b" ]; then
      echo "image differs between two builds:" >&2
      echo "  $a" >&2
      echo "  $b" >&2
      exit 1
    fi
    touch $out
  '';
}

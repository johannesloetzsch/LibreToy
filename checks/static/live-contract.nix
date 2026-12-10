# Enforces the initrd contract shared by all live variants:
#
#   $out/libretoy/boot/{bzImage,initrd,kernel-params}
#   kernelParams == contents of kernel-params
#
# This is the gate before feature work: the image module must be able to treat
# every variant the same way.
{ pkgs, live, name ? "live-contract" }:
let
  inherit (pkgs) lib;
in
{
  ${name} = pkgs.runCommand name { } ''
    for file in bzImage initrd kernel-params; do
      test -f ${live}/libretoy/boot/$file || {
        echo "missing contract file: $file" >&2
        exit 1
      }
    done

    test "$(cat ${live}/libretoy/boot/kernel-params)" = ${lib.escapeShellArg live.kernelParams} || {
      echo "kernelParams attribute does not match kernel-params" >&2
      exit 1
    }

    touch $out
  '';
}

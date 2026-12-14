# Renders ./network-script.sh for one variant.
#
# The template is plain POSIX sh (busybox ash compatible) so the same logic
# runs in all three initrds; only the busybox binary and the installed path
# (`/bin/libretoy-network` vs `/etc/libretoy-network`) differ.
{ pkgs, busybox }:
let
  render = self: builtins.replaceStrings
    [ "@UDHCPC@" "@IP@" "@SELF@" "@LOG@" ]
    [
      "${busybox}/bin/busybox udhcpc"
      "${busybox}/bin/busybox ip"
      self
      "/run/libretoy-net.log"
    ]
    (builtins.readFile ./network-script.sh);
in
{
  # `self` is the path the script has inside the initrd (used in its hints).
  mkScript = self: pkgs.writeTextFile {
    name = "libretoy-network";
    executable = true;
    text = render self;
  };
}

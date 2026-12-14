# Single kernel for every initrd variant (3 implementations x 3 profiles).
#
# Pinned to 6.12 on purpose. iwlwifi in kernels >= 6.18 moved the whole HR
# family (including QuZ-a0-hr-b0) to firmware API 100, but linux-firmware ships
# only -50..-77 for QuZ (kernel bug 220822). On 6.18 the Acer N19Q7 asks for
# `iwlwifi-QuZ-a0-hr-b0-100.ucode`, which does not exist, so WLAN cannot come
# up at all. 6.12 still asks for -77, which the QuZ overlay in profiles.nix
# carries.
#
# TODO(kernel-decision): decide long term - stay on 6.12, move to a kernel +
# firmware pair that actually ships -100, or drop QuZ support and go back to
# the newest kernel. Tracked in
# .tmp/batch/2026-12-10-libretoy-initrd/STATE.md (`kernel-pin-6-12`).
{ pkgs }:
let
  packages = pkgs.linuxPackages_6_12;
in
{
  # The image ships the bzImage of the first variant; every other variant must
  # use the same kernel, or its initrd modules do not match (version magic).
  inherit (packages) kernel;
  inherit packages;
}

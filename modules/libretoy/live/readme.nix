# Single source for the 3x3 README text. Used twice:
#  - the GRUB menu entry of the image (`entry = null`),
#  - each initrd's filesystem, where it documents that variant (`entry = name`).
# ASCII only (the GRUB font has no umlauts), <= 80 columns per line.
{ lib }:
{ entry ? null }:
let
  underline = h: lib.concatStringsSep "" (lib.genList (_: "-") (lib.stringLength h));
in
[
  "image-full (3x3) — README"
  ""
  "The 3x3 test-matrix"
  (underline "Why a 3x3 matrix")
  "This image evaluates alternative ways to build an initrd and"
  "debugs hardware support on real machines. Each implementation"
  "is combined with each hardware profile, so the matrix shows"
  "which combination boots, which tools exist, and which drivers"
  "and firmware actually work."
  ""
  "Dimension 1: initrd implementation"
  (underline "Dimension 1: initrd implementation")
  "- lean-busybox   smallest; busybox ash and busybox tools"
  "- lean-systemd   systemd in a minimal, non-NixOS initrd"
  "- nixos-systemd  NixOS stage 1 and 2, full systemd stack"
  ""
  "Dimension 2: hardware profile"
  (underline "Dimension 2: hardware profile")
  "- base     keyboard + common ethernet (BIOS/UEFI baseline)"
  "- iwlwifi  base + Intel WLAN, USB storage, vfat, tmux, tools"
  "- full-hw  iwlwifi + all loadable modules and their firmware"
  "           (debug/compare profile, not the deliverable)"
  ""
  "Current state"
  (underline "Current state")
  "- Live debugging: serial console and SDL on screen at the same"
  "  time, via tmux (iwlwifi and full-hw profiles)"
  "- All initrds:"
  "  - shell and network over ethernet + DHCP on"
  "  - libretoy-hardware-debug reports system, PCI, net, common NICs"
  "  - block, USB, modules and firmware (read-only, saved in /run)"
  "- iwlwifi and full-hw: NetworkManager (nmcli, nmtui, dbus)"
  "  - tested on nixos-systemd (requires running wpa_supplicant)"
]
++ lib.optionals (entry != null) [ "" "This initrd: ${entry}" ]

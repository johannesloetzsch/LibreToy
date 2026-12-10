# Hardware profiles shared by every initrd implementation.
#
# `base` is the keyboard baseline (D21). `iwlwifi` adds USB storage, vfat and
# the Intel WLAN driver. `full` adds all loadable modules plus the firmware
# they reference (debug/comparison profile, not the deliverable).
#
# Firmware: default comes from nixpkgs (pure/reproducible) so `nix flake check`
# works without --impure. A specific firmware package can be passed in for
# tests or pinning.
# TODO(firmware): pin an explicit firmware source/revision for bit-stable size
# and content (nixpkgs linux-firmware is uncompressed here; see
# .tmp/artifacts.md 2026-12-05).
{ pkgs, firmware ? null }:
let
  firmware' = if firmware == null then pkgs.linux-firmware else firmware;

  # `full`: all loadable modules plus the firmware those modules actually
  # request. Copying all of linux-firmware (~832 MiB) made the initrd too
  # large to unpack in a small guest; `modinfo -F firmware` keeps only what a
  # driver can ask for. The busybox and lean-systemd initrds symlink `/lib` to
  # it; the NixOS stage 1 replaces its shrunk closure with it.
  fullTree = pkgs.runCommand "libretoy-full-tree" {
    nativeBuildInputs = [ pkgs.kmod ];
  } ''
    mkdir -p $out/lib/modules $out/lib/firmware
    cp -a ${pkgs.linuxPackages.kernel.modules}/lib/modules/. $out/lib/modules/

    find $out/lib/modules \( -name '*.ko' -o -name '*.ko.xz' -o -name '*.ko.zst' \) -print0 \
      | while IFS= read -r -d "" mod; do
          modinfo -F firmware "$mod" 2>/dev/null || true
        done \
      | grep -v '^name:' \
      | sort -u \
      | while IFS= read -r fw; do
          [ -n "$fw" ] || continue
          for name in "$fw" "$fw.xz" "$fw.zst"; do
            src="${firmware'}/lib/firmware/$name"
            if [ -e "$src" ]; then
              mkdir -p "$out/lib/firmware/$(dirname "$fw")"
              cp -a "$src" "$out/lib/firmware/$name"
              break
            fi
          done
        done
  '';

  keyboard = [
    "xhci-pci" "ehci-pci" "ohci-pci"       # USB host controllers
    "usbhid" "hid" "hid-generic"           # external USB keyboard
    "i8042" "atkbd" "serio" "libps2"       # built-in ThinkPad/Fujitsu keyboard
  ];
  storage = [ "usb-storage" "uas" "scsi_mod" ];
  vfat = [ "fat" "vfat" "nls_cp437" "nls_iso8859_1" ];
  wlan = [ "iwlwifi" "iwlmvm" "iwlmld" "iwldvm" ];
in
{
  base = {
    # Everything the initrd must be able to load.
    closure = keyboard;
    # What init loads at boot.
    bootLoad = keyboard;
    firmware = pkgs.emptyDirectory;
    hasFirmware = false;
  };

  iwlwifi = {
    closure = keyboard ++ storage ++ vfat ++ wlan;
    # WLAN stays late (C3d): the shell can `modprobe iwlwifi` after boot.
    bootLoad = keyboard ++ storage ++ vfat;
    firmware = firmware';
    hasFirmware = true;
  };

  # Debug/comparison variant: every loadable module plus the firmware those
  # modules reference. Not the deliverable (that stays the extended middle
  # column, D28/D38). The shared tree keeps the three implementations on the
  # same module/firmware basis.
  full = {
    closure = keyboard ++ storage ++ vfat ++ wlan;
    bootLoad = keyboard ++ storage ++ vfat;
    firmware = firmware';
    hasFirmware = true;
    allModules = true;
    moduleTree = fullTree;
  };
}

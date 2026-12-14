# Run checks (QEMU): real boot/interaction tests.
# Structure mirrors check names: image-full/<initrd-variant>/<feature-variant>.nix
# Each case provides BIOS+UEFI via checks/run/lib/mk-bios-uefi-test.nix.
{ pkgs, image }:
(import ./image-full/lean-busybox/base.nix { inherit pkgs image; })
  // (import ./image-full/lean-systemd/base.nix { inherit pkgs image; })
  // (import ./image-full/nixos-systemd/base.nix { inherit pkgs image; })
  // (import ./image-full/lean-busybox/iwlwifi.nix { inherit pkgs image; })
  // (import ./image-full/lean-systemd/iwlwifi.nix { inherit pkgs image; })
  // (import ./image-full/nixos-systemd/iwlwifi.nix { inherit pkgs image; })
  // (import ./image-full/lean-busybox/full-hw.nix { inherit pkgs image; })
  // (import ./image-full/lean-systemd/full-hw.nix { inherit pkgs image; })
  // (import ./image-full/nixos-systemd/full-hw.nix { inherit pkgs image; })

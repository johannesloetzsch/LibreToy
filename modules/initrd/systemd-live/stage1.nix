# Stage 1 (systemd initrd) for the LibreToy live shell.
#
# Minimal on purpose: boot to a shell on tty1 and ttyS0, nothing else.
# Repartitioning, networking and the installer are separate slices.
{ pkgs, ... }:
{
  imports = [
    ../hardware.nix
    ./service.nix
  ];

  boot.initrd.systemd = {
    enable = true;

    # Debugging (stage 1):
    #   rd.systemd.unit=rescue.target      fallback target
    #   rd.systemd.debug_shell             ctrl+alt+F9, `unset TERM` first
    #   systemd.log_level=debug
    emergencyAccess = true;

    initrdBin = with pkgs; [
      bash
      coreutils
    ];
  };

  # Module lists and firmware come from the hardware profile; see
  # ../systemd-live.nix. Only systemd-specific settings live here.
  # Both consoles: VGA for the physical stick, serial for the QEMU checks.
  boot.kernelParams = [
    "console=tty0"
    "console=ttyS0,115200"
    "rd.systemd.unit=libretoy.target"
    # Keyboard of Fujitsu Lifebooks (D21), same as the busybox variant.
    "i8042.nomux=1"
    "i8042.reset=1"
  ];

  boot.initrd.stage1Greeting = "Welcome to LibreToy";
}

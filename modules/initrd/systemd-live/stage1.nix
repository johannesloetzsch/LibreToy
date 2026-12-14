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
  # tty0 last => primary console: systemd status/kernel messages visible on VGA/SDL.
  # ttyS0 still receives kernel messages; our debug scripts also write to ttyS0 explicitly.
  # NOTE(debug): if serial needs live systemd/journal status too, add an optional
  # journalctl -f mirror service to /dev/ttyS0 (tradeoff: duplicate output).
  boot.kernelParams = [
    "console=ttyS0,115200"
    "console=tty0"
    "rd.systemd.unit=libretoy.target"
    # Keyboard of Fujitsu Lifebooks (D21), same as the busybox variant.
    "i8042.nomux=1"
    "i8042.reset=1"
  ];

  boot.initrd.stage1Greeting = "Welcome to LibreToy";
}

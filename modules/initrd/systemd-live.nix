# Kernel + initrd for the systemd live shell.
#
# Contract (same as `./busybox.nix`):
#
#   $out/libretoy/boot/bzImage
#   $out/libretoy/boot/initrd
#   $out/libretoy/boot/kernel-params   (one line, space separated, `-append` ready)
#
# The derivation also exposes `kernelParams` as a string, so the image module
# can render the GRUB entry without reading the file back (no IFD).
#
# This is deliberately the smallest systemd stage 1 that boots to a shell:
# no repartitioning, no network, no stage 2. Those are separate feature slices.
{ pkgs, extraTools ? [ ], profile ? "base", firmware ? null }:
let
  lib = pkgs.lib;

  profiles = import ./profiles.nix { inherit pkgs firmware; };
  profileData = profiles.${profile} or (throw "unknown profile: ${profile}");

  nixos = import (pkgs.path + "/nixos/lib/eval-config.nix") {
    system = pkgs.stdenv.hostPlatform.system;
    modules = [
      ./systemd-live/stage1.nix
      {
        nixpkgs.pkgs = pkgs;
        system.stateVersion = "24.05";
        boot.initrd.systemd.initrdBin = extraTools;

        # The profile decides modules and firmware; stage1.nix keeps only the
        # systemd-specific parts.
        boot.initrd.availableKernelModules = profileData.closure;
        boot.initrd.kernelModules = profileData.bootLoad;
        hardware.firmware =
          lib.optional (profileData.hasFirmware && !(profileData.allModules or false)) profileData.firmware;
        # Firmware source may already be compressed (e.g. `*-zstd`). Recompressing
        # with compressFirmwareZstd would produce double extensions like
        # `.zst.zst`, which the kernel cannot find. `none` keeps files as-is.
        hardware.firmwareCompression = "none";

        # `full` bypasses NixOS' shrunk module closure: all modules and
        # firmware come from the shared tree in profiles.nix. `mkForce` wins
        # over the stage-1 definition of `/lib`.
        boot.initrd.systemd.contents = lib.mkIf (profileData.allModules or false) {
          "/lib".source = lib.mkForce "${profileData.moduleTree}/lib";
        };
      }
    ];
  };

  kernelParams = lib.concatStringsSep " " nixos.config.boot.kernelParams;
in
(pkgs.runCommand "libretoy-live-systemd" { } ''
  mkdir -p $out/libretoy/boot

  cp ${nixos.config.system.build.kernel}/bzImage       $out/libretoy/boot/bzImage
  cp ${nixos.config.system.build.initialRamdisk}/initrd $out/libretoy/boot/initrd

  printf '%s\n' ${lib.escapeShellArg kernelParams} > $out/libretoy/boot/kernel-params
'') // {
  inherit kernelParams;
}

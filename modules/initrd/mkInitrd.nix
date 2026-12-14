# mkInitrd: evaluates a libretoy.initrd module and builds one initrd artifact.
#
# Wrapper around the existing initrd builders (busybox / systemd-nixos /
# systemd-lean). It provides a stable option interface for sister projects and
# keeps the output contract used by checks and the image module:
#
#   $out/libretoy/boot/{bzImage,initrd,kernel-params}
#   passthru.kernelParams
#   passthru.kernel
#   passthru.libretoy.initrd.{name,variant,profile}
{ pkgs }:
module:
let
  inherit (pkgs) lib;

  eval = lib.evalModules {
    modules = [
      ({ lib, ... }:
        let
          inherit (lib) mkOption types;
        in
        {
          options.libretoy.initrd = {
            name = mkOption {
              type = types.str;
              description = "Stable initrd identifier (path/name segment).";
            };

            variant = mkOption {
              type = types.enum [ "busybox" "systemd-nixos" "systemd-lean" ];
              description = "Initrd implementation (3x3 row).";
            };

            profile = mkOption {
              type = types.enum [ "base" "iwlwifi" "full-hw" ];
              default = "base";
              description = "High-level hardware/feature profile (3x3 column).";
            };

            extraUtils = mkOption {
              type = types.listOf types.package;
              default = [ ];
              description = "Extra packages/binaries added to initrd PATH/closure.";
            };

            firmware = mkOption {
              type = types.nullOr types.path;
              default = null;
              description = "Firmware source override passed to profile selection.";
            };

            kernelParams = mkOption {
              type = types.listOf types.str;
              default = [ ];
              description = "Extra kernel params. TODO: not yet mapped into backend builders; defaults remain backend-defined.";
            };

            payload.shell.enable = mkOption {
              type = types.bool;
              default = true;
              description = "Start interactive shell (current default behavior).";
            };

            payload.shell.package = mkOption {
              type = types.nullOr types.package;
              default = null;
              description = "Interactive shell package/script. null = default libretoy shell wrapper (tmux attach/new for iwlwifi/full-hw, fallback to interactive shell).";
            };

            payload.scripts = mkOption {
              type = types.listOf types.lines;
              default = [ ];
              description = "Ordered payload scripts. Supported by backends incrementally; busybox/systemd mapping is a follow-up slice.";
            };

            payload.systemd.units = mkOption {
              type = types.attrsOf types.anything;
              default = { };
              description = "Extra systemd units/services. Not allowed for busybox variant.";
            };
          };
        })
      module
    ];
  };

  cfg = eval.config.libretoy.initrd;

  shellPackage =
    if cfg.payload.shell.package != null then cfg.payload.shell.package
    else import ./libretoy-shell.nix {
      inherit pkgs;
      profile = cfg.profile;
      fallbackShell = if cfg.variant == "systemd-nixos" then "${pkgs.bash}/bin/bash" else "/bin/sh";
    };

  builder =
    if cfg.variant == "busybox" then ./busybox.nix
    else if cfg.variant == "systemd-nixos" then ./systemd-live.nix
    else if cfg.variant == "systemd-lean" then ./lean-systemd.nix
    else throw "libretoy.initrd: unknown variant ${cfg.variant}";

  args = {
    inherit pkgs;
    profile = cfg.profile;
    firmware = cfg.firmware;
    extraTools = cfg.extraUtils;
    inherit shellPackage;
  };

  drv = import builder args;
in
if cfg.variant == "busybox" && cfg.payload.systemd.units != { } then
  throw "libretoy.initrd: payload.systemd.units is not supported for busybox variant"
else
  drv // {
    passthru = (drv.passthru or { }) // {
      libretoy.initrd = {
        inherit (cfg) name variant profile;
      };
    };
  }

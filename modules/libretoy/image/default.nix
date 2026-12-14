# Schema of a LibreToy image.
#
# This module only declares options and collects assertions. It does not build
# anything; the builder reads the evaluated configuration and is expected to
# check every assertion before starting.
{ config, lib, ... }:
let
  inherit (lib) mkOption types;

  cfg = config.libretoy.image;
  partitions = lib.attrValues cfg.partitions;

  hasType = t: p: p.type == t;
  isPercentual = p: builtins.isString p.size;
  percentualCount = lib.count isPercentual partitions;

  # The filesystem label falls back to the GPT label when not set explicitly.
  fsLabel = p: if p.filesystem.label != null then p.filesystem.label else p.label;
  fsLabelLimit = fs: if fs == "ext2" || fs == "ext4" then 16 else 11;
in
{
  options.libretoy.image = {
    name = mkOption {
      type = types.str;
      default = "LibreToy";
      description = ''
        Product name, used for the derivation and the image file name.
      '';
    };

    variant = mkOption {
      type = types.str;
      description = ''
        Image variant, e.g. "minimal" or "full". Part of the file name and of
        the identifier seed, so variants never share GUIDs.
      '';
    };

    version = mkOption {
      type = types.str;
      description = ''
        Version shown in the boot menu and used in the image file name.
      '';
    };

    size = mkOption {
      type = types.nullOr types.ints.positive;
      default = null;
      description = ''
        Total image size in bytes. Computed from the partitions when null;
        required if any partition uses a percentual instead of absolute value.
      '';
    };

    sourceDateEpoch = mkOption {
      type = types.ints.positive;
      # FAT stores a 7-bit year offset from 1980 and cannot represent earlier
      # dates, so the Unix epoch is not an option.
      default = 315532800;
      description = ''
        Timestamp of every file in the image (1980-01-01T00:00:00Z).
      '';
    };

    bootloader = {
      grubConfig = mkOption {
        type = types.lines;
        description = ''
          Contents of grub.cfg. Several modules may contribute lines.
        '';
      };

      extraGrubModules = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = ''
          Additional GRUB modules. Modules needed by the configured
          filesystems are added automatically.
        '';
      };

      readme.enable = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Add the generated generic README: a file on the ESP plus an
          "Info / README" GRUB entry that displays it. Set to false when a
          module contributes its own specific README entry, so the generic
          one is not shown alongside it.
        '';
      };

      linuxExtra = mkOption {
        type = types.lines;
        default = "";
        description = ''
          GRUB lines that extend the `linux_extra` variable. The patched
          syslinux parser appends that variable to the kernel line of every
          ISO it boots.

          These lines run while grub.cfg is parsed, before any ISO is found, so
          they cannot use `$iso_path` or `$rootuuid`. Use `autoisoExtra` for
          arguments that depend on the ISO.

          Written as GRUB and not as a list: each line is one step and may
          carry a comment, so the generated grub.cfg stays readable.
        '';
      };

      autoisoExtra = mkOption {
        type = types.lines;
        default = ''
          # NixOS' systemd-initrd cannot use findiso: it needs the ISO mounted
          # before switch_root. Mount the partition that holds the ISO, then the
          # ISO itself.
          set linux_extra="$linux_extra rd.systemd.mount-extra=/dev/disk/by-uuid/$rootuuid:/run/isodata"
          set linux_extra="$linux_extra rd.systemd.mount-extra=/run/isodata$iso_path:/run/iso:iso9660:loop"
        '';
        description = ''
          GRUB lines spliced into the ISO menu entry of `autoiso.cfg`, after the
          generic arguments. `$device`, `$iso_path` and `$rootuuid` are set
          there, so this is the place for arguments derived from the ISO.

          Rendered last, so these arguments win over the generic ones.
        '';
      };

      kernelParams = mkOption {
        type = types.listOf types.str;
        default = [
          "i8042.nomux=1"
          "i8042.reset=1"
        ];
        description = ''
          Kernel arguments appended to `linuxExtra`, named after NixOS'
          `boot.kernelParams`. The default is the keyboard workaround for
          Fujitsu Lifebooks.
        '';
      };

      theme = {
        logo = mkOption {
          type = types.path;
          default = ../../../docs/img/LibreToy.png;
          description = ''
            Logo image shown in the boot menu. The title shows
            "name variant version".
          '';
        };

        background = mkOption {
          type = types.nullOr types.path;
          default = null;
          description = ''
            Optional GRUB theme desktop background image (desktop-image).
            When null, the theme uses a solid desktop color.
          '';
        };
      };
    };

    partitions = mkOption {
      type = types.attrsOf (types.submodule ./partition.nix);
      default = { };
      description = ''
        Partitions by name. Order is set by `priority` (lower is earlier);
        equal priorities are ordered alphabetically by name (stable sort).
        The BIOS boot partition (EF02) and the EFI system partition (EF00)
        are identified by type, not by name.

        `BBP` and `ESP` are always present. Override them by name
        (`partitions.ESP.size = ...`) and add further partitions alongside;
        defining new entries never replaces them.
      '';
    };

    assertions = mkOption {
      type = types.listOf (types.submodule {
        options = {
          assertion = mkOption { type = types.bool; };
          message = mkOption { type = types.str; };
        };
      });
      default = [ ];
      description = ''
        Conditions that must hold before the image can be built.
      '';
    };
  };

  # Defaults are defined per leaf so that a user definition of a single
  # attribute (e.g. `partitions.ESP.size`) overrides just that value instead of
  # replacing the whole partition. `priority` is left to the computed default.
  config.libretoy.image.partitions = {
    BBP = {
      type = lib.mkDefault "EF02";
      size = lib.mkDefault (1 * 1024 * 1024);
    };
    ESP = {
      type = lib.mkDefault "EF00";
      # Below 32 MiB the ESP is FAT16: support for it is required for removable
      # media; some old firmware, e.g. Windows 7 UEFI, reads FAT32 only.
      size = lib.mkDefault (100 * 1024 * 1024);
      filesystem.type = lib.mkDefault "vfat";
    };
  };

  config.libretoy.image.assertions = [
    {
      assertion = lib.count (hasType "EF02") partitions == 1;
      message = "libretoy.image: exactly one partition must have type EF02 (BIOS boot partition).";
    }
    {
      assertion = lib.count (hasType "EF00") partitions == 1;
      message = "libretoy.image: exactly one partition must have type EF00 (EFI system partition).";
    }
    {
      assertion = lib.all (p: !(hasType "EF02" p) || !(isPercentual p)) partitions;
      message = "libretoy.image: the EF02 partition must have an absolute size in bytes.";
    }
    {
      assertion = percentualCount <= 1;
      message = "libretoy.image: at most one partition may use a percentage size.";
    }
    {
      assertion = lib.all (p: !(isPercentual p) || p.size == "100%") partitions;
      message = "libretoy.image: only \"100%\" is supported as a percentage size.";
    }
    {
      assertion = percentualCount == 0 || cfg.size != null;
      message = "libretoy.image: size is required if a partition uses a percentual instead of absolute value.";
    }
    {
      assertion = lib.length (lib.unique (map (p: p.label) partitions)) == lib.length partitions;
      message = "libretoy.image: partition labels must be unique.";
    }
    {
      assertion = lib.all
        (p: p.filesystem == null || builtins.stringLength (fsLabel p) <= fsLabelLimit p.filesystem.type)
        partitions;
      message = "libretoy.image: filesystem label too long (vfat/exfat: 11, ext2/ext4: 16 characters).";
    }
    {
      assertion = lib.all (p: p.contents == [ ] || p.filesystem != null) partitions;
      message = "libretoy.image: contents require a filesystem.";
    }
    {
      assertion = lib.all
        (p: p.filesystem == null || p.filesystem.type != "exfat" || p.contents == [ ])
        partitions;
      message = "libretoy.image: exfat cannot be populated; leave contents empty.";
    }
    {
      assertion = lib.all
        (p: !(hasType "EF02" p) || (p.filesystem == null && p.contents == [ ]))
        partitions;
      message = "libretoy.image: the EF02 partition carries core.img and must not have a filesystem or contents.";
    }
    {
      assertion = lib.all
        (p: !(hasType "EF00" p) || (p.filesystem != null && p.filesystem.type == "vfat"))
        partitions;
      message = "libretoy.image: the EF00 partition must have a vfat filesystem.";
    }
    {
      # Only one partition may use the remaining space for now. Once the layout
      # computes percentages itself, the last partition is known and this goes away.
      assertion = percentualCount == 0 || lib.all
        (q: q.priority <= (lib.findFirst isPercentual null partitions).priority)
        partitions;
      message = "libretoy.image: the partition with size \"100%\" must have the highest priority.";
    }
    {
      assertion = cfg.variant != "" && cfg.version != "" && lib.trim cfg.bootloader.grubConfig != "";
      message = "libretoy.image: variant, version and bootloader.grubConfig must not be empty.";
    }
  ];
}

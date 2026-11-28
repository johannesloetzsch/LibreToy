# Options for a single partition of a LibreToy image.
{ name, config, lib, ... }:
let
  inherit (lib) mkOption types;
in
{
  options = {
    label = mkOption {
      type = types.strMatching "[A-Za-z0-9_-]{1,36}";
      default = name;
      description = ''
        GPT partition name. Defaults to the attribute name in
        `libretoy.image.partitions`.
      '';
    };

    type = mkOption {
      type = types.strMatching "[0-9A-Fa-f]{4}";
      description = ''
        GPT type code, e.g. `EF02` (BIOS boot), `EF00` (ESP), `8300` (Linux).
      '';
    };

    size = mkOption {
      type = types.either types.ints.positive (types.strMatching "[0-9]+%");
      description = ''
        Size in bytes, or a percentage of the remaining space. Only one
        partition may use a percentage, and only "100%" is supported for now.
      '';
    };

    priority = mkOption {
      type = types.ints.unsigned;
      default =
        if config.size == "100%" then 9001
        else if config.type == "EF02" then 100
        else if config.type == "EF00" then 200
        else 1000;
      description = ''
        Creation order; lower is earlier. Defaults follow disko:
        "100%" = 9001, EF02 = 100, EF00 = 200, everything else = 1000.
        Equal priorities are ordered alphabetically by name (stable sort).
      '';
    };

    filesystem = mkOption {
      type = types.nullOr (types.submodule {
        options = {
          type = mkOption {
            type = types.enum [ "vfat" "ext2" "ext4" "exfat" ];
            description = "Filesystem to create.";
          };
          label = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = ''
              Filesystem label. Defaults to the partition label, but vfat and
              exfat allow only 11 characters, ext2/ext4 only 16.
            '';
          };
        };
      });
      default = null;
      description = "Filesystem to create. null leaves the partition raw.";
    };

    contents = mkOption {
      type = types.listOf (types.either types.path types.package);
      default = [ ];
      description = ''
        Directory trees merged into the filesystem root, in order. Duplicate
        paths are an error. Not supported for exfat.
      '';
    };
  };
}

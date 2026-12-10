# Turns an evaluated `libretoy.image` configuration into the image derivation.
{ pkgs }:
{ config, readme ? null }:
let
  inherit (pkgs) lib;

  layout = (import ./layout.nix { inherit lib; }) {
    inherit (config) partitions size;
  };

  # Every identifier is derived from the image and the partition label, so
  # builds stay reproducible while different images never share one.
  seed = "${config.name}-${config.variant}-${config.version}";
  mkUuid = (import ../../lib/uuid.nix).mkUuid;

  theme = (import ./theme.nix { inherit pkgs; }) {
    inherit (config) name variant version;
    inherit (config.bootloader.theme) logo background;
  };

  partitions = map (p: p // {
    guid = mkUuid "${seed}/${p.label}";
    uuid = mkUuid "${seed}/${p.label}/filesystem";
    filesystem =
      if p.filesystem == null then
        null
      else
        {
          inherit (p.filesystem) type;
          label = if p.filesystem.label != null then p.filesystem.label else p.label;
        };
  }) layout.partitions;

  filesystems = lib.unique (map (p: p.filesystem.type) (lib.filter (p: p.filesystem != null) partitions));

  readmeEntry = if readme == null then "" else readme.grubEntry;
  grub = (import ./grub.nix { inherit pkgs; }) {
    grubConfig = theme.prologue + config.bootloader.grubConfig + readmeEntry;
    extraModules = config.bootloader.extraGrubModules ++ [
      "all_video"
      "gfxterm"
      "gfxmenu"
      "font"
      "png"
    ];
    inherit filesystems;
  };

  # GRUB's own files and the theme live on the EFI system partition.
  readmeEsp = if readme == null then [ ] else [ readme.espDir ];
  withGrub = map
    (p: if p.type == "EF00" then p // { contents = [ "${grub}/esp" theme.tree ] ++ readmeEsp ++ p.contents; } else p)
    partitions;

  layoutJson = pkgs.writeText "layout.json" (builtins.toJSON {
    inherit (layout) imageSize;
    diskGuid = mkUuid "${seed}/disk";
    partitions = map (p: {
      inherit (p) index name label type start end sizeBytes guid uuid filesystem;
    }) withGrub;
  });

  fsImages = (import ./filesystems.nix { inherit pkgs; }) {
    partitions = withGrub;
    inherit (config) sourceDateEpoch;
  };
in
pkgs.runCommand seed {
  nativeBuildInputs = with pkgs; [ gptfdisk jq coreutils ];
  inherit layoutJson;
  grubDir = grub;
  fsDir = fsImages;
  imageName = seed;
  # Version-free alias for links that must survive releases; see assemble.sh.
  stableName = "${config.name}-${config.variant}";
  SOURCE_DATE_EPOCH = toString config.sourceDateEpoch;
} ''
  bash ${./assemble.sh}
''

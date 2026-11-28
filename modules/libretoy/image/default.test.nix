# Tests for the image schema. Collected by checks/default.nix.
{ pkgs }:
let
  inherit (pkgs) lib;

  eval = extra:
    (lib.evalModules {
      modules = [ (import ./default.nix) { libretoy.image = lib.recursiveUpdate base extra; } ];
    }).config.libretoy.image;

  base = {
    variant = "minimal";
    version = "0.1.0";
    bootloader.grubConfig = "menuentry 'LibreToy' { }";
  };

  passes = extra: lib.all (a: a.assertion) (eval extra).assertions;
  fails = extra: !(passes extra);

  defaults = eval base;
in
# valid configurations
assert passes { };
assert passes {
  size = 4 * 1024 * 1024 * 1024;
  partitions.root = { type = "8300"; size = "100%"; };
};
assert passes {
  partitions.data = { type = "8300"; size = 1024 * 1024; filesystem.type = "ext4"; };
};

# A1: exactly one EF02 and one EF00
assert fails { partitions.ESP2 = { type = "EF00"; size = 100 * 1024 * 1024; filesystem.type = "vfat"; }; };

# A2: EF02 needs an absolute size
assert fails { partitions.BBP.size = "100%"; size = 4 * 1024 * 1024 * 1024; };

# A3/A4: one percentage at most, and only with an explicit image size
assert fails {
  size = 4 * 1024 * 1024 * 1024;
  partitions.root = { type = "8300"; size = "50%"; };
};
assert fails { partitions.root = { type = "8300"; size = "100%"; }; };

# A6: unique labels
assert fails { partitions.ESP.label = "BBP"; };

# A7: filesystem label limit
assert fails { partitions.data = { type = "8300"; size = 1024; label = "verylonglabel"; filesystem.type = "vfat"; }; };

# A8: contents need a filesystem
assert fails { partitions.data = { type = "8300"; size = 1024; contents = [ ./default.nix ]; }; };

# A9: exfat cannot be populated
assert fails { partitions.data = { type = "8300"; size = 1024; filesystem.type = "exfat"; contents = [ ./default.nix ]; }; };

# A10: EF02 carries core.img only
assert fails { partitions.BBP.filesystem.type = "ext4"; };

# A11: EF00 must be vfat
assert fails { partitions.ESP.filesystem.type = "ext4"; };

# A12: the percentage partition comes last
assert fails {
  size = 4 * 1024 * 1024 * 1024;
  partitions.root = { type = "8300"; size = "100%"; priority = 150; };
};

# A13: no empty identifiers
assert fails { variant = ""; };

# defaults
assert defaults.partitions.BBP.priority == 100;
assert defaults.partitions.ESP.priority == 200;
assert defaults.partitions.ESP.label == "ESP";
assert defaults.size == null;
assert defaults.sourceDateEpoch == 315532800;

pkgs.runCommand "test-image-schema" { } "touch $out"

# Tests for layout.nix. Collected by checks/default.nix.
{ pkgs }:
let
  inherit (pkgs) lib;
  mkLayout = (import ./layout.nix { inherit lib; });

  p = label: type: size: extra: {
    inherit label type size;
    priority = 1000;
    filesystem = null;
    contents = [ ];
  } // extra;

  mib = 1024 * 1024;
  defaults = {
    BBP = p "BBP" "EF02" (1 * mib) { priority = 100; };
    ESP = p "ESP" "EF00" (100 * mib) { priority = 200; };
  };

  computed = mkLayout { partitions = defaults; };
  esp = lib.elemAt computed.partitions 1;

  filled = mkLayout {
    size = 106954752; # 208896 sectors, the size of the PoC image
    partitions = defaults // {
      ESP = p "ESP" "EF00" "100%" { priority = 9001; };
    };
  };
  filledEsp = lib.last filled.partitions;

  aligned = mkLayout {
    partitions = {
      BBP = p "BBP" "EF02" 1000 { priority = 100; };
      ESP = p "ESP" "EF00" (1 * mib) { priority = 200; };
    };
  };

  ordered = mkLayout {
    partitions = {
      zzz = p "zzz" "8300" (1 * mib) { };
      aaa = p "aaa" "8300" (1 * mib) { };
    };
  };

  overflow = builtins.tryEval (mkLayout { size = 1 * mib; partitions = defaults; });
  noSize = builtins.tryEval (mkLayout {
    partitions = defaults // { ESP = p "ESP" "EF00" "100%" { priority = 9001; }; };
  });
in
# absolute sizes: 1 MiB start, 1 MiB alignment, 33 sectors reserved at the end
assert lib.elemAt computed.partitions 0 == {
  name = "BBP";
  label = "BBP";
  type = "EF02";
  filesystem = null;
  contents = [ ];
  index = 1;
  start = 2048;
  end = 4095;
  sizeBytes = 1 * mib;
};
assert esp.index == 2;
assert esp.start == 4096;
assert esp.end == 208895;
assert computed.imageSize == 208929 * 512;

# "100%" fills the space up to the last usable sector
assert filledEsp.start == 4096;
assert filledEsp.end == 208862;
assert filledEsp.sizeBytes == 204767 * 512;
assert filledEsp.index == 2;
assert filled.imageSize == 106954752;

# a partition is aligned even when the previous one is tiny
assert (lib.elemAt aligned.partitions 0).end == 2049;
assert (lib.elemAt aligned.partitions 1).start == 4096;

# equal priorities are ordered by name
assert map (x: x.name) ordered.partitions == [ "aaa" "zzz" ];

# impossible layouts are rejected
assert !overflow.success;
assert !noSize.success;

pkgs.runCommand "test-layout" { } "touch $out"

# Builds one filesystem image per partition that has a filesystem.
#
# One derivation for all partitions for now. Splitting them would let Nix cache
# each filesystem separately, at the cost of more wiring.
{ pkgs }:
{ partitions, sourceDateEpoch }:
let
  inherit (pkgs) lib;

  calls = lib.concatMapStringsSep "\n" (p: ''
    merge_tree "$TMPDIR/tree-${toString p.index}" ${lib.escapeShellArgs (map toString p.contents)}
    mkfs_partition ${toString p.index} ${p.filesystem.type} \
      ${lib.escapeShellArg p.filesystem.label} ${p.uuid} ${toString p.sizeBytes} \
      "$TMPDIR/tree-${toString p.index}"
  '') (lib.filter (p: p.filesystem != null) partitions);
in
pkgs.runCommand "libretoy-filesystems" {
  nativeBuildInputs = with pkgs; [ dosfstools e2fsprogs exfatprogs mtools coreutils ];
  SOURCE_DATE_EPOCH = toString sourceDateEpoch;
} ''
  mkdir -p $out
  source ${./filesystems.sh}
  ${calls}
''

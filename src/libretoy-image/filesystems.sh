#!/usr/bin/env bash
# Creates one filesystem image per partition. Sourced from filesystems.nix,
# which appends one `merge_tree`/`mkfs_partition` pair per partition.
set -euo pipefail
export TZ=UTC

# Merges the configured directory trees into one, so that `contents` behaves
# like a single tree. Duplicate files are an error, shared directories are not.
merge_tree() {
  local dest=$1
  shift
  mkdir -p "$dest"
  [ $# -gt 0 ] || return 0

  local list="$TMPDIR/merged-paths"
  local tree dupes
  : > "$list"
  for tree in "$@"; do
    ( cd "$tree" && find . -mindepth 1 ! -type d -printf '%P\n' ) >> "$list"
  done

  dupes=$(LC_ALL=C sort "$list" | LC_ALL=C uniq -d)
  if [ -n "$dupes" ]; then
    echo "libretoy: duplicate paths in contents:" >&2
    echo "$dupes" >&2
    exit 1
  fi

  for tree in "$@"; do
    cp -a "$tree"/. "$dest"/
    # Store paths are read-only; the next tree has to be able to merge into
    # shared directories.
    chmod -R u+w "$dest"
  done
  find "$dest" -exec touch -d "@$SOURCE_DATE_EPOCH" {} +
}

# Copies a tree into a FAT image with reproducible timestamps.
#
# `mcopy -s` walks the source in readdir order, which differs between builds,
# and `mmd` stamps the wall clock. So directories are created from a skeleton
# with fixed mtimes and files are inserted one by one in sorted order.
fill_vfat() {
  local img=$1 tree=$2
  [ -n "$(ls -A "$tree")" ] || return 0

  local skel="$TMPDIR/skel-$RANDOM"
  mkdir -p "$skel"
  ( cd "$tree" && find . -mindepth 1 -type d -printf '%P\n' ) | LC_ALL=C sort |
    while read -r dir; do mkdir -p "$skel/$dir"; done
  find "$skel" -mindepth 1 -exec touch -d "@$SOURCE_DATE_EPOCH" {} +

  ( cd "$skel" && find . -mindepth 1 -type d -printf '%P\n' ) | LC_ALL=C sort |
    while read -r dir; do
      local parent
      parent=$(dirname "$dir")
      if [ "$parent" = "." ]; then
        mcopy -s -m -i "$img" "$skel/$dir" ::/
      else
        mcopy -s -m -i "$img" "$skel/$dir" "::$parent"
      fi
    done

  ( cd "$tree" && find . -mindepth 1 ! -type d -printf '%P\n' ) | LC_ALL=C sort |
    while read -r file; do mcopy -m -i "$img" "$tree/$file" "::/$file"; done
}

mkfs_partition() {
  local index=$1 type=$2 label=$3 uuid=$4 size=$5 tree=$6
  local img="$out/$index.img"

  # Pre-flight before anything is written: the tree must fit with room for
  # filesystem overhead. Without it a too-small ESP fails deep inside mcopy
  # with an opaque error. 95 % is conservative for FAT and ext.
  local tree_size
  tree_size=$(du -sb "$tree" | cut -f1)
  if [ "$tree_size" -ge $(( size * 95 / 100 )) ]; then
    echo "libretoy: partition $index ($label) tree needs $tree_size bytes, size is $size" >&2
    exit 1
  fi

  truncate -s "$size" "$img"

  case "$type" in
    vfat)
      # FAT has no UUID; the 32-bit volume id keeps builds reproducible.
      # The type follows the size: mkfs.fat derives FAT16 or FAT32 from the
      # cluster count, as the FAT specification defines.
      mkfs.fat -n "$label" --invariant -i "${uuid:0:8}" "$img" > /dev/null
      fill_vfat "$img" "$tree"
      ;;
    ext2 | ext4)
      mke2fs -q -t "$type" -L "$label" -U "$uuid" -d "$tree" "$img"
      ;;
    exfat)
      # mkfs.exfat cannot populate a filesystem; the schema rejects contents.
      mkfs.exfat -L "$label" -U "$uuid" "$img" > /dev/null
      ;;
    *)
      echo "libretoy: unsupported filesystem $type" >&2
      exit 1
      ;;
  esac
}

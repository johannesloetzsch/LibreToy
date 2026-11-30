#!/usr/bin/env bash
# Assembles the image: GPT, filesystems, then the BIOS boot chain.
# Expects layoutJson, grubDir, fsDir, imageName, stableName and
# SOURCE_DATE_EPOCH.
set -euo pipefail
export TZ=UTC

image="$out/$imageName.img"
stable="$out/$stableName.img"
mkdir -p "$out"
truncate -s "$(jq -r '.imageSize' "$layoutJson")" "$image"

# --- GPT -------------------------------------------------------------------
args=(--clear --disk-guid="$(jq -r '.diskGuid' "$layoutJson")")
while read -r index start end type label guid; do
  args+=(
    --new="$index:$start:$end"
    --typecode="$index:$type"
    --change-name="$index:$label"
    --partition-guid="$index:$guid"
  )
done < <(jq -r '.partitions[] | "\(.index) \(.start) \(.end) \(.type) \(.label) \(.guid)"' "$layoutJson")
sgdisk "${args[@]}" "$image" > /dev/null

# --- filesystems -----------------------------------------------------------
while read -r index start; do
  dd if="$fsDir/$index.img" of="$image" bs=512 seek="$start" conv=notrunc status=none
done < <(jq -r '.partitions[] | select(.filesystem != null) | "\(.index) \(.start)"' "$layoutJson")

# --- BIOS boot chain -------------------------------------------------------
# boot.img only contributes its first 440 bytes; the partition table and the
# 0x55AA signature live behind them.
bbp=$(jq -r '.partitions[] | select(.type == "EF02") | .start' "$layoutJson")
bbpEnd=$(jq -r '.partitions[] | select(.type == "EF02") | .end' "$layoutJson")

coreSize=$(stat -c %s "$grubDir/bios/core.img")
coreSectors=$(( (coreSize + 511) / 512 ))
bbpSectors=$(( bbpEnd - bbp + 1 ))
if [ "$coreSectors" -gt "$bbpSectors" ]; then
  echo "libretoy: core.img needs $coreSectors sectors, the BIOS boot partition has $bbpSectors" >&2
  exit 1
fi

dd if="$grubDir/bios/boot.img" of="$image" bs=1 count=440 conv=notrunc status=none
# Two NOPs at 0x66 enable the fix-up that makes boot.img use drive 0x80.
printf '\220\220' | dd of="$image" bs=1 seek=102 conv=notrunc status=none
dd if="$grubDir/bios/core.img" of="$image" bs=512 seek="$bbp" conv=notrunc status=none

le64() { local i; for i in 0 1 2 3 4 5 6 7; do printf "\\x$(printf '%02x' $(( ($1 >> (8 * i)) & 0xff )))"; done; }
le16() { local i; for i in 0 1; do printf "\\x$(printf '%02x' $(( ($1 >> (8 * i)) & 0xff )))"; done; }

# boot.img reads the LBA of core.img from offset 0x5C (92).
le64 "$bbp" | dd of="$image" bs=1 seek=92 conv=notrunc status=none

# The blocklist at offset 500 of core.img's first sector says where the rest
# of core.img lives: the sector after the first one, for coreSectors - 1.
blocklist=$(( bbp * 512 + 500 ))
le64 $(( bbp + 1 )) | dd of="$image" bs=1 seek="$blocklist" conv=notrunc status=none
le16 $(( coreSectors - 1 )) | dd of="$image" bs=1 seek=$(( blocklist + 8 )) conv=notrunc status=none

# --- checks ----------------------------------------------------------------
if ! sgdisk -v "$image" | grep -q "No problems found"; then
  sgdisk -v "$image" >&2
  echo "libretoy: sgdisk reports problems" >&2
  exit 1
fi

# --- build product ---------------------------------------------------------
# The stable name is a hard link: the store holds the bytes once, and the
# artefact is still a plain file (no symlink to resolve).
ln "$image" "$stable"

# Gradient (and Hydra) list downloadable artefacts from this file.
mkdir -p "$out/nix-support"
printf 'file img %s\nfile img %s\n' "$image" "$stable" > "$out/nix-support/hydra-build-products"

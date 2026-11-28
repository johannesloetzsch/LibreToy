# Computes the GPT layout of an image: where every partition starts and ends.
#
# Pure: takes the evaluated `libretoy.image.partitions` and the optional total
# size, returns the resolved layout. Everything is in 512-byte sectors except
# `imageSize` and `sizeBytes`.
{ lib }:
{
  partitions,
  size ? null,
}:
let
  sectorSize = 512;
  alignment = 2048; # 1 MiB, in sectors
  reservedAtEnd = 33; # backup partition entries (32 sectors) + header (1)

  alignUp = sectors: ((sectors + alignment - 1) / alignment) * alignment;
  toSectors = bytes: (bytes + sectorSize - 1) / sectorSize;

  sorted = lib.sort (a: b: a.priority < b.priority)
    (lib.mapAttrsToList (name: p: p // { inherit name; }) partitions);

  percentual = lib.any (p: builtins.isString p.size) sorted;

  totalSectors = size / sectorSize;
  lastUsable = totalSectors - reservedAtEnd - 1;

  fold = acc: p:
    let
      start = alignUp acc.cursor;
      sectors = if builtins.isString p.size then lastUsable + 1 - start else toSectors p.size;
      end = start + sectors - 1;
    in
    {
      cursor = end + 1;
      entries = acc.entries ++ [
        {
          inherit (p) name label type filesystem contents;
          inherit start end;
          sizeBytes = sectors * sectorSize;
        }
      ];
    };

  result = builtins.foldl' fold { cursor = alignment; entries = [ ]; } sorted;
  requiredSectors = result.cursor + reservedAtEnd;
in
if size == null && percentual then
  throw "libretoy: image size is required if a partition uses a percentage"
else if size != null && size != totalSectors * sectorSize then
  throw "libretoy: image size ${toString size} is not a multiple of ${toString sectorSize}"
else if size != null && requiredSectors > totalSectors then
  throw "libretoy: partitions need ${toString (requiredSectors * sectorSize)} bytes but the image is only ${toString size} bytes"
else
  {
    imageSize = if size == null then requiredSectors * sectorSize else size;
    partitions = lib.imap1 (index: e: e // { inherit index; }) result.entries;
  }

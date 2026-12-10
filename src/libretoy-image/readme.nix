# Mechanik für Image-README (teilbar). Inhalt wird vom Aufrufer/Repo geliefert.
{ pkgs, lib }:
{
  config,
  text ? null,
  path ? "/libretoy/README",
  title ? "Info / README",
}:
let
  entries =
    let
      lines = lib.splitString "\n" config.bootloader.grubConfig;
      menuLines = builtins.filter (l: builtins.match "^[[:space:]]*menuentry[[:space:]].*" l != null) lines;
      clean = l:
        let m = builtins.match "^[[:space:]]*menuentry[[:space:]]+\"([^\"]*)\".*" l;
        in if m == null then null else builtins.head m;
    in lib.filter (x: x != null) (map clean menuLines);

  partLines = map (p:
    let fs = if p.filesystem == null then "raw" else p.filesystem.type;
    in "- ${p.label} (${p.type}, ${fs})"
  ) (lib.attrValues config.partitions);

  defaultText = lib.concatStringsSep "\n" ([
    "${config.name} ${config.variant} ${config.version}"
    ""
    "Purpose: LibreToy boot image (self-describing)."
    "Built for: manual flash + boot test / debugging."
    ""
    "Boot entries:"
  ] ++ (if entries == [] then [ "- (none parsed from grubConfig)" ] else map (e: "- ${e}") entries) ++ [
    "- ${title}"
    ""
    "Partitions:"
  ] ++ (if partLines == [] then [ "- (none)" ] else partLines) ++ [
    ""
    "Notes:"
    "- This README is generated from image config at build time."
    "- For repo-specific intent/features, provide custom readme text."
    ""
  ]);

  finalText = if text == null then defaultText else text;
  file = pkgs.writeText "libretoy-image-readme" finalText;
  espDir = pkgs.runCommand "libretoy-readme-esp" { } ''
    mkdir -p "$out$(dirname ${path})"
    cp ${file} "$out${path}"
  '';
  grubEntry = ''

menuentry "${title}" {
  insmod fat
  insmod part_gpt
  search --file ${path} --set=root
  clear
  cat ${path}
  echo ""
  echo "Press ESC to return to menu."
  sleep --interruptible 300
}
'';
in
{
  inherit file espDir grubEntry finalText path title;
}

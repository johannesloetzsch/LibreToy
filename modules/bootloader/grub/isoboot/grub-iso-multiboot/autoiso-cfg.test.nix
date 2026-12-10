# Tests for the vendored autoiso.cfg. Collected by checks/default.nix.
#
# Checked in Nix instead of the shell, because the patterns contain `${...}`
# and `''`, which would need double escaping inside a shell script.
{ pkgs }:
let
  inherit (pkgs) lib;

  text = import ./autoiso.cfg.nix {
    autoisoExtra = ''set linux_extra="$linux_extra rd.systemd.mount-extra=/dev/disk/by-uuid/$rootuuid:/run/isodata"'';
  };
  empty = import ./autoiso.cfg.nix { };
in
assert lib.hasInfix "Copyright (C) 2023  Marcelo Politzer Couto" text;
assert lib.hasInfix "Vendored from grub-iso-multiboot" text;
assert lib.hasInfix "libretoy:" text;

# The single local change: append the inherited value, do not overwrite it.
assert lib.hasInfix ''set linux_extra="$langset $linux_extra"'' text;

# The image-specific block is spliced in, and before the export that the
# syslinux parser picks up.
assert lib.hasInfix ''rd.systemd.mount-extra=/dev/disk/by-uuid/$rootuuid'' text;
assert lib.hasInfix "rd.systemd.mount-extra"
  (lib.head (lib.splitString "export linux_extra" text));
assert !(lib.hasInfix "rd.systemd.mount-extra" empty);

# Nix escaping must not leak into the rendered script.
assert lib.hasInfix "\${indent}\${iso_path}" text;
assert !(lib.hasInfix "''" text);

pkgs.runCommand "test-autoiso-cfg" { } ''
  touch $out
''

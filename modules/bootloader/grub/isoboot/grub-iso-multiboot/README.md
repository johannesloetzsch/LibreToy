# grub-iso-multiboot (vendored)

Upstream: <https://github.com/mpolitzer/grub-iso-multiboot>
Revision: `cd01b5c066080ab821d50bfbd61a568f3dc2a68f`

`autoiso.cfg` scans a device for ISO files and creates one GRUB menu entry per
ISO, choosing between `loopback.cfg`, `isolinux.cfg` and a plain kernel line.
It is a small, readable piece of GRUB script that solves the part of ISO
booting that is easy to get wrong — and it is the reason this project does not
have to hand-roll per-distribution menu entries. Thank you, Marcelo Politzer
Couto.

## Files

| File | Origin |
|---|---|
| `default.nix` | LibreToy module: puts both scripts on the ESP and adds two menu entries |
| `autoiso.cfg.nix` | `boot/grub/script/autoiso.cfg`, vendored with one local change |
| `linux-extra.nix` | renders `libretoy.image.bootloader.{linuxExtra,kernelParams}` into GRUB lines |
| `patched-grub.nix` | the two GRUB packages with the patch applied |
| `syslinux-linux-extra.patch` | `001-add-linux-extra-to-syslinux.diff`, taken verbatim |
| `LICENSE` | upstream `LICENSE`, GNU GPL version 2 |

## Copyright

- `autoiso.cfg`: Copyright (C) 2023 Marcelo Politzer Couto,
  Copyright (C) 2010 Free Software Foundation, Inc.
- The GPL header inside `autoiso.cfg` is inherited from GRUB and names
  GPL-3.0-or-later. The file is distributed with grub-iso-multiboot under the
  GNU GPL version 2 — that is what `LICENSE` says. The inherited header is
  kept verbatim rather than "corrected"; this note is the clarification.
- `syslinux-linux-extra.patch`: same project, same license.

## Local changes

Both changes exist so that a stock ISO can receive kernel arguments without
touching its own configuration files.

1. **`syslinux-linux-extra.patch`** — one line in
   `grub-core/lib/syslinux_parse.c` (`write_entry`) that appends
   `$linux_extra` to every `linux` line the syslinux parser generates. Stock
   GRUB offers no way at all to add kernel arguments to an ISO's own isolinux
   menu: the parser only reproduces the ISO's `append` line. With the patch,
   `linux_extra` is a generic channel for every isolinux/syslinux ISO.
   Without it the only remaining option is the `iso_path` hack — smuggling
   kernel arguments through a variable that the foreign config happens to
   interpolate unquoted — which breaks as soon as upstream quotes the value.
2. **`autoiso.cfg.nix`** — in `isolinux_iso_entry`, the inherited
   `linux_extra` is appended instead of overwritten
   (`set linux_extra="$langset $linux_extra"`). Upstream starts from
   `$langset` only, which would discard the arguments that
   `libretoy.image.bootloader` exported before the script ran.
3. **`autoiso.cfg.nix`** — `autoisoExtra` is spliced in just before
   `export linux_extra`, at the only point where `$device`, `$iso_path` and
   `$rootuuid` are known. The default mounts the ISO, because NixOS'
   systemd-initrd cannot use `findiso`.

Everything else is upstream.

## Two entries

`default.nix` keeps the unmodified upstream release available
(fetched with `fetchFromGitHub`, known to work for some distributions) and adds
the vendored development next to it. The vendored entry is first and is the
default; the upstream one carries "original" in its menu title.

## Diffing against upstream

`autoiso.cfg.nix` evaluates to the script itself, so it can be printed and
compared without building anything:

```sh
nix eval --raw --impure --expr \
  'import ./modules/bootloader/grub/isoboot/grub-iso-multiboot/autoiso.cfg.nix' > .tmp/autoiso.cfg
diff -u .tmp/grub-iso-multiboot/boot/grub/script/autoiso.cfg .tmp/autoiso.cfg
```

The only differences are the vendoring note and the line marked "libretoy:".
The `''${...}` escaping is Nix syntax and does not appear in the output.

## Pinning the patched GRUB

Building GRUB is the expensive part of an image build. The flake exposes the
patched packages via `lib.grubPatched` (and a `gcroot` link-farm), so they can
be kept as a gc-root and reused:

```sh
nix build .#lib.grubPatched.gcroot --out-link result_grub-patched
```

The `gcroot` output is a `linkFarm` — a directory of symlinks to both GRUB
variants — so one root holds both. `.tmp/` is gitignored, so the root never
ends up in a commit.

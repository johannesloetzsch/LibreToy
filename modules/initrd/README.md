# Initrd variants

Three implementations live here, side by side. They must stay interchangeable
from the image module's point of view.

## Contract

Every variant module takes `{ pkgs }` and returns a derivation with:

```text
$out/libretoy/boot/bzImage
$out/libretoy/boot/initrd
$out/libretoy/boot/kernel-params   one line, space separated, `-append` ready
```

and an attribute `kernelParams` (string) with the same value as
`kernel-params`. The image module renders the GRUB entry from that attribute;
it never reads the file back (no import-from-derivation).

`checks/live-contract.nix` enforces the file layout and the attribute/file
equality for every variant and profile.

## Variants

| Module | Stage 1 | Status |
|---|---|---|
| `busybox.nix` | static busybox `init` | working; shell on tty1/ttyS0 |
| `systemd-live.nix` | NixOS-generated systemd stage 1 | working; reference implementation |
| `lean-systemd.nix` | `systemdMinimal` + hand-written units | working; independent cross-check |

Every variant takes `{ pkgs, profile ? "base", firmware ? null }` and is
combined with every profile from `profiles.nix`:

| Profile | Contents | Purpose |
|---|---|---|
| `base` | keyboard modules only | keyboard baseline (D21) |
| `iwlwifi` | + USB storage, vfat, Intel WLAN | middle column of the matrix |
| `full` | all loadable modules + referenced firmware | debug/comparison, not the deliverable |

`full` shares one `fullTree` across the three implementations, so they are
compared on identical modules and firmware.

## Rules

- No feature work before the contract check is green.
- No variant-specific knowledge in `modules/libretoy/live/`; it consumes the
  contract only.
- Old `modules/initrd/{default,hardware,network,libretoy-service}.nix` are the
  pre-v0.1.0 installer path. They stay until a name conflict forces a decision.

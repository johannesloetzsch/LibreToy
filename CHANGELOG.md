# Changelog

Notable changes per release. Each entry says what changed for the people who use
a stick, and whether updating is worth it.

## 0.4.0-PoC {#v0-4-0-poc}

Proof of concept — not the later final 0.4.0.

### Added {#v0-4-0-poc-added}

- **3x3 test matrix** in the GRUB menu: three initrd implementations
  (`lean-busybox`, `lean-systemd`, `nixos-systemd`) × three hardware profiles
  (`base`, `iwlwifi`, `full-hw`). It shows which combination boots, which tools
  exist and which drivers and firmware work on real machines. A `README` menu
  entry and one `/README` per initrd explain the matrix.
- **Interactive debugging**: serial console and SDL on screen at the same time
  via tmux in all non-base profiles, plus `libretoy-hardware-debug` and
  `libretoy-tmux-debug` for read-only facts in `/run`.
- **Networking**: ethernet + DHCP everywhere; NetworkManager, `nmcli`, `nmtui`,
  D-Bus and `wpa_supplicant` in `iwlwifi`/`full-hw`. In Busybox, udev is started
  so NM manages every non-loopback device.
- **Checks for the whole matrix**: BIOS/UEFI boot, GRUB entry selection and an
  interactive shell command, plus static initrd-content and README/hostname
  checks.

### Updating {#v0-4-0-poc-updating}

No migration needed, but the stick must be rewritten to get the new GRUB
entries. This PoC image is substantially larger than 0.3.0.

## 0.3.0 {#v0-3-0}

### Added {#v0-3-0-added}

- **`image-full` is under development**
  - [x] A tiny initrd with root shell is available.
  - [x] 3 different implementations (`lean-busybox`, `lean-systemd`, `nixos-systemd`) are being evaluated.
  - [x] For now only the `base` profile is available.
  - [ ] `iwlwifi` (including minimal hardware support for network and storage + tooling) and `full-hw` are still under testing.
- **QEMU run-checks** via `mkQemuRunTest` and `mkBiosUefiRunTest`
  - BIOS/UEFI boot checks select a GRUB entry, assert the selected entry, and prove an interactive shell command.
- **Minimal user documentation** finished: a guided path from a fresh stick to
  booting images — installation, adding images, booting and configuration.

### Changed {#v0-3-0-changed}

- Check layout clarified by purpose (`unit-*`, `static-*`, `run-*`); obsolete deprecated boot checks removed.
- Patched GRUB exposed via `lib.grubPatched` (including `gcroot`) instead of a top-level package.

## 0.2.0 {#v0-2-0}

### Added {#v0-2-0-added}

- support for **NIXOS** live-images and other **systemd-boot** based images:
  The patched syslinux parser passes `$linux_extra` through to syslinux and
  LibreToy hands it the `rd.systemd.mount-extra` mounts.
    - **`libretoy.bootloader.autoisoExtra`**: splicing extra lines into the
      generated GRUB entries.
- **Documentation** site: built with **mkdocs** from the same repository
    - a step-by-step **installation guide** for image-minimal
- **Stable artifact file name** next to the versioned one: the artifact carries
  both `LibreToy-minimal.img` and `LibreToy-minimal-<version>.img`, so download
  links can use the stable name and stay valid across releases.

### Updating {#v0-2-0-updating}

Nothing breaks. A stick written with 0.1.0 keeps working; rewriting it only
brings systemd-boot support with the new option it required and the additional
stable file name for build artifacts.

## 0.1.0 {#v0-1-0}

### Changed {#v0-1-0-changed}

- **`mkLibreToyImage` replaces disko as the builder.** The image is computed from
  the declarative configuration — partition table, filesystems, bootloader. It
  is smaller, builds faster and is fully under the project's control.
- **`grub-iso-multiboot` is vendored** and ported to Nix; there is no external
  dependency left.
- **The boot menu shows the name, variant and version** of the image it started.

### Removed (breaking) {#v0-1-0-removed-breaking}

- **image-full is not built any more.** The pre-v0.1.0 proof of concept shipped a
  second variant with kernel, initrd and `libretoy-live`, which prepared the
  stick at runtime. 0.1.0 ships image-minimal only: the bootloader, grown to the
  device size on the host. Images are copied onto the stick from a host.
- **`libretoy-dd` and `libretoy-resize` are not adapted** to the new builder.
  They will return in a planned future release together with a clean
  `libretoy-live`.

### Updating {#v0-1-0-updating}

A stick written with 0.1.0 or later works as before. If you used the proof of
concept and relied on `libretoy-live` or on `libretoy-dd`, keep that stick until
the tools are ported: 0.1.0 cannot prepare a stick at runtime.

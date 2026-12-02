# Changelog

Notable changes per release. Each entry says what changed for the people who use
a stick, and whether updating is worth it.

## 0.2.0

### Added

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

### Updating

Nothing breaks. A stick written with 0.1.0 keeps working; rewriting it only
brings systemd-boot support with the new option it required and the additional
stable file name for build artifacts.

## 0.1.0

### Changed

- **`mkLibreToyImage` replaces disko as the builder.** The image is computed from
  the declarative configuration — partition table, filesystems, bootloader. It
  is smaller, builds faster and is fully under the project's control.
- **`grub-iso-multiboot` is vendored** and ported to Nix; there is no external
  dependency left.
- **The boot menu shows the name, variant and version** of the image it started.

### Removed (breaking)

- **image-full is not built any more.** The pre-v0.1.0 proof of concept shipped a
  second variant with kernel, initrd and `libretoy-live`, which prepared the
  stick at runtime. 0.1.0 ships image-minimal only: the bootloader, grown to the
  device size on the host. Images are copied onto the stick from a host.
- **`libretoy-dd` and `libretoy-resize` are not adapted** to the new builder.
  They will return in a planned future release together with a clean
  `libretoy-live`.

### Updating

A stick written with 0.1.0 or later works as before. If you used the proof of
concept and relied on `libretoy-live` or on `libretoy-dd`, keep that stick until
the tools are ported: 0.1.0 cannot prepare a stick at runtime.

# Glossary {#section-glossary}

| Term | Definition |
| --- | --- |
| BBP | BIOS boot partition, required by GRUB in BIOS mode. |
| Catalog | The flake module that holds the images as URL and hash. |
| Distribution (distro) | A Linux or other OS distribution whose images the stick boots. Both spellings are used. |
| El Torito | The specification by which firmware boots from optical media: a boot catalog inside the ISO 9660 image points to the BIOS and UEFI boot images. LibreToy does not use it so far: it mounts images over loopback and starts the bootloader configuration found inside them. |
| ESP | EFI system partition, FAT-formatted, read by the firmware. |
| image-full | A LibreToy image that carries, in addition to the contents of image-minimal, a kernel and an initrd on the ESP, plus a GRUB entry that boots them. Today that lands in a shell; preparing the stick from there is the next slice. |
| image-minimal | A LibreToy image of minimal size. It carries only the bootloader, not the LibreToy customization (kernel and initrd). |
| Initrd | The early userspace environment. In the full image it boots a shell; the guided installer is a later slice. |
| ISO image | A target distribution image on an ISO 9660 filesystem. |
| JSON layer | The versioned user configuration the partitioning is derived from. |
| Kernel parameters | The arguments the kernel gets, stored as one file (`kernel-params`) next to kernel and initrd. The image renders them into its GRUB entry; `-append` can use the same file. |
| LibreToy | A free replacement for the core functionality of Ventoy, built reproducibly with Nix. |
| LibreToy image | An image built with `mkLibreToyImage`. The project publishes two of them as build artifacts: image-minimal and image-full. |
| `libretoy-apply` | Turns the configuration into an idempotent state on the stick: repartitioning, catalog installation and a rebuilt bootloader. Called by `libretoy-dd` on the host and by `libretoy-live` on the target. |
| `libretoy-config` | Reads and edits the configuration document, on the host, in `libretoy-live` or through a web app; it writes the file that `libretoy-apply` consumes. |
| `libretoy-dd` | The host-side counterpart of `libretoy-live`: writes a LibreToy image to the device and applies the configuration. Current name; the tool will be renamed to `libretoy-flash`. |
| `libretoy-live` | Runs on the target from the full image. Planned: read or update the configuration and hand the stick to `libretoy-apply`. Today it is a shell with a marker. |
| Loopback boot | Starting an image from a file without unpacking it. |
| Marker | A fixed string a booted system prints once it reached a defined state (`LIBRETOY-LIVE-READY`). The boot checks wait for it on the serial console instead of sleeping. |
| `mkLibreToyImage` | The builder behind every LibreToy image: it evaluates the image configuration, checks its assertions and produces the image. Defined in `src/libretoy-image/default.nix`. |
| Repartitioning | Changing the partitions on the stick while keeping some existing partitions. |
| Target distribution image | An image the stick boots, such as Debian netinst or NixOS minimal; copied by the user or loaded from the catalog. |

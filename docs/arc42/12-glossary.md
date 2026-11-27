# Glossary {#section-glossary}

| Term | Definition |
| --- | --- |
| LibreToy | A free replacement for the core functionality of Ventoy, built reproducibly with Nix. |
| Minimal image | The deliverable that carries the boot partition and the bootloader, without kernel and initrd. |
| Full image | The deliverable with kernel and initrd; the recommended way. |
| Installer entry | The bootloader entry that starts the initrd. |
| Initrd | The early userspace environment, here the installer. |
| Catalog | The flake module that holds the images as URL and hash. |
| JSON layer | The versioned user configuration the partitioning is derived from. |
| Repartitioning | Changing the partitions on the stick without writing it anew. |
| Loopback boot | Starting an image from a file without unpacking it. |
| BBP | BIOS boot partition, required by GRUB in BIOS mode. |
| ESP | EFI system partition, FAT-formatted, read by the firmware. |
| Template | A shipped example configuration. |

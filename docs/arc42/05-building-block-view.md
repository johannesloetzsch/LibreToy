# Building Block View {#section-building-block-view}

## Whitebox Overall System {#_whitebox_overall_system}

| Building block | Responsibility |
| --- | --- |
| JSON layer + disko module | Turns the user's declarative configuration into the partitioning used both at build time and on the device. |
| `libretoy-bootloader` | Generates the GRUB configuration and the boot menu. |
| `libretoy-dd` | Writes an image to the device and grows the minimal image to the device size from the host. |
| `libretoy-repartition` | Repartitions the stick on the device. |
| `modules/images` | Holds the image catalog (URL and hash) and places images on the stick. |
| Installer | Boots, repartitions, downloads images, evaluates flakes. Shipped as kernel and initrd, or as an ISO image. |
| Deliverables | The minimal image and the full image. |

<!-- Level 2 follows when the building blocks are specified. -->

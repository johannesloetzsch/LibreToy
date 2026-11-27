# Deployment View {#section-deployment-view}

## Infrastructure Level 1 {#_infrastructure_level_1}

| Element | Task |
| --- | --- |
| Build machine | Nix, flakes and disko produce the image. |
| Distribution | Hashes and signatures are published in the repository; the images themselves are hosted wherever the distributor puts them. |
| Host | Writes the image to the device; for the minimal image, `libretoy-dd` writes and grows it in one call. |
| Stick | Carries the boot partition and, next to it, the images with their configurations and templates. |
| Target machine | The firmware starts the stick; the images run there. |

The partition layout is the user's decision. A BIOS boot partition and an EFI
partition are required, both with a configurable size. In many cases a single
FAT partition for bootloader, kernel, initrd and images is enough. The
filesystem of the image partition is a configuration option as well.

A persistent system on the remaining space is not part of LibreToy. LibreToy
delivers the installer image, the bootloader and the module that abstracts
disko; the contents of a root partition come from the NixOS-based
distributions that use it.

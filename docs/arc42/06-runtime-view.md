# Runtime View {#section-runtime-view}

## Build a deliverable {#_build_a_deliverable}

1. The user writes the declarative JSON configuration, or starts from a shipped template.
2. The disko module turns it into the partitioning plan.
3. disko builds the image; the bootloader configuration and the catalog images are placed on it.

## Write a stick {#_write_a_stick}

1. The full image is written to the device with any tool of the user's choice.
2. The minimal image is written and grown to the device size by a single `libretoy-dd` call on the host.

## Boot an image {#_boot_an_image}

1. The firmware, BIOS or UEFI, starts GRUB.
2. GRUB offers the images found on the stick as boot options.
3. The user picks one; GRUB starts it by loopback.

## Start the installer {#_start_the_installer}

1. The user picks the LibreToy installer entry; kernel and initrd start.
2. The initrd opens a shell that offers three options:
   1. repartition the stick according to the JSON configuration on the stick,
   2. download an image from the catalog by URL and hash, or
   3. evaluate the current upstream flake and set up a NixOS system.

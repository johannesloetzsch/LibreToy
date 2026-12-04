# Adding Images

The following steps assume that the [installation](installation.md) was completed
successfully.

[Supported Distributions](../support/README.md) will list the tested images of
each distribution, and which tips we have for other images.

Not every image can read every filesystem: the image's initrd has to understand
the partition it is stored on. The declarative methods take care of that and
always use a suitable partition. With a manual copy you have to check what your
image supports. If in doubt, use vfat: it is supported by most images, but vfat
cannot hold a file larger than 4 GiB.

## Manual Copy

You can copy images with the file manager of your operating system or from the
command line.

### From the File Manager

Open the stick's data partition and copy the images onto it. The `iso` folder is
the recommended place; the root of the partition works as well.

<!-- TODO: screenshot of the stick's data partition in a file manager. -->

### From the Command Line

`DEVICE` and `PART` are the stick and its data partition from the
[installation](installation.md#create-and-format-the-data-partition).
`ISO_DIR` is the directory on your machine that holds the images.

```bash
DEVICE=/dev/sdb   # your stick, as found in the installation
PART=3            # the data partition
MOUNTPOINT=/mnt
ISO_DIR=~/Downloads

sudo mount "${DEVICE}${PART}" "$MOUNTPOINT"
sudo mkdir -p "${MOUNTPOINT}/iso"
sudo cp "$ISO_DIR"/*.iso "${MOUNTPOINT}/iso/"
sync
sudo umount "$MOUNTPOINT"
```

`/iso` is the recommended place for images; GRUB also finds them in the root of
the partition. `/mnt` is usually free — if something is already mounted there,
pick another empty directory. `sync` and `umount` make sure nothing is still in
flight when the stick is unplugged.

??? example "What is on the partition"

    Before `umount`, the directory holds the images you copied:

    ```console
    $ ls "$MOUNTPOINT/iso"
    debian-amd64-netinst.iso  nixos-minimal.iso
    ```

## Declarative, from the Catalog

Two more ways are in development. They will share as much code as possible:

- **on-stick download** — pick images from the catalog on the stick itself,
  after booting the full image.
- **flash-time copy** — `libretoy-flash` writes the images while flashing.

Building images at build time already works:
[Using the Builder in Other Projects](../technical/image-artifacts.md#using-the-builder-in-other-projects).

## Next

[**Booting**](booting.md){ .md-button }

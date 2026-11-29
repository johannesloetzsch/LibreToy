# LibreToy


Bootable USB creator — Like Ventoy, but 100% open source

![logo](./docs/img/LibreToy.png)


Stable: <a href="https://gradient.c3d2.de/project/libretoy/task/stable"><img src="https://gradient.c3d2.de/api/v1/tasks/libretoy/stable/badge" alt="Gradient"></a>
Main: <a href="https://gradient.c3d2.de/project/libretoy/task/main"><img src="https://gradient.c3d2.de/api/v1/tasks/libretoy/main/badge" alt="Gradient"></a>

## Installation

### Using prebuild bootloader (Recommended, using CI-build)

1. Download [`LibreToy*.img`](https://gradient.c3d2.de/api/v1/tasks/libretoy/stable/entry-point-downloads?eval=packages.x86_64-linux.image-minimal&filename=LibreToy-minimal-0.1.0.img)
2. Copy the image to $DEVICE (`dd if=LibreToy*.img of=$DEVICE bs=4M`)


<!--
### Using Nix (build from scratch)

```bash
sudo nix run .#libretoy-dd $DEVICE
```

This will:
1. build `LibreToy-minimal-*.img`
2. copy `LibreToy-minimal-*.img` to `$DEVICE`
3. run `libretoy-repartition` (using free space of `$DEVICE` as defined in disko.nix)
-->

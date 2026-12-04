# Booting

You have [installed](installation.md) LibreToy and [added images](images.md).
This page shows how to start the computer from the stick.

## Start the Computer from the Stick

- Plug the stick in and switch the computer on.
- While it starts, press the boot menu key — **F12** on most machines. The key
  is only active for a moment; if you miss it, restart and try again.
- If the stick is not in that list, open the firmware setup instead (**F2**,
  ESC, …) and change the boot order.
- **Secure Boot must be off.** LibreToy is not signed, so the firmware refuses
  to start the stick while Secure Boot is on.

When it works, the LibreToy menu appears and lists the images on the stick.

<!-- TODO: screenshot of the expected result (the LibreToy menu). -->

## If It Does Not Start

| Symptom | Cause | Fix |
|---|---|---|
| The stick is missing from the boot menu | [UEFI](https://en.wikipedia.org/wiki/UEFI) or [legacy BIOS](https://en.wikipedia.org/wiki/BIOS) boot mode, or USB boot disabled | try the other boot mode; enable USB boot in the firmware setup |
| The firmware reports a security error | [Secure Boot](https://en.wikipedia.org/wiki/UEFI#Secure_Boot) | turn Secure Boot off in the firmware setup |
| The LibreToy menu is empty | the images are not where LibreToy looks for them | put them into the `iso` folder — see [Adding Images](images.md) |
| An image starts but does not finish booting | the image cannot read the partition ([initrd](https://en.wikipedia.org/wiki/Initial_ramdisk), filesystem) | try vfat, or check [Supported Distributions](../support/README.md) |

## Next

[**Configuration**](configuration.md){ .md-button }

---
title: How it works — technical documentation
description: The boot chain on BIOS and UEFI, how images are started, and what the images contain
---

# How It Works

This section explains technical details of how LibreToy works. For user
documentation, see [Getting Started](../usage/getting_started.md); for
architecture decisions, see [arc42](../arc42/README.md).

The three pages below cover the boot process from start to finish: how
LibreToy boots, and how it then boots images:

- [Minimal and Full Image](image-artifacts.md) — a general, easy-to-follow
  overview of the boot process and how it differs between the LibreToy variants.
- [Booting LibreToy](boot-chain.md) — how every image built with
  `mkLibreToyImage` starts on both UEFI and legacy BIOS, up to the LibreToy
  bootloader, and what that required in the implementation of `mkLibreToyImage`.
- [Booting from LibreToy into Images](boot-methods.md) — how the bootloader
  starts an image, and what LibreToy adds to GRUB for that.

# Context and Scope {#section-context-and-scope}

## Business Context {#_business_context}

| Partner | Exchange |
| --- | --- |
| Upstream (nixpkgs, disko, `grub-iso-multiboot`) | Components at build time. |
| Build, done by the CI or by the user | Builds an image from the sources. |
| User who flashes | Writes an image to a stick, either self-built or a published artifact, and boots images from it. |
| Distribution mirrors | Supply the ISO files; LibreToy references them by URL and hash. |
| NixOS-based distributions (InfOS, yoloOS, nixos-genode-hybrid) | Supply the contents of a root partition; receive the installer image, the bootloader and the disko abstraction module. |

Hashes and signatures come from the maintainers, not from the CI or the
distributor. Whoever uses a published artifact instead of building it should verify
it against the maintainers' hashes and signatures, so the distributor does not
have to be trusted.

## Technical Context {#_technical_context}

| Channel | What flows |
| --- | --- |
| Firmware, BIOS or UEFI | Starts GRUB. |
| Stick as a block device | Images, configurations and templates. |
| Network in the initrd | Images from the catalog and the current upstream flake. |
| Host operating system | The image is written to the device; the minimal image is grown there. |
| Target machine | The started images run there. |

## Scope {#_scope}

LibreToy is not a distribution. It hosts no ISOs and keeps no persistent system
on the stick. The contents of a root partition come from the NixOS-based
distributions that use it.

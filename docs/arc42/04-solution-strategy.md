# Solution Strategy {#section-solution-strategy}

LibreToy is built on NixOS and flakes: one codebase describes the system, and
builds are reproducible.

1. **Two deliverables from one codebase.** The full image — kernel and initrd
   included — is the default. The minimal image carries the bootloader only, is
   an official deliverable, and is grown to the device size from the host after
   copying.
2. **disko builds, a dedicated solution repartitions.** disko produces the
   deliverables. Repartitioning on the device is not covered by disko and is
   done by a separate solution, fed from a simpler JSON format that also drives
   the build.
3. **GRUB boots the images.** GRUB with `grub-iso-multiboot` starts copied
   images by loopback, and can be extended with further mechanisms.
4. **The installer entry.** A dedicated boot entry lets the user boot an
   existing image, repartition the stick, or download systems from the catalog —
   at every boot, and under the user's control.
5. **The catalog is a flake module.** The initrd evaluates the current upstream
   flake to reach it.

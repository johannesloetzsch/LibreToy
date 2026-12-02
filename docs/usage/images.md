# Adding Images

<!--
Intro: LibreToy starts images as they are; in almost all cases nothing has to be
converted first. The one restriction that matters is the filesystem of the
partition the image is stored on: depending on the distribution, the image may
or may not find itself there. Details and per-distribution notes:
support/README.md.
-->

## Manual Copy

<!--
The way Ventoy users know: put the files on the stick. No catalog, no integrity
check, works with any LibreToy stick.
-->

### From the File Browser

<!-- TODO: screenshot of the stick's data partition in a file manager. -->

### From the Command Line

<!--
The commands from usage/installation.md (mount, mkdir /iso, cp, sync, umount)
move here; installation.md keeps a link. /iso is the recommended place, the root
of the partition works as well.
-->

## Declarative, from the Catalog

<!--
Advantages over Ventoy, in the order given:
1. declarative configuration at all, with its consequences — easy to use,
   catalogs as trust anchor (hash chain), reproducible setups, what one wants
   for many systems out of a single source of truth;
2. the configuration is designed so that a frontend per runtime stays cheap.
-->

| Mechanism | When and where | Who | How you use it | Integrity | Updates |
|---|---|---|---|---|---|
| imperative: manual copy | any time, from any host that mounted the partition | anyone | a file manager or a shell | none | only manual |
| **declarative:** on-stick download | after boot, on the target system | anyone | the menu on the stick[^1] | verified against a pinned hash | from the catalog[^2] |
| **declarative:** flash-time copy | while flashing, on the host | Nix users | `libretoy-dd` | verified against a pinned hash | from the catalog[^2] |
| **declarative:** nix build | at build time, on the build machine | Nix users and developers | a Nix expression | verified against a pinned hash | from the catalog[^2] |

[^1]: Only with the full image, and still in development — see
    [Minimal and Full Image](../technical/image-artifacts.md).

[^2]: The catalog is maintained upstream. Once implemented, new versions arrive
    either on the stick (full image) or by running `libretoy-dd` again —
    re-flashing is idempotent.

<!-- Below: usage/configuration.md for the three declarative mechanisms. -->

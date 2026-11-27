# Architecture Constraints {#section-architecture-constraints}

## Technical Constraints {#_technical_constraints}

| Constraint | Explanation |
| --- | --- |
| NixOS and flakes | The system and both deliverables are Nix builds. |
| disko at build time | Its format bounds what the JSON layer can express: one partition may take `100%`, the remaining space cannot be split proportionally. |
| GRUB with `grub-iso-multiboot` | Bounds which images boot today; further mechanisms are planned. |
| BIOS and UEFI | The boot layout must satisfy both. |
| Secure Boot is disabled | The stick is not signed, and machines with Secure Boot enabled are out of scope. An own key would have to be distributed and would allow bypassing Secure Boot; disabling it is the honest way. |
| USB mass storage as a block device | Images are written raw to the device. |
| Linux with Nix as host for the minimal image | Writing and growing it is only supported there. |
| Any common operating system as host for the full image | Writing needs a `dd` equivalent; the choice per system is documented. |
| Any host can add images once the stick is flashed | The image partition is readable by common systems. |
| ISOs are not redistributed | Only URL and hash; licensing stays with the distribution. |

## Organizational Constraints {#_organizational_constraints}

| Constraint | Explanation |
| --- | --- |
| Free software, 100 % open source | The project is a free replacement, not a wrapper around proprietary parts. |
| Distribution through Git and CI | Hashes and signatures are published in the repository. |

## Conventions {#_conventions}

| Convention | Explanation |
| --- | --- |
| One NixOS module per concern, scripts as `writeShellApplication`, pinned inputs | Keeps the repository consistent and the builds reproducible. |

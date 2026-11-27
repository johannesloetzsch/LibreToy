# Cross-cutting Concepts {#section-concepts}

## Configuration format {#_configuration_format}

The configuration has several parts, each implemented by its own NixOS module.
The two most important are partitioning and images. It carries a version field
bound to the LibreToy version — major and minor of semantic versioning — so the
format can evolve without making existing sticks unusable.

## Reproducibility and trust {#_reproducibility_and_trust}

Flake inputs are pinned. The images in the catalog are pinned as well, by hash,
but not necessarily as flake inputs. Published hashes and signatures decouple
the trust from the CI system and from where the images are hosted. A downloaded
image whose hash does not match aborts.

## Destructive operations {#_destructive_operations}

Writing and repartitioning destroy data. Both

- warn and ask for confirmation, unless `--force` is given,
- check that the target is a USB stick, unless `--force` is given.

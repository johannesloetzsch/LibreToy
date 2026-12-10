# LibreToy

Multiboot USB — like Ventoy, but declarative.

A stick that boots the images you copy onto it — described once and rebuilt
identically, verifiable without non-reproducible blobs, written with the same
tool you use for any other distribution.
[About LibreToy](docs/usage/about.md)

![logo](./docs/img/LibreToy.png)

Stable: <a href="https://gradient.c3d2.de/project/libretoy/task/stable"><img src="https://gradient.c3d2.de/api/v1/tasks/libretoy/stable/badge" alt="Gradient"></a>
Main: <a href="https://gradient.c3d2.de/project/libretoy/task/main"><img src="https://gradient.c3d2.de/api/v1/tasks/libretoy/main/badge" alt="Gradient"></a>

The full image is work in progress. At the moment different implementations of building the initrd for `libretoy-live` are evaluated. Shell access works, but the payload of `libretoy-live` (even minimal tooling and drivers) is not yet available.

## Start Here

[Getting Started](docs/usage/getting_started.md) — install LibreToy and put the
first images on a stick.

## Learn More

- [About](docs/usage/about.md) — what LibreToy is and what it does differently
- [Getting Started](docs/usage/getting_started.md) — the three steps from a
  fresh stick to a booting one
- [How It Works](docs/technical/README.md) — the boot process and the two image
  variants

## Contribute

[Contributing](docs/contributing/README.md) — testing, issues, and code.

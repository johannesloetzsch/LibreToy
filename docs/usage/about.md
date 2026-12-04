---
title: About
description: How LibreToy differs from Ventoy, and what is available today
---

# About LibreToy

LibreToy is a 100% free alternative to Ventoy: **a stick that boots the images you copy
onto it**.

It is built for reproducibility: builds can be repeated, and hashes and
signatures can be published. So you can check what you run, no matter who built
it — and there are **no non-reproducible binary blobs**, every part can be built
from source.

**No installer script with root permissions is required.** You stay in control:
write the image with a tool of your choice (e.g. [Rufus](https://rufus.ie/),
`cp`, [`dd`](https://man7.org/linux/man-pages/man1/dd.1.html), …) — the same one
you use for any other distribution.

## What LibreToy does differently from Ventoy

- a **declarative configuration** — describe the stick instead of filling it by hand
- a minimal image, and a full one that prepares the stick on first boot
- a catalog with an integrity check for the images
- a **reproducible build** you can check against its sources — **no hidden binary
  blobs**

## Offline capable, but with an updatable catalog

LibreToy is a **multiboot USB** and an **ISO booter**: one stick carries many
images, and the menu starts them as files — no unpacking, no reformatting. On
top of that comes the **catalog**: a curated list where every entry brings its
URL and hash.

[netboot.xyz](https://netboot.xyz) is the closest relative — the same catalog
idea, but as a netboot loader: menus and images are fetched over the network
at boot, so the stick is only a bootloader. LibreToy keeps the images on the
stick: nothing is fetched while booting — **fully offline capable**.

- **No network at boot** required. The stick works on a machine without network,
  once it was written.
- **What you verify is what runs.** The bytes that boot are the bytes on the
  stick; no server can swap them in between.
- **No third-party trust at boot.** No certificate chain to a vendor's server,
  no dependency on its availability.
- **Updates when you choose.** The catalog can be refreshed over the network —
  as an explicit step, not as a prerequisite for booting.

The minimal image is built today. The full image and the catalog are planned.

## Next

[**Get Started**](getting_started.md){ .md-button }

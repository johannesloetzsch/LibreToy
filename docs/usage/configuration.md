# Configuration

LibreToy is highly customizable:

- **which images** are on it — instead of [copying images by hand](images.md):
    - apply a declarative JSON or Nix configuration
    - use a WebUI or TUI to guide you through the configuration
- **which partitions** it has
- **which boot entries** it offers

The same configuration is meant to work at three moments — while building, while
flashing, and on the stick itself.

Only building is available today:
[Using the Builder in Other Projects](../technical/image-artifacts.md#using-the-builder-in-other-projects).

The other two are planned: `libretoy-flash` prepares a described stick on the
host while flashing, and `libretoy-live` adds images on the stick itself.

## Next

Before you update an existing stick or choose a version for a new one, take a
look at the changelog.

[**Changelog**](../../CHANGELOG.md){ .md-button }

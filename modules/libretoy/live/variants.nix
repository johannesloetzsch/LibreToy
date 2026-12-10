# The boot variants of the live image.
#
# One kernel for all of them; each variant contributes an initrd and its own
# kernel parameters. The first entry is the GRUB default.
#
# Every implementation is combined with every hardware profile from
# `modules/initrd/profiles.nix`. Progress stays visible in the GRUB menu:
# `<implementation>-<profile>`, e.g. `lean-busybox-base`. `base` is the
# keyboard baseline (D21) and therefore the default entry.
{ pkgs }:
let
  implementations = [
    {
      name = "lean-busybox";
      module = ../../initrd/busybox.nix;
    }
    {
      name = "nixos-systemd";
      module = ../../initrd/systemd-live.nix;
    }
    {
      name = "lean-systemd";
      module = ../../initrd/lean-systemd.nix;
    }
  ];

  # Derived from the profile set, so adding a profile extends the matrix.
  # profileNames = builtins.attrNames (import ../../initrd/profiles.nix { inherit pkgs; });
  # Only base for now; keep other profiles available (iwlwifi/full) without activating.
  profileNames = [ "base" ];
in
builtins.concatMap
  (impl:
    map
      (profile: {
        name = "${impl.name}-${profile}";
        title = "LibreToy live ${impl.name} (${profile})";
        initrd = import impl.module { inherit pkgs profile; };
      })
      profileNames)
  implementations

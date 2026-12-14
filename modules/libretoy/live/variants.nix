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
  # base first (default/GRUB order), then iwlwifi, then full-hw.
  profileNames = [ "base" "iwlwifi" "full-hw" ];

  # Non-base profiles share the debug/interactive tool set. `ncurses` provides
  # the terminfo database that tmux/systemd tools need; the rest are diagnostic
  # tools for the tmux debug collection (deliberately generous).
  extraToolsFor = profile: implName:
    if profile == "base" then [ ]
    else [
      pkgs.gptfdisk
      pkgs.util-linux
      # `rfkill` (used by the debug summary) only lives in the `bin` output.
      pkgs.util-linux.bin
      pkgs.networkmanager
      pkgs.dbus
      pkgs.wpa_supplicant
      pkgs.tmux
      pkgs.glibcLocalesUtf8
      pkgs.ncurses
      pkgs.procps
      pkgs.psmisc
      pkgs.strace
      pkgs.file
      pkgs.pciutils
      pkgs.usbutils
    ] ++ pkgs.lib.optional (implName == "lean-busybox") (
      # Only the Busybox initrd lacks udev. NetworkManager needs it to
      # initialize ethernet/WLAN (without it: REASON 71, strictly unmanaged).
      # systemd implementations already ship udev; adding it there would
      # collide on sbin/udevadm and inflate their initrds.
      pkgs.systemdMinimal
    );

  # Single source for the 3x3 README text (GRUB entry and initrd filesystem).
  readmeLines = import ./readme.nix { inherit (pkgs) lib; };
in
# Outer=profile, inner=implementation: keeps all base entries first (stable GRUB
# indices for existing base checks), then iwlwifi entries.
builtins.concatMap
  (profile:
    map
      (impl:
        let
          name = "${impl.name}-${profile}";
        in
        {
          inherit name;
          title = "LibreToy live ${impl.name} (${profile})";
          initrd = import impl.module {
            inherit pkgs profile name;
            extraTools = extraToolsFor profile impl.name;
            readme = (pkgs.lib.concatStringsSep "\n" (readmeLines { entry = name; }));
          };
        })
      implementations)
  profileNames

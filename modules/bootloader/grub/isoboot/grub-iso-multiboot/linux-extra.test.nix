# Tests for linux-extra.nix. Collected by checks/default.nix.
{ pkgs }:
let
  render = (import ./linux-extra.nix { inherit (pkgs) lib; }) {
    linuxExtra = ''
      set linux_extra="console=ttyS0,115200"
      set linux_extra="$linux_extra rd.systemd.mount-extra=/dev/vdb:/run/isodata"
    '';
    kernelParams = [
      "i8042.nomux=1"
      "i8042.reset=1"
    ];
  };

  cfg = pkgs.writeText "linux-extra.cfg" render;

  # Nothing configured: no `export` of an unset variable, no output at all.
  empty = pkgs.writeText "linux-extra-empty.cfg" ((import ./linux-extra.nix { inherit (pkgs) lib; }) {
    linuxExtra = "";
    kernelParams = [ ];
  });
in
pkgs.runCommand "test-linux-extra" { } ''
  grep -qF 'set linux_extra="console=ttyS0,115200"' ${cfg}
  grep -qF 'set linux_extra="$linux_extra rd.systemd.mount-extra=/dev/vdb:/run/isodata"' ${cfg}

  # The high-level option adds blank line, comment and expansion.
  grep -qF '# libretoy.image.bootloader.kernelParams = [ "i8042.nomux=1" "i8042.reset=1" ]' ${cfg}
  grep -qF 'set linux_extra="$linux_extra i8042.nomux=1 i8042.reset=1"' ${cfg}

  grep -qx 'export linux_extra' ${cfg}

  test ! -s ${empty}

  touch $out
''

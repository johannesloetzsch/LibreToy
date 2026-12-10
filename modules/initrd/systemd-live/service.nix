# The LibreToy live shell: one service per console, one target that starts
# them. The marker `LIBRETOY-LIVE-READY` is printed before the shell is
# exec'd, so a serial log can prove the shell started.
{ pkgs, ... }:
let
  shell = pkgs.writeShellScript "libretoy-shell" ''
    echo LIBRETOY-LIVE-READY
    exec ${pkgs.bash}/bin/bash -i
  '';

  # TODO(decision): two units today, one per console. Whether this should be
  # one writer that serves several terminals is not decided yet.
  mkShellService = { description, tty, term, vtDisallocate ? false }:
    {
      inherit description;
      serviceConfig = {
        Type = "simple";
        StandardInput = "tty-force";
        StandardOutput = "tty";
        StandardError = "tty";
        ExecStart = "/libretoy-shell";
        TTYPath = tty;
        TTYReset = "yes";
        TTYVHangup = "yes";
        Restart = "no";
      } // (if vtDisallocate then { TTYVTDisallocate = "yes"; } else { });
      environment = {
        TERM = term;
        HOME = "/root";
      };
    };
in
{
  # A store path in `ExecStart` is not enough: the script has to exist *inside*
  # the initrd, otherwise systemd cannot exec it and the unit fails silently.
  boot.initrd.systemd.contents."/libretoy-shell".source = shell;

  boot.initrd.systemd.services = {
    "libretoy-tty1" = mkShellService {
      description = "LibreToy live shell on tty1";
      tty = "/dev/tty1";
      term = "linux";
      vtDisallocate = true;
    };
    "libretoy-ttyS0" = mkShellService {
      description = "LibreToy live shell on ttyS0";
      tty = "/dev/ttyS0";
      term = "dumb";
    };
  };

  boot.initrd.systemd.targets."libretoy" = {
    description = "LibreToy live shell";
    requires = [ "sysinit.target" ];
    after = [ "sysinit.target" ];
    wants = [
      "libretoy-tty1.service"
      "libretoy-ttyS0.service"
    ];
  };
}

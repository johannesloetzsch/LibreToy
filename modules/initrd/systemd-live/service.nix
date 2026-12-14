# The LibreToy live shell: one service per console, one target that starts
# them. The marker `LIBRETOY-LIVE-READY` is printed before the shell is
# exec'd, so a serial log can prove the shell started.
{ pkgs, libretoyShellPackage ? null, ... }:
let
  shellPkg = if libretoyShellPackage != null then libretoyShellPackage
    else import ../libretoy-shell.nix { inherit pkgs; profile = "base"; fallbackShell = "${pkgs.bash}/bin/bash"; };

  shell = pkgs.writeShellScript "libretoy-shell" ''
    export PATH=/run/current-system/sw/bin:${pkgs.systemd}/bin:${pkgs.coreutils}/bin:${pkgs.util-linux}/bin:${pkgs.iproute2}/bin:${pkgs.ncurses}/bin:/bin:/sbin:$PATH
    export TERMINFO_DIRS=/ncurses/share/terminfo:${pkgs.ncurses}/share/terminfo:/lib/terminfo
    export SYSTEMD_PAGER=cat PAGER=cat XDG_RUNTIME_DIR=''${XDG_RUNTIME_DIR:-/run}
    echo LIBRETOY-LIVE-READY
    exec ${shellPkg}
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
        TERMINFO_DIRS = "/ncurses/share/terminfo:${pkgs.ncurses}/share/terminfo:/lib/terminfo";
        SYSTEMD_PAGER = "cat";
        PAGER = "cat";
      };
    };
in
{
  # A store path in `ExecStart` is not enough: the script has to exist *inside*
  # the initrd, otherwise systemd cannot exec it and the unit fails silently.
  boot.initrd.systemd.contents."/libretoy-shell".source = shell;
  # Evidence collector for the tmux blank-screen blocker (best-effort).
  boot.initrd.systemd.contents."/libretoy-tmux-debug".source =
    pkgs.writeShellScript "libretoy-tmux-debug"
      (import ../tmux-debug.nix { } + "\nlibretoy_tmux_debug\n");
  # The wrapper execs `shellPkg` by store path at runtime, so that path must
  # be present in the stage1 initrd store too.
  boot.initrd.systemd.storePaths = [ shellPkg ];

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

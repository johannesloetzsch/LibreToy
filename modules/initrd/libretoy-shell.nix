# Default interactive shell for LibreToy initrd variants.
#
# Exposed as a configurable "shell package" (store path script). Backends
# place/exec it; the default provides a debug-friendly tmux session for
# iwlwifi/full when tmux mode is explicitly enabled.
#
# tmux mode is enabled by kernel cmdline `libretoy.tmux=1` or QEMU fw_cfg
# `opt/libretoy.tmux` == "1". fw_cfg needs the qemu_fw_cfg kernel module loaded
# first (it is a module in the pinned kernel); the check loads it best-effort.
# Default is OFF (plain shell) so e2e/flake checks stay stable. In tmux mode:
# tty1 attaches to the `libretoy` session (SDL),
# serial ttys stay plain shell so the run-tool can send `tmux send-keys`.
#
# Usage:
#   libretoy-shell             # interactive shell (auto tmux attach on tty1 when enabled)
#   libretoy-shell --tmux-setup  # create detached tmux session early + emit marker (idempotent)
{ pkgs, profile ? "base", command ? "", fallbackShell ? "/bin/sh", attachViaPty ? false }:
let
  # busybox starts its tty1 shell directly on the Linux VC (/dev/tty1). tmux
  # draws nothing there even though plain writes work; util-linux `script`
  # gives it a PTY and copies the output to tty1 (verified in KVM). systemd
  # keeps the direct attach (works there) and does not need the wrapper.
  tmuxAttach = if attachViaPty then
    "if command -v script >/dev/null 2>&1; then script -q -c 'tmux -u attach -t libretoy' /dev/null; else tmux -u attach -t libretoy; fi"
  else
    "tmux -u attach -t libretoy";

  defaultCommand =
    if profile == "base" then ''
      if [ "''${1:-}" = "--tmux-setup" ]; then exit 0; fi
      exec ${fallbackShell} -i
    '' else ''
      # fw_cfg is exposed by the qemu_fw_cfg kernel module. The pinned kernel
      # ships it as a module, so reading the sysfs path can fail even when QEMU
      # passed `opt/libretoy.tmux=1` (exactly what we saw in KVM). Load it
      # best-effort, then accept either by_name layout. Diagnosis goes to a
      # file, never to serial, so the default (tmux off) boot stays quiet.
      libretoy_tmux_fw_cfg_value() {
        _dbg=/run/libretoy-tmux-fwcfg.log
        mkdir -p /run 2>/dev/null || true
        {
          echo "sysfs_before=$( [ -d /sys/firmware/qemu_fw_cfg ] && echo present || echo missing )"
          if [ ! -d /sys/firmware/qemu_fw_cfg ]; then
            if command -v modprobe >/dev/null 2>&1; then
              modprobe qemu_fw_cfg >/dev/null 2>&1 || true
            fi
            echo "modprobe=$(command -v modprobe 2>/dev/null || echo missing)"
            if [ ! -d /sys/firmware/qemu_fw_cfg ]; then
              for _ko in \
                /lib/modules/*/kernel/drivers/firmware/qemu_fw_cfg.ko* \
                /modules/kernel/drivers/firmware/qemu_fw_cfg.ko*
              do
                [ -f "$_ko" ] || continue
                if command -v insmod >/dev/null 2>&1; then
                  insmod "$_ko" >/dev/null 2>&1 || true
                fi
                echo "insmod tried $_ko"
                [ -d /sys/firmware/qemu_fw_cfg ] && break
              done
            fi
          fi
          echo "sysfs_after=$( [ -d /sys/firmware/qemu_fw_cfg ] && echo present || echo missing )"
        } > "$_dbg" 2>&1 || true

        for _raw in \
          /sys/firmware/qemu_fw_cfg/by_name/opt/libretoy.tmux/raw \
          /sys/firmware/qemu_fw_cfg/by_name/opt/libretoy_tmux/raw
        do
          [ -r "$_raw" ] || continue
          _v=$(cat "$_raw" 2>/dev/null | tr -d '\0\r\n' || true)
          printf 'raw=%s value=%s\n' "$_raw" "$_v" >> "$_dbg" 2>/dev/null || true
          if [ -n "$_v" ]; then printf '%s' "$_v"; return 0; fi
        done
        return 1
      }

      libretoy_tmux_enabled() {
        grep -qw 'libretoy.tmux=1' /proc/cmdline 2>/dev/null && return 0
        [ "$(libretoy_tmux_fw_cfg_value 2>/dev/null)" = "1" ] && return 0
        return 1
      }

      libretoy_tmux_env() {
        export TERM=linux
        export SHELL=${fallbackShell}
        export HOME=/root
        export PATH="/run/current-system/sw/bin:/tools/bin:/bin:/sbin:/usr/bin:/usr/sbin:$PATH"
        mkdir -p /tmp /run
        # tmux needs a UTF-8 locale. Use locale archive when present (glibcLocalesUtf8).
        unset LC_ALL LC_CTYPE LC_MESSAGES LC_COLLATE LC_TIME LC_NUMERIC LANG
        _la=""
        for _cand in \
          /usr/lib/locale/locale-archive \
          /etc/locale/locale-archive \
          /run/current-system/sw/lib/locale/locale-archive \
          /tools/lib/locale/locale-archive \
          /lib/locale/locale-archive
        do
          [ -f "$_cand" ] && _la="$_cand" && break
        done
        if [ -z "$_la" ]; then
          for _cand in /nix/store/*glibc-locales*/lib/locale/locale-archive; do
            [ -f "$_cand" ] && _la="$_cand" && break
          done
        fi
        if [ -n "$_la" ]; then
          export LOCALE_ARCHIVE="$_la"
          export LANG=C.UTF-8
        else
          export LANG=C
        fi
        # Parity with the working systemd variants (white-box debug): same
        # runtime dirs, pager and terminfo lookup for tmux and systemd tools.
        export TMPDIR=/tmp
        export XDG_RUNTIME_DIR=/run
        export TERMINFO_DIRS="/tools/share/terminfo:/ncurses/share/terminfo:${pkgs.ncurses}/share/terminfo:/lib/terminfo:/usr/share/terminfo"
        export SYSTEMD_PAGER=cat
        export PAGER=cat
      }

      # Best-effort tmux/tty evidence collection (see tmux-debug.nix).
      libretoy_tmux_debug() {
        for _dbg in /bin/libretoy-tmux-debug /libretoy-tmux-debug; do
          if [ -x "$_dbg" ]; then "$_dbg" >/dev/null 2>&1 || true; break; fi
        done
      }

      if [ "''${1:-}" = "--tmux-setup" ]; then
        if ! libretoy_tmux_enabled; then
          exit 0
        fi
        _src="cmdline"
        if ! grep -qw 'libretoy.tmux=1' /proc/cmdline 2>/dev/null; then _src="fw_cfg"; fi
        if ! command -v tmux >/dev/null 2>&1; then
          echo "WARN: LIBRETOY-TMUX-SKIP reason=tmux-not-found src=$_src path=$PATH" >&2
          exit 0
        fi
        libretoy_tmux_env
        echo "DEBUG: libretoy-tmux setup start src=$_src tty=$(tty 2>/dev/null || echo unknown) locale_archive=''${LOCALE_ARCHIVE:-none} lang=''${LANG:-unset} term=''${TERM:-unset} tmux=$(command -v tmux 2>/dev/null || echo missing)" >&2
        if tmux -u has-session -t libretoy 2>/dev/null; then
          echo "DEBUG: libretoy-tmux session already exists" >&2
          libretoy_tmux_debug
          echo "LIBRETOY-TMUX-READY"
          exit 0
        fi
        printf '%s\n' 'set -g default-terminal "screen"' > /run/libretoy-tmux.conf
        if tmux -u -f /run/libretoy-tmux.conf new-session -d -s libretoy -x 200 -y 50 ${fallbackShell} -i >/tmp/tmux.out 2>/tmp/tmux.err; then
          # Make PATH/locale explicit for future panes/windows in this tmux server.
          tmux -u set-environment -g PATH "$PATH" >/dev/null 2>&1 || echo "WARN: tmux set-environment PATH failed" >&2
          tmux -u set-environment -g HOME "$HOME" >/dev/null 2>&1 || true
          tmux -u set-environment -g LANG "$LANG" >/dev/null 2>&1 || true
          tmux -u set-environment -g TERM screen >/dev/null 2>&1 || true
          tmux -u set-environment -g SHELL "$SHELL" >/dev/null 2>&1 || true
          tmux -u set-environment -g TERMINFO_DIRS "$TERMINFO_DIRS" >/dev/null 2>&1 || true
          tmux -u set-environment -g TMPDIR "$TMPDIR" >/dev/null 2>&1 || true
          tmux -u set-environment -g XDG_RUNTIME_DIR "$XDG_RUNTIME_DIR" >/dev/null 2>&1 || true
          if [ -n "''${LOCALE_ARCHIVE:-}" ]; then
            tmux -u set-environment -g LOCALE_ARCHIVE "$LOCALE_ARCHIVE" >/dev/null 2>&1 || true
          else
            tmux -u set-environment -gu LOCALE_ARCHIVE >/dev/null 2>&1 || true
          fi
          echo "DEBUG: libretoy-tmux session created pid=$(tmux -u display-message -p '#{pid}' 2>/dev/null || echo '?')" >&2
          # Collect evidence once the pane exists (env, terminfo, tty, capture).
          libretoy_tmux_debug
          echo "LIBRETOY-TMUX-READY"
          exit 0
        fi
        _rc=$?
        echo "WARN: LIBRETOY-TMUX-FAIL rc=$_rc src=$_src locale_archive=''${LOCALE_ARCHIVE:-none} lang=''${LANG:-unset}" >&2
        [ -s /tmp/tmux.err ] && echo "WARN: tmux stderr: $(tail -n 5 /tmp/tmux.err | tr '\n' ' ' | sed 's/ *$//')" >&2
        [ -s /tmp/tmux.out ] && echo "WARN: tmux stdout: $(tail -n 5 /tmp/tmux.out | tr '\n' ' ' | sed 's/ *$//')" >&2
        libretoy_tmux_debug
        exit 0
      fi

      # Always provide UTF-8 locale env for iwlwifi/full shells so manual `tmux`
      # works even without tmux debug mode.
      libretoy_tmux_env

      _libretoy_tmux_mode=0
      if libretoy_tmux_enabled; then _libretoy_tmux_mode=1; fi

      _ttyname=$(tty 2>/dev/null || echo unknown)
      if [ "$_libretoy_tmux_mode" = 1 ] && command -v tmux >/dev/null 2>&1; then
        case "$_ttyname" in
          /dev/ttyS*|/dev/hvc*|/dev/ttyAMA*)
            # Serial stays plain shell: e2e/run-tool protocol remains stable.
            # Agent can still drive the SDL session via: tmux -u send-keys -t libretoy '...' C-m
            export TERM=dumb
            exec ${fallbackShell} -i
            ;;
        esac

        echo "DEBUG: libretoy-tmux attach tty=$_ttyname locale_archive=''${LOCALE_ARCHIVE:-none} lang=''${LANG:-unset} tmux=$(command -v tmux 2>/dev/null || echo missing)" >&2
        libretoy_tmux_debug
        # Session is normally created early by boot hook; attach here.
        # Fallback: create-or-attach if hook missed.
        ${tmuxAttach} 2>/tmp/tmux-attach.err || tmux -u new-session -A -s libretoy 2>/tmp/tmux.err || {
          echo "WARN: tmux attach/create failed, falling back to shell tty=$_ttyname rc=$?" >&2
          [ -s /tmp/tmux-attach.err ] && echo "WARN: tmux attach: $(tail -n 5 /tmp/tmux-attach.err | tr '\n' ' ' | sed 's/ *$//')" >&2
          [ -s /tmp/tmux.err ] && echo "WARN: tmux create: $(tail -n 5 /tmp/tmux.err | tr '\n' ' ' | sed 's/ *$//')" >&2
          exec ${fallbackShell} -i
        }
        # After tmux detaches/exits, fall back to plain shell.
        echo "WARN: tmux session ended on $_ttyname, falling back to plain shell" >&2
        exec ${fallbackShell} -i
      fi

      export TERM=''${TERM:-linux}
      exec ${fallbackShell} -i
    '';
  text = if command != "" then command else defaultCommand;
in
pkgs.writeScript "libretoy-shell" ''
  #!/bin/sh
  ${text}
''

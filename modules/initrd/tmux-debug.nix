# Extensive tmux/tty debug collection for the blank-screen blocker.
#
# Goal: explain why `tmux` on the VGA console shows only a cursor although
# input reaches the pane. The script runs inside the initrd (busybox ash) and
# writes every record to three places so it is visible even when the VT is
# hijacked by a non-rendering tmux:
#
#   /run/libretoy-tmux-debug.log   (full log, readable later)
#   /dev/ttyS0                     (serial console)
#   /dev/kmsg                      (kernel log, survives VT switches)
#
# Every `emit` is best-effort: a missing device must never abort collection.
{ }:
''
libretoy_tmux_debug() {
  _log=/run/libretoy-tmux-debug.log
  mkdir -p /run /tmp 2>/dev/null || true
  : > "$_log" 2>/dev/null || true

  _emit() {
    printf '%s\n' "$*" >> "$_log" 2>/dev/null || true
    [ -w /dev/ttyS0 ] && printf '%s\n' "$*" > /dev/ttyS0 2>/dev/null || true
    [ -w /dev/kmsg ] && printf '<6>LIBRETOY-TMUXDBG: %s\n' "$*" > /dev/kmsg 2>/dev/null || true
  }

  _run() {
    _label="$1"; shift
    _emit "--- $_label"
    ( "$@" ) 2>&1 | while IFS= read -r _line; do _emit "  $_line"; done
  }

  _emit "=== LIBRETOY-TMUX-DEBUG-BEGIN $(date 2>/dev/null || echo '?') ==="
  _emit "shell=$$ tty=$(tty 2>/dev/null || echo unknown) uidl=$(id 2>/dev/null || echo unknown)"

  _emit "--- env"
  env 2>/dev/null | sort | while IFS= read -r _line; do _emit "  $_line"; done

  _emit "--- cmdline"
  tr '\0' ' ' < /proc/cmdline 2>/dev/null | while IFS= read -r _line; do _emit "  $_line"; done

  _run "uname" uname -a
  _run "stty-tty" stty -a
  _emit "--- stty-g"
  stty -g 2>&1 | while IFS= read -r _line; do _emit "  $_line"; done

  _emit "--- dev-list"
  ls -l /dev/tty[0-9]* /dev/ttyS* /dev/console /dev/vcs* /dev/vcsa* 2>&1 \
    | while IFS= read -r _line; do _emit "  $_line"; done

  _emit "--- consoles"
  { cat /proc/consoles 2>/dev/null || true; } \
    | while IFS= read -r _line; do _emit "  $_line"; done

  _emit "--- graphics"
  for _f in /sys/class/graphics/*/name /sys/class/graphics/*/virtual_size \
            /sys/class/graphics/*/bits_per_pixel /sys/class/graphics/*/state; do
    [ -e "$_f" ] || continue
    _emit "  $_f=$(cat "$_f" 2>/dev/null || echo '?')"
  done

  _emit "--- consoles-sysfs"
  for _f in /sys/class/vtconsole/*/name /sys/class/vtconsole/*/bind; do
    [ -e "$_f" ] || continue
    _emit "  $_f=$(cat "$_f" 2>/dev/null || echo '?')"
  done

  _emit "--- input"
  for _f in /sys/class/input/*/name; do
    [ -e "$_f" ] || continue
    _emit "  $_f=$(cat "$_f" 2>/dev/null || echo '?')"
  done

  _emit "--- modules"
  { cat /proc/modules 2>/dev/null || lsmod 2>/dev/null || true; } \
    | grep -E '^(atkbd|i8042|usbhid|hid|hid_generic|uinput|xhci|ehci|ohci|evdev|vt|fb|drm)' 2>/dev/null \
    | while IFS= read -r _line; do _emit "  $_line"; done

  _emit "--- terminfo"
  for _t in linux dumb xterm xterm-256color screen screen-256color; do
    if command -v infocmp >/dev/null 2>&1; then
      if infocmp "$_t" >/dev/null 2>&1; then _emit "  infocmp $_t=ok"; else _emit "  infocmp $_t=MISSING"; fi
    fi
  done
  _emit "  TERMINFO_DIRS=''${TERMINFO_DIRS:-unset} TERM=''${TERM:-unset}"

  _emit "--- tmux"
  if command -v tmux >/dev/null 2>&1; then
    _emit "  path=$(command -v tmux)"
    _run "tmux-V" tmux -V
    _run "tmux-ls" tmux -u list-sessions
    _run "tmux-show-env" tmux -u show-environment -g
    _run "tmux-show-options" tmux -u show-options -g
    _run "tmux-list-panes" tmux -u list-panes -a -F '#{session_name}:#{window_index}.#{pane_index} tty=#{pane_tty} dead=#{pane_dead} pid=#{pane_pid} cur=#{cursor_x},#{cursor_y} size=#{pane_width}x#{pane_height}'
    _run "tmux-capture" tmux -u capture-pane -p -t libretoy
    _run "tmux-info" tmux -u display-message -p -t libretoy '#{client_termname} #{client_width}x#{client_height} #{pane_tty} #{pane_current_command}'
  else
    _emit "  tmux not found"
  fi

  _emit "--- fds"
  { ls -l /proc/$$/fd 2>/dev/null || true; } \
    | while IFS= read -r _line; do _emit "  $_line"; done

  _emit "=== LIBRETOY-TMUX-DEBUG-END ==="
}
''

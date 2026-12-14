#!/bin/sh
# LibreToy network bring-up (plain DHCP; NetworkManager variants only use the
# hint mode of this script).
#
# The boot must never wait long for a DHCP server: on real hardware without a
# lease the shell prompt still has to appear quickly. Therefore `--boot` makes
# one short attempt (a lease is normally there within a second) and leaves a
# quiet retry loop in the background. If nothing works, tty1 gets a readable
# hint that explains how to retry by hand after plugging the cable in.
#
#   @SELF@ --boot     boot path: one quick attempt + quiet background retry
#   @SELF@            manual: bounded foreground retry, explains the result
#   @SELF@ --retry    quiet background retry only (used internally)
#   @SELF@ --nm-hint  print the NetworkManager hint on tty1 (NM variants)
#
# All output of the DHCP client goes to $LOG, never to ttyS0: the serial console
# is the machine-readable test channel and must not be interleaved with shell
# echo/command output. Only short `libretoy-net:` status lines go to ttyS0.

LOG=@LOG@
SER=${SER:-/dev/ttyS0}
TTY=${TTY:-/dev/tty1}
SELF=@SELF@
# Keep the caller's PATH: in the initrd only /busybox/bin matters, but a
# harness/host may provide tr/sleep from elsewhere. kmod first, like /init.
export PATH="/kmod/bin:/bin:/busybox/bin:/tools/bin${PATH:+:$PATH}"
mkdir -p /run 2>/dev/null || true
: >> "$LOG" 2>/dev/null || true

say() { echo "libretoy-net: $*" >> "$LOG" 2>/dev/null; echo "libretoy-net: $*" > "$SER" 2>/dev/null || true; }
quiet() { echo "libretoy-net: $*" >> "$LOG" 2>/dev/null; }

ip_global() { @IP@ -4 -o addr show scope global 2>/dev/null; }

# One DHCP round over all non-lo interfaces; stops at the first lease.
# $1 = fast (boot: <= ~3s/iface) | full (manual/retry: <= ~10s/iface)
try_round() {
  _found=0
  for i in /sys/class/net/*; do
    n=${i##*/}
    [ "$n" = "lo" ] && continue
    _found=1
    @IP@ link set "$n" up 2>/dev/null || true
    if [ "$1" = "fast" ]; then
      _t=3; _T=1
    else
      _t=5; _T=2
    fi
    if @UDHCPC@ -i "$n" -n -q -t "$_t" -T "$_T" -s /etc/udhcpc/default.script >> "$LOG" 2>&1; then
      say "ok iface=$n ip=$(@IP@ -4 -o addr show dev "$n" 2>/dev/null | tr '\n' ' ')"
      return 0
    fi
    quiet "udhcpc-failed iface=$n"
  done
  [ "$_found" -eq 0 ] && quiet "no-non-lo-iface"
  return 1
}

# Readable hint on tty1 (the VGA shell) plus one serial line for the logs.
hint_dhcp() {
  say "hint: no DHCP lease; manual retry: $SELF (see tty1)"
  {
    echo
    echo "=============================================================="
    echo " LibreToy - kein Netz / no DHCP lease obtained"
    echo "=============================================================="
    echo " Der Boot ist trotzdem nutzbar: diese Shell funktioniert."
    echo " Bitte Kabel/Link und DHCP-Server pruefen."
    echo
    echo " Nach dem Einstecken des Kabels DHCP neu starten:"
    echo
    echo "     $SELF"
    echo
    echo " Das laeuft im Vordergrund, endet nach ca. 1 Minute und"
    echo " zeigt, ob eine Adresse bezogen wurde."
    if [ "${1:-}" = "boot" ]; then
      echo
      echo " Ein automatischer Retry laeuft noch ca. 5 Minuten."
    fi
    echo
    echo " Details:  cat $LOG"
    echo " Pruefen:  ip -4 addr show scope global"
    echo "=============================================================="
    echo
  } > "$TTY" 2>/dev/null || true
}

# NetworkManager variants do DHCP themselves; only the hint is shared.
hint_nm() {
  say "hint: no IP via NetworkManager; see tty1"
  {
    echo
    echo "=============================================================="
    echo " LibreToy - kein Netz / no IP via NetworkManager"
    echo "=============================================================="
    echo " Der Boot ist trotzdem nutzbar: diese Shell funktioniert."
    echo " Kabel/Link pruefen, dann:"
    echo
    echo "     nmcli device status"
    echo "     nmcli device connect <iface>"
    echo "     nmtui                       # Dialog fuer Ethernet/WLAN"
    echo
    echo " DHCP-Fallback ohne NetworkManager:"
    echo "     $SELF"
    echo
    echo " Details:  cat $LOG  (udhcpc)"
    echo "=============================================================="
    echo
  } > "$TTY" 2>/dev/null || true
}

case "${1:-manual}" in
  --boot)
    say "start (boot) ifaces=$(ls /sys/class/net 2>/dev/null | tr '\n' ' ')"
    try_round fast && exit 0
    say "giving-up (boot, one quick attempt); background retry started"
    hint_dhcp boot
    # The unit stays active (oneshot + RemainAfterExit), so the child survives.
    "$SELF" --retry >/dev/null 2>&1 &
    exit 0
    ;;
  --retry)
    quiet "retry-start (background, max 5 min)"
    _i=0
    while [ "$_i" -lt 20 ]; do
      sleep 15
      _i=$((_i + 1))
      if try_round full; then
        say "ok (late) ip=$(ip_global | tr '\n' ' ')"
        echo "libretoy-net: ok (late) ip=$(ip_global | tr '\n' ' ')" > "$TTY" 2>/dev/null || true
        exit 0
      fi
    done
    quiet "retry-stop reason=no-offer elapsed=300s"
    exit 1
    ;;
  --nm-hint)
    hint_nm
    exit 0
    ;;
  *)
    say "start (manual) ifaces=$(ls /sys/class/net 2>/dev/null | tr '\n' ' ')"
    _r=0
    while [ "$_r" -lt 5 ]; do
      _r=$((_r + 1))
      try_round full && exit 0
      [ "$_r" -lt 5 ] && sleep 1
    done
    say "giving-up (manual) reason=no-offer attempts=5"
    hint_dhcp
    exit 1
    ;;
esac

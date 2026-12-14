# Short evidence command for QEMU run checks (avoid serial line-wrap).
{ lib, profile ? "base" }:
let
  isWlan = profile != "base";
in
if isWlan then ''
(
  mkdir -p /tmp /run
  k=0; ipn=0; w=0; d=0; fw=0; sg=0; nmr=0; nmd=0; nmm=0; dns=0; ntc=0; tmx=0; mp=0
  (lsmod 2>/dev/null || busybox lsmod 2>/dev/null) | busybox grep -q '^atkbd' && k=1 || true
  (ip -4 -o addr show scope global 2>/dev/null || busybox ip -4 -o addr show scope global 2>/dev/null) | busybox grep -q 'inet ' && ipn=1 || true
  modprobe iwlwifi >/dev/null 2>&1 || busybox modprobe iwlwifi >/dev/null 2>&1 || true
  (lsmod 2>/dev/null || busybox lsmod 2>/dev/null) | busybox grep -q '^iwlwifi' && w=1 || true
  # iwlwifi.ko was requested; module may or may not bind without device, but file must exist
  [ -n "$(ls /lib/modules/*/kernel/drivers/net/wireless/intel/iwlwifi/iwlwifi.ko* 2>/dev/null | head -1)" ] && mp=1 || true
  # firmware in right place: any usable iwlwifi blob. Use a shell glob with
  # `[ -f ]` instead of `find -type f`: the initrd's /lib/firmware entries are
  # symlinks into the store, which `find -type f` ignores (it does not follow
  # links), while `-f` resolves them and is still false for broken symlinks.
  for f in /lib/firmware/iwlwifi-*.ucode* /lib/firmware/iwlwifi-*.pnvm*; do
    [ -f "$f" ] && { fw=1; break; }
  done
  command -v sgdisk >/dev/null 2>&1 && sgdisk --version >/dev/null 2>&1 && sg=1 || true
  # T1: NM daemon running / connected via D-Bus
  nmcli -t -f RUNNING general 2>/dev/null | busybox grep -qx running && nmr=1 || true
  # T2: nmcli CLI<->daemon plausible output (device status works)
  nmcli -t -f DEVICE,TYPE,STATE device status >/run/e2e-nmd 2>&1 && busybox grep -q . /run/e2e-nmd && nmd=1 || true
  # T2b: every non-loopback device is actually managed by NM. This is the
  # regression behind REASON 71 / "strictly unmanaged" while nmr/nmd/dns/ntc
  # were still green. Device names differ (eth0 vs enp*), so count via sysfs.
  if command -v nmcli >/dev/null 2>&1; then
    total=0; managed=0
    for d in /sys/class/net/*; do
      dev="''${d##*/}"
      [ "$dev" = lo ] && continue
      total=$((total + 1))
      state=$(nmcli -g GENERAL.STATE device show "$dev" 2>/dev/null || true)
      case "$state" in
        unmanaged|"") ;;
        *) managed=$((managed + 1)) ;;
      esac
    done
    [ "$total" -gt 0 ] && [ "$total" -eq "$managed" ] && nmm=1 || true
  fi
  # T3: DNS proof (resolv.conf nameserver configured). External lookup is best-effort only
  # (QEMU usernet DNS forwarding depends on host; flaky in sandboxed/isolated runs).
  if busybox grep -q nameserver /etc/resolv.conf 2>/dev/null; then
    dns=1
    (getent hosts example.com >/run/e2e-dns 2>&1 || busybox nslookup example.com >/run/e2e-dns 2>&1 || nslookup example.com >/run/e2e-dns 2>&1) || true
  fi
  # T4: nmtui starts without "Could not contact NetworkManager" (non-interactive)
  # only meaningful when NM is running; avoids false-positive when NM is absent.
  command -v nmtui >/dev/null 2>&1 && nmtui --help >/dev/null 2>&1 || true
  if command -v nmtui >/dev/null 2>&1 && nmcli -t -f RUNNING general 2>/dev/null | busybox grep -qx running; then
    (TERM=xterm busybox timeout 2 nmtui </dev/null >/run/e2e-nt 2>&1 || true)
    if ! busybox grep -q "Could not contact NetworkManager" /run/e2e-nt 2>/dev/null; then ntc=1; fi
  fi
  # T5: tmux PTY attach path used on the SDL console. A detached session is
  # attached through `script -q -c ...` when script exists (Busybox initrd),
  # otherwise directly (systemd initrds). The echoed marker must reappear.
  if command -v tmux >/dev/null 2>&1; then
    tmux new-session -A -d -s libretoy-e2e 'echo LIBRETOY_TMUX_E2E_OK; sleep 1' >/dev/null 2>&1 || true
    if command -v script >/dev/null 2>&1; then
      TERM=screen script -q -c 'tmux -u attach -t libretoy-e2e' /dev/null </dev/null >/run/e2e-tmx 2>&1 || true
    else
      TERM=screen tmux -u attach -t libretoy-e2e </dev/null >/run/e2e-tmx 2>&1 || true
    fi
    busybox grep -q 'LIBRETOY_TMUX_E2E_OK' /run/e2e-tmx 2>/dev/null && tmx=1 || true
    tmux kill-session -t libretoy-e2e >/dev/null 2>&1 || true
  fi
  [ -f /libretoy-debug.done ] && d=1 || true
  command -v systemctl >/dev/null 2>&1 && sc=1 || sc=0
  command -v journalctl >/dev/null 2>&1 && jc=1 || jc=0
  echo "sc=$sc;jc=$jc;__E2E__k=$k;ip=$ipn;w=$w;mod=$mp;fw=$fw;sgdisk=$sg;nmr=$nmr;nmd=$nmd;nmm=$nmm;dns=$dns;ntc=$ntc;tmx=$tmx;dbg=$d;pwd=$(pwd)__"
)
'' else ''
(
  k=0; ipn=0; w=0; d=0; sc=0; jc=0
  (lsmod 2>/dev/null || busybox lsmod 2>/dev/null) | busybox grep -q '^atkbd' && k=1 || true
  (ip -4 -o addr show scope global 2>/dev/null || busybox ip -4 -o addr show scope global 2>/dev/null) | busybox grep -q 'inet ' && ipn=1 || true
  (lsmod 2>/dev/null || busybox lsmod 2>/dev/null) | busybox grep -q '^iwlwifi' && w=1 || true
  [ -f /libretoy-debug.done ] && d=1 || true
  command -v systemctl >/dev/null 2>&1 && sc=1 || sc=0
  command -v journalctl >/dev/null 2>&1 && jc=1 || jc=0
  echo "sc=$sc;jc=$jc;__E2E__k=$k;ip=$ipn;w=$w;dbg=$d;pwd=$(pwd)__"
)
''

#!/usr/bin/env bash
set -euo pipefail

# QEMU run-test runner (shared).
#
# Modes are selected by env parameters (no separate code paths per test type):
# - marker-only: boot image and wait for MARKER
# - GRUB + marker: EXPECTED_GRUB set -> select/assert GRUB entry, then wait for MARKER
# - GRUB + marker + shell: SHELL_CMD+EXPECT set -> after MARKER send command and poll for EXPECT
#
# Required env:
#   IMAGE QEMU FIRMWARE TIMEOUT_S MEMORY MARKER OUT
# Optional env:
#   FAIL_FAST_SILENCE_S=0 EXPECTED_GRUB="" GRUB_DOWNS=0 SHELL_CMD="" EXPECT=""
#   GRUB_STALL_S=45 PROMPT_TIMEOUT_S=30 SHELL_ATTEMPTS=3 SHELL_TIMEOUT_S=20
#   EARLY_SERIAL_S=30 NET_WAIT_S=0 NET_MODE=user
#   OVMF_CODE OVMF_VARS
: "${IMAGE:?}" "${QEMU:?}" "${FIRMWARE:?}" "${TIMEOUT_S:?}" "${MEMORY:?}" "${MARKER:?}" "${OUT:?}"

FAIL_FAST_SILENCE_S="${FAIL_FAST_SILENCE_S:-0}"
EXPECTED_GRUB="${EXPECTED_GRUB:-}"
GRUB_DOWNS="${GRUB_DOWNS:-0}"
SHELL_CMD="${SHELL_CMD:-}"
EXPECT="${EXPECT:-}"
GRUB_STALL_S="${GRUB_STALL_S:-45}"
PROMPT_TIMEOUT_S="${PROMPT_TIMEOUT_S:-30}"
SHELL_ATTEMPTS="${SHELL_ATTEMPTS:-3}"
SHELL_TIMEOUT_S="${SHELL_TIMEOUT_S:-20}"
BACKSTOP_S=$((TIMEOUT_S + 150))
# Firmware may be silent on serial for a while (UEFI/OVMF ~9s observed, BIOS
# 1-2s). 30s still fails a dead start quickly but survives load spikes.
EARLY_SERIAL_S="${EARLY_SERIAL_S:-30}"
# The guest brings up DHCP in the background so the prompt is not delayed.
# Checks that require an IPv4 address must therefore poll instead of failing on
# the first sends. Enabled automatically when EXPECT asks for `ip=1`.
NET_WAIT_S="${NET_WAIT_S:-}"
if [ -z "$NET_WAIT_S" ]; then
  case "$EXPECT" in *ip=1*) NET_WAIT_S=120 ;; *) NET_WAIT_S=0 ;; esac
fi
# `none` gives a negative test for "no network available" (no NIC at all).
NET_MODE="${NET_MODE:-user}"
EPOCH=$(date +%s)

mkdir -p "$OUT"
SERIAL="$OUT/serial.log"
SER_SOCK="$OUT/ser.sock"
MON="$OUT/mon.sock"
QLOG="$OUT/qemu.log"
EVENTS="$OUT/events.log"
SER_IN="$OUT/ser.in"

# --- logging / diagnostics ---------------------------------------------------
# Purpose: keep every run diagnosable after the fact, including flaky/load cases.
# We log timestamps, load, and selected artifacts to $out so a failed or slow run
# can be understood without rerunning it blindly.
ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }
log() { echo "$(ts) $*" | tee -a "$EVENTS"; }
loadavg() { awk '{print $1"/"$2"/"$3}' /proc/loadavg 2>/dev/null || echo "na"; }
ncpus() { nproc 2>/dev/null || echo 1; }
log_load() { log "INFO:load avg=$(loadavg) nproc=$(ncpus)${1:+ $1}"; }

# --- status helpers ----------------------------------------------------------
# Purpose: every wait/failure reports WHY it ended (matched, deadline, qemu
# crash, hard timeout, dead reader) instead of blaming the phase. This keeps
# timeouts that are caused by the runner/host distinguishable from guest bugs.
qemu_alive()   { kill -0 "$QPID" 2>/dev/null; }
reader_alive() { [ -n "${SERPID:-}" ] && kill -0 "$SERPID" 2>/dev/null; }

# `timeout` reaps QEMU with SIGTERM and exits 124: an exact hard-timeout signal.
qemu_exit_rc() {
  if [ -z "${QEMU_RC:-}" ]; then
    local rc=0
    wait "$QPID" 2>/dev/null || rc=$?
    QEMU_RC=$rc
  fi
  echo "$QEMU_RC"
}

qemu_state() {
  qemu_alive && { echo alive; return 0; }
  if [ "$(qemu_exit_rc)" = "124" ]; then
    echo "hard-timeout(backstop=${BACKSTOP_S}s)"
  else
    echo "exited(rc=$(qemu_exit_rc))"
  fi
}

reader_state() { reader_alive && echo alive || echo dead; }

# Visible progress: byte count + last non-empty line (ANSI stripped), so a
# timeout says where the guest actually stopped.
serial_state() {
  SSIZE=$(wc -c < "$SERIAL" 2>/dev/null || echo 0)
  SLAST=$(sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' "$SERIAL" 2>/dev/null | tr -d '\r' \
    | grep -a . | tail -1 | tr -d '\000' | cut -c1-160 || true)
}

fail() {
  local msg="$1" reason="${2:-phase-fail}" phase="${3:-unknown}"
  local elapsed=$(( $(date +%s) - EPOCH ))
  serial_state
  # Machine-readable outcome: one line, no log parsing needed by status tools.
  echo "RESULT=FAIL reason=$reason phase=$phase elapsed=${elapsed}s qemu=$(qemu_state) reader=$(reader_state)" > "$OUT/result"
  log "FAIL:$msg (reason=$reason phase=$phase elapsed=${elapsed}s qemu=$(qemu_state) reader=$(reader_state) serial_bytes=$SSIZE last_serial='$SLAST')"
  echo "FAIL:$msg" >&2
  echo "HINT: rerun isolated: nix build -L .#checks.x86_64-linux.<name> --max-jobs 1" >&2
  echo "ARTIFACTS: $OUT/events.log $OUT/serial.log $OUT/qemu.log $OUT/shell-attempts.log $OUT/shell-input.log" >&2
  echo "--- serial tail ---" >&2
  sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' "$SERIAL" 2>/dev/null | tr '\r' '\n' | grep -a . | tail -80 >&2 || true
  echo "--- qemu.log tail (start errors / backstop kill) ---" >&2
  tail -n 20 "$QLOG" 2>/dev/null >&2 || true
  echo "--- serial-reader.log tail (reader exits) ---" >&2
  tail -n 10 "$OUT/serial-reader.log" 2>/dev/null >&2 || true
  exit 1
}

log "START firmware=$FIRMWARE timeout_s=$TIMEOUT_S backstop_s=$BACKSTOP_S memory=$MEMORY marker=$MARKER grub=${EXPECTED_GRUB:-<none>} grub_downs=$GRUB_DOWNS net_wait_s=$NET_WAIT_S net_mode=$NET_MODE"
log "IMAGE=$IMAGE"
log_load "phase=start"

# --- QEMU --------------------------------------------------------------------
# Purpose: start the target image in a headless VM with observable serial/monitor.
# We prefer KVM for speed/stability and fall back to TCG so the test still runs
# without /dev/kvm. BIOS/UEFI is selected here so the same runner covers both.
drive_fmt=raw
case "$IMAGE" in *.qcow2) drive_fmt=qcow2 ;; esac

QARGS=(
  -display none -vga std
  -machine q35 -m "$MEMORY"
  -drive "format=${drive_fmt},file=$IMAGE"
  -serial "unix:$SER_SOCK,server,nowait"
  -monitor "unix:$MON,server,nowait"
  -no-reboot
)
# NET_MODE=none boots without any NIC: the negative test for "no network".
if [ "$NET_MODE" = "none" ]; then
  QARGS+=( -nic none )
else
  QARGS+=( -netdev user,id=net0 -device e1000,netdev=net0 )
fi

# KVM when available (TCG fallback).
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
  QARGS+=( -accel kvm -cpu host )
  log "INFO:accel=kvm"
else
  QARGS+=( -accel tcg )
  log "INFO:accel=tcg"
fi

if [ "$FIRMWARE" = "efi" ]; then
  : "${OVMF_CODE:?}" "${OVMF_VARS:?}"
  cp "$OVMF_VARS" "$OUT/OVMF_VARS.fd"
  chmod +w "$OUT/OVMF_VARS.fd"
  QARGS+=( -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=$OUT/OVMF_VARS.fd" )
fi

# Backstop only: marker wait is bounded by TIMEOUT_S, the shell proof by its own
# prompt/retry bounds below; the extra headroom avoids killing a slow (busybox)
# guest during the shell step. Since per-phase deadlines are shorter than the
# backstop, an exit code of 124 always means the runner bounds were exceeded.
timeout "$BACKSTOP_S" "$QEMU" "${QARGS[@]}" >"$QLOG" 2>&1 &
QPID=$!

cleanup() {
  set +e
  # Keep the injected shell input: without it a failed shell proof cannot be
  # reconstructed after the run (ser.in itself stays a runtime FIFO-like file).
  [ -f "$SER_IN" ] && cp "$SER_IN" "$OUT/shell-input.log" 2>/dev/null || true
  kill "$QPID" 2>/dev/null || true
  kill "${SERPID:-}" 2>/dev/null || true
  rm -f "$MON" "$SER_SOCK" "$SER_IN" 2>/dev/null || true
}
trap cleanup EXIT

for i in $(seq 1 50); do [ -S "$MON" ] && break; sleep 0.2; done
[ -S "$MON" ] || fail "no monitor socket" socket boot
for i in $(seq 1 50); do [ -S "$SER_SOCK" ] && break; sleep 0.2; done
[ -S "$SER_SOCK" ] || fail "no serial socket" socket boot
log "sockets ready"

# --- serial capture (bidirectional) ------------------------------------------
# Purpose: capture guest serial output to a log while also allowing command input.
# A single Unix-socket connection drains QEMU output continuously (so it is not
# lost) and forwards lines from a FIFO, which lets later steps inject shell input.
: > "$SERIAL"
: > "$SER_IN"
perl -e '
use IO::Socket::UNIX; use IO::Select; use strict; use warnings;
my ($sock,$log,$in)=@ARGV;
my $s;
for(1..100){ $s=IO::Socket::UNIX->new(Type=>SOCK_STREAM,Peer=>$sock); last if $s; select(undef,undef,undef,0.2); }
die "no serial sock" unless $s;
$s->blocking(0);
open my $lf, ">>", $log or die $!;
open my $inf, "<", $in or die $!;
my $sel=IO::Select->new($s);
while(1){
  if($sel->can_read(0.2)){
    my $buf=""; my $n=sysread($s,$buf,8192);
    last if !defined($n) || $n==0;
    print $lf $buf; $lf->flush();
  }
  my $pos=tell($inf);
  my $line=<$inf>;
  if(defined $line){ print $s $line; $s->flush(); }
  else { seek($inf,$pos,0); }
}
close $lf; close $inf;
' "$SER_SOCK" "$SERIAL" "$SER_IN" >"$OUT/serial-reader.log" 2>&1 &
SERPID=$!
log "serial reader pid=$SERPID"

# --- early boot sanity -------------------------------------------------------
# Purpose: distinguish "boot did not start" from "guest booted but is slow".
# An image/machine/display mistake produces no firmware output at all; failing
# after EARLY_SERIAL_S is much clearer than waiting the full marker timeout.
w=0
while [ "$w" -lt $(( EARLY_SERIAL_S * 2 )) ]; do
  [ -s "$SERIAL" ] && break
  qemu_alive || break
  sleep 0.5
  w=$((w + 1))
done
if [ ! -s "$SERIAL" ]; then
  # Distinguish a guest that never produced serial output (image/machine/accel)
  # from a QEMU that died at startup; the cause is in qemu.log, which fail()
  # prints. reader_state/qemu_state are part of the structured RESULT line.
  if ! qemu_alive; then
    fail "qemu exited during startup ($(qemu_state)): no serial output, see qemu.log tail" qemu-start boot
  fi
  fail "no serial output within ${EARLY_SERIAL_S}s: boot did not start (image/machine?; non-bootable disks/iPXE text can be VGA-only)" no-serial boot
fi

send_mon() {
  local cmd="$1"
  perl -e 'use IO::Socket::UNIX; my $s=IO::Socket::UNIX->new(Type=>SOCK_STREAM,Peer=>$ARGV[0]) or die $!; print $s "$ARGV[1]\n"; close $s;' "$MON" "$cmd"
}

# --- optional GRUB selection -------------------------------------------------
# Purpose: prove a specific GRUB menu entry was actually selected before booting.
# This catches wrong default/order/entry wiring; we reset to top, move down N
# times, then assert the highlighted entry text in the captured serial menu.
if [ -n "$EXPECTED_GRUB" ]; then
  start=$(date +%s)
  last_size=-1
  stable=0
  while [ $(( $(date +%s) - start )) -lt 120 ]; do
    if grep -aq "GNU GRUB" "$SERIAL" 2>/dev/null; then break; fi
    # A disk that is not bootable makes SeaBIOS fall back to iPXE (or UEFI to
    # "No bootable device"). Report that immediately instead of a generic
    # "no GRUB menu" after two minutes.
    if grep -aqE 'iPXE|No bootable device|No boot device|not a bootable disk|BdsDxe: No boot' "$SERIAL" 2>/dev/null; then
      fail "firmware fell back to network/next device: image is not bootable (iPXE/no bootable device)" ipxe grub
    fi
    if ! qemu_alive; then
      fail "qemu exited before GRUB menu ($(qemu_state))" qemu-crash grub
    fi
    if ! reader_alive; then
      fail "serial reader died before GRUB menu (qemu closed serial?)" reader-dead grub
    fi
    # Stall detection: firmware/GRUB always print something; a frozen serial
    # means the boot is wedged, report that instead of waiting the full 120s.
    size=$(wc -c < "$SERIAL" 2>/dev/null || echo 0)
    if [ "$size" = "$last_size" ]; then stable=$((stable + 1)); else stable=0; fi
    last_size=$size
    if [ "$stable" -ge $(( GRUB_STALL_S * 2 )) ]; then
      serial_state
      fail "no GRUB menu and no new serial output for ${GRUB_STALL_S}s (last_serial='$SLAST')" stall grub
    fi
    sleep 0.5
  done
  grep -aq "GNU GRUB" "$SERIAL" 2>/dev/null || fail "no GRUB menu on serial (120s)" deadline grub
  log "PASS:grub-menu"

  sleep 1
  for i in $(seq 1 12); do send_mon "sendkey up"; sleep 0.1; done
  for i in $(seq 1 "$GRUB_DOWNS"); do send_mon "sendkey down"; sleep 0.15; done
  sleep 1
  cp "$SERIAL" "$OUT/serial-grub-selection.log" 2>/dev/null || true
  log "INFO:grub keys sent (downs=$GRUB_DOWNS)"

  if grep -aqF "*${EXPECTED_GRUB}" "$SERIAL" 2>/dev/null; then
    log "PASS:grub-selected expected='${EXPECTED_GRUB}'"
  else
    log "WARN:expected grub highlight not found in serial: ${EXPECTED_GRUB}"
    fail "grub selection mismatch (expected highlight '*${EXPECTED_GRUB}')" grub-mismatch grub
  fi

  send_mon "sendkey ret"
  log "INFO:grub enter sent"
fi

# --- wait for marker ---------------------------------------------------------
# Purpose: decide boot success by an explicit serial marker, not by sleeps.
# We also fail fast on obvious dead ends (QEMU exit, kernel panic, or long serial
# silence) to keep failures quick and diagnosable under load.
start=$(date +%s)
last_size=-1
stable=0
while [ $(( $(date +%s) - start )) -lt "$TIMEOUT_S" ]; do
  if grep -aqF "$MARKER" "$SERIAL" 2>/dev/null; then
    log "PASS:marker elapsed=$(( $(date +%s) - start ))s"
    break
  fi
  if grep -aqE "Kernel panic - not syncing|not syncing: VFS: Unable to mount root fs" "$SERIAL" 2>/dev/null; then
    fail "panic after boot" panic marker
  fi
  if ! qemu_alive; then
    if grep -aqF "$MARKER" "$SERIAL" 2>/dev/null; then
      log "PASS:marker elapsed=$(( $(date +%s) - start ))s (qemu exited)"
      break
    fi
    log_load "phase=qemu-exit"
    if [ "$(qemu_exit_rc)" = "124" ]; then
      fail "hard timeout: backstop ${BACKSTOP_S}s killed QEMU before marker (runner bounds exceeded)" hard-timeout marker
    fi
    fail "qemu exited before marker ($(qemu_state))" qemu-crash marker
  fi
  if ! reader_alive; then
    fail "serial reader died before marker (qemu closed serial?)" reader-dead marker
  fi
  if [ "$FAIL_FAST_SILENCE_S" -gt 0 ]; then
    size=$(wc -c < "$SERIAL" 2>/dev/null || echo 0)
    if [ "$size" = "$last_size" ]; then stable=$((stable + 1)); else stable=0; fi
    last_size=$size
    if [ "$stable" -ge $(( FAIL_FAST_SILENCE_S * 2 )) ]; then
      log_load "phase=serial-silence"
      fail "no new serial output for ${FAIL_FAST_SILENCE_S}s" stall marker
    fi
  fi
  sleep 0.5
done

grep -aqF "$MARKER" "$SERIAL" 2>/dev/null || { log_load "phase=timeout"; fail "marker '${MARKER}' not found within ${TIMEOUT_S}s" deadline marker; }

# --- optional shell proof ----------------------------------------------------
# Purpose: prove the interactive shell really executes commands, not just prints
# a boot marker. The guest shell silently loses input under load (single send,
# no prompt check), so this waits for the prompt, retries bounded, and records
# per attempt whether the input was echoed and whether EXPECT appeared. Echo
# without EXPECT means "shell read nothing / did not execute"; no echo means
# "input did not reach the guest".
if [ -n "$SHELL_CMD" ] && [ -n "$EXPECT" ]; then
  ATTEMPTS_LOG="$OUT/shell-attempts.log"
  : > "$ATTEMPTS_LOG"

  # All three initrd prompts end in "# " or "$ " (busybox "~ # ", lean "/ # ",
  # nixos "bash-5.3# "). Check only the last visible line so boot text cannot
  # fake a prompt.
  prompt_seen() {
    serial_state
    printf '%s' "$SLAST" | grep -qE '[#$][[:space:]]*$'
  }

  log "phase=prompt-wait timeout=${PROMPT_TIMEOUT_S}s"
  pstart=$(date +%s)
  while [ $(( $(date +%s) - pstart )) -lt "$PROMPT_TIMEOUT_S" ]; do
    prompt_seen && break
    if ! qemu_alive; then
      if [ "$(qemu_exit_rc)" = "124" ]; then
        fail "hard timeout: backstop ${BACKSTOP_S}s killed QEMU before shell prompt" hard-timeout shell
      fi
      fail "qemu exited before shell prompt ($(qemu_state))" qemu-crash shell
    fi
    if ! reader_alive; then
      fail "serial reader died before shell prompt (qemu closed serial?)" reader-dead shell
    fi
    sleep 0.5
  done
  if ! prompt_seen; then
    fail "shell timeout: no prompt within ${PROMPT_TIMEOUT_S}s (marker seen, qemu=$(qemu_state))" prompt-missing shell
  fi
  log "INFO:prompt seen after $(( $(date +%s) - pstart ))s"

  # The guest runs DHCP in the background, so `ip=1` may appear a few seconds
  # after the prompt. Distinguish "network is still coming up" (poll, bounded)
  # from "shell never ran the command" (old retry semantics).
  no_ip_seen() { grep -aqE '__E2E__.*ip=0' "$SERIAL" 2>/dev/null; }
  net_deadline=$(( $(date +%s) + NET_WAIT_S ))

  attempt=0
  while :; do
    attempt=$((attempt + 1))
    prompt=no
    if prompt_seen; then
      prompt=yes
    else
      wp=$(date +%s)
      while [ $(( $(date +%s) - wp )) -lt 10 ]; do
        prompt_seen && { prompt=yes; break; }
        qemu_alive || break
        sleep 0.5
      done
    fi

    # The trailing comment is inert for the shell but makes echo detection
    # unambiguous (does the guest read our input at all?).
    tag="__LT_SEND_${attempt}__"
    printf '%s  # %s\n' "$SHELL_CMD" "$tag" >> "$SER_IN"
    log "INFO:shell send attempt=$attempt tag=$tag prompt=$prompt"
    astart=$(date +%s)
    echo_seen=no
    expect_seen=no
    while [ $(( $(date +%s) - astart )) -lt "$SHELL_TIMEOUT_S" ]; do
      if grep -aqF "$EXPECT" "$SERIAL" 2>/dev/null; then expect_seen=yes; break; fi
      if [ "$echo_seen" = "no" ] && grep -aqF "$tag" "$SERIAL" 2>/dev/null; then echo_seen=yes; fi
      # Command finished (prompt back) but EXPECT absent, e.g. e2e printed ip=0
      # while DHCP still runs: stop waiting for the full timeout and poll again.
      if [ "$echo_seen" = "yes" ] && prompt_seen; then break; fi
      qemu_alive || break
      sleep 0.5
    done
    grep -aqF "$EXPECT" "$SERIAL" 2>/dev/null && expect_seen=yes || true
    printf 'attempt=%s sent=yes prompt=%s echo=%s expect=%s elapsed=%ss\n' \
      "$attempt" "$prompt" "$echo_seen" "$expect_seen" "$(( $(date +%s) - astart ))" >> "$ATTEMPTS_LOG"

    if [ "$expect_seen" = "yes" ]; then
      log "PASS:shell-command attempt=$attempt"
      echo "RESULT=PASS" > "$OUT/result"
      exit 0
    fi
    if ! qemu_alive; then
      if [ "$(qemu_exit_rc)" = "124" ]; then
        fail "hard timeout: backstop ${BACKSTOP_S}s killed QEMU during shell proof" hard-timeout shell
      fi
      fail "qemu exited during shell proof ($(qemu_state))" qemu-crash shell
    fi
    if ! reader_alive; then
      fail "serial reader died during shell proof (qemu closed serial?)" reader-dead shell
    fi

    # Keep polling while the guest is still trying to get a lease.
    if [ "$NET_WAIT_S" -gt 0 ] && [ "$(date +%s)" -lt "$net_deadline" ] && no_ip_seen; then
      sleep 3
      continue
    fi
    [ "$attempt" -ge "$SHELL_ATTEMPTS" ] && break
    sleep 2
  done

  if [ "$NET_WAIT_S" -gt 0 ] && no_ip_seen; then
    last_net=$(grep -a 'libretoy-net:' "$SERIAL" 2>/dev/null | tail -1 | cut -c1-160 || true)
    fail "no network: e2e kept reporting ip=0 for ${NET_WAIT_S}s (last_net='$last_net'; guest retries in background, see shell-attempts.log)" no-network shell
  fi
  fail "shell timeout: EXPECT not seen after ${attempt} sends x ${SHELL_TIMEOUT_S}s (see shell-attempts.log)" expect-missing shell
fi

echo "RESULT=PASS" > "$OUT/result"
exit 0

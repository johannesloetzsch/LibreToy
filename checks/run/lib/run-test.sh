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
#   OVMF_CODE OVMF_VARS
: "${IMAGE:?}" "${QEMU:?}" "${FIRMWARE:?}" "${TIMEOUT_S:?}" "${MEMORY:?}" "${MARKER:?}" "${OUT:?}"

FAIL_FAST_SILENCE_S="${FAIL_FAST_SILENCE_S:-0}"
EXPECTED_GRUB="${EXPECTED_GRUB:-}"
GRUB_DOWNS="${GRUB_DOWNS:-0}"
SHELL_CMD="${SHELL_CMD:-}"
EXPECT="${EXPECT:-}"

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

fail() {
  local msg="$1"
  log "FAIL:$msg"
  echo "FAIL:$msg" >&2
  echo "HINT: rerun isolated: nix build -L .#checks.x86_64-linux.<name> --max-jobs 1" >&2
  echo "ARTIFACTS: $OUT/events.log $OUT/serial.log $OUT/qemu.log" >&2
  echo "--- serial tail ---" >&2
  sed -e 's/\x1b\[[0-9;]*[a-zA-Z]//g' "$SERIAL" 2>/dev/null | tr '\r' '\n' | grep -a . | tail -80 >&2 || true
  exit 1
}

log "START firmware=$FIRMWARE timeout_s=$TIMEOUT_S memory=$MEMORY marker=$MARKER grub=${EXPECTED_GRUB:-<none>} grub_downs=$GRUB_DOWNS"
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
  -netdev user,id=net0 -device e1000,netdev=net0
  -monitor "unix:$MON,server,nowait"
  -no-reboot
)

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

timeout "$((TIMEOUT_S + 60))" "$QEMU" "${QARGS[@]}" >"$QLOG" 2>&1 &
QPID=$!

cleanup() {
  set +e
  kill "$QPID" 2>/dev/null || true
  kill "${SERPID:-}" 2>/dev/null || true
  rm -f "$MON" "$SER_SOCK" "$SER_IN" 2>/dev/null || true
}
trap cleanup EXIT

for i in $(seq 1 50); do [ -S "$MON" ] && break; sleep 0.2; done
[ -S "$MON" ] || fail "no monitor socket"
for i in $(seq 1 50); do [ -S "$SER_SOCK" ] && break; sleep 0.2; done
[ -S "$SER_SOCK" ] || fail "no serial socket"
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
  while [ $(( $(date +%s) - start )) -lt 120 ]; do
    if grep -aq "GNU GRUB" "$SERIAL" 2>/dev/null; then break; fi
    sleep 0.5
  done
  grep -aq "GNU GRUB" "$SERIAL" || fail "no GRUB menu on serial (120s)"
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
    fail "grub selection mismatch (expected highlight '*${EXPECTED_GRUB}')"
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
    fail "panic after boot"
  fi
  if ! kill -0 "$QPID" 2>/dev/null; then
    wait "$QPID" 2>/dev/null || true
    if grep -aqF "$MARKER" "$SERIAL" 2>/dev/null; then
      log "PASS:marker elapsed=$(( $(date +%s) - start ))s (qemu exited)"
      break
    fi
    log_load "phase=qemu-exit"
    echo "--- qemu stderr tail ---" >&2
    tail -n 40 "$QLOG" >&2 || true
    fail "qemu exited before marker"
  fi
  if [ "$FAIL_FAST_SILENCE_S" -gt 0 ]; then
    size=$(wc -c < "$SERIAL" 2>/dev/null || echo 0)
    if [ "$size" = "$last_size" ]; then stable=$((stable + 1)); else stable=0; fi
    last_size=$size
    if [ "$stable" -ge $(( FAIL_FAST_SILENCE_S * 2 )) ]; then
      log_load "phase=serial-silence"
      fail "no new serial output for ${FAIL_FAST_SILENCE_S}s"
    fi
  fi
  sleep 0.5
done

grep -aqF "$MARKER" "$SERIAL" 2>/dev/null || { log_load "phase=timeout"; fail "marker '${MARKER}' not found within ${TIMEOUT_S}s"; }

# --- optional shell proof ----------------------------------------------------
# Purpose: prove the interactive shell really executes commands, not just prints
# a boot marker. We send a command over serial and require command-shaped output
# (e.g. "__E2E_PWD__/__") so echoed input alone is not enough.
if [ -n "$SHELL_CMD" ] && [ -n "$EXPECT" ]; then
  sleep 2
  printf '%s\n' "$SHELL_CMD" >> "$SER_IN"
  start=$(date +%s)
  while [ $(( $(date +%s) - start )) -lt 30 ]; do
    if grep -aqF "$EXPECT" "$SERIAL" 2>/dev/null; then
      log "PASS:shell-command"
      echo "RESULT=PASS" > "$OUT/result"
      exit 0
    fi
    sleep 1
  done
  fail "shell command did not return expected output: $EXPECT"
fi

echo "RESULT=PASS" > "$OUT/result"
exit 0

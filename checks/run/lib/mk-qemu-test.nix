# Nix wrapper for QEMU run checks.
#
# Responsibility: turn a declarative test case into a reproducible derivation
# (image overlay, tool/env wiring, artifacts in $out). Runtime behavior lives in
# run-test.sh.
{ pkgs }:
{ name
, image                      # Image derivation/path: a .img file or a directory containing LibreToy-full-*.img
, firmware ? "bios"          # "bios" | "efi"
, timeoutSec ? 180
, memory ? 1024
, marker                     # Required: serial marker that proves the target state was reached
, failFastSilenceSec ? 0     # 0 disables; otherwise fail when serial output stops growing
, expectedGrub ? ""          # Optional: GRUB menu entry that must be highlighted ("*<entry>")
, grubDowns ? 0              # Number of "down" key presses after resetting to top
, shellCmd ? ""              # Optional: command sent after marker (interactive-shell proof)
, expect ? ""                # Optional: output expected from shellCmd
, qemu ? pkgs.qemu_kvm       # qemu_kvm by default; override only when needed
, ovmf ? pkgs.OVMF.fd        # OVMF firmware bundle; overridable for pinning/debugging
, runTest ? ./run-test.sh    # Runner script; overridable for experiments/debugging
}:
pkgs.runCommand name {
  nativeBuildInputs = [ qemu pkgs.coreutils pkgs.gnugrep pkgs.procps pkgs.perl ];
  inherit firmware timeoutSec memory marker failFastSilenceSec expectedGrub grubDowns shellCmd expect;
  IMAGE = "${image}";
  QEMU = "${qemu}/bin/qemu-system-x86_64";
  OVMF_CODE = "${ovmf}/FV/OVMF_CODE.fd";
  OVMF_VARS = "${ovmf}/FV/OVMF_VARS.fd";
} ''
  set -euo pipefail
  mkdir -p "$out"

  img="$IMAGE"
  if [ -d "$img" ]; then
    img="$(echo "$img"/LibreToy-full-*.img)"
  fi
  test -f "$img" || { echo "no image file: $img" >&2; exit 1; }

  work=$(mktemp -d)
  # qcow2 overlay: no raw-image copy, keeps backing store image read-only, and
  # leaves an explicit inspectable write layer for debugging.
  # Alternative (simpler, not inspectable): QEMU -snapshot.
  ${qemu}/bin/qemu-img create -f qcow2 -F raw -b "$img" "$work/disk.qcow2" >/dev/null

  export OUT="$out"
  export IMAGE="$work/disk.qcow2"
  export QEMU="$QEMU"
  export FIRMWARE="$firmware"
  export TIMEOUT_S="$timeoutSec"
  export MEMORY="$memory"
  export MARKER="$marker"
  export FAIL_FAST_SILENCE_S="$failFastSilenceSec"
  export EXPECTED_GRUB="$expectedGrub"
  export GRUB_DOWNS="$grubDowns"
  export SHELL_CMD="$shellCmd"
  export EXPECT="$expect"
  export OVMF_CODE="$OVMF_CODE"
  export OVMF_VARS="$OVMF_VARS"

  bash ${runTest}
''

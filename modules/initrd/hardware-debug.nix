# `libretoy-hardware-debug`: one-shot hardware/device report for every initrd
# variant (3 implementations x 3 profiles).
#
# Read-only on purpose: no modprobe, no rescan, no mount. It answers "what does
# the kernel see right now?" (DMI, PCI, net, block, USB, module status,
# firmware, filtered dmesg) using only procfs/sysfs and busybox-level tools, so
# it works in lean-busybox without util-linux/pciutils.
#
# The report goes to stdout and is saved to /run/libretoy-hardware-debug.log
# when /run is writable. Optional first argument: output file.
#
# Usage: libretoy-hardware-debug [FILE]
{
  pkgs,
  name ? "libretoy-hardware-debug",
}:
let
  script = pkgs.writeScript name ''
    #!/bin/sh
    # LibreToy hardware debug report. Read-only.

    export PATH="/busybox/bin:/kmod/bin:/bin:/sbin:/usr/bin:/usr/sbin:$PATH"
    export LC_ALL=C

    have() { command -v "$1" >/dev/null 2>&1; }
    say() { printf '%s\n' "$*"; }
    # Strip everything up to the last slash (works for empty input).
    leaf() { printf '%s' "''${1##*/}"; }
    # Read a single-line value, tolerate missing files.
    rd() { [ -r "$1" ] && cat "$1" 2>/dev/null | tr -d '\r\n'; }

    mi() {
      if have modinfo; then
        modinfo -n "$1" 2>/dev/null
      elif [ -x /kmod/bin/modinfo ]; then
        /kmod/bin/modinfo -n "$1" 2>/dev/null
      fi
    }

    report() {
      say "# libretoy-hardware-debug"
      say "date=$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo unknown)"
      say "hostname=$(rd /proc/sys/kernel/hostname)"
      say "kernel=$(uname -r 2>/dev/null) arch=$(uname -m 2>/dev/null)"
      say "cmdline=$(rd /proc/cmdline)"
      say "boot=$([ -d /sys/firmware/efi ] && echo uefi || echo bios)"

      say ""
      say "== system =="
      for f in sys_vendor product_name product_version board_name bios_vendor bios_version; do
        v=$(rd "/sys/class/dmi/id/$f")
        [ -n "$v" ] && say "dmi.$f=$v"
      done
      say "cpu=$(awk -F': ' '/model name/{print $2; exit}' /proc/cpuinfo 2>/dev/null)"
      say "cpu_count=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo '?')"
      say "mem_total=$(awk '/^MemTotal:/{print $2" "$3}' /proc/meminfo 2>/dev/null)"

      say ""
      say "== pci (net/wifi/storage/usb/vga) =="
      for d in /sys/bus/pci/devices/*; do
        [ -e "$d" ] || continue
        cls=$(rd "$d/class")
        case "$cls" in
          0x0200*) kind=ethernet ;;
          0x0280*) kind=wifi ;;
          0x0106*) kind=sata ;;
          0x0108*) kind=nvme ;;
          0x0c03*) kind=usb ;;
          0x0300*) kind=vga ;;
          *) continue ;;
        esac
        say "$(leaf "$d") kind=$kind class=$cls id=$(rd "$d/vendor"):$(rd "$d/device") drv=$(leaf "$(readlink "$d/driver" 2>/dev/null)")"
      done

      say ""
      say "== net =="
      for n in /sys/class/net/*; do
        [ -e "$n" ] || continue
        say "$(leaf "$n") driver=$(leaf "$(readlink "$n/device/driver" 2>/dev/null)") state=$(rd "$n/operstate") mac=$(rd "$n/address") speed=$(rd "$n/speed")"
      done
      if have ip; then
        ip -4 -o addr show 2>/dev/null | sed 's/^/  /'
      elif have ifconfig; then
        ifconfig -a 2>/dev/null | sed -n '1,60p'
      fi

      say ""
      say "== block =="
      say "-- /proc/partitions --"
      cat /proc/partitions 2>/dev/null
      say "-- /sys/block --"
      for b in /sys/block/*; do
        [ -e "$b" ] || continue
        say "$(leaf "$b") size512=$(rd "$b/size") ro=$(rd "$b/ro") removable=$(rd "$b/removable") vendor=$(rd "$b/device/vendor") model=$(rd "$b/device/model")"
      done
      for p in /sys/block/*/*/partition; do
        [ -e "$p" ] || continue
        say "partition=$(leaf "$(dirname "$p")")"
      done

      say ""
      say "== usb =="
      for u in /sys/bus/usb/devices/*; do
        [ -f "$u/idVendor" ] || continue
        say "$(leaf "$u") id=$(rd "$u/idVendor"):$(rd "$u/idProduct") speed=$(rd "$u/speed") class=$(rd "$u/bDeviceClass") drv=$(leaf "$(readlink "$u/driver" 2>/dev/null)") product=$(rd "$u/product")"
      done
      for i in /sys/bus/usb/devices/*/bInterfaceClass; do
        [ -f "$i" ] || continue
        di=$(dirname "$i")
        say "iface=$(leaf "$di") class=$(rd "$i") drv=$(leaf "$(readlink "$di/driver" 2>/dev/null)")"
      done

      say ""
      say "== modules (loaded/available/MISSING) =="
      mods="xhci_pci xhci_hcd ehci_pci ohci_pci usbhid hid_generic usb_storage uas scsi_mod sd_mod nvme nvme_core ahci iwlwifi cfg80211"
      lsmodtxt=$(lsmod 2>/dev/null)
      for m in $mods; do
        if printf '%s\n' "$lsmodtxt" | grep -q "^$m "; then
          s=loaded
        elif [ -n "$(mi "$m")" ]; then
          s=available
        else
          s=MISSING
        fi
        say "$m=$s"
      done

      say ""
      say "== firmware =="
      for f in /lib/firmware/iwlwifi-*.ucode /lib/firmware/iwlwifi-*.ucode.zst /lib/firmware/regulatory.db; do
        [ -e "$f" ] || continue
        say "$(leaf "$f")"
      done

      say ""
      say "== dmesg (usb/scsi/nvme/iwlwifi/firmware) =="
      dmesg 2>/dev/null \
        | grep -iE 'usb [0-9]+-|usb-storage|uas|scsi|nvme|iwlwifi|firmware|error -[0-9]+|reset' \
        | tail -n 40
    }

    case "''${1:-}" in
      -h|--help)
        printf 'usage: %s [FILE]\n' "$0"
        printf 'Prints a read-only hardware report; saves it to FILE (default\n'
        printf '/run/libretoy-hardware-debug.log) and to stdout.\n'
        exit 0
        ;;
    esac

    out="''${1:-/run/libretoy-hardware-debug.log}"
    if mkdir -p "$(dirname "$out")" 2>/dev/null && report > "$out" 2>&1; then
      cat "$out"
      printf '\nsaved: %s\n' "$out"
    else
      report
    fi
  '';
in
pkgs.runCommand "${name}-bin" { } ''
  mkdir -p $out/bin
  cp ${script} $out/bin/${name}
  chmod 0755 $out/bin/${name}
''

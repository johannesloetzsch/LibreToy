# Shared 1-screen debug summary for LibreToy initrds.
# Printed before the interactive prompt; also writes a done marker for checks.
#
# Storage/USB evidence: the compact `==storage==` block fits on one screen. The
# full detail (module state, /proc/partitions, /sys/block, USB topology, SCSI
# hosts, filtered dmesg) goes to /run/libretoy-storage-debug.log, so a real-HW
# report can quote it. Read-only: no modprobe/rescan here.
{ lib, profile, variant, marker ? "LIBRETOY-LIVE-READY" }:
let
  p = lib.escapeShellArg profile;
  v = lib.escapeShellArg variant;
  m = lib.escapeShellArg marker;
in
''
(
  echo "LIBRETOY-DEBUG-BEGIN variant=${variant} profile=${profile}"
  echo "==summary== variant=${variant} profile=${profile} marker=${marker}"
  echo "==uname=="; (busybox uname -a 2>/dev/null || uname -a 2>/dev/null || true)
  echo "==cmdline=="; (busybox cat /proc/cmdline 2>/dev/null || cat /proc/cmdline 2>/dev/null || true)
  echo "==consoles=="; (busybox cat /proc/consoles 2>/dev/null | busybox sed -n '1,3p' 2>/dev/null || cat /proc/consoles 2>/dev/null | sed -n '1,3p' 2>/dev/null || true)
  echo "==input-modules=="; (busybox lsmod 2>/dev/null || lsmod 2>/dev/null || true) | (busybox grep -E '^(atkbd|i8042|usbhid|hid_generic|xhci_hcd|ehci_pci|ohci_pci|xhci_pci) ' 2>/dev/null || grep -E '^(atkbd|i8042|usbhid|hid_generic|xhci_hcd|ehci_pci|ohci_pci|xhci_pci) ' 2>/dev/null || true) | (busybox head -n 3 2>/dev/null || head -n 3 2>/dev/null || true)
  echo "==net=="; (ip -4 -o addr show 2>/dev/null || busybox ip -4 -o addr show 2>/dev/null || busybox ifconfig -a 2>/dev/null || ifconfig -a 2>/dev/null || true) | (busybox head -n 2 2>/dev/null || head -n 2 2>/dev/null || true)
  echo "==nic-driver=="
  {
    for n in /sys/class/net/*; do
      [ -e "$n" ] || continue
      d=$(readlink "$n/device/driver" 2>/dev/null || true); d=''${d##*/}
      echo "  ''${n##*/} driver=''${d:-none} state=$(cat "$n/operstate" 2>/dev/null || echo '?')"
    done
  } | (busybox head -n 3 2>/dev/null || head -n 3 2>/dev/null || true)
  # PCI IDs for net/wlan: lspci when present (full-hw), else sysfs fallback so
  # base/iwlwifi also show vendor:device + the driver bound to it.
  echo "==pci-net=="
  if command -v lspci >/dev/null 2>&1; then
    lspci -nn 2>/dev/null | (busybox grep -E '0200|0280' 2>/dev/null || grep -E '0200|0280' 2>/dev/null || true)
  else
    for d in /sys/bus/pci/devices/*; do
      c=$(cat "$d/class" 2>/dev/null || true)
      case "$c" in 0x0200*|0x0280*) ;; *) continue ;; esac
      echo "  ''${d##*/} $(cat "$d/vendor" 2>/dev/null):$(cat "$d/device" 2>/dev/null) drv=$(readlink "$d/driver" 2>/dev/null | sed 's|.*/||' 2>/dev/null || true)"
    done
  fi | (busybox head -n 3 2>/dev/null || head -n 3 2>/dev/null || true)
  echo "==block=="; (busybox lsblk -o NAME,SIZE,TYPE,TRAN 2>/dev/null || lsblk -o NAME,SIZE,TYPE,TRAN 2>/dev/null || busybox cat /proc/partitions 2>/dev/null || cat /proc/partitions 2>/dev/null || true) | (busybox head -n 4 2>/dev/null || head -n 4 2>/dev/null || true)
  echo "==usb=="; if command -v lsusb >/dev/null 2>&1; then lsusb 2>/dev/null | (busybox head -n 4 2>/dev/null || head -n 4 2>/dev/null || true); else echo "  lsusb missing: $(ls /sys/bus/usb/devices 2>/dev/null | tr '\n' ' ')"; fi
  # Firmware: one count per group (WLAN + the two ethernet blobs), plus the real
  # load failures from dmesg -- a requested-but-missing file shows up there even
  # when no glob matches it.
  echo "==firmware=="
  fwcount() { n=0; for f in "$@"; do [ -e "$f" ] && n=$((n+1)); done; echo "$n"; }
  echo "  iwlwifi-QuZ=$(fwcount /lib/firmware/iwlwifi-QuZ-a0-hr-b0-*.ucode) rtl_nic=$(fwcount /lib/firmware/rtl_nic/*.fw) tigon=$(fwcount /lib/firmware/tigon/*.bin) regdb=$(fwcount /lib/firmware/regulatory.db /lib/firmware/regulatory.db.p7s)"
  (busybox dmesg 2>/dev/null || dmesg 2>/dev/null || true) | (busybox grep -iE 'firmware.*(failed|not found)|Direct firmware load' 2>/dev/null || grep -iE 'firmware.*(failed|not found)|Direct firmware load' 2>/dev/null || true) | (busybox tail -n 3 2>/dev/null || tail -n 3 2>/dev/null || true)
  echo "==iwlwifi=="; (busybox lsmod 2>/dev/null || lsmod 2>/dev/null || true) | (busybox grep '^iwlwifi' 2>/dev/null || grep '^iwlwifi' 2>/dev/null || true)
  (busybox dmesg 2>/dev/null || dmesg 2>/dev/null || true) | (busybox grep -i 'iwlwifi' 2>/dev/null || grep -i 'iwlwifi' 2>/dev/null || true) | (busybox tail -n 4 2>/dev/null || tail -n 4 2>/dev/null || true)
  # WLAN end-to-end: is there an interface, is it rfkill-blocked, does NM manage
  # it? These three answer "driver loaded but no WLAN in NetworkManager".
  echo "==wlan=="; (busybox ip -br l 2>/dev/null || busybox ip l 2>/dev/null || ip -br l 2>/dev/null || true)
  echo "==rfkill=="; if command -v rfkill >/dev/null 2>&1; then rfkill list 2>/dev/null || true; elif [ -x /tools/bin/rfkill ]; then /tools/bin/rfkill list 2>/dev/null || true; else echo "  rfkill missing"; fi
  echo "==nm=="; if command -v nmcli >/dev/null 2>&1; then nmcli device status 2>/dev/null || true; elif [ -x /tools/bin/nmcli ]; then /tools/bin/nmcli device status 2>/dev/null || true; else echo "  nmcli missing"; fi

  # ---- storage/USB evidence (compact on screen, full in the log) ----
  storageLog=/run/libretoy-storage-debug.log
  # Inventory for the log (and the screen's `not-shipped` line): keyboard +
  # storage + the ethernet/wlan drivers the profiles ship. Keep in sync with
  # `profiles.nix`; ist-soll-gap: hardcoded here instead of derived from the
  # profile at build time.
  probeModules='i8042 atkbd usbhid hid_generic xhci_pci xhci_hcd ehci_pci ohci_pci usb_storage uas scsi_mod sd_mod nvme nvme_core ahci r8169 8139cp 8139too tg3 e1000e e1000 igb igc iwlwifi'
  storageRe='^(xhci_pci|xhci_hcd|ehci_pci|ohci_pci|usbhid|hid_generic|usb_storage|uas|scsi_mod|sd_mod|nvme|nvme_core|ahci) '
  lsmodTxt=$(busybox lsmod 2>/dev/null || lsmod 2>/dev/null || true)
  mi() { if command -v modinfo >/dev/null 2>&1; then modinfo -n "$1" 2>/dev/null; elif [ -x /kmod/bin/modinfo ]; then /kmod/bin/modinfo -n "$1" 2>/dev/null; fi; }
  {
    echo "==storage-modules=="
    for mod in $probeModules; do
      if echo "$lsmodTxt" | (busybox grep -q "^$mod " 2>/dev/null || grep -q "^$mod " 2>/dev/null); then
        echo "  $mod=loaded"
      elif mi "$mod" >/dev/null; then
        echo "  $mod=available"
      else
        echo "  $mod=MISSING-or-no-modinfo"
      fi
    done
    echo "==partitions=="
    cat /proc/partitions 2>/dev/null || true
    echo "==sys-block=="
    for b in /sys/block/*; do
      [ -e "$b" ] || continue
      echo "  ''${b##*/} size=$(cat "$b/size" 2>/dev/null) ro=$(cat "$b/ro" 2>/dev/null) model=$(tr -d ' ' < "$b/device/model" 2>/dev/null) removable=$(cat "$b/removable" 2>/dev/null)"
    done
    echo "==usb-devices=="
    for d in /sys/bus/usb/devices/*; do
      [ -f "$d/idVendor" ] || continue
      echo "  ''${d##*/} id=$(cat "$d/idVendor"):$(cat "$d/idProduct") speed=$(cat "$d/speed" 2>/dev/null) class=$(cat "$d/bDeviceClass" 2>/dev/null) drv=$(readlink "$d/driver" 2>/dev/null | sed 's|.*/||')"
    done
    echo "==usb-interfaces=="
    for i in /sys/bus/usb/devices/*/bInterfaceClass; do
      [ -f "$i" ] || continue
      di=''${i%/bInterfaceClass}
      echo "  ''${di##*/} class=$(cat "$i") drv=$(readlink "$di/driver" 2>/dev/null | sed 's|.*/||')"
    done
    echo "==scsi-hosts=="
    for h in /sys/class/scsi_host/host*; do
      [ -e "$h" ] || continue
      echo "  ''${h##*/} proc=$(cat "$h/proc_name" 2>/dev/null)"
    done
    echo "==storage-dmesg=="
    (busybox dmesg 2>/dev/null || dmesg 2>/dev/null || true) \
      | (busybox grep -iE 'usb [0-9]+-|usb-storage|uas|scsi|sd [0-9]|nvme|error -71|reset' 2>/dev/null || grep -iE 'usb [0-9]+-|usb-storage|uas|scsi|sd [0-9]|nvme|error -71|reset' 2>/dev/null || true) \
      | (busybox tail -n 40 2>/dev/null || tail -n 40 2>/dev/null || true)
  } > "$storageLog" 2>&1 || true
  echo "==storage=="
  echo "  loaded: $(echo "$lsmodTxt" | (busybox grep -E "$storageRe" 2>/dev/null || grep -E "$storageRe" 2>/dev/null || true) | awk '{printf $1" "}')"
  partsTxt="$(busybox tail -n +3 /proc/partitions 2>/dev/null || tail -n +3 /proc/partitions 2>/dev/null || true)"
  echo "  partitions: $(echo "$partsTxt" | awk '{printf $4" "}')"
  echo "  usb: $(for d in /sys/bus/usb/devices/*; do [ -f "$d/idVendor" ] || continue; echo -n "''${d##*/}=$(cat "$d/idVendor"):$(cat "$d/idProduct")/$(cat "$d/speed" 2>/dev/null)M/cls$(cat "$d/bDeviceClass" 2>/dev/null) "; done)"
  missing=
  for mod in $probeModules; do
    echo "$lsmodTxt" | (busybox grep -q "^$mod " 2>/dev/null || grep -q "^$mod " 2>/dev/null) \
      || { mi "$mod" >/dev/null || missing="$missing $mod"; }
  done
  echo "  not-shipped: ''${missing:-none}"
  echo "  detail: $storageLog"

  echo "LIBRETOY-DEBUG-DONE variant=${variant} profile=${profile}"
  : > /libretoy-debug.done 2>/dev/null || true
) 2>&1
''

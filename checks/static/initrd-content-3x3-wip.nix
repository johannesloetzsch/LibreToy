# WIP / static placeholder (not a QEMU run test).
#
# Purpose today: statically inspect built initrd payloads (no boot). This catches
# missing/accidental payload (modules/firmware/tools) without running a VM.
#
# How it should be rebuilt later (target 3x3 coverage):
# - Replace this static proxy with runtime assertions in the real run-image-full
#   BIOS+UEFI tests (or dedicated run checks) per variant/profile.
# - Cover the full 3x3 matrix (initrd variant x feature profile): base/iwlwifi/full-hw
#   (and comfort/installer where relevant), not only base.
# - Runtime assertions must prove, per profile:
#   - keyboard baseline works/present as required (usbhid/atkbd/i8042);
#   - base contains NO iwlwifi module/firmware;
#   - iwlwifi/full-hw contain iwlwifi module + firmware (+ usb-storage/vfat as defined);
#   - comfort/installer contain expected tools and they are usable.
# - Delete this file only after those runtime assertions are green.
#
# Current limitation: checks initrd contents only (cpio listing), not actual boot behavior.
#
# How this test runs now:
# - Builds initrd derivations individually (does NOT use image-full): live variants from
#   modules/libretoy/live/variants.nix and 4 dep-variants via mkInitrd.
# - Unpacks each initrd by finding the zstd payload (skips prepended cpio), then lists
#   entries with `cpio -it` and asserts expected files via grep.
{ pkgs }:
let
  inherit (pkgs) lib;

  variants = import ../../modules/libretoy/live/variants.nix { inherit pkgs; };
  mkInitrd = import ../../modules/initrd/mkInitrd.nix { inherit pkgs; };
  deps = import ../../modules/initrd/dependencies.nix { inherit pkgs; };

  # Every profile except `base` is an extension of the keyboard baseline.
  expectWlan = name: !(lib.hasSuffix "-base" name);

  # Real-hardware baseline (all profiles): the machine must see its disks,
  # USB sticks and common NICs. Names are kernel module file basenames.
  realHwModules = [
    "r8169" "8139cp" "8139too" "igb" "igc" "tg3" "forcedeth"
    "nvme" "nvme-core" "ahci" "sd_mod" "usb-storage" "uas" "scsi_mod"
    "xhci-pci" "ehci-pci" "ohci-pci" "usbhid" "atkbd" "i8042"
    "vfat" "ext4" "ext2" "exfat" "isofs" "udf" "nls_utf8"
  ];

  # Acer N19Q7 asks for -77 at runtime while modinfo advertises -100; the
  # explicit overlay must survive into the initrd (not only full-hw).
  quzFirmware = "iwlwifi-QuZ-a0-hr-b0-77.ucode";

  depVariants = [
    {
      name = "busybox-comfort";
      initrd = mkInitrd { libretoy.initrd = { name = "check-busybox-comfort"; variant = "busybox"; extraUtils = deps.comfort; }; };
      expectTools = [ "bash" "lsblk" ];
      expectWlan = false;
    }
    {
      name = "busybox-installer";
      initrd = mkInitrd { libretoy.initrd = { name = "check-busybox-installer"; variant = "busybox"; extraUtils = deps.installer; }; };
      expectTools = [ "bash" "lsblk" "sgdisk" "mkfs.ext4" "jq" ];
      expectWlan = false;
    }
    {
      name = "systemd-comfort";
      initrd = mkInitrd { libretoy.initrd = { name = "check-systemd-comfort"; variant = "systemd-nixos"; extraUtils = deps.comfort; }; };
      expectTools = [ "bash" "lsblk" ];
      expectWlan = false;
    }
    {
      name = "systemd-installer";
      initrd = mkInitrd { libretoy.initrd = { name = "check-systemd-installer"; variant = "systemd-nixos"; extraUtils = deps.installer; }; };
      expectTools = [ "bash" "lsblk" "sgdisk" "mkfs.ext4" "jq" ];
      expectWlan = false;
    }
  ];

  checkInitrd = { name, initrd, expectTools ? [ ], expectWlan ? (!(lib.hasSuffix "-base" name)), expectNm ? false, expectUdev ? false, expectPty ? false }: ''
    echo "checking ${name}"
    # `makeInitrd` concatenates the uncompressed `prepend` tree and the
    # compressed module/firmware archive. Skip the first part by starting at
    # the zstd magic; a full-file `zstd -dc` would reject the cpio header.
    magic=$(printf '\x28\xb5\x2f\xfd')
    offset=$(grep -m1 -abo -- "$magic" ${initrd}/libretoy/boot/initrd | cut -d: -f1)
    test -n "$offset" || {
      echo "${name}: no zstd payload found" >&2
      exit 1
    }
    listing=$(
      tail -c "+$((offset + 1))" ${initrd}/libretoy/boot/initrd \
        | ${pkgs.zstd}/bin/zstd -dc \
        | ${pkgs.cpio}/bin/cpio -it 2>/dev/null
    )

    grep -q 'modules\.dep' <<< "$listing" || {
      echo "${name}: modules.dep missing" >&2
      exit 1
    }

    # Keyboard baseline (D21) must be present in all profiles.
    for mod in usbhid atkbd i8042; do
      grep -Eq "(^|/)''${mod}\\.ko(\\.(xz|zst))?$" <<< "$listing" || {
        echo "${name}: keyboard baseline module missing: $mod" >&2
        exit 1
      }
    done

    # Real-hardware baseline (disks, USB storage, common NICs, filesystems).
    for mod in ${lib.concatStringsSep " " realHwModules}; do
      grep -Eq "(^|/)''${mod}\\.ko(\\.(xz|zst))?$" <<< "$listing" || {
        echo "${name}: real-HW module missing: $mod" >&2
        exit 1
      }
    done

    ${lib.optionalString expectWlan ''
      grep -Eq 'iwlwifi(-[^/]*)?\.ko' <<< "$listing" || {
        echo "${name}: iwlwifi module missing" >&2
        exit 1
      }
      grep -Eq 'iwlwifi-[^/]*\.ucode(\.(xz|zst))?' <<< "$listing" || {
        echo "${name}: iwlwifi firmware missing" >&2
        exit 1
      }
      # Runtime-requested blob for the Acer (modinfo only advertises -100).
      grep -Eq '${quzFirmware}(\.(xz|zst))?$' <<< "$listing" || {
        echo "${name}: QuZ-a0-hr-b0-77 firmware missing" >&2
        exit 1
      }
      grep -Eq 'usb-storage\.ko' <<< "$listing" || {
        echo "${name}: usb-storage module missing" >&2
        exit 1
      }
      grep -Eq 'vfat\.ko' <<< "$listing" || {
        echo "${name}: vfat module missing" >&2
        exit 1
      }
      # lspci needs the database; base intentionally stays without it.
      grep -Eq '(^|/)pci\.ids$' <<< "$listing" || {
        echo "${name}: pci.ids database missing" >&2
        exit 1
      }
    ''}
    ${lib.optionalString (!expectWlan) ''
      if grep -q 'iwlwifi' <<< "$listing"; then
        echo "${name}: base profile must not contain iwlwifi" >&2
        exit 1
      fi
    ''}

    ${lib.optionalString expectNm ''
      # Networking is a non-base feature; grep the cpio basenames.
      for tool in nmcli nmtui; do
        grep -Eq "(^|/)''${tool}$" <<< "$listing" || {
          echo "${name}: expected NM tool missing: ''${tool}" >&2
          exit 1
        }
      done
    ''}

    ${lib.optionalString expectUdev ''
      # Only the Busybox initrd needs udev added; systemd variants already have it.
      for tool in systemd-udevd udevadm; do
        grep -Eq "(^|/)''${tool}$" <<< "$listing" || {
          echo "${name}: expected udev binary missing: ''${tool}" >&2
          exit 1
        }
      done
      # NetworkManager.conf lives in the uncompressed prepend cpio, so grep
      # the whole initrd rather than the zstd payload.
      grep -a -m1 -q 'managed=1' ${initrd}/libretoy/boot/initrd || {
        echo "${name}: NetworkManager managed=1 missing" >&2
        exit 1
      }
    ''}

    ${lib.optionalString expectPty ''
      # The Busybox SDL shell must keep the PTY wrapper; a direct tmux attach
      # from /dev/tty1 regressed to a blank console.
      grep -a -m1 -q 'script -q -c' ${initrd}/libretoy/boot/initrd || {
        echo "${name}: tmux PTY wrapper missing" >&2
        exit 1
      }
      grep -a -m1 -q 'tmux -u attach -t libretoy' ${initrd}/libretoy/boot/initrd || {
        echo "${name}: tmux attach command missing" >&2
        exit 1
      }
    ''}

    ${lib.concatMapStringsSep "\n" (tool: ''
      grep -Eq '(^|/)${tool}$' <<< "$listing" || {
        echo "${name}: expected tool missing: ${tool}" >&2
        exit 1
      }
    '') expectTools}
  '';
in
{
  static-initrd-content-3x3-wip = pkgs.runCommand "static-initrd-content-3x3-wip" {
    nativeBuildInputs = with pkgs; [ zstd cpio gnugrep coreutils ];
  } ''
    ${lib.concatMapStringsSep "\n" (v: checkInitrd {
      inherit (v) name initrd;
      expectNm = expectWlan v.name;
      expectUdev = expectWlan v.name && lib.hasPrefix "lean-busybox" v.name;
      expectPty = expectWlan v.name && lib.hasPrefix "lean-busybox" v.name;
    }) variants}
    ${lib.concatMapStringsSep "\n" checkInitrd depVariants}
    touch $out
  '';
}

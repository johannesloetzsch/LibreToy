# Boots the image in QEMU (TCG; the sandbox has no KVM) with SeaBIOS and with
# OVMF, and waits for a marker on the serial console. The shipped grub.cfg is
# not used here, so the test does not depend on what the user puts in the menu.
{ pkgs }:
let
  mkImage = import ../src/libretoy-image { inherit pkgs; };
  marker = "LIBRETOY-BOOT-OK";

  image = mkImage {
    libretoy.image = {
      variant = "boot-test";
      version = "0.1.0";
      bootloader.grubConfig = ''
        serial --unit=0 --speed=115200
        terminal_output serial
        set timeout=0
        menuentry "boot test" {
          echo "${marker}"
          halt
        }
      '';
    };
  };

  boot = name: prelude: qemuArgs: pkgs.runCommand name {
    nativeBuildInputs = with pkgs; [ qemu coreutils gnugrep ];
  } ''
    img="${image}/LibreToy-boot-test.img"
    cp "$img" disk.img
    chmod u+w disk.img
    ${prelude}
    qemu-system-x86_64 -m 512 -accel tcg -display none -nic none \
      -serial "file:$PWD/serial.log" ${qemuArgs} \
      -drive file=disk.img,format=raw,index=0,media=disk \
      -no-reboot &
    pid=$!

    found=0
    for _ in $(seq 1 120); do
      if grep -q '${marker}' serial.log 2>/dev/null; then found=1; break; fi
      sleep 0.5
    done

    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true

    if [ "$found" -ne 1 ]; then
      echo "marker not found on the serial console, log:" >&2
      cat serial.log >&2 || true
      exit 1
    fi
    touch $out
  '';
in
{
  boot-bios = boot "boot-bios" "" "-machine pc";
  boot-uefi = boot "boot-uefi" ''
    cp ${pkgs.OVMF.fd}/FV/OVMF_VARS.fd vars.fd
    chmod u+w vars.fd
  '' "-machine q35 -drive if=pflash,format=raw,readonly=on,file=${pkgs.OVMF.fd}/FV/OVMF_CODE.fd -drive if=pflash,format=raw,file=vars.fd";
}

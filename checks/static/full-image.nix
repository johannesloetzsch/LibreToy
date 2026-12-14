# Structure of the multi-entry full image: one shared kernel, one initrd per
# variant, one GRUB menuentry per variant. Booting the entries is covered by
# live-boot run tests; this check proves the expected entries exist on the ESP.
#
# The expected list comes from `variants.nix`, so adding a profile cannot leave
# the checker behind.

# TODO(check-design): überarbeiten/besprechen, was dieser Check alles können soll
# und wie (z. B. base-only vs. iwlwifi/full Matrix, Debug-Entry ja/nein,
# Firmware/UEFI-Bezug, Beziehung zu Run-Tests).
{ pkgs, image }:
let
  inherit (pkgs) lib;

  variants = import ../../modules/libretoy/live/variants.nix { inherit pkgs; };
  # The generic "Info / README" entry is disabled; the image adds exactly one
  # README entry of its own.
  expectedCount = builtins.length variants + 1;
in
{
  static-image-full-structure = pkgs.runCommand "static-image-full-structure" {
    nativeBuildInputs = with pkgs; [ gptfdisk mtools coreutils gnugrep ];
  } ''
  img="$(echo ${image}/LibreToy-full-*.img)"
  case "$(basename "$img")" in
    LibreToy-full-*.img) ;;
    *) echo "unexpected image file name: $(basename "$img")" >&2; exit 1 ;;
  esac

  esp=$(sgdisk -p "$img" | awk '/EF00/ {print $2}')
  mdir -i "$img@@$(( esp * 512 ))" ::/libretoy/boot/bzImage > /dev/null

  ${lib.concatMapStringsSep "\n" (v: ''
    mdir -i "$img@@$(( esp * 512 ))" ::/libretoy/boot/${v.name}/initrd > /dev/null || {
      echo "missing initrd for ${v.name}" >&2
      exit 1
    }
  '') variants}

  cfg=$(mtype -i "$img@@$(( esp * 512 ))" ::/grub/grub.cfg)
  test "$(printf '%s\n' "$cfg" | grep -c '^menuentry ')" -eq ${toString expectedCount} || {
    echo "expected ${toString expectedCount} menu entries" >&2
    printf '%s\n' "$cfg" | grep '^menuentry ' >&2 || true
    exit 1
  }
  ${lib.concatMapStringsSep "\n" (v: ''
    printf '%s\n' "$cfg" | grep -q '${v.name}' || {
      echo "missing menu entry for ${v.name}" >&2
      exit 1
    }
  '') variants}
  printf '%s\n' "$cfg" | grep -Fq 'README — about this image' || {
    echo "missing README menu entry" >&2
    exit 1
  }
  if printf '%s\n' "$cfg" | grep -Fq 'Info / README'; then
    echo "generic Info / README entry must not appear" >&2
    exit 1
  fi

  touch $out
  '';
}


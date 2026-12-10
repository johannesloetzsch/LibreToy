# Checks the shipped image: GPT, the BIOS boot chain and the ESP contents.
{ pkgs, image }:
{
  static-image-minimal-structure = pkgs.runCommand "static-image-minimal-structure" {
    nativeBuildInputs = with pkgs; [ gptfdisk mtools coreutils gnugrep ];
  } ''
    img="$(echo ${image}/LibreToy-minimal-*.img)"
    case "$(basename "$img")" in
      LibreToy-minimal-*.img) ;;
      *) echo "unexpected image file name: $(basename "$img")" >&2; exit 1 ;;
    esac

    sgdisk -v "$img" | grep -q "No problems found"
    test "$(sgdisk -p "$img" | grep -c EF02)" -eq 1
    test "$(sgdisk -p "$img" | grep -c EF00)" -eq 1

    bbp=$(sgdisk -p "$img" | awk '/EF02/ {print $2}')
    esp=$(sgdisk -p "$img" | awk '/EF00/ {print $2}')

    # boot.img carries the LBA of core.img and the fix-up for drive 0x80
    test "$(od -An -tu8 -j92 -N8 "$img" | tr -d ' ')" = "$bbp"
    test "$(od -An -tx1 -j102 -N2 "$img" | tr -d ' ')" = "9090"

    # core.img starts in the BIOS boot partition; its blocklist points behind it
    test "$(od -An -tu8 -j$(( bbp * 512 + 500 )) -N8 "$img" | tr -d ' ')" = "$(( bbp + 1 ))"

    # the ESP is readable and carries GRUB and the theme
    mdir -i "$img@@$(( esp * 512 ))" ::/EFI/BOOT/BOOTX64.EFI > /dev/null
    mdir -i "$img@@$(( esp * 512 ))" ::/grub/i386-pc/normal.mod > /dev/null
    mdir -i "$img@@$(( esp * 512 ))" ::/grub/fonts/unicode.pf2 > /dev/null
    mtype -i "$img@@$(( esp * 512 ))" ::/grub/theme.txt | grep -q "title-text"
    mtype -i "$img@@$(( esp * 512 ))" ::/grub/grub.cfg | grep -q "menuentry"

    touch $out
  '';
}

# Generates the GRUB theme. The title shows name, variant and version, so the
# release information lives in exactly one place: the image options.
{ pkgs }:
{
  name,
  variant,
  version,
  logo,
  background ? null,
}:
let
  # Shown in the bottom right corner of the menu. The project URL, not a
  # per-image option: every image points to the same repository.
  repository = "https://github.com/LibreToy";
  desktopImage = if background == null then "" else ''desktop-image: "background.png"'';
in
{
  tree = pkgs.runCommand "libretoy-theme" { } ''
    mkdir -p $out/grub/fonts

    cat > $out/grub/theme.txt <<'EOF'
    title-text: "${name} ${variant} ${version}"
    title-font: "Unifont Regular 16"
    title-color: "#ffffff"
    desktop-color: "#000000"
    ${desktopImage}
    # Fixed 768x512 (3:2); proportional needs a fixed gfxmode or a 16:9 asset.
    + image {
      file = "logo.png"
      left = 25%
      top = 20%
      width = 768
      height = 512
    }
    terminal-font: "Unifont Regular 16"
    + boot_menu {
      left = 15%
      top = 25%
      width = 70%
      height = 60%
      item_font = "Unifont Regular 16"
      item_height = 24
      item_spacing = 8
      item_color = "#cccccc"
      selected_item_color = "#ffffff"
    }
    + label {
      left = 0
      top = 94%
      width = 97%
      align = "right"
      text = "${repository}"
      font = "Unifont Regular 16"
      color = "#ffffff"
    }
    EOF

    cp ${logo} $out/grub/logo.png
    ${if background == null then "" else "cp ${background} $out/grub/background.png"}
    cp ${pkgs.grub2}/share/grub/unicode.pf2 $out/grub/fonts/
  '';

  # Prepended to grub.cfg: switch to the graphical terminal and load the theme.
  # A menu that needs the serial console can replace the output afterwards with
  # `terminal_output serial`.
  # gfxmode is required so gfxterm gets a real framebuffer mode (not 720x400 text
  # fallback), which Genode/base-hw also needs when handed off via multiboot2.
  prologue = ''
    set gfxmode=1024x768,800x600,auto
    set gfxpayload=keep
    insmod all_video
    insmod gfxterm
    insmod gfxmenu
    insmod font
    insmod png
    loadfont ($root)/grub/fonts/unicode.pf2
    set theme=($root)/grub/theme.txt
    terminal_output gfxterm
  '';
}

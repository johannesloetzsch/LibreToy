# Renders the bootloader kernel arguments into GRUB lines.
#
# Two levels:
#   linuxExtra   - GRUB lines that extend `linux_extra` step by step, each one
#                  allowed to carry a comment. This is the low-level form; the
#                  patched syslinux parser appends `linux_extra` to the kernel
#                  line of every ISO it boots.
#   kernelParams - a plain list of arguments, named after NixOS'
#                  `boot.kernelParams`. Rendered as one more step, so both
#                  levels end up in the same variable.
{ lib }:
{ linuxExtra, kernelParams }:
let
  quote = p: ''"${p}"'';
  joined = lib.concatStringsSep " " kernelParams;

  # `types.lines` keeps the trailing newline of the last definition.
  strip = s: if lib.hasSuffix "\n" s then strip (lib.removeSuffix "\n" s) else s;

  # One step per high-level option: blank line, comment, expansion. The comment
  # names the option and its value, so the generated grub.cfg is readable.
  params = lib.optionalString (kernelParams != [ ]) (lib.concatStringsSep "\n" [
    ""
    "# libretoy.image.bootloader.kernelParams = [ ${lib.concatMapStringsSep " " quote kernelParams} ]"
    ''set linux_extra="$linux_extra ${joined}"''
  ]);

  body = lib.concatStringsSep "\n" [
    "# Kernel arguments for booted ISOs, see libretoy.image.bootloader."
    (strip linuxExtra)
    params
    "export linux_extra"
    ""
  ];
in
lib.optionalString (linuxExtra != "" || kernelParams != [ ]) body

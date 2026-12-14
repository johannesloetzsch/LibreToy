# Shared NetworkManager support for the initrds (non-base profiles).
#
# Two facts make this necessary on real hardware:
#
#  - NM dlopens its device plugins from its own store prefix
#    (`<nm>/lib/NetworkManager/<version>/libnm-device-plugin-wifi.so`). That
#    plugin is *not* in the closure of `bin/NetworkManager`, so an initrd that
#    only ships the binary has no Wi-Fi device plugin: the WLAN device stays
#    `unmanaged` and `nmcli` reports `plugin missing`.
#  - NM execs `wpa_supplicant` from PATH; units need an explicit PATH.
#
# Both are attached to the exact absolute store path NM was built with, so no
# NM rebuild/patch is needed.
#
# NixOS contrast (why there is no module option for this): NixOS'
# `networking.networkmanager.plugins` wires *VPN/settings* plugins via
# `environment.etc` (`VPN/nm-*-service.name`, see
# nixos/modules/services/networking/networkmanager.nix). WiFi device plugins
# (`libnm-device-plugin-*.so`) are expected inside the NM package's own
# PKGLIBDIR, so a normal NixOS gets them "for free" — but a minimal initrd that
# copies only the binary does not.
{ pkgs }:
let
  inherit (pkgs) lib;

  nm = pkgs.networkmanager;

  # Must equal NM's compiled-in PKGLIBDIR, otherwise the dlopen fails.
  pluginDir = "${nm}/lib/NetworkManager/${lib.getVersion nm}";

  plugins = pkgs.runCommand "libretoy-nm-plugins" { } ''
    mkdir -p $out
    cp -a ${pluginDir}/. $out/
  '';
in
{
  inherit pluginDir plugins;

  # A tiny prepend cpio: places plugin files and the glibc locale archive at
  # the exact paths NM/glibc expect. This avoids using a store-path-shaped
  # target as a Nix attr name (which would need unsafeDiscardStringContext).
  # busybox/lean copy the same files inline in their tree; systemd-live uses
  # this as `boot.initrd.prepend`.
  prepend = pkgs.runCommand "libretoy-nm-prepend.cpio" {
    nativeBuildInputs = [ pkgs.cpio ];
  } ''
    mkdir -p "root${pluginDir}" root/usr/lib/locale
    cp -a ${plugins}/. "root${pluginDir}/"
    cp ${pkgs.glibcLocalesUtf8}/lib/locale/locale-archive root/usr/lib/locale/locale-archive

    # NM (wifi.backend=wpa_supplicant) D-Bus-activates fi.w1.wpa_supplicant1.
    # Without this service file dbus cannot start wpa_supplicant -> NM reports
    # "couldn't initialize supplicant interface" and the wifi device stays
    # "unavailable" (real-HW Fujitsu, 2026-12-14).
    mkdir -p root/usr/share/dbus-1/system-services root/etc/dbus-1/system.d
    cp ${pkgs.wpa_supplicant}/share/dbus-1/system-services/fi.w1.wpa_supplicant1.service \
      root/usr/share/dbus-1/system-services/
    cp ${pkgs.wpa_supplicant}/share/dbus-1/system.d/dbus-wpa_supplicant.conf \
      root/etc/dbus-1/system.d/
    (cd root && find . -print0 | cpio --quiet -o -H newc -R +0:+0 --reproducible --null) > $out
  '';

  # PATH for the NM process: it execs wpa_supplicant, it is not linked.
  # `/bin:/sbin` keeps the usual early-boot fallbacks.
  path = lib.makeBinPath [ nm pkgs.wpa_supplicant pkgs.dbus pkgs.iproute2 pkgs.busybox ] + ":/bin:/sbin";
}

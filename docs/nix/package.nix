# Builds the documentation site with mkdocs (Material theme) in strict mode.
# `siteUrl` is optional: without it mkdocs omits the sitemap.
{ pkgs, self, version, siteUrl ? null }:
let
  mermaid = import ./lib/mermaid.nix { inherit pkgs; };
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "libretoy-docs";
  inherit version;
  src = self;
  nativeBuildInputs = [ (import ./lib/pythonDeps.nix { inherit pkgs; }) ];
  env = pkgs.lib.optionalAttrs (siteUrl != null) { SITE_URL = siteUrl; };
  buildPhase = ''
    runHook preBuild
    mkdocs build --strict --config-file docs/mkdocs.yml --site-dir "$out"
    # mkdocs does not copy the bundle itself; the config only references it.
    install -Dm644 ${mermaid} "$out/docs/javascripts/mermaid.min.js"
    runHook postBuild
  '';
}

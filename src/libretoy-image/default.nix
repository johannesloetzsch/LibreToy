# mkLibreToyImage: evaluates the image schema, checks its assertions and builds
# the image. Usage:
#
#   (import ./src/libretoy-image { inherit pkgs; }) {
#     libretoy.image = { variant = "minimal"; version = "0.1.0"; ... };
#   }
{ pkgs }:
let
  inherit (pkgs) lib;
in
module:
let
  modules = if builtins.isList module then module else [ module ];

  config = (lib.evalModules {
    modules = [ ../../modules/libretoy/image ] ++ modules;
    specialArgs = { inherit pkgs; };
  }).config.libretoy.image;

  failed = builtins.filter (a: !a.assertion) config.assertions;
in
if failed != [ ] then
  throw ''
    libretoy: invalid image configuration:
    ${lib.concatMapStringsSep "\n" (a: "  - ${a.message}") failed}
  ''
else
  (import ./build.nix { inherit pkgs; }) { inherit config; }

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
arg:
let
  # Back-compat: arg can be a module/list (old) or { modules; readmeText?; readmePath?; }.
  isConfig =
    builtins.isAttrs arg
    && (arg ? modules || arg ? readmeText || arg ? readmePath)
    && !(arg ? libretoy);
  modulesArg = if isConfig then arg.modules else arg;
  modules = if builtins.isList modulesArg then modulesArg else [ modulesArg ];
  readmeText = if isConfig && arg ? readmeText then arg.readmeText else null;
  readmePath = if isConfig && arg ? readmePath then arg.readmePath else "/libretoy/README";

  config = (lib.evalModules {
    modules = [ ../../modules/libretoy/image ] ++ modules;
    specialArgs = { inherit pkgs; };
  }).config.libretoy.image;

  failed = builtins.filter (a: !a.assertion) config.assertions;
  readme =
    if config.bootloader.readme.enable then
      (import ./readme.nix { inherit pkgs lib; }) { inherit config; text = readmeText; path = readmePath; }
    else
      null;
in
if failed != [ ] then
  throw ''
    libretoy: invalid image configuration:
    ${lib.concatMapStringsSep "\n" (a: "  - ${a.message}") failed}
  ''
else
  (import ./build.nix { inherit pkgs; }) { inherit config readme; }

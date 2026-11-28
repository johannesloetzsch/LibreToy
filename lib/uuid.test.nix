# Pure tests for lib/uuid.nix. Collected by checks/default.nix.
{ pkgs }:
let
  uuid = import ./uuid.nix;
  a = uuid.mkUuid "LibreToy-minimal-0.1.0/ESP";
  b = uuid.mkUuid "LibreToy-minimal-0.1.0/ESP";
  c = uuid.mkUuid "LibreToy-full-0.1.0/ESP";
in
assert a == b;                       # same seed -> same id
assert a != c;                       # different image -> different id
assert builtins.stringLength a == 36;
assert builtins.substring 14 1 a == "4";   # version nibble
assert builtins.match "[89ab]" (builtins.substring 19 1 a) != null;  # variant nibble
pkgs.runCommand "test-uuid" { } "touch $out"

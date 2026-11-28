# Deterministic identifiers derived from a seed string.
#
# We cannot use random UUIDs: the image has to be bit-identical across builds.
# Deriving them from a seed keeps the build reproducible while still giving
# every image (name + variant + version) and every partition its own id.
{
  # mkUuid :: string -> string
  # Returns an RFC 4122 version-4 shaped UUID (8-4-4-4-12, 36 characters).
  mkUuid = seed:
    let
      raw = builtins.substring 0 32 (builtins.hashString "sha256" seed);
      versioned = builtins.substring 0 12 raw + "4" + builtins.substring 13 19 raw;
      variant = builtins.substring 0 16 versioned + "8" + builtins.substring 17 15 versioned;
      uuid = builtins.concatStringsSep "-" [
        (builtins.substring 0 8 variant)
        (builtins.substring 8 4 variant)
        (builtins.substring 12 4 variant)
        (builtins.substring 16 4 variant)
        (builtins.substring 20 12 variant)
      ];
    in
    assert builtins.match
      "[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}"
      uuid != null;
    uuid;
}

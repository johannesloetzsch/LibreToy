{
  description = "LibreToy — a reproducible bootloader for images on USB sticks";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      mkLibreToyImage = import ./src/libretoy-image { inherit pkgs; };
      version = "0.1.0";
    in
    {
      packages.${system} = {
        image-minimal = mkLibreToyImage [
          ./modules/bootloader/grub/isoboot/grub-iso-multiboot.nix
          { libretoy.image = {
              version = version;
              variant = "minimal";
            };
           }
        ];
        default = self.packages.${system}.image-minimal;
      };

      checks.${system} = import ./checks {
        inherit pkgs;
        image = self.packages.${system}.image-minimal;
      };
    };
}

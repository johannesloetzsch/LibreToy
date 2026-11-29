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
          ./modules/bootloader/grub/isoboot/grub-iso-multiboot
          { libretoy.image = {
              version = version;
              variant = "minimal";
            };
           }
        ];
        default = self.packages.${system}.image-minimal;

        # The patched GRUB alone. Building it is the expensive part of an image
        # build, so it can be pinned as a gc-root and reused:
        #   nix build .#grub-patched --out-link .tmp/roots/grub-patched
        grub-patched =
          let
            grubPatched = import ./modules/bootloader/grub/isoboot/grub-iso-multiboot/patched-grub.nix {
              inherit pkgs;
            };
          in
          pkgs.linkFarm "grub-patched" [
            { name = "grub2"; path = grubPatched.grub2; }
            { name = "grub2_efi"; path = grubPatched.grub2_efi; }
          ];
      };

      checks.${system} = import ./checks {
        inherit pkgs;
        image = self.packages.${system}.image-minimal;
      };
    };
}

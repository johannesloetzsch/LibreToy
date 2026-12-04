{
  description = "Generic multiboot USB builder: mkLibreToyImage, configured through the config.libretoy module options";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      mkLibreToyImage = import ./src/libretoy-image { inherit pkgs; };
      version = "0.2.2";
    in
    {
      packages.${system} = {
        image-minimal = mkLibreToyImage [
          ./modules/bootloader/grub/isoboot/grub-iso-multiboot
          { libretoy.image = {
              version = version;
              variant = "minimal";
              # Must grow when GRUB modules are added (e.g. for another filesystem).
              partitions.ESP.size = 13 * 1024 * 1024;
            };
           }
        ];
        default = self.packages.${system}.image-minimal;

        # The patched GRUB alone (for gc pinning)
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

        # The documentation site (mkdocs): nix build .#docs
        docs = import ./docs/nix/package.nix {
          inherit pkgs self version;
        };
      };

      devShells.${system}.docs = import ./docs/nix/devShell.nix { inherit pkgs; };

      # Entry points for other projects. The builder
      # imports the image module itself, so a consumer only passes the modules
      # that add functionality, such as the GRUB menu.
      lib.mkLibreToyImage = import ./src/libretoy-image;

      modules = {
        image = ./modules/libretoy/image;
        grubIsoMultiboot = ./modules/bootloader/grub/isoboot/grub-iso-multiboot;
      };

      # Parameterised entry point for the CD,
      # so the published site knows its own URL (sitemap):
      lib.${system}.mkDocs = siteUrl: import ./docs/nix/package.nix {
        inherit pkgs self version siteUrl;
      };

      checks.${system} = import ./checks {
        inherit pkgs;
        image = self.packages.${system}.image-minimal;
      } // {
        docs = import ./docs/nix/check.nix {
          inherit pkgs;
          docs = self.packages.${system}.docs;
        };
      };
    };
}

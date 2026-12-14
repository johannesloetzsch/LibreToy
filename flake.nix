{
  description = "Generic multiboot USB builder: mkLibreToyImage, configured through the config.libretoy module options";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      mkLibreToyImage = import ./src/libretoy-image { inherit pkgs; };
      mkInitrd = import ./modules/initrd/mkInitrd.nix { inherit pkgs; };
      version = "0.4.0-PoC";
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

        # Kernel + initrd on the ESP, one GRUB entry, boot to a shell.
        # No ISO scan here: `full` means "this stick boots itself".
        image-full = mkLibreToyImage [
          ./modules/libretoy/live
          { libretoy.image = {
              version = version;
              variant = "full";
            };
           }
        ];

        default = self.packages.${system}.image-minimal;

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
      lib.mkInitrd = import ./modules/initrd/mkInitrd.nix;
      # Shared image README mechanic (content supplied by caller/repo).
      lib.mkImageReadme = import ./src/libretoy-image/readme.nix;
      # QEMU run-test helpers (BIOS/UEFI, GRUB selection/assertion, shell proof).
      lib.mkQemuRunTest = import ./checks/run/lib/mk-qemu-test.nix;
      lib.mkBiosUefiRunTest = import ./checks/run/lib/mk-bios-uefi-test.nix;
      # Patched GRUB packages (+ gcroot link-farm), kept out of packages for a cleaner flake show.
      lib.grubPatched = import ./modules/bootloader/grub/isoboot/grub-iso-multiboot/patched-grub.nix { inherit pkgs; };

      modules = {
        image = ./modules/libretoy/image;
        grubIsoMultiboot = ./modules/bootloader/grub/isoboot/grub-iso-multiboot;
        # Exposes the existing live-image module for sister-project consumption.
        # Note: module currently owns full grubConfig/ESP layout; options for
        # libretoy.live.{units,tools,mode} are still missing (see .tmp contract).
        live = ./modules/libretoy/live;
      };

      # Parameterised entry point for the CD,
      # so the published site knows its own URL (sitemap):
      lib.${system}.mkDocs = siteUrl: import ./docs/nix/package.nix {
        inherit pkgs self version siteUrl;
      };

      checks.${system} = import ./checks {
        inherit pkgs;
        image = self.packages.${system}.image-minimal;
        imageFull = self.packages.${system}.image-full;
      } // {
        docs = import ./docs/nix/check.nix {
          inherit pkgs;
          docs = self.packages.${system}.docs;
        };
      };
    };
}

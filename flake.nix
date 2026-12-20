{
  description = "A keyboard-first Quickshell desktop shell for Hyprland";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
    }:
    let
      forSystems = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
      ];
    in
    {
      homeManagerModules.default = import ./nix/home-manager-module.nix;
      nixosModules.default = import ./nix/nixos-module.nix;

      packages = forSystems (
        system:
        let
          shell = import ./nix/package.nix { pkgs = nixpkgs.legacyPackages.${system}; };
          bridge = shell.browserTabBridge;
        in
        {
          default = shell;
          desktop-shell = shell;
          browser-native-host = bridge.nativeMessagingHost;
          browser-extension = bridge.signedExtension;
          browser-extension-unsigned = bridge.unsignedExtension;
        }
      );

      checks = forSystems (
        system:
        import ./tests {
          inherit home-manager;
          inherit (nixpkgs.lib) nixosSystem;
          pkgs = nixpkgs.legacyPackages.${system};
          packages = self.packages.${system};
        }
      );
      devShells = forSystems (system: {
        default = import ./nix/dev-shell.nix nixpkgs.legacyPackages.${system};
      });
      formatter = forSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}

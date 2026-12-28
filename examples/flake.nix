# SPDX-License-Identifier: GPL-2.0-only
# Example NixOS system flake consuming nix-kernels.
{
  description = "Example NixOS configuration using nix-kernels (Zen + BORE with LTS rescue)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nix-kernels = {
      url = "github:W-874/nix-kernels";
      # Follow your system nixpkgs only if your nixpkgs linux_zen matches the
      # kernel series pinned in nix-kernels (see README compatibility matrix).
      # Leaving nixpkgs un-followed uses nix-kernels' own tested lockfile.
    };
  };

  outputs =
    {
      nixpkgs,
      ...
    }@inputs:
    {
      nixosConfigurations.example-host = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {
          inherit inputs;
        };
        modules = [
          ./configuration.nix
          ./rescue-specialisation.nix
        ];
      };
    };
}

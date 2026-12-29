# SPDX-License-Identifier: GPL-2.0-only
{
  description = "NixOS overlay example for Linux Zen with BORE";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nix-kernels.url = "github:W-874/nix-kernels";
  };

  outputs =
    { nixpkgs, nix-kernels, ... }:
    {
      nixosConfigurations.example-host = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          { nixpkgs.overlays = [ nix-kernels.overlays.default ]; }
          ./configuration.nix
          # Optional fallback using the distribution kernel.
          ./rescue-specialisation.nix
        ];
      };
    };
}

# SPDX-License-Identifier: GPL-2.0-only
# NixOS rescue specialisation booting the official nixpkgs LTS kernel.
#
# If a custom Zen + BORE update fails to boot or causes a regression, select
# the "rescue-lts" entry from your bootloader menu (systemd-boot / GRUB).
# Out-of-tree modules referencing `config.boot.kernelPackages` automatically
# rebuild for the LTS kernel in this specialisation.
{
  inputs,
  lib,
  pkgs,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;
in
{
  specialisation.rescue-lts.configuration = {
    system.nixos.tags = [ "rescue-lts" ];

    boot.kernelPackages = lib.mkForce inputs.nix-kernels.legacyPackages.${system}.lts;

    # Remove BORE-specific sysctl overrides in the non-BORE rescue kernel.
    boot.kernel.sysctl = lib.mkForce { };
  };
}

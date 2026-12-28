# SPDX-License-Identifier: GPL-2.0-only
{
  lib,
  pkgs,
}:

let
  metadata = builtins.fromJSON (builtins.readFile ./metadata.json);

  zenBoreKernel = import ./zen-bore.nix {
    inherit lib pkgs metadata;
  };
  zenKernel = pkgs.linux_zen;
  ltsKernel = pkgs.linuxPackages.kernel;
in
{
  inherit metadata;

  # Raw kernel derivations (for `nix build .#<name>` and packages.<system>).
  kernels = {
    zen-bore = zenBoreKernel;
    zen = zenKernel;
    lts = ltsKernel;
  };

  # NixOS `boot.kernelPackages`-compatible package sets (for legacyPackages.<system>).
  kernelPackages = {
    zen-bore = pkgs.linuxPackagesFor zenBoreKernel;
    zen = pkgs.linuxPackages_zen;
    lts = pkgs.linuxPackages;
  };
}

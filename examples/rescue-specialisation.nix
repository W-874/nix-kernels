# SPDX-License-Identifier: GPL-2.0-only
{ lib, pkgs, ... }:
{
  specialisation.rescue.configuration = {
    system.nixos.tags = [ "rescue" ];
    boot.kernelPackages = lib.mkForce pkgs.linuxPackages;
  };
}

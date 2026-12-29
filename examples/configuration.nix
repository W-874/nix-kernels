# SPDX-License-Identifier: GPL-2.0-only
{ pkgs, ... }:
{
  boot.kernelPackages = pkgs.linuxPackages_zen_bore;
}

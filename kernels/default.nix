# SPDX-License-Identifier: GPL-2.0-only
final: prev: {
  linux_zen_bore = import ./zen-bore.nix {
    pkgs = prev;
    inherit (prev) lib;
  };

  linuxPackages_zen_bore = final.linuxPackagesFor final.linux_zen_bore;
}

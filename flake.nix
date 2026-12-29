# SPDX-License-Identifier: GPL-2.0-only
{
  description = "Nixpkgs overlay for Linux Zen with the BORE scheduler";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    {
      self,
      nixpkgs,
    }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        overlays = [ self.overlays.default ];
      };
    in
    {
      overlays.default = import ./kernels;

      packages.${system} = {
        zen-bore = pkgs.linux_zen_bore;
        default = self.packages.${system}.zen-bore;
      };

      formatter.${system} = pkgs.nixfmt;

      checks.${system} =
        let
          zenBore = self.packages.${system}.zen-bore;
        in
        {
          formatting =
            pkgs.runCommand "check-nix-formatting"
              {
                nativeBuildInputs = [ pkgs.nixfmt ];
              }
              ''
                find ${self} -name "*.nix" -print0 | xargs -0 nixfmt --check
                touch "$out"
              '';

          # Verifies the full patchPhase and Kconfig generation on real nixpkgs
          # linux_zen sources and asserts BORE + Zen + sched_ext options are active.
          zen-bore-config =
            pkgs.runCommand "check-zen-bore-config"
              {
                configFile = zenBore.configfile;
              }
              ''
                set -euo pipefail
                echo "Verifying generated kernel config: $configFile"

                assert_config() {
                  local expected="$1"
                  if ! grep -Fxq "$expected" "$configFile"; then
                    echo "ERROR: Expected Kconfig line not found: $expected" >&2
                    exit 1
                  fi
                  echo "  OK: $expected"
                }

                assert_config 'CONFIG_SCHED_BORE=y'
                assert_config 'CONFIG_MIN_BASE_SLICE_NS=2000000'
                assert_config 'CONFIG_ZEN_INTERACTIVE=y'
                assert_config 'CONFIG_PREEMPT=y'
                assert_config 'CONFIG_HZ_1000=y'
                assert_config 'CONFIG_SCHED_CLASS_EXT=y'
                assert_config 'CONFIG_LOCALVERSION="-bore"'
                assert_config '# CONFIG_SCHED_ALT is not set'

                cp "$configFile" "$out"
              '';

          # Lightweight evaluation check verifying package set wiring & version metadata.
          outputs-sanity =
            assert pkgs.linuxPackages_zen_bore.kernel.drvPath == zenBore.drvPath;
            assert zenBore.modDirVersion == "${pkgs.linux_zen.modDirVersion}-bore";
            pkgs.runCommand "check-outputs-sanity" { } ''
              echo "zen-bore: ${zenBore.modDirVersion} (BORE ${zenBore.boreVersion})" > "$out"
            '';
        };
    };
}

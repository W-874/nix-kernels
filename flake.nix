# SPDX-License-Identifier: GPL-2.0-only
{
  description = "Reproducible custom Linux kernels for NixOS (Linux Zen + BORE Scheduler)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    {
      self,
      nixpkgs,
    }:
    let
      inherit (nixpkgs) lib;
      supportedSystems = [ "x86_64-linux" ];
      forAllSystems = lib.genAttrs supportedSystems;

      mkKernelSet =
        pkgs:
        import ./kernels {
          inherit lib pkgs;
        };
    in
    {
      packages = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          ks = mkKernelSet pkgs;
        in
        {
          zen-bore = ks.kernels.zen-bore;
          zen = ks.kernels.zen;
          lts = ks.kernels.lts;
          default = ks.kernels.zen-bore;
        }
      );

      legacyPackages = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          ks = mkKernelSet pkgs;
        in
        {
          zen-bore = ks.kernelPackages.zen-bore;
          zen = ks.kernelPackages.zen;
          lts = ks.kernelPackages.lts;
        }
      );

      overlays.default =
        _final: prev:
        let
          ks = mkKernelSet prev;
        in
        {
          linux_zen_bore = ks.kernels.zen-bore;
          linuxPackages_zen_bore = ks.kernelPackages.zen-bore;
          nix-kernels = {
            inherit (ks) kernels kernelPackages metadata;
          };
        };

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt);

      checks = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          ks = mkKernelSet pkgs;
          zenBore = ks.kernels.zen-bore;
          zenBorePackages = ks.kernelPackages.zen-bore;
        in
        {
          formatting =
            pkgs.runCommand "check-nix-formatting"
              {
                nativeBuildInputs = [ pkgs.nixfmt ];
              }
              ''
                nixfmt --check ${self}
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
            assert zenBorePackages.kernel == zenBore;
            assert lib.hasSuffix "-bore" zenBore.modDirVersion;
            assert ks.kernels.lts.isLTS or true;
            pkgs.runCommand "check-outputs-sanity" { } ''
              cat > "$out" <<EOF
              zen-bore: ${zenBore.pname}-${zenBore.version} (modDirVersion=${zenBore.modDirVersion}, bore=${zenBore.boreVersion})
              zen:      ${ks.kernels.zen.pname}-${ks.kernels.zen.version} (modDirVersion=${ks.kernels.zen.modDirVersion})
              lts:      ${ks.kernels.lts.pname}-${ks.kernels.lts.version} (modDirVersion=${ks.kernels.lts.modDirVersion})
              EOF
            '';
        }
      );
    };
}

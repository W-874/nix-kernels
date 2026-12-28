# nix-kernels

> **Status: Experimental (M0)** — Flake evaluation, pinned upstream BORE patch adaptation (`--fuzz=0`), and patch dry-run against Zen `v7.3.11-zen1` are verified locally. Automated Kconfig verification (`check.yml`), full kernel compilation (`build.yml`), and runtime boot testing are tracked in CI and subsequent milestones.

A standalone, reproducible Nix Flake providing custom Linux kernels for NixOS, focused on **Linux Zen + BORE (Burst-Oriented Response Enhancer) Scheduler**.

*Disclaimer: This is an independent community project. It is not affiliated with or endorsed by the Zen Kernel, BORE Scheduler, or NixOS projects.*

## Features

- **Minimal maintenance surface**: Overrides Nixpkgs' existing `linux_zen` derivation rather than duplicating kernel build logic.
- **Strict reproducibility**: All inputs (`nixpkgs`), upstream BORE patches, and Zen compatibility deltas are pinned by commit SHA and SRI hash.
- **No silent degradation**: Enforces major.minor series matching, `--fuzz=0` on the adaptation meta-patch, and `ignoreConfigErrors = false` with explicit `CONFIG_SCHED_BORE=y` verification.
- **Security defaults preserved**: Retains Nixpkgs' standard CPU vulnerability mitigations and generic `x86_64` code generation (no `-march=native`).
- **NixOS-native packaging**: Exposes both raw kernel derivations (`packages`) and `boot.kernelPackages`-compatible package sets (`legacyPackages`) plus an overlay (`overlays.default`).

## Supported Kernels

| Name | Kernel | Purpose | Flake Package (`packages.x86_64-linux.*`) | NixOS Package Set (`legacyPackages.x86_64-linux.*`) |
| --- | --- | --- | --- | --- |
| `zen-bore` | Linux Zen + BORE Scheduler | Primary desktop/interactive kernel | `.#zen-bore` (also `.#default`) | `legacyPackages.x86_64-linux.zen-bore` |
| `zen` | Vanilla Nixpkgs Linux Zen | Control / A-B comparison | `.#zen` | `legacyPackages.x86_64-linux.zen` |
| `lts` | Nixpkgs Official LTS (`linux_6_18`) | Rescue kernel / specialisation | `.#lts` | `legacyPackages.x86_64-linux.lts` |

## Compatibility Matrix

| Component | Pinned Version / Revision | Status |
| --- | --- | --- |
| Target Platform | `x86_64-linux` (generic x86-64) | Supported |
| Nixpkgs (`nixos-unstable`) | `08188e722768` (2026-12-26) | Locked in `flake.lock` |
| Linux Zen (via Nixpkgs) | `7.3.11` (`7.3.11-zen1`) | Flake eval & patch dry-run verified |
| BORE Scheduler (`stable`) | `7.0.6` (`09d41733c49a`, `0001-linux7.3.10-bore-7.0.6.patch`) | Meta-patch built (`--fuzz=0`); dry-run clean on `v7.3.11-zen1` |
| Official LTS (via Nixpkgs) | `6.18.71` (`linuxPackages`) | Evaluated via Nixpkgs |
| `CONFIG_SCHED_CLASS_EXT` | `y` (coexists with BORE 7.0.6) | Configured via Nixpkgs; verified in `check.yml` |
| `CONFIG_SCHED_ALT` (Project C) | `n` (disabled for EEVDF + BORE) | Configured via `structuredExtraConfig`; verified in `check.yml` |
| `CONFIG_PREEMPT` / `HZ_1000` | `y` / `1000` (inherited from `linux_zen`) | Inherited from `linux_zen`; verified in `check.yml` |

## Quick Start

Inspect available outputs:

```bash
nix flake show github:W-874/nix-kernels
```

Run the fast patch + Kconfig verification check (builds only the `.config` derivation, not the full kernel):

```bash
nix build --no-link github:W-874/nix-kernels#checks.x86_64-linux.zen-bore-config
```

## NixOS Flake Integration

> **Important**: `boot.kernelPackages` requires a **kernel package set** (`legacyPackages.x86_64-linux.zen-bore`), **not** a raw kernel derivation (`packages.x86_64-linux.zen-bore`). See [docs/architecture.md](docs/architecture.md) for details.

Add `nix-kernels` to your system `flake.nix`:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nix-kernels.url = "github:W-874/nix-kernels";
  };

  outputs = { nixpkgs, nix-kernels, ... }@inputs: {
    nixosConfigurations.my-host = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        ./configuration.nix
      ];
    };
  };
}
```

Select `zen-bore` in `configuration.nix`:

```nix
{ config, inputs, pkgs, ... }:
{
  boot.kernelPackages =
    inputs.nix-kernels.legacyPackages.${pkgs.stdenv.hostPlatform.system}.zen-bore;

  # Out-of-tree modules (such as NVIDIA) should always follow config.boot.kernelPackages:
  # hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.stable;
}
```

### Using the Overlay

You can also apply `inputs.nix-kernels.overlays.default`, which adds:

- `pkgs.linux_zen_bore` (kernel derivation)
- `pkgs.linuxPackages_zen_bore` (kernel package set)
- `pkgs.nix-kernels.{kernels,kernelPackages,metadata}`

### Switching Back to Default or Vanilla Zen

To revert to vanilla Zen or Nixpkgs official LTS at any time, replace `boot.kernelPackages`:

```nix
# Vanilla Zen (performance baseline)
boot.kernelPackages = inputs.nix-kernels.legacyPackages.x86_64-linux.zen;

# Nixpkgs official LTS
boot.kernelPackages = pkgs.linuxPackages;
```

Complete working examples are provided in [examples/flake.nix](examples/flake.nix), [examples/configuration.nix](examples/configuration.nix), and [examples/rescue-specialisation.nix](examples/rescue-specialisation.nix).

## Rescue Configuration

Always keep an official Nixpkgs LTS boot entry available via NixOS `specialisation`:

```nix
{ inputs, lib, pkgs, ... }:
{
  specialisation.rescue-lts.configuration = {
    system.nixos.tags = [ "rescue-lts" ];
    boot.kernelPackages =
      lib.mkForce inputs.nix-kernels.legacyPackages.${pkgs.stdenv.hostPlatform.system}.lts;
    boot.kernel.sysctl = lib.mkForce { };
  };
}
```

If an update introduces a regression, choose the `rescue-lts` entry at boot time. Any out-of-tree module configured via `config.boot.kernelPackages` (including NVIDIA) automatically matches the LTS kernel in the rescue specialisation.

## Building Locally

Build the `zen-bore` kernel derivation locally (without touching your running system):

```bash
nix build .#zen-bore
```

See [docs/building.md](docs/building.md) for resource requirements, verification steps, and CI details.

## Binary Cache

No public binary cache is enabled yet in M0. The `build.yml` workflow includes optional, opt-in Cachix support controlled by repository variable `CACHIX_CACHE_NAME` and secret `CACHIX_AUTH_TOKEN`.

- When Cachix is not configured, workflows run cleanly without failing.
- Untrusted pull requests never receive cache upload credentials.
- Only open-source kernel derivations are built and eligible for caching; proprietary out-of-tree modules (such as NVIDIA drivers) are never uploaded.

## Verification

After booting into `zen-bore`, verify that BORE is genuinely compiled in and active:

```bash
# 1. Confirm kernel release includes -zen1-bore
uname -r

# 2. Confirm BORE sysctl exists and is enabled (1 = enabled, 0 = disabled)
sysctl kernel.sched_bore

# 3. Inspect BORE Kconfig options in the running kernel
zgrep -E 'CONFIG_SCHED_BORE|CONFIG_MIN_BASE_SLICE_NS|CONFIG_SCHED_ALT|CONFIG_ZEN_INTERACTIVE' /proc/config.gz

# 4. Inspect debugfs base slice tunable (requires debugfs mounted)
cat /sys/kernel/debug/sched/min_base_slice_ns
```

## Known Limitations

- **Experimental M0 status**: Flake evaluation, static checks, meta-patch generation, and patch dry-run against `v7.3.11-zen1` are verified; full kernel compilation and runtime boot testing are pending CI/hardware validation.
- **Generic `x86_64-linux` only**: Microarchitecture-tuned builds (`x86-64-v3`, older platforms) are planned for a later phase.
- **Zen + BORE context coupling**: Upstream BORE targets mainline Linux (`7.3.10`), while Zen Kernel (`7.3.11-zen1`) modifies two adjacent blocks in `kernel/sched/debug.c` and `kernel/sched/fair.c`. When Nixpkgs bumps `linux_zen` to a new major.minor series (e.g., `7.4`), `patches/` must be reviewed and updated rather than silently bypassed.
- **Local build cost**: Without a binary cache, building a full Linux kernel locally or on standard GitHub-hosted runners takes significant CPU time and disk space.

## Upstream Credits

- [Zen Kernel](https://github.com/zen-kernel/zen-kernel) — Desktop/interactive Linux kernel patchset
- [BORE Scheduler](https://github.com/firelzrd/bore-scheduler) by Masahito S — Burst-Oriented Response Enhancer CPU scheduler
- [NixOS / Nixpkgs](https://github.com/NixOS/nixpkgs) — `linux_zen`, `buildLinux`, and `linuxPackagesFor` infrastructure

## License

Original Nix expressions, scripts, documentation, and the Zen adaptation meta-patch in this repository are licensed under the **GNU General Public License v2.0 only (`GPL-2.0-only`)**. See [LICENSE](LICENSE).

Upstream kernel sources and third-party patches fetched by hash (including the BORE Scheduler patch) retain their respective authors, copyright notices, and licenses (`GPL-2.0-only`).

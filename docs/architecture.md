# Architecture

This document describes the technical design of `nix-kernels`, how it reuses Nixpkgs' kernel infrastructure, and how Zen Kernel and BORE Scheduler are integrated safely.

## Kernel Derivation vs. Kernel Package Set

NixOS distinguishes between two related concepts:

1. **Kernel derivation (`packages.x86_64-linux.*`)**:
   A single derivation (`linux-zen-bore-7.3.11`) producing `bzImage`, `System.map`, modules, and `configfile`. Useful for `nix build .#zen-bore`, CI artifact checks, and caching the kernel itself.
2. **Kernel package set (`legacyPackages.x86_64-linux.*`)**:
   Created via `pkgs.linuxPackagesFor kernel`. Contains `.kernel` plus every out-of-tree kernel module (`nvidiaPackages`, `zfs`, `v4l2loopback`, `wireguard`, etc.) built against that exact kernel and `modDirVersion`.

`boot.kernelPackages` in NixOS **must** receive a kernel package set (`legacyPackages.x86_64-linux.zen-bore`), never a bare kernel derivation.

## Reusing Nixpkgs `linux_zen`

`kernels/zen-bore.nix` does not duplicate Nixpkgs' `buildLinux` or `zen-kernels.nix` configuration. Instead, it calls `pkgs.linux_zen.override` to:

- Preserve all Nixpkgs `linux_zen` source fetching, `structuredExtraConfig` (`ZEN_INTERACTIVE`, `PREEMPT`, `HZ_1000`, `RCU_LAZY`, `IOSCHED_BFQ`, `FUTEX`, `NTSYNC`), and `common-config.nix` security mitigations.
- Preserve existing `linux_zen.kernelPatches` (`bridge_stp_helper`, `request_key_helper`) and append the BORE patch entry.
- Set `pname = "linux-zen-bore"`, `modDirVersion = "${baseZen.modDirVersion}-bore"`, and `LOCALVERSION = "\"-bore\""` so modules and `uname -r` are cleanly separated from vanilla Zen.
- Enforce `ignoreConfigErrors = false` so any failed or dropped Kconfig symbol fails the build immediately.
- Assert at evaluation time that `lib.versions.majorMinor pkgs.linux_zen.version == metadata.zen.majorMinor` so an incompatible Nixpkgs kernel series bump fails fast.

## Upstream Conflict Analysis (Zen 7.3 vs. BORE 7.0.6)

Investigation against Nixpkgs `08188e722768` (`v7.3.11-zen1`) and `firelzrd/bore-scheduler` `09d41733c49a` (`patches/stable/0001-linux7.3.10-bore-7.0.6.patch`) confirmed:

1. **Zen does not bundle BORE**: `kernel/sched/bore.c` is absent in `v7.3.11-zen1`.
2. **Patch compatibility**: 10 of 12 files modified by BORE apply cleanly to `v7.3.11-zen1`. Exactly two hunks conflict due to Zen-specific patches:
   - `kernel/sched/debug.c` (Hunk #3): Zen merges Project C (`7.3/prjc`), which inserts `#ifndef CONFIG_SCHED_ALT` between `base_slice_ns` and `latency_warn_ms`.
   - `kernel/sched/fair.c` (Hunk #3): Zen wraps `sysctl_sched_base_slice`, `normalized_sysctl_sched_base_slice`, and `sysctl_sched_migration_cost` in `#ifdef CONFIG_ZEN_INTERACTIVE`.
3. **Why a meta-patch instead of vendoring BORE**:
   Rather than copying ~1,600 lines of third-party BORE code into this repository, `kernels/zen-bore.nix` fetches the upstream BORE patch by pinned commit SHA and SRI hash via `pkgs.fetchurl`, then applies a ~50-line adaptation meta-patch (`patches/zen-7.3-bore-7.0.6-adapt.patch`) with `patch --batch --forward --fuzz=0`.
   - Upstream authorship and license remain explicit and untouched.
   - Any unexpected upstream line or context change fails immediately at `--fuzz=0`.

## Scheduler & Config Interactions

| Option | Setting in `zen-bore` | Notes |
| --- | --- | --- |
| `CONFIG_SCHED_BORE` | `y` | Enables BORE on top of EEVDF (`kernel/sched/fair.c`). |
| `CONFIG_MIN_BASE_SLICE_NS` | `2000000` | Upstream BORE default (2 ms lower bound; at `HZ=1000` yields 2 ms `base_slice_ns`). |
| `CONFIG_SCHED_ALT` | `n` | Disables Zen's Project C alternative schedulers (`alt_core.c`), which are mutually exclusive with `fair.c`/EEVDF/BORE. |
| `CONFIG_SCHED_CLASS_EXT` | `y` | Inherited from Nixpkgs `common-config.nix`; coexists directly with BORE 7.0.6 (`reweight_task_fair` is used natively; the legacy 2024 `0002-sched-ext-coexistence-fix.patch` is not needed on Linux 7.3). |
| `CONFIG_PREEMPT` | `y` | Inherited from Nixpkgs `linux_zen` (`PREEMPT_LAZY=n`). |
| `CONFIG_ZEN_INTERACTIVE` | `y` | Inherited from Nixpkgs `linux_zen`. |
| `CONFIG_MITIGATION_*` | Nixpkgs defaults | Security mitigations are never disabled. |

## Planned Roadmap

- **M1**: Complete full `zen-bore` kernel compilation in GitHub Actions `build.yml` and runtime boot verification on `x86_64-linux`.
- **M2**: Optional public binary cache (Cachix) for open-source kernel builds.
- **M3**: Additional microarchitecture targets (`x86-64-v3` and legacy `x86_64` profiles) as explicit opt-in outputs.

# Building & Verification

## Fast Local Checks (Recommended First)

Before compiling a full Linux kernel, validate flake evaluation, formatting, patch application, and kernel `.config` generation:

```bash
# Evaluate all flake outputs without building kernels
nix flake show
nix flake check --no-build

# Check Nix formatting (RFC-166 nixfmt)
nix build --no-link .#checks.x86_64-linux.formatting

# Verify output wiring and metadata
nix build --no-link --print-out-paths .#checks.x86_64-linux.outputs-sanity | xargs cat

# Verify upstream BORE patch fetches, adapts cleanly, applies to linux_zen src,
# runs Kconfig, and confirms CONFIG_SCHED_BORE=y (and related options)
nix build --no-link -L .#checks.x86_64-linux.zen-bore-config
```

`checks.x86_64-linux.zen-bore-config` typically completes in under 1–2 minutes and uses minimal `/nix/store` space (~250 KB for the resulting `.config`, plus temporary build space for unpacked kernel sources).

## Full Local Kernel Build

To build the `zen-bore` kernel derivation without modifying your installed system:

```bash
nix build .#zen-bore
```

To inspect the resulting artifacts:

```bash
ls -lh result/
grep -E 'sched_bore|update_burst_score_bore' result/System.map | head
```

Remove the symlink after inspection (`rm result`) so garbage collection can reclaim build outputs if desired.

## Estimated Build Resource Requirements

| Metric | Fast Kconfig Check (`zen-bore-config`) | Full Kernel Build (`packages.x86_64-linux.zen-bore`) |
| --- | --- | --- |
| Disk (temporary build + store) | ~2 GB temporary / < 1 MB final store | ~15–20 GB temporary / ~250–400 MB final store |
| RAM | ~2 GB | ~4–8 GB (scales with `-j` / CPU cores) |
| CPU Time (8-core desktop) | ~30–90 seconds | ~15–35 minutes |
| CPU Time (GitHub `ubuntu-latest`, 4 vCPU) | ~1–2 minutes | ~45–90 minutes |

## GitHub Actions Workflows

All workflows are designed for standard, free GitHub-hosted `ubuntu-latest` runners:

- **`check.yml`** (PRs and pushes to `main`): Runs `nix flake show`, `nix flake check --no-build`, `formatting`, `outputs-sanity`, `zen-bore-config`, `py_compile`, `statix`, and `deadnix`.
- **`build.yml`** (`workflow_dispatch` and kernel-file pushes to `main`): Frees ~25–30 GB of runner disk space, checks whether the output is already cached, compiles the selected kernel target, verifies `bzImage`, `System.map` BORE symbols, and `CONFIG_SCHED_BORE=y`, and posts a build summary.
- **`update.yml`** (daily at 04:00 UTC or `workflow_dispatch`): Runs `scripts/update.py --check`, applies updates only when upstream Zen or BORE versions actually change, verifies `zen-bore-config`, and opens a reviewable PR (never auto-merged).

## Optional Cachix Setup

To enable binary caching on `build.yml` without modifying workflow files:

1. Create a Cachix cache for open-source kernel builds.
2. Add repository variable `CACHIX_CACHE_NAME` in GitHub Settings -> Secrets and variables -> Actions -> Variables.
3. Add repository secret `CACHIX_AUTH_TOKEN` in GitHub Settings -> Secrets and variables -> Actions -> Secrets.

Untrusted pull requests never trigger `build.yml` push uploads, and `build.yml` only builds open-source kernel derivations (never proprietary out-of-tree modules).

## Updating Pinned Versions Manually

```bash
# Check whether newer Nixpkgs Zen or BORE stable releases exist
python3 scripts/update.py --check

# Apply updates to flake.lock and kernels/metadata.json and verify Kconfig
python3 scripts/update.py --apply
```

If upstream Zen or BORE introduces a new context conflict in `patches/`, `scripts/update.py --apply` will fail loudly during `zen-bore-config` verification so you can inspect and update `patches/` safely.

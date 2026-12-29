# nix-kernels

An experimental Nixpkgs overlay that adds the [BORE scheduler](https://github.com/firelzrd/bore-scheduler) to Linux Zen on `x86_64-linux`.

| Overlay attribute | Use |
| --- | --- |
| `pkgs.linuxPackages_zen_bore` | Select this in NixOS with `boot.kernelPackages`. |
| `pkgs.linux_zen_bore` | Build or inspect the kernel itself. |

## Use in NixOS

Add the input to your system flake and include `nix-kernels` in the arguments to `outputs` (or use `inputs.nix-kernels`).

```nix
inputs.nix-kernels.url = "github:W-874/nix-kernels";
```

Add this module to your host's `nixosSystem.modules` list.

```nix
{ nixpkgs.overlays = [ nix-kernels.overlays.default ]; }
```

If you already import Nixpkgs yourself and pass `nixpkgs.pkgs` to NixOS, add the overlay to that import's existing `overlays` list instead.

Select the kernel in your host configuration.

```nix
{ pkgs, ... }:
{
  boot.kernelPackages = pkgs.linuxPackages_zen_bore;
}
```

Keep driver and license settings in your system configuration. The NixOS NVIDIA module selects its driver from `config.boot.kernelPackages`. Check compatibility with any external modules before rebooting.

See the [example flake](examples/flake.nix) and [optional rescue entry](examples/rescue-specialisation.nix). Keep your hardware and bootloader modules in place. Build first, then install the next boot generation if the build succeeds.

```bash
sudo nixos-rebuild build --flake .#your-host
sudo nixos-rebuild boot --flake .#your-host
```

After reboot, check for the `-bore` suffix and a value of `1` for the scheduler.

```bash
uname -r
sysctl kernel.sched_bore
```

## Compatibility and migration

The overlay uses your system's `linux_zen`. The [metadata](kernels/metadata.json) tracks the supported kernel series and the exact BORE patch. The current baseline is Zen 7.3.11-zen1 with BORE 7.0.6. A different major.minor series fails evaluation. Even within a series, patch conflicts are possible. Keep a working boot generation available.

The old `legacyPackages` outputs and `pkgs.nix-kernels` namespace have been removed. Apply the overlay above and replace the old Zen + BORE selection with `pkgs.linuxPackages_zen_bore`. For plain Zen, use `pkgs.linuxPackages_zen`. For the distribution default, use `pkgs.linuxPackages`. The standalone `#zen` and `#lts` aliases have also been removed.

## Build from this repository

Standalone builds use this repository's lockfile. Run the checks before compiling the kernel.

```bash
nix flake check
nix build .#zen-bore  # equivalent to nix build
```

See [building and verification](docs/building.md) for CI and caching, and [architecture](docs/architecture.md) for the patch and Kconfig details.

## Upstream Credits

- [Zen Kernel](https://github.com/zen-kernel/zen-kernel) — Desktop/interactive Linux kernel patchset
- [BORE Scheduler](https://github.com/firelzrd/bore-scheduler) by Masahito S — Burst-Oriented Response Enhancer CPU scheduler
- [NixOS / Nixpkgs](https://github.com/NixOS/nixpkgs) — `linux_zen`, `buildLinux`, and `linuxPackagesFor` infrastructure

## License

Original Nix expressions, scripts, documentation, and the Zen adaptation meta-patch in this repository are licensed under the **GNU General Public License v2.0 only (`GPL-2.0-only`)**. See [LICENSE](LICENSE).

Upstream kernel sources and third-party patches fetched by hash (including the BORE Scheduler patch) retain their respective authors, copyright notices, and licenses (`GPL-2.0-only`).

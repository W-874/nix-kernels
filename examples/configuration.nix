# SPDX-License-Identifier: GPL-2.0-only
# Example NixOS configuration using Linux Zen + BORE as the default kernel.
#
# Important: `boot.kernelPackages` expects a kernel package set (from
# `legacyPackages.x86_64-linux.zen-bore`), NOT a raw kernel derivation (from
# `packages.x86_64-linux.zen-bore`).
{
  inputs,
  pkgs,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;
  kernelSets = inputs.nix-kernels.legacyPackages.${system};
in
{
  # 1. Default boot kernel: Linux Zen + BORE Scheduler.
  boot.kernelPackages = kernelSets.zen-bore;

  # To switch back to vanilla Zen (for A/B performance comparison):
  #   boot.kernelPackages = kernelSets.zen;
  #
  # To switch back to nixpkgs official LTS:
  #   boot.kernelPackages = pkgs.linuxPackages;

  # 2. Optional BORE runtime sysctl settings (defaults shown).
  #    Set `kernel.sched_bore = 0` to disable BORE at runtime without rebooting.
  boot.kernel.sysctl = {
    "kernel.sched_bore" = 1;
  };

  # 3. Out-of-tree kernel modules (e.g., NVIDIA) MUST follow
  #    `config.boot.kernelPackages` so both the default Zen + BORE boot entry
  #    and any rescue specialisation build matching kernel modules.
  #
  # Uncomment below (and add `config` to the module arguments above) if your
  # system uses an NVIDIA GPU:
  #
  # services.xserver.videoDrivers = [ "nvidia" ];
  # hardware.nvidia = {
  #   modesetting.enable = true;
  #   open = false; # Set to true for Turing+ GPUs where supported
  #   package = config.boot.kernelPackages.nvidiaPackages.stable;
  # };
}

# SPDX-License-Identifier: GPL-2.0-only
{
  lib,
  pkgs,
  metadata ? builtins.fromJSON (builtins.readFile ./metadata.json),
}:

let
  baseZen = pkgs.linux_zen;
  zenMajorMinor = lib.versions.majorMinor baseZen.version;
  expectedMajorMinor = metadata.zen.majorMinor;

  # Fail fast rather than silently applying a mismatched scheduler patch or
  # falling back to unpatched Zen when nixpkgs moves to a new kernel series.
  checkedBaseZen =
    if zenMajorMinor == expectedMajorMinor then
      baseZen
    else
      throw ''
        nix-kernels: nixpkgs linux_zen is version ${baseZen.version} (series ${zenMajorMinor}),
        but kernels/metadata.json pins BORE ${metadata.bore.version} for Linux ${expectedMajorMinor}.
        Update kernels/metadata.json and patches/ before building zen-bore.
      '';

  upstreamBorePatch = pkgs.fetchurl {
    name = "bore-${metadata.bore.version}-upstream.patch";
    url = "https://raw.githubusercontent.com/${metadata.bore.owner}/${metadata.bore.repo}/${metadata.bore.rev}/${metadata.bore.patchPath}";
    hash = metadata.bore.hash;
  };

  adaptationPatch = ../${metadata.bore.adaptationPatch};

  adaptedBorePatch =
    pkgs.runCommand "linux-zen-${zenMajorMinor}-bore-${metadata.bore.version}.patch"
      {
        nativeBuildInputs = [ pkgs.patch ];
      }
      ''
        cp ${upstreamBorePatch} "$out"
        chmod +w "$out"
        patch --batch --forward --fuzz=0 "$out" < ${adaptationPatch}
      '';

  basePatches =
    checkedBaseZen.kernelPatches or [
      pkgs.kernelPatches.bridge_stp_helper
      pkgs.kernelPatches.request_key_helper
    ];

  boreKernelPatch = {
    name = "bore-scheduler-${metadata.bore.version}";
    patch = adaptedBorePatch;
    structuredExtraConfig = with lib.kernel; {
      # Enable BORE scheduler on EEVDF and ensure Zen's Project C alternative
      # scheduler (SCHED_ALT) remains disabled so fair.c/core.c are compiled.
      SCHED_BORE = yes;
      SCHED_ALT = no;
      MIN_BASE_SLICE_NS = freeform "2000000";
      LOCALVERSION = freeform ''"-bore"'';
    };
  };
in
checkedBaseZen.override {
  kernelPatches = basePatches ++ [ boreKernelPatch ];
  argsOverride = {
    pname = "linux-zen-bore";
    modDirVersion = "${checkedBaseZen.modDirVersion}-bore";
    ignoreConfigErrors = false;
    extraMeta = (checkedBaseZen.meta or { }) // {
      description = "Linux Zen kernel with the BORE (Burst-Oriented Response Enhancer) CPU scheduler";
      homepage = "https://github.com/W-874/nix-kernels";
      license = lib.licenses.gpl2Only;
      platforms = [ "x86_64-linux" ];
    };
    extraPassthru = {
      boreVersion = metadata.bore.version;
      boreRev = metadata.bore.rev;
      borePatch = adaptedBorePatch;
    };
  };
}

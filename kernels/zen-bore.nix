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

        # Verify every unified-diff hunk header matches its actual old/new line
        # counts so GNU patch can never silently drop trailing hunks in a file.
        awk '
          function check_hunk() {
            if (!in_hunk) return
            if (got_old != exp_old || got_new != exp_new) {
              printf("Hunk line-count mismatch at line %d (%s): expected (%d, %d), got (%d, %d)\n",
                     hunk_line, hunk_hdr, exp_old, exp_new, got_old, got_new) > "/dev/stderr"
              exit 1
            }
            in_hunk = 0
          }
          /^@@ -[0-9]+(,[0-9]+)? \+[0-9]+(,[0-9]+)? @@/ {
            check_hunk()
            hunks++
            in_hunk = 1
            hunk_line = NR
            hunk_hdr = $0
            split($2, a, ",")
            split($3, b, ",")
            exp_old = (length(a) > 1) ? a[2] + 0 : 1
            exp_new = (length(b) > 1) ? b[2] + 0 : 1
            got_old = 0
            got_new = 0
            next
          }
          in_hunk {
            if ($0 ~ /^(diff --git |--- |\+\+\+ |-- )/) {
              check_hunk()
              next
            }
            c = substr($0, 1, 1)
            if (c == "-") {
              got_old++
            } else if (c == "+") {
              got_new++
            } else if (c == " " || $0 == "") {
              got_old++
              got_new++
            } else if (c == "\\") {
              next
            } else {
              printf("Unexpected line %d inside hunk starting at line %d: %s\n", NR, hunk_line, $0) > "/dev/stderr"
              exit 1
            }
          }
          END {
            check_hunk()
            if (hunks == 0) {
              print "No unified-diff hunks found in adapted patch" > "/dev/stderr"
              exit 1
            }
            printf("Verified %d unified-diff hunks with exact line counts.\n", hunks)
          }
        ' "$out"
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
      LOCALVERSION = freeform "-bore";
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

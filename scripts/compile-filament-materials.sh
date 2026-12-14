#!/bin/sh
# Compile all 13 shared Linkpoint .mat material sources into v81 Metal
# mobile feature-level-1 .filamat bundles in Linkpoint/Materials/.
#
# Expands `//!include <file>` directives from <materials_dir>/include/
# before invoking `matc 1.81.0` (`--platform mobile --api metal --feature-level 1`),
# matching Linkpoint-Android's compilation pipeline.
#
# Usage:
#   MATC=/path/to/filament-1.81.0/bin/matc sh scripts/compile-filament-materials.sh [path-to-materials-dir]
set -eu

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MATC="${MATC:-matc}"
OUT_DIR="$REPO_ROOT/Linkpoint/Materials"
MATERIALS_DIR="${1:-}"

VERSION="$("$MATC" --version 2>/dev/null || true)"
if [ "$VERSION" != "81" ]; then
  echo "FAIL: matc --version reported '$VERSION', expected '81' (Filament 1.81.0)." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

MATS="clouds flat particle particle_add prim prim_blend prim_lit prim_lit_mask sky stars terrain underwater water"
INCLUDES="atmosphere.glsl pbr_lit_base_sample.glsl pbr_lit_channels.glsl pbr_lit_helpers.glsl pbr_lit_normal_and_post.glsl pbr_lit_params.glsl pbr_water_fog.glsl pbr_water_fog_helpers.glsl pbr_water_fog_params.glsl"
LINKPOINT_ANDROID_SHA="a68d13fbb6b055a9bd2d4d42f929b4e441a7c6c4"

expected_shader_sha256() {
  case "$1" in
    include/atmosphere.glsl)               echo "c3ec4d943cba37a974c0f146652569adc8d3efb10fbc208873adca6be46dfc14" ;;
    include/pbr_lit_base_sample.glsl)      echo "139733c9ec7ec0926093a13a325506ab87eb2a073967d1a4e021f4327ce86a5c" ;;
    include/pbr_lit_channels.glsl)         echo "1aca329c52900ee7342e09f3b0fe43623f81a9c88b915a893f51f06fbde52751" ;;
    include/pbr_lit_helpers.glsl)          echo "6767f599500f191e5ccea6e308d6cd3989dd0f08541922b15e0dcb210d125403" ;;
    include/pbr_lit_normal_and_post.glsl)  echo "97c4d274c40f27cddc6be2be4d0160079be1587f351993f2cad15a0dbf9302ab" ;;
    include/pbr_lit_params.glsl)           echo "b8ca4459051ec49cebe82a38382bae140667df992af04b5d405a82815e6b1163" ;;
    include/pbr_water_fog.glsl)            echo "6e8257805d32fb6501ef8dd4d5e73f419e7cb57c1e28c6b16af503253e364691" ;;
    include/pbr_water_fog_helpers.glsl)    echo "e598b72bf963a77824d4769361b50ad429b7fa7c4785167d7ca8b26482354e98" ;;
    include/pbr_water_fog_params.glsl)     echo "07e0fd5c71717871e95c870414bf4354faddc1102b7280bd8215af6e85fee051" ;;
    clouds.mat)              echo "3bfa48250f0863bdd37d37123034662a54cee67dfb92171a82ea7eb9c4a4004a" ;;
    flat.mat)                echo "5e77a6dc8a19e56be8b47dd08847e3c76319b19f014ebca103026e84d3a0cfa4" ;;
    particle.mat)            echo "9e417b98adf00adcb5a92a891187e7557456a207e6c62663d9fb940f73c4eb3b" ;;
    particle_add.mat)        echo "b4f05faa0177c7f45d1d2d12e85104b742c78caf7bdd4703deee60f66f1e406f" ;;
    prim.mat)                echo "57a8721f0b0dd76cd4c87489773807489fa83fa7e4518e1c1bdcc20e07737cda" ;;
    prim_blend.mat)          echo "4be65339540ab06fbda9b19ea17d16071e46025a9a4695b104a24b3b5ee6b40f" ;;
    prim_lit.mat)            echo "efc3ea87e76153512aab8c15fd44d07609b4ef6342fb997048352de741f509a7" ;;
    prim_lit_mask.mat)       echo "cbf202145cdfe830610508f5a66a89202e3fb4db825a6be1323abc193a296523" ;;
    sky.mat)                 echo "c20ca1c662523c0e058f5af6d20df748d75faa423c9b3c8111f8440a03ea9557" ;;
    stars.mat)               echo "3b7add4a5d0330714c034acb491b497ab35396c53a390a3ebd1d1f3bf019b452" ;;
    terrain.mat)             echo "a3ef22bea372ac06fe8bd73a7e1040b3562865976b51534cfc4475e65ebefa4c" ;;
    underwater.mat)          echo "57d5c118a845f210a51f58742daff4e454459ae0b948421feca7becbd4092b13" ;;
    water.mat)               echo "1750463a93bd445c93c4e1449cacc53f70fe0a8446ef34f0ab9a06ec3ccd8afd" ;;
    *)
      echo "FAIL: No pinned SHA-256 digest for shader source '$1'" >&2
      return 1
      ;;
  esac
}

if [ -z "$MATERIALS_DIR" ]; then
  MATERIALS_DIR="$TMP_DIR/materials"
  mkdir -p "$MATERIALS_DIR/include"
  echo "== Fetching canonical .mat sources from Kaleaon/Linkpoint-Android@${LINKPOINT_ANDROID_SHA}..."
  for inc in $INCLUDES; do
    curl -sfL "https://raw.githubusercontent.com/Kaleaon/Linkpoint-Android/${LINKPOINT_ANDROID_SHA}/materials/include/${inc}" \
      -o "$MATERIALS_DIR/include/${inc}"
    sh "$REPO_ROOT/scripts/verify-sha256.sh" "$MATERIALS_DIR/include/${inc}" "$(expected_shader_sha256 "include/${inc}")"
  done
  for m in $MATS; do
    curl -sfL "https://raw.githubusercontent.com/Kaleaon/Linkpoint-Android/${LINKPOINT_ANDROID_SHA}/materials/${m}.mat" \
      -o "$MATERIALS_DIR/${m}.mat"
    sh "$REPO_ROOT/scripts/verify-sha256.sh" "$MATERIALS_DIR/${m}.mat" "$(expected_shader_sha256 "${m}.mat")"
  done
fi

mkdir -p "$OUT_DIR"

python3 - "$MATERIALS_DIR" "$OUT_DIR" "$MATC" $MATS << 'EOF'
import os, re, subprocess, sys, tempfile

mat_dir, out_dir, matc = sys.argv[1], sys.argv[2], sys.argv[3]
mats = sys.argv[4:]
inc_dir = os.path.join(mat_dir, "include")

def expand_includes(text):
    def repl(match):
        inc_path = os.path.join(inc_dir, match.group(1).strip())
        with open(inc_path, "r", encoding="utf-8") as f:
            return f.read()
    return re.sub(r'^\s*//!include\s+(.+)$', repl, text, flags=re.MULTILINE)

with tempfile.TemporaryDirectory() as tmp:
    for name in mats:
        src_path = os.path.join(mat_dir, f"{name}.mat")
        with open(src_path, "r", encoding="utf-8") as f:
            expanded = expand_includes(f.read())
        expanded_path = os.path.join(tmp, f"{name}.mat")
        with open(expanded_path, "w", encoding="utf-8") as f:
            f.write(expanded)
        out_path = os.path.join(out_dir, f"{name}.filamat")
        subprocess.run(
            [matc, "--platform", "mobile", "--api", "metal", "--feature-level", "1", "-o", out_path, expanded_path],
            check=True,
        )
        print(f"Compiled {name}.filamat (v81 Metal mobile FL1)")
EOF

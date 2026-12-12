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

if [ -z "$MATERIALS_DIR" ]; then
  MATERIALS_DIR="$TMP_DIR/materials"
  mkdir -p "$MATERIALS_DIR/include"
  echo "== Fetching canonical .mat sources from Kaleaon/Linkpoint-Android..."
  curl -sfL "https://raw.githubusercontent.com/Kaleaon/Linkpoint-Android/main/materials/include/atmosphere.glsl" \
    -o "$MATERIALS_DIR/include/atmosphere.glsl"
  for m in $MATS; do
    curl -sfL "https://raw.githubusercontent.com/Kaleaon/Linkpoint-Android/main/materials/${m}.mat" \
      -o "$MATERIALS_DIR/${m}.mat"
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

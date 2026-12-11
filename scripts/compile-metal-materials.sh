#!/bin/sh
# Compile the 13 shared Linkpoint `.mat` sources into Metal v81 `.filamat`
# binaries using Filament 1.81.0 `matc` (`--platform mobile --api metal
# --feature-level 1 --optimize-size`).
#
# Usage:
#   MATC=/path/to/matc MATINFO=/path/to/matinfo \
#     sh scripts/compile-metal-materials.sh [path-to-Linkpoint-Android/materials]
set -eu

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC_DIR="${1:-$REPO_ROOT/../Linkpoint-Android/materials}"
OUT_DIR="$REPO_ROOT/Linkpoint/Materials"
MATC="${MATC:-matc}"
MATINFO="${MATINFO:-matinfo}"
EXPECTED_VERSION="81"

command -v "$MATC" >/dev/null 2>&1 || { echo "FAIL: matc not found (set MATC=/path/to/matc)." >&2; exit 1; }
VER="$("$MATC" --version | tr -d '[:space:]')"
if [ "$VER" != "$EXPECTED_VERSION" ]; then
  echo "FAIL: matc version is $VER, expected $EXPECTED_VERSION (Filament 1.81.0)." >&2
  exit 1
fi

[ -d "$SRC_DIR" ] || { echo "FAIL: material source dir not found: $SRC_DIR" >&2; exit 1; }
mkdir -p "$OUT_DIR"

python3 - "$SRC_DIR" "$OUT_DIR" "$MATC" "$MATINFO" "$EXPECTED_VERSION" <<'PYEOF'
import os, re, subprocess, sys, tempfile

src_dir, out_dir, matc, matinfo, expected_ver = sys.argv[1:6]
inc_dir = os.path.join(src_dir, "include")

materials = [
    "clouds", "flat", "particle", "particle_add", "prim", "prim_blend",
    "prim_lit", "prim_lit_mask", "sky", "stars", "terrain", "underwater", "water",
]

def expand_includes(text: str) -> str:
    def repl(match):
        inc_path = os.path.join(inc_dir, match.group(1).strip())
        with open(inc_path, "r", encoding="utf-8") as fh:
            return fh.read()
    return re.sub(r'^\s*//!include\s+(\S+)\s*$', repl, text, flags=re.MULTILINE)

for name in materials:
    mat_path = os.path.join(src_dir, f"{name}.mat")
    with open(mat_path, "r", encoding="utf-8") as fh:
        expanded = expand_includes(fh.read())
    with tempfile.NamedTemporaryFile("w", suffix=".mat", delete=False, encoding="utf-8") as tf:
        tf.write(expanded)
        tmp_path = tf.name
    out_path = os.path.join(out_dir, f"{name}.filamat")
    try:
        subprocess.run(
            [matc, "--platform", "mobile", "--api", "metal", "--feature-level", "1", "--optimize-size", "-o", out_path, tmp_path],
            check=True,
        )
    finally:
        os.unlink(tmp_path)

    info = subprocess.check_output([matinfo, out_path], text=True)
    ver = next((l.split(":")[1].strip() for l in info.splitlines() if l.strip().startswith("Version:")), "")
    if ver != expected_ver:
        sys.exit(f"FAIL: {name}.filamat version is {ver}, expected {expected_ver}")
    print(f"OK {name}.filamat (version {ver}, {os.path.getsize(out_path)} bytes)")
PYEOF

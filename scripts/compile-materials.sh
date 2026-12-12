#!/usr/bin/env bash
set -euo pipefail

# Compiles all canonical Filament .mat sources in materials/ into
# mobile Metal .filamat bundles under Linkpoint/Materials/.
# iOS form of Android PR #120's tools/compile_materials.sh: same
# include expansion + matc version check, but --api=metal ONLY.
# Android's OpenGL ES / Vulkan bundles must never be copied here.
#
# Required binary: Filament `matc` matching the pinned Filament
# version (1.81.0 -> matc material version 81, see
# Linkpoint/FilamentVersion.swift).
# Download from: https://github.com/google/filament/releases/tag/v1.81.0
#   - macOS:   filament-v1.81.0-mac.tgz     -> filament/bin/matc
#   - Linux:   filament-v1.81.0-linux.tgz   -> filament/bin/matc
# (Linux matc cross-compiles Metal bundles; verified cycle 466.)
#
# Usage:
#   MATC=/path/to/matc ./scripts/compile-materials.sh
#   # or if `matc` is already on your PATH:
#   ./scripts/compile-materials.sh
#
# Freshness gate (Android CI/publish semantics): after running,
#   git diff --exit-code -- Linkpoint/Materials
#   git status --porcelain -- Linkpoint/Materials   # must be empty

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MATC_BIN="${MATC:-$(command -v matc || true)}"
SRC_DIR="${ROOT_DIR}/materials"
INCLUDE_DIR="${SRC_DIR}/include"
OUT_DIR="${ROOT_DIR}/Linkpoint/Materials"
VERSION_SWIFT="${ROOT_DIR}/Linkpoint/FilamentVersion.swift"

if [[ -z "${MATC_BIN}" || ! -x "${MATC_BIN}" ]]; then
    echo "ERROR: Filament 'matc' binary not found." >&2
    echo "Download Filament v1.81.0 tools from https://github.com/google/filament/releases/tag/v1.81.0" >&2
    echo "and run: MATC=/path/to/filament/bin/matc ./scripts/compile-materials.sh" >&2
    exit 1
fi

# Verify matc material format version matches the Filament pin.
FILAMENT_VERSION="$(sed -nE 's/.*static let target = "([0-9]+\.[0-9]+\.[0-9]+)".*/\1/p' "${VERSION_SWIFT}" | head -n 1)"
if [[ -z "${FILAMENT_VERSION}" ]]; then
    echo "ERROR: Could not parse Filament version from ${VERSION_SWIFT}" >&2
    exit 1
fi
EXPECTED_MATC_VERSION="$(echo "${FILAMENT_VERSION}" | cut -d. -f2)"
ACTUAL_MATC_VERSION="$("${MATC_BIN}" --version 2>/dev/null | tr -d '[:space:]' || true)"

if [[ "${ACTUAL_MATC_VERSION}" != "${EXPECTED_MATC_VERSION}" ]]; then
    echo "ERROR: matc version mismatch." >&2
    echo "  Expected matc material version: ${EXPECTED_MATC_VERSION} (for Filament ${FILAMENT_VERSION})" >&2
    echo "  Actual matc --version output:   ${ACTUAL_MATC_VERSION:-<empty>}" >&2
    exit 1
fi

mkdir -p "${OUT_DIR}"

TMP_DIR="$(mktemp -d)"
cleanup() {
    rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

# Expand `//!include <file>` directives from materials/include/.
expand_includes() {
    local src_file="$1"
    local dst_file="$2"
    : > "${dst_file}"
    while IFS= read -r line || [[ -n "${line}" ]]; do
        if [[ "${line}" =~ ^[[:space:]]*//!include[[:space:]]+([^[:space:]]+)[[:space:]]*$ ]]; then
            local inc_name="${BASH_REMATCH[1]}"
            local inc_path="${INCLUDE_DIR}/${inc_name}"
            if [[ ! -f "${inc_path}" ]]; then
                echo "ERROR: Include file '${inc_path}' referenced by '${src_file}' not found." >&2
                exit 1
            fi
            cat "${inc_path}" >> "${dst_file}"
            printf '\n' >> "${dst_file}"
        else
            printf '%s\n' "${line}" >> "${dst_file}"
        fi
    done < "${src_file}"
}

echo "Using matc: ${MATC_BIN} (material version ${ACTUAL_MATC_VERSION}, Filament ${FILAMENT_VERSION})"

shopt -s nullglob
mat_files=("${SRC_DIR}"/*.mat)
if [[ ${#mat_files[@]} -eq 0 ]]; then
    echo "ERROR: No .mat files found in ${SRC_DIR}" >&2
    exit 1
fi

for mat in "${mat_files[@]}"; do
    base="$(basename "${mat}" .mat)"
    expanded="${TMP_DIR}/${base}.mat"
    out="${OUT_DIR}/${base}.filamat"
    expand_includes "${mat}" "${expanded}"
    echo "Compiling ${base}.mat -> ${out}"
    "${MATC_BIN}" \
        --platform=mobile \
        --api=metal \
        --optimize-size \
        --output="${out}" \
        "${expanded}"
done

echo "Done. Compiled ${#mat_files[@]} Metal material bundles into ${OUT_DIR}."

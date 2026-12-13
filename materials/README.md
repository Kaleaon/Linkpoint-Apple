# Filament Material Shaders (`.mat` → Metal `.filamat`) — iOS

## Canonical Sources & Mandatory Pre-Compilation (`matc` 1.81.0)

All canonical Filament `.mat` shader sources live in `materials/`
(with shared GLSL includes in `materials/include/`), mirroring
Android PR #120 (feature `38016ee5`, HEAD form `22052949`).
Every shader is pre-compiled offline with Filament **v1.81.0**
`matc` (`--platform=mobile --api=metal --optimize-size`) into
`Linkpoint/Materials/<name>.filamat` so iOS loads Metal shaders
from the app bundle without on-device compilation stalls.

**Never copy Android's `.filamat` bundles here.** Android compiles
`--api=opengl --api=vulkan`; a Filament Metal backend cannot load
GLES/Vulkan shader packages. The `.mat` sources are shared, the
compiled bundles are per-backend.

Whenever you add or modify a `.mat` file in `materials/` (or an
include in `materials/include/`), you **must** re-compile and
commit the updated Metal `.filamat` bundles before opening a PR:

```bash
MATC=/path/to/filament-v1.81.0/filament/bin/matc ./scripts/compile-materials.sh
git diff --exit-code -- Linkpoint/Materials
git status --porcelain -- Linkpoint/Materials   # must be empty
```

`scripts/compile-materials.sh` verifies that `matc --version`
matches the Filament version pinned in
`Linkpoint/FilamentVersion.swift` (1.81.0 → material version 81)
and expands `//!include <file>` directives from
`materials/include/` before invoking `matc`. Linux `matc`
cross-compiles the Metal bundles (verified mirror cycle 466:
all 20 materials); macOS `matc` works the same way.

Download Filament **v1.81.0** from the official GitHub Releases:

- macOS: `https://github.com/google/filament/releases/download/v1.81.0/filament-v1.81.0-mac.tgz`
- Linux: `https://github.com/google/filament/releases/download/v1.81.0/filament-v1.81.0-linux.tgz`

## No duplicate sources, no source-preference loading

Duplicate `.mat` copies beside the bundles are forbidden (the
former `Linkpoint/weather_precip.mat` duplicate was removed in
cycle 466; `materials/weather_precip.mat` is the only source).
Loading is precompiled-bundle-only — there is no
prefer-source-over-bundle path and iOS bundles no on-device
material compiler fallback. A missing bundle is a build defect
caught by the freshness gate, not a runtime compile trigger.
Contract: `Linkpoint/MaterialBundlePolicy.swift`.

# Filament upload isolation + glow grading — iOS (cycle 439, STAGED)

Target: Android PR58 `e66ea60000914d798d0eaf7a6cbc04d10acc0f68`
(7 files, +176/-21; evidence `android-e66ea600-commit.txt`, PAT
read STATUS 200). Staged behind s896; queue behind staged-cycle438.
No push/landing to Kaleaon/Linkpoint-Apple (remote head 22510a82
per brief), flag not re-asked. Apple proof pending (no Xcode).

## Android semantics (exact)

- `FilamentTextureUploads.kt` (+74): sole `Texture.PixelBufferDescriptor`
  reference in viewer/world, single `@Suppress("DEPRECATION")`
  (Filament 1.81.0 deprecates it; all three `setImage` overloads
  still require it). Three `uploadImage` overloads: full 2D level;
  sub-rect (x/y/w/h); 3D slice/cubemap face (x/y/z/w/h/depth,
  face = zOffset, depth = 1).
- Rerouted call sites (args unchanged): GpuTextures ×3 (media dirty
  sub-rect, placeholder, decoded — RGBA/UBYTE level 0, mipmaps
  after when levels > 1), Materials white 1×1 + white-cube 6 faces,
  ReflectionsManager level×face RGB/UINT_10F_11F_11F_REV,
  Terrain composition R/UBYTE.
- `WorldRenderer.syncGlow`: `@Suppress` removed;
  LINEAR→`ToneMapper.Linear`, ACES→`ACES`, FILMIC→`Filmic`,
  NEUTRAL→`Linear`; `ColorGrading.Builder.toneMapper(...)`,
  exposure/contrast/saturation/`whiteBalance(temperature, 0f)`;
  `view.colorGrading =` property. Replace assigns new before
  destroying old; disable clears before destroying old.
- `destroy()`: `view.colorGrading = null` before
  `destroyColorGrading`, before `destroyView`.
- `FilamentDeprecationGuardTest` (+83): static guard for all above.

## iOS translation

`FilamentUploadGradingPolicy.swift` pins the seam file name, the
3 upload kinds, the 7 call sites with formats, the tone-mapper
map, builder step order, replace/disable/destroy step orders, and
a source-scan guard analogue (sole-seam, exactly one suppression,
no `.toneMapping(`/`setToneMapping(`/`setColorGrading(`,
clear-before-destroy ordering). iOS parameters: Filament Metal
via iosArm64/iosSimulatorArm64 XCFramework, single-window touch
shell (safe areas do not inset renderer internals), strict
lifecycle (uploads/grading swaps only while scene active; no
background GPU claim). No iOS WorldRenderer upload/grading wiring
exists yet — honestly unwired, nothing faked. Not a macOS copy.

## Catch-up

- G-439-1: s896 landing (queue behind …438), Joe go-ahead.
- G-439-2: real iOS seam file + WorldRenderer wiring on Metal
  (C++ PixelBufferDescriptor interop, ColorGrading/ToneMapper).
- G-439-3: Xcode build + device/simulator proof.
- G-439-4: base untouched (U-67 in flight).

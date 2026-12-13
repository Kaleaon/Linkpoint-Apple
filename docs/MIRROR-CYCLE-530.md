# Mirror cycle 530 — iOS leg

Android PR #332 "Unify wearable codecs and
avatar_lad.xml slider bounds" (merge
629029d6982ecadc342408e9bb54691a5625531b, 9 files
+682/-470) mirrored to iOS as
`Linkpoint/WearableCodecPolicy.swift` +
`LinkpointTests/WearableCodecPolicyTests.swift`
(15 tests).

Landed: (filled at close)

Contract: one canonical LLWearable codec — parse
versions 16...22, UTF-8 BOM + trailing NUL strip,
CRLF, name + optional description without consuming
section headers, typed permissions (owner∩base
modifiable) and sale info, type code, parameter and
texture entries in insertion order including unknown
IDs and NULL_UUID textures; serialize always v22,
description line then permissions with no extra blank
line, %.6f-trimmed true-range floats, %08x masks.
Slider side: valueMin/valueMax normalized conversion
(cycle-487 policy reused), type-aware sliderFor,
sliderById with editable/shape precedence on shared
IDs (656/675/676/678), withVisualParams preserving
unedited state, applyToVisualParams type-filtered
with rounded bytes, createDefault from specs/seed.

Prior iOS credit: cycle-479 SsaWearableAssetCodec
(shape-only; description dropped, raw blocks, sorted
%.4f, blank line — superseded by this contract at
wiring), cycle-487 BodyShapeEditorPolicy bounds +
conversion, 83-slider ShapeSliderCatalog. Non-shape
slider catalogs (skin/hair/eyes/clothing bounds
hydration from wireParams) are base-table work
(U-67); specs arrive as input here.

Defects not copied: applyToVisualParams byte
truncation (rounds here); deprecated wrapper types
(no iOS binary surface to preserve); non-finite
serialize-as-0 pinned, not silent; duplicate-ID
last-wins/first-position pinned; PR-body sliderById
name vs landed sliderFor/SLIDER_BY_ID semantics
pinned as landed. See header of the policy file.

Policy only, UNVERIFIED-ON-APPLE (no Xcode here;
Appetize owed). Catch-up: G-530-1 live wiring
(rewire SsaWearableAssetCodec call sites /
WearablesController / Shape Studio save+fetch onto
the canonical codec, NULL-texture filtering at the
legacy-baking call site, non-shape catalogs when
base supplies them), G-530-2 Appetize/Xcode verdict.
Shared-core candidate for base U-67: the canonical
codec + slider-bounds contract itself (base
untouched this cycle).

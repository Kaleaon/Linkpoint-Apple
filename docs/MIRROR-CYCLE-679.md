# Mirror cycle 679 — iOS leg

Origin: Android `9319d16e..124577fc` (PR #1196, genuine commit `76d88170`:
harden native OpenJPEG J2K decoder, fix cap-increase re-decode, wire CI
tests) and Apple `75a77924..b85db659` (47-commit Stitch merge burst,
already on iOS — origin, nothing to mirror back).

## Contract extracted

1. **Cap-increase re-decode**: a completed non-preview cache entry only
   satisfies a request when its `targetMaxDimension` is at least the
   requested clamped target; otherwise the texture re-decodes (from cached
   raw bytes, no extra HTTP). Already present on iOS:
   `IosTextureFetchSource.observeFullAsync` serves `fullCache` only when
   `cached.targetMaxDimension >= targetMaxDimension` and otherwise falls
   through to a fresh decode. No change needed.
2. **SIZ pre-validation**: validate the JPEG 2000 main-header SIZ marker
   (0xFF51) before the decoder sees it — components <= 4, precision <= 16,
   no subsampling (dx = dy = 1), tile count <= 4096, source-pixel ceiling,
   overflow-safe offset/tile arithmetic — so hostile headers cannot drive
   large allocations inside the decoder. Missing on iOS: ImageIO received
   codestreams unvalidated.

## Landed (iOS parameters)

- `Linkpoint/J2kSizValidationPolicy.swift` — pure Foundation policy
  translating the Android limits; raw codestreams and JP2 containers
  (signature box + bounded `jp2c` box walk) validated, non-JPEG-2000 data
  (PNG/JPEG) passes through as `.notJpeg2000`. Source-pixel ceiling
  defaults to 2048x2048 (the Second Life texture maximum).
- `Linkpoint/IosTextureFetchSource.swift` — `decodeImageToRgba8` rejects
  `.invalidInput` / `.unsupported` / `.imageTooLarge` before any
  `CGImageSource` call.
- `LinkpointTests/J2kSizValidationPolicyTests.swift` — 8 XCTest cases
  (valid, pass-through, component/precision/subsampling limits, oversize,
  tile ceiling, malformed structure, JP2 container).
- `project.pbxproj` — C679 file/build/group/Sources entries.

## Verification

UNVERIFIED-ON-APPLE (no Xcode on this VM): `swift_balance` via vectors.py
import, Python replica of the policy against the test vectors, exact-anchor
asserts on wiring/pbxproj, no trailing whitespace. CI/Appetize verdict owed
on the landed head (G-679-1).

## Catch-up

- G-679-1: CI/Appetize verdicts on this head.
- G-678-1: expanded-outfit touch UI binding; G-677-1: IM/friend share
  entries; Places drawer; mesh/animesh size-cull exemption after adaptive
  culling; Xcode/on-device proof.

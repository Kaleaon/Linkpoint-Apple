# Mirror cycle 1013 — iOS leg

Android `3ef44567` (fix(scene): mask BoM sentinel
particle texture like nil) mirrored to
Linkpoint-Apple only.

## Audit

Apple `b185be93..53131aef` is session 1887 (MCP LAN
bind/TLS fail-closed), iOS-origin, verified ahead
1/behind 0, not duplicated. Android
`37dadaa0..3ef44567` is the single particle-texture
commit above. At Apple head, `WorldParticleEmitterSpec`
stored its texture raw in init and PSBlock parse
(parse nilled only null/blank), and the draw-batch
key reads `spec.textureId` — so an `IMG_USE_BAKED_*`
sentinel keyed sprite batches and was fetched/bound
as a real image, the exact Android defect.

## Landed

- `WorldParticleEmitterSpec.maskedParticleTextureId`:
  nil for missing/null/BoM sentinel; blank/invisible
  and every other id unchanged (Android texture rule).
- Spec init masks through it (covers PSBlock parse),
  and `textureId` re-masks on every later write
  (`didSet`), so a mutated sentinel cannot resurrect
  into the batch key.
- PSBlock parse now keeps a blank particle texture
  real (`readUuid(blankIsNil: false)` for the texture
  field only; target keeps null/blank-to-nil),
  matching Android's blank/invisible-stay-real rule.
- Tests: `Mirror1013ParticleTextureSentinelTests`
  (3) with Android's bomUpper/invisible vectors
  verbatim, blank-kept, and init/mutation re-masking.

iOS parameters: single-window scene spec, no UI,
entitlement, or lifecycle surface touched; masking
is at the model choke point before batching/fetch.

## Owed

Android head moved past `3ef44567` during the leg
(delta owed next audit); iOS TLS identity, companion
alt session / async studio resolver audits,
editor-sheet wiring, macro engine, hop deep-link/QR,
deselect base-first, scene hooks, on-device.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).

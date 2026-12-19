# Session 1589 — next Swift compile layer (a45d5341 CI)

CI verdicts on a45d5341 (s1588 land): Lint workflows SUCCESS,
guardrails SUCCESS, Swift Lint FAILURE (pre-existing format debt),
visionOS infra failure, simulator + macOS FAILURE on the same two
BuildStudioSheetView errors, device FAILURE on one diagnostic.

Fixes:

- `BuildStudioSheetView.rezSelectedPresetInFront` called
  `createPrim(preset:position:scale:)`; the store's label is
  `preset:at:scale:` — corrected (line 1339).
- Content-tab script reset passed `target.objectId` (`UUID?`) to
  `resetObjectScript(objectId: UUID, ...)` — now unwraps first and
  reports the existing failure status when there is no object id
  (line 2033).
- `InventorySharePickerSheetView.body` failed device Release
  compilation with "failed to produce diagnostic for expression"
  (line 61, the `body` declaration) — the monolithic `List` body is
  split into `bannerSection` / `breadcrumbSection` /
  `entriesSection` view builders with identical content, identifiers
  and behaviour, so each expression type-checks independently.

iOS/macOS shell only; nothing to mirror (no shared behaviour
change). UNVERIFIED-ON-APPLE: verified on Linux by swift_balance
([], 0) on both edited files and no trailing whitespace; compile
proof is the next CI run.

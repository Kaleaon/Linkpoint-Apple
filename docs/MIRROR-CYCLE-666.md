# Mirror cycle 666 (iOS origin leg)

Origin `23c27292..4fe41456` is s1382 CI conformance only:
SwiftFormat canonicalisation of the cycle-665 flexi policy + tests
and a reachability-allowlist entry for its pending Metal renderer
consumer. No shell behaviour, nothing to mirror cross-platform.
Both lints on `4fe41456` SUCCESS; Appetize pending at leg time.
`23c27292` Appetize cancelled/superseded. `d1b96a70` Appetize:
iphoneos SUCCESS, simulator still running, visionOS known
non-blocking failure, macOS FAILURE (job 153437590509) — a new
layer of 10 errors: platform-neutral members/types gated
`canImport(UIKit)` while macOS app-target callers
(`SessionBridge`, `LinkpointApp`) reference them unguarded.

## Landed

Gate fix following the c660/c663 precedent: members whose types
are Foundation + `linkpoint_base` only and whose defining files
are excluded from the SwiftPM `LinkpointCore` target are gated
`!SWIFT_PACKAGE` (present in both Xcode app targets, absent under
`swift test`), not `canImport(UIKit)`:

- `SocialChatStore.macroPreferences` / `onApplyMacroSettings`,
  their per-account load, `applyMacroSettings` /
  `updateMacroPreferences`, and the automation script filename.
- `RenderingSettingsStore.worldInputFocusController` /
  `animeshPreferences` / `onApplyCoreAnimeshSettings`, their
  per-account load, and `updateAnimeshPreferences`
  (`remapTable` load stays UIKit-gated).
- `SessionBridgeNavigationDriver` (body uses no UIKit API;
  `SessionBridge.swift` is SwiftPM-excluded).

iOS behaviour is unchanged (UIKit implies `!SWIFT_PACKAGE` in the
app target; load order preserved). On macOS the macro/animesh
preferences now load and apply instead of the chat classifier
reading a missing member.

## Remainder (honest)

`AppContentDispatcherView` is still `canImport(UIKit)`-gated
while `SessionShellHost` mounts it unguarded, so the macOS job
is expected to fail next on exactly that symbol (plus the
`.chat` contextual-base inference it cascades into). Ungating
the dispatcher needs its mounted arms audited for UIKit-only
views first — not claimed here. The flexi Metal renderer
consumer and the G-528-1 minimap overlay also remain queued.

UNVERIFIED-ON-APPLE: no Xcode here; Appetize on the new head is
the proof (macOS past the macro/animesh/focus/driver layer).

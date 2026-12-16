# Mirror cycle 670 — iOS leg (queued parity)

Origin: no new cross-platform origin this cycle; this leg
took the queued G-669-1 drawer-close cue sites left by
cycle 669 (`af0016e4`).

## G-669-1 finals (recorded by s1389, verified here)

`af0016e4` Appetize 49828434321 final FAILURE: iphoneos
job 153532511867 SUCCESS, visionOS known non-blocking,
publish skipped, gate failed; macOS 153532511820 and
simulator 153532511926 both failed SwiftPM unit tests on
the sole `CanonicalCatalogOrderPolicyTests` catalog-order
failure (c669 `shell.sound.ui_*` keys after `unavailable`).
s1389 landed `d9804d86` on `af0016e4` fixing the catalog
order and ungating `ResidentMuteStore.filterImChat`;
Appetize verdict on `d9804d86` is owed (G-670-1).

## Wiring landed (iOS parameters)

- Quick-Prefs sheet Done button (`tool_panel_close`)
  emits exactly one `.drawerClose` and zero `.buttonTap`
  (cycle 667 invariant) before `dismiss()`. The embedded
  variant has no Done item; its host chrome owns closing.
- World Tools panel close (the Phototools host drawer)
  and EEP Environment Studio drawer close emit the same
  single drawer-close cue at their app-target mount
  `onClose` closures in `WorldDrawerMounts`
  (`#if !SWIFT_PACKAGE`), before `cockpit.closeTool()`.
  The cue is deliberately not in `ThemedToolPanel`:
  `ThemedToolChrome.swift` compiles into the SwiftPM
  `LinkpointCore`, and `UiInteractionCuePlayer` is
  app-target only, so the mount owns the cue and the
  core stays player-free.
- All sites read `voiceStore.soundAudioSettings` from
  the root-injected environment; master mute never gates
  interaction cues (667/668 semantics unchanged).

Honest line: no Places drawer exists on iOS yet (no
`PlacesView` in tree), so its drawer-close cue and the
post-disconnect tab cues remain queued. UNVERIFIED-ON-
APPLE (no Xcode on this VM); Appetize verdict owed on
the landed commit (G-670-1).

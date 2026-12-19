# Session 1549 — SwiftPM test compile layer (MainActor + argument order)

CI on 93a1133f: Lint workflows SUCCESS; Swift Lint FAILURE (pre-existing
SwiftFormat); Appetize FAILURE — simulator now reaches the SwiftPM test
target compile (s1548 guards held) with 314 unique errors across 36 test
files; macOS/iOS-device/visionOS jobs still fail in the linkpoint-base
XCFramework Kotlin/Native build.

This chunk fixes one mechanical layer, test files only, no behaviour change:

- `@MainActor` on the test methods/helpers that call main-actor-isolated
  APIs from a nonisolated context (the pattern these files already use
  per-method): DesktopShellControlsTests (10 errors),
  TeleportRecoveryHostTests (16), ParcelAudioAndPhotoToolsTests (11),
  EventReminderStoreTests (1), OutfitLookbookStoreTests helper (2).
- AutomationEngineTests: `routineId` before `triggerType` and `enabled`
  before `debounceMs`/`cooldownMs` in four `AutomationRule` calls (init
  order in AutomationModels), explicit `QuickRoutineStatus.idle`.
- VoiceMixerAndAudioSettingsTests: `sfxVolume` before
  `headTrackedSpatialAudio` in two `SoundAudioSettings` calls (init order
  in SoundAudioSettings).

Remaining SwiftPM test errors (~267) are stale-API drift in other test
files, to be taken in bounded clusters. UNVERIFIED-ON-APPLE: no Apple
tooling in this sandbox; CI is the verdict.

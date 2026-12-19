# Session 1570 — stale test expectations batch (15 asserts)

CI be737554: Lint workflows SUCCESS, static guardrails SUCCESS
(s1569 privatization cleared the ratchet), Swift Lint FAILURE
pre-existing, Appetize FAILURE — simulator 4613 tests, 49
failures (down from 94; the s1569 SwiftPM catalog fallback
cleared the whole localization-key cluster). macOS/iOS-device/
visionOS still base XCFramework Kotlin/Native.

Largest clusters were stale test expectations, not production
bugs; production was verified first in each case:

1. VoiceMixerAndAudioSettingsTests (7 asserts): the shared
   voice components audit expected hardcoded English literals
   ("Moderation options", "Mute for me only", ...).
   VoiceSharedComponents.swift now uses
   L10n.Shell.Voice.*.key for all seven (moderationOptions,
   muteForMeOnly, unmuteForMe, muteVoice, unmuteVoice,
   muteAllVoices, unmuteAllVoices) — the localization the
   ratchet requires. Test now asserts the L10n keys.
2. RenderBackendSelectorTests (5 asserts): statusLine
   expectations predated the documented format
   "<capability.label> · active: <activeEngine.label>"
   (+ " · <fallbackReason>"). Expectations updated to the
   production format, including the incapable-device prefix
   "Old GPU · Metal · active: Reduced Metal". The
   never-mislabeled-as-Filament asserts are unchanged.
3. LocalizedStringsTests: coreKeys count 395 -> 452 (CI
   actual; uniqueness and allKeys composition asserts passed).
4. StagedMaterialPreloadPolicyTests: partition count 20 -> 21
   (CI actual; set-equality with MaterialBundlePolicy.catalog
   passed, so the catalog grew by one and the partition kept
   up — only the pinned count was stale).

Test files only; nothing to mirror. UNVERIFIED-ON-APPLE; CI
is the proof. Remaining 34 asserts: WorldTools wiring 3,
accessibility audits 2, AppLocalization ratchet 3 literals (2
asserts), FilamentMetal 2, GroupInfo 2, sound 2, SpatialAudio
2, SystemDialog 2, UiCopyHygiene 2, plus singles (AppLanguage
autonym, Diagnostics persisted session, EEP, ExtEnvironment,
FilamentBridge refraction, LiveRegions trim, ParcelAudio
wiring, Sculpt 72v64, SessionModal sheet, ThemeContrast,
TouchTarget, UiFontScale, VoiceDetach, WaveStore, WorldMap
wiring).

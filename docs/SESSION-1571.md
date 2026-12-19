# Session 1571 — four production fixes (34 -> 30 expected)

CI 6823dc79: Lint workflows SUCCESS, static guardrails
SUCCESS, Swift Lint FAILURE pre-existing, Appetize FAILURE —
simulator 4613 tests, 34 failures (down from 49; the s1570
stale-expectation batch cleared exactly its 15). macOS/
iOS-device/visionOS still base XCFramework Kotlin/Native.

These four were production bugs, not stale tests:

1. ExtEnvironmentAndParcelAdminTests: an `http://` capability
   URL on a public Linden host passed validation under
   `.publicOnly` — `filterCapabilityUrls` checks host ranges,
   not scheme. Grid-apply PUTs an environment payload to
   this URL, so `validatedCapabilityURL` now additionally
   requires `requireHttpsOrLoopback` (loopback http only
   under `.allowLocal`, for local/OpenSim grids).
2. EepDraftStateTests: `beginGridApply` re-set
   `pendingGridApply = scope`, but pending tracks an
   unconfirmed confirmation request (`requestGridApply`
   sets it, cancel/complete clear it). Begin now consumes
   it (`nil`) while `isWorking` carries the in-flight state.
3. LiveRegionsPanelFocusPolicyTests:
   `transitionAnnouncement` gated blank text but returned
   the untrimmed string, so VoiceOver announced padded
   text. It now returns the trimmed announcement.
4. AppLanguagePillPolicyTests: pt-BR autonym was
   "Português"; the Android language-pill contract (mirror
   cycle 568) pins "Português (Brasil)" since pt-PT is
   unsupported. Catalog entry corrected; search keywords
   unchanged.

iOS shell production code; the pt-BR autonym and https
doctrine already match Android, nothing new to mirror.
UNVERIFIED-ON-APPLE; CI is the proof. Remaining 30 asserts:
WorldTools wiring 3, accessibility audits 2, AppLocalization
ratchet 3 literals (2 asserts), FilamentMetal 2, GroupInfo 2,
sound 2, SpatialAudio 2, SystemDialog 2, UiCopyHygiene 2,
plus singles (Diagnostics persisted session, FilamentBridge
refraction, ParcelAudio wiring, Sculpt 72v64, SessionModal
sheet, ThemeContrast, TouchTarget, UiFontScale, VoiceDetach,
WaveStore, WorldMap wiring).

# Session 1576 (iOS) — 2026-12-19

CI on b89f5b1b: Lint workflows SUCCESS, static guardrails SUCCESS,
Swift Lint FAILURE (pre-existing), Appetize FAILURE — simulator
4634 tests / 17 failures (suite runs again after the s1575 import
guard; macOS/visionOS/iOS-device still base XCFramework).

Chunk: one production bug + four stale wiring audits (7 asserts).

- `VoiceDetachGate.finishLeave` returned true for any identity
  while idle, including a stale identity that was never detached
  or already finished. Now only the identity actually awaiting
  its `leave()` may finish it; foreign/stale identities return
  false without touching state. Newer-session protection kept.
- WorldTools parcel-admin audit expected selector constants
  referenced from SessionBridge; dispatch now goes through the
  `ParcelAdminGateway` protocol and the selectors live on
  `LinkpointBaseParcelAdminGateway`. Audit checks both halves.
- WorldMap directory audit expected `directoryParcelTeleport:`
  in SessionBridge; inspector teleport is
  `TeleportStore.teleportFromInspector` gated by
  `SearchActionsPolicy.teleportToParcelDecision`. Audit checks
  that wiring (RLVa provider assert unchanged).
- ParcelAudio docked-host audit expected `applyEepToGrid`;
  docked host routes via `applyDockedEepToGrid` ->
  `EepGridApplyCoordinator.applyToGrid`. Audit checks both.
- Wave camera-director audit expected live avatar poser off;
  it is enabled (PoserAnimEncoder + upload client +
  SessionBridge.startAnimation, documented on the flag).

Remaining 10 asserts: AccessibleTextField sites, Filament
refraction + PBR x2, sound x2, Sculpt 72v64, SessionModal sheet,
SpatialAudio x2.

UNVERIFIED-ON-APPLE (Linux sandbox; CI simulator is the proof).

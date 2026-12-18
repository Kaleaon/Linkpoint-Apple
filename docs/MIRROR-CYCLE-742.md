# Mirror cycle 742 (iOS) — scenePhase stopAll wiring

Origin audit: Apple 11f02dcb..242692cf is session 1503
per-event UiSound call sites (iOS origin, already present);
Android 0eeddf93..59ac8a84 is a CI-only publish.yml change
(drop --generate-notes), no genuine contract to mirror.
Queued iOS parity advanced instead: scenePhase stopAll.

`UiInteractionCuePlayer.stopEffects()` existed with zero
callers. Now, iOS only (`#if os(iOS)` — desktop shells keep
their own parameters; macOS hide/deactivate never silences):

- `UiSoundLifecyclePolicy` (pure, in
  UiInteractionCuePolicy.swift): stop pooled effects on
  `.background` only; `.inactive` is transient on iOS
  (Control Centre / shade / switcher peek) and never
  silences; disconnect/logout also stops, so session
  chat/offer cues cannot sound over the login screen.
  Cooldown state survives the stop, so foregrounding
  cannot replay a burst.
- LinkpointApp scenePhase + lifecycle-state handlers call
  `stopEffects()` per the policy.
- `stopEffects()` also stops the interaction-tone node
  (stopped, not detached; next cue replays same graph).

1 XCTest (background/inactive/active/disconnect matrix).
UNVERIFIED-ON-APPLE (no Xcode in this sandbox);
balance/replica verification only.

# Mirror cycle 802 — iOS leg (STAGED ONLY)

- Lock: session s1619 START ~21:50 CST 2026-12-19 held
  heads.py at leg start; zero push, heads.py untouched.
- Apple 01550056..db99048c = s1618 deterministic SwiftFormat
  leftovers only (origin, nothing to mirror out).
- Android 9d549ec1..4473c384 = 451-commit merge wave; tip
  4473c384 merges PR #2106 (external-display governor
  telemetry). No single bounded contract extracted from the
  wave this leg; queued c801 parity taken instead.
- Taken: Android ea836b9a slash-command dispatch i18n,
  staged as `SlashCommandNoticePolicy` for the nine kinds
  mapping to an existing iOS dispatch outcome in
  `NavigationCoordinator.handleChatLine`. The other fourteen
  Android kinds have no iOS command yet and stay queued —
  no unwired catalog keys.
- iOS parameters: single-window composer notice above the
  keyboard inside the safe area, Dynamic Type, VoiceOver
  announcement shares the resolver text, haptic only on the
  error kind, stable ids never localize, blank/raw-key
  catalog entries degrade to English.
- Owed at landing (lock free): xcstrings x11 verbatim from
  Android, dispatch call-site wiring replacing the hardcoded
  notices (wording deltas pinned in the policy header),
  pbxproj entries, fresh-head re-read before PATCH.
- UNVERIFIED-ON-APPLE: no Xcode in this sandbox.
- Catch-up: remaining 14 slash kinds when their commands
  exist, radar pose/HUD (c800), composer wiring, mention
  ranking, on-device proof.

# Mirror cycle 803 - iOS leg

Landed the c802 staged SlashCommandNoticePolicy (staged
under the s1619 lock, zero push then; s1620 complete and
lock free at landing, head a007e5c7).

- Origin: Android ea836b9a slash-command dispatch i18n.
  Nine kinds with an existing iOS dispatch outcome in
  NavigationCoordinator.handleChatLine; the other fourteen
  Android kinds have no iOS command yet and stay queued -
  no unwired catalog keys.
- Catalog: shell.chat.slash_world_chat_* x9 keys x11
  locales verbatim from Android strings_world.xml
  (4687 -> 4696, sorted), %1$s/%1$d converted to %1$@
  with integer arguments preformatted by the caller.
  Typed L10n.Shell.Chat constants + allKeys; the policy
  key switch references each constant.
- Wiring: teleport home/coords/target, region-not-started,
  home set, landmark created, following, looking-at, and
  autopilot stopped notices resolve through the policy;
  followAvatar/lookAtAvatar notices share it (resident
  fallback via shell.chat.resident_fallback).
  NavigationCoordinator.noticeLocale is refreshed by
  LinkpointApp from bridge.renderingSettingsStore.appLocale
  at dispatch time, so live language switching applies.
  Wording deltas from the old hardcoded notices are the
  Android ones pinned in the policy header (no trailing
  period, coords without region/parentheses, destination
  notice is the region name as on Android).
- iOS parameters: single-window composer notice above the
  keyboard inside the safe area, Dynamic Type, VoiceOver
  announcement shares the resolver text, haptic only on
  the error kind, stable ids never localize, blank/raw-key
  catalog entries degrade to English.
- pbxproj entries for policy + tests (Package.swift
  auto-discovers). +1 typed-key XCTest over the staged 9.
- UNVERIFIED-ON-APPLE: no Xcode in this sandbox; disk
  below floor, in-memory only. Verification: Android x11
  placeholder/en-verbatim asserts, policy replica,
  swift_balance via vectors.py import, catalog re-parse
  with pre-existing entries unchanged, readback.
- Catch-up: remaining 14 slash kinds when their commands
  exist, radar pose/HUD (c800), composer wiring, mention
  ranking, on-device proof.

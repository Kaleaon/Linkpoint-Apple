# Mirror cycle 830 (iOS) — Auto-Pilot announcement i18n

Android 8940b465..89689b88 (14 commits: Stitch CI/lint
merge + i18n batches) localized the Auto-Pilot TalkBack
announcements: `AutoPilotAnnouncementLabels` +
`world_minimap_autopilot_active` and six
`world_minimap_autopilot_announce_*` keys x11 locales,
production minimap strip passing
`autoPilotAnnouncementLabels()`.

iOS mirror: the same seven keys in `Localizable.xcstrings`
as `shell.minimap.autopilot_active` /
`shell.minimap.autopilot_announce_*` (Android translations
verbatim, `%1$s`->`%1$@`, pt-rBR->pt-BR, zh-rCN->zh-Hans),
typed `L10n.Shell.Minimap.autopilot*` accessors, and
`AutoPilotAnnouncementLabels` in
`LiveRegionsPanelFocusPolicy.swift` beside the existing
transition helper. English defaults reproduce the previous
hardcoded announcements exactly, so existing tests are
unchanged; `localized(in:)` resolves at announcement-build
time for the single-window touch shell's VoiceOver polite
live region (no macOS parameters copied). Tracker takes
labels for its initial stopped message.

Degradation follows cycle 822: blank, raw-key, stray-`%`,
placeholder-less named, or control-character templates fall
back to English keeping the name; substitution is literal
so a `%` in a destination name is never a specifier.
Android's `String.format` path (a placeholder-less locale
would silently drop the name) is not copied.

No live iOS minimap autopilot strip call site exists yet —
the helper is policy-only today, so no fake caller; wiring
`localized(in:)` lands with that surface. Remaining delta
slices queued: transcript sender headers, graphics
backend/shadow summaries, transaction receipt / local-grid
status, SharedMedia refactor.

UNVERIFIED-ON-APPLE (no Xcode here; CI is the proof).

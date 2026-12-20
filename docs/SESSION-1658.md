# Session 1658 (iOS) — transcript sender-header i18n

CI at audit: baffc1eb (mirror c830 Auto-Pilot i18n) builds
in progress, guardrails/lint/strict/ShellCheck FAILURE
(known lint-class debt; guardrails cause not yet isolated
from this head). Android moved 89689b88..d3a5be0e
(grid-console export errors a1be594d, placeholder-escape
fix d3a5be0e) — queued.

Landed Android `61634d78` transcript slice: the four
`social_chat_announce_*` sender keys in
`Localizable.xcstrings` as `shell.chat.announce_*`
(Android translations verbatim x11, `%N$s`->`%N$@`,
pt-rBR->pt-BR, zh-rCN->zh-Hans), typed
`L10n.Shell.Chat.announce*` accessors + allKeys, and
`ChatSenderHeaderLabels` in `AccessibleControls.swift`
wired into `chatAuthorshipPrefix` /
`formatChatSenderHeader` / `formatChatRowAnnouncement`
with English defaults, so existing callers and tests are
unchanged; live transcript call sites pass
`localized(in:)` in the in-app locale when they adopt
labels (no fake caller).

Degradation follows cycles 822/830: blank/raw-key/
stray-`%`/placeholder-missing-or-duplicated/control
templates fall back to English keeping names/body; the
You/Incoming pair degrades together if either side is
unusable or both identical. Rendering is single-pass
literal substitution — a placeholder-shaped sender name
is never a specifier. Android's String.format
placeholder-less drop is not copied.

Remaining queued: graphics backend/shadow summaries,
transaction receipt / local-grid status, SharedMedia
refactor, grid-console export errors, live strip /
transcript label adoption, macOS facets (staged gate).

UNVERIFIED-ON-APPLE (no Xcode here; CI is the proof).

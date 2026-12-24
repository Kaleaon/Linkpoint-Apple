# Session 1898 - companion alt-monitor badge policy

CI 5f95fad1 pending/queued x3; d4437a9f Lint failure
standing, Swift Lint/Appetize queued. Android
45efb21d..8e1f7c52 ahead 11: ScreenSubViewRegistry
extraction, Settings import cleanup, localized-resource
injection and the static XMB preview test-scope fix
(737704da, test-only) carry no iOS contract. Genuine:
02746f9c companion alt badge unread accessibility and
3a86f1f7 companion monitor cap message from the manager
cap with localized plurals.

Android contract: the compact badge visual label stays
"Alts - N"; unread count is accessibility state
("%d unread" plural), not badge text; the open action
is labelled "Open Alt Monitor"; badge shows only with
active alts and secondary actions not collapsed; unread
drives the highlighted container. The limit message is
formatted from CompanionSessionManager's cap with
singular/plural forms.

iOS audit at 5f95fad1: no companion session manager,
alt-monitor host, or unread seam exists (code search
companionUnread/altMonitor/MAX_COMPANION: 0). Landed
the policy seam in SessionLifecycleStore.swift for the
future host: visibility, compact visual/accessibility
label, unread accessibility value, open action label,
unread highlight, cap message from
maxCompanionSessions (2) with Android's English
singular/plural forms verbatim, counts clamped at zero.
3 XCTest pin the label/state split across unread
0/1/3/0, visibility/highlight/clamping, and cap
1/2/7 messages.

Owed: companion session manager + badge host wiring
(44 pt floor, VoiceOver value), catalog localization
of these strings, async resolver background-task host,
bake host, TLS identity, editor-sheet wiring, macro
engine, hop deep-link/QR, deselect base-first, scene
hooks, on-device. UNVERIFIED-ON-APPLE.

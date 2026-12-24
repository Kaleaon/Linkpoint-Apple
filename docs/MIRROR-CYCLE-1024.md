# Mirror cycle 1024 (iOS) - companion start gate

Android cff169a5..e485827a ahead 3: 8e1f7c52
ScreenSubViewRegistry extraction (no iOS contract),
c0700d21 PriorityTextureLoadQueue sentinel refusal
(already landed on iOS by s1899 as a8882f33 -
verified-already), e485827a test-only guardrail fix.
The s1898 companion badge piece (9c580b6b) is likewise
verified-already. With no newer Android behavioural
delta outstanding, this leg took the next owed queue
item: companion manager/host.

Android contract (CompanionSessionManager
.startCompanion): guard order is primary-account match
(case-insensitive normalized scope), then terms
acceptance and non-blank saved password for non-local
grids only, then already-monitored, then the cap
(MAX_COMPANION_SESSIONS = 2) over every tracked
companion. Secrets pass ephemerally and are never
retained in companion state.

iOS audit at a8882f33: badge policy only (s1898); no
manager, host, or start gate. Landed
CompanionStartGatePolicy in SessionLifecycleStore.swift
expressing that guard order as the host seam, in iOS
parameters: the host reports only whether a non-blank
saved password exists in the Keychain, never the
secret. 3 XCTest pin precedence, local-grid bypass,
already-active before cap, and the started case.

Owed: companion host/session wiring + catalog
localization, async resolver background-task host,
bake host, TLS identity, editor-sheet wiring, macro
engine, hop deep-link/QR, deselect base-first, scene
hooks, on-device. UNVERIFIED-ON-APPLE.

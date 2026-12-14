# Mirror cycle 571 (iOS) — shared async state & feedback

Origin: Android PR #523, merge `cdd4c49b827b36de0bc9eb12e39d4ef19d948291`
(25 files, +1705/−515): `AsyncUiState.kt` (AsyncLoadState /
AsyncActionFeedback, grid-search and inventory-picker resolvers),
`LinkpointAsyncStateView.kt` (container + inline banner, 48 dp targets,
polite live region), adoption in grid search (6 tabs), profile
about/picks/classifieds/notes, AO anim/notecard pickers, voice
moderation, IM voice call, inventory properties, build-studio copy/wear;
`GridSearchState.timedOut` with an 8 s ViewerSession timeout arm;
19 new strings × 9 locales; copy/wear failures surfaced instead of
silent fallbacks (folder-create abort, 4×400 ms refresh, wear error).

iOS translation (`Linkpoint/AsyncStateFeedbackPolicy.swift`, contract
slice): same state/feedback contracts and resolver precedence, grid
timeout state machine (start/reply clear timedOut, stale-query timer
inert), lazy-load gate (idle/error only), presentation plans in iOS
parameters — 44 pt targets, safe-area banner placement, VoiceOver
assertive for error/timeout and polite otherwise, announcements
deferred while the scene is inactive, Reduce Motion spinner, SF
symbols — plus copy/wear stage decisions and the origin identifier /
localisation-key catalogues. Distinct from the cycle-567 state-block
kit (visual blocks/skeletons); this is the async state contract those
blocks render.

Defects not copied: cross-tab stale items resolving Loaded; blank
success/error messages rendering an empty banner; free-assigned
feedback allowing stale completions after dismiss/cancel (guarded
transitions instead); filtered-empty conflated with folder-empty.

Bundled owed fixes from Apple session s1244 (Appetize layers):
`DockedViewportPolicyTests` conditional `canImport(LinkpointCore)`
import (was unconditional `import Linkpoint`, sole unguarded import);
`SharedStateSimStatsPolicyTests` duplicate-account assert pattern-
matched (tuple Result is not Equatable).

UNVERIFIED-ON-APPLE: no Xcode here; swift_balance + python replica
only. Catch-ups: G-571-1 live wiring (SwiftUI container/banner in the
12 container + 5 banner surfaces, base grid-search timedOut feed,
localisation keys, VoiceOver posting); G-571-2 Xcode/Appetize verdict
(also first verdict past the two bundled test layers).

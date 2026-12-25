# Session 1924 - non-LCARS desktopAdaptation sanitize

CI f7598e5d (c1042 Try-on) pending/queued x3;
442c6f27 Lint failure standing, Swift Lint/Appetize
queued. Android 0a5adade..b524ba42 ahead46 merge
train; taken 3cc5035a (sanitize non-LCARS
desktopAdaptation in LookResolver.resolve).
Unloaded-move fcf8348f, pipboy rail ef97aa45, AO
53f3391c, audio-cache c1b33db6, hypergrid COF
1fb1cd49 remain queued, not folded.

Android contract (read live at b524ba42): after the
raw palette/layout precedence, if the layout nav
chrome is not LCARS_SPLIT_FRAME, a LCARS_ELBOW
header style falls back to the layout pack's own
header style (STANDARD if that is itself
LCARS_ELBOW) and sweep.showElbowBar is forced
false; no other field changes. Only the "lcars"
pack carries LCARS_SPLIT_FRAME among the 21
canonical packs (GeneratedCanonicalLayoutPacks).

iOS audit at f7598e5d: DesktopAdaptation.resolved
returned the raw palette/layout winner untouched,
and a test pinned the pre-fix behaviour (LCARS
palette on terminal layout kept lcarsElbow +
showElbowBar). Landed sanitizeNonLcars in
SemanticLookPrimitivesPolicy.swift applied inside
resolved (unknown/nil layout sanitizes, matching
Android's default-pack fallback; schema default's
showElbowBar true drops off LCARS), updated the
two stale expectations, XCTest
NonLcarsDesktopAdaptation1924Tests x3. forLayoutKey
raw table unchanged. UNVERIFIED-ON-APPLE.

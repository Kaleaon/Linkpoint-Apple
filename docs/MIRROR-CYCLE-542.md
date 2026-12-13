# Mirror cycle 542 — iOS leg (PR #374 simulator-controls gating)

Origin: Android PR #374 "Gate simulator controls on connection
state with safe UI action boundary" (merge 44013776, head
9a249e64, parent 8f6955cd, 9f +980/-201), read exactly via
gh.py at Android head aaf71c41. Android delta:
ConnectedSessionActions.kt (isConnected, runConnectedSession-
Action, SimulatorReconnectingBanner) gating balance pill/
dialog, Build Studio, LSL editor, Estate tools, and World-
Screen linkObjects; non-mutating controls stay live; no core
ViewerSession API change.

Apple head before this leg: 77a4db41 = Apple-loop s1197
cycle-541 epsilon-golden fix (parent 23ecb040) — identified,
not duplicated; this leg lands on top.

Credited prior iOS coverage: BackgroundSessionPolicy
ConnectionState/SceneActivity (reused), BackgroundGrace-
Reconnect, NetworkHandoverRecoveryPolicy. Code search:
SimulatorConnectionGate / runConnected / reconnecting_banner
total 0 — genuine gap.

Landed: `SimulatorConnectionGatePolicy` + 13 XCTest + pbxproj
C542 + this doc. Semantics: (1) safe-dispatch boundary —
pre-check skip, check-then-act race converted to a refusal,
CancellationError and other errors propagate; (2) surface x
control-kind enablement matrix (balance/build/LSL/estate/
world-link; mutating gated, local input/inspection/dismissal/
cached display always live); (3) banner naming the actual
state, polite announcement, shell places it in the sheet safe
area; (4) optimistic local mutation only after dispatch,
generalising the LSL running-toggle rule; (5) refresh-on-
connect deduped per connection epoch per surface. iOS
translation: touch (44pt floor, disabled controls keep their
frame, VoiceOver disabled hint), single-window sheets, scene
lifecycle gate (connected-but-not-active defers — iOS may
suspend the process). No Android/macOS shell copied.

Origin defects recorded, not copied: refusal callback silently
dropped when no message string is supplied (here it always
fires); bare Bool cannot distinguish pre-check skip from race
(here a typed Outcome); "Reconnecting…" banner shown for every
non-connected state including plain disconnect (here the
banner names the state); disabled controls carry no reason
(here a disabled hint); refresh triggers keyed on
LaunchedEffect(isConnected) refire on recomposition edges
(here epoch-deduped).

Catch-up: G-542-1 live wiring (session adapter throwing
SessionError.notConnected, sheet enablement/banner/hints,
epoch source from the session bridge, scenePhase mapping);
G-542-2 Xcode/Appetize verdict. Policy only,
UNVERIFIED-ON-APPLE.

Appetize 49146919111 (1792e9c7) failed step 8 SwiftPM: sole errors SimulatorConnectionGatePolicyTests.swift:53,178 — rethrows call sites whose closures throw SessionError need try. Fixed by marking those two tests throws and adding try; policy unchanged. Re-verdict owed on the fix head (G-542-2).

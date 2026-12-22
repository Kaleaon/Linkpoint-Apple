# Mirror cycle 914 (iOS) -- GridCapability input guard

Apple a9464fcf..bab580e6 (s1759 SLua targets +
GridServerLimits + typed feature feed) is iOS-origin,
verified-already, not duplicated. Android
bc8a8986..6ab1686d was audited across s1759/s1760:
Stitch merge/compile churn plus extractions only, no
bounded iOS contract, none faked.

Advanced the producer seed/features wiring owed since
c913 as far as the shell honestly can. s1759 verified
base exposes only session.capabilities to iOS -- no
seed/SimulatorFeatures producer exists to call
applyGridCapabilityInputs, and no base API may be
invented from the shell. The apply side, however, had
a genuine hole (read live at bab580e6): no staleness
guard. resetForLogout clears the c913/s1759 inputs,
yet an async producer stage that started before
logout (or a grid switch) and completes after it
would repopulate grid A's seed URL / OpenSimExtras /
typed features into the next session's
GridCapabilityProfile -- the profile SLua target,
GridServerLimits and the PBR gate read.

Landed GridCapabilityInputGuard914: token =
(generation, gridKey), decide accept /
dropStaleGeneration / dropGridMismatch with
generation checked first, so a same-grid relogin
still drops a stale completion. The store owns
gridInputGeneration, advanced inside
clearGridCapabilityInputs (logout / grid switch) and
never reset; gridCapabilityInputToken() captures it
with lastGridKey. applyGridCapabilityInputs gains a
token parameter (default nil keeps synchronous
same-stage callers and existing tests compiling;
async producers must pass a token) and returns
whether the inputs were accepted; the partial-apply
body is unchanged. iOS parameters: single-window
store state, no UI change, no per-window tokens.

Honest gap: producer call sites still owed on
linkpoint-base seed/features exposure; until then
the guard is armed but no producer passes a token.
Also noted: no applyCapabilities /
applyGridCapabilityInputs caller exists in
LinkpointApp.swift at bab580e6; SessionBridge holds
the capabilities flow (s1759) -- verify the producer
home when base exposure lands.

6 XCTest. UNVERIFIED-ON-APPLE (no Xcode; CI pending).

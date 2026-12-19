# Session 1594 - next Swift compile layer (004edbc8)

CI at audit: 004edbc8 Lint workflows SUCCESS, guardrails
SUCCESS, Swift Lint FAILURE (pre-existing format debt),
visionOS unknown platform visionossimulator (infra),
simulator still running; device FAILURE 3 errors, macOS
FAILURE 1 error. 54d5b3e8 (mirror c787) Lint workflows
SUCCESS, Swift Lint FAILURE pre-existing, Appetize pending.

Device (WorldViewportHostView):
- :995 compiler unable to type-check hostLifecycle in
  reasonable time. The ~285-line ZStack + modifier chain is
  split into hostLifecycleStage1/2/3, each an opaque
  `some View` wrapping the previous stage, modifier order
  unchanged (stage 1: viewport stack, background geometry,
  drop/pencil hosts, onAppear/onDisappear; stage 2: zen,
  EEP sync, shell commands, scene phase, gyro, PiP
  eligibility; stage 3: quick-prefs, region, camera, RLVa,
  active-tool onChanges + escape key).
- :2935 currentDoubleTapRegionName: minimapSnapshot
  regionName is String?, so the trim needs optional
  chaining (`regionName?.trimmingCharacters`).
- :2941 session regionName was coalesced to String then
  conditionally bound; now a plain let with an isEmpty
  check. Fallback order and empty-string result unchanged.

macOS (LinkpointApp):
- :128 escaping closure captures non-escaping `content`:
  LinkpointAccessibilityEnvironmentBridge stores its
  content closure, so sharedSceneContent's ViewBuilder
  parameter is now `@escaping`. Callers unchanged.

iOS/macOS shell compile fixes; nothing to mirror (no
shared behaviour change). c785 MCP clipboard l10n stage
still staged for the mirror leg / a later session.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode); CI on this
commit is the compile proof.

# Mirror cycle 620 (iOS) — D693 Appendix C.42 state ownership

Audit of the iOS shell state layer against the C.42 contract
(single-owner state; derived values recomputed; equal values do
not rebuild; ignored-but-UI-read state named stale/unread;
lifecycle-gated collection; busy/error observed and reset on
success/logout; no stale login snapshot past logout; presentation
observed, not masked by imperative focus). SwiftUI/@Observable
observation is the native iOS expression. UNVERIFIED-ON-APPLE
(no Xcode here; Appetize verdict owed).

Already satisfied:
- Single owner: SessionLifecycleStore (@Observable) owns login
  state; ObservableObject survives in one source file only
  (LocomotionSnapshot.swift).
- Derived recomputed: cameraErrorNotice / textModeErrorNotice /
  unreadNotificationCount / activeShellSession / signedInDisplayName
  / selfId are computed from tracked state, never stored copies.
- Ignored state named: @ObservationIgnored vars in
  SessionLifecycleStore are callbacks, the notice queue, the
  notification agent id, and diagnostics refresh machinery —
  none is read by a view body expecting updates (c617/c618
  audits covered the other files).
- Lifecycle: scenePhase gating present (41 files); isAppActive /
  isSceneForegroundActive tracked for render-loop pause.
- Presentation: notification presentation is an @Observable
  coordinator; FocusState (15 files) is imperative focus only,
  not a presentation mask.
- No stale login snapshot: signedInDisplayName/selfId derive
  from state and go nil past logout; resetForLogout clears
  notifications, notices, capabilities, endpoint policy.

Landed this cycle (genuine gaps):
- updateState / setSessionDisconnectNotice assigned
  unconditionally: equal values rebuilt observers. Now guarded
  (LoginState is Equatable), matching updateConnectedRegionName.
- applyReloginState assigned the busy triple unconditionally and
  rebuilt the disconnected snapshot every call. Now assigns only
  changed values and rebuilds only on a real change.
- resetForLogout left isAutoReconnecting / reconnectingStatusText
  / reconnectingAttempt stale past logout (busy state surviving
  logout). Now reset with the rest of the session state.

Named, intentionally kept past logout: sessionDisconnectNotice
(login-screen explanation), pendingLoginDestination (deep-link
destination consumed after next login), diagnostics crash prompt
(app-level), saved profiles / remembered name (prefill).

Gaps: G-620-1 Appetize/SwiftFormat/XCFramework verdict on this
commit (incl. s1309-scoped WorldToolsAndMuteListTests:530
uuidString fix still queued); G-620-2 on-device lifecycle
collection proof (stopped=silent, restart replays latest only,
one-shot loss while stopped) — no Xcode/device here.

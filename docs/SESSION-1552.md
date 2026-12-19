# Session 1552 — McpBridgeRuntimeTests stale-API cluster

CI on 6d4f54a8: Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE — simulator SwiftPM test
compile 301 unique errors; SlurlAndMinimap cluster cleared by s1551,
largest remaining McpBridgeRuntimeTests (24).

Test file only, aligned to production names/signatures:
- MockMcpRelayTransport now conforms to McpRelayTransporting
  (rawRelayUrl/bearerToken/serverSeam/onStateChanged, throws);
  captures the ServerSeam and routes simulated frames through
  McpRelayProtocol.handleIncomingRelayFrame + replyText(for:).
- Relay connection state uses McpRelayConnectionState
  active/connected/relayUrl/statusText fields.
- .running runtime status asserted by case (payload-carrying enum)
  via assertRuntimeRunning helper (5 sites).
- Failure state is .failed(message) on both runtime and lifecycle
  status (was .error).
- Permission profile .fullAppTest (was .fullControl); access scope
  .internetRelay (was .relay).
- Hello frame is McpRelayClientPolicy.helloFrame() (policy-generated,
  not handed to the transport); still asserted credential-free.
- Relay RPC frame uses the production envelope
  (bearerToken/clientName/correlationId/payload).
- HudMeasuredSlotLayout.solveTopSlots viewportWidth/viewportHeight;
  kill-switch chip asserted via topEndBounds width 48 -> 168.
- WorldCockpitState is a struct: var, not let.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; swift_balance ([], 0),
no trailing whitespace, stale-name scan clean. Next cluster:
GroupInfoSheetModeration 20 / WorldSoundEngine 18.

# Session 1599 - bare LinkpointCore imports + unwired key

CI audit: 83e2817b (s1597) simulator/device/macOS failed
only on ParcelInfoView buildExpression, which s1598 fixed.
91fa7210 (s1598) compiled past ParcelInfo; device, macOS
and simulator then failed on
TypingPeerExpiryPolicyTests.swift:2
"no such module 'LinkpointCore'". LinkpointCore is the
SwiftPM product (Package.swift); in the Xcode app-hosted
test target the module is Linkpoint, so test files use
the canImport(LinkpointCore) / Linkpoint guard (370 of
378 test files already did). Tarball audit at b4a4c629
found exactly 6 bare imports; all six now use the guard:
BuildStudioPrimAndGizmoTests, InWorldAudioAndCodecTests,
McpBridgeRuntimeTests, OnboardingStateTests,
ParcelVideoPolicyTests, TypingPeerExpiryPolicyTests.

b4a4c629 (mirror c789) ShellCheck and guardrails both
failed on one root: unwired policy symbol count 1875
over the 1874 ceiling, sole new symbol
RegionRestartCountdownPolicy.landmarkFallbackNameKey
(the picker wires the typed L10n key, not the constant).
Constant and its key-equality assert deleted, same shape
as the s1587 PiP labelOnKey fix; typed key, xcstrings
and displayLabel fallback unchanged. Swift Lint failure
pre-existing. UNVERIFIED-ON-APPLE (no Xcode).

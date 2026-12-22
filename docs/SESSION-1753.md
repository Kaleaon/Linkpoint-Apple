# Session 1753 - GridCapabilityProfile flags (iOS)

First GridPlatform capability consumer. Android
contract: GridCapabilities.kt GridCapabilityProfile
derived getters + Caps.kt constants
(CAP_DIRECT_DELIVERY=DirectDelivery,
CAP_PERSISTENT_CHAT_*=PersistentChat*Request),
read live @903dfe2c (Android delta since 744e7981
is one WorldScreen extraction refactor, no iOS
contract). Code search: no iOS
GridCapabilityProfile / supports* flag names
existed; GridPlatform itself landed s1752.

Landed in Linkpoint/EndpointSecurityPolicy.swift
after GridPlatform: GridCapabilityProfile value
type (platform, trimmed seed URL, cleaned
capabilities, OpenSim-isolated extras,
Boolean-only SimulatorFeatures) with capability()/
hasCapability() and the Android derived flags:
single-use seed + SL STUN defaults (Second Life
only), AIS3, DirectDelivery (not local/opensim;
unknown admitted, parity disclosed),
FetchInventory2 variants, UDP inventory fallback
(not Second Life), ViewerAsset, PBR (ViewerAsset
+ not local + PBRTerrainEnabled not Boolean
false), BakesOnMesh (cap or Boolean true),
WebRTC voice, new-file upload, environment,
offline msgs, server chat history (both caps),
map layer, release notes, baked-texture upload,
OpenSim export (export-supported=true,
case-insensitive, no trim). 7 XCTest in
EndpointSecurityPolicyTests.swift.

Owed next: session wiring/separator generation
guard, server limits, SLua targets, Pose Stand
caller/UI/prefs, typed core-failure mappers
(ddbbe67c), Pip-Boy own cycle.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode;
disk below floor, source-only).

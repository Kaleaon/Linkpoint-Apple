# Mirror cycle 621 - iOS leg

Origin c60fabbf..24b48f11 is one commit (s1310): a
test-only one-line type fix in
WorldToolsAndMuteListTests (SocialChatStore.bindSession
agentId UUID -> UUID().uuidString; Commerce sites keep
UUID?). No app, user-facing, or protocol change; nothing
for other shells to mirror. Defect not to copy: passing
a UUID where the canonical bindSession takes String?
(parsed via UUID(uuidString:)).

Fallback G-620-1: Appetize 49548176287 on 24b48f11 -
the SwiftPM test-compile layer is past (tests now run);
XCFramework dual-slice/visionOS and SwiftFormat steps
still fail generically. Runtime failures include
DockedPanelWiringAudit, localization ratchet,
AccessibleHeading/TextField audits, ChatLogStore
importFailed, and AssetBlacklistPolicyTests:382.

Landed: duplicate asset-blacklist add equal-value
guard. AssetBlacklistStore accepts an identical re-add
idempotently (true, version unmoved, pinned by
testVersionOnlyOnRealChange), but the c616
@Observable wrapper contract is that a duplicate add
returns false and does not invalidate snapshot
readers. SocialChatStore.addAssetBlacklistEntry now
compares the store snapshot before/after and, on no
change, returns false without publish/persist/
callback. Changed entries and temp->permanent
promotion still publish and return true; remove/clear
already returned false on no-op.

UNVERIFIED-ON-APPLE (no Xcode on this VM).
Gaps: G-621-1 remaining Appetize runtime failures
(docked-panel wiring, localization ratchet, heading/
text-field audits, ChatLogStore importFailed) plus
SwiftFormat/XCFramework log scoping; G-621-2 on-device
blacklist manager proof.

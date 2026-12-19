# Mirror cycle 776 — iOS leg (lands staged c766)

Apple 6cacee15 (s1566: Minimap radar-row wiring + McpBridge test
contract, not test-only) was head; lock clear.

Landed oldest staged c766: PeopleResidentFallbackPolicy
(Android c719f72a People resident fallbacks) + 3 XCTest +
pbxproj ids 02BC-02BF, wired into FriendsScreenView friend and
nearby rows (hardcoded "Resident" x2 gone). Rows now resolve
through shell.chat.resident_fallback (already catalogued with
Android's translations) and new shell.people.a_resident_fallback
x11 locales (Android c719f72a values, catalog 4621 -> 4622,
keys stay sorted), selected by the RLVa @shownames gate
(RlvaUiGateDecision over commerceInventoryStore.rlvaRestrictions,
same pattern as MinimapView s1485; root injects the store).
Hidden names never leak through the People rows' grid name;
contact-set aliases are pre-existing surface, untouched.

Staged friendActionLabel dropped: iOS already localizes the
friend toggle (shell.ui.remove_friend + chrome.add_friend in
ResidentSocialActionsSection, both copies), so the helper would
be dead code tripping the reachability ratchet.

Replica 8/8 PASS, swift_balance clean, xcstrings re-parsed.
UNVERIFIED-ON-APPLE (no Xcode in sandbox).

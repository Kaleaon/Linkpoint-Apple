# Mirror cycle 1071 (iOS)

Android 0b933686..371f5883: 1ae8a68c Link Manager
adaptive two-column sheet (already landed on iOS
as Session 1964, b8c46ed6) plus 371f5883 CI
executable-bit restore (no iOS contract). No new
Android delta to mirror, so this cycle advances
the queued id-identifier remainder.

ResidentSocialActionsSection carried eight inline
resident-id accessibility identifiers
(social_perm_online/map/modify,
resident_social_menu + its permissions entry,
quick_perm_online/map/modify), each interpolating
residentId.uuidString directly. A nil-UUID
resident would share prefix_00000000-... across
every such surface, identifying nothing (Android
71cc31be principle, iOS s1958). All eight now
route through the existing
GroupRowAccessibilityPolicy.personIdentifier
(s1962, reused -- no duplicate policy): nil/blank
resident ids yield an empty identifier, never a
shared fallback, and real resident ids keep their
exact previous identifiers, uppercase uuidString
included. Touch targets, labels, and switch
behaviour are unchanged; this is identifier-only.

UNVERIFIED-ON-APPLE: verified by swift_balance, a
Python replica of the policy logic, trailing-
whitespace check, and readback; no Apple
compile/run in this sandbox.

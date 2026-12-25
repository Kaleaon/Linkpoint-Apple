# Mirror cycle 1073 (iOS)

Origin audit: Apple 3ff2b348..19ce48ae is
s1965 routines + s1966 shared-media width-cap
policies (s1967 area-search 71eab985 since);
Android 6062776a..8aac7af5 context was taken
by s1965-s1967. Fresh Android 575aa526
finishes the nil-UUID person-row sweep in
PeopleScreens and adds a composite suffix arm
(personIdTestTag(prefix, id, suffix), e.g.
friend_set_badge_<id>_<set>): a nil person
omits the whole tag, suffix included; real
ids keep exact previous tags.

iOS chunk: the queued MessagesView remainder
(7 inline id-derived identifiers) now routes
through GroupRowAccessibilityPolicy --
entityIdentifier for conference invite
join/dismiss, conference thread row, IM
thread row, IM thread switcher and
conference set chip; personIdentifier for
the conference friend row. Hosts pass an
empty identifier, never a shared fallback;
the switcher in particular must not pass
nil, because BoundedFlowActionRow falls back
to the item id (the nil UUID itself). Real
ids keep their exact previous identifiers,
uppercase uuidString included.

Composite personIdentifier(prefix:personId:
suffix:) mirrors Android's suffix arm as
policy + XCTest only: iOS has no set-badge
identifier host yet (ContactSetBadgesRow
carries none), so no host is faked. A blank
suffix yields nil rather than Android's
verbatim trailing underscore.

UNVERIFIED-ON-APPLE: verified by
swift_balance, a Python replica, trailing-
whitespace check and readback; no Apple
compile/run in this sandbox.

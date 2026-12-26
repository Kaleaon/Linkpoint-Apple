# Session 1972 (iOS): composite contact identifier

Android 00f13465 (the only commit since 2f62de3a)
omits id-derived contact tags for nil/blank
string contact ids, wiring badge / IM / profile /
edit / delete through contactIdTestTag plus its
composite suffix arm.

iOS audit at d48d0742: the single-id arm was
already covered -- ContactsView edit / delete /
profile / message / sets / alias / slurl / row
route through contactIdentifier(prefix:entryId:)
(c1070), which strips the friend-/local-
composition for the nil check and keeps real and
legacy ids exact. The composite badge arm had no
iOS counterpart.

Landed: contactIdentifier(prefix:entryId:suffix:)
in GroupRowAccessibilityPolicy -- nil/blank
contact omits the whole identifier suffix
included, real composed/bare/legacy entries keep
the exact composite, blank suffix yields nil
(iOS sanitisation; Android appends verbatim).
XCTest covers nil spellings, real composites,
legacy key, blank suffix.

Host owed, not faked: ContactSetBadgesRow is one
combined accessibility element (children: .combine)
carrying no person/entry id, so per-badge
identifiers would not surface. Wiring it needs an
entry id threaded through its call sites and an
accessibility-grouping decision. Also noted raw:
AppContentDispatcher radar identifiers interpolate
resident.id directly (row / age badge / avatar
action / moderation toggle / mod / unsupported
notice) -- other-files queue.

UNVERIFIED-ON-APPLE (no Xcode; balance/replica
proof only).

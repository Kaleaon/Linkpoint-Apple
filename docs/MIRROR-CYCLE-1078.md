# Mirror cycle 1078 (iOS): nil-id contacts offer no IM/profile

Android f9df9782 (in 00f13465..2ec7d5db, ahead153 merge
train; Pip-Boy tokens / AgentUpdate state / wireframe
overlay queued, not folded) adds contactIdentityUuid:
saved contacts store the agent id as text and the nil
UUID parses successfully, so a plain parse treated a
nil-id contact as a real agent -- IM/profile actions
addressed to the nil agent, blocked/contact-set
resolution against the nil UUID.

iOS audit at a389597e (s1972 composite contact
identifier verified-already): the same defect lived in
LocalContact.parsedResidentUUID (nil string parsed to
the nil UUID) and ContactsDirectoryMerger
(residentId: friend.id verbatim), so ContactsView
offered Profile / IM / Sets / Alias for nil-id rows and
memberSets/alias resolution ran against the nil UUID.
The raw nil UUID also printed as the row subtitle.

Landed: LocalContact.contactIdentityUUID(String) and
(UUID) plus isNilResidentUUIDString in
LocalContactsStore.swift; parsedResidentUUID delegates
(so MessagesView/RecentPeopleView callers inherit the
gate), the merger gates friend ids, and ContactsView
no longer prints the raw nil UUID subtitle (legacy
non-UUID raw text still prints). Nil/blank/legacy ids
carry no agent identity; real and partially-zero UUIDs
keep theirs exactly; local edit/delete remain.

Defect flagged, not fixed here: a nameless nil-id
friend still falls back to friend.id.uuidString as its
display name in the merger -- needs a localized
fallback decision. Radar raw resident.id identifiers
x6, SeeAVs parcel privacy host, other-pack/segmented/
chip tab-border hosts and the ContactSetBadgesRow
grouping decision remain queued.

UNVERIFIED-ON-APPLE (no Xcode; balance/replica proof
only, CI pending).

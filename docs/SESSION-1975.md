# Session 1975 (iOS): nil stored id is no contact-set identity

Android ad29d934..c15dd273 ahead1: c15dd273 (nil
stored id is no identity for contact-set members
and paused-thread labels; storedIdentityUuid routes
the member-editor parse and both paused-thread
label parses, nil/blank/garbage -> null,
partial-zero kept).

iOS audit at f5eed587: no paused-AI-thread label
resolver exists (search pausedAi/resolvePaused 0),
so that arm has no host to gate. The contact-set
arm was live in a different shape: memberIds is
[UUID], deduplicated kept the nil UUID, and
synthesized Codable bypassed init entirely, so a
persisted nil member decoded straight back in --
invisible in the member list, counted in the
member count, invited by conferenceSelection, and
saved back on every edit. addMember/toggleMember
accepted the nil UUID, and aliases could be keyed
to it both live (setAlias) and on reload (bare
UUID(uuidString:) parse).

Landed: ContactSet.isNilUUID, deduplicated drops
the nil UUID (partial-zero kept), custom Codable
decoding through the same sanitisation (wire shape
unchanged; colour alpha byte also restored),
conferenceSelection skips nil even under direct
memberIds mutation, addMember refuses nil,
setAlias refuses/clears nil, alias reload trims
and rejects nil/blank/garbage keys, persist never
serializes a nil alias key. XCTest x2.

UNVERIFIED-ON-APPLE (no Xcode; balance/replica
proof only, CI pending).

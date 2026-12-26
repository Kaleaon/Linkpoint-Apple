# Session 1978 (iOS): nil UUID is no identity in persisted notification ids

CI at session start: 66dd3c00 and b8acf389 all
completed/failure (Lint, Swift Lint & Format,
Appetize -- standing). Not green.

Android b70f95be..7dfaf4c8 ahead2: verification
metadata (no iOS contract) and 7dfaf4c8, which
sanitises senderId, voiceSessionId and groupId in
NotificationCodec on both encode and decode --
nil, blank and unparseable legacy values
persist/restore as null, real and partial-zero
ids kept canonical. Taken.

iOS audit @66dd3c00: NotificationRecord carries
only senderId of the three identity fields (no
voice-session or group id fields; code search
voiceSessionId 0 in Swift sources). s1974 gated
the factories (storedSenderId, legacy values kept
exact in memory) and the identityUUID read gate,
but the codec itself persisted and restored
senderId verbatim, so a nil/blank/legacy sender
written by an older build -- or constructed
directly -- survived the round trip.

NotificationCenterPolicy now sanitises at the
persistence boundary: persistedSenderId routes
through identityUUID and canonicalises lowercase;
encode and decode both map items through
sanitised(capped(...)). In-memory records,
record id and referenceId are untouched, as on
Android. Note the deliberate tightening versus
s1974: a legacy non-UUID sender key still lives
in memory but no longer persists, matching
Android's legacy-group drop.

XCTest covers encode (nil, padded nil, legacy,
partial-zero, uppercase-canonical), legacy-payload
decode, and the helper. UNVERIFIED-ON-APPLE (no
Xcode; balance/replica proof only, CI pending).

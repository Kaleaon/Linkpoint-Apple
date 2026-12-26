# Session 1979 - nil UUID is no identity in deep links

CI 6ef91cb2 + 10e95279: Lint / Swift Lint / Appetize
all completed/failure (standing class). Android
a3fd2ee9..a84184e1 ahead46 merge train; genuine head
a84184e1 nil UUID launcher shortcuts
(parseShortcutAction parseIdentityUuid for landmark
asset / outfit folder / friend agent, planner skips
nil-asset favorites, partial-zero kept).

iOS has no launcher-shortcut host (no
UIApplicationShortcutItem anywhere), so the arm taken
is the iOS deep-link identity parsers, which had the
same hole:

- SlurlParser.parseStrictUuid now rejects the nil
  UUID (any case), so secondlife:///app/agent|group|
  parcel|experience|objectim/<nil> resolves to no
  action, and a nil objectim owner rejects the link
  as a malformed owner already did. Inline chat links
  to a nil agent therefore stay raw text.
- ChatDirectReplyPolicy.parseUuid likewise: a
  direct-reply payload naming the nil UUID as peer,
  session or group parses to no target (nil peer
  beside a real session still resolves to the
  session); replyTarget refuses a nil-UUID targetId
  for both private IM and group chat.
- Partial-zero ids are real identities, kept
  everywhere (Android contract).

XCTest in ViewerUriParserTests +
ChatDirectReplyPolicyTests. Owed: segmented/chip
tab-border hosts, SeeAVs host, badge grouping,
RentLease/InboundShare nil arms (no host),
legacy-materials rezzer, on-device.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).

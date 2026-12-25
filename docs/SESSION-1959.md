# Session 1959 (iOS)

CI c9c7f7dc and a0f3941a: all three workflows
completed/failure (standing). Android unchanged
at 72cbb7ec since c1067.

Landed: the participant/roster person-id
accessibility identifiers in
GroupSessionParticipantRowView -- personal mute,
roster eject, and moderation menu -- now route
through GroupRowAccessibilityPolicy.identifier,
so a nil-UUID participant row yields an empty
identifier instead of a colliding
prefix_00000000-... tag shared by every such
row. Real person ids keep their exact previous
identifiers. This closes the GroupChatView
id-derived identifier sweep begun in s1958
(group row/badge) and c1067 (thread switcher,
notice summary/card and actions); other files
with id-derived identifiers (friends, inventory,
places, etc.) are separate surfaces, not folded.

Chat-row host apply, stargate strip exact 10,
panel/phototools/mixer/entity/HUD-preview host
wiring remain owed. UNVERIFIED-ON-APPLE (no
Xcode here).

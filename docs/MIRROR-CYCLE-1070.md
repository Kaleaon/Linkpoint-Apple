# Mirror cycle 1070 (iOS) - contacts/mute/experience nil-UUID identifiers

Newest Android a9cd40c9..0b933686 (Roleplay
Studio) was taken by Apple loop s1963
(c9e673dd, PersonaStudioLayoutPolicy), so this
leg advanced the queued s1962 remainder instead
of duplicating it: contacts/mute/experience
id-derived identifiers.

Audit at c9e673dd: ContactsView interpolated
entry.id inline at 8 sites (edit/delete/profile/
message/sets/alias/slurl/row). Entry ids are
composed "friend-<uuid>"/"local-<uuid>" strings
(ContactsDirectoryMerger, lowercased), so a
nil-UUID friend produced contact_row_friend-
00000000-... and a bare nil check would miss it.
MuteAndBlacklistView mute_flag_<channel>_<uuid>
and ExperiencesViews experience_row_<uuid
lowercased> were likewise inline.

Landed: contactIdentifier(prefix:entryId:) on
GroupRowAccessibilityPolicy (strips the known
friend-/local- composition for the identity
check only, returns the exact previous composed
identifier for real entries) and
entityIdentifier(prefix:entityId:) for the
Experience row; all 10 sites routed through
them / personIdentifier with empty omission,
never a shared fallback. Real ids, including
partially-zero UUIDs and the mute channel
segment and Experience lowercasing, keep their
exact previous identifiers. Touch/single-window
iOS parameters only; no macOS shell copied.

Still owed: other files' id-derived
identifiers, chat-row stroke host, strip/
metadata/effective-scale hosts, HUD/panel/
phototools/mixer/entity hosts, on-device proof.
Mac contacts/mute/experience seam owed at gate.

UNVERIFIED-ON-APPLE (no Xcode here).

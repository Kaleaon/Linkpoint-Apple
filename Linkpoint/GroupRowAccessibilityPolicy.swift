import Foundation

// Session 1954 / mirror cycle 1063 (iOS): Android
// 57b77063 moved the group_name_<id> test tag from the
// child Text onto the clickable header Row, because
// merged semantics hid the child tag from merged-tree
// tests. iOS translation: the accessibilityIdentifier
// lives on the tappable row container (the Button in
// GroupConversationRowView), never on the name Text
// inside it. The existing iOS identifier spelling
// group_chat_item_<id> is kept (tests reference it;
// SwiftUI allows one identifier per element), with the
// Android group_name_<id> tag recorded as the
// cross-platform alias. Row floor is 48pt, matching
// both the Android 48dp row and the existing iOS host
// (the c1063 stage's 44pt was corrected at landing).
// UNVERIFIED-ON-APPLE.
// Session 1958: Android 71cc31be -- a nil-UUID
// group has no identity to tag; id-derived tags
// ending in the nil UUID collide across every
// nil-id group and identify nothing. iOS groupId
// arrives as uuidString, so the blank-id guard
// alone let the nil UUID through, and the host's
// group_chat_item_unknown fallback re-collided
// blank ids. Both now yield no identifier.
// Mirror cycle 1067 (iOS): the remaining inline
// id-derived identifiers in GroupChatView (thread
// switcher, notice summary/card and its actions)
// route through identifier() too -- a nil-UUID
// group or notice has no identity to tag on any
// surface (Android 71cc31be principle, s1958).
// Hosts pass an empty identifier, never a shared
// fallback; the thread switcher in particular must
// not pass nil, because BoundedFlowActionRow falls
// back to the item id (the nil UUID itself).
// Session 1959 (iOS): participant/roster person-id
// identifiers (personal mute, roster eject,
// moderation menu) route through identifier() too --
// a nil-UUID participant row has no identity to
// tag, and every such row would otherwise share
// the same prefix_00000000-... identifier
// (Android 71cc31be principle, s1958/c1067).
// Hosts pass an empty identifier, never a shared
// fallback. Real person ids keep their exact
// previous identifiers.
// Mirror cycle 1071 (iOS): resident social
// actions (permission switches, social menu
// and its permissions entry, quick permission
// switches) route their resident-id
// identifiers through personIdentifier() too --
// a nil-UUID resident has no identity to tag
// on any of those surfaces (Android 71cc31be
// principle, s1958). Hosts pass an empty
// identifier, never a shared fallback; real
// resident ids keep their exact previous
// identifiers, uppercase uuidString included.
// Mirror cycle 1073 (iOS): MessagesView
// conference/IM identifiers (invite join/
// dismiss, conference + IM thread rows, IM
// thread switcher, conference set chip,
// conference friend row) route through
// entityIdentifier()/personIdentifier() --
// Android 575aa526 finished the same nil-UUID
// sweep in PeopleScreens. The switcher passes
// an empty identifier, never nil:
// BoundedFlowActionRow falls back to the item
// id (the nil UUID itself). Composite
// personIdentifier(prefix:personId:suffix:)
// mirrors Android's new suffix arm
// (friend_set_badge_<id>_<set>): a nil person
// omits the whole identifier, suffix included;
// iOS has no set-badge identifier host yet
// (ContactSetBadgesRow carries none), so the
// arm is policy-only until that host lands.
// Session 1971 (iOS): group-owned parcel
// identifiers (map/teleport/row in
// GroupInfoHubView) routed through
// entityIdentifier(). GroupOwnedParcelRow.id
// is a String: an explicit parcel id, or the
// composite "<owner>|<sim>|<x>|<y>|<name>"
// fallback. A nil-UUID or blank explicit id
// now omits (empty identifier); composite
// and real ids keep their exact previous
// identifiers. Role-ability identifiers
// deliberately stay raw: ability ids are
// static slugs (invite_members, ...), never
// UUID-shaped, so no omission applies.
// Mirror cycle 1076 (iOS): Android fb3441a0
// finished its nil-UUID group test-tag sweep
// (thread chip/unread/overflow, roles group
// chip, build group option, profile group
// invite). iOS thread switcher already routes
// through identifier() (c1067) and has no
// build/roles/profile group-chip identifier
// hosts; the remaining raw person-id
// identifiers on group surfaces were in
// GroupInfoHubView (member row, unban, ban
// row, batch-invite candidate), now routed
// through personIdentifier(). Role-id
// identifiers deliberately stay raw: the
// everyone role's id IS the nil UUID
// (GroupAdminPowers.everyoneRoleId), a real
// distinct identity, not a missing one.
// Session 1968 (iOS): ContactSetsViews set-id
// identifiers (filter chip, active header,
// resident set toggle) route through
// entityIdentifier() -- a nil-UUID set (e.g.
// imported data) has no identity to tag, and
// contact_set_chip_00000000-... would collide
// across every nil-id set. Hosts pass an empty
// identifier, never a shared fallback; real
// set ids keep their exact previous
// identifiers, uppercase uuidString included.
// ContactSetBadgesRow still carries no badge
// identifier and receives no person id, so
// the composite badge host remains unbuilt
// rather than faked.
// Session 1973 (iOS): radar resident identifiers
// (age badge, row, avatar action, moderation
// toggle/action/unsupported notice in
// AppContentDispatcher) route through
// personIdentifier() -- resident.id is a raw
// string, so a nil-UUID resident emitted
// radar_resident_row_00000000-... colliding
// across every nil-id resident. Composite
// action prefixes keep their exact spelling;
// hosts pass an empty identifier, never a
// shared fallback.
enum GroupRowAccessibilityPolicy {
    static let minRowHeightPt: Double = 48

    /// The nil UUID: no identity, never tagged.
    static let nilGroupId =
        "00000000-0000-0000-0000-000000000000"

    /// Id-derived identifier for any group surface
    /// (row, badge, footer, actions), or nil when
    /// the prefix is blank, the id is blank, or the
    /// id is the nil UUID (either case: uuidString
    /// is uppercase, Android tags are lowercase).
    /// A partially-zero UUID is a real id and keeps
    /// its exact previous identifier.
    static func identifier(
        prefix: String,
        groupId: String
    ) -> String? {
        let p = prefix.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let id = groupId.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !p.isEmpty, !id.isEmpty,
            id.lowercased() != nilGroupId
        else { return nil }
        return "\(p)_\(id)"
    }

    /// Session 1962 (iOS): Android c3d7e83a added
    /// personIdTestTag beside the group helpers --
    /// a nil-UUID participant/person has no identity
    /// to tag, and prefix_00000000-... would collide
    /// across every nil-id person. Same core as
    /// identifier(prefix:groupId:); this spelling
    /// keeps person hosts (voice call resident,
    /// recent people, friends/nearby rows and their
    /// actions) from reading as group surfaces.
    /// Hosts pass an empty identifier, never a
    /// shared fallback. Real person ids, including
    /// partially-zero UUIDs, keep their exact
    /// previous identifiers.
    static func personIdentifier(
        prefix: String,
        personId: String
    ) -> String? {
        identifier(prefix: prefix, groupId: personId)
    }

    /// Mirror cycle 1073 (iOS): composite
    /// person identifier `<prefix>_<id>_<suffix>`
    /// (Android 575aa526 personIdTestTag suffix
    /// arm, e.g. friend_set_badge_<id>_<set>).
    /// A nil-UUID person omits the whole
    /// identifier, suffix included; a real id
    /// keeps the exact composite. A blank suffix
    /// yields nil rather than a trailing
    /// underscore (iOS sanitisation; Android
    /// appends verbatim). No iOS host yet:
    /// ContactSetBadgesRow carries no badge
    /// identifier.
    static func personIdentifier(
        prefix: String,
        personId: String,
        suffix: String
    ) -> String? {
        let s = suffix.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !s.isEmpty,
            let base = personIdentifier(
                prefix: prefix, personId: personId)
        else { return nil }
        return "\(base)_\(s)"
    }

    /// Mirror cycle 1070 (iOS): contacts/mute/
    /// experience remainder of s1962. Contact
    /// directory ids are composed strings
    /// ("friend-<uuid>" / "local-<uuid>", lowercased
    /// by ContactsDirectoryMerger), so a nil-UUID
    /// friend arrives as "friend-00000000-..." and
    /// the bare nil check in identifier() would let
    /// it through. Strip the known composition
    /// prefix for the identity check only; a real
    /// entry keeps its exact previous identifier,
    /// composition included. Unknown compositions
    /// are checked verbatim (no invented parsing).
    /// Hosts pass an empty identifier, never a
    /// shared fallback.
    static func contactIdentifier(
        prefix: String,
        entryId: String
    ) -> String? {
        let id = entryId.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let bare: String
        if id.hasPrefix("friend-") {
            bare = String(id.dropFirst("friend-".count))
        } else if id.hasPrefix("local-") {
            bare = String(id.dropFirst("local-".count))
        } else {
            bare = id
        }
        guard identifier(prefix: prefix, groupId: bare) != nil
        else { return nil }
        let p = prefix.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return "\(p)_\(id)"
    }

    /// Session 1972 (iOS): composite contact
    /// identifier `<prefix>_<entryId>_<suffix>`
    /// (Android 00f13465 contactIdTestTag suffix
    /// arm, contact_set_badge_<id>_<set>). A
    /// nil/blank contact omits the whole
    /// identifier, suffix included; a real entry
    /// (composed friend-/local- id, bare UUID, or
    /// legacy non-UUID key) keeps its exact
    /// composite. A blank suffix yields nil
    /// rather than a trailing underscore (iOS
    /// sanitisation, as the person composite;
    /// Android appends verbatim). No host yet:
    /// ContactSetBadgesRow is one combined
    /// accessibility element with no person id,
    /// so per-badge identifiers would not
    /// surface -- the host is not faked.
    static func contactIdentifier(
        prefix: String,
        entryId: String,
        suffix: String
    ) -> String? {
        let s = suffix.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !s.isEmpty,
            let base = contactIdentifier(
                prefix: prefix, entryId: entryId)
        else { return nil }
        return "\(base)_\(s)"
    }

    /// Mirror cycle 1070 (iOS): non-person entity
    /// rows (Experience row) share the same nil-UUID
    /// core; this spelling keeps them from reading
    /// as group or person surfaces. Callers pass
    /// the exact id spelling they previously
    /// interpolated (Experience rows lowercase), so
    /// real ids keep their exact previous
    /// identifiers.
    static func entityIdentifier(
        prefix: String,
        entityId: String
    ) -> String? {
        identifier(prefix: prefix, groupId: entityId)
    }

    enum NameWeight: Equatable {
        case bold
        case semibold
    }

    struct Plan: Equatable {
        /// Identifier for the clickable row container;
        /// nil when the group id is blank or the nil
        /// UUID (no identity to tag; a shared
        /// fallback identifier would collide).
        var rowIdentifier: String?
        /// Android testTag alias for the same row.
        var androidTestTag: String?
        /// The name Text carries no identifier of its
        /// own; combined children hide it anyway.
        var nameTextIdentifier: String?
        var combinesChildren: Bool
        var isButtonTrait: Bool
        var displayName: String
        var nameWeight: NameWeight
        var minRowHeightPt: Double
    }

    static func plan(
        groupId: String,
        groupName: String,
        isTagActive: Bool
    ) -> Plan {
        let id = groupId.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let name = groupName.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return Plan(
            rowIdentifier: identifier(
                prefix: "group_chat_item", groupId: id),
            androidTestTag: identifier(
                prefix: "group_name", groupId: id),
            nameTextIdentifier: nil,
            combinesChildren: true,
            isButtonTrait: true,
            displayName: name.isEmpty ? "—" : groupName,
            nameWeight: isTagActive ? .bold : .semibold,
            minRowHeightPt: minRowHeightPt)
    }
}

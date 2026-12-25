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
enum GroupRowAccessibilityPolicy {
    static let minRowHeightPt: Double = 48

    enum NameWeight: Equatable {
        case bold
        case semibold
    }

    struct Plan: Equatable {
        /// Identifier for the clickable row container;
        /// nil when the group id is blank (Android
        /// would emit a bare "group_name_" tag --
        /// flagged, not copied).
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
            rowIdentifier: id.isEmpty
                ? nil : "group_chat_item_\(id)",
            androidTestTag: id.isEmpty
                ? nil : "group_name_\(id)",
            nameTextIdentifier: nil,
            combinesChildren: true,
            isButtonTrait: true,
            displayName: name.isEmpty ? "—" : groupName,
            nameWeight: isTagActive ? .bold : .semibold,
            minRowHeightPt: minRowHeightPt)
    }
}

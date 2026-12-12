import Foundation

/// Mirror cycle 444 (iOS, STAGED): residual of Android PR68
/// dfa9fe26 (#46) only. Cycle 428 already staged the clamped
/// slot budgets (16/10/12/56), the broadened raw-row scan ban,
/// and the e258-C sweep; none of that is re-mirrored here.
/// This file carries PR68's original first migrations
/// (Chat/People/More/Info narrow rows) as iOS descriptors and
/// the original layout-test cases 428's vectors do not cover.
/// Pure policy: no SwiftUI view is wired by this staged piece.
public enum NarrowRowMigrationPolicy {
    public enum Surface: String, CaseIterable {
        case chatIm, chatGroup, peopleFriend, peopleRadar
        case moreContact, moreBlocked, infoObject
    }

    public enum ActionPlacement: Equatable {
        /// Actions stay in the trailing slot (single/few controls).
        case trailing
        /// Wide action row moves below the row, full width,
        /// horizontally scrollable (PR68 bottomContent).
        case bottomScroll(leadingInset: Double, trailingInset: Double,
                          bottomInset: Double, spacing: Double)
    }

    public struct RowSpec: Equatable {
        public let surface: Surface
        public let headlineLineLimit: Int
        public let supportingLineLimit: Int
        /// Every PR68 first-migration text slot truncates tail
        /// (SwiftUI .lineLimit + .truncationMode(.tail)); Dynamic
        /// Type grows the row, never the line count.
        public let truncatesTail: Bool
        public let actionPlacement: ActionPlacement
        /// Accessibility identifiers preserved from Android
        /// testTag prefixes (landing appends the row id).
        public let identifierPrefixes: [String]
    }

    public static func spec(for surface: Surface) -> RowSpec {
        switch surface {
        case .chatIm:
            // Headline (name / "name · Blocked") + supporting
            // (last message) both 1-line ellipsis; trailing
            // TextButton stays trailing (conditional, below).
            return RowSpec(surface: surface, headlineLineLimit: 1,
                           supportingLineLimit: 1, truncatesTail: true,
                           actionPlacement: .trailing,
                           identifierPrefixes: [])
        case .chatGroup:
            // Leading group icon; headline 1-line ellipsis;
            // supporting preview already 1-line ellipsis;
            // badges stay trailing but the slot is omitted
            // entirely when empty (below), so no spacing is
            // charged for an empty row.
            return RowSpec(surface: surface, headlineLineLimit: 1,
                           supportingLineLimit: 1, truncatesTail: true,
                           actionPlacement: .trailing,
                           identifierPrefixes: ["group_chat_item_"])
        case .peopleFriend:
            // Leading status dot; headline/supporting 1-line
            // ellipsis; the wide icon-button row moves to a
            // bottom scroll row, insets 32/12 (Android dp read
            // as points; safe area adds on top at landing).
            return RowSpec(surface: surface, headlineLineLimit: 1,
                           supportingLineLimit: 1, truncatesTail: true,
                           actionPlacement: .bottomScroll(
                               leadingInset: 32, trailingInset: 12,
                               bottomInset: 0, spacing: 0
                           ),
                           identifierPrefixes: ["friend_offer_tp_",
                                                "friend_request_tp_", "friend_remove_",
                                                "friend_block_"])
        case .peopleRadar:
            // Headline 1-line (bold when selected), supporting
            // detail 2-line ellipsis; selected container is
            // secondaryContainer at 0.45 alpha, else clear;
            // actions bottom-scroll, insets 8/8, vertical 2.
            return RowSpec(surface: surface, headlineLineLimit: 1,
                           supportingLineLimit: 2, truncatesTail: true,
                           actionPlacement: .bottomScroll(
                               leadingInset: 8, trailingInset: 8,
                               bottomInset: 2, spacing: 0
                           ),
                           identifierPrefixes: ["radar_row_",
                                                "radar_row_tp_", "radar_block_"])
        case .moreContact:
            // Headline 1-line, supporting (note · link labels,
            // fallback below) 2-line ellipsis; trailing row
            // (profile action) stays trailing.
            return RowSpec(surface: surface, headlineLineLimit: 1,
                           supportingLineLimit: 2, truncatesTail: true,
                           actionPlacement: .trailing,
                           identifierPrefixes: ["contact_open_profile_"])
        case .moreBlocked:
            // Headline/supporting 1-line ellipsis; Unblock
            // button stays trailing.
            return RowSpec(surface: surface, headlineLineLimit: 1,
                           supportingLineLimit: 1, truncatesTail: true,
                           actionPlacement: .trailing,
                           identifierPrefixes: ["blocked_unblock_"])
        case .infoObject:
            // Object row: Touch/Sit(/Stand) outlined buttons
            // move from trailing to a bottom scroll row,
            // insets 16/16, bottom 8, spacing 8 (was 6);
            // button labels 1-line ellipsis, 48pt min target
            // (Android 48dp; clears the 44pt iOS floor).
            return RowSpec(surface: surface, headlineLineLimit: 1,
                           supportingLineLimit: 2, truncatesTail: true,
                           actionPlacement: .bottomScroll(
                               leadingInset: 16, trailingInset: 16,
                               bottomInset: 8, spacing: 8
                           ),
                           identifierPrefixes: ["objects_row_",
                                                "objects_touch_", "objects_stand_",
                                                "objects_sit_"])
        }
    }

    /// Minimum touch target for the infoObject bottom-row
    /// buttons (width and height), points.
    public static let objectActionMinTarget: Double = 48

    // MARK: - Conditional slots / labels (PR68 exact)

    /// Chat IM trailing action exists only for a known other
    /// party who is not self.
    public static func chatImTrailingPresent(otherKnown: Bool,
                                             otherIsSelf: Bool) -> Bool {
        otherKnown && !otherIsSelf
    }

    public static func chatImHeadline(name: String,
                                      blocked: Bool) -> String {
        blocked ? "\(name) · Blocked" : name
    }

    /// Group trailing badge row is present iff there is a
    /// notice badge or the Live badge; otherwise the slot is
    /// nil, not an empty row.
    public static func chatGroupTrailingPresent(noticeCount: Int,
                                                isActive: Bool) -> Bool {
        noticeCount > 0 || isActive
    }

    public static func noticeBadgeLabel(count: Int) -> String? {
        guard count > 0 else { return nil }
        return "\(count) notice\(count == 1 ? "" : "s")"
    }

    public static func liveBadgeLabel(isActive: Bool) -> String? {
        isActive ? "Live" : nil
    }

    /// Blank group/friend/radar names render as an em dash.
    public static func displayName(_ name: String?) -> String {
        guard let name, !name.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty else { return "—" }
        return name
    }

    /// Contact supporting: non-blank note and joined link
    /// labels, " · "-joined, fallback when both absent.
    public static func contactSupporting(note: String,
                                         linkLabels: [String]) -> String {
        var parts: [String] = []
        if !note.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty { parts.append(note) }
        let links = linkLabels.joined(separator: ", ")
        if !links.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty { parts.append(links) }
        let joined = parts.joined(separator: " · ")
        return joined.isEmpty ? "No note or links" : joined
    }

    /// Touch/Sit button labels fall back when the creator-set
    /// name is missing or blank.
    public static func objectActionLabel(custom: String?,
                                         fallback: String) -> String {
        guard let custom, !custom.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty else { return fallback }
        return custom
    }

    /// Radar selected-row container alpha (0 = clear).
    public static func radarContainerAlpha(isSelected: Bool) -> Double {
        isSelected ? 0.45 : 0
    }

    // MARK: - Original PR68 layout-test cases (not in 428)

    /// Expected outcomes of SafeListItemLayoutTest's original
    /// measure cases, to be asserted against the cycle-428
    /// SafeListRowPolicy at landing. Values are Android's
    /// exact pins (density 1 unless noted); the budget maths
    /// itself is 428's and is not reimplemented here.
    public struct OriginalCase: Equatable {
        public let name: String
        public let rowWidth: Double
        public let contentBudget: Double?
        public let minRowHeight: Double
    }

    /// #46 reproduction: 360 wide, leading 12, content 220,
    /// trailing 368 x fontScale, content height 40 x scale;
    /// content budget clamps to exactly 0 at every scale.
    public static func issue46Cases() -> [OriginalCase] {
        [1.0, 1.5, 2.0, 2.5].map { scale in
            OriginalCase(name: "issue46_fontScale_\(scale)",
                         rowWidth: 360, contentBudget: 0,
                         minRowHeight: 56)
        }
    }

    /// Extreme narrow widths swept at densities 1/2.625/3.0,
    /// fontScale 2: row width equals the offered width and
    /// every slot budget/placement stays non-negative.
    public static let extremeNarrowWidths: [Double] =
        [0, 8, 16, 32, 48, 120, 200, 240, 320, 411]
    public static let extremeDensities: [Double] = [1.0, 2.625, 3.0]

    /// Unbounded width: intrinsic 16+24+12+140+12+80+16 = 300,
    /// height max(56, 48+20) = 68. Tight height 40 at width
    /// 360 coerces height to exactly 40.
    public static let unboundedCase = OriginalCase(
        name: "unbounded", rowWidth: 300, contentBudget: nil,
        minRowHeight: 68
    )
    public static let tightHeightCase = OriginalCase(
        name: "tightHeight", rowWidth: 360, contentBudget: nil,
        minRowHeight: 40
    )

    /// Normal phone width 400, leading 24, trailing 80:
    /// content budget 240, placements leading x=16, content
    /// x=52, trailing x=304.
    public static let normalWidthCase = OriginalCase(
        name: "normal400", rowWidth: 400, contentBudget: 240,
        minRowHeight: 56
    )
    public static let normalPlacements: (leading: Double,
                                         content: Double, trailing: Double) = (16, 52, 304)

    // MARK: - Original narrow scan (pre-428 broadening)

    /// PR68's original ban flagged only a raw row whose
    /// trailing content contained a Row (the #46 crash
    /// pattern), extracting the balanced-parenthesis block.
    /// Cycle 428 broadened this to any raw row; this narrow
    /// form is kept as the residual regression scan for
    /// ported Compose-shaped sources. Reports "name:line".
    public static func rowInTrailingViolations(
        sources: [(name: String, content: String)]
    ) -> [String] {
        var out: [String] = []
        let raw: NSRegularExpression
        let row: NSRegularExpression
        do {
            raw = try NSRegularExpression(pattern: "(?<![A-Za-z0-9_])ListItem\\s*\\(")
            row = try NSRegularExpression(pattern: "Row\\s*[({]")
        } catch {
            preconditionFailure("Invalid regex pattern: \(error)")
        }
        for (name, content) in sources {
            let ns = content as NSString
            for match in raw.matches(
                in: content,
                range: NSRange(location: 0, length: ns.length)
            ) {
                let open = ns.range(of: "(", range: NSRange(
                    location: match.range.location,
                    length: ns.length - match.range.location
                )).location
                guard open != NSNotFound else { continue }
                var depth = 0
                var end = open
                var i = open
                while i < ns.length {
                    let ch = ns.character(at: i)
                    if ch == 40 { depth += 1 } // (
                    if ch == 41 { // )
                        depth -= 1
                        if depth == 0 { end = i; break }
                    }
                    i += 1
                }
                let block = ns.substring(with: NSRange(
                    location: open, length: end - open + 1
                ))
                let blockRange = NSRange(location: 0,
                                         length: (block as NSString).length)
                if block.contains("trailingContent"),
                   row.firstMatch(in: block, range: blockRange) != nil {
                    let line = ns.substring(to: match.range.location)
                        .filter { $0 == "\n" }.count + 1
                    out.append("\(name):\(line)")
                }
            }
        }
        return out
    }
}

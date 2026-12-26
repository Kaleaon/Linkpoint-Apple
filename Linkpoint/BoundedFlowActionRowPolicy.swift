import Foundation
import SwiftUI

// MARK: - Bounded flow action row, iOS (mirror cycle 698)

//
// Android PR #1563 (7c463ad8) fixed post-#1272
// ThemedFlowActionRow overflow/scroll regressions: bounded
// horizontal action/switcher strips (IM/group thread
// switchers, post-disconnect thread strips, chat-log channel
// chips, estate tabs, cockpit strips) cap inline chips at 6,
// route the rest to an overflow menu labelled
// "More groups (2)" / "More conversations (n)" /
// "More log channels (n)" / "More group threads (n)" /
// "More IM threads (n)", and always keep the selected (and
// pinned, e.g. chat-log "All") entry inline by evicting the
// last non-required inline chip. Strips never overflow or
// clip their container, and chip accessibility labels are
// preserved in both the inline row and the overflow menu.
//
// iOS parameters, never an Android/macOS copy:
// - Touch, single-window: one horizontal ScrollView strip
//   per sheet/screen, 44 pt minimum touch targets, swipe to
//   scroll within bounds; overflow is a native Menu (long
//   list stays reachable without growing the strip).
// - Bounded height: the strip height scales with Dynamic
//   Type (@ScaledMetric in the host) but is clamped by
//   policy so accessibility sizes cannot push content off a
//   compact iPhone sheet; chips truncate visually to one
//   line while VoiceOver keeps the full label.
// - Safe areas: horizontal padding is inside the scroll
//   content so the first/last chip clears the notch /
//   home-indicator safe area without clipping.
// - Selection is exposed with the .isSelected trait, never
//   colour alone; the overflow trigger label carries the
//   hidden count so VoiceOver users know items are folded.
// Defect not copied: Android partition helpers take pinned
// indices implicitly per call site; if required entries ever
// exceeded the cap the selected entry could be evicted.
// Here the selected entry has first claim on an inline slot,
// pinned entries follow in caller order, and the required
// set is truncated to the cap deterministically.

/// One chip in a bounded action/switcher strip.
struct BoundedFlowActionItem: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    /// Full VoiceOver label; preserved verbatim (trimmed)
    /// even when `title` truncates visually. Falls back to
    /// the trimmed title when blank.
    let accessibilityLabel: String
    let isSelected: Bool
    /// Pinned entries (e.g. chat-log "All") stay inline.
    let isPinned: Bool
    /// Optional UI-test identifier for the chip/menu entry.
    let accessibilityIdentifier: String?

    init(
        id: String,
        title: String,
        accessibilityLabel: String? = nil,
        isSelected: Bool = false,
        isPinned: Bool = false,
        accessibilityIdentifier: String? = nil
    ) {
        self.id = id
        self.title = title
        let label = (accessibilityLabel ?? title)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.accessibilityLabel = label.isEmpty
            ? title.trimmingCharacters(in: .whitespacesAndNewlines)
            : label
        self.isSelected = isSelected
        self.isPinned = isPinned
        self.accessibilityIdentifier = accessibilityIdentifier
    }
}

/// Which overflow-menu label a strip uses (Android #1563
/// string table, verbatim).
enum BoundedFlowOverflowKind: Equatable, Sendable {
    case groups
    case conversations
    case logChannels
    case groupThreads
    case imThreads

    /// Catalog key for the localized overflow label
    /// (session 1435, G-698-1): the host resolves it in
    /// the environment locale with a {count} placeholder,
    /// so non-English strips no longer show English.
    var localizationKey: L10nKey {
        switch self {
        case .groups:
            return L10n.Shell.More.moreGroupsCount
        case .conversations:
            return L10n.Shell.More.moreConversationsCount
        case .logChannels:
            return L10n.Shell.More.moreLogChannelsCount
        case .groupThreads:
            return L10n.Shell.More.moreGroupThreadsCount
        case .imThreads:
            return L10n.Shell.More.moreImThreadsCount
        }
    }

    /// Localized "More groups (2)" etc; nil when nothing
    /// is folded.
    func label(overflowCount: Int, locale: Locale) -> String? {
        guard overflowCount > 0 else { return nil }
        return localizationKey.formatted(
            in: locale, ["count": "\(overflowCount)"]
        )
    }

    /// English string-table label (Android #1563 verbatim,
    /// policy-test fallback); nil when nothing is folded.
    /// The host view uses the localized label above.
    func label(overflowCount: Int) -> String? {
        guard overflowCount > 0 else { return nil }
        switch self {
        case .groups: return "More groups (\(overflowCount))"
        case .conversations: return "More conversations (\(overflowCount))"
        case .logChannels: return "More log channels (\(overflowCount))"
        case .groupThreads: return "More group threads (\(overflowCount))"
        case .imThreads: return "More IM threads (\(overflowCount))"
        }
    }
}

/// Inline/overflow index split for one strip.
struct BoundedFlowPartition: Equatable, Sendable {
    let inline: [Int]
    let overflow: [Int]
}

enum BoundedFlowActionRowPolicy {
    /// Android cap for switcher/channel strips.
    static let maxInlineDefault = 6
    /// Minimum touch target height (pt).
    static let minStripHeight: Double = 44
    /// Dynamic Type growth ceiling for the strip (pt).
    static let maxStripHeight: Double = 96

    /// Split `count` entries into at most `maxInline` inline
    /// indices plus overflow. Selected first, then pinned
    /// (caller order), always end up inline when the cap
    /// allows; eviction removes the largest non-required
    /// inline index, matching Android's partition tests
    /// (9 entries, cap 6, selected 7 -> inline
    /// [0, 1, 2, 3, 4, 7], overflow [5, 6, 8]).
    /// A non-positive cap or a count within the cap keeps
    /// everything inline (Android behaviour).
    static func partition(
        count: Int,
        selectedIndex: Int? = nil,
        pinnedIndices: [Int] = [],
        maxInline: Int = maxInlineDefault
    ) -> BoundedFlowPartition {
        guard count > 0 else {
            return BoundedFlowPartition(inline: [], overflow: [])
        }
        let all = Array(0 ..< count)
        guard maxInline > 0, count > maxInline else {
            return BoundedFlowPartition(inline: all, overflow: [])
        }
        var required: [Int] = []
        if let selectedIndex, all.contains(selectedIndex) {
            required.append(selectedIndex)
        }
        for index in pinnedIndices
            where all.contains(index) && !required.contains(index) {
            required.append(index)
        }
        required = Array(required.prefix(maxInline))
        var inline = Array(all.prefix(maxInline))
        for index in required where !inline.contains(index) {
            if let evict = inline.filter({ !required.contains($0) }).max(),
               let slot = inline.firstIndex(of: evict) {
                inline[slot] = index
            }
        }
        inline.sort()
        let inlineSet = Set(inline)
        return BoundedFlowPartition(
            inline: inline,
            overflow: all.filter { !inlineSet.contains($0) }
        )
    }

    /// Partition directly from strip items: the first
    /// selected item and every pinned item stay inline.
    static func partition(
        items: [BoundedFlowActionItem],
        maxInline: Int = maxInlineDefault
    ) -> BoundedFlowPartition {
        partition(
            count: items.count,
            selectedIndex: items.firstIndex(where: \.isSelected),
            pinnedIndices: items.indices.filter { items[$0].isPinned },
            maxInline: maxInline
        )
    }

    /// Bounded strip height for a Dynamic Type scale
    /// factor: grows from 44 pt, clamped to 96 pt;
    /// non-finite or sub-1 scales stay at the floor.
    static func boundedStripHeight(dynamicTypeScale: Double) -> Double {
        guard dynamicTypeScale.isFinite, dynamicTypeScale > 1 else {
            return minStripHeight
        }
        return min(max(minStripHeight * dynamicTypeScale, minStripHeight),
                   maxStripHeight)
    }
}

// MARK: - Host view (iOS parameters)

/// Bounded horizontal action/switcher strip: inline chips
/// scroll within the container bounds (never overflow or
/// clip the sheet), folded entries live in a native Menu
/// whose trigger carries the "More … (n)" label.
struct BoundedFlowActionRow: View {
    let items: [BoundedFlowActionItem]
    var overflowKind: BoundedFlowOverflowKind = .conversations
    var maxInline: Int = BoundedFlowActionRowPolicy.maxInlineDefault
    let onSelect: (BoundedFlowActionItem) -> Void

    @Environment(\.locale) private var locale
    @ScaledMetric(relativeTo: .body) private var scaledHeight: Double = 44

    private var partition: BoundedFlowPartition {
        BoundedFlowActionRowPolicy.partition(items: items, maxInline: maxInline)
    }

    var body: some View {
        let split = partition
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(split.inline, id: \.self) { index in
                    chip(items[index])
                }
                if let label = overflowKind.label(
                    overflowCount: split.overflow.count,
                    locale: locale
                ) {
                    Menu {
                        ForEach(split.overflow, id: \.self) { index in
                            Button {
                                onSelect(items[index])
                            } label: {
                                Text(items[index].title)
                            }
                            .accessibilityLabel(items[index].accessibilityLabel)
                            .accessibilityIdentifier(
                                items[index].accessibilityIdentifier ?? items[index].id
                            )
                        }
                    } label: {
                        Text(label)
                            .lineLimit(1)
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel(label)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: BoundedFlowActionRowPolicy.boundedStripHeight(
            dynamicTypeScale: scaledHeight / 44
        ))
        .accessibilityElement(children: .contain)
    }

    private func chip(_ item: BoundedFlowActionItem) -> some View {
        Button {
            onSelect(item)
        } label: {
            Text(item.title)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(item.isSelected ? .accentColor : .secondary)
        .accessibilityLabel(item.accessibilityLabel)
        .accessibilityIdentifier(item.accessibilityIdentifier ?? item.id)
        .accessibilityAddTraits(item.isSelected ? [.isSelected] : [])
    }
}

// MARK: - IM thread close sibling (mirror cycle 1102)

// Android 2f76d674: the IM thread close button is a
// sibling of its selectable chip, never trailing
// content nested inside it. A nested clickable merges
// into the chip semantics node, so activating the chip
// could close the thread instead of switching to it.
// iOS parameters: chip and close are separate
// accessibility elements in one HStack (VoiceOver
// swipes chip -> close), the .isSelected trait lives
// only on the chip, the close target keeps Android's
// 48 pt minimum (above the 44 pt iOS floor) with a
// 16 pt glyph, and identifiers mirror the Android
// test tags. Overflow-menu rows are a single Menu
// Button on iOS, so a nested close there would
// re-create the defect: overflow entries switch only
// (close stays owed for folded threads, flagged in
// docs/MIRROR-CYCLE-1102.md). A blank or nil-UUID id
// cannot target a thread, so no close is offered.

enum ImThreadCloseSiblingPolicy {
    enum Placement: Equatable {
        case sibling
        case omittedOverflow
        case omittedMissingId
    }

    enum TapTarget: Equatable {
        case chip
        case close
    }

    enum Action: Equatable {
        case switchThread
        case closeThread
    }

    struct Verdict: Equatable {
        let placement: Placement
        let chipIdentifier: String?
        let closeIdentifier: String?
        let closeMinTargetPt: Double
        let closeIconPt: Double
        let chipHasSelectedTrait: Bool
        let closeHasSelectedTrait: Bool
        let separateAccessibilityElements: Bool
    }

    static let closeMinTargetPt: Double = 48
    static let closeIconPt: Double = 16

    static func verdict(
        threadId: String?,
        isSelected: Bool,
        isOverflow: Bool
    ) -> Verdict {
        let trimmed = (threadId ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let compact = trimmed
            .replacingOccurrences(of: "-", with: "")
        let missing = trimmed.isEmpty
            || (compact.count == 32
                && compact.allSatisfy { $0 == "0" })
        if missing {
            return Verdict(
                placement: .omittedMissingId,
                chipIdentifier: nil,
                closeIdentifier: nil,
                closeMinTargetPt: closeMinTargetPt,
                closeIconPt: closeIconPt,
                chipHasSelectedTrait: isSelected,
                closeHasSelectedTrait: false,
                separateAccessibilityElements: true
            )
        }
        let chipId = "im_thread_chip_" + trimmed
        if isOverflow {
            return Verdict(
                placement: .omittedOverflow,
                chipIdentifier: chipId,
                closeIdentifier: nil,
                closeMinTargetPt: closeMinTargetPt,
                closeIconPt: closeIconPt,
                chipHasSelectedTrait: isSelected,
                closeHasSelectedTrait: false,
                separateAccessibilityElements: true
            )
        }
        return Verdict(
            placement: .sibling,
            chipIdentifier: chipId,
            closeIdentifier: "im_thread_close_chip_" + trimmed,
            closeMinTargetPt: closeMinTargetPt,
            closeIconPt: closeIconPt,
            chipHasSelectedTrait: isSelected,
            closeHasSelectedTrait: false,
            separateAccessibilityElements: true
        )
    }

    /// Routing is disjoint by construction: the chip can
    /// never close, the close sibling can never switch.
    static func action(for target: TapTarget) -> Action {
        switch target {
        case .chip: return .switchThread
        case .close: return .closeThread
        }
    }
}

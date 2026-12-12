// Mirror cycle 470 (iOS): Android PR #236 merge 5fd69719
// "Unified SystemDialog sheet host and shared CSUB sub-view
// registry", translated to iOS parameters: touch, single-window
// phone/tablet, safe-area bottom sheet (never Android bottom
// overlay / Compose, never macOS window/menu), 48pt targets,
// strict lifecycle (queue is a pure value rebuilt from bridge
// state, nothing retained across backgrounding). Credited prior
// work, not duplicated: NotificationCenterPolicy (records/DND,
// cycle 434), ScriptDialog/ScriptDialogView (llDialog/llTextBox),
// PendingOfferRow + PendingOffersBannerView (lure/friend/
// inventory/group), LindenPaymentModal (payment target),
// SessionPromptRouter + SessionPromptPresenter in LinkpointApp
// (live root presentation). This file adds only the PR #236
// delta: the unified 0-7 moment queue, the region-restart
// detector, the CSUB registry, and the segmented sub-view bar.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation
import SwiftUI

// MARK: - Region restart detector (Android RegionRestartAlertDetector)

public enum RegionRestartAlertDetector {
    public static let restartPatterns: [String] = [
        "region restart",
        "region is restarting",
        "region will restart",
        "simulator is restarting",
        "simulator will restart",
        "will restart in",
        "restarting in",
        "restart for maintenance",
        "shutting down",
        "shut down in",
        "going down for",
        "rolling restart",
    ]

    public static func isRegionRestartAlert(_ record: NotificationRecord) -> Bool {
        guard record.kind == .simulatorAlert else { return false }
        return isRegionRestartMessage(title: record.title, body: record.body)
    }

    public static func isRegionRestartMessage(title: String, body: String) -> Bool {
        let combined = title.lowercased() + " " + body.lowercased()
        return restartPatterns.contains { combined.contains($0) }
    }
}

// MARK: - Unified system-dialog moment queue

/// One pending system moment, ordered by `priority`
/// (lower = higher urgency), mirroring Android
/// `SystemDialogMoment` 0-7 exactly. Payloads are stable ids
/// into the credited iOS surfaces above (bridge offers,
/// notification records, script dialogs, payment target), so
/// the queue never owns session state.
public enum SystemDialogMoment: Equatable, Identifiable {
    case cautionScriptPermission(id: String)   // 0, bypasses DND/zen
    case regionRestartAlert(id: String)        // 1, bypasses DND/zen
    case teleportOffer(id: String)             // 2
    case paymentPrompt(id: String)             // 3, bypasses DND/zen
    case inventoryOrSocialOffer(id: String)    // 4
    case scriptPermission(id: String)          // 5
    case simulatorAlert(id: String)            // 6
    case scriptDialogPrompt(id: String)        // 7

    public var priority: Int {
        switch self {
        case .cautionScriptPermission: return 0
        case .regionRestartAlert: return 1
        case .teleportOffer: return 2
        case .paymentPrompt: return 3
        case .inventoryOrSocialOffer: return 4
        case .scriptPermission: return 5
        case .simulatorAlert: return 6
        case .scriptDialogPrompt: return 7
        }
    }

    public var id: String {
        switch self {
        case .cautionScriptPermission(let id), .regionRestartAlert(let id),
             .teleportOffer(let id), .paymentPrompt(let id),
             .inventoryOrSocialOffer(let id), .scriptPermission(let id),
             .simulatorAlert(let id), .scriptDialogPrompt(let id):
            return "\(priority):\(id)"
        }
    }

    /// Caution permissions, region restarts, and the
    /// user-initiated payment prompt surface even under
    /// do-not-disturb / zen (Android queue-builder rule).
    public var bypassesDoNotDisturb: Bool { priority <= 1 || priority == 3 }
}

public struct ScriptPermissionMomentInput: Equatable {
    public var id: String
    public var requiresCaution: Bool
    public init(id: String, requiresCaution: Bool) {
        self.id = id
        self.requiresCaution = requiresCaution
    }
}

public struct OfferMomentInput: Equatable {
    public var id: String
    /// Teleport lure / teleport request (priority 2) vs
    /// inventory / friendship / group offer (priority 4).
    public var isTeleport: Bool
    public init(id: String, isTeleport: Bool) {
        self.id = id
        self.isTeleport = isTeleport
    }
}

public enum SystemDialogQueueBuilder {
    /// Deterministic queue, Android `buildQueue` semantics:
    /// caution permissions + unread restart alerts + payment
    /// always; everything else only when neither DND nor zen;
    /// stable sort by priority (insertion order kept within a
    /// priority). Only UNREAD simulator alerts enter at all.
    public static func buildQueue(
        scriptPermissions: [ScriptPermissionMomentInput],
        notifications: [NotificationRecord],
        offers: [OfferMomentInput],
        paymentTargetId: String?,
        dialogIds: [String],
        doNotDisturb: Bool,
        isZen: Bool = false
    ) -> [SystemDialogMoment] {
        var moments: [SystemDialogMoment] = []

        for prompt in scriptPermissions where prompt.requiresCaution {
            moments.append(.cautionScriptPermission(id: prompt.id))
        }

        let unreadAlerts = notifications.filter {
            $0.kind == .simulatorAlert && $0.status == .unread
        }
        let restartAlerts = unreadAlerts.filter {
            RegionRestartAlertDetector.isRegionRestartAlert($0)
        }
        let generalAlerts = unreadAlerts.filter {
            !RegionRestartAlertDetector.isRegionRestartAlert($0)
        }
        for record in restartAlerts {
            moments.append(.regionRestartAlert(id: record.id))
        }

        if let paymentTargetId {
            moments.append(.paymentPrompt(id: paymentTargetId))
        }

        if !doNotDisturb && !isZen {
            for offer in offers where offer.isTeleport {
                moments.append(.teleportOffer(id: offer.id))
            }
            for offer in offers where !offer.isTeleport {
                moments.append(.inventoryOrSocialOffer(id: offer.id))
            }
            for prompt in scriptPermissions where !prompt.requiresCaution {
                moments.append(.scriptPermission(id: prompt.id))
            }
            for record in generalAlerts {
                moments.append(.simulatorAlert(id: record.id))
            }
            for dialogId in dialogIds {
                moments.append(.scriptDialogPrompt(id: dialogId))
            }
        }

        return moments.sorted { $0.priority < $1.priority }
    }

    /// Queue badge text for the sheet host ("1 of N" host shows
    /// the head; badge counts the remainder), nil when alone.
    public static func queueBadgeText(queueCount: Int) -> String? {
        queueCount > 1 ? "+\(queueCount - 1)" : nil
    }
}

/// Sheet-host presentation rule (iOS translation of the Android
/// bottom-aligned overlay that must not shrink the Filament
/// viewport): present the queue head as a safe-area bottom
/// sheet over the single window; caution permissions keep the
/// existing full caution modal. AutoPilot status stays a
/// non-blocking floating chip, never a sheet.
public enum SystemDialogSheetPolicy {
    public static let minTouchTargetPt: Double = 48
    public static let sheetAccessibilityIdentifier = "system_dialog_sheet_host"
    public static let queueBadgeAccessibilityIdentifier = "system_dialog_queue_badge"
    public static let closeAccessibilityIdentifier = "system_dialog_close"
    public static let autoPilotChipAccessibilityIdentifier = "autopilot_status_banner"
    public static let autoPilotStopAccessibilityIdentifier = "autopilot_stop_button"
    public static let regionRestartTeleportHomeId = "region_restart_teleport_home"
    public static let regionRestartStayId = "region_restart_stay"
    public static let regionRestartDismissId = "region_restart_dismiss"

    public enum Presentation: Equatable {
        case none
        case cautionModal
        case bottomSheet
    }

    public static func presentation(head: SystemDialogMoment?) -> Presentation {
        guard let head else { return .none }
        if case .cautionScriptPermission = head { return .cautionModal }
        return .bottomSheet
    }
}

// MARK: - CSUB sub-view registry (Android ScreenSubViewRegistry)

public struct SubViewEntry: Equatable, Identifiable {
    public var id: String
    public var label: String
    public var shortLabel: String
    public var code: String
    public init(id: String, label: String, shortLabel: String? = nil, code: String = "") {
        self.id = id
        self.label = label
        self.shortLabel = shortLabel ?? label
        self.code = code
    }
}

/// Shared CSUB registry: one canonical screen-to-sub-view table
/// driving the segmented bar on every layout pack (and the
/// LCARS indented sub-segments), so packs cannot desync.
/// Selection is in-memory only and resets on logout/session
/// teardown, matching Android `subViews.reset()` call sites.
public final class ScreenSubViewRegistry: ObservableObject {
    public static let screenChat = "CHAT"
    public static let screenPeople = "PEOPLE"
    public static let screenRadar = "RADAR"
    public static let screenMap = "MAP"
    public static let screenWorld = "WORLD"
    public static let screenOutfits = "OUTFITS"
    public static let screenBuild = "BUILD"

    public static let csub: [(screen: String, entries: [SubViewEntry])] = [
        (screenChat, [
            SubViewEntry(id: "local", label: "Local", shortLabel: "LOC", code: "01"),
            SubViewEntry(id: "im", label: "Messages", shortLabel: "IM", code: "02"),
            SubViewEntry(id: "group", label: "Groups", shortLabel: "GRP", code: "03"),
        ]),
        (screenPeople, [
            SubViewEntry(id: "all", label: "All Friends", shortLabel: "ALL", code: "01"),
            SubViewEntry(id: "online", label: "Online", shortLabel: "ONL", code: "02"),
            SubViewEntry(id: "offline", label: "Offline", shortLabel: "OFF", code: "03"),
        ]),
        (screenRadar, [
            SubViewEntry(id: "nearby", label: "Nearby", shortLabel: "NBY", code: "01"),
            SubViewEntry(id: "friends", label: "Friends", shortLabel: "FRD", code: "02"),
        ]),
        (screenMap, [
            SubViewEntry(id: "region", label: "Region", shortLabel: "REG", code: "01"),
            SubViewEntry(id: "landmarks", label: "Landmarks", shortLabel: "LMK", code: "02"),
        ]),
        (screenWorld, [
            SubViewEntry(id: "cam", label: "Camera", shortLabel: "CAM", code: "01"),
            SubViewEntry(id: "gfx", label: "Graphics", shortLabel: "GFX", code: "02"),
        ]),
        (screenOutfits, [
            SubViewEntry(id: "outfits", label: "Outfits", shortLabel: "WORN", code: "01"),
            SubViewEntry(id: "shape", label: "Body Shape", shortLabel: "SHP", code: "02"),
        ]),
        (screenBuild, [
            SubViewEntry(id: "create", label: "Create", shortLabel: "NEW", code: "01"),
            SubViewEntry(id: "object", label: "Object", shortLabel: "OBJ", code: "02"),
            SubViewEntry(id: "permissions", label: "Perms", shortLabel: "PRM", code: "03"),
            SubViewEntry(id: "shape", label: "Shape", shortLabel: "SHP", code: "04"),
            SubViewEntry(id: "texture", label: "Texture", shortLabel: "TEX", code: "05"),
            SubViewEntry(id: "contents", label: "Contents", shortLabel: "CNT", code: "06"),
        ]),
    ]

    private let definitions: [String: [SubViewEntry]]
    @Published public private(set) var activeSubViews: [String: String]

    public init(definitions: [String: [SubViewEntry]]? = nil) {
        let defs = definitions
            ?? Dictionary(uniqueKeysWithValues: Self.csub.map { ($0.screen, $0.entries) })
        self.definitions = defs
        self.activeSubViews = Self.defaultSelections(defs)
    }

    public func entriesFor(_ screenKey: String) -> [SubViewEntry] {
        definitions[screenKey.uppercased()] ?? []
    }

    public func activeSubView(_ screenKey: String) -> String {
        let key = screenKey.uppercased()
        let entries = definitions[key] ?? []
        if let current = activeSubViews[key],
           entries.isEmpty || entries.contains(where: { $0.id == current }) {
            return current
        }
        return entries.first?.id ?? ""
    }

    /// Unknown ids for a known screen are rejected (selection
    /// unchanged); unknown screens accept the id, matching
    /// Android `select`.
    public func select(_ screenKey: String, _ subViewId: String) {
        let key = screenKey.uppercased()
        if let entries = definitions[key],
           !entries.contains(where: { $0.id == subViewId }) {
            return
        }
        if activeSubViews[key] != subViewId {
            activeSubViews[key] = subViewId
        }
    }

    public func reset() {
        activeSubViews = Self.defaultSelections(definitions)
    }

    private static func defaultSelections(
        _ definitions: [String: [SubViewEntry]]
    ) -> [String: String] {
        var result: [String: String] = [:]
        for (screen, entries) in definitions {
            if let first = entries.first { result[screen] = first.id }
        }
        return result
    }
}

// MARK: - Segmented sub-view bar (Android ThemedSegmentedSubViewBar)

/// iOS translation: a touch segmented bar, horizontally
/// scrollable when more than 3 entries (Android `scrollable`
/// default), 48pt minimum height, hidden on the LCARS pack
/// (which renders indented spine sub-segments instead).
/// Theming rides the iOS design-pack tokens at the call site;
/// this view takes plain colours so it stays pack-agnostic.
public struct ThemedSegmentedSubViewBar: View {
    @Environment(\.linkpointTheme) private var theme
    public var entries: [SubViewEntry]
    public var selectedId: String
    public var onSelect: (String) -> Void
    public var hideOnLcars: Bool = true
    public var isLcarsPack: Bool = false
    public var uppercaseHeaders: Bool = false
    public var badgeCount: (SubViewEntry) -> Int = { _ in 0 }

    public init(entries: [SubViewEntry], selectedId: String,
                onSelect: @escaping (String) -> Void,
                hideOnLcars: Bool = true, isLcarsPack: Bool = false,
                uppercaseHeaders: Bool = false,
                badgeCount: @escaping (SubViewEntry) -> Int = { _ in 0 }) {
        self.entries = entries
        self.selectedId = selectedId
        self.onSelect = onSelect
        self.hideOnLcars = hideOnLcars
        self.isLcarsPack = isLcarsPack
        self.uppercaseHeaders = uppercaseHeaders
        self.badgeCount = badgeCount
    }

    public var scrollable: Bool { entries.count > 3 }

    public var body: some View {
        if entries.isEmpty || (hideOnLcars && isLcarsPack) {
            EmptyView()
        } else if scrollable {
            ScrollView(.horizontal, showsIndicators: false) { barRow }
                .accessibilityIdentifier("themed_segmented_subview_bar")
        } else {
            barRow
                .accessibilityIdentifier("themed_segmented_subview_bar")
        }
    }

    private var barRow: some View {
        HStack(spacing: 4) {
            ForEach(entries) { entry in
                let selected = entry.id == selectedId
                Button {
                    onSelect(entry.id)
                } label: {
                    HStack(spacing: 6) {
                        Text(uppercaseHeaders ? entry.label.uppercased() : entry.label)
                            .linkpointFont(.subheadline)
                            .fontWeight(selected ? .bold : .medium)
                            .lineLimit(1)
                        if badgeCount(entry) > 0 {
                            Text("\(badgeCount(entry))")
                                .linkpointFont(.caption2)
                                .fontWeight(.bold)
                        }
                    }
                    .frame(minWidth: scrollable ? 64 : nil,
                           minHeight: SystemDialogSheetPolicy.minTouchTargetPt)
                    .frame(maxWidth: scrollable ? nil : .infinity)
                    .padding(.horizontal, 10)
                    .background(selected ? theme.scheme.primary.color.opacity(0.25)
                                         : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("subview_tab_\(entry.id)")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(4)
    }
}

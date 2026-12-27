// Linkpoint for iOS — Gestures Manager sheet matching Firestorm
// `floater_gesture.xml` and `llfloatergesture.cpp`.
//
// Features:
// - Live search by gesture name, chat trigger, and replacement text.
// - Active-only filter control.
// - Per-row simulator activation toggle backed by `activeGestureIds` /
//   `isGestureActive(itemId:)` / `setGestureActive(itemId:active:completion:)`.
// - Chat trigger, replacement preview, and read-only shortcut badges.
// - Play button preserving VoiceOver labels and >= 44pt touch targets.
// - New Gesture creation (`AT_GESTURE` / asset type 21) and per-row Edit
//   action opening `GestureEditorSheetView`.
// - Inline capability and `noAssetFetch` notices so search and activation
//   toggles remain usable when playback or saving is unavailable.

import Foundation
import SwiftUI

/// Editor launch payload bundling an inventory item with an optional initial draft.
private struct GestureEditorLaunch: Identifiable {
    let item: InventoryItemInfo
    let initialDocument: GestureAsset?

    var id: UUID { item.id }
}

/// Session 2049: locked placeholder for gesture
/// surfaces under `@showinv=n` -- the inventory
/// blocked notice plus emergency release controls,
/// thumb-reachable in the single-window sheet.
struct RlvaInventoryLockedSectionView: View {
    let notice: String
    let surface: RlvaGestureInventoryGatePolicy.Surface
    let onEmergencyClear: () -> Void
    let onDisableRlva: () -> Void

    var body: some View {
        Section {
            // Session 2094: ThemedInline
            // adoption, RLVa inventory-
            // locked notice (first of five
            // sites in file). Warning tone
            // assertive override, no bottom
            // action (emergency controls
            // stay siblings); incumbent
            // default .footnote explicit;
            // no identifier existed.
            let rlvaLockedPlan =
                ThemedInlineStatusBannerPolicy
                .adoptionPlan(
                    for: .warning,
                    hasBottomAction: false)
            ThemedInlineStatusBanner(
                message: notice,
                tone: rlvaLockedPlan.tone,
                announcementOverride:
                    rlvaLockedPlan
                    .announcementOverride,
                font: .footnote
            )
            Button(role: .destructive) {
                onEmergencyClear()
            } label: {
                Label(
                    L10n.Shell.Rlva.emergencyClearAll.key,
                    systemImage: "xmark.shield.fill"
                )
            }
            .frame(minHeight: 44)
            Button(role: .destructive) {
                onDisableRlva()
            } label: {
                Label(
                    L10n.Shell.Rlva.disableAndClear.key,
                    systemImage: "power"
                )
            }
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier(surface.accessibilityIdentifier)
    }
}

/// The Gestures manager sheet: search, active-only filter, per-row activation
/// toggles, trigger/shortcut badges, Play, Edit, and New Gesture creation.
struct GesturesView: View {
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @AppStorage("gestures_enabled")
    private var gesturesEnabled = true

    @State private var gestures: [TextModeGesture] = []
    @State private var searchQuery = ""
    @State private var activeOnly = false
    @State private var isCreatingGesture = false
    @State private var editorLaunch: GestureEditorLaunch?
    @State private var status: String?
    @State private var statusIsError = false

    private var filteredGestures: [TextModeGesture] {
        GestureListFilter.filter(gestures, query: searchQuery, activeOnly: activeOnly)
    }

    private var rlvaBlockedNotice: String? {
        RlvaUiGateDecision.inventoryBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            locale: locale
        )
    }

    var body: some View {
        List {
            if let rlvaBlockedNotice {
                RlvaInventoryLockedSectionView(
                    notice: rlvaBlockedNotice,
                    surface: .manager,
                    onEmergencyClear: {
                        commerceInventoryStore
                            .clearAllRlvaRestrictions()
                    },
                    onDisableRlva: {
                        commerceInventoryStore.setRlvaEnabled(false)
                    }
                )
            } else {
            noticesSection

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Gestures.activeOnlyFilter.localized(in: locale),
                    isOn: $activeOnly
                )
            }

            Section {
                if gestures.isEmpty {
                    Text(L10n.Shell.Gestures.noGesturesInTheLoaded.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else if filteredGestures.isEmpty {
                    Text(L10n.Shell.Gestures.noMatchingGestures.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredGestures) { gesture in
                        gestureRow(gesture)
                    }
                }
            }

            if let status {
                Section {
                    // Session 2095: ThemedInline
                    // adoption, gestures status.
                    // Dynamic role: status maps
                    // to neutral polite, error
                    // stays assertive, no bottom
                    // action; incumbent .footnote
                    // kept explicit; no
                    // identifier existed.
                    let gesturesStatusPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: statusIsError
                                ? .error : .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: status,
                        tone: gesturesStatusPlan.tone,
                        announcementOverride:
                            gesturesStatusPlan
                            .announcementOverride,
                        font: .footnote
                    )
                }
            }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .searchable(text: $searchQuery, prompt: L10n.Shell.Gestures.searchPrompt.key)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(L10n.Shell.Common.refresh.key) { reloadGestures() }
                    .disabled(rlvaBlockedNotice != nil)
                    .accessibilityLabel(L10n.Shell.Ui.refreshGestures.key)
                    .linkpointTouchTarget()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n.Shell.Gestures.newGesture.key) {
                    createNewGesture()
                }
                .disabled(isCreatingGesture || rlvaBlockedNotice != nil || !commerceInventoryStore.hasUploadCapability)
                .linkpointTouchTarget()
            }
        }
        .sheet(item: $editorLaunch) { launch in
            GestureEditorSheetView(
                item: launch.item,
                initialDocument: launch.initialDocument
            ) {
                reloadGestures()
            }
        }
        .onAppear { reloadGestures() }
        .onChange(of: commerceInventoryStore.activeGestureIds) { reloadGestures() }
        .onChange(of: socialChatStore.gestureTriggers) { reloadGestures() }
        .onChange(of: commerceInventoryStore.inventorySnapshot) { reloadGestures() }
        .onChange(of: commerceInventoryStore.rlvaRestrictions) {
            if RlvaGestureInventoryGatePolicy
                .shouldClearPendingEditorLaunch(
                    store: commerceInventoryStore.rlvaRestrictions
                ) {
                editorLaunch = nil
                gestures = []
            } else {
                reloadGestures()
            }
        }
        .linkpointSheetChrome(title: L10n.Shell.Connected.gestures)
    }

    // MARK: - Sections & Rows

    @ViewBuilder
    private var noticesSection: some View {
        if WorldGesturesQuickPlayPolicy
            .showsDisabledBanner(
                gesturesEnabled: gesturesEnabled
            ) {
            Section {
                Text(WorldGesturesQuickPlayLabels
                    .localized(in: locale)
                    .disabledBanner)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(
                        "gestures_manager_disabled_banner"
                    )
            }
        }
        if socialChatStore.textModePreferences.noAssetFetch {
            Section {
                Text(L10n.Shell.Gestures.gesturePlayNeedsTheAsset.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        if !commerceInventoryStore.hasUpdateGestureCapability {
            Section {
                // Mirror cycle 1166: ThemedInline
                // adoption, gesture save-
                // capability warning. Warning
                // tone assertive override, no
                // bottom action; incumbent
                // .footnote kept explicit; no
                // identifier existed; create-
                // capability sibling kept.
                let saveCapabilityPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.Gestures
                        .saveCapabilityMissing
                        .localized(in: locale),
                    tone: saveCapabilityPlan.tone,
                    announcementOverride:
                        saveCapabilityPlan
                        .announcementOverride,
                    font: .footnote
                )
            }
        }
        if !commerceInventoryStore.hasUploadCapability {
            Section {
                // Session 2096: ThemedInline
                // adoption, gesture create-
                // capability warning. Warning
                // tone assertive override, no
                // bottom action; incumbent
                // .footnote kept explicit; no
                // identifier existed; world-
                // status sibling kept.
                let createCapabilityPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: L10n.Shell.Gestures
                        .createCapabilityMissing
                        .localized(in: locale),
                    tone: createCapabilityPlan.tone,
                    announcementOverride:
                        createCapabilityPlan
                        .announcementOverride,
                    font: .footnote
                )
            }
        }
    }

    private func gestureRow(_ gesture: TextModeGesture) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if let itemId = gesture.itemId {
                AccessibleInlineToggle(
                    isOn: Binding(
                        get: { commerceInventoryStore.isGestureActive(itemId: itemId) },
                        set: { active in
                            toggleGestureActive(gesture: gesture, itemId: itemId, active: active)
                        }
                    ),
                    accessibilityLabel: L10n.Shell.Gestures.toggleActiveA11y.formatted(
                        in: locale,
                        ["v1": gesture.name]
                    )
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(gesture.name)
                    .linkpointFont(.body)

                if gesture.trigger != nil || gesture.shortcutLabel != nil {
                    HStack(spacing: 6) {
                        if let trigger = gesture.trigger {
                            AccessibleStatusBadge(label: trigger, tone: .primary, showsIcon: false)
                        }
                        if let shortcut = gesture.shortcutLabel {
                            AccessibleStatusBadge(label: shortcut, tone: .neutral, showsIcon: false)
                        }
                    }
                }

                if let replaceWith = gesture.replaceWith, !replaceWith.isEmpty {
                    Text(replaceWith)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let itemId = gesture.itemId,
               let inventoryItem = commerceInventoryStore.inventoryItemForGesture(id: itemId) {
                Button(L10n.Shell.Gestures.editGesture.key) {
                    editorLaunch = GestureEditorLaunch(item: inventoryItem, initialDocument: nil)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget()
                .accessibilityLabel(
                    L10n.Shell.Gestures.editGestureA11y.formatted(in: locale, ["v1": gesture.name])
                )
            }

            Button(L10n.Shell.Common.play.key) {
                let played = commerceInventoryStore.playGesture(itemId: gesture.id)
                statusIsError = !played
                status = played
                    ? "Playing gesture “\(gesture.name)”."
                    : "Could not play “\(gesture.name)” — the asset fetch did not start (text mode may be on, or the region has not answered the ViewerAsset capability yet)."
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .linkpointTouchTarget()
            .disabled(!WorldGesturesQuickPlayPolicy
                .playEnabled(
                    gesturesEnabled: gesturesEnabled
                ))
            .accessibilityLabel(L10n.Shell.Ui.playGesture.formatted(in: locale, ["v1": "\(gesture.name)"]))
        }
        .padding(.vertical, 2)
    }

    // MARK: - Actions

    private func reloadGestures() {
        guard !RlvaGestureInventoryGatePolicy
            .shouldSuppressInventoryFetch(
                store: commerceInventoryStore.rlvaRestrictions
            ) else {
            gestures = []
            return
        }
        gestures = commerceInventoryStore.gestures(triggers: socialChatStore.gestureTriggers)
    }

    private func toggleGestureActive(gesture: TextModeGesture, itemId: UUID, active: Bool) {
        commerceInventoryStore.setGestureActive(itemId: itemId, active: active) { error in
            if let error {
                statusIsError = true
                status = error.localizedDescription
            } else {
                statusIsError = false
                status = active
                    ? "Activated gesture “\(gesture.name)”."
                    : "Deactivated gesture “\(gesture.name)”."
                reloadGestures()
            }
        }
    }

    private func createNewGesture() {
        guard !isCreatingGesture, rlvaBlockedNotice == nil else { return }
        isCreatingGesture = true
        status = nil
        Task { @MainActor in
            defer { isCreatingGesture = false }
            do {
                let created = try await commerceInventoryStore.createGesture(
                    name: L10n.Shell.Gestures.newGesture.localized(in: locale),
                    description: "",
                    initialDocument: .empty
                )
                reloadGestures()
                statusIsError = false
                status = "Created gesture “\(created.name)”."
                editorLaunch = GestureEditorLaunch(item: created, initialDocument: .empty)
            } catch {
                statusIsError = true
                status = error.localizedDescription
            }
        }
    }
}

/// In-world Gestures quick-play sheet labels (Android
/// aea0d64b world_gestures_*, catalog x11 s1688). iOS
/// GesturesView is the manager; the quick-play sheet
/// (WorldGesturesQuickPlayView, s1689) binds these
/// labels for its play rows, muted banner, and Open
/// Gestures manager link. Per-field
/// degradation as in MicRecorderLabels: blank, raw
/// key, control chars, or a template missing/
/// duplicating its placeholder falls back to English.
struct WorldGesturesQuickPlayLabels {
    var activateCd = "Activate %1$@"
    var activeSection = "Active Gestures (%1$lld)"
    var bulkActivate = "Activate"
    var bulkDeactivate = "Deactivate"
    var bulkDeselectAll = "Deselect all"
    var bulkSelectAll = "Select all"
    var clearSearchCd = "Clear search"
    var deactivateCd = "Deactivate %1$@"
    var disabledBanner = "Gestures are muted. Chat triggers and playback are paused while your active gestures stay saved."
    var doneSelecting = "Done"
    var enabledLabel = "Gestures enabled"
    var fallbackName = "Gesture %1$@"
    var filterActiveOnly = "Active only"
    var filterAll = "All"
    var hotkeyBadgeCd = "Shortcut: %1$@"
    var inactiveGesture = "Inactive gesture"
    var inventorySection = "Inventory Gestures (%1$lld)"
    var loadingAsset = "loading asset…"
    var noActiveGesturesYetActivate = "No active gestures yet. Activate a gesture from your inventory below."
    var noSearchMatches = "No gestures match \"%1$@\"."
    var openManager = "Open Gestures manager"
    var openYourGesturesFolderIn = "Open your Gestures folder in Inventory if your gestures have not loaded yet."
    var playCd = "Play %1$@"
    var searchPlaceholder = "Search gestures or triggers"
    var selectAction = "Select"
    var selectItemCd = "Select %1$@"
    var sortActiveFirst = "Active first"
    var sortAz = "A–Z"
    var sortChip = "Sort: %1$@"
    var title = "Gestures"
    var triggerPrefix = "Trigger: %1$@"

    static let english = WorldGesturesQuickPlayLabels()

    static func localized(in locale: Locale)
        -> WorldGesturesQuickPlayLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> WorldGesturesQuickPlayLabels {
        typealias K = L10n.World
        return WorldGesturesQuickPlayLabels(
            activateCd: template(
                localized(K.gesturesActivateCd),
                key: K.gesturesActivateCd,
                required: ["%1$@"]
            )
                ?? english.activateCd,
            activeSection: template(
                localized(K.gesturesActiveSection),
                key: K.gesturesActiveSection,
                required: ["%1$lld"]
            )
                ?? english.activeSection,
            bulkActivate: template(
                localized(K.gesturesBulkActivate),
                key: K.gesturesBulkActivate,
                required: []
            )
                ?? english.bulkActivate,
            bulkDeactivate: template(
                localized(K.gesturesBulkDeactivate),
                key: K.gesturesBulkDeactivate,
                required: []
            )
                ?? english.bulkDeactivate,
            bulkDeselectAll: template(
                localized(K.gesturesBulkDeselectAll),
                key: K.gesturesBulkDeselectAll,
                required: []
            )
                ?? english.bulkDeselectAll,
            bulkSelectAll: template(
                localized(K.gesturesBulkSelectAll),
                key: K.gesturesBulkSelectAll,
                required: []
            )
                ?? english.bulkSelectAll,
            clearSearchCd: template(
                localized(K.gesturesClearSearchCd),
                key: K.gesturesClearSearchCd,
                required: []
            )
                ?? english.clearSearchCd,
            deactivateCd: template(
                localized(K.gesturesDeactivateCd),
                key: K.gesturesDeactivateCd,
                required: ["%1$@"]
            )
                ?? english.deactivateCd,
            disabledBanner: template(
                localized(K.gesturesDisabledBanner),
                key: K.gesturesDisabledBanner,
                required: []
            )
                ?? english.disabledBanner,
            doneSelecting: template(
                localized(K.gesturesDoneSelecting),
                key: K.gesturesDoneSelecting,
                required: []
            )
                ?? english.doneSelecting,
            enabledLabel: template(
                localized(K.gesturesEnabledLabel),
                key: K.gesturesEnabledLabel,
                required: []
            )
                ?? english.enabledLabel,
            fallbackName: template(
                localized(K.gesturesFallbackName),
                key: K.gesturesFallbackName,
                required: ["%1$@"]
            )
                ?? english.fallbackName,
            filterActiveOnly: template(
                localized(K.gesturesFilterActiveOnly),
                key: K.gesturesFilterActiveOnly,
                required: []
            )
                ?? english.filterActiveOnly,
            filterAll: template(
                localized(K.gesturesFilterAll),
                key: K.gesturesFilterAll,
                required: []
            )
                ?? english.filterAll,
            hotkeyBadgeCd: template(
                localized(K.gesturesHotkeyBadgeCd),
                key: K.gesturesHotkeyBadgeCd,
                required: ["%1$@"]
            )
                ?? english.hotkeyBadgeCd,
            inactiveGesture: template(
                localized(K.gesturesInactiveGesture),
                key: K.gesturesInactiveGesture,
                required: []
            )
                ?? english.inactiveGesture,
            inventorySection: template(
                localized(K.gesturesInventorySection),
                key: K.gesturesInventorySection,
                required: ["%1$lld"]
            )
                ?? english.inventorySection,
            loadingAsset: template(
                localized(K.gesturesLoadingAsset),
                key: K.gesturesLoadingAsset,
                required: []
            )
                ?? english.loadingAsset,
            noActiveGesturesYetActivate: template(
                localized(K.gesturesNoActiveGesturesYetActivate),
                key: K.gesturesNoActiveGesturesYetActivate,
                required: []
            )
                ?? english.noActiveGesturesYetActivate,
            noSearchMatches: template(
                localized(K.gesturesNoSearchMatches),
                key: K.gesturesNoSearchMatches,
                required: ["%1$@"]
            )
                ?? english.noSearchMatches,
            openManager: template(
                localized(K.gesturesOpenManager),
                key: K.gesturesOpenManager,
                required: []
            )
                ?? english.openManager,
            openYourGesturesFolderIn: template(
                localized(K.gesturesOpenYourGesturesFolderIn),
                key: K.gesturesOpenYourGesturesFolderIn,
                required: []
            )
                ?? english.openYourGesturesFolderIn,
            playCd: template(
                localized(K.gesturesPlayCd),
                key: K.gesturesPlayCd,
                required: ["%1$@"]
            )
                ?? english.playCd,
            searchPlaceholder: template(
                localized(K.gesturesSearchPlaceholder),
                key: K.gesturesSearchPlaceholder,
                required: []
            )
                ?? english.searchPlaceholder,
            selectAction: template(
                localized(K.gesturesSelectAction),
                key: K.gesturesSelectAction,
                required: []
            )
                ?? english.selectAction,
            selectItemCd: template(
                localized(K.gesturesSelectItemCd),
                key: K.gesturesSelectItemCd,
                required: ["%1$@"]
            )
                ?? english.selectItemCd,
            sortActiveFirst: template(
                localized(K.gesturesSortActiveFirst),
                key: K.gesturesSortActiveFirst,
                required: []
            )
                ?? english.sortActiveFirst,
            sortAz: template(
                localized(K.gesturesSortAz),
                key: K.gesturesSortAz,
                required: []
            )
                ?? english.sortAz,
            sortChip: template(
                localized(K.gesturesSortChip),
                key: K.gesturesSortChip,
                required: ["%1$@"]
            )
                ?? english.sortChip,
            title: template(
                localized(K.gesturesTitle),
                key: K.gesturesTitle,
                required: []
            )
                ?? english.title,
            triggerPrefix: template(
                localized(K.gesturesTriggerPrefix),
                key: K.gesturesTriggerPrefix,
                required: ["%1$@"]
            )
                ?? english.triggerPrefix
        )
    }

    func activeSectionTitle(count: Int) -> String {
        activeSection.replacingOccurrences(
            of: "%1$lld", with: String(count)
        )
    }

    func inventorySectionTitle(count: Int) -> String {
        inventorySection.replacingOccurrences(
            of: "%1$lld", with: String(count)
        )
    }

    func playCdLabel(name: String) -> String {
        playCd.replacingOccurrences(
            of: "%1$@", with: name
        )
    }

    private static func template(
        _ value: String, key: L10nKey, required: [String]
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != key.rawValue,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        var rest = trimmed
        for placeholder in required {
            guard rest.components(
                separatedBy: placeholder
            ).count == 2
            else { return nil }
            rest = rest.replacingOccurrences(
                of: placeholder, with: ""
            )
        }
        guard !rest.contains("%") else { return nil }
        return trimmed
    }
}

/// Quick-play sheet row/section decisions (Android
/// WorldGesturesSheetContent): active section is the
/// active subset, inventory section lists every loaded
/// gesture, play is gated on the gestures-enabled
/// master toggle, and the muted banner shows exactly
/// when that toggle is off.
enum WorldGesturesQuickPlayPolicy {
    static func activeGestures(
        _ gestures: [TextModeGesture]
    ) -> [TextModeGesture] {
        gestures.filter(\.isActive)
    }

    static func inventoryGestures(
        _ gestures: [TextModeGesture]
    ) -> [TextModeGesture] {
        gestures
    }

    static func showsDisabledBanner(
        gesturesEnabled: Bool
    ) -> Bool {
        !gesturesEnabled
    }

    static func playEnabled(gesturesEnabled: Bool) -> Bool {
        gesturesEnabled
    }

    static func displayName(
        _ gesture: TextModeGesture,
        labels: WorldGesturesQuickPlayLabels
    ) -> String {
        let name = gesture.name.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !name.isEmpty { return name }
        if let trigger = gesture.trigger?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ), !trigger.isEmpty {
            return trigger
        }
        return labels.fallbackName.replacingOccurrences(
            of: "%1$@", with: String(gesture.id.prefix(8))
        )
    }

    static func activeSubtitle(
        _ gesture: TextModeGesture,
        labels: WorldGesturesQuickPlayLabels
    ) -> String {
        var parts: [String] = []
        if let trigger = gesture.trigger?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ), !trigger.isEmpty {
            parts.append(labels.triggerPrefix
                .replacingOccurrences(
                    of: "%1$@", with: trigger
                ))
        }
        if let replaceWith = gesture.replaceWith?
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            ),
           !replaceWith.isEmpty {
            parts.append(replaceWith)
        }
        if parts.isEmpty {
            return gesture.description.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        }
        return parts.joined(separator: " · ")
    }

    static func inventorySubtitle(
        _ gesture: TextModeGesture,
        labels: WorldGesturesQuickPlayLabels
    ) -> String {
        let description = gesture.description
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        return description.isEmpty
            ? labels.inactiveGesture : description
    }
}

/// In-world Gestures quick-play sheet (Android
/// WorldGesturesSheet): active + inventory sections
/// with play and activate/deactivate, the
/// gestures-enabled master toggle persisted under
/// Android's `gestures_enabled` key (default on), the
/// muted banner while off, and Open Gestures manager.
/// Chat-trigger suppression landed in mirror c856
/// and manager Play gating in s1690; sheet playback
/// is gated here.
struct WorldGesturesQuickPlayView: View {
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self)
    private var commerceInventoryStore
    @Environment(SocialChatStore.self)
    private var socialChatStore
    @AppStorage("gestures_enabled")
    private var gesturesEnabled = true

    @State private var gestures: [TextModeGesture] = []
    @State private var showingManager = false
    @State private var status: String?

    private var labels: WorldGesturesQuickPlayLabels {
        WorldGesturesQuickPlayLabels.localized(in: locale)
    }

    private var activeGestures: [TextModeGesture] {
        WorldGesturesQuickPlayPolicy.activeGestures(gestures)
    }

    private var rlvaBlockedNotice: String? {
        RlvaUiGateDecision.inventoryBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            locale: locale
        )
    }

    var body: some View {
        List {
            if let rlvaBlockedNotice {
                RlvaInventoryLockedSectionView(
                    notice: rlvaBlockedNotice,
                    surface: .worldQuickPlay,
                    onEmergencyClear: {
                        commerceInventoryStore
                            .clearAllRlvaRestrictions()
                    },
                    onDisableRlva: {
                        commerceInventoryStore.setRlvaEnabled(false)
                    }
                )
            } else {
            Section {
                AccessibleSwitchRow(
                    title: labels.enabledLabel,
                    isOn: $gesturesEnabled
                )
                if WorldGesturesQuickPlayPolicy
                    .showsDisabledBanner(
                        gesturesEnabled: gesturesEnabled
                    ) {
                    Text(labels.disabledBanner)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier(
                            "world_gestures_disabled_banner"
                        )
                }
                if let status {
                    // Session 2097: ThemedInline
                    // adoption, world-gestures
                    // status error (last site in
                    // file). Error tone assertive,
                    // no bottom action; incumbent
                    // .footnote kept explicit; no
                    // identifier existed (disabled
                    // banner sibling keeps its own).
                    let worldStatusPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: status,
                        tone: worldStatusPlan.tone,
                        announcementOverride:
                            worldStatusPlan
                            .announcementOverride,
                        font: .footnote
                    )
                }
            }

            Section(
                header: Text(labels.activeSectionTitle(
                    count: activeGestures.count
                ))
            ) {
                if activeGestures.isEmpty {
                    Text(labels.noActiveGesturesYetActivate)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(activeGestures) { gesture in
                        quickPlayRow(gesture, isActive: true)
                    }
                }
            }

            Section(
                header: Text(labels.inventorySectionTitle(
                    count: gestures.count
                ))
            ) {
                if gestures.isEmpty {
                    Text(labels.openYourGesturesFolderIn)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(gestures) { gesture in
                        quickPlayRow(
                            gesture, isActive: gesture.isActive
                        )
                    }
                }
            }

            Section {
                Button(labels.openManager) {
                    showingManager = true
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier(
                    "world_gestures_open_manager"
                )
            }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .sheet(isPresented: $showingManager) {
            GesturesView()
        }
        .onAppear { reloadGestures() }
        .onChange(of: commerceInventoryStore.activeGestureIds) {
            reloadGestures()
        }
        .onChange(of: socialChatStore.gestureTriggers) {
            reloadGestures()
        }
        .onChange(of: commerceInventoryStore.inventorySnapshot) {
            reloadGestures()
        }
        .onChange(of: commerceInventoryStore.rlvaRestrictions) {
            if RlvaGestureInventoryGatePolicy.isLocked(
                store: commerceInventoryStore.rlvaRestrictions
            ) {
                showingManager = false
                gestures = []
            } else {
                reloadGestures()
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Connected.gestures,
            phoneSheetSurface: .worldGestures
        )
    }

    private func quickPlayRow(
        _ gesture: TextModeGesture, isActive: Bool
    ) -> some View {
        let name = WorldGesturesQuickPlayPolicy
            .displayName(gesture, labels: labels)
        let subtitle = isActive
            ? WorldGesturesQuickPlayPolicy
            .activeSubtitle(gesture, labels: labels)
            : WorldGesturesQuickPlayPolicy
            .inventorySubtitle(gesture, labels: labels)
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .linkpointFont(.body)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Button {
                _ = commerceInventoryStore.playGesture(
                    itemId: gesture.id
                )
            } label: {
                Image(systemName: "play.fill")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .linkpointTouchTarget()
            .disabled(!WorldGesturesQuickPlayPolicy
                .playEnabled(
                    gesturesEnabled: gesturesEnabled
                ))
            .accessibilityLabel(labels.playCdLabel(name: name))
            if let itemId = gesture.itemId {
                Button {
                    toggleActive(
                        itemId: itemId, active: !isActive
                    )
                } label: {
                    Image(systemName: isActive
                        ? "xmark" : "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget()
                .accessibilityLabel(
                    (isActive
                        ? labels.deactivateCd
                        : labels.activateCd)
                        .replacingOccurrences(
                            of: "%1$@", with: name
                        )
                )
            }
        }
        .padding(.vertical, 2)
    }

    private func reloadGestures() {
        guard !RlvaGestureInventoryGatePolicy
            .shouldSuppressInventoryFetch(
                store: commerceInventoryStore.rlvaRestrictions
            ) else {
            gestures = []
            return
        }
        gestures = commerceInventoryStore.gestures(
            triggers: socialChatStore.gestureTriggers
        )
    }

    private func toggleActive(itemId: UUID, active: Bool) {
        commerceInventoryStore.setGestureActive(
            itemId: itemId, active: active
        ) { error in
            status = error?.localizedDescription
            if error == nil { reloadGestures() }
        }
    }
}

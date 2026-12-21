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

/// The Gestures manager sheet: search, active-only filter, per-row activation
/// toggles, trigger/shortcut badges, Play, Edit, and New Gesture creation.
struct GesturesView: View {
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore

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

    var body: some View {
        List {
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
                    AccessibleStatusBanner(status, role: statusIsError ? .error : .status, font: .footnote)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .searchable(text: $searchQuery, prompt: L10n.Shell.Gestures.searchPrompt.key)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(L10n.Shell.Common.refresh.key) { reloadGestures() }
                    .accessibilityLabel(L10n.Shell.Ui.refreshGestures.key)
                    .linkpointTouchTarget()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n.Shell.Gestures.newGesture.key) {
                    createNewGesture()
                }
                .disabled(isCreatingGesture || !commerceInventoryStore.hasUploadCapability)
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
        .linkpointSheetChrome(title: L10n.Shell.Connected.gestures)
    }

    // MARK: - Sections & Rows

    @ViewBuilder
    private var noticesSection: some View {
        if socialChatStore.textModePreferences.noAssetFetch {
            Section {
                Text(L10n.Shell.Gestures.gesturePlayNeedsTheAsset.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        if !commerceInventoryStore.hasUpdateGestureCapability {
            Section {
                AccessibleStatusBanner(
                    L10n.Shell.Gestures.saveCapabilityMissing.localized(in: locale),
                    role: .warning,
                    font: .footnote
                )
            }
        }
        if !commerceInventoryStore.hasUploadCapability {
            Section {
                AccessibleStatusBanner(
                    L10n.Shell.Gestures.createCapabilityMissing.localized(in: locale),
                    role: .warning,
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
            .accessibilityLabel(L10n.Shell.Ui.playGesture.formatted(in: locale, ["v1": "\(gesture.name)"]))
        }
        .padding(.vertical, 2)
    }

    // MARK: - Actions

    private func reloadGestures() {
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
        guard !isCreatingGesture else { return }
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
/// itself (play rows + gestures-enabled banner + Open
/// Gestures manager link) is queued, so this is the
/// localized label seam it will bind. Per-field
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
        -> WorldGesturesQuickPlayLabels
    {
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
                required: ["%1$@"])
                ?? english.activateCd,
            activeSection: template(
                localized(K.gesturesActiveSection),
                key: K.gesturesActiveSection,
                required: ["%1$lld"])
                ?? english.activeSection,
            bulkActivate: template(
                localized(K.gesturesBulkActivate),
                key: K.gesturesBulkActivate,
                required: [])
                ?? english.bulkActivate,
            bulkDeactivate: template(
                localized(K.gesturesBulkDeactivate),
                key: K.gesturesBulkDeactivate,
                required: [])
                ?? english.bulkDeactivate,
            bulkDeselectAll: template(
                localized(K.gesturesBulkDeselectAll),
                key: K.gesturesBulkDeselectAll,
                required: [])
                ?? english.bulkDeselectAll,
            bulkSelectAll: template(
                localized(K.gesturesBulkSelectAll),
                key: K.gesturesBulkSelectAll,
                required: [])
                ?? english.bulkSelectAll,
            clearSearchCd: template(
                localized(K.gesturesClearSearchCd),
                key: K.gesturesClearSearchCd,
                required: [])
                ?? english.clearSearchCd,
            deactivateCd: template(
                localized(K.gesturesDeactivateCd),
                key: K.gesturesDeactivateCd,
                required: ["%1$@"])
                ?? english.deactivateCd,
            disabledBanner: template(
                localized(K.gesturesDisabledBanner),
                key: K.gesturesDisabledBanner,
                required: [])
                ?? english.disabledBanner,
            doneSelecting: template(
                localized(K.gesturesDoneSelecting),
                key: K.gesturesDoneSelecting,
                required: [])
                ?? english.doneSelecting,
            enabledLabel: template(
                localized(K.gesturesEnabledLabel),
                key: K.gesturesEnabledLabel,
                required: [])
                ?? english.enabledLabel,
            fallbackName: template(
                localized(K.gesturesFallbackName),
                key: K.gesturesFallbackName,
                required: ["%1$@"])
                ?? english.fallbackName,
            filterActiveOnly: template(
                localized(K.gesturesFilterActiveOnly),
                key: K.gesturesFilterActiveOnly,
                required: [])
                ?? english.filterActiveOnly,
            filterAll: template(
                localized(K.gesturesFilterAll),
                key: K.gesturesFilterAll,
                required: [])
                ?? english.filterAll,
            hotkeyBadgeCd: template(
                localized(K.gesturesHotkeyBadgeCd),
                key: K.gesturesHotkeyBadgeCd,
                required: ["%1$@"])
                ?? english.hotkeyBadgeCd,
            inactiveGesture: template(
                localized(K.gesturesInactiveGesture),
                key: K.gesturesInactiveGesture,
                required: [])
                ?? english.inactiveGesture,
            inventorySection: template(
                localized(K.gesturesInventorySection),
                key: K.gesturesInventorySection,
                required: ["%1$lld"])
                ?? english.inventorySection,
            loadingAsset: template(
                localized(K.gesturesLoadingAsset),
                key: K.gesturesLoadingAsset,
                required: [])
                ?? english.loadingAsset,
            noActiveGesturesYetActivate: template(
                localized(K.gesturesNoActiveGesturesYetActivate),
                key: K.gesturesNoActiveGesturesYetActivate,
                required: [])
                ?? english.noActiveGesturesYetActivate,
            noSearchMatches: template(
                localized(K.gesturesNoSearchMatches),
                key: K.gesturesNoSearchMatches,
                required: ["%1$@"])
                ?? english.noSearchMatches,
            openManager: template(
                localized(K.gesturesOpenManager),
                key: K.gesturesOpenManager,
                required: [])
                ?? english.openManager,
            openYourGesturesFolderIn: template(
                localized(K.gesturesOpenYourGesturesFolderIn),
                key: K.gesturesOpenYourGesturesFolderIn,
                required: [])
                ?? english.openYourGesturesFolderIn,
            playCd: template(
                localized(K.gesturesPlayCd),
                key: K.gesturesPlayCd,
                required: ["%1$@"])
                ?? english.playCd,
            searchPlaceholder: template(
                localized(K.gesturesSearchPlaceholder),
                key: K.gesturesSearchPlaceholder,
                required: [])
                ?? english.searchPlaceholder,
            selectAction: template(
                localized(K.gesturesSelectAction),
                key: K.gesturesSelectAction,
                required: [])
                ?? english.selectAction,
            selectItemCd: template(
                localized(K.gesturesSelectItemCd),
                key: K.gesturesSelectItemCd,
                required: ["%1$@"])
                ?? english.selectItemCd,
            sortActiveFirst: template(
                localized(K.gesturesSortActiveFirst),
                key: K.gesturesSortActiveFirst,
                required: [])
                ?? english.sortActiveFirst,
            sortAz: template(
                localized(K.gesturesSortAz),
                key: K.gesturesSortAz,
                required: [])
                ?? english.sortAz,
            sortChip: template(
                localized(K.gesturesSortChip),
                key: K.gesturesSortChip,
                required: ["%1$@"])
                ?? english.sortChip,
            title: template(
                localized(K.gesturesTitle),
                key: K.gesturesTitle,
                required: [])
                ?? english.title,
            triggerPrefix: template(
                localized(K.gesturesTriggerPrefix),
                key: K.gesturesTriggerPrefix,
                required: ["%1$@"])
                ?? english.triggerPrefix
        )
    }

    func activeSectionTitle(count: Int) -> String {
        activeSection.replacingOccurrences(
            of: "%1$lld", with: String(count))
    }

    func inventorySectionTitle(count: Int) -> String {
        inventorySection.replacingOccurrences(
            of: "%1$lld", with: String(count))
    }

    func playCdLabel(name: String) -> String {
        playCd.replacingOccurrences(
            of: "%1$@", with: name)
    }

    private static func template(
        _ value: String, key: L10nKey, required: [String]
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != key.rawValue,
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        var rest = trimmed
        for placeholder in required {
            guard rest.components(
                separatedBy: placeholder).count == 2
            else { return nil }
            rest = rest.replacingOccurrences(
                of: placeholder, with: "")
        }
        guard !rest.contains("%") else { return nil }
        return trimmed
    }
}

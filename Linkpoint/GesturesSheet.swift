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

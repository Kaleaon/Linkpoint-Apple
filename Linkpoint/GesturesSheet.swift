// Linkpoint for Apple — Gestures Manager sheet.
//
// Displays Active and Inventory gesture sections with live activation toggles,
// chat trigger badges from `socialChatStore.gestureTriggers`, 1-tap Play, Edit,
// and New Gesture authoring backed by `GestureEditorSheetView`.

import SwiftUI

/// The Gestures manager sheet: Active gestures with chat triggers, Inventory
/// gestures with live activation toggles, Play, Edit, and New Gesture creation.
struct GesturesView: View {
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore

    @State private var gestureItems: [InventoryItemInfo] = []
    @State private var status: String?
    @State private var statusIsError = false
    @State private var editorTarget: GestureEditorTarget?

    private var sectioned: GestureSectionedList {
        GestureEditorLogic.buildSectionedList(
            items: gestureItems,
            activeGestureIds: commerceInventoryStore.activeGestureIds,
            triggers: socialChatStore.gestureTriggers
        )
    }

    private var targetNewGestureFolderId: UUID? {
        GestureEditorLogic.resolveTargetGestureFolderId(in: commerceInventoryStore.inventorySnapshot)
    }

    var body: some View {
        List {
            if socialChatStore.textModePreferences.noAssetFetch {
                Section {
                    AccessibleStatusBanner(
                        L10n.Shell.Gestures.gesturePlayNeedsTheAsset.localized(in: locale),
                        role: .warning,
                        font: .footnote
                    )
                }
            }

            activeSection
            inventorySection

            if let status {
                Section {
                    AccessibleStatusBanner(status, role: statusIsError ? .error : .status, font: .footnote)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Shell.Common.refresh.key) {
                    refreshGestures()
                }
                .accessibilityLabel(L10n.Shell.Ui.refreshGestures.key)
                .accessibilityIdentifier("gestures_refresh_button")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    if let folderId = targetNewGestureFolderId {
                        editorTarget = .create(folderId: folderId)
                    }
                } label: {
                    Label(L10n.Shell.Gestures.newGesture.key, systemImage: "plus")
                }
                .disabled(targetNewGestureFolderId == nil)
                .accessibilityIdentifier("gestures_new_button")
            }
        }
        .sheet(item: $editorTarget) { target in
            GestureEditorSheetView(
                target: target,
                onSaved: {
                    refreshGestures()
                },
                onDismiss: {
                    editorTarget = nil
                }
            )
        }
        .onAppear {
            refreshGestures()
        }
        .linkpointSheetChrome(title: L10n.Shell.Connected.gestures)
    }

    private var activeSection: some View {
        Section {
            if sectioned.active.isEmpty {
                Text(L10n.Shell.Gestures.noActiveGestures.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(sectioned.active) { entry in
                    gestureRow(entry, sectionPrefix: "active")
                }
            }
        } header: {
            Text(
                L10n.Shell.Gestures.activeSection.formatted(
                    in: locale,
                    ["count": "\(sectioned.active.count)"]
                )
            )
            .linkpointFont(.caption)
        }
    }

    private var inventorySection: some View {
        Section {
            if sectioned.inventory.isEmpty {
                Text(L10n.Shell.Gestures.noGesturesInTheLoaded.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(sectioned.inventory) { entry in
                    gestureRow(entry, sectionPrefix: "inventory")
                }
            }
        } header: {
            Text(
                L10n.Shell.Gestures.inventorySection.formatted(
                    in: locale,
                    ["count": "\(sectioned.inventory.count)"]
                )
            )
            .linkpointFont(.caption)
        }
    }

    private func gestureRow(_ entry: GestureListEntry, sectionPrefix: String) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .linkpointFont(.body)
                    .lineLimit(1)
                if let trigger = entry.trigger {
                    let badgeText = L10n.Shell.Gestures.triggerBadge.formatted(in: locale, ["trigger": trigger])
                    let detail = entry.replaceWith.map { "\(badgeText) → \($0)" } ?? badgeText
                    Text(detail)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(
                        entry.isActive
                            ? L10n.Shell.Gestures.activeBadge.key
                            : L10n.Shell.Gestures.inactiveLabel.key
                    )
                    .linkpointFont(.caption)
                    .foregroundStyle(entry.isActive ? .primary : .secondary)
                    .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            Button {
                let played = commerceInventoryStore.playGesture(itemId: entry.id.uuidString)
                statusIsError = !played
                status = played
                    ? "Playing gesture “\(entry.name)”."
                    : "Could not play “\(entry.name)” — the asset fetch did not start (text mode may be on, or the region has not answered the ViewerAsset capability yet)."
            } label: {
                Image(systemName: "play.fill")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .linkpointTouchTarget()
            .accessibilityLabel(L10n.Shell.Ui.playGesture.formatted(in: locale, ["v1": entry.name]))
            .accessibilityIdentifier("gesture_\(sectionPrefix)_play_\(entry.id.uuidString)")

            if let item = entry.item {
                Button {
                    editorTarget = .edit(item: item)
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget()
                .accessibilityLabel(L10n.Shell.Gestures.editGestureA11y.formatted(in: locale, ["name": entry.name]))
                .accessibilityIdentifier("gesture_\(sectionPrefix)_edit_\(entry.id.uuidString)")
            }

            Button {
                toggleGestureActive(entry)
            } label: {
                Image(systemName: entry.isActive ? "bolt.slash" : "bolt.fill")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .linkpointTouchTarget()
            .accessibilityLabel(
                (entry.isActive
                    ? L10n.Shell.Gestures.deactivateGestureA11y
                    : L10n.Shell.Gestures.activateGestureA11y).formatted(in: locale, ["name": entry.name])
            )
            .accessibilityIdentifier("gesture_\(sectionPrefix)_toggle_\(entry.id.uuidString)")
        }
    }

    private func toggleGestureActive(_ entry: GestureListEntry) {
        let nextActive = !entry.isActive
        commerceInventoryStore.setGestureActive(itemId: entry.id, active: nextActive) { error in
            if let error {
                statusIsError = true
                status = error.localizedDescription
            } else {
                var updated = commerceInventoryStore.activeGestureIds
                if nextActive {
                    updated.insert(entry.id)
                } else {
                    updated.remove(entry.id)
                }
                commerceInventoryStore.applyActiveGestureIds(updated)
                statusIsError = false
                status = nil
            }
        }
    }

    private func refreshGestures() {
        if let gesturesFolderId = commerceInventoryStore.inventorySnapshot.personalSystemFolderId(
            GestureEditorLogic.assetGestureType
        ), !commerceInventoryStore.inventorySnapshot.loaded.contains(gesturesFolderId) {
            commerceInventoryStore.fetchInventoryFolder(id: gesturesFolderId) { _ in
                gestureItems = commerceInventoryStore.gestureItems()
            }
        }
        gestureItems = commerceInventoryStore.gestureItems()
    }
}

// Linkpoint for iOS — Docked panel host views and object interaction sheet.
//
// Provides lazy-constructed host views for all 13 previously unwired
// `LpLayoutModel.registry` panels plus the shared `ObjectInteractionSheetView`
// that mounts `ObjectBuySheetView` and `ContentsActionsView`.
//
// iOS parameters honoured:
// - 44–48 pt minimum touch targets on every interactive control.
// - Dynamic Type honest via `.linkpointFont(...)` and theme surfaces.
// - Honest capability-gated states wherever `linkpoint_base` bridge verbs
//   are pending (no fake purchases, task-inventory mutations, parcel edits,
//   bone poses, or material writes).

import SwiftUI

// MARK: - Animation Override (`animation_override`)

/// Docked host for `ClientAoSettingsView`, reading the app-level
/// `ClientAoStore` and `ClientAoSessionAdapter` from the environment
/// so `DockedSessionHost.panelBuilders(session:)` stays static and lazy.
struct DockedClientAoPanelHost: View {
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter

    var body: some View {
        ClientAoSettingsView(store: clientAoStore, adapter: clientAoAdapter)
    }
}

// MARK: - Resident Profile (`profile`)

/// Docked host for `ResidentProfileSheet`. Shows the active
/// `socialChatStore.profileTarget` when set, otherwise the signed-in
/// resident's own profile.
struct DockedResidentProfilePanelHost: View {
    let session: ConnectedSession
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    private var resolvedTarget: ResidentProfileTarget? {
        if let active = socialChatStore.profileTarget {
            return active
        }
        if let selfId = lifecycleStore.selfId {
            return ResidentProfileTarget(
                id: selfId,
                name: lifecycleStore.signedInDisplayName ?? session.displayName,
                fetchedGroups: socialChatStore.groupMemberships.map(\.name),
                isOnlineOverride: true,
                distanceMeters: 0,
                isSelf: true,
                loadState: .loading
            )
        }
        if let parsed = UUID(uuidString: session.agentId) {
            return ResidentProfileTarget(
                id: parsed,
                name: session.displayName,
                fetchedGroups: socialChatStore.groupMemberships.map(\.name),
                isOnlineOverride: true,
                distanceMeters: 0,
                isSelf: true,
                loadState: .loading
            )
        }
        return nil
    }

    var body: some View {
        if let target = resolvedTarget {
            ResidentProfileSheet(target: target)
        } else {
            NavigationStack {
                List {
                    Section {
                        Text(LocalizedStringKey("docked.profile.empty_hint"))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } header: {
                        Text(LocalizedStringKey("docked.resident_profile"))
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                .linkpointFormSurface()
                .linkpointFont(.body)
                .navigationTitle("Profile")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

// MARK: - Notices (`notices`)

/// Docked host for `ViewerNoticeBannerView` and live group notices.
struct DockedNoticesPanelHost: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if lifecycleStore.viewerNotices.isEmpty {
                        Text(LocalizedStringKey("docked.notices.empty_alerts"))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ViewerNoticeBannerView()
                    }
                } header: {
                    Text(LocalizedStringKey("docked.viewer_notices"))
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    if socialChatStore.groupNotices.isEmpty {
                        Text(LocalizedStringKey("docked.group_notices.empty"))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(socialChatStore.groupNotices) { notice in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(notice.subject.isEmpty ? "Group Notice" : notice.subject)
                                    .linkpointFont(.subheadline)
                                    .fontWeight(.semibold)
                                Text("\(notice.groupName) · \(notice.fromName)")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                if !notice.body.isEmpty {
                                    Text(notice.body)
                                        .linkpointFont(.body)
                                }
                                if notice.hasAttachment {
                                    HStack(spacing: 8) {
                                        Button("Accept Attachment") {
                                            socialChatStore.answerGroupNoticeAttachment(notice: notice, accept: true)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .frame(minHeight: 44)
                                        Button("Decline") {
                                            socialChatStore.answerGroupNoticeAttachment(notice: notice, accept: false)
                                        }
                                        .buttonStyle(.bordered)
                                        .frame(minHeight: 44)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text(LocalizedStringKey("docked.group_notices"))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Notices")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Teleport (`teleport`)

/// Docked host for `TeleportProgressView` and quick teleport controls.
struct DockedTeleportPanelHost: View {
    let session: ConnectedSession
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @State private var statusMessage: String?

    var body: some View {
        if let activeTeleport = navigationCoordinator.teleportSession {
            TeleportProgressView(
                session: activeTeleport,
                isConnected: lifecycleStore.hasLiveSession,
                onRetry: {
                    navigationCoordinator.retryTeleport()
                },
                onCancel: {
                    navigationCoordinator.cancelTeleport()
                },
                onDismiss: {
                    navigationCoordinator.cancelTeleport()
                }
            )
        } else {
            NavigationStack {
                List {
                    Section {
                        LabeledContent("Current Region", value: teleportStore.minimapSnapshot?.regionName ?? session.regionName ?? "Unknown")
                        LabeledContent("Session", value: lifecycleStore.hasLiveSession ? "Connected" : "Disconnected")
                    } header: {
                        Text(LocalizedStringKey("docked.teleport_status"))
                            .accessibilityAddTraits(.isHeader)
                    }

                    Section {
                        Button("Teleport Home") {
                            navigationCoordinator.teleportHome()
                            statusMessage = lifecycleStore.hasLiveSession
                                ? "Teleporting to your Home location…"
                                : "Teleport Home requires an active grid session."
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .disabled(!lifecycleStore.hasLiveSession)

                        HStack(spacing: 12) {
                            Button("Back") {
                                navigationCoordinator.teleportBack()
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .disabled(!navigationCoordinator.canGoBack || !lifecycleStore.hasLiveSession)

                            Button("Forward") {
                                navigationCoordinator.teleportForward()
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .disabled(!navigationCoordinator.canGoForward || !lifecycleStore.hasLiveSession)
                        }
                    } header: {
                        Text(LocalizedStringKey("docked.quick_actions"))
                            .accessibilityAddTraits(.isHeader)
                    } footer: {
                        Text(LocalizedStringKey("docked.teleport.idle_hint"))
                            .linkpointFont(.footnote)
                    }

                    if let statusMessage {
                        Section {
                            Text(statusMessage)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                                .linkpointPoliteStatus(statusMessage)
                        }
                    }
                }
                .linkpointFormSurface()
                .linkpointFont(.body)
                .navigationTitle("Teleport")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

// MARK: - Objects (`objects`) & Shared Object Interaction Sheet

/// Shared object interaction sheet mounting `ObjectBuySheetView` and
/// `ContentsActionsView`, reachable from the `objects` docked panel,
/// `MoreScreen.objects` / `MoreScreen.areaSearch`, and `TextModeView`.
struct ObjectInteractionSheetView: View {
    let object: TextModeObject
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.dismiss) private var dismiss

    @State private var metadata: WorldObjectMetadata?
    @State private var taskItems: [ShoppingTaskItem]?
    @State private var copyBusy = false
    @State private var showingBuySheet = false
    @State private var paymentTarget: PaymentTarget?
    @State private var saleMetadata: ObjectSaleMetadata?
    @State private var loadingMetadata = false
    @State private var contentsStatusMessage: String?
    @State private var actionFeedback: String?
    @State private var pendingRemoveItem: ShoppingTaskItem?
    @State private var showingDeleteConfirm = false

    private var effectiveMetadata: WorldObjectMetadata {
        metadata
            ?? commerceInventoryStore.objectPropertiesByLocalId[object.localId]
            ?? object.worldMetadata
    }

    private var objectUUID: UUID? {
        guard let fullId = object.fullId else { return nil }
        return UUID(uuidString: fullId)
    }

    private var objectTitle: String {
        let resolved = saleMetadata?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return resolved.isEmpty ? effectiveMetadata.displayName : resolved
    }

    private var capabilities: LinkpointBaseCapabilities {
        commerceInventoryStore.baseCapabilities
    }

    private var resolvedSaleType: Int {
        if let saleMetadata {
            return saleMetadata.saleType
        }
        return effectiveMetadata.isForSale ? effectiveMetadata.saleType : 0
    }

    private var resolvedSaleTypeLabel: String {
        ObjectBuySheetLogic.saleTypeLabel(for: resolvedSaleType)
    }

    private var resolvedSalePrice: Int {
        if let saleMetadata {
            return saleMetadata.salePrice
        }
        return effectiveMetadata.salePrice
    }

    private var resolvedIsForSale: Bool {
        ObjectBuySheetLogic.isForSale(saleType: resolvedSaleType)
    }

    private var resolvedDescriptionText: String {
        let liveDescription = saleMetadata?.description.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return liveDescription.isEmpty ? effectiveMetadata.descriptionText : liveDescription
    }

    private var resolvedOwnerLabel: String? {
        if let objectUUID {
            let target = PaymentTarget.objectTarget(
                id: objectUUID,
                name: objectTitle,
                localId: object.localId,
                knownOwnerId: saleMetadata?.ownerId ?? effectiveMetadata.ownerId,
                objectOwnerId: saleMetadata?.groupId
            )
            if let resolved = commerceInventoryStore.paymentOwnerName(for: target), !resolved.isEmpty {
                return resolved
            }
        }
        return effectiveMetadata.ownerName
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Name", value: objectTitle)
                    LabeledContent("Local ID", value: "\(object.localId)")
                    if let fullId = object.fullId, !fullId.isEmpty {
                        LabeledContent("Object UUID", value: fullId)
                    }
                    LabeledContent("Kind", value: object.isAvatar ? "Avatar" : (object.isAnimeshRoot ? "Animesh" : "In-World Object"))
                    if !resolvedDescriptionText.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Description")
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            Text(resolvedDescriptionText)
                                .linkpointFont(.body)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 4)
                    }
                    if let creator = effectiveMetadata.creatorName, !creator.isEmpty {
                        LabeledContent("Creator", value: creator)
                    }
                    if let ownerLabel = resolvedOwnerLabel, !ownerLabel.isEmpty {
                        LabeledContent("Owner", value: ownerLabel)
                    }
                    if let saleMetadata {
                        LabeledContent(
                            "Sale",
                            value: saleMetadata.isForSale
                                ? "\(saleMetadata.saleTypeLabel) · \(ObjectBuySheetLogic.priceFormatted(price: ObjectBuySheetLogic.clampedPrice(saleMetadata.salePrice)))"
                                : saleMetadata.saleTypeLabel
                        )
                    } else if effectiveMetadata.isForSale {
                        LabeledContent(
                            "For Sale",
                            value: "\(effectiveMetadata.saleTypeLabel) · \(ObjectBuySheetLogic.priceFormatted(price: effectiveMetadata.salePrice))"
                        )
                    } else if loadingMetadata {
                        LabeledContent("Sale", value: "Loading…")
                    }
                    LabeledContent("Your Balance", value: ObjectBuySheetLogic.balanceFormatted(balance: commerceInventoryStore.lindenBalance))
                } header: {
                    Text(LocalizedStringKey("docked.object_details"))
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    if !object.isAvatar {
                        HStack(spacing: 10) {
                            Button("Touch") {
                                commerceInventoryStore.touchObject(localId: object.localId)
                                actionFeedback = "Touched \(objectTitle)."
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity, minHeight: 48)

                            Button("Grab") {
                                commerceInventoryStore.grabObject(localId: object.localId)
                                actionFeedback = "Grabbed \(objectTitle)."
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }

                        Button(resolvedIsForSale
                            ? "Buy \(ObjectBuySheetLogic.priceFormatted(price: ObjectBuySheetLogic.clampedPrice(resolvedSalePrice)))…"
                            : "Purchase Preview…") {
                                showingBuySheet = true
                            }
                            .buttonStyle(.borderedProminent)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .accessibilityIdentifier("object_interaction_buy_preview")
                    }

                    if let uuid = objectUUID {
                        Button("Pay L$…") {
                            if object.isAvatar {
                                paymentTarget = .resident(id: uuid, name: objectTitle)
                            } else {
                                paymentTarget = PaymentTarget.objectTarget(
                                    id: uuid,
                                    name: objectTitle,
                                    localId: object.localId,
                                    knownOwnerId: saleMetadata?.ownerId ?? effectiveMetadata.ownerId,
                                    objectOwnerId: saleMetadata?.groupId
                                )
                            }
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        HStack(spacing: 10) {
                            Button("Derender (Session)") {
                                let entry = AssetBlacklistEntry(
                                    id: uuid,
                                    name: objectTitle,
                                    type: object.isAvatar ? .avatar : .object,
                                    regionName: teleportStore.minimapSnapshot?.regionName ?? "",
                                    timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
                                )
                                let added = socialChatStore.addAssetBlacklistEntry(entry, permanent: false)
                                actionFeedback = added
                                    ? "Temporarily derendered \(objectTitle) for this session."
                                    : "Could not derender \(objectTitle)."
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity, minHeight: 44)

                            Button("Blacklist Permanently") {
                                let entry = AssetBlacklistEntry(
                                    id: uuid,
                                    name: objectTitle,
                                    type: object.isAvatar ? .avatar : .object,
                                    regionName: teleportStore.minimapSnapshot?.regionName ?? "",
                                    timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
                                )
                                let added = socialChatStore.addAssetBlacklistEntry(entry, permanent: true)
                                actionFeedback = added
                                    ? "Added \(objectTitle) to permanent Asset Blacklist."
                                    : "Could not blacklist \(objectTitle)."
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    } else if object.isAvatar {
                        Text(LocalizedStringKey("world.pick.pay_available_after_uuid"))
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if !object.isAvatar && capabilities.deleteObject {
                        Button(role: .destructive) {
                            showingDeleteConfirm = true
                        } label: {
                            Label("Delete Object", systemImage: "trash")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("object_interaction_delete_button")
                    }
                } header: {
                    Text(LocalizedStringKey("common.actions"))
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    if object.isAvatar {
                        Text(LocalizedStringKey("world.pick.avatar_footer"))
                            .linkpointFont(.footnote)
                    } else {
                        Text(LocalizedStringKey("world.pick.object_footer"))
                            .linkpointFont(.footnote)
                    }
                }

                Section {
                    ContentsActionsView(
                        items: taskItems ?? [],
                        copyBusy: copyBusy,
                        statusMessage: contentsStatusMessage,
                        onCopyToInventory: {
                            handleCopyAllToInventory()
                        },
                        onCopyAndWear: {
                            handleCopyAndWear()
                        },
                        onCopyItem: { item in
                            handleCopySingleItem(item)
                        },
                        onRemoveItem: { item in
                            pendingRemoveItem = item
                        }
                    )
                } header: {
                    Text(LocalizedStringKey("docked.contents"))
                        .accessibilityAddTraits(.isHeader)
                }

                if let actionFeedback {
                    Section {
                        Text(actionFeedback)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(actionFeedback)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(objectTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .frame(minHeight: 44)
                }
            }
            .task(id: object.localId) {
                await refreshObjectMetadata()
                if capabilities.objectProperties {
                    metadata = await commerceInventoryStore.inspectObject(localId: object.localId)
                }
                if capabilities.taskInventory {
                    taskItems = await commerceInventoryStore.loadTaskInventory(localId: object.localId) ?? []
                    contentsStatusMessage = nil
                } else {
                    await refreshTaskContents()
                }
            }
            .alert(
                "Remove Task Inventory Item?",
                isPresented: Binding(
                    get: { pendingRemoveItem != nil },
                    set: { if !$0 { pendingRemoveItem = nil } }
                ),
                presenting: pendingRemoveItem
            ) { item in
                Button("Remove", role: .destructive) {
                    handleRemoveItem(item)
                    pendingRemoveItem = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingRemoveItem = nil
                }
            } message: { item in
                Text("Permanently remove \"\(item.name)\" from \(objectTitle)?")
            }
            .alert("Delete In-World Object?", isPresented: $showingDeleteConfirm) {
                Button("Delete", role: .destructive) {
                    Task {
                        let deleted = await commerceInventoryStore.deleteObject(localId: object.localId)
                        if deleted {
                            actionFeedback = "Deleted \(objectTitle)."
                            dismiss()
                        } else {
                            actionFeedback = "Could not delete \(objectTitle)."
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Delete \"\(objectTitle)\" from the region? This cannot be undone.")
            }
            .sheet(isPresented: $showingBuySheet) {
                ObjectBuySheetView(
                    objectName: objectTitle,
                    saleType: resolvedSaleType,
                    saleTypeLabel: resolvedSaleTypeLabel,
                    salePrice: resolvedSalePrice,
                    balance: commerceInventoryStore.lindenBalance,
                    contents: taskItems,
                    onAppearRequest: {
                        commerceInventoryStore.refreshLindenBalance()
                        Task {
                            await refreshObjectMetadata()
                            if capabilities.taskInventory {
                                taskItems = await commerceInventoryStore.loadTaskInventory(localId: object.localId) ?? []
                            } else {
                                await refreshTaskContents()
                            }
                        }
                    },
                    onConfirmBuy: {
                        if let objectUUID {
                            return await commerceInventoryStore.buyObject(
                                objectId: objectUUID,
                                localId: object.localId,
                                saleType: resolvedSaleType,
                                salePrice: resolvedSalePrice,
                                objectName: objectTitle
                            )
                        }
                        return await commerceInventoryStore.buyObject(
                            localId: object.localId,
                            saleType: resolvedSaleType,
                            salePrice: resolvedSalePrice
                        )
                    },
                    onPurchased: { message in
                        actionFeedback = message
                    },
                    onDismiss: {
                        showingBuySheet = false
                    }
                )
            }
            .sheet(item: $paymentTarget) { target in
                LindenPaymentView(target: target, onDismiss: { paymentTarget = nil })
            }
        }
    }

    @MainActor
    private func refreshObjectMetadata() async {
        commerceInventoryStore.refreshLindenBalance()
        guard !object.isAvatar, let objectUUID else { return }
        loadingMetadata = true
        defer { loadingMetadata = false }
        if let fetched = await commerceInventoryStore.requestObjectProperties(objectId: objectUUID) {
            saleMetadata = fetched
        }
    }

    @MainActor
    private func refreshTaskContents() async {
        guard let objectUUID else {
            taskItems = []
            contentsStatusMessage = "Viewing and editing object contents is not available in this build yet."
            return
        }
        if let items = await commerceInventoryStore.requestTaskInventory(objectId: objectUUID) {
            taskItems = items
            contentsStatusMessage = items.isEmpty ? "No contained items reported for this object." : nil
        } else {
            taskItems = []
            contentsStatusMessage = "Viewing and editing object contents is not available in this build yet."
        }
    }

    private func handleCopyAllToInventory() {
        guard capabilities.taskInventory else {
            contentsStatusMessage = "Copying object contents to Inventory is not available in this build yet."
            return
        }
        guard let rootId = commerceInventoryStore.inventorySnapshot.rootId else {
            contentsStatusMessage = "Inventory root folder is not loaded yet."
            return
        }
        let ids = (taskItems ?? []).map(\.itemId)
        guard !ids.isEmpty else {
            contentsStatusMessage = "No task inventory items to copy."
            return
        }
        copyBusy = true
        Task {
            let ok = await commerceInventoryStore.copyTaskInventory(
                localId: object.localId,
                destinationFolderId: rootId,
                itemIds: ids
            )
            copyBusy = false
            contentsStatusMessage = ok
                ? "Copied \(ids.count) \(ids.count == 1 ? "item" : "items") to Inventory."
                : "Could not copy contents from \(objectTitle)."
        }
    }

    private func handleCopyAndWear() {
        guard capabilities.taskInventory else {
            contentsStatusMessage = "Copy & Wear is not available in this build yet."
            return
        }
        let ids = (taskItems ?? []).map(\.itemId)
        guard !ids.isEmpty else {
            contentsStatusMessage = "No task inventory items to copy and wear."
            return
        }
        copyBusy = true
        Task {
            let ok = await commerceInventoryStore.copyAndWearTaskInventory(
                localId: object.localId,
                objectName: objectTitle,
                itemIds: ids
            )
            copyBusy = false
            contentsStatusMessage = ok
                ? "Copied and wore items from \(objectTitle)."
                : "Could not copy and wear items from \(objectTitle)."
        }
    }

    private func handleCopySingleItem(_ item: ShoppingTaskItem) {
        guard capabilities.taskInventory else {
            contentsStatusMessage = "Copying \(item.name) to Inventory is not available in this build yet."
            return
        }
        guard let rootId = commerceInventoryStore.inventorySnapshot.rootId else {
            contentsStatusMessage = "Inventory root folder is not loaded yet."
            return
        }
        copyBusy = true
        Task {
            let ok = await commerceInventoryStore.copyTaskInventory(
                localId: object.localId,
                destinationFolderId: rootId,
                itemIds: [item.itemId]
            )
            copyBusy = false
            contentsStatusMessage = ok
                ? "Copied \"\(item.name)\" to Inventory."
                : "Could not copy \"\(item.name)\"."
        }
    }

    private func handleRemoveItem(_ item: ShoppingTaskItem) {
        guard capabilities.taskInventory else {
            contentsStatusMessage = "Removing \(item.name) from object contents is not available in this build yet."
            return
        }
        copyBusy = true
        Task {
            let removed = await commerceInventoryStore.removeTaskInventoryItem(
                localId: object.localId,
                itemId: item.itemId
            )
            copyBusy = false
            if removed {
                taskItems?.removeAll { $0.itemId == item.itemId }
                contentsStatusMessage = "Removed \"\(item.name)\" from \(objectTitle)."
            } else {
                contentsStatusMessage = "Could not remove \"\(item.name)\"."
            }
        }
    }
}

/// Shared host for the `objects` docked panel and `MoreScreen.objects`:
/// lists live nearby objects from `CommerceInventoryStore` with resolved
/// names/sale metadata and launches `ObjectInteractionSheetView`.
struct DockedObjectsPanelHost: View {
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    var showsDoneButton: Bool = false
    @State private var objects: [TextModeObject] = []
    @State private var inspectedObject: TextModeObject?
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if objects.isEmpty {
                        Text(LocalizedStringKey("docked.objects.empty"))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(objects) { object in
                            let cached = commerceInventoryStore.objectPropertiesByLocalId[object.localId]
                            let displayName = cached?.displayName ?? object.displayName
                            let salePrice = cached?.salePrice ?? object.salePrice
                            let isForSale = (cached?.isForSale ?? (object.saleType > 0))
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(displayName)
                                            .linkpointFont(.body)
                                            .fontWeight(.semibold)
                                        if let owner = cached?.ownerName ?? object.ownerName, !owner.isEmpty {
                                            Text("Owner: \(owner)")
                                                .linkpointFont(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    if isForSale {
                                        Text(ObjectBuySheetLogic.priceFormatted(price: salePrice))
                                            .linkpointFont(.caption)
                                            .foregroundStyle(Color.accentColor)
                                    } else if object.isAvatar {
                                        Text(LocalizedStringKey("docked.avatar"))
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                    } else if object.isAnimeshRoot {
                                        Text(LocalizedStringKey("docked.animesh"))
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                HStack(spacing: 8) {
                                    Button("Touch") {
                                        commerceInventoryStore.touchObject(localId: object.localId)
                                        statusMessage = "Touched \(displayName)."
                                    }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 44)

                                    Button("Inspect & Buy") {
                                        inspectedObject = object
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .frame(minHeight: 44)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text(LocalizedStringKey("objects.nearby_objects"))
                        .accessibilityAddTraits(.isHeader)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(statusMessage)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Objects")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDoneButton {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                            .frame(minHeight: 44)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh") {
                        objects = commerceInventoryStore.nearbyObjects()
                        commerceInventoryStore.refreshLindenBalance()
                    }
                    .frame(minHeight: 44)
                }
            }
            .onAppear {
                objects = commerceInventoryStore.nearbyObjects()
            }
            .sheet(item: $inspectedObject) { object in
                ObjectInteractionSheetView(object: object)
            }
        }
        .accessibilityIdentifier("objects_panel_view")
    }
}

// MARK: - Area Search (`area_search`)

/// Shared host for `area_search` docked panel and `MoreScreen.areaSearch`:
/// filters live nearby objects by name, creator, owner, local ID, UUID, or kind,
/// and opens `ObjectInteractionSheetView`.
struct DockedAreaSearchPanelHost: View {
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    var showsDoneButton: Bool = false
    @State private var queryText = ""
    @State private var kindFilter: AreaSearchKindFilter = .all
    @State private var forSaleOnly = false
    @State private var objects: [TextModeObject] = []
    @State private var inspectedObject: TextModeObject?
    var onClose: (() -> Void)?

    private var filteredObjects: [TextModeObject] {
        objects.filter { obj in
            let meta = commerceInventoryStore.objectPropertiesByLocalId[obj.localId] ?? obj.worldMetadata
            return AreaSearchFilter.matches(
                query: queryText,
                kind: kindFilter,
                forSaleOnly: forSaleOnly,
                localId: obj.localId,
                fullId: obj.fullId,
                isAvatar: obj.isAvatar,
                isAnimeshRoot: obj.isAnimeshRoot,
                metadata: meta
            )
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    AccessibleLabeledTextField(
                        "Search",
                        text: $queryText,
                        prompt: "Search name, creator, owner, ID, or UUID",
                        accessibilityIdentifier: "area_search_query_field"
                    )
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)

                    Picker("Category", selection: $kindFilter) {
                        ForEach(AreaSearchKindFilter.allCases, id: \.self) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)

                    AccessibleSwitchRow(
                        title: "For Sale Only",
                        isOn: $forSaleOnly,
                        accessibilityIdentifier: "area_search_for_sale_toggle"
                    )
                } header: {
                    Text(LocalizedStringKey("docked.area_filter"))
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text(commerceInventoryStore.baseCapabilities.objectProperties
                        ? "Searches live object names, descriptions, creators, owners, and sale status across the region."
                        : AppLocalization.string("docked.area_filter_note", locale: locale))
                        .linkpointFont(.footnote)
                }

                Section {
                    if filteredObjects.isEmpty {
                        Text(objects.isEmpty ? "No nearby objects loaded yet." : "No matching objects.")
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredObjects) { object in
                            let cached = commerceInventoryStore.objectPropertiesByLocalId[object.localId]
                            let displayName = cached?.displayName ?? object.displayName
                            let ownerName = cached?.ownerName ?? object.ownerName
                            let isForSale = cached?.isForSale ?? (object.saleType > 0)
                            let salePrice = cached?.salePrice ?? object.salePrice
                            Button {
                                inspectedObject = object
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(displayName)
                                            .linkpointFont(.body)
                                        if let ownerName, !ownerName.isEmpty {
                                            Text("Owner: \(ownerName)")
                                                .linkpointFont(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        } else if let fullId = object.fullId, !fullId.isEmpty {
                                            Text(fullId)
                                                .linkpointFont(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if isForSale {
                                        Text(ObjectBuySheetLogic.priceFormatted(price: salePrice))
                                            .linkpointFont(.caption)
                                            .foregroundStyle(Color.accentColor)
                                    } else {
                                        Text(object.isAvatar ? "Avatar" : (object.isAnimeshRoot ? "Animesh" : "Object"))
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(minHeight: 44)
                            }
                        }
                    }
                } header: {
                    Text(AppLocalization.string("docked.area_search.matches_count", locale: locale, placeholders: ["count": "\(filteredObjects.count)"]))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Area Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onClose {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") {
                            onClose()
                        }
                        .frame(minHeight: 48)
                    }
                } else if showsDoneButton {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                            .frame(minHeight: 44)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh") {
                        objects = commerceInventoryStore.nearbyObjects()
                    }
                    .frame(minHeight: 44)
                }
            }
            .onAppear {
                objects = commerceInventoryStore.nearbyObjects()
            }
            .sheet(item: $inspectedObject) { object in
                ObjectInteractionSheetView(object: object)
            }
        }
        .accessibilityIdentifier("area_search_panel_view")
    }
}

// MARK: - Parcel (`parcel`)

/// Docked host for `parcel`: binds live region/voice context and shows
/// `ParcelAdminGatingPolicy` read-only capability status.
struct DockedParcelPanelHost: View {
    let session: ConnectedSession
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Region", value: teleportStore.minimapSnapshot?.regionName ?? session.regionName ?? "Unknown")
                    LabeledContent("Session", value: lifecycleStore.hasLiveSession ? "Connected" : "Disconnected")
                    LabeledContent("Voice Channel", value: voiceStore.voiceChannelLabel)
                    LabeledContent("Voice Moderator", value: voiceStore.isVoiceModerator ? "Yes" : "No")
                } header: {
                    Text(LocalizedStringKey("docked.current_parcel_context"))
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Text(LocalizedStringKey("docked.parcel_read_only_note"))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(LocalizedStringKey("docked.parcel_admin"))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Parcel")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Poser (`poser`)

/// Docked host for `poser`: displays live animation-stop and
/// `PoseRiggedUnifyPolicy` status with honest capability gating.
struct DockedPoserPanelHost: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @State private var statusMessage: String?
    var onClose: (() -> Void)?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Skinning Distance", value: "\(Int(PoseRiggedUnifyPolicy.avatarSkinDistance)) m")
                    LabeledContent("Override Scope", value: "Self avatar only")
                } header: {
                    Text(LocalizedStringKey("docked.pose_pipeline"))
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Button("Stop All Animations") {
                        commerceInventoryStore.stopAllAnimations()
                        statusMessage = "Requested stop for all active avatar animations."
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                } header: {
                    Text(LocalizedStringKey("docked.live_controls"))
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text(LocalizedStringKey("docked.pose_pipeline_note"))
                        .linkpointFont(.footnote)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(statusMessage)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Poser")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onClose {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") {
                            onClose()
                        }
                        .frame(minHeight: 48)
                    }
                }
            }
        }
    }
}

// MARK: - Photo Tools (`photo_tools`)

/// Docked host for `photo_tools`: binds live camera and rendering settings
/// and launches the viewport's native EEP Environment Studio and Snapshot Preview.
struct DockedPhotoToolsPanelHost: View {
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        dismiss()
                        renderingSettingsStore.requestOpenEepEnvironmentStudio()
                    } label: {
                        Label("Open EEP Environment Studio", systemImage: "sun.horizon")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!renderingSettingsStore.viewportPhotoToolsAvailable)
                    .accessibilityIdentifier("photo_tools_open_eep_studio_button")

                    Button {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(150))
                            renderingSettingsStore.requestCaptureViewportSnapshot()
                        }
                    } label: {
                        Label("Capture Snapshot", systemImage: "camera")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(!renderingSettingsStore.viewportPhotoToolsAvailable)
                    .accessibilityIdentifier("photo_tools_capture_snapshot_button")
                } header: {
                    Text("Environment & Snapshot Tools")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Depth-of-field sliders and grid-level EEP environment writes are pending in this build.")
                        .linkpointFont(.footnote)
                }

                Section {
                    LabeledContent("Render Backend", value: renderingSettingsStore.renderBackend.label)
                    LabeledContent("Custom Camera Presets", value: "\(cameraDirectorStore.cameraPresetSettings.customs.count)")
                    LabeledContent("Active Preset", value: cameraDirectorStore.cameraPresetSettings.activeName)
                    LabeledContent("Director Tracks", value: "\(cameraDirectorStore.directorTrackNames.count)")
                } header: {
                    Text(LocalizedStringKey("docked.capture_lighting_context"))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Photo Tools")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Material Editor (`material_editor`)

/// Docked host for `material_editor`: binds live rendering backend and
/// `MaterialBundlePolicy` catalog with an honest capability-gated notice.
struct DockedMaterialEditorPanelHost: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Render Backend", value: renderingSettingsStore.renderBackend.label)
                    LabeledContent("Filament Pin", value: MaterialBundlePolicy.filamentVersion)
                    LabeledContent("Compiled Metal Materials", value: "\(MaterialBundlePolicy.catalog.count)")
                } header: {
                    Text(LocalizedStringKey("docked.material_pipeline"))
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Text(LocalizedStringKey("docked.material_pipeline_note"))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(LocalizedStringKey("docked.editor_availability"))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Material Editor")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Grid Console (`grid_console`)

/// Docked host for `grid_console`: binds live session/capabilities telemetry
/// and dispatches console commands via `SocialChatStore.runConsoleCommand`.
struct DockedGridConsolePanelHost: View {
    let session: ConnectedSession
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    @State private var commandLine = ""
    @State private var outputLines: [String] = []
    @State private var running = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Region", value: session.regionName ?? "Unknown")
                    LabeledContent("Agent", value: session.displayName)
                    LabeledContent("Capabilities", value: "\(commerceInventoryStore.capabilities.count)")
                    LabeledContent("Connection", value: lifecycleStore.hasLiveSession ? "Connected" : "Disconnected")
                } header: {
                    Text(LocalizedStringKey("docked.session_telemetry"))
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    HStack(spacing: 8) {
                        TextField("Enter console command", text: $commandLine)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .submitLabel(.send)
                            .onSubmit { runCommand() }
                            .frame(minHeight: 44)

                        Button("Run") {
                            runCommand()
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minWidth: 48, minHeight: 44)
                        .disabled(running || commandLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text(LocalizedStringKey("docked.console_input"))
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    if outputLines.isEmpty {
                        Text(LocalizedStringKey("docked.console.empty_hint"))
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(outputLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .linkpointMonospacedFont(.footnote)
                        }
                    }
                } header: {
                    Text(LocalizedStringKey("shell.macro.output"))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Grid Console")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func runCommand() {
        let trimmed = commandLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !running else { return }
        running = true
        outputLines.append("> \(trimmed)")
        commandLine = ""
        socialChatStore.runConsoleCommand(line: trimmed) { summary in
            running = false
            if !summary.outcomeText.isEmpty {
                outputLines.append(summary.outcomeText)
            }
            outputLines.append(contentsOf: summary.logLines)
            if let error = summary.errorText, !error.isEmpty {
                outputLines.append("Error: \(error)")
            }
        }
    }
}

// MARK: - Split Cockpit Header & Tab Chrome (Mirror Cycle 548, G-548-1)

/// Reusable docked split-cockpit tab strip and body-padding helper powered by
/// `SplitCockpitHeaderPolicy` (10-pane routing, unread badges, 48 pt targets,
/// and VOICE/OBJECTS 10 pt body padding).
struct DockedSplitCockpitTabBarView: View {
    @Binding var selectedPane: SplitCockpitHeaderPolicy.Pane
    var chatUnread: Int = 0
    var peopleUnread: Int = 0
    var voiceInputs: SplitCockpitHeaderPolicy.VoiceInputs?
    var onOpenVoiceControls: (() -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SplitCockpitHeaderPolicy.Pane.allCases, id: \.self) { pane in
                    let isSelected = pane == selectedPane
                    let badge = SplitCockpitHeaderPolicy.badgePlan(
                        for: pane,
                        chatUnread: chatUnread,
                        peopleUnread: peopleUnread,
                        isSelected: isSelected
                    )
                    Button {
                        selectedPane = pane
                    } label: {
                        HStack(spacing: 6) {
                            Text(pane.label)
                                .linkpointFont(.subheadline)
                                .fontWeight(isSelected ? .semibold : .regular)
                            if SplitCockpitHeaderPolicy.chipHasTrailingBadge(badge),
                               let badgeLabel = badge.label {
                                Text(badgeLabel)
                                    .linkpointFont(.caption2)
                                    .padding(.horizontal, CGFloat(badge.horizontalPadding))
                                    .padding(.vertical, CGFloat(badge.verticalPadding))
                                    .frame(minWidth: CGFloat(badge.minSize), minHeight: CGFloat(badge.minSize))
                                    .background(.tint.opacity(badge.usesSelectedColors ? 0.25 : 0.15), in: Capsule())
                                    .accessibilityIdentifier(badge.identifier)
                                    .accessibilityHidden(badge.pillHiddenFromAccessibility)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(pane.tabIdentifier)
                    .accessibilityValue(badge.accessibilityValue ?? "")
                }

                if let voiceInputs, let onOpenVoiceControls {
                    Button(action: onOpenVoiceControls) {
                        Text(SplitCockpitHeaderPolicy.voiceLabel(voiceInputs))
                            .linkpointFont(.subheadline)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("split_cockpit_header_voice")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    static func contentPadding(for pane: SplitCockpitHeaderPolicy.Pane) -> CGFloat {
        CGFloat(SplitCockpitHeaderPolicy.bodyPadding(for: pane))
    }

    static func destination(for pane: SplitCockpitHeaderPolicy.Pane) -> SplitCockpitHeaderPolicy.Destination {
        SplitCockpitHeaderPolicy.destination(for: pane)
    }
}

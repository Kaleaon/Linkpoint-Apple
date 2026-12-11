// CommerceInventoryStore.swift — @MainActor @Observable domain store for
// L$ balance & payments, inventory snapshot & favourites, notecards,
// unpack progress, gestures/animations/landmarks, and asset uploads.

import Foundation
import Observation

@MainActor
@Observable
final class CommerceInventoryStore {
    // MARK: - L$ Payments State (mirror cycle 77)

    private(set) var lindenBalance: Int?
    private(set) var paymentNotices: [PaymentNotice] = []
    private(set) var paymentTarget: PaymentTarget?
    private(set) var selfId: UUID?

    // MARK: - Inventory State (mirror cycle 83 & 140)

    private(set) var inventorySnapshot = InventorySnapshot()
    private(set) var inventoryFavouriteIds: Set<UUID> = []
    var unpackProgress: UnpackProgressState = .idle

    // MARK: - Capabilities (Fed Reactively from session.capabilities StateFlow)

    private(set) var capabilities: [String: String] = [:]

    /// True when connected and the region advertises `NewFileAgentInventory`.
    var hasUploadCapability: Bool {
        guard hasActiveSession else { return false }
        guard let url = capabilities["NewFileAgentInventory"], !url.isEmpty else { return false }
        return true
    }

    /// The `ViewerAsset` capability URL from the reactive `capabilities` StateFlow.
    var viewerAssetCapUrl: String? {
        guard let url = capabilities["ViewerAsset"], !url.isEmpty else { return nil }
        return url
    }

    @ObservationIgnored private var hasActiveSession: Bool = false
    @ObservationIgnored private var inventoryFavouritesAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var objectOwnerIds: [UUID: UUID] = [:]
    @ObservationIgnored private var groupOwnedObjects: [UUID: UUID] = [:]
    @ObservationIgnored private var groupNames: [UUID: String] = [:]
    @ObservationIgnored private var requestedGroupNameIds: Set<UUID> = []

    // Session action callbacks (wired by SessionBridge)
    @ObservationIgnored var onRequestBalanceRefresh: (() -> Void)?
    @ObservationIgnored var onPayResident: ((UUID, Int, String) -> Void)?
    @ObservationIgnored var onPayObject: ((UUID, Int, String) -> Void)?
    @ObservationIgnored var onFetchInventoryFolder: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onCreateInventoryFolder: ((UUID, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRenameInventoryFolder: ((UUID, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRenameInventoryItem: ((UUID, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onMoveInventoryFolder: ((UUID, UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onMoveInventoryItem: ((UUID, UUID, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onTrashInventoryFolder: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onTrashInventoryItem: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRemoveInventoryFolder: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRemoveInventoryItem: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onFetchNotecardText: ((UUID, String, @escaping (String?, Error?) -> Void) -> Void)?
    @ObservationIgnored var onPlayGesture: ((String) -> Bool)?
    @ObservationIgnored var onPlayGestureAsset: ((String) -> Bool)?
    @ObservationIgnored var onStartAnimation: ((String) -> Void)?
    @ObservationIgnored var onStopAnimation: ((String) -> Void)?
    @ObservationIgnored var onStopAllAnimations: (() -> Void)?
    @ObservationIgnored var onCreateLandmark: ((String, String) -> Bool)?
    @ObservationIgnored var onNearbyObjects: (() -> [TextModeObject])?
    @ObservationIgnored var onTouchObject: ((Int64) -> Void)?
    @ObservationIgnored var onTouchObjectFace: ((Int64, Int, (Float, Float), (Float, Float)) -> Void)?
    @ObservationIgnored var onGrabObject: ((Int64) -> Void)?
    @ObservationIgnored var onMoveGrabbedObject: ((Int64, [Float], [Float], Int64) -> Bool)?
    @ObservationIgnored var onReleaseGrab: ((Int64) -> Void)?
    @ObservationIgnored var onSitOnGround: (() -> Void)?
    @ObservationIgnored var onStandUp: (() -> Void)?
    @ObservationIgnored var onQueueTeleportPrompt: ((SlurlDestination) -> Void)?
    @ObservationIgnored var onTeleportToLandmark: ((String, String) -> Bool)?
    @ObservationIgnored var onTeleportHome: (() -> Bool)?

    // MARK: - Session Binding

    func bindSession(gridKey: String, name: String, agentId: UUID?) {
        hasActiveSession = true
        selfId = agentId
        inventoryFavouritesAccount = (gridKey: gridKey, name: name)
        inventoryFavouriteIds = InventoryFavouritesStore.load(gridKey: gridKey, name: name)
    }

    // MARK: - Reactive StateFlow Intake

    func applyLindenBalance(_ balance: Int?) {
        lindenBalance = balance
    }

    func applyInventorySnapshot(_ snapshot: InventorySnapshot) {
        inventorySnapshot = snapshot
    }

    func applyCapabilities(_ caps: [String: String]) {
        capabilities = caps
    }

    // MARK: - L$ Payments

    func clearPaymentState() {
        lindenBalance = nil
        paymentNotices = []
        paymentTarget = nil
        objectOwnerIds = [:]
        groupOwnedObjects = [:]
        groupNames = [:]
        requestedGroupNameIds = []
    }

    func openPaymentModal(_ target: PaymentTarget) {
        paymentTarget = target
    }

    func dismissPaymentModal() {
        paymentTarget = nil
    }

    /// Triggers the core balance request; the updated balance arrives
    /// reactively via `session.balance` (`StateFlow`).
    func refreshLindenBalance() {
        guard hasActiveSession else { return }
        onRequestBalanceRefresh?()
    }

    func requestObjectPayPrice(objectId: UUID, ownerId: UUID?) -> PaymentPayPriceOutcome {
        if let ownerId {
            objectOwnerIds[objectId] = ownerId
        }
        return .unavailable
    }

    func paymentOwnerName(for target: PaymentTarget) -> String? {
        switch target {
        case .resident(_, let name):
            return name
        case .object(let objectId, _, let ownerId):
            if let groupId = groupOwnedObjects[objectId] {
                return groupNames[groupId]
            }
            if let resolvedOwner = ownerId ?? objectOwnerIds[objectId] {
                return groupNames[resolvedOwner]
            }
            return nil
        }
    }

    @discardableResult
    func noteGroupOwnedObject(objectId: UUID, groupId: UUID) -> [UUID] {
        groupOwnedObjects[objectId] = groupId
        return requestGroupNamesIfNeeded([groupId])
    }

    func noteObjectOwner(objectId: UUID, ownerId: UUID) {
        objectOwnerIds[objectId] = ownerId
    }

    @discardableResult
    func requestGroupNamesIfNeeded(_ wanted: [UUID]) -> [UUID] {
        let missing = wanted.filter { groupNames[$0] == nil && !requestedGroupNameIds.contains($0) }
        for id in missing { requestedGroupNameIds.insert(id) }
        return missing
    }

    func noteGroupName(groupId: UUID, name: String) {
        groupNames[groupId] = name
    }

    func submitConfirmedPayment(
        target: PaymentTarget,
        amount: Int,
        isResident: Bool,
        ownerName: String?,
        description: String,
        usingCustomInput: Bool,
        payPrice: ObjectPayPrice?
    ) -> PaymentSubmissionResult {
        guard hasActiveSession else {
            return .rejected(reason: "Not connected to Second Life")
        }
        if let selfId, case .resident(let residentId, _) = target, residentId == selfId {
            return .rejected(reason: "You cannot pay yourself.")
        }
        guard amount > 0 else {
            return .rejected(reason: "Amount must be greater than L$ 0.")
        }
        if let balance = lindenBalance, amount > balance {
            return .rejected(reason: "Insufficient L$ balance (available: L$ \(balance)).")
        }
        if !isResident, usingCustomInput, let payPrice, !payPrice.customInputAllowed {
            return .rejected(reason: "This object does not accept custom payment amounts.")
        }

        switch target {
        case .resident(let agentId, let name):
            onPayResident?(agentId, amount, description)
            paymentNotices.insert(
                PaymentNotice(
                    id: UUID(),
                    summary: "Paid L$ \(amount) to \(name)",
                    timestamp: Date()
                ),
                at: 0
            )
            if paymentNotices.count > 20 { paymentNotices.removeLast() }
            return .submitted
        case .object(let objectId, let name, _):
            onPayObject?(objectId, amount, description)
            let recipient = ownerName ?? name
            paymentNotices.insert(
                PaymentNotice(
                    id: UUID(),
                    summary: "Paid L$ \(amount) to \(recipient)",
                    timestamp: Date()
                ),
                at: 0
            )
            if paymentNotices.count > 20 { paymentNotices.removeLast() }
            return .submitted
        }
    }

    // MARK: - Inventory & Favourites (Reactive — No `.value_` Polling)

    /// No-op compatibility hook: `inventorySnapshot` updates reactively
    /// from `session.inventory` (`StateFlow`).
    func refreshInventorySnapshot() {}

    func isInventoryFavourite(itemId: UUID) -> Bool {
        inventoryFavouriteIds.contains(itemId)
    }

    func toggleInventoryFavourite(itemId: UUID) {
        if inventoryFavouriteIds.contains(itemId) {
            inventoryFavouriteIds.remove(itemId)
        } else {
            inventoryFavouriteIds.insert(itemId)
        }
        if let account = inventoryFavouritesAccount {
            InventoryFavouritesStore.save(inventoryFavouriteIds, gridKey: account.gridKey, name: account.name)
        }
    }

    func gestures() -> [TextModeGesture] {
        inventorySnapshot.itemsByFolder.values.flatMap { $0 }
            .filter { $0.assetType == 21 }
            .map { TextModeGesture(id: $0.id.uuidString, name: $0.name) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    func animations() -> [TextModeAnimation] {
        inventorySnapshot.itemsByFolder.values.flatMap { $0 }
            .filter { $0.assetType == 20 }
            .map { TextModeAnimation(id: $0.id.uuidString, name: $0.name) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    func landmarks() -> [TextModeLandmark] {
        inventorySnapshot.itemsByFolder.values.flatMap { $0 }
            .filter { $0.assetType == 3 }
            .map { TextModeLandmark(id: $0.id.uuidString, name: $0.name) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    func nearbyObjects() -> [TextModeObject] {
        onNearbyObjects?() ?? []
    }

    @discardableResult
    func playGesture(itemId: String) -> Bool {
        onPlayGesture?(itemId) ?? false
    }

    @discardableResult
    func playGestureAsset(assetId: String) -> Bool {
        onPlayGestureAsset?(assetId) ?? false
    }

    func startAnimation(id: String) {
        onStartAnimation?(id)
    }

    func stopAnimation(id: String) {
        onStopAnimation?(id)
    }

    func stopAllAnimations() {
        onStopAllAnimations?()
    }

    @discardableResult
    func createLandmark(name: String, description: String = "") -> Bool {
        onCreateLandmark?(name, description) ?? false
    }

    func touchObject(localId: Int64) {
        onTouchObject?(localId)
    }

    func touchObject(localId: Int64, face: Int, uv: (Float, Float), st: (Float, Float)) {
        onTouchObjectFace?(localId, face, uv, st)
    }

    func grabObject(localId: Int64) {
        onGrabObject?(localId)
    }

    @discardableResult
    func moveGrabbedObject(localId: Int64, offset: [Float], position: [Float], timeSinceLastMs: Int64) -> Bool {
        onMoveGrabbedObject?(localId, offset, position, timeSinceLastMs) ?? false
    }

    func releaseGrab(localId: Int64) {
        onReleaseGrab?(localId)
    }

    func sitOnGround() {
        onSitOnGround?()
    }

    func standUp() {
        onStandUp?()
    }

    func teleportHome() {
        _ = onTeleportHome?()
    }

    func teleportToLandmark(id: String) {
        let name = landmarks().first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame })?.name ?? "Landmark"
        _ = onTeleportToLandmark?(id, name)
    }

    func queueTeleportPrompt(_ dest: SlurlDestination) {
        onQueueTeleportPrompt?(dest)
    }

    func fetchInventoryFolder(id: UUID, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onFetchInventoryFolder else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(id, completion)
    }

    func dismissUnpackProgress() {
        unpackProgress = .idle
    }

    /// Cycle 463 (#117B): manually delete a temporary rezzed
    /// box kept in-world after an unconfirmed unpack (Android
    /// ViewerHost.deleteUnpackedBox: delete if connected, then
    /// Idle). D342.1: base has no deleteObject verb on iOS, so
    /// this reports the honest pending error (box local id in
    /// the reason) instead of pretending the box is gone.
    func deleteUnpackedBox(localId: Int64) {
        guard case .unconfirmed(let name, _, _) = unpackProgress else {
            unpackProgress = .idle
            return
        }
        unpackProgress = .error(
            itemName: name,
            reason: "Deleting the kept box (local id \(localId)) needs the base deleteObject verb — not yet available on iOS. The box is still in-world."
        )
    }

    /// Cycle 463 (#117B): Rez in World row (Android
    /// session.rezInventoryItem, 2 m in front of avatar).
    /// D342.1: no base rezInventoryItem verb on iOS — honest
    /// pending error through the banner, never a fake rez.
    func rezInventoryItemInWorld(item: InventoryItemInfo) {
        guard hasActiveSession else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            return
        }
        unpackProgress = .error(
            itemName: item.name,
            reason: "Rez in World needs the base rezInventoryItem verb — not yet available on iOS."
        )
    }

    func unpackBoxItem(item: InventoryItemInfo) {
        guard hasActiveSession else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            return
        }
        unpackProgress = .error(
            itemName: item.name,
            reason: UnpackStepLabels.baseVerbsPending
        )
    }

    func createNotecard(folderId: UUID, name: String, body: String) async throws {
        _ = (folderId, name, body)
        guard hasActiveSession else { throw InventoryBridgeError.noSession }
        throw InventoryBridgeError.notecardSaveUnavailable
    }

    func saveNotecardText(item: InventoryItemInfo, body: String) async throws {
        _ = (item, body)
        guard hasActiveSession else { throw InventoryBridgeError.noSession }
        throw InventoryBridgeError.notecardSaveUnavailable
    }

    func createInventoryFolder(parentId: UUID, name: String, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onCreateInventoryFolder else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(parentId, name, completion)
    }

    func renameInventoryFolder(folderId: UUID, newName: String, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onRenameInventoryFolder else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(folderId, newName, completion)
    }

    func renameInventoryItem(itemId: UUID, newName: String, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onRenameInventoryItem else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(itemId, newName, completion)
    }

    func moveInventoryFolder(folderId: UUID, newParentId: UUID, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onMoveInventoryFolder else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(folderId, newParentId, completion)
    }

    func moveInventoryItem(itemId: UUID, newFolderId: UUID, newName: String = "", completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onMoveInventoryItem else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(itemId, newFolderId, newName, completion)
    }

    func trashInventoryFolder(folderId: UUID, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onTrashInventoryFolder else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(folderId, completion)
    }

    func trashInventoryItem(itemId: UUID, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onTrashInventoryItem else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(itemId, completion)
    }

    func removeInventoryFolder(folderId: UUID, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onRemoveInventoryFolder else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(folderId, completion)
    }

    func removeInventoryItem(itemId: UUID, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onRemoveInventoryItem else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(itemId, completion)
    }

    func fetchNotecardText(assetId: UUID, completion: @escaping (String?, Error?) -> Void) {
        guard hasActiveSession else {
            completion(nil, InventoryBridgeError.noSession)
            return
        }
        guard let capUrl = viewerAssetCapUrl else {
            completion(nil, InventoryBridgeError.noViewerAssetCap)
            return
        }
        guard let handler = onFetchNotecardText else {
            completion(nil, InventoryBridgeError.noSession)
            return
        }
        handler(assetId, capUrl, completion)
    }

    // MARK: - Asset Upload (mirror cycle 120)

    func uploadFolderId(forTypeDefault typeDefault: Int) -> UUID {
        if let folder = inventorySnapshot.folders.values.first(where: { $0.typeDefault == typeDefault }) {
            return folder.id
        }
        return inventorySnapshot.rootFolderId ?? UUID()
    }

    func uploadNewFileAgentInventory(
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        targetFolderId: UUID? = nil,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask
    ) async throws -> UUID {
        _ = (name, description, assetType, inventoryType, expectedUploadCost, targetFolderId, nextOwnerMask)
        guard hasActiveSession else {
            throw AssetUploadBridgeError.noSession
        }
        guard hasUploadCapability else {
            throw AssetUploadBridgeError.noUploadCapability
        }
        throw AssetUploadBridgeError.baseVerbMissing
    }

    func uploadAsset(
        kind: UploadAssetKind,
        name: String,
        description: String,
        bytes: Data,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        targetFolderId: UUID? = nil,
        inspection: AssetInspection? = nil
    ) async throws -> UUID {
        _ = (bytes, inspection)
        let folder = targetFolderId ?? uploadFolderId(forTypeDefault: kind.defaultFolderType)
        return try await uploadNewFileAgentInventory(
            name: name,
            description: description,
            assetType: kind.assetType,
            inventoryType: kind.inventoryType,
            expectedUploadCost: kind.baseUploadCostL,
            targetFolderId: folder,
            nextOwnerMask: nextOwnerMask
        )
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        hasActiveSession = false
        selfId = nil
        capabilities = [:]
        clearPaymentState()
        inventorySnapshot = InventorySnapshot()
        inventoryFavouritesAccount = nil
        inventoryFavouriteIds = []
        unpackProgress = .idle
    }
}

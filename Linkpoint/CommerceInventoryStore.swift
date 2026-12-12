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
    private(set) var activeGestureIds: Set<UUID> = []
    private(set) var inventoryFavouriteIds: Set<UUID> = []
    var unpackProgress: UnpackProgressState = .idle
    /// Wired to the base `ViewerSession.purgeInventoryFolder` verb
    /// (BF-83-1: AIS3 DELETE `category/{id}/children`, else UDP
    /// `PurgeInventoryDescendents`). Enables Empty Trash in `InventoryView`.
    let supportsPurgeInventoryFolder = true
    /// `linkpoint-base` does not yet export `giveInventoryItem` (U-67).
    /// Gates live Give send in `InventoryView` so UI surfaces an honest
    /// capability notice instead of faking success.
    let supportsGiveInventoryItem = false
    /// `linkpoint-base` does not yet export batched `FetchInventoryDescendents2`
    /// multi-folder requests (U-67). Single-folder fetches remain active.
    let supportsBatchFetchInventoryDescendents = false
    /// `linkpoint-base` does not yet export `saveWornShape` / `saveWornShapeAs`
    /// verbs (U-67). Gates Body Shape persistence in `OutfitsView`.
    let supportsBodyShapeSave = false

    /// Epoch second when the current session bound, used by
    /// `InventoryRecentGivePolicy.recentItems` for the `.sinceLogin` window.
    /// Cleared on logout so a disconnected session never fakes a login cutoff.
    private(set) var sessionLoginEpochSec: Int64?

    static let giveInventoryCapabilityNotice =
        "Giving inventory items requires the linkpoint-base giveInventoryItem verb (not yet available on iOS)."
    static let bodyShapeCapabilityNotice =
        "Saving body shape edits requires the linkpoint-base saveWornShape / saveWornShapeAs verbs (not yet available on iOS)."

    /// Single-source wearables & COF coordinator shared by
    /// `OutfitsView` and `InventoryView`. Holds `self` weakly via
    /// `WearablesTransport` so there is no retain cycle.
    @ObservationIgnored lazy var wearablesController: WearablesController = WearablesController(transport: self)

    /// Dedicated ephemeral URLSession for notecard fetches so bearer
    /// `ViewerAsset` capability URLs and private notecard payloads stay
    /// out of `URLCache.shared` and persistent cookie storage. Reused
    /// across fetches and invalidated on `deinit`.
    @ObservationIgnored private let notecardSession: URLSession = NotecardFetchSession.makeSession()

    /// Callback consulted before touching the network for texture preview
    /// fetches (wired by `SessionBridge` to `!socialChatStore.textModePreferences.noAssetFetch`).
    @ObservationIgnored var isAssetFetchAllowedProvider: (() -> Bool)?

    /// Foreground-only `TextureFetchSource` backed by the reactive
    /// `ViewerAsset` capability and Apple `ImageIO` JPEG 2000 decoding.
    @ObservationIgnored lazy var textureFetchSource: ViewerAssetTextureFetchSource = ViewerAssetTextureFetchSource(
        capabilityUrlProvider: { [weak self] in
            self?.viewerAssetCapUrl
        },
        isAssetFetchAllowed: { [weak self] in
            self?.isAssetFetchAllowedProvider?() ?? true
        }
    )

    /// Exposes the active notecard URLSession configuration for unit tests.
    var notecardSessionConfiguration: URLSessionConfiguration {
        notecardSession.configuration
    }

    deinit {
        notecardSession.invalidateAndCancel()
    }

    // MARK: - Capabilities (Fed Reactively from session.capabilities StateFlow)

    private(set) var capabilities: [String: String] = [:]

    /// The `NewFileAgentInventory` capability URL from the reactive `capabilities` StateFlow.
    var uploadCapabilityUrl: String? {
        guard let url = capabilities["NewFileAgentInventory"], !url.isEmpty else { return nil }
        return url
    }

    /// True when connected and the region advertises `NewFileAgentInventory`.
    var hasUploadCapability: Bool {
        guard hasActiveSession else { return false }
        return uploadCapabilityUrl != nil
    }

    /// The `ViewerAsset` capability URL from the reactive `capabilities` StateFlow.
    var viewerAssetCapUrl: String? {
        guard let url = capabilities["ViewerAsset"], !url.isEmpty else { return nil }
        return url
    }

    /// The `InventoryAPIv3` capability URL from the reactive `capabilities` StateFlow.
    var inventoryApiV3CapUrl: String? {
        guard let url = capabilities["InventoryAPIv3"], !url.isEmpty else { return nil }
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
    @ObservationIgnored var onPurgeInventoryFolder: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onAttachInventoryItem: ((UUID, Int, Bool, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRezInventoryItem: ((UUID, Float, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onSetGestureActive: ((UUID, Bool, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onCreateInventoryFolderReturningId: ((UUID, String, @escaping (UUID?, Error?) -> Void) -> Void)?
    @ObservationIgnored var onFetchNotecardText: ((UUID, String, URLSession, @escaping (String?, Error?) -> Void) -> Void)?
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
        sessionLoginEpochSec = Int64(Date().timeIntervalSince1970)
        inventoryFavouritesAccount = (gridKey: gridKey, name: name)
        inventoryFavouriteIds = InventoryFavouritesStore.load(gridKey: gridKey, name: name)
        wearablesController.resetForLogin()
        activeGestureIds = []
    }

    // MARK: - Reactive StateFlow Intake

    func applyLindenBalance(_ balance: Int?) {
        lindenBalance = balance
    }

    func applyInventorySnapshot(_ snapshot: InventorySnapshot) {
        inventorySnapshot = snapshot
    }

    func applyActiveGestureIds(_ ids: Set<UUID>) {
        activeGestureIds = ids
    }

    /// True when the gesture with `itemId` is currently active on the simulator.
    func isGestureActive(itemId: UUID) -> Bool {
        activeGestureIds.contains(itemId)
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
        return .pendingCoreVerb
    }

    func paymentOwnerName(for target: PaymentTarget) -> String? {
        switch target {
        case .resident(_, let name):
            return name
        case .inWorldObject(let objectId, _, _, let ownerId):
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
            return .disconnected
        }
        let validation = PaymentValidator.validate(
            amount: amount,
            rawInputEmpty: false,
            currentBalance: lindenBalance,
            isResident: isResident,
            targetId: target.targetId,
            selfId: selfId,
            payPrice: payPrice,
            usingCustomInput: usingCustomInput
        )
        if case .valid = validation {
            return .transferGated
        }
        return .rejected(reason: validation)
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
        let allItems: [InventoryItemInfo] = inventorySnapshot.items.values.flatMap { $0 }
        return allItems
            .filter { $0.assetType == 21 }
            .map { TextModeGesture(id: $0.id.uuidString, name: $0.name) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    func animations() -> [TextModeAnimation] {
        let allItems: [InventoryItemInfo] = inventorySnapshot.items.values.flatMap { $0 }
        return allItems
            .filter { $0.assetType == 20 }
            .map { TextModeAnimation(id: $0.id.uuidString, name: $0.name) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    func landmarks() -> [TextModeLandmark] {
        let allItems: [InventoryItemInfo] = inventorySnapshot.items.values.flatMap { $0 }
        return allItems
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
    func rezInventoryItemInWorld(item: InventoryItemInfo) {
        guard hasActiveSession else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            return
        }
        rezInventoryItem(itemId: item.id) { [weak self] error in
            if let error {
                Task { @MainActor in
                    self?.unpackProgress = .error(
                        itemName: item.name,
                        reason: "Unable to rez \"\(item.name)\" in world: \(error.localizedDescription)"
                    )
                }
            }
        }
    }

#if canImport(UIKit)
    /// Fetches and decodes an inventory texture (`assetType == 0`) through the
    /// foreground-only `ViewerAssetTextureFetchSource` using Apple `ImageIO`.
    func loadTexturePreview(assetId: UUID) async -> Result<TexturePreviewImage, Error> {
        guard hasActiveSession else {
            return .failure(InventoryBridgeError.noSession)
        }
        let result = await textureFetchSource.fetchDecodedImage(id: assetId)
        switch result {
        case .success(let decoded):
            return .success(TexturePreviewImage(
                cgImage: decoded.cgImage,
                width: decoded.width,
                height: decoded.height,
                hasAlpha: decoded.hasAlpha
            ))
        case .failure(let error):
            return .failure(TexturePreviewLoadError.underlying(error))
        }
    }
#endif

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

    func purgeInventoryFolder(folderId: UUID, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onPurgeInventoryFolder else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(folderId, completion)
    }

    func attachInventoryItem(
        itemId: UUID,
        attachPoint: Int = 0,
        replace: Bool = false,
        completion: @escaping (Error?) -> Void
    ) {
        guard hasActiveSession, let handler = onAttachInventoryItem else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(itemId, attachPoint, replace, completion)
    }

    func rezInventoryItem(
        itemId: UUID,
        distanceMeters: Float = 2.0,
        completion: @escaping (Error?) -> Void
    ) {
        guard hasActiveSession, let handler = onRezInventoryItem else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(itemId, distanceMeters, completion)
    }

    func setGestureActive(
        itemId: UUID,
        active: Bool,
        completion: @escaping (Error?) -> Void
    ) {
        guard hasActiveSession, let handler = onSetGestureActive else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(itemId, active, completion)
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
        handler(assetId, capUrl, notecardSession, completion)
    }

    // MARK: - Asset Upload (mirror cycle 120)

    func uploadFolderId(forTypeDefault typeDefault: Int) -> UUID {
        if let folder = inventorySnapshot.folders.values.first(where: { $0.typeDefault == typeDefault }) {
            return folder.id
        }
        return inventorySnapshot.rootId ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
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
        _ = bytes
        let folder = targetFolderId ?? uploadFolderId(forTypeDefault: kind.defaultFolderType)
        let assetType: String
        let inventoryType: String
        let expectedUploadCost: Int
        switch kind {
        case .mesh:
            assetType = "mesh"
            inventoryType = "mesh"
            expectedUploadCost = 10
        case .image:
            assetType = "texture"
            inventoryType = "texture"
            expectedUploadCost = 10
        case .animation:
            assetType = "animation"
            inventoryType = "animation"
            expectedUploadCost = 10
        case .sound:
            assetType = "sound"
            inventoryType = "sound"
            expectedUploadCost = 10
        case .material:
            assetType = "material"
            inventoryType = "material"
            expectedUploadCost = 0
        case .text:
            if case .text(let textInspection) = inspection, textInspection.isLslScript {
                assetType = "lsltext"
                inventoryType = "script"
            } else {
                assetType = "notecard"
                inventoryType = "notecard"
            }
            expectedUploadCost = 0
        }
        return try await uploadNewFileAgentInventory(
            name: name,
            description: description,
            assetType: assetType,
            inventoryType: inventoryType,
            expectedUploadCost: expectedUploadCost,
            targetFolderId: folder,
            nextOwnerMask: nextOwnerMask
        )
    }

    // MARK: - Wave 1 Policy Evaluation (Recent/Give, Batch Fetch, Outfits, Body Shape)

    func recentInventoryItems(
        window: InventoryRecentTimeWindow,
        selectedAssetTypes: Set<Int> = [],
        query: String = "",
        sortOrder: InventoryItemSortOrder = .newestFirst,
        nowEpochSec: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> [InventoryItemInfo] {
        InventoryRecentGivePolicy.recentItems(
            state: inventorySnapshot,
            window: window,
            nowEpochSec: nowEpochSec,
            loginEpochSec: sessionLoginEpochSec,
            selectedAssetTypes: selectedAssetTypes,
            query: query,
            sortOrder: sortOrder
        )
    }

    func filterAndSortInventoryItems(
        _ items: [InventoryItemInfo],
        selectedAssetTypes: Set<Int>,
        sortOrder: InventoryItemSortOrder
    ) -> [InventoryItemInfo] {
        InventoryRecentGivePolicy.filterAndSort(
            state: inventorySnapshot,
            items: items,
            selectedAssetTypes: selectedAssetTypes,
            sortOrder: sortOrder
        )
    }

    func unloadedInventoryFolderCount() -> Int {
        InventoryRecentGivePolicy.unloadedFolderCount(state: inventorySnapshot)
    }

    func evaluateGiveDecision(
        item: InventoryItemInfo,
        recipientId: UUID
    ) -> InventoryGiveDecision {
        InventoryRecentGivePolicy.giveDecision(
            state: inventorySnapshot,
            item: item,
            recipientId: recipientId,
            selfId: selfId,
            isConnected: hasActiveSession
        )
    }

    func planBatchFolderFetch(
        folderIds: [UUID],
        capabilitiesPending: Bool = false
    ) -> InventoryEnsureDecision {
        let loaded = Set(inventorySnapshot.loaded.map(\.uuidString))
        let hasCap = capabilities[InventoryBatchFetchPolicy.capability].map { !$0.isEmpty } ?? false
        return InventoryBatchFetchPolicy.ensureDecision(
            folderIds: folderIds.map(\.uuidString),
            loaded: loaded,
            connected: hasActiveSession,
            capabilityPresent: hasCap && supportsBatchFetchInventoryDescendents,
            capabilitiesPending: capabilitiesPending
        )
    }

    func batchFolderChunks(for folderIds: [UUID]) -> [[String]] {
        InventoryBatchFetchPolicy.chunks(folderIds.map(\.uuidString))
    }

    func planOutfitScreenFolderIds() -> [String] {
        let cofId = inventorySnapshot.folders.values.first(where: { $0.typeDefault == 46 })?.id.uuidString
        let myOutfitsId = inventorySnapshot.folders.values.first(where: { $0.typeDefault == 48 })?.id.uuidString
        let loaded = Set(inventorySnapshot.loaded.map(\.uuidString))
        return InventoryBatchFetchPolicy.outfitScreenFolderIds(
            cofId: cofId,
            myOutfitsId: myOutfitsId,
            loaded: loaded
        )
    }

    func planWearOutfitFolder(folderId: UUID) -> InventoryWearPlan {
        let cofId = inventorySnapshot.folders.values.first(where: { $0.typeDefault == 46 })?.id.uuidString
        let loaded = Set(inventorySnapshot.loaded.map(\.uuidString))
        return InventoryBatchFetchPolicy.wearPlan(
            folderId: folderId.uuidString,
            cofId: cofId,
            loaded: loaded
        )
    }

    func makeBfsHydrationPlanner(
        rootId: UUID,
        includeDescendants: Bool = true
    ) -> InventoryBfsHydrationPlanner {
        InventoryBfsHydrationPlanner(
            rootId: rootId.uuidString,
            includeDescendants: includeDescendants
        )
    }

    func evaluateWearAction(
        for item: InventoryItemInfo,
        rlvaReason: String? = nil
    ) -> OutfitActionResult? {
        OutfitActionPolicy.wearGate(
            connected: hasActiveSession,
            rlvaReason: rlvaReason,
            snapshot: inventorySnapshot,
            item: item
        )
    }

    func evaluateTakeOffAction(
        for item: InventoryItemInfo,
        worn: [WornWearableInfo],
        rlvaReason: String? = nil
    ) -> OutfitActionResult? {
        let matched = OutfitActionPolicy.findWornWearable(
            snapshot: inventorySnapshot,
            item: item,
            worn: worn
        )
        return OutfitActionPolicy.takeOffGate(
            connected: hasActiveSession,
            rlvaReason: rlvaReason,
            worn: matched
        )
    }

    func evaluateFolderWearAction(
        folder: InventoryFolderInfo,
        mode: OutfitActionPolicy.FolderWearMode,
        rlvaReason: String? = nil
    ) -> OutfitActionPolicy.FolderWearResult {
        let items = inventorySnapshot.items[folder.id] ?? []
        if let gated = OutfitActionPolicy.folderGate(
            connected: hasActiveSession,
            rlvaReason: rlvaReason,
            itemCount: items.count,
            folderName: folder.name
        ) {
            return gated
        }
        guard supportsLiveWearablePackets else {
            return .failed(reason: WearablesController.liveWearablesUnavailableNotice)
        }
        return .applied(itemCount: items.count, folderName: folder.name, mode: mode)
    }

    func bomChipKind(forSlotCode slotCode: Int?) -> OutfitActionPolicy.BomChipKind {
        OutfitActionPolicy.bomChipKind(slotCode: slotCode)
    }

    func formatOutfitActionResult(_ result: OutfitActionResult) -> String {
        OutfitActionPolicy.format(result)
    }

    func evaluateShapeInPlacePreflight(
        rlvaBlocked: Bool,
        hasWornShape: Bool,
        canModify: Bool
    ) -> ShapeSaveResult {
        if let gated = BodyShapeEditorPolicy.inPlacePreflight(
            rlvaBlocked: rlvaBlocked,
            hasWornShape: hasWornShape,
            canModify: canModify
        ) {
            return gated
        }
        guard supportsBodyShapeSave else {
            return .error(reason: Self.bodyShapeCapabilityNotice)
        }
        return .error(reason: Self.bodyShapeCapabilityNotice)
    }

    func evaluateShapeSaveAsPreflight(
        rlvaBlocked: Bool,
        hasBodyPartsFolder: Bool
    ) -> ShapeSaveResult {
        if let gated = BodyShapeEditorPolicy.saveAsPreflight(
            rlvaBlocked: rlvaBlocked,
            hasBodyPartsFolder: hasBodyPartsFolder
        ) {
            return gated
        }
        guard supportsBodyShapeSave else {
            return .error(reason: Self.bodyShapeCapabilityNotice)
        }
        return .error(reason: Self.bodyShapeCapabilityNotice)
    }

    func shapeUploadRoute() -> BodyShapeEditorPolicy.UploadRoute {
        let hasUpdateCap = capabilities[BodyShapeEditorPolicy.updateAgentInventoryCap]
            .map { !$0.isEmpty } ?? false
        return BodyShapeEditorPolicy.uploadRoute(hasUpdateCap: hasUpdateCap)
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        hasActiveSession = false
        selfId = nil
        sessionLoginEpochSec = nil
        capabilities = [:]
        clearPaymentState()
        inventorySnapshot = InventorySnapshot()
        activeGestureIds = []
        wearablesController.resetForDisconnect()
        inventoryFavouritesAccount = nil
        inventoryFavouriteIds = []
        unpackProgress = .idle
        textureFetchSource.clearAll()
    }
}

// MARK: - WearablesTransport conformance

extension CommerceInventoryStore: WearablesTransport {
    var isConnected: Bool {
        hasActiveSession
    }

    var hasCircuit: Bool {
        hasActiveSession
    }

    /// `linkpoint-base` does not yet export live wearable packet verbs
    /// (`AgentWearablesRequest`, `AgentWearablesUpdate`,
    /// `AgentIsNowWearing`, `AgentSetAppearance`,
    /// `RezSingleAttachmentFromInv`, `ObjectDetach`). Keep this false
    /// so live packet-backed actions gate cleanly while COF inspection
    /// and save-outfit creation run against existing inventory verbs.
    var supportsLiveWearablePackets: Bool { false }

    var currentInventorySnapshot: InventorySnapshot {
        inventorySnapshot
    }

    func canAddOutfit(layer: String?) -> Bool {
        _ = layer
        return true
    }

    func canRemoveOutfit(layer: String?) -> Bool {
        _ = layer
        return true
    }

    func canDetach(itemId: UUID) -> Bool {
        _ = itemId
        return true
    }

    func sendAgentWearablesRequest() async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func sendAgentWearablesUpdate(
        serial: Int64,
        wearables: [WearableResolutionPolicy.Worn]
    ) async -> Bool {
        _ = (serial, wearables)
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func sendAgentIsNowWearing(
        wearables: [WearableResolutionPolicy.Worn]
    ) async -> Bool {
        _ = wearables
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func sendAgentSetAppearance() async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func rezSingleAttachmentFromInv(
        itemId: UUID,
        name: String,
        description: String,
        attachPoint: Int
    ) async -> Bool {
        _ = (itemId, name, description, attachPoint)
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func detachObject(itemId: UUID) async -> Bool {
        _ = itemId
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return false
    }

    func fetchInventoryFolder(id: UUID) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            fetchInventoryFolder(id: id) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func createInventoryFolder(parentId: UUID, name: String) async throws -> UUID {
        guard hasActiveSession, let handler = onCreateInventoryFolderReturningId else {
            throw InventoryBridgeError.noSession
        }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UUID, Error>) in
            handler(parentId, name) { createdId, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let validId = createdId,
                      InventorySnapshot.isValidCreatedFolderId(validId, parentId: parentId) else {
                    continuation.resume(throwing: InventoryBridgeError.invalidCreatedFolderId)
                    return
                }
                continuation.resume(returning: validId)
            }
        }
    }

    func createInventoryLink(
        folderId: UUID,
        targetId: UUID,
        assetType: Int,
        invType: Int,
        name: String,
        description: String
    ) async -> UUID {
        guard hasActiveSession,
              let cap = inventoryApiV3CapUrl else {
            let outcome = AgentWearablesCofSyncPolicy.createLinkOutcome(
                aisSucceeded: false, aisIdExtracted: false,
                udpSent: false, returnedIdParses: false)
            return outcome == .targetIdFallback ? targetId : UUID()
        }

        let trimmedCap = cap.hasSuffix("/") ? String(cap.dropLast()) : cap
        guard let url = URL(string: "\(trimmedCap)/category/\(folderId.uuidString.lowercased())") else {
            return UUID()
        }

        let payload: [String: Any] = [
            "links": [[
                "linked_id": targetId.uuidString.lowercased(),
                "type": assetType,
                "inv_type": invType,
                "name": AgentWearablesCofSyncPolicy.linkNameTruncated(name),
                "desc": description,
            ]],
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return UUID()
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/llsd+json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let ok = (200...299).contains(status)
            let extracted = Self.extractAisLinkUUID(from: data)
            let outcome = AgentWearablesCofSyncPolicy.createLinkOutcome(
                aisSucceeded: ok,
                aisIdExtracted: extracted != nil,
                udpSent: false,
                returnedIdParses: true)
            switch outcome {
            case .aisReturnedId:
                return extracted ?? targetId
            case .targetIdFallback:
                return targetId
            case .freshRandomId:
                return UUID()
            }
        } catch {
            return UUID()
        }
    }

    func deleteInventoryItem(itemId: UUID) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            removeInventoryItem(itemId: itemId) { error in
                continuation.resume(returning: error == nil)
            }
        }
    }

    func refreshInventorySnapshot() async -> InventorySnapshot {
        let refresh: () -> Void = self.refreshInventorySnapshot
        refresh()
        return inventorySnapshot
    }

    private static func extractAisLinkUUID(from data: Data) -> UUID? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let idStr = obj["item_id"] as? String, let uuid = UUID(uuidString: idStr) {
            return uuid
        }
        if let links = obj["links"] as? [[String: Any]],
           let first = links.first,
           let idStr = (first["item_id"] as? String) ?? (first["id"] as? String),
           let uuid = UUID(uuidString: idStr) {
            return uuid
        }
        return nil
    }
}

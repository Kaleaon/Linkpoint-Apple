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

    /// Runtime capability flags probed on `linkpoint_base` (Requirement 7).
    private(set) var baseCapabilities: LinkpointBaseCapabilities = .none
    /// Cached object metadata keyed by region local ID (Slice 1).
    private(set) var objectPropertiesByLocalId: [Int64: WorldObjectMetadata] = [:]
    /// Cached task inventory items keyed by region local ID (Slice 1).
    private(set) var taskInventoryByLocalId: [Int64: [ShoppingTaskItem]] = [:]

    static let giveInventoryCapabilityNotice =
        "Giving inventory items requires the linkpoint-base giveInventoryItem verb (not yet available on iOS)."
    static let bodyShapeCapabilityNotice =
        "Saving body shape edits requires the linkpoint-base saveWornShape / saveWornShapeAs verbs (not yet available on iOS)."

    /// Single-source wearables & COF coordinator shared by
    /// `OutfitsView` and `InventoryView`. Holds `self` weakly via
    /// `WearablesTransport` so there is no retain cycle.
    @ObservationIgnored lazy var wearablesController: WearablesController = WearablesController(transport: self)

    /// Opt-in RLVa restriction state (defaults to `enabled = false`, allow-all).
    /// Mirrored into `rlvaOutfitGateBox` for thread-safe reads by `ViewerSession.outfitRlvaGate`.
    private(set) var rlvaRestrictions = RlvaRestrictionStore()
    @ObservationIgnored let rlvaOutfitGateBox = RlvaOutfitGateBox()

    /// Live Server-Side Appearance (SSA) upload / bake banner state for
    /// `OutfitsView` and `ShapeStudioSheet`.
    private(set) var appearanceSyncState: SsaAppearanceSyncState = .idle

    private enum LastAppearanceSyncRetry {
        case rebake
        case save(
            editedParams: [Int: Float],
            saveAsNew: Bool,
            newShapeName: String?,
            newShapeDescription: String?,
            existingAsset: SsaParsedWearableAsset?,
            existingFetchFailed: Bool
        )
    }

    @ObservationIgnored private var lastAppearanceSyncRetry: LastAppearanceSyncRetry?
    @ObservationIgnored private let shapeSyncTransportOverride: (any CapabilityHTTPTransport)?

    @ObservationIgnored lazy var shapeSyncCoordinator: SsaShapeSyncCoordinator = SsaShapeSyncCoordinator(
        transport: shapeSyncTransportOverride,
        onStateChanged: { [weak self] nextState in
            self?.appearanceSyncState = nextState
        }
    )

    init(shapeSyncTransport: (any CapabilityHTTPTransport)? = nil) {
        self.shapeSyncTransportOverride = shapeSyncTransport
    }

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

    /// The `UpdateAgentInventory` capability URL for in-place shape updates.
    var updateAgentInventoryCapUrl: String? {
        guard let url = capabilities[BodyShapeEditorPolicy.updateAgentInventoryCap], !url.isEmpty else {
            return nil
        }
        return url
    }

    /// The `UpdateAvatarAppearance` capability URL for SSA bakes.
    var updateAvatarAppearanceCapUrl: String? {
        guard let url = capabilities[SsaShapeSaveBakePolicy.ssaCap], !url.isEmpty else {
            return nil
        }
        return url
    }

    /// True when connected and the region advertises `UpdateAvatarAppearance`.
    var hasSsaBakeCapability: Bool {
        guard hasActiveSession else { return false }
        return updateAvatarAppearanceCapUrl != nil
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
    @ObservationIgnored var onHasLiveWearableCircuit: (() -> Bool)?
    @ObservationIgnored var onSendAgentWearablesRequest: (() -> Bool)?
    @ObservationIgnored var onWearInventoryItem: ((UUID) -> Bool)?
    @ObservationIgnored var onTakeOffWearable: ((Int) -> Bool)?
    @ObservationIgnored var onDetachInventoryItem: ((UUID) -> Bool)?
    @ObservationIgnored var onAttachInventoryItemLive: ((UUID, Int) -> Bool)?
    @ObservationIgnored var onWearOutfitFolder: ((UUID, Bool) -> Int)?
    @ObservationIgnored var onSendAgentIsNowWearing: (([WearableResolutionPolicy.Worn]) -> Bool)?
    @ObservationIgnored var onSendAgentSetAppearance: (() -> Bool)?
    @ObservationIgnored var onApplyLegacyObjectTexture: ((Int64, Int, TextureEntry) -> Bool)?
    @ObservationIgnored var onCommitPbrMaterialBatch: ((UUID?, [Int], BuildStudioPbrEditorState) async throws -> Bool)?
    // Slice 1: Objects, Area Search, Task Inventory, Quick Unpacker & Notecard Write callbacks
    @ObservationIgnored var onRequestObjectProperties: ((Int64) async -> WorldObjectMetadata?)?
    @ObservationIgnored var onRequestTaskInventory: ((Int64) async -> [ShoppingTaskItem]?)?
    @ObservationIgnored var onCopyTaskInventoryToFolder: ((Int64, UUID, [UUID]) async -> Bool)?
    @ObservationIgnored var onRemoveTaskInventoryItem: ((Int64, UUID) async -> Bool)?
    @ObservationIgnored var onBuyObject: ((Int64, Int, Int, UUID?) async -> BuyObjectResult)?
    @ObservationIgnored var onDeleteObject: ((Int64) async -> Bool)?
    @ObservationIgnored var onCreateNotecard: ((UUID, String, String) async throws -> Void)?
    @ObservationIgnored var onSaveNotecardText: ((InventoryItemInfo, String) async throws -> Void)?
    @ObservationIgnored var onWearFolderOutfitItems: ((UUID) async -> Bool)?
    @ObservationIgnored var onVerifyInventoryDelivery: ((UUID, Set<UUID>, Int) async -> Int)?
    @ObservationIgnored var unpackRezPollAttempts: Int = 12
    @ObservationIgnored var unpackRezPollDelayNs: UInt64 = 250_000_000

    // MARK: - Session Binding

    func bindSession(gridKey: String, name: String, agentId: UUID?) {
        hasActiveSession = true
        selfId = agentId
        sessionLoginEpochSec = Int64(Date().timeIntervalSince1970)
        inventoryFavouritesAccount = (gridKey: gridKey, name: name)
        inventoryFavouriteIds = InventoryFavouritesStore.load(gridKey: gridKey, name: name)
        rlvaRestrictions.clearAll()
        rlvaOutfitGateBox.update(rlvaRestrictions)
        wearablesController.resetForLogin()
        cancelAppearanceSyncForLifecycleBoundary()
        activeGestureIds = []
    }

    /// Mutates RLVa restriction state and syncs the thread-safe snapshot
    /// read by `ViewerSession.outfitRlvaGate`.
    func updateRlvaRestrictions(_ mutate: (inout RlvaRestrictionStore) -> Void) {
        mutate(&rlvaRestrictions)
        rlvaOutfitGateBox.update(rlvaRestrictions)
    }

    /// Streams `ViewerSession.wornWearables` emissions into `WearablesController`.
    func applyWornWearables(_ entries: [InboundWearableEntry], serial: Int64) {
        wearablesController.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: max(0, serial - 1),
            entries: entries,
            inventory: inventorySnapshot
        )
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

    /// Dispatches a validated legacy TextureEntry update for an inspected object.
    @discardableResult
    func applyLegacyObjectTexture(
        localId: Int64,
        faceIndex: Int,
        textureEntry: TextureEntry
    ) -> Bool {
        guard hasActiveSession, let handler = onApplyLegacyObjectTexture else {
            return false
        }
        return handler(localId, faceIndex, textureEntry)
    }

    /// Executes a single batched multi-face PBR material commit via the wired session bridge.
    func commitPbrMaterialBatch(
        objectId: UUID?,
        sides: [Int],
        nextState: BuildStudioPbrEditorState
    ) async throws -> Bool {
        guard hasActiveSession, let handler = onCommitPbrMaterialBatch else {
            return false
        }
        return try await handler(objectId, sides, nextState)
    }

    /// Updates runtime capability flags probed on `linkpoint_base`.
    func applyBaseCapabilities(_ capabilities: LinkpointBaseCapabilities) {
        baseCapabilities = capabilities
    }

    /// Caches live object metadata from `linkpoint_base` object-properties traffic.
    func applyObjectProperties(_ metadata: WorldObjectMetadata) {
        objectPropertiesByLocalId[metadata.localId] = metadata
    }

    /// Caches live task-inventory items for an inspected in-world object.
    func applyTaskInventory(localId: Int64, items: [ShoppingTaskItem]) {
        taskInventoryByLocalId[localId] = items
    }

    /// Requests live object properties when `baseCapabilities.objectProperties` is available.
    func inspectObject(localId: Int64) async -> WorldObjectMetadata? {
        guard hasActiveSession, baseCapabilities.objectProperties, let handler = onRequestObjectProperties else {
            return objectPropertiesByLocalId[localId]
        }
        if let fetched = await handler(localId) {
            objectPropertiesByLocalId[localId] = fetched
            return fetched
        }
        return objectPropertiesByLocalId[localId]
    }

    /// Requests task inventory for an inspected object when `baseCapabilities.taskInventory` is available.
    func loadTaskInventory(localId: Int64) async -> [ShoppingTaskItem]? {
        guard hasActiveSession, baseCapabilities.taskInventory, let handler = onRequestTaskInventory else {
            return nil
        }
        if let items = await handler(localId) {
            taskInventoryByLocalId[localId] = items
            return items
        }
        return taskInventoryByLocalId[localId]
    }

    /// Copies selected task-inventory items into a destination inventory folder.
    @discardableResult
    func copyTaskInventory(localId: Int64, destinationFolderId: UUID, itemIds: [UUID]) async -> Bool {
        guard hasActiveSession, baseCapabilities.taskInventory,
              let handler = onCopyTaskInventoryToFolder, !itemIds.isEmpty else {
            return false
        }
        return await handler(localId, destinationFolderId, itemIds)
    }

    /// Creates a folder named after the object, copies task inventory into it, and wears outfit items.
    @discardableResult
    func copyAndWearTaskInventory(localId: Int64, objectName: String, itemIds: [UUID]) async -> Bool {
        guard hasActiveSession, baseCapabilities.taskInventory,
              let copyHandler = onCopyTaskInventoryToFolder,
              let rootId = inventorySnapshot.rootFolderId, !itemIds.isEmpty else {
            return false
        }
        let folderName = objectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Object \(localId)" : objectName
        let createdFolderId: UUID? = await withCheckedContinuation { continuation in
            createInventoryFolderReturningId(parentId: rootId, name: folderName) { folderId, _ in
                continuation.resume(returning: folderId)
            }
        }
        guard let folderId = createdFolderId else { return false }
        let copied = await copyHandler(localId, folderId, itemIds)
        guard copied else { return false }
        if let wearHandler = onWearFolderOutfitItems {
            return await wearHandler(folderId)
        }
        if let wearFolder = onWearOutfitFolder {
            return wearFolder(folderId, false) > 0
        }
        return true
    }

    /// Removes one item from an in-world object's task inventory.
    @discardableResult
    func removeTaskInventoryItem(localId: Int64, itemId: UUID) async -> Bool {
        guard hasActiveSession, baseCapabilities.taskInventory,
              let handler = onRemoveTaskInventoryItem else {
            return false
        }
        let removed = await handler(localId, itemId)
        if removed, var existing = taskInventoryByLocalId[localId] {
            existing.removeAll { $0.itemId == itemId }
            taskInventoryByLocalId[localId] = existing
        }
        return removed
    }

    /// Executes an in-world object purchase when `baseCapabilities.buyObject` is available.
    func buyObject(
        localId: Int64,
        saleType: Int,
        salePrice: Int,
        categoryId: UUID? = nil
    ) async -> BuyObjectResult {
        guard hasActiveSession else { return .disconnected }
        let clamped = ObjectBuySheetLogic.clampedPrice(salePrice)
        if let balance = lindenBalance, clamped > 0, balance < clamped {
            return .insufficientBalance(balance: balance, price: clamped)
        }
        guard baseCapabilities.buyObject, let handler = onBuyObject else {
            return .invalidSale(
                reason: "In-world object purchase requires linkpoint_base buyObjectAsync support (not yet available in this build)."
            )
        }
        let result = await handler(localId, saleType, clamped, categoryId)
        if case .sent = result {
            refreshLindenBalance()
        }
        return result
    }

    /// Deletes an in-world object when `baseCapabilities.deleteObject` is available.
    @discardableResult
    func deleteObject(localId: Int64) async -> Bool {
        guard hasActiveSession, baseCapabilities.deleteObject, let handler = onDeleteObject else {
            return false
        }
        let deleted = await handler(localId)
        if deleted {
            objectPropertiesByLocalId.removeValue(forKey: localId)
            taskInventoryByLocalId.removeValue(forKey: localId)
        }
        return deleted
    }

    func dismissUnpackProgress() {
        unpackProgress = .idle
    }

    /// Cycle 463 (#117B) / Slice 1: manually delete a temporary rezzed
    /// box kept in-world after an unconfirmed unpack. Uses the live
    /// `deleteObject` verb when available, otherwise reports the honest
    /// pending error instead of pretending the box is gone.
    func deleteUnpackedBox(localId: Int64) {
        guard case .unconfirmed(let name, _, _) = unpackProgress else {
            unpackProgress = .idle
            return
        }
        guard hasActiveSession, baseCapabilities.deleteObject, let handler = onDeleteObject else {
            unpackProgress = .error(
                itemName: name,
                reason: "Deleting the kept box (local id \(localId)) needs the base deleteObject verb — not yet available on iOS. The box is still in-world."
            )
            return
        }
        unpackProgress = .working(itemName: name, stepLabel: UnpackStepLabels.cleaningUp)
        Task { @MainActor [weak self] in
            let deleted = await handler(localId)
            guard let self else { return }
            if deleted {
                self.objectPropertiesByLocalId.removeValue(forKey: localId)
                self.taskInventoryByLocalId.removeValue(forKey: localId)
                self.unpackProgress = .idle
            } else {
                self.unpackProgress = .error(
                    itemName: name,
                    reason: "Could not delete temporary box (local id \(localId)). The box may still be in-world."
                )
            }
        }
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
        guard baseCapabilities.supportsSlice1Unpack,
              onRezInventoryItem != nil,
              onRequestTaskInventory != nil,
              onCopyTaskInventoryToFolder != nil,
              onDeleteObject != nil else {
            unpackProgress = .error(
                itemName: item.name,
                reason: UnpackStepLabels.baseVerbsPending
            )
            return
        }
        Task { @MainActor [weak self] in
            await self?.unpackBoxItemAsync(item: item)
        }
    }

    /// Full Quick Unpacker state machine (Slice 1).
    /// Guardrail: NEVER deletes the temporary rezzed box when copy confirmation
    /// times out (`confirmed == 0`), keeping `.unconfirmed` so no-copy items
    /// cannot be lost.
    func unpackBoxItemAsync(item: InventoryItemInfo) async {
        guard hasActiveSession else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            return
        }
        guard baseCapabilities.supportsSlice1Unpack,
              onRezInventoryItem != nil,
              let requestTaskInventory = onRequestTaskInventory,
              let copyHandler = onCopyTaskInventoryToFolder,
              let deleteHandler = onDeleteObject else {
            unpackProgress = .error(
                itemName: item.name,
                reason: UnpackStepLabels.baseVerbsPending
            )
            return
        }

        unpackProgress = .working(itemName: item.name, stepLabel: UnpackStepLabels.rezzing)
        let beforeIds = Set(nearbyObjects().map(\.localId))

        let rezError: Error? = await withCheckedContinuation { continuation in
            rezInventoryItem(itemId: item.id) { error in
                continuation.resume(returning: error)
            }
        }
        if let rezError {
            unpackProgress = .error(
                itemName: item.name,
                reason: "Unable to rez \"\(item.name)\" in world: \(rezError.localizedDescription)"
            )
            return
        }

        var matchedCandidate: RezzedObjectCandidate?
        let attempts = max(1, unpackRezPollAttempts)
        for attempt in 0 ..< attempts {
            let candidates = nearbyObjects().map { obj -> RezzedObjectCandidate in
                let cachedName = objectPropertiesByLocalId[obj.localId]?.name ?? obj.name
                return RezzedObjectCandidate(
                    localId: obj.localId,
                    parentId: obj.parentId,
                    isAvatar: obj.isAvatar,
                    name: cachedName
                )
            }
            if let found = firstRezzedCandidate(
                beforeLocalIds: beforeIds,
                objects: candidates,
                boxName: item.name
            ) {
                matchedCandidate = found
                break
            }
            if attempt + 1 < attempts, unpackRezPollDelayNs > 0 {
                try? await Task.sleep(nanoseconds: unpackRezPollDelayNs)
            }
        }

        guard let rezzedBox = matchedCandidate else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.boxDidNotRez)
            return
        }

        unpackProgress = .working(itemName: item.name, stepLabel: UnpackStepLabels.reading)
        let taskItems = await requestTaskInventory(rezzedBox.localId) ?? []
        let copyable = taskItems.filter { $0.assetType != 10 }
        guard !copyable.isEmpty else {
            unpackProgress = .error(
                itemName: item.name,
                reason: UnpackStepLabels.noCopyableItems(boxName: item.name)
            )
            return
        }

        unpackProgress = .working(
            itemName: item.name,
            stepLabel: UnpackStepLabels.copying(copyable.count)
        )
        let parentFolderId = inventorySnapshot.rootFolderId ?? item.parentId
        let destinationFolderId: UUID? = await withCheckedContinuation { continuation in
            createInventoryFolderReturningId(parentId: parentFolderId, name: item.name) { folderId, _ in
                continuation.resume(returning: folderId)
            }
        }
        guard let destId = destinationFolderId else {
            unpackProgress = .error(
                itemName: item.name,
                reason: InventoryBridgeError.invalidCreatedFolderId.localizedDescription
            )
            return
        }

        let preExistingIds = Set(
            inventorySnapshot.items.filter { $0.parentId == destId }.map(\.id)
        )
        let copiedOk = await copyHandler(rezzedBox.localId, destId, copyable.map(\.itemId))
        guard copiedOk else {
            unpackProgress = .unconfirmed(
                itemName: item.name,
                reason: SafeUnpackPolicy.unconfirmedReason(boxName: item.name),
                boxLocalId: rezzedBox.localId
            )
            return
        }

        unpackProgress = .working(
            itemName: item.name,
            stepLabel: SafeUnpackPolicy.verifyingLabel(copied: copyable.count)
        )
        let confirmedCount: Int
        if let verifier = onVerifyInventoryDelivery {
            confirmedCount = await verifier(destId, preExistingIds, copyable.count)
        } else {
            let arrived = inventorySnapshot.items.filter {
                $0.parentId == destId && !preExistingIds.contains($0.id)
            }.count
            confirmedCount = arrived
        }

        // Guardrail: never delete the temporary rezzed box when confirmation times out (confirmed == 0).
        if confirmedCount <= 0 {
            unpackProgress = UnpackVerificationTracker.finalState(
                confirmed: 0,
                copied: copyable.count,
                boxName: item.name,
                boxLocalId: rezzedBox.localId
            )
            return
        }

        unpackProgress = .working(itemName: item.name, stepLabel: UnpackStepLabels.cleaningUp)
        _ = await deleteHandler(rezzedBox.localId)
        objectPropertiesByLocalId.removeValue(forKey: rezzedBox.localId)
        taskInventoryByLocalId.removeValue(forKey: rezzedBox.localId)
        fetchInventoryFolder(id: destId) { _ in }
        unpackProgress = UnpackVerificationTracker.finalState(
            confirmed: confirmedCount,
            copied: copyable.count,
            boxName: item.name,
            boxLocalId: rezzedBox.localId
        )
    }

    func createNotecard(folderId: UUID, name: String, body: String) async throws {
        guard hasActiveSession else { throw InventoryBridgeError.noSession }
        guard baseCapabilities.notecardWrite, let handler = onCreateNotecard else {
            throw InventoryBridgeError.notecardSaveUnavailable
        }
        try await handler(folderId, name, body)
    }

    func saveNotecardText(item: InventoryItemInfo, body: String) async throws {
        guard hasActiveSession else { throw InventoryBridgeError.noSession }
        guard baseCapabilities.notecardWrite, let handler = onSaveNotecardText else {
            throw InventoryBridgeError.notecardSaveUnavailable
        }
        try await handler(item, body)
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

    // MARK: - Phototools Two-Step Snapshot Upload (Photo Album, typeDefault = 15)

    /// Step 1 of Phototools snapshot upload: requests a fee quote and one-time
    /// uploader URL from `NewFileAgentInventory` targeting Photo Album
    /// (`typeDefault = 15`, `inventory_type = "snapshot"`). Charges `L$0` until
    /// `confirmSnapshotUpload` is explicitly invoked.
    func requestSnapshotUploadQuote(
        request quoteRequest: SnapshotPreviewPolicy.QuoteRequest,
        expectedUploadCost: Int = 10,
        urlSession: URLSession = .shared
    ) async throws -> SnapshotQuoteServerResponse {
        guard hasActiveSession else {
            throw SnapshotUploadError.notConnected
        }
        guard let capUrlString = uploadCapabilityUrl, !capUrlString.isEmpty else {
            throw SnapshotUploadError.missingUploadCapability
        }
        guard let capURL = URL(string: capUrlString) else {
            throw SnapshotUploadError.invalidCapabilityURL
        }
        let photoAlbumFolderId = uploadFolderId(forTypeDefault: quoteRequest.typeDefaultFolder)
        let body = SnapshotLlsdCodec.encodeQuoteRequest(
            folderId: photoAlbumFolderId,
            request: quoteRequest,
            expectedUploadCost: expectedUploadCost
        )
        var httpRequest = URLRequest(url: capURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = body

        let (data, response) = try await urlSession.data(for: httpRequest)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ... 299).contains(status) else {
            throw SnapshotUploadError.httpStatus(status)
        }
        let allowLocalHttp = capURL.scheme?.lowercased() == "http"
        return try SnapshotLlsdCodec.parseQuoteResponse(
            data,
            allowInsecureLocalHttp: allowLocalHttp
        ).get()
    }

    /// Step 2 of Phototools snapshot upload: transmits the encoded ISO 15444-1
    /// `.j2c` codestream bytes once to the one-time `uploaderURL` returned by Step 1.
    func confirmSnapshotUpload(
        uploaderURL: URL,
        j2kBytes: Data,
        width: Int,
        height: Int,
        urlSession: URLSession = .shared
    ) async throws -> SnapshotConfirmServerResponse {
        guard hasActiveSession else {
            throw SnapshotUploadError.notConnected
        }
        guard SnapshotCaptureLogic.isValidJ2kPayload(bytes: j2kBytes, width: width, height: height) else {
            throw SnapshotUploadError.invalidJ2kPayload
        }
        var httpRequest = URLRequest(url: uploaderURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(SnapshotLlsdCodec.octetStreamContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = j2kBytes

        let (data, response) = try await urlSession.data(for: httpRequest)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ... 299).contains(status) else {
            throw SnapshotUploadError.httpStatus(status)
        }
        return try SnapshotLlsdCodec.parseConfirmResponse(data).get()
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

    // MARK: - SSA Shape Studio & Manual Rebake

    /// Returns the currently worn Shape entry (`slot == .shape`), falling
    /// back to any shape link inside the Current Outfit Folder if
    /// `wornBySlot` has not yet been populated from UDP.
    func wornShapeEntry() -> WearableResolutionPolicy.Worn? {
        if let direct = wearablesController.wornBySlot[.shape] {
            return direct
        }
        guard let cofId = inventorySnapshot.currentOutfitFolderId(),
              let cofItems = inventorySnapshot.items[cofId] else {
            return nil
        }
        let policyInv = inventorySnapshot.toWearablePolicyInventory()
        for entry in cofItems {
            let resolved = inventorySnapshot.resolveLinkedItem(entry)
            let slot = WearableResolutionPolicy.resolveWearableSlot(
                entry.toWearablePolicyItem(),
                inventory: policyInv,
                worn: wearablesController.wornSorted
            )
            if slot == .shape {
                return WearableResolutionPolicy.Worn(
                    slot: .shape,
                    itemId: resolved.id,
                    assetId: resolved.assetId ?? WearablesController.nullUUID,
                    name: WearableResolutionPolicy.isBlank(resolved.name) ? entry.name : resolved.name
                )
            }
        }
        return nil
    }

    /// Resolves the `InventoryItemInfo` for the currently worn Shape, if loaded.
    func wornShapeInventoryItem() -> InventoryItemInfo? {
        guard let worn = wornShapeEntry() else { return nil }
        return inventorySnapshot.findItem(id: worn.itemId)
    }

    /// True when the worn shape item is loaded in inventory and its
    /// effective permissions (`ownerMask & baseMask`) allow modification.
    var canModifyWornShape: Bool {
        guard let item = wornShapeInventoryItem() else { return false }
        return SsaShapeSaveBakePolicy.canModify(
            ownerMask: item.ownerMask,
            baseMask: item.baseMask
        )
    }

    /// Evaluates the RLVa triple gate for shape editing.
    var rlvaBlocksShapeEdit: Bool {
        let canAddGlobal = canAddOutfit(layer: nil)
        let canRemoveGlobal = canRemoveOutfit(layer: nil)
        let canModifyOutfit = AgentWearablesFoundationPolicy.canModifyOutfit(
            canAdd: canAddGlobal,
            canRemove: canRemoveGlobal
        )
        let shapeLayer = WearableResolutionPolicy.Slot.shape.rlvaLayerName
        return BodyShapeEditorPolicy.rlvaBlocksShape(
            canModifyOutfit: canModifyOutfit,
            canAddShape: canAddOutfit(layer: shapeLayer),
            canRemoveShape: canRemoveOutfit(layer: shapeLayer)
        )
    }

    /// Current COF folder version (used by `UpdateAvatarAppearance`).
    var currentOutfitFolderVersion: Int {
        guard let cofId = inventorySnapshot.currentOutfitFolderId(),
              let folder = inventorySnapshot.folders[cofId] else {
            return 0
        }
        return folder.version
    }

    /// Fetches and parses the currently worn shape asset via `ViewerAsset`
    /// (`bodypart_id=<assetId>`).
    func fetchWornShapeAsset(assetId: UUID) async -> SsaParsedWearableAsset? {
        guard hasActiveSession else { return nil }
        return await shapeSyncCoordinator.fetchWornShapeAsset(
            viewerAssetCapUrl: viewerAssetCapUrl,
            assetId: assetId
        )
    }

    /// Saves edited shape parameters in-place (`UpdateAgentInventory`) or
    /// as a new wearable (`NewFileAgentInventory` + COF link), then bakes
    /// appearance via `UpdateAvatarAppearance`.
    @discardableResult
    func saveEditedShape(
        editedParams: [Int: Float],
        saveAsNew: Bool,
        newShapeName: String? = nil,
        newShapeDescription: String? = nil,
        existingAsset: SsaParsedWearableAsset? = nil,
        existingFetchFailed: Bool = false
    ) async -> SsaShapeSaveOutcome {
        lastAppearanceSyncRetry = .save(
            editedParams: editedParams,
            saveAsNew: saveAsNew,
            newShapeName: newShapeName,
            newShapeDescription: newShapeDescription,
            existingAsset: existingAsset,
            existingFetchFailed: existingFetchFailed
        )

        let worn = wornShapeEntry()
        let invItem = wornShapeInventoryItem()
        let ownerIdString = (selfId ?? WearablesController.nullUUID).uuidString.lowercased()
        let creatorIdString = (invItem?.creatorId ?? selfId ?? WearablesController.nullUUID).uuidString.lowercased()
        let bodyPartsFolderId = inventorySnapshot.bodyPartsFolderId() ?? inventorySnapshot.rootId

        let request = SsaShapeSaveRequest(
            editedParams: editedParams,
            saveAsNew: saveAsNew,
            newShapeName: newShapeName,
            newShapeDescription: newShapeDescription,
            existingAsset: existingAsset,
            existingFetchFailed: existingFetchFailed,
            wornItemId: worn?.itemId,
            wornItemName: invItem?.name ?? worn?.name,
            wornItemKnown: invItem != nil,
            wornItemCanModify: invItem.map {
                SsaShapeSaveBakePolicy.canModify(ownerMask: $0.ownerMask, baseMask: $0.baseMask)
            } ?? false,
            bodyPartsFolderId: bodyPartsFolderId,
            cofVersion: currentOutfitFolderVersion,
            ownerId: ownerIdString,
            creatorId: creatorIdString,
            rlvaBlocked: rlvaBlocksShapeEdit
        )

        let outcome = await shapeSyncCoordinator.saveShape(
            request: request,
            connected: hasActiveSession,
            capabilities: capabilities,
            supportsLiveWearablePackets: supportsLiveWearablePackets,
            onLinkNewShapeToCof: { [weak self] itemId, assetId, name, desc in
                await self?.wearablesController.linkAndWearSavedShape(
                    itemId: itemId,
                    assetId: assetId,
                    name: name,
                    description: desc
                )
            }
        )

        if outcome.state == SsaShapeSaveBakePolicy.bakeAfterUploadFailed {
            // Upload succeeded; tapping Retry should only re-request the bake.
            lastAppearanceSyncRetry = .rebake
        }
        return outcome
    }

    /// Triggers a manual Server-Side Appearance rebake via `UpdateAvatarAppearance`.
    @discardableResult
    func requestManualRebake() async -> SsaAppearanceSyncState {
        lastAppearanceSyncRetry = .rebake
        return await shapeSyncCoordinator.requestManualRebake(
            connected: hasActiveSession,
            capabilities: capabilities,
            cofVersion: currentOutfitFolderVersion
        )
    }

    /// Retries the most recent failed save or manual rebake.
    func retryLastAppearanceSync() async {
        switch lastAppearanceSyncRetry {
        case .rebake, .none:
            _ = await requestManualRebake()
        case .save(
            let editedParams,
            let saveAsNew,
            let newShapeName,
            let newShapeDescription,
            let existingAsset,
            let existingFetchFailed
        ):
            _ = await saveEditedShape(
                editedParams: editedParams,
                saveAsNew: saveAsNew,
                newShapeName: newShapeName,
                newShapeDescription: newShapeDescription,
                existingAsset: existingAsset,
                existingFetchFailed: existingFetchFailed
            )
        }
    }

    /// Clears non-active appearance sync banners (`idle`/`succeeded`/`failed`).
    func clearAppearanceSyncStatus() {
        shapeSyncCoordinator.clearStatus()
    }

    /// Cancels any active upload/bake task and resets `appearanceSyncState`
    /// to `.idle` on disconnect, logout, or app backgrounding.
    func cancelAppearanceSyncForLifecycleBoundary() {
        lastAppearanceSyncRetry = nil
        shapeSyncCoordinator.cancelForLifecycleBoundary()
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
        rlvaRestrictions.clearAll()
        rlvaOutfitGateBox.update(rlvaRestrictions)
        wearablesController.resetForDisconnect()
        cancelAppearanceSyncForLifecycleBoundary()
        inventoryFavouritesAccount = nil
        inventoryFavouriteIds = []
        unpackProgress = .idle
        baseCapabilities = .none
        objectPropertiesByLocalId = [:]
        taskInventoryByLocalId = [:]
        textureFetchSource.clearAll()
    }
}

// MARK: - WearablesTransport conformance

extension CommerceInventoryStore: WearablesTransport {
    var isConnected: Bool {
        hasActiveSession
    }

    var hasCircuit: Bool {
        hasActiveSession && (onHasLiveWearableCircuit?() ?? true)
    }

    /// True when connected with an active `ViewerSession` circuit wired to
    /// `linkpoint-base` wearable verbs (`requestAgentWearables`,
    /// `wearInventoryItem`, `takeOffWearable`, `detachInventoryItem`,
    /// `attachInventoryItem`, `wearOutfitFolder`).
    var supportsLiveWearablePackets: Bool {
        hasActiveSession && (onHasLiveWearableCircuit?() ?? (onSendAgentWearablesRequest != nil))
    }

    var delegatesMutationsToSession: Bool {
        supportsLiveWearablePackets && onWearInventoryItem != nil
    }

    var currentInventorySnapshot: InventorySnapshot {
        inventorySnapshot
    }

    func canAddOutfit(layer: String?) -> Bool {
        rlvaRestrictions.canAddOutfit(layer: layer)
    }

    func canRemoveOutfit(layer: String?) -> Bool {
        rlvaRestrictions.canRemoveOutfit(layer: layer)
    }

    func canDetach(itemId: UUID) -> Bool {
        rlvaRestrictions.canDetach(itemId: itemId)
    }

    func sendAgentWearablesRequest() async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return onSendAgentWearablesRequest?() ?? false
    }

    /// Client must NEVER send `AgentWearablesUpdate` on the wire (Trusted
    /// server-to-client message per `AppearanceWire148Policy`).
    func sendAgentWearablesUpdate(
        serial: Int64,
        wearables: [WearableResolutionPolicy.Worn]
    ) async -> Bool {
        _ = (serial, wearables)
        return false
    }

    func sendAgentIsNowWearing(
        wearables: [WearableResolutionPolicy.Worn]
    ) async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return onSendAgentIsNowWearing?(wearables) ?? false
    }

    func sendAgentSetAppearance() async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return onSendAgentSetAppearance?() ?? false
    }

    func rezSingleAttachmentFromInv(
        itemId: UUID,
        name: String,
        description: String,
        attachPoint: Int
    ) async -> Bool {
        _ = (name, description)
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return onAttachInventoryItemLive?(itemId, attachPoint) ?? false
    }

    func detachObject(itemId: UUID) async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return onDetachInventoryItem?(itemId) ?? false
    }

    func sessionWearInventoryItem(itemId: UUID) async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return onWearInventoryItem?(itemId) ?? false
    }

    func sessionTakeOffWearable(slotCode: Int) async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return onTakeOffWearable?(slotCode) ?? false
    }

    func sessionDetachInventoryItem(itemId: UUID) async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return onDetachInventoryItem?(itemId) ?? false
    }

    func sessionAttachInventoryItem(itemId: UUID, attachPoint: Int) async -> Bool {
        guard supportsLiveWearablePackets, hasCircuit else { return false }
        return onAttachInventoryItemLive?(itemId, attachPoint) ?? false
    }

    func sessionWearOutfitFolder(folderId: UUID, replace: Bool) async -> Int {
        guard supportsLiveWearablePackets, hasCircuit else { return 0 }
        return onWearOutfitFolder?(folderId, replace) ?? 0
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
                udpSent: false, returnedIdParses: false
            )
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
            let ok = (200 ... 299).contains(status)
            let extracted = Self.extractAisLinkUUID(from: data)
            let outcome = AgentWearablesCofSyncPolicy.createLinkOutcome(
                aisSucceeded: ok,
                aisIdExtracted: extracted != nil,
                udpSent: false,
                returnedIdParses: true
            )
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

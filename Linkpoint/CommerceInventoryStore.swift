// CommerceInventoryStore.swift — @MainActor @Observable domain store for
// L$ balance & payments, inventory snapshot & favourites, notecards,
// unpack progress, gestures/animations/landmarks, and asset uploads.

import Foundation
import Observation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(UIKit)
    import UIKit
#endif

/// Pure-Swift projection of one item inside an in-world object's task inventory.
struct TaskInventoryEntry: Identifiable, Equatable {
    let id: UUID
    let name: String
    let assetType: Int
    let canCopy: Bool
    let isScript: Bool
    let assetId: UUID?
    let ownerMask: Int64

    init(
        id: UUID,
        name: String,
        assetType: Int,
        canCopy: Bool,
        isScript: Bool,
        assetId: UUID? = nil,
        ownerMask: Int64 = 0x7FFF_FFFF
    ) {
        self.id = id
        self.name = name
        self.assetType = assetType
        self.canCopy = canCopy
        self.isScript = isScript
        self.assetId = assetId
        self.ownerMask = ownerMask
    }
}

/// Configurable polling & spacing timings for `CommerceInventoryStore.unpackBoxItem`
/// (production defaults match `SafeUnpackPolicy` and Android `ViewerHost.unpackBoxItem`).
struct UnpackTimingConfig: Equatable {
    var rezPollIntervalMs: Int = 250
    var rezTimeoutMs: Int = 8_000
    var taskInventoryPollIntervalMs: Int = 250
    var taskInventoryTimeoutMs: Int = 8_000
    var copySpacingMs: Int = SafeUnpackPolicy.copySpacingMs
    var verifyPollMs: Int = SafeUnpackPolicy.verifyPollMs
    var verifyDeadlineMs: Int = SafeUnpackPolicy.verifyDeadlineMs
}

/// Typed errors thrown by `CommerceInventoryStore.giveInventoryItem(item:recipientId:)`.
enum InventoryGiveError: LocalizedError, Equatable {
    case denied(InventoryGiveDenial)
    case sendFailed
    case cancelled

    var errorDescription: String? {
        switch self {
        case .denied(.notConnected):
            return "Connect to Second Life before giving inventory items."
        case .denied(.invalidRecipient):
            return "Select a valid resident recipient."
        case .denied(.selfRecipient):
            return "You cannot give an item to yourself."
        case .denied(.isLink):
            return "Inventory links cannot be given to another resident."
        case .denied(.noTransferPermission):
            return "This item does not have transfer permission."
        case .denied(.inTrash):
            return "Move this item out of Trash before giving it."
        case .sendFailed:
            return "Could not send the inventory offer to the simulator."
        case .cancelled:
            return "Inventory transfer was cancelled because the session became inactive."
        }
    }
}

/// Typed errors thrown by `CommerceInventoryStore.giveInventoryFolder(folder:recipientId:)`.
enum InventoryShareFolderError: LocalizedError, Equatable {
    case notConnected
    case invalidRecipient
    case selfRecipient
    case blocked(InventorySharePickerBlockedReason)
    case unloadedSubtree

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Connect to Second Life before sharing inventory folders."
        case .invalidRecipient:
            return "Select a valid resident recipient."
        case .selfRecipient:
            return "You cannot share a folder with yourself."
        case .blocked(let reason):
            return reason.message
        case .unloadedSubtree:
            return "Subfolders are still loading. Try again once the folder finishes loading."
        }
    }
}

@MainActor
@Observable
final class CommerceInventoryStore {
    // MARK: - L$ Payments State (mirror cycle 77)

    private(set) var lindenBalance: Int?
    private(set) var paymentNotices: [PaymentNotice] = []
    /// Per-account persisted outgoing L$ spend ledger hydrated on
    /// `bindSession` and preserved across `clearPaymentState()`.
    private(set) var persistedSpendLedger: [LindenSpendLedgerEntry] = []
    private(set) var paymentTarget: PaymentTarget?

    /// Outgoing L$ ledger projected into `PaymentNotice` records for
    /// `LindenSpendGuardrailEvaluator` across payment and object-buy sheets.
    var spendGuardrailLedger: [PaymentNotice] {
        persistedSpendLedger.map { $0.toPaymentNotice() }
    }

    /// Cumulative outgoing non-failed L$ spend for today in `timeZone`.
    func todaySpendOutflowLinden(
        nowMs: Int64? = nil,
        timeZone: TimeZone = .current
    ) -> Int {
        LindenSpendGuardrailEvaluator.computeTodayOutflow(
            notices: spendGuardrailLedger,
            nowMs: nowMs ?? spendLedgerClockMs(),
            timeZone: timeZone
        )
    }

    private(set) var selfId: UUID?
    private(set) var activeSessionId: UUID?
    private(set) var activeGridKey: String?
    /// Bounded recent self-avatar animation history (up to 100 entries, newest-first)
    /// for the docked Animation Explorer panel.
    private(set) var recentSelfAnimations: [AnimationExplorerHistoryEntry] = []
    /// Decoded `.anim` `basePriority` cache keyed by animation asset UUID.
    private(set) var animationPrioritiesById: [UUID: Int] = [:]
    /// Monotonic revision bumped whenever Animation Explorer metadata refreshes.
    private(set) var animationExplorerRevision: Int = 0
    @ObservationIgnored private var selfAnimationHistoryStore = AnimationExplorerHistoryStore()
    /// Validated HTTPS currency purchase URL for the active grid
    /// (`agni` / `aditi` -> LindeX; `nil` on custom/OpenSim grids unless
    /// explicitly configured with a valid HTTPS URL). Cleared on logout.
    private(set) var buyCurrencyUrl: URL?
    /// Validated HTTPS Marketplace URL for the active grid
    /// (`agni` / `aditi` -> `https://marketplace.secondlife.com/`; `nil` on
    /// custom/OpenSim grids unless explicitly configured with a valid HTTPS URL).
    /// Cleared on logout.
    private(set) var marketplaceUrl: URL?
    /// Merchant account status for the Second Life Marketplace (SLM) API.
    /// Cleared on disconnect/logout via `clearPaymentState()`.
    private(set) var marketplaceMerchantStatus: MarketplaceMerchantStatus = .unknown
    /// Cached SLM listings keyed by listing folder UUID (`FT_MARKETPLACE_LISTINGS` child).
    /// Cleared on disconnect/logout via `clearPaymentState()`.
    private(set) var marketplaceListingsByFolderId: [UUID: MarketplaceListingTuple] = [:]
    /// True while an SLM API sync or mutation is in flight.
    private(set) var isSyncingMarketplaceListings: Bool = false
    /// Most recent SLM API error message for UI display.
    private(set) var marketplaceSyncError: String?
    /// Most recent pre-activation validation result for UI display.
    private(set) var lastMarketplaceValidation: MarketplaceValidationResult?
    /// Optional test transport override for SLM API requests.
    @ObservationIgnored var onPerformMarketplaceSlmRequest: ((URLRequest) async throws -> (Data, URLResponse))?
    @ObservationIgnored var lindeXQuoteService = LindeXQuoteService()
    /// Maintainer override for Agni/Aditi live L$ transfers. Defaults to
    /// `LindenTransferGridPolicy.defaultMaintainerLiveTransfersEnabled`
    /// (`false` unless built with `LINKPOINT_ENABLE_LIVE_LINDEN_TRANSFERS`).
    /// Tracked (cycle 616, G-615-2 audit): a UI/policy gate flag
    /// read by payment surfaces; ignored storage would leave
    /// readers stale if the flag is toggled at runtime.
    var maintainerLiveTransfersEnabled: Bool =
        LindenTransferGridPolicy.defaultMaintainerLiveTransfersEnabled

    /// True when live L$ transfers are permitted for `activeGridKey` under
    /// `LindenTransferGridPolicy` (OpenSim and local/test grids by default;
    /// Second Life grids require `maintainerLiveTransfersEnabled`).
    var canSendLiveLindenTransfer: Bool {
        LindenTransferGridPolicy.allowsLiveTransfer(
            gridKey: activeGridKey,
            maintainerFlagEnabled: maintainerLiveTransfersEnabled
        )
    }

    private(set) var objectPropertiesById: [UUID: ObjectSaleMetadata] = [:]
    private(set) var taskInventoryByObjectId: [UUID: [ShoppingTaskItem]] = [:]
    /// Session-scoped clipboard for Build Studio Legacy Texture parameters across prims/faces.
    var copiedLegacyTexture: BuildStudioLegacyTextureClipboard?

    // MARK: - Inventory State (mirror cycle 83 & 140)

    private(set) var inventorySnapshot = InventorySnapshot()
    private(set) var inventoryRevision: UInt64 = 0
    @ObservationIgnored private var folderThumbnailOverlay: [UUID: UUID?] = [:]
    @ObservationIgnored private var itemThumbnailOverlay: [UUID: UUID?] = [:]
    @ObservationIgnored private var hydratedThumbnailFolderIds: Set<UUID> = []
    var currentInventoryFolderId: UUID?
    private(set) var focusedInventoryPaneId: UUID?

    func setFocusedInventoryPane(_ paneId: UUID, folderId: UUID?) {
        focusedInventoryPaneId = paneId
        currentInventoryFolderId = folderId
    }

    func updateInventoryFolderIfFocused(paneId: UUID, folderId: UUID?) {
        if focusedInventoryPaneId == nil || focusedInventoryPaneId == paneId {
            focusedInventoryPaneId = paneId
            currentInventoryFolderId = folderId
        }
    }

    private(set) var activeGestureIds: Set<UUID> = []
    private(set) var gestureMetadataByItemId: [UUID: GestureListMetadata] = [:]
    private(set) var inventoryFavouriteIds: Set<UUID> = []
    var unpackProgress: UnpackProgressState = .idle
    /// Wired to the base `ViewerSession.purgeInventoryFolder` verb
    /// (BF-83-1: AIS3 DELETE `category/{id}/children`, else UDP
    /// `PurgeInventoryDescendents`). Enables Empty Trash in `InventoryView`.
    let supportsPurgeInventoryFolder = true
    /// True when `SessionBridge` wired every Quick Unpacker handler
    /// (rez / candidates / task-inventory request+read / folder create /
    /// copyTaskInventoryToFolder / deleteObject — base verbs landed in
    /// linkpoint-base 4fa5741c, closing D342.1). Gates `Unpack Box` in
    /// `InventoryView`; unwired stores keep the honest pending error.
    var supportsQuickUnpack: Bool {
        let hasTaskInventoryRead = (onRequestTaskInventory != nil && onTaskInventoryItems != nil)
            || taskInventoryGateway.capabilityStatus == .available
        return onRezInventoryItem != nil
            && onRezzedObjectCandidates != nil
            && hasTaskInventoryRead
            && onCreateInventoryFolderReturningId != nil
            && (onCopyTaskInventoryToFolder != nil || taskInventoryGateway.capabilityStatus == .available)
            && onDeleteObject != nil
    }

    /// True when connected and the region advertises `UpdateNotecardAgentInventory`.
    /// Gates notecard editing UI in `InventoryView` so unavailable edit flows
    /// stay hidden.
    var supportsNotecardEditing: Bool {
        hasUpdateNotecardCapability
    }

    /// Gates Unpack Box UI in `InventoryView` alongside `supportsQuickUnpack`
    /// so unavailable unpack flows stay hidden.
    var supportsBoxUnpacking: Bool {
        supportsQuickUnpack
    }

    /// True when `SessionBridge` wires `onGiveInventoryItem` to `linkpoint-base`'s
    /// `ViewerSession.giveInventoryItem` verb (`ImprovedInstantMessage` dialog 4).
    /// Remains `false` on unwired stores so UI surfaces an honest capability notice.
    var supportsGiveInventoryItem: Bool {
        onGiveInventoryItem != nil
    }

    /// `linkpoint-base` does not yet export batched `FetchInventoryDescendents2`
    /// multi-folder requests (U-67). Single-folder fetches remain active.
    let supportsBatchFetchInventoryDescendents = false
    /// True when connected on an SSA-capable region that advertises
    /// `UpdateAvatarAppearance` alongside at least one wearable upload
    /// capability (`UpdateAgentInventory` or `NewFileAgentInventory`).
    /// Gates Body Shape persistence in `OutfitsView`.
    var supportsBodyShapeSave: Bool {
        hasActiveSession
            && hasUpdateAvatarAppearanceCapability
            && (hasUpdateAgentInventoryCapability || hasNewFileAgentInventoryCapability)
    }

    /// Draft 249-byte visual parameter array published while `ShapeStudioSheet`
    /// is open for live client-side 3D preview on the self avatar. `nil` when
    /// no draft preview is active.
    private(set) var liveShapePreviewVisualParams: [UInt8]?

    /// Epoch second when the current session bound, used by
    /// `InventoryRecentGivePolicy.recentItems` for the `.sinceLogin` window.
    /// Cleared on logout so a disconnected session never fakes a login cutoff.
    private(set) var sessionLoginEpochSec: Int64?

    /// Persisted last-logoff epoch second for the bound account
    /// (session 1837), loaded on bind and re-stamped on logout.
    /// The Since Logoff date-filter anchor; nil until the account
    /// has logged out once on this install.
    private(set) var lastLogoffEpochSec: Int64?

    /// Runtime capability flags probed on `linkpoint_base` (Requirement 7).
    private(set) var baseCapabilities: LinkpointBaseCapabilities = .none
    /// Cached object metadata keyed by region local ID (Slice 1).
    private(set) var objectPropertiesByLocalId: [Int64: WorldObjectMetadata] = [:]
    /// Cached task inventory items keyed by region local ID (Slice 1).
    private(set) var taskInventoryByLocalId: [Int64: [ShoppingTaskItem]] = [:]
    /// Cached `ObjectMedia` snapshots keyed by object UUID.
    private(set) var objectMediaById: [UUID: ObjectMediaSnapshot] = [:]
    /// In-flight `ObjectMedia` fetch UUIDs for deduplication.
    private(set) var objectMediaLoadingIds: Set<UUID> = []

    static var giveInventoryCapabilityNotice: String {
        L10n.Shell.InventoryExt.giveItemUnavailable.localized(in: .current)
    }

    static var bodyShapeCapabilityNotice: String {
        L10n.Shell.Outfits.bodyShapeSaveUnavailable.localized(in: .current)
    }

    /// Single-source wearables & COF coordinator shared by
    /// `OutfitsView` and `InventoryView`. Holds `self` weakly via
    /// `WearablesTransport` so there is no retain cycle.
    @ObservationIgnored lazy var wearablesController: WearablesController = WearablesController(transport: self)

    /// Opt-in RLVa restriction state (defaults to `enabled = false`, allow-all).
    /// Mirrored into `rlvaOutfitGateBox` for thread-safe reads by `ViewerSession.outfitRlvaGate`.
    private(set) var rlvaRestrictions = RlvaRestrictionStore()
    @ObservationIgnored let rlvaOutfitGateBox = RlvaOutfitGateBox()
    /// Most recent inline RLVa notice emitted when `sitOnGround`, `sitOnObject`,
    /// or `standUp` is blocked by an active restriction.
    private(set) var rlvaSitBlockedNotice: String?
    /// Invoked whenever `rlvaRestrictions` mutates (owner-say, toggle, emergency clear,
    /// session bind, or logout reset) so `RlvaRuntimeEnforcementCoordinator` stays synced.
    @ObservationIgnored var onRlvaRestrictionsChanged: ((RlvaRestrictionStore) -> Void)?
    /// Returns whether the self avatar is currently seated or ground-sitting.
    @ObservationIgnored var onIsAvatarSeated: (() -> Bool)?
    /// Returns the 3D avatar-to-target distance in meters for `@sittp` evaluation,
    /// or `nil` when unknown (fail-closed under `@sittp`).
    @ObservationIgnored var onAvatarDistanceToObject: ((UUID?, Int64) -> Double?)?

    /// Live Server-Side Appearance (SSA) upload / bake banner state for
    /// `OutfitsView` and `ShapeStudioSheet`.
    private(set) var appearanceSyncState: SsaAppearanceSyncState = .idle

    private enum LastAppearanceSyncRetry {
        case rebake
        case save(
            slot: WearableResolutionPolicy.Slot,
            editedParams: [Int: Float],
            editedTextures: [Int: String],
            saveAsNew: Bool,
            newShapeName: String?,
            newShapeDescription: String?,
            existingAsset: SsaParsedWearableAsset?,
            existingWearable: CanonicalWearable?,
            existingFetchFailed: Bool
        )
    }

    @ObservationIgnored private var lastAppearanceSyncRetry: LastAppearanceSyncRetry?
    @ObservationIgnored private let shapeSyncTransportOverride: (any CapabilityHTTPTransport)?
    @ObservationIgnored private let uploadTransportOverride: (any CapabilityHTTPTransport)?
    @ObservationIgnored private let aisLinkTransportOverride: (any CapabilityHTTPTransport)?
    @ObservationIgnored private let objectPropertiesGateway: any ObjectPropertiesGateway
    @ObservationIgnored private let objectCommerceGateway: any ObjectCommerceGateway
    @ObservationIgnored private let taskInventoryGateway: any TaskInventoryGateway

    @ObservationIgnored lazy var shapeSyncCoordinator: SsaShapeSyncCoordinator = SsaShapeSyncCoordinator(
        transport: shapeSyncTransportOverride,
        endpointSecurityPolicy: endpointSecurityPolicy,
        onStateChanged: { [weak self] nextState in
            self?.appearanceSyncState = nextState
        }
    )

    @ObservationIgnored lazy var capabilityUploadClient: InventoryCapabilityUploadClient = InventoryCapabilityUploadClient(
        transport: uploadTransportOverride,
        endpointSecurityPolicy: endpointSecurityPolicy
    )

    init(
        shapeSyncTransport: (any CapabilityHTTPTransport)? = nil,
        aisLinkTransport: (any CapabilityHTTPTransport)? = nil,
        uploadTransport: (any CapabilityHTTPTransport)? = nil,
        objectPropertiesGateway: any ObjectPropertiesGateway = PendingBaseObjectPropertiesGateway(),
        objectCommerceGateway: any ObjectCommerceGateway = PendingBaseObjectCommerceGateway(),
        taskInventoryGateway: any TaskInventoryGateway = PendingBaseTaskInventoryGateway(),
        outfitLookbookStore: OutfitLookbookStore? = nil
    ) {
        self.outfitLookbookStore = outfitLookbookStore ?? OutfitLookbookStore()
        self.shapeSyncTransportOverride = shapeSyncTransport
        self.aisLinkTransportOverride = aisLinkTransport
        self.uploadTransportOverride = uploadTransport
        self.objectPropertiesGateway = objectPropertiesGateway
        self.objectCommerceGateway = objectCommerceGateway
        self.taskInventoryGateway = taskInventoryGateway
    }

    /// Active grid `EndpointSecurityPolicy` enforced on capability URLs and
    /// redirect-guarded ephemeral HTTP sessions.
    private(set) var endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly

    /// Dedicated ephemeral URLSession holder for notecard fetches so bearer
    /// `ViewerAsset` capability URLs and private notecard payloads stay
    /// out of `URLCache.shared` and persistent cookie storage. Reused
    /// across fetches and invalidated on grid switch, logout, and `deinit`.
    @ObservationIgnored private let notecardSessionHolder = EndpointPolicySessionHolder(policy: .publicOnly)

    /// Dedicated ephemeral URLSession holder for `InventoryAPIv3` and
    /// `NewFileAgentInventory` capability requests.
    @ObservationIgnored private let capabilityHttpSessionHolder = EndpointPolicySessionHolder(policy: .publicOnly)

    /// Optional test hook overriding the HTTP transport for `createInventoryLink`.
    @ObservationIgnored var onPerformInventoryLinkRequest: ((URLRequest) async throws -> (Data, URLResponse))?

    /// Callback consulted before touching the network for texture preview
    /// fetches (wired by `SessionBridge` to `!socialChatStore.textModePreferences.noAssetFetch`).
    @ObservationIgnored var isAssetFetchAllowedProvider: (() -> Bool)?

    /// Callback invoked on `@MainActor` when foreground texture/asset transfers
    /// complete, wired by `SessionBridge` to `networkDataSaverMonitor.recordTraffic(bytes:)`.
    @ObservationIgnored var onNetworkBytesTransferred: ((Int64) -> Void)?

    /// Foreground-only `TextureFetchSource` backed by the reactive
    /// `ViewerAsset` capability and Apple `ImageIO` JPEG 2000 decoding.
    @ObservationIgnored lazy var textureFetchSource: ViewerAssetTextureFetchSource = ViewerAssetTextureFetchSource(
        capabilityUrlProvider: { [weak self] in
            self?.viewerAssetCapUrl
        },
        isAssetFetchAllowed: { [weak self] in
            self?.isAssetFetchAllowedProvider?() ?? true
        },
        policyProvider: { [weak self] in
            self?.endpointSecurityPolicy ?? .publicOnly
        },
        onBytesTransferred: { [weak self] bytes in
            Task { @MainActor [weak self] in
                self?.onNetworkBytesTransferred?(bytes)
            }
        }
    )

    /// Session-scoped client-only local prim texture registry (zero-L$ face preview).
    @ObservationIgnored let localTextureRegistry = LocalTextureRegistry()

    /// Observable revision bumped whenever local textures or face bindings change.
    private(set) var localTextureRevision: Int = 0

    /// Callback invoked on `@MainActor` when local texture UUIDs must be evicted from GPU caches.
    @ObservationIgnored var onLocalTexturesEvicted: ((Set<UUID>) -> Void)?

    /// Callback invoked on `@MainActor` when targeted remote texture UUIDs must be evicted from
    /// render-engine GPU caches, CPU resource pools, and streamers so they immediately re-stream.
    @ObservationIgnored var onTexturesEvicted: ((Set<UUID>) -> Void)?

    /// Callback wired by `WorldViewportHostView` to collect refreshable texture UUIDs for a live
    /// scene prim (or a single face when `faceIndex >= 0`).
    @ObservationIgnored var onCollectPrimTextureIds: ((_ localId: Int64, _ faceIndex: Int?) -> Set<UUID>)?

    /// Callback wired by `WorldViewportHostView` to collect refreshable texture UUIDs for the
    /// signed-in avatar's baked layers and worn attachments.
    @ObservationIgnored var onCollectSelfAvatarTextureIds: (() -> Set<UUID>)?

    /// Outcome returned by `refreshTextures(_:)` and `refreshSelfAvatarTextures()`.
    enum TextureRefreshOutcome: Equatable {
        case refreshed(count: Int)
        case noTextures
        case assetFetchDisabled
    }

    /// Evicts only the specified non-local texture UUIDs from `textureFetchSource` and triggers
    /// `WorldRenderEngine.evictTextures(_:)` via `onTexturesEvicted` so Metal/Filament drop GPU
    /// handles and immediately re-stream the target textures.
    @discardableResult
    func refreshTextures(_ ids: Set<UUID>) -> TextureRefreshOutcome {
        let targetIds = WorldTextureRefreshCollector.filterRefreshableTextureIds(ids)
        guard !targetIds.isEmpty else {
            return .noTextures
        }
        guard isAssetFetchAllowedProvider?() ?? true else {
            return .assetFetchDisabled
        }
        textureFetchSource.invalidate(ids: targetIds)
        if let onTexturesEvicted {
            onTexturesEvicted(targetIds)
        } else {
            onLocalTexturesEvicted?(targetIds)
        }
        return .refreshed(count: targetIds.count)
    }

    /// Evicts and re-fetches baked and worn-attachment textures for the signed-in avatar.
    @discardableResult
    func refreshSelfAvatarTextures() -> TextureRefreshOutcome {
        let targetIds = onCollectSelfAvatarTextureIds?() ?? []
        return refreshTextures(targetIds)
    }

    /// Callback invoked on `@MainActor` when a prim face's displayed texture UUID changes locally.
    @ObservationIgnored var onApplyLocalFaceTexture: ((Int64, Int, UUID) -> Void)?

    /// Callback invoked on `@MainActor` when client-only self-avatar BoM overrides change or hot-reload.
    @ObservationIgnored var onLocalBomAppearanceChanged: (() -> Void)?

    /// `TextureFetchSource` decorator wrapping `textureFetchSource` with `localTextureRegistry`
    /// so Filament, Metal, and RealityKit resolve local textures automatically without network I/O.
    @ObservationIgnored lazy var effectiveTextureFetchSource: LocalOverrideTextureFetchSource =
        LocalOverrideTextureFetchSource(
            wrapped: textureFetchSource,
            registry: localTextureRegistry
        )

    /// Register a local texture in `localTextureRegistry`, evicting oldest GPU textures if cap exceeded.
    @discardableResult
    func registerLocalTexture(
        displayName: String,
        width: Int,
        height: Int,
        rgbaBytes: Data,
        hasAlpha: Bool,
        pngBytes: Data = Data()
    ) -> LocalTextureRegistrationResult? {
        guard let result = localTextureRegistry.register(
            displayName: displayName,
            width: width,
            height: height,
            rgbaBytes: rgbaBytes,
            hasAlpha: hasAlpha,
            pngBytes: pngBytes
        ) else {
            return nil
        }
        localTextureRevision &+= 1
        if !result.evictedTextureIds.isEmpty {
            onLocalTexturesEvicted?(Set(result.evictedTextureIds))
        }
        for restore in result.faceRestores {
            onApplyLocalFaceTexture?(restore.localId, restore.faceIndex, restore.originalServerTextureId)
        }
        if !result.clearedBomSlots.isEmpty {
            onLocalBomAppearanceChanged?()
        }
        return result
    }

    /// Replace an existing synthetic local texture's RGBA8/PNG bytes in place without minting a new
    /// synthetic UUID, evict only the updated synthetic UUID (plus any budget-evicted entries) across
    /// active render backends, and trigger a self-avatar appearance refresh when bound to BoM channels.
    @discardableResult
    func hotReloadLocalTexture(
        localTextureId: UUID,
        width: Int,
        height: Int,
        rgbaBytes: Data,
        hasAlpha: Bool,
        pngBytes: Data = Data()
    ) -> LocalTextureEntry? {
        guard let result = localTextureRegistry.updatePixels(
            localTextureId: localTextureId,
            width: width,
            height: height,
            rgbaBytes: rgbaBytes,
            hasAlpha: hasAlpha,
            pngBytes: pngBytes
        ) else {
            return nil
        }
        localTextureRevision &+= 1
        var evicted = Set(result.evictedTextureIds)
        evicted.insert(result.entry.id)
        onLocalTexturesEvicted?(evicted)
        for restore in result.faceRestores {
            onApplyLocalFaceTexture?(restore.localId, restore.faceIndex, restore.originalServerTextureId)
        }
        if !localTextureRegistry.bomBindingsForTexture(result.entry.id).isEmpty
            || !result.clearedBomSlots.isEmpty {
            onLocalBomAppearanceChanged?()
        }
        return result.entry
    }

    /// Bind a client-only local texture preview to one of the self avatar's 11 Bakes on Mesh
    /// channels without mutating server-baked UUIDs or sending simulator packets.
    @discardableResult
    func applyLocalBomOverride(
        bakedSlot: Int,
        localTextureId: UUID
    ) -> Bool {
        guard localTextureRegistry.bindBomChannel(
            bakedSlot: bakedSlot,
            localTextureId: localTextureId
        ) else {
            return false
        }
        localTextureRevision &+= 1
        onLocalBomAppearanceChanged?()
        return true
    }

    /// Clear a client-only Bakes on Mesh preview override on `bakedSlot` and refresh self-avatar appearance.
    @discardableResult
    func clearLocalBomOverride(bakedSlot: Int) -> Bool {
        let previousLocalId = localTextureRegistry.bomBindingForSlot(bakedSlot)?.localTextureId
        guard localTextureRegistry.unbindBomChannel(bakedSlot: bakedSlot) else {
            return false
        }
        localTextureRevision &+= 1
        onLocalBomAppearanceChanged?()
        if let previousLocalId,
           localTextureRegistry.bindingsForTexture(previousLocalId).isEmpty,
           localTextureRegistry.bomBindingsForTexture(previousLocalId).isEmpty {
            onLocalTexturesEvicted?([previousLocalId])
        }
        return true
    }

    /// Bind a registered local texture onto `(localId, faceIndex)` locally without sending `ObjectImage`.
    @discardableResult
    func applyLocalTextureToFace(
        localId: Int64,
        faceIndex: Int,
        localTextureId: UUID,
        originalServerTextureId: UUID
    ) -> Bool {
        let bound = localTextureRegistry.bindFace(
            localId: localId,
            faceIndex: faceIndex,
            localTextureId: localTextureId,
            originalServerTextureId: originalServerTextureId
        )
        guard bound else { return false }
        localTextureRevision &+= 1
        onApplyLocalFaceTexture?(localId, faceIndex, localTextureId)
        return true
    }

    /// Revert `(localId, faceIndex)` back to its original server texture UUID and evict unused local GPU texture.
    @discardableResult
    func revertLocalTextureFace(localId: Int64, faceIndex: Int) -> UUID? {
        let previousLocalId = localTextureRegistry.bindingForFace(localId: localId, faceIndex: faceIndex)?.localTextureId
        guard let originalServerId = localTextureRegistry.unbindFace(localId: localId, faceIndex: faceIndex) else {
            return nil
        }
        localTextureRevision &+= 1
        onApplyLocalFaceTexture?(localId, faceIndex, originalServerId)
        if let previousLocalId,
           localTextureRegistry.bindingsForTexture(previousLocalId).isEmpty,
           localTextureRegistry.bomBindingsForTexture(previousLocalId).isEmpty {
            onLocalTexturesEvicted?([previousLocalId])
        }
        return originalServerId
    }

    /// Remove a local texture from the session registry, restoring any bound faces/BoM slots and evicting its GPU texture.
    func removeLocalTexture(_ localTextureId: UUID) {
        let hadBomBindings = !localTextureRegistry.bomBindingsForTexture(localTextureId).isEmpty
        let restores = localTextureRegistry.removeTexture(localTextureId)
        localTextureRevision &+= 1
        for restore in restores {
            onApplyLocalFaceTexture?(restore.localId, restore.faceIndex, restore.originalServerTextureId)
        }
        onLocalTexturesEvicted?([localTextureId])
        if hadBomBindings {
            onLocalBomAppearanceChanged?()
        }
    }

    /// Promote a local texture to a confirmed server asset UUID after Upload Studio succeeds.
    @discardableResult
    func promoteLocalTexture(
        _ localTextureId: UUID,
        toServerAssetId serverAssetId: UUID
    ) -> [LocalTextureFacePromotion] {
        // Session 1839: a refused promotion (server id in
        // the synthetic local namespace) or an unknown /
        // already-trimmed local id must be a no-op. The
        // registry keeps the entry and bindings on refusal,
        // so evicting the GPU texture here would break a
        // still-live preview, and the revision bump would
        // claim a change that never happened.
        let hadBomBindings = !localTextureRegistry.bomBindingsForTexture(localTextureId).isEmpty
        guard !LocalTextureRegistry.isLocalTextureId(serverAssetId),
              localTextureRegistry.entry(for: localTextureId) != nil
                || !localTextureRegistry.bindingsForTexture(localTextureId).isEmpty
                || hadBomBindings
        else { return [] }
        let promotions = localTextureRegistry.promoteTexture(localTextureId, toServerAssetId: serverAssetId)
        localTextureRevision &+= 1
        for promotion in promotions {
            onApplyLocalFaceTexture?(promotion.localId, promotion.faceIndex, promotion.serverAssetId)
        }
        onLocalTexturesEvicted?([localTextureId])
        if hadBomBindings {
            onLocalBomAppearanceChanged?()
        }
        return promotions
    }

    /// Clear all session-scoped local textures and BoM overrides and evict them from active renderers (region change / logout / disconnect).
    func clearLocalTexturesForSessionReset() {
        let hadBomBindings = !localTextureRegistry.activeBomBindings.isEmpty
        let clearedIds = localTextureRegistry.clear()
        if !clearedIds.isEmpty || hadBomBindings {
            localTextureRevision &+= 1
            if !clearedIds.isEmpty {
                onLocalTexturesEvicted?(clearedIds)
            }
            if hadBomBindings {
                onLocalBomAppearanceChanged?()
            }
        }
    }

    /// Exposes the active notecard URLSession configuration for unit tests.
    var notecardSessionConfiguration: URLSessionConfiguration {
        notecardSessionHolder.currentConfiguration
    }

    /// Exposes the active notecard URLSession delegate for unit tests.
    var notecardSessionDelegate: URLSessionDelegate? {
        notecardSessionHolder.currentSession.delegate
    }

    /// Exposes the active capability HTTP URLSession configuration for unit tests.
    var capabilitySessionConfiguration: URLSessionConfiguration {
        capabilityHttpSessionHolder.currentConfiguration
    }

    /// Exposes the active capability HTTP URLSession delegate for unit tests.
    var capabilitySessionDelegate: URLSessionDelegate? {
        capabilityHttpSessionHolder.currentSession.delegate
    }

    /// Exposes the ephemeral upload client URLSession configuration for unit tests.
    var uploadSessionConfiguration: URLSessionConfiguration? {
        capabilityUploadClient.sessionConfiguration
    }

    /// Exposes the ephemeral upload client URLSession delegate for unit tests.
    var uploadSessionDelegate: URLSessionDelegate? {
        capabilityUploadClient.sessionDelegate
    }

    /// Exposes the ephemeral shape sync URLSession delegate for unit tests.
    var shapeSyncSessionDelegate: URLSessionDelegate? {
        shapeSyncCoordinator.sessionDelegate
    }

    /// Exposes the active ephemeral asset-upload URLSession configuration for unit tests.
    var assetUploadSessionConfiguration: URLSessionConfiguration {
        capabilityHttpSessionHolder.currentConfiguration
    }

    /// Updates the active grid `EndpointSecurityPolicy` and invalidates prior
    /// sessions if the policy changed.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        endpointSecurityPolicy = policy
        notecardSessionHolder.updatePolicy(policy)
        capabilityHttpSessionHolder.updatePolicy(policy)
        textureFetchSource.updateEndpointSecurityPolicy(policy)
        shapeSyncCoordinator.updateEndpointSecurityPolicy(policy)
        capabilityUploadClient.updateEndpointSecurityPolicy(policy)
        if !capabilities.isEmpty {
            capabilities = policy.filterCapabilityUrls(capabilities)
        }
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

    /// Web Profile / Profile Feed upload endpoint resolved from active session capabilities.
    var webProfileUploadCapabilityUrl: String? {
        SnapshotProfileFeedCodec.resolveEndpointURL(from: capabilities)
    }

    /// True when connected and the session advertises Web Profile upload support.
    var hasWebProfileUploadCapability: Bool {
        guard hasActiveSession else { return false }
        return webProfileUploadCapabilityUrl != nil
    }

    /// Profile Feed snapshot capability URL (`ProfileFeed`, `PostToProfileFeed`, `SnapshotConfig`,
    /// or fallback to Web Profile upload capability).
    var profileFeedCapabilityUrl: String? {
        for key in SnapshotPreviewPolicy.profileFeedCapabilities {
            if let url = capabilities[key], !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return url
            }
        }
        return webProfileUploadCapabilityUrl
    }

    /// The `SendPostcard` capability URL from the reactive `capabilities` StateFlow.
    var sendPostcardCapabilityUrl: String? {
        guard let url = capabilities[SnapshotPreviewPolicy.sendPostcardCapability],
              !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return url
    }

    /// The `ViewerAsset` capability URL from the reactive `capabilities` StateFlow.
    var viewerAssetCapUrl: String? {
        guard let url = capabilities["ViewerAsset"], !url.isEmpty else { return nil }
        return url
    }

    /// The `UpdateNotecardAgentInventory` capability URL from the reactive `capabilities` StateFlow.
    var updateNotecardAgentInventoryCapUrl: String? {
        guard let url = capabilities["UpdateNotecardAgentInventory"], !url.isEmpty else {
            return nil
        }
        return url
    }

    /// True when connected and the region advertises `UpdateNotecardAgentInventory`.
    var hasUpdateNotecardCapability: Bool {
        guard hasActiveSession else { return false }
        return updateNotecardAgentInventoryCapUrl != nil
    }

    /// The `UpdateGestureAgentInventory` capability URL from the reactive `capabilities` StateFlow.
    var updateGestureAgentInventoryCapUrl: String? {
        guard let url = capabilities["UpdateGestureAgentInventory"], !url.isEmpty else {
            return nil
        }
        return url
    }

    /// True when connected and the region advertises `UpdateGestureAgentInventory`.
    var hasUpdateGestureCapability: Bool {
        guard hasActiveSession else { return false }
        return updateGestureAgentInventoryCapUrl != nil
    }

    /// True when the region advertises a non-empty `UpdateAvatarAppearance` SSA capability.
    var hasUpdateAvatarAppearanceCapability: Bool {
        guard let url = capabilities[SsaShapeSaveBakePolicy.ssaCap] else { return false }
        return !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// True when the region advertises a non-empty `UpdateAgentInventory` capability.
    var hasUpdateAgentInventoryCapability: Bool {
        guard let url = capabilities[BodyShapeEditorPolicy.updateAgentInventoryCap] else { return false }
        return !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// True when the region advertises a non-empty `NewFileAgentInventory` capability.
    var hasNewFileAgentInventoryCapability: Bool {
        guard let url = capabilities[SsaShapeSaveBakePolicy.companionCap] else { return false }
        return !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Validated SLM API capability URL (`DirectDelivery` / `Marketplace` / `SLM`),
    /// filtered through `EndpointSecurityPolicy`. Returns `nil` on OpenSim and
    /// non-SLM grids without ever falling back to `secondlife.com`.
    var marketplaceSlmCapUrl: URL? {
        guard hasActiveSession else { return nil }
        return MarketplaceSlmClient.validatedCapabilityURL(
            from: capabilities,
            policy: endpointSecurityPolicy
        )
    }

    /// True when connected and the current grid advertises a valid SLM capability URL.
    var isMarketplaceSlmSupported: Bool {
        marketplaceSlmCapUrl != nil
    }

    /// Active version folder UUIDs for currently listed Marketplace products.
    var activeMarketplaceVersionFolderIds: Set<UUID> {
        Set(
            marketplaceListingsByFolderId.values.compactMap { listing in
                listing.isActive ? listing.versionFolderId : nil
            }
        )
    }

    /// Resolved `FT_MARKETPLACE_LISTINGS` (`53`) folder UUID, if present.
    var marketplaceListingsFolderId: UUID? {
        InventoryTabsPolicy.marketplaceListingsFolderId(inventorySnapshot)
    }

    /// Resolved `FT_OUTBOX` (`51`) folder UUID, if present.
    var marketplaceOutboxFolderId: UUID? {
        InventoryTabsPolicy.outboxFolderId(inventorySnapshot)
    }

    /// The `InventoryAPIv3` capability URL from the reactive `capabilities` StateFlow.
    var inventoryApiV3CapUrl: String? {
        guard let url = capabilities["InventoryAPIv3"], !url.isEmpty else { return nil }
        return url
    }

    /// True when connected and the current grid advertises a valid `InventoryAPIv3`
    /// capability URL for two-way AISv3 thumbnail sync.
    var isAisThumbnailSupported: Bool {
        guard hasActiveSession,
              let cap = inventoryApiV3CapUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cap.isEmpty,
              (try? endpointSecurityPolicy.validateUrl(cap)) != nil else {
            return false
        }
        return true
    }

    /// Bulk inventory transport mode derived from `inventoryApiV3CapUrl`:
    /// `.ais` when the region advertises a non-blank `InventoryAPIv3` capability,
    /// otherwise `.udpFallback` (which paces mutations with the 50 ms UDP throttle).
    var bulkInventoryTransport: InventoryMultiSelectBulkPolicy.Transport {
        guard let url = inventoryApiV3CapUrl,
              !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .udpFallback
        }
        return .ais
    }

    /// True when the outbound inventory share hook is wired for an active session
    /// and single-item, folder, or bulk Share can dispatch.
    var supportsInventoryShare: Bool {
        onShareInventoryTarget != nil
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

    /// The `ModifyMaterialParams` capability URL for batched glTF PBR edits.
    var modifyMaterialParamsCapUrl: String? {
        guard let url = capabilities[BuildStudioAssetPickerPolicy.modifyMaterialParamsCap],
              !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return url
    }

    /// True when connected and the region advertises `UpdateAvatarAppearance`.
    var hasSsaBakeCapability: Bool {
        guard hasActiveSession else { return false }
        return updateAvatarAppearanceCapUrl != nil
    }

    /// Outfit lookbook thumbnails. Injectable so tests can
    /// point it at a temporary root instead of the app
    /// container (session 1494 launch-wiring tests);
    /// production uses the default store.
    let outfitLookbookStore: OutfitLookbookStore
    let landmarkFavoritesStore = LandmarkFavoritesStore()
    private(set) var isLoadingRegionRestartLandmarks: Bool = false
    var pendingInventoryReveal: InventoryRevealRequest?
    var inventoryClipboard: InventoryClipboardItem?
    /// Multi-item clipboard (cycle 755 policy, session 1530 host
    /// wiring). `inventoryClipboard` stays the single-item view
    /// the action sheet reads; the two are kept in sync, with the
    /// single entry mirroring the first multi entry.
    var inventoryClipboardItems: [InventoryClipboardItem] = []

    /// Entries a Paste would act on: the multi clipboard when
    /// populated, else the legacy single entry.
    var inventoryClipboardEntries: [InventoryClipboardItem] {
        if !inventoryClipboardItems.isEmpty { return inventoryClipboardItems }
        return inventoryClipboard.map { [$0] } ?? []
    }

    #if canImport(UIKit)
        @ObservationIgnored var onCaptureViewportThumbnail: (() async -> UIImage?)?
    #endif

    @ObservationIgnored private(set) var hasActiveSession: Bool = false
    @ObservationIgnored private var lastRegionRestartLandmarkFetchNotificationId: String?
    @ObservationIgnored private var inventoryFavouritesAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var resolvedLandmarkDestinations: [UUID: SlurlDestination] = [:]
    @ObservationIgnored var loginDestinationDefaults: UserDefaults = .standard
    @ObservationIgnored var inventoryLogoffDefaults: UserDefaults = .standard
    @ObservationIgnored private var spendLedgerAccount: (gridKey: String, name: String)?
    @ObservationIgnored var spendLedgerDefaults: UserDefaults = .standard

    // Session 1893: gestures-enabled master toggle lifted
    // to the store. Android gates playGesture /
    // playGestureItem on areGesturesEnabled(); iOS had the
    // toggle only as @AppStorage in the two gesture sheets
    // plus a UserDefaults read in the chat-send path, so
    // the store play entry points (bridge handler and the
    // c1017 fetch-and-execute fallback alike) played while
    // muted whenever a caller forgot the sheet gate. One
    // key, absent = on (Android default); the sheets'
    // @AppStorage and this property read/write the same
    // defaults entry, so they stay in sync.
    static let gesturesEnabledDefaultsKey = "gestures_enabled"
    @ObservationIgnored var gesturesEnabledDefaults: UserDefaults = .standard
    var gesturesEnabled: Bool {
        get {
            gesturesEnabledDefaults
                .object(forKey: Self.gesturesEnabledDefaultsKey)
                as? Bool ?? true
        }
        set {
            gesturesEnabledDefaults.set(
                newValue,
                forKey: Self.gesturesEnabledDefaultsKey)
        }
    }
    @ObservationIgnored var spendLedgerClockMs: () -> Int64 = {
        Int64(Date().timeIntervalSince1970 * 1_000)
    }

    @ObservationIgnored private var paymentHistoryAccount: (gridKey: String, name: String)?
    @ObservationIgnored var paymentHistoryFileStore: AccountFileStore = LindenPaymentHistoryStore.defaultFileStore

    @ObservationIgnored private var objectOwnerIds: [UUID: UUID] = [:]
    @ObservationIgnored private var groupOwnedObjects: [UUID: UUID] = [:]
    @ObservationIgnored private var groupNames: [UUID: String] = [:]
    @ObservationIgnored private var membershipGroupNames: [UUID: String] = [:]
    @ObservationIgnored private(set) var knownAgentNames: [UUID: String] = [:]
    @ObservationIgnored private(set) var requestedObjectPropertyIds: Set<UUID> = []
    @ObservationIgnored private var activeObjectPropertiesPrefetchTask: Task<Void, Never>?
    @ObservationIgnored var objectPropertiesPrefetchChunkSize: Int = ObjectPropertiesPrefetchPolicy.defaultChunkSize
    @ObservationIgnored var objectPropertiesPrefetchDelayNanoseconds: UInt64 = ObjectPropertiesPrefetchPolicy.defaultInterChunkDelayNanoseconds
    @ObservationIgnored private var requestedGroupNameIds: Set<UUID> = []
    @ObservationIgnored private var latestTransactionRecords: [PaymentTransactionRecord] = []
    @ObservationIgnored private var nextLocalPaymentNoticeId: Int64 = -1

    // Session action callbacks (wired by SessionBridge)
    @ObservationIgnored var onRequestBalanceRefresh: (() -> Void)?
    @ObservationIgnored var onGroupNameResolved: ((UUID, String) -> Void)?
    @ObservationIgnored var onRequestObjectPayPrice: ((UUID) -> PaymentPayPriceOutcome)?
    @ObservationIgnored var onRequestObjectPayPriceAsync: ((UUID) async -> PaymentPayPriceOutcome)?
    @ObservationIgnored var onPayResident: ((UUID, Int, String) -> Void)?
    @ObservationIgnored var onPayObject: ((UUID, Int, String) -> Void)?
    @ObservationIgnored var onRequestObjectProperties: ((UUID) async -> ObjectSaleMetadata?)?
    @ObservationIgnored var onFetchShoppingTaskInventory: ((UUID) async -> [ShoppingTaskItem]?)?
    @ObservationIgnored var onBuyObject: ((UUID, Int64, Int, Int, String) async -> BuyObjectResult)?
    @ObservationIgnored var onUploadNewFileAgentInventory: (
        (String, String, String, String, UUID, Data, Int, Int) async throws -> UUID
    )?
    @ObservationIgnored var onFetchInventoryFolder: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onCreateInventoryFolder: ((UUID, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRenameInventoryFolder: ((UUID, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRenameInventoryItem: ((UUID, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onUpdateInventoryItemMetadata: ((UUID, String, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onMoveInventoryFolder: ((UUID, UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onMoveInventoryItem: ((UUID, UUID, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onCopyInventoryItem: ((UUID, UUID, String, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onTrashInventoryFolder: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onTrashInventoryItem: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRemoveInventoryFolder: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRemoveInventoryItem: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onPurgeInventoryFolder: ((UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onShareInventoryTarget: ((InventoryTarget, UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onAttachInventoryItem: ((UUID, Int, Bool, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onRezInventoryItem: ((UUID, Float, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onSetGestureActive: ((UUID, Bool, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onFetchGestureAsset: ((UUID, URL, URLSession) async throws -> Data)?
    @ObservationIgnored var onCreateGesture: ((UUID, String, String, GestureAsset) async throws -> InventoryItemInfo?)?
    @ObservationIgnored var onSaveGesture: ((UUID, Data) async throws -> UUID?)?
    @ObservationIgnored var onCreateUdpWearable: ((UUID, WearableUdpPersistencePolicy.CreateParameters, UUID, UInt32) async throws -> UUID?)?
    @ObservationIgnored private var nextUdpCreateCallbackId: UInt32 = 1
    @ObservationIgnored var onRefreshGestureTriggers: (() -> Void)?
    @ObservationIgnored var onCreateInventoryFolderReturningId: ((UUID, String, @escaping (UUID?, Error?) -> Void) -> Void)?
    @ObservationIgnored var onFetchNotecard: ((UUID, String, URLSession, @escaping (NotecardParser.ParsedNotecard?, Error?) -> Void) -> Void)?
    @ObservationIgnored var onFetchNotecardText: ((UUID, String, URLSession, @escaping (String?, Error?) -> Void) -> Void)?
    @ObservationIgnored var onFetchLandmarkAsset: ((UUID, String, URLSession) async -> ParsedLandmarkAssetData?)?
    @ObservationIgnored var onCopyInventoryFromNotecard: ((UUID, UUID, UUID, UUID, @escaping (Error?) -> Void) -> Void)?
    @ObservationIgnored var onPlayGesture: ((String) -> Bool)?
    @ObservationIgnored var onPlayGestureAsset: ((String) -> Bool)?
    // Session 1891 gesture step-execution sinks: live
    // SoundTrigger / chat (raw text; channel parse +
    // RLVA gate stay in the caller's chat path) and
    // local-preview callbacks. Nil drops the step -
    // no invented send path. Animation steps reuse
    // onStartAnimation / onStopAnimation below.
    @ObservationIgnored var onGestureSoundTrigger: ((UUID) -> Void)?
    @ObservationIgnored var onGestureChat: ((String) -> Void)?
    @ObservationIgnored var onGestureLocalChat: ((String) -> Void)?
    @ObservationIgnored var onGestureLocalSound: ((UUID) -> Void)?
    @ObservationIgnored var onStopGestureLocalPreview: (() -> Void)?
    @ObservationIgnored var onStartAnimation: ((String) -> Void)?
    @ObservationIgnored var onStopAnimation: ((String) -> Void)?
    @ObservationIgnored var onStopAllAnimations: (() -> Void)?
    @ObservationIgnored var onDispatchScriptWireMessage: ((ScriptWireIdPolicy.Message) -> Bool)?
    @ObservationIgnored var onRevokeObjectPermissions: ((UUID, UInt32) -> Bool)?
    @ObservationIgnored var onRequestAnimationSourceMetadata: (([UUID]) -> Void)?
    @ObservationIgnored var onResolveAnimationPriorities: (([UUID]) -> [UUID: Int])?
    @ObservationIgnored var onSceneObjectsForAnimationExplorer: (() -> [UUID: AnimationExplorerSceneObjectInfo])?
    @ObservationIgnored var onObjectPropertiesForAnimationExplorer: (() -> [UUID: AnimationExplorerObjectPropsInfo])?
    @ObservationIgnored var onAvatarNamesForAnimationExplorer: (() -> [UUID: AnimationExplorerAvatarNameInfo])?
    @ObservationIgnored var onBlacklistAnimationSource: ((UUID, String, Bool) -> Bool)?
    @ObservationIgnored var onCreateLandmark: ((String, String) -> Bool)?
    @ObservationIgnored var onNearbyObjects: (() -> [TextModeObject])?
    @ObservationIgnored var onTouchObject: ((Int64) -> Void)?
    @ObservationIgnored var onTouchObjectFace: ((Int64, Int, (Float, Float), (Float, Float), (Float, Float, Float)?) -> Void)?
    @ObservationIgnored var onGrabObject: ((Int64) -> Void)?
    @ObservationIgnored var onMoveGrabbedObject: ((Int64, [Float], [Float], Int64) -> Bool)?
    @ObservationIgnored var onReleaseGrab: ((Int64) -> Void)?
    @ObservationIgnored var onSitOnGround: (() -> Void)?
    @ObservationIgnored var onSitOnObject: ((UUID?, Int64) -> Bool)?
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
    /// Session 1842 seam, supplied live since s1843:
    /// current wire `TextureEntry` for a scene object,
    /// read back by `SessionBridge` from the base
    /// scene (`SimObject.textures`). Nil (no session,
    /// unknown prim, or no entry on the wire) means
    /// other-prim promotion dispatch skips that prim
    /// rather than fabricating an entry.
    @ObservationIgnored var onTextureEntryForObject: ((Int64) -> TextureEntry?)?
    @ObservationIgnored var onCommitPbrMaterialBatch: ((UUID?, Int64?, [Int], BuildStudioPbrEditorState) async throws -> Bool)?
    // Build Studio prim creation & mutation verbs
    @ObservationIgnored var onCreatePrim: ((PrimCreationPreset, SIMD3<Float>, SIMD3<Float>?) -> Bool)?
    @ObservationIgnored var onUpdateObjectTransform: ((Int64, BuildStudioObjectTransform, Int) -> Bool)?
    @ObservationIgnored var onUpdateObjectShape: ((Int64, BuildStudioPrimShapeDraft) -> Bool)?
    @ObservationIgnored var onUpdateObjectFlags: ((Int64, BuildStudioObjectFlags) -> Bool)?
    @ObservationIgnored var onLinkObjects: (([Int64]) -> Bool)?
    @ObservationIgnored var onDelinkObjects: (([Int64]) -> Bool)?
    @ObservationIgnored var onDuplicateObjects: (([Int64], SIMD3<Float>) -> Bool)?
    @ObservationIgnored var onDeRezObjects: (([Int64], BuildStudioDeRezAction, UUID?) -> Bool)?
    @ObservationIgnored var onResetObjectScript: ((UUID, UUID) -> Bool)?
    // Build Studio General tab write verbs
    @ObservationIgnored var onSetObjectName: ((Int64, String) -> Bool)?
    @ObservationIgnored var onSetObjectDescription: ((Int64, String) -> Bool)?
    @ObservationIgnored var onSetObjectPermissions: ((Int64, Int, Bool, Int64, Bool) -> Bool)?
    @ObservationIgnored var onSetObjectSaleInfo: ((Int64, Int, Int) -> Bool)?
    @ObservationIgnored var onSetObjectClickAction: ((Int64, Int) -> Bool)?
    // Build Studio Features tab write verbs & session clipboard
    @ObservationIgnored var onUpdateObjectExtraParams: ((Int64, Int, Bool, [UInt8]) -> Bool)?
    @ObservationIgnored var onSetObjectMaterial: ((Int64, Int) -> Bool)?
    @ObservationIgnored var onUpdateObjectPhysics: ((Int64, BuildStudioObjectFlags, BuildStudioPhysicsProperties) -> Bool)?
    var copiedFeaturesDraft: BuildStudioFeaturesDraft?
    // Slice 1: Objects, Area Search, Task Inventory, Quick Unpacker & Notecard Write callbacks
    @ObservationIgnored var onInspectObjectProperties: ((Int64) async -> WorldObjectMetadata?)?
    @ObservationIgnored var onRequestObjectPropertiesBatch: (([UUID]) async -> [WorldObjectMetadata])?
    @ObservationIgnored var onFetchObjectMedia: ((UUID, Int64, String) async -> ObjectMediaSnapshot?)?
    @ObservationIgnored var onUpdateObjectMedia: ((UUID, Int64, String, [ObjectMediaFace], Int) async -> Result<ObjectMediaSnapshot, ObjectMediaUpdateError>)?
    @ObservationIgnored var onRemoveTaskInventoryItem: ((Int64, UUID) async -> Bool)?
    @ObservationIgnored var onInsertTaskInventoryItem: ((Int64, UUID) async -> Bool)?
    @ObservationIgnored var onCreateTaskScript: ((Int64, String, String, Bool, Bool) async -> Bool)?
    @ObservationIgnored var onFetchScriptSource: ((LSLEditorTarget, URLSession) async throws -> String)?
    @ObservationIgnored var onSaveCompileScript: ((LSLEditorTarget, String, Bool, Bool) async -> LSLCompileResult)?
    @ObservationIgnored var onSetScriptRunning: ((Int64, UUID, Bool) async -> Bool)?
    @ObservationIgnored var onResetScript: ((Int64, UUID) async -> Bool)?
    @ObservationIgnored var onRequestScriptRunning: ((Int64, UUID) async -> Bool?)?
    @ObservationIgnored var onBuyObjectByLocalId: ((Int64, Int, Int, UUID?) async -> BuyObjectResult)?
    @ObservationIgnored var onWearFolderOutfitItems: ((UUID) async -> Bool)?
    @ObservationIgnored var onRezzedObjectCandidates: (() -> [RezzedObjectCandidate])?
    @ObservationIgnored var onRequestTaskInventory: ((Int64) -> Bool)?
    @ObservationIgnored var onTaskInventoryItems: ((Int64) -> [TaskInventoryEntry]?)?
    @ObservationIgnored var onCopyTaskInventoryToFolder: ((Int64, UUID, UUID) -> Bool)?
    @ObservationIgnored var onDeleteObject: ((Int64, Bool) -> Bool)?
    @ObservationIgnored var onTakeObject: ((Int64) -> Bool)?
    @ObservationIgnored var onTakeObjectCopy: ((Int64) -> Bool)?
    @ObservationIgnored var onCreateNotecard: ((UUID, String, String) async throws -> InventoryItemInfo?)?
    @ObservationIgnored var onSaveNotecardText: ((UUID, String, [UInt8]?) async throws -> UUID?)?
    @ObservationIgnored var onGiveInventoryItem: ((UUID, UUID) async throws -> Bool)?
    @ObservationIgnored var onGiveInventoryFolder: ((UUID, UUID) async throws -> Bool)?
    @ObservationIgnored var onSendRlvaChatReply: ((Int, String) -> Void)?
    @ObservationIgnored var unpackTiming = UnpackTimingConfig()
    @ObservationIgnored private var activeUnpackTask: Task<Void, Never>?

    // MARK: - Session Binding

    func bindSession(
        gridKey: String,
        name: String,
        agentId: UUID?,
        sessionId: UUID? = nil,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        buyCurrencyUrl: String? = nil,
        marketplaceUrl: String? = nil
    ) {
        hasActiveSession = true
        activeGridKey = gridKey
        activeSessionId = sessionId
        self.buyCurrencyUrl = BuyLindenShortfallPolicy.resolvedBuyCurrencyURL(
            gridKey: gridKey,
            configuredRawURL: buyCurrencyUrl
        )
        self.marketplaceUrl = MarketplacePolicy.resolvedMarketplaceURL(
            gridKey: gridKey,
            configuredRawURL: marketplaceUrl
        )
        selfId = agentId
        sessionLoginEpochSec = Int64(Date().timeIntervalSince1970)
        self.endpointSecurityPolicy = endpointSecurityPolicy
        notecardSessionHolder.resetAndInvalidate(policy: endpointSecurityPolicy)
        capabilityHttpSessionHolder.resetAndInvalidate(policy: endpointSecurityPolicy)
        textureFetchSource.invalidateSession(resettingPolicyTo: endpointSecurityPolicy)
        shapeSyncCoordinator.resetEndpointSecurityPolicy(to: endpointSecurityPolicy)
        capabilityUploadClient.resetEndpointSecurityPolicy(to: endpointSecurityPolicy)
        inventoryFavouritesAccount = (gridKey: gridKey, name: name)
        inventoryFavouriteIds = InventoryFavouritesStore.load(gridKey: gridKey, name: name)
        lastLogoffEpochSec = InventoryLastLogoffStore.load(
            gridKey: gridKey, name: name, defaults: inventoryLogoffDefaults
        )
        resolvedLandmarkDestinations = [:]
        spendLedgerAccount = (gridKey: gridKey, name: name)
        persistedSpendLedger = LindenSpendLedgerStore.load(
            gridKey: gridKey,
            name: name,
            nowMs: spendLedgerClockMs(),
            defaults: spendLedgerDefaults
        )
        paymentHistoryAccount = (gridKey: gridKey, name: name)
        latestTransactionRecords = []
        nextLocalPaymentNoticeId = -1
        paymentNotices = LindenPaymentHistoryStore.load(
            gridKey: gridKey,
            name: name,
            nowMs: spendLedgerClockMs(),
            fileStore: paymentHistoryFileStore
        )
        outfitLookbookStore.bindAccount(gridKey: gridKey, name: name)
        landmarkFavoritesStore.bindGrid(gridKey)
        pendingInventoryReveal = nil
        rlvaRestrictions.clearAll()
        rlvaSitBlockedNotice = nil
        rlvaOutfitGateBox.update(rlvaRestrictions)
        onRlvaRestrictionsChanged?(rlvaRestrictions)
        wearablesController.resetForLogin()
        cancelAppearanceSyncForLifecycleBoundary()
        activeGestureIds = []
        gestureMetadataByItemId = [:]
    }

    /// Session 1494 host launch wiring: apply this device
    /// tier's lookbook caps to the owned store. The store
    /// clamps and enforces on lower through its own
    /// `updateLimits` anchor. Called by
    /// `DeviceTierPolicy.applyCurrentDeviceTier` from the
    /// app host at launch; re-applying the same caps is a
    /// no-op beyond the store's own enforcement check.
    func applyDeviceTierCaps(_ caps: DeviceTierStoreCaps) {
        outfitLookbookStore.updateLimits(
            maxTotalBytes: caps.outfitLookbookMaxBytes,
            maxFilesPerAccount: caps.outfitLookbookMaxFilesPerAccount
        )
    }

    /// Session 1495 AssetCacheManager registration
    /// (Android `CONTRIBUTOR_OUTFIT_LOOKBOOK`,
    /// purgePriority 3). The lookbook store is
    /// `@MainActor` while contributor reclaim may run
    /// from a background purge, so both closures hop to
    /// main synchronously; pinned thumbnails still
    /// evict last inside the store's own reclaim.
    func outfitLookbookExternalStorageContributor()
        -> ExternalStorageContributor {
        let store = outfitLookbookStore
        return ExternalStorageContributor(
            id: AssetCacheManager.contributorOutfitLookbook,
            purgePriority: 3,
            bytesUsedProvider: {
                linkpointOnMainSync { store.totalBytesOnDisk() }
            },
            reclaimer: { bytesToFree in
                let result = linkpointOnMainSync {
                    store.reclaimBytes(bytesToFree)
                }
                return PurgeResult(
                    filesRemoved: result.filesRemoved,
                    bytesFreed: result.bytesFreed
                )
            }
        )
    }

    /// Mutates RLVa restriction state and syncs the thread-safe snapshot
    /// read by `ViewerSession.outfitRlvaGate` and `RlvaRuntimeEnforcementCoordinator`.
    func updateRlvaRestrictions(_ mutate: (inout RlvaRestrictionStore) -> Void) {
        mutate(&rlvaRestrictions)
        rlvaOutfitGateBox.update(rlvaRestrictions)
        if !rlvaRestrictions.enabled || rlvaRestrictions.byObject.isEmpty {
            rlvaSitBlockedNotice = nil
        }
        onRlvaRestrictionsChanged?(rlvaRestrictions)
    }

    /// Toggles opt-in RLVa enforcement. Disabling clears all active
    /// restrictions and vision-sphere state immediately and syncs
    /// `rlvaOutfitGateBox`.
    func setRlvaEnabled(_ enabled: Bool) {
        updateRlvaRestrictions { store in
            store.enabled = enabled
            if !enabled {
                store.clearAll()
            }
        }
    }

    /// Emergency clear: drops all per-object restrictions and vision-sphere
    /// state while syncing `rlvaOutfitGateBox`.
    func clearAllRlvaRestrictions() {
        updateRlvaRestrictions { store in
            store.clearAll()
        }
    }

    /// Intercepts an incoming owner-say line when RLVa is enabled, routes
    /// comma-separated `@behaviour[:option]=param` directives through
    /// `RlvaRestrictionStore.handle`, syncs `rlvaOutfitGateBox`, and
    /// dispatches `#RLV` query replies and outfit attach/detach actions.
    ///
    /// Returns `true` when the line parsed as a valid RLVa command and
    /// should be suppressed from the local chat log.
    @discardableResult
    func handleIncomingRlvaOwnerSay(objectId: UUID, text: String) -> Bool {
        guard rlvaRestrictions.enabled else { return false }
        let commands = RlvaCommandParser.parseOwnerSay(text)
        guard !commands.isEmpty else { return false }

        var effects: [RlvaSharedEffect] = []
        updateRlvaRestrictions { store in
            for command in commands {
                effects += store.handle(
                    object: objectId,
                    behaviour: command.behaviour,
                    option: command.option,
                    param: command.param
                )
            }
        }

        let actions = RlvaSharedEffectPlanner.plan(
            effects: effects,
            store: rlvaRestrictions,
            inventory: inventorySnapshot,
            worn: wearablesController.wornSorted
        )
        for action in actions {
            switch action {
            case .sendChatReply(let channel, let reply):
                onSendRlvaChatReply?(channel, reply)
            case .wearInventoryItem(let itemId):
                _ = onWearInventoryItem?(itemId)
            case .attachInventoryItem(let itemId, let attachmentPoint):
                _ = onAttachInventoryItemLive?(itemId, attachmentPoint)
            case .takeOffWearable(let slotCode):
                _ = onTakeOffWearable?(slotCode)
            case .detachInventoryItem(let itemId):
                _ = onDetachInventoryItem?(itemId)
            }
        }
        return true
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

    func applyPaymentNotices(_ notices: [PaymentNotice]) {
        if notices.isEmpty, !paymentNotices.isEmpty {
            return
        }
        paymentNotices = LindenPaymentHistoryStore.reconcile(
            existing: paymentNotices,
            incoming: notices
        )
        persistPaymentHistory()
    }

    func applyTransactionHistoryRecords(_ records: [PaymentTransactionRecord]) {
        latestTransactionRecords = records
        guard !records.isEmpty else { return }
        rebuildPaymentNoticesFromLedger()
    }

    func applyKnownAgentNames(_ names: [UUID: String]) {
        knownAgentNames = names
        if !latestTransactionRecords.isEmpty {
            rebuildPaymentNoticesFromLedger()
        }
        backfillObjectMetadataAgentNames()
    }

    private func backfillObjectMetadataAgentNames() {
        guard !objectPropertiesByLocalId.isEmpty, !knownAgentNames.isEmpty else { return }
        var updated = objectPropertiesByLocalId
        var didChange = false
        for (localId, metadata) in objectPropertiesByLocalId {
            let resolvedCreator = ObjectPropertiesMapper.normalizedText(metadata.creatorName)
                ?? metadata.creatorId.flatMap { ObjectPropertiesMapper.normalizedText(knownAgentNames[$0]) }
            let resolvedOwner = ObjectPropertiesMapper.normalizedText(metadata.ownerName)
                ?? metadata.ownerId.flatMap { ObjectPropertiesMapper.normalizedText(knownAgentNames[$0]) }
            if resolvedCreator != metadata.creatorName || resolvedOwner != metadata.ownerName {
                updated[localId] = WorldObjectMetadata(
                    localId: metadata.localId,
                    fullId: metadata.fullId,
                    name: metadata.name,
                    descriptionText: metadata.descriptionText,
                    creatorId: metadata.creatorId,
                    creatorName: resolvedCreator,
                    ownerId: metadata.ownerId,
                    ownerName: resolvedOwner,
                    groupId: metadata.groupId,
                    saleType: metadata.saleType,
                    salePrice: metadata.salePrice,
                    isAvatar: metadata.isAvatar,
                    isAnimeshRoot: metadata.isAnimeshRoot,
                    parentId: metadata.parentId
                )
                didChange = true
            }
        }
        if didChange {
            objectPropertiesByLocalId = updated
        }
    }

    func applyGroupMemberships(_ memberships: [GroupMembership]) {
        var updated: [UUID: String] = [:]
        updated.reserveCapacity(memberships.count)
        for group in memberships where !group.name.isEmpty {
            updated[group.id] = group.name
        }
        membershipGroupNames = updated
        if !latestTransactionRecords.isEmpty {
            rebuildPaymentNoticesFromLedger()
        }
    }

    func applyObjectSaleMetadata(_ metadata: ObjectSaleMetadata) {
        objectPropertiesById[metadata.objectId] = metadata
        let nilId = GroupOwnedObjectOwnerResolver.nilUUID
        if metadata.isGroupOwned, let groupId = metadata.groupId, groupId != nilId {
            _ = noteGroupOwnedObject(objectId: metadata.objectId, groupId: groupId)
        } else if let ownerId = metadata.ownerId, ownerId != nilId {
            noteObjectOwner(objectId: metadata.objectId, ownerId: ownerId)
        }
    }

    private func rebuildPaymentNoticesFromLedger() {
        var objectNames: [UUID: String] = [:]
        for (id, meta) in objectPropertiesById where !meta.name.isEmpty {
            objectNames[id] = meta.name
        }
        let mapped = PaymentNoticeMapper.map(
            records: latestTransactionRecords,
            knownAgentNames: knownAgentNames,
            groupNames: groupNames,
            membershipNames: membershipGroupNames,
            objectNames: objectNames
        )
        applyPaymentNotices(mapped)
        reconcilePersistedSpendLedger(from: mapped)
    }

    private func allocateLocalPaymentNoticeId() -> Int64 {
        let noticeId = nextLocalPaymentNoticeId
        nextLocalPaymentNoticeId -= 1
        return noticeId
    }

    /// Records an outgoing L$ spend originating outside `submitConfirmedPayment` / `buyObject`
    /// (such as land purchases and paid group joins) into `persistedSpendLedger` so daily
    /// spend caps and `todaySpendOutflowLinden()` reflect total daily outflows immediately.
    func recordExternalOutgoingSpend(
        amount: Int,
        targetId: UUID?,
        targetName: String,
        isResident: Bool = false,
        timestampMs: Int64? = nil
    ) {
        guard amount > 0 else { return }
        let resolvedTimestampMs = timestampMs ?? spendLedgerClockMs()
        recordOutgoingSpend(
            id: allocateLocalPaymentNoticeId(),
            amount: amount,
            targetId: targetId,
            targetName: targetName,
            isResident: isResident,
            timestampMs: resolvedTimestampMs
        )
    }

    private func recordOutgoingSpend(
        id: Int64,
        amount: Int,
        targetId: UUID?,
        targetName: String,
        isResident: Bool,
        timestampMs: Int64
    ) {
        guard amount > 0 else { return }
        let entry = LindenSpendLedgerEntry(
            id: id,
            timestampMs: timestampMs,
            amount: amount,
            targetId: targetId,
            targetName: targetName,
            isResident: isResident
        )
        let nowMs = max(spendLedgerClockMs(), timestampMs)
        persistedSpendLedger = LindenSpendLedgerStore.record(
            entry,
            into: persistedSpendLedger,
            nowMs: nowMs
        )
        persistSpendLedger(nowMs: nowMs)
    }

    private func reconcilePersistedSpendLedger(from notices: [PaymentNotice]) {
        let outgoingEntries = notices.compactMap(LindenSpendLedgerEntry.init(notice:))
        guard !outgoingEntries.isEmpty else { return }
        let nowMs = spendLedgerClockMs()
        persistedSpendLedger = LindenSpendLedgerStore.reconcile(
            existing: persistedSpendLedger,
            incoming: outgoingEntries,
            nowMs: nowMs
        )
        persistSpendLedger(nowMs: nowMs)
    }

    private func persistSpendLedger(nowMs: Int64) {
        guard let account = spendLedgerAccount else { return }
        LindenSpendLedgerStore.save(
            persistedSpendLedger,
            gridKey: account.gridKey,
            name: account.name,
            nowMs: nowMs,
            defaults: spendLedgerDefaults
        )
    }

    private func persistPaymentHistory(nowMs: Int64? = nil) {
        guard let account = paymentHistoryAccount else { return }
        LindenPaymentHistoryStore.save(
            paymentNotices,
            gridKey: account.gridKey,
            name: account.name,
            nowMs: nowMs ?? spendLedgerClockMs(),
            fileStore: paymentHistoryFileStore
        )
    }

    private func commitInventorySnapshot(_ next: InventorySnapshot) {
        inventorySnapshot = next
        inventoryRevision &+= 1
    }

    func applyInventorySnapshot(_ snapshot: InventorySnapshot) {
        commitInventorySnapshot(applyThumbnailOverlay(to: snapshot))
        if let myOutfitsId = inventorySnapshot.myOutfitsFolderId(),
           inventorySnapshot.loaded.contains(myOutfitsId) {
            let validFolderIds = Set(inventorySnapshot.children(of: myOutfitsId).map(\.id))
            outfitLookbookStore.pruneOrphans(validFolderIds: validFolderIds)
        }
    }

    private func applyThumbnailOverlay(to snapshot: InventorySnapshot) -> InventorySnapshot {
        snapshot.applyingThumbnailOverlay(
            folderOverlay: folderThumbnailOverlay,
            itemOverlay: itemThumbnailOverlay
        ).snapshot
    }

    func requestInventoryReveal(_ request: InventoryRevealRequest) {
        pendingInventoryReveal = request
    }

    func consumePendingInventoryReveal() -> InventoryRevealRequest? {
        let current = pendingInventoryReveal
        pendingInventoryReveal = nil
        return current
    }

    @discardableResult
    func revealOriginal(for item: InventoryItemInfo) -> InventoryFindOriginalResult {
        let result = InventoryFindOriginalLogic.resolveFindOriginal(
            item: item,
            in: inventorySnapshot
        )
        if let request = InventoryFindOriginalLogic.makeRevealRequest(from: result) {
            pendingInventoryReveal = request
        }
        return result
    }

    @discardableResult
    func revealDirectItem(itemId: UUID) -> InventoryFindOriginalResult {
        let result = InventoryFindOriginalLogic.resolveDirectItem(
            itemId: itemId,
            in: inventorySnapshot
        )
        if let request = InventoryFindOriginalLogic.makeRevealRequest(from: result) {
            pendingInventoryReveal = request
        }
        return result
    }

    /// Requests Inventory navigation to reveal and highlight a specific link item in its parent folder.
    func revealInventoryLink(_ link: InventoryItemInfo) {
        let inLibrary = InventoryLinkScanner.isLibraryFolder(link.parentId, in: inventorySnapshot)
        let request = InventoryRevealRequest(
            targetId: link.id,
            isFolder: false,
            containerFolderId: link.parentId,
            navigationPath: inventorySnapshot.navigationPathTo(link.parentId),
            isInLibrary: inLibrary,
            label: link.name
        )
        pendingInventoryReveal = request
    }

    /// True when bulk link replacement is available (requires AIS3 `InventoryAPIv3` capability).
    var supportsBulkLinkReplacement: Bool {
        hasActiveSession && inventoryApiV3CapUrl != nil
    }

    /// Crawls any unloaded inventory folders on demand using `fetchInventoryFolder(id:)` with
    /// bounded concurrency and cancellation support.
    @discardableResult
    func crawlUnloadedInventoryFolders(
        onProgress: @escaping @MainActor (InventoryLinkCrawlProgress) -> Void = { _ in }
    ) async -> InventoryLinkCrawlProgress {
        let initialQueue = InventoryDeepSearchLogic.unloadedFolderIds(in: inventorySnapshot)
        if initialQueue.isEmpty {
            let done = InventoryLinkCrawlProgress(
                completedFolders: 0,
                totalFolders: 0,
                isCrawling: false,
                isComplete: true,
                errorCount: 0
            )
            onProgress(done)
            return done
        }

        var attempted = Set<UUID>()
        var completed = 0
        var total = initialQueue.count
        var errorCount = 0
        let maxConcurrent = InventoryDeepSearchLogic.maxConcurrentFetches

        onProgress(
            InventoryLinkCrawlProgress(
                completedFolders: 0,
                totalFolders: total,
                isCrawling: true,
                isComplete: false,
                errorCount: 0
            )
        )

        while !Task.isCancelled {
            let pending = InventoryDeepSearchLogic.unloadedFolderIds(
                in: inventorySnapshot,
                excluding: attempted
            )
            if pending.isEmpty { break }
            total = max(total, completed + pending.count)
            let batch = Array(pending.prefix(maxConcurrent))
            for folderId in batch {
                attempted.insert(folderId)
            }

            for folderId in batch {
                if Task.isCancelled { break }
                do {
                    try await fetchInventoryFolder(id: folderId)
                } catch is CancellationError {
                    break
                } catch {
                    errorCount += 1
                }
                completed += 1
                _ = await refreshInventorySnapshot()
                onProgress(
                    InventoryLinkCrawlProgress(
                        completedFolders: completed,
                        totalFolders: total,
                        isCrawling: !Task.isCancelled,
                        isComplete: false,
                        errorCount: errorCount
                    )
                )
            }
        }

        let isComplete = !Task.isCancelled
            && errorCount == 0
            && InventoryLinkScanner.isInventoryCrawlComplete(in: inventorySnapshot)
        let finalProgress = InventoryLinkCrawlProgress(
            completedFolders: completed,
            totalFolders: total,
            isCrawling: false,
            isComplete: isComplete,
            errorCount: errorCount
        )
        onProgress(finalProgress)
        return finalProgress
    }

    /// Replaces `links` in bulk across their parent folders using `InventoryLinkManagerCoordinator`
    /// with create-before-delete safety. Requires `InventoryAPIv3` (`inventoryApiV3CapUrl != nil`).
    func replaceInventoryLinks(
        links: [InventoryItemInfo],
        replacementTarget: InventoryItemInfo,
        onProgress: @escaping @Sendable (LinkBulkProgress) -> Void = { _ in }
    ) async -> LinkBulkOperationResult {
        guard supportsBulkLinkReplacement else {
            return LinkBulkOperationResult(
                succeededCount: 0,
                skippedCount: 0,
                failedCount: links.count,
                cancelled: false,
                affectedFolderIds: [],
                errors: [
                    LinkBulkOperationError(
                        kind: .unexpectedReplaceFailed,
                        detail: "Bulk link replacement requires InventoryAPIv3 capability."
                    ),
                ]
            )
        }

        let snapshot = inventorySnapshot
        let coordinator = InventoryLinkManagerCoordinator(
            transport: ClosureInventoryLinkTransport(
                createLinks: { [weak self] folderId, requests in
                    guard let self else {
                        throw InventoryBridgeError.noSession
                    }
                    return try await self.createInventoryLinks(
                        folderId: folderId,
                        requests: requests
                    )
                },
                deleteItem: { [weak self] itemId, _ in
                    guard let self else { return false }
                    return await self.deleteInventoryItem(itemId: itemId)
                }
            )
        )
        let result = await coordinator.replaceLinks(
            in: snapshot,
            links: links,
            replacementTarget: replacementTarget,
            onProgress: onProgress
        )
        await refreshLinkManagerFolders(result.affectedFolderIds)
        return result
    }

    /// Deletes `links` in bulk across their parent folders using `InventoryLinkManagerCoordinator`,
    /// always skipping Current Outfit Folder and Library.
    func deleteInventoryLinks(
        links: [InventoryItemInfo],
        onProgress: @escaping @Sendable (LinkBulkProgress) -> Void = { _ in }
    ) async -> LinkBulkOperationResult {
        let snapshot = inventorySnapshot
        let coordinator = InventoryLinkManagerCoordinator(
            transport: ClosureInventoryLinkTransport(
                createLinks: { _, requests in
                    Array(repeating: nil, count: requests.count)
                },
                deleteItem: { [weak self] itemId, _ in
                    guard let self else { return false }
                    return await self.deleteInventoryItem(itemId: itemId)
                }
            )
        )
        let result = await coordinator.deleteLinks(
            in: snapshot,
            links: links,
            onProgress: onProgress
        )
        await refreshLinkManagerFolders(result.affectedFolderIds)
        return result
    }

    private func refreshLinkManagerFolders(_ folderIds: Set<UUID>) async {
        for folderId in folderIds {
            if Task.isCancelled { break }
            try? await fetchInventoryFolder(id: folderId)
        }
        _ = await refreshInventorySnapshot()
    }

    func applyActiveGestureIds(_ ids: Set<UUID>) {
        activeGestureIds = ids
    }

    /// True when the gesture with `itemId` is currently active on the simulator.
    func isGestureActive(itemId: UUID) -> Bool {
        activeGestureIds.contains(itemId)
    }

    func applyCapabilities(_ caps: [String: String]) {
        capabilities = endpointSecurityPolicy.filterCapabilityUrls(caps)
    }

    func applyEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        updateEndpointSecurityPolicy(policy)
    }

    // MARK: - L$ Payments

    func applyBuyCurrencyUrl(_ rawURL: String?) {
        buyCurrencyUrl = BuyLindenShortfallPolicy.validatedURL(raw: rawURL)
    }

    func applyMarketplaceUrl(_ rawURL: String?) {
        marketplaceUrl = MarketplacePolicy.validatedURL(raw: rawURL)
    }

    /// Fetches a read-only LindeX USD quote for `amount` L$ on `agni`/`aditi`.
    /// Returns `.idle` on non-Second Life grids and degrades cleanly to
    /// `.unavailable` when offline or unauthenticated.
    func fetchLindeXQuote(amount: Int) async -> LindeXQuoteState {
        await lindeXQuoteService.quote(
            gridKey: activeGridKey,
            amount: amount,
            agentId: selfId,
            sessionId: activeSessionId
        )
    }

    /// Refreshes both L$ balance and the Received Items inventory folder after
    /// dismissing the in-app Marketplace Safari sheet, and refreshes SLM listings
    /// when merchant mode is active.
    func refreshAfterMarketplaceDismissal() {
        let plan = MarketplacePolicy.returnPlan
        if plan.refreshBalance {
            refreshLindenBalance()
        }
        if plan.refreshReceivedItems {
            let folderId = InventoryTabsPolicy.receivedItemsFolderId(inventorySnapshot)
                ?? inventorySnapshot.rootId
            if let folderId {
                fetchInventoryFolder(id: folderId) { _ in }
            }
        }
        if isMarketplaceSlmSupported && marketplaceMerchantStatus.isMerchant {
            Task { @MainActor [weak self] in
                _ = try? await self?.fetchMarketplaceListings()
            }
        }
    }

    // MARK: - Marketplace Listings (SLM API)

    /// Returns merged listing tuples for `tab`, combining cached SLM listings with
    /// local child folders under `FT_MARKETPLACE_LISTINGS` so unassociated folders
    /// appear in `.all` and `.unassociated`.
    func marketplaceListings(matching tab: MarketplaceListingFilterTab = .all) -> [MarketplaceListingTuple] {
        var merged = marketplaceListingsByFolderId
        for folder in inventorySnapshot.marketplaceListingFolders() {
            if var existing = merged[folder.id] {
                if existing.name.isEmpty {
                    existing.name = folder.name
                }
                if existing.versionFolderId == nil {
                    existing.versionFolderId = inventorySnapshot.marketplaceVersionFolders(in: folder.id).first?.id
                }
                merged[folder.id] = existing
            } else {
                let versionId = inventorySnapshot.marketplaceVersionFolders(in: folder.id).first?.id
                let countOnHand = versionId.map {
                    MarketplaceListingValidator.computeStockCount(versionFolderId: $0, in: inventorySnapshot)
                } ?? -1
                merged[folder.id] = MarketplaceListingTuple(
                    listingFolderId: folder.id,
                    listingId: 0,
                    versionFolderId: versionId,
                    isListed: false,
                    countOnHand: countOnHand,
                    name: folder.name,
                    editUrl: nil
                )
            }
        }
        return merged.values
            .filter { $0.matches(tab: tab) }
            .sorted { lhs, rhs in
                let left = lhs.name.lowercased()
                let right = rhs.name.lowercased()
                if left != right { return left < right }
                return lhs.listingFolderId.uuidString < rhs.listingFolderId.uuidString
            }
    }

    /// Runs local pre-activation validation (matching `LLFloaterMarketplaceValidation`)
    /// and caches the result in `lastMarketplaceValidation`.
    @discardableResult
    func validateMarketplaceListing(
        folderId: UUID,
        versionFolderId: UUID? = nil
    ) -> MarketplaceValidationResult {
        let resolvedVersionId = versionFolderId
            ?? marketplaceListingsByFolderId[folderId]?.versionFolderId
        let result = MarketplaceListingValidator.validate(
            listingFolderId: folderId,
            versionFolderId: resolvedVersionId,
            in: inventorySnapshot
        )
        lastMarketplaceValidation = result
        return result
    }

    /// Resolves a validated web listing editor URL for `MarketplaceSafariSheetContainer`.
    func marketplaceListingEditURL(for folderId: UUID) -> URL? {
        guard let listing = marketplaceListingsByFolderId[folderId] else { return nil }
        return MarketplaceSlmClient.webEditorURL(
            for: listing,
            marketplaceBaseURL: marketplaceUrl
        )
    }

    /// Initializes SLM merchant status via `GET <cap>/merchant` (`LLMarketplaceData::initializeSLM`).
    @discardableResult
    func initializeMarketplaceSLM() async -> MarketplaceMerchantStatus {
        guard hasActiveSession else {
            marketplaceMerchantStatus = .unavailable(
                reason: MarketplaceSlmError.noActiveSession.bannerMessage()
            )
            return marketplaceMerchantStatus
        }
        guard let capURL = marketplaceSlmCapUrl else {
            marketplaceMerchantStatus = .unavailable(
                reason: MarketplaceSlmError.capabilityUnavailable.bannerMessage()
            )
            return marketplaceMerchantStatus
        }
        guard let url = MarketplaceSlmClient.endpointURL(
            baseCapURL: capURL,
            route: "merchant",
            policy: endpointSecurityPolicy
        ) else {
            marketplaceMerchantStatus = .unavailable(
                reason: MarketplaceSlmError.invalidCapabilityURL.bannerMessage()
            )
            return marketplaceMerchantStatus
        }

        marketplaceMerchantStatus = .initializing
        marketplaceSyncError = nil
        isSyncingMarketplaceListings = true
        defer { isSyncingMarketplaceListings = false }

        do {
            let request = MarketplaceSlmClient.makeRequest(url: url, method: "GET")
            let (data, response) = try await performMarketplaceSlmRequest(request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            let status = MarketplaceSlmClient.parseMerchantStatus(statusCode: statusCode, data: data)
            marketplaceMerchantStatus = status
            if case .unavailable(let reason) = status {
                marketplaceSyncError = reason
            }
            return status
        } catch {
            let reason = MarketplaceSlmError
                .networkError(error.localizedDescription)
                .bannerMessage()
            marketplaceMerchantStatus = .unavailable(reason: reason)
            marketplaceSyncError = reason
            return marketplaceMerchantStatus
        }
    }

    /// Fetches all SLM listings via `GET <cap>/listings` (`LLMarketplaceData::getSLMListings`).
    @discardableResult
    func fetchMarketplaceListings() async throws -> [MarketplaceListingTuple] {
        let capURL = try validatedSlmCapabilityURL()
        guard let url = MarketplaceSlmClient.endpointURL(
            baseCapURL: capURL,
            route: "listings",
            policy: endpointSecurityPolicy
        ) else {
            throw MarketplaceSlmError.invalidCapabilityURL
        }

        isSyncingMarketplaceListings = true
        marketplaceSyncError = nil
        defer { isSyncingMarketplaceListings = false }

        do {
            let request = MarketplaceSlmClient.makeRequest(url: url, method: "GET")
            let (data, response) = try await performMarketplaceSlmRequest(request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            if statusCode == 403 || statusCode == 404 {
                marketplaceMerchantStatus = .notMerchant
                throw MarketplaceSlmError.notMerchant
            }
            guard (200 ... 299).contains(statusCode) else {
                throw MarketplaceSlmError.httpStatus(statusCode)
            }
            let fetched = try MarketplaceSlmClient.parseListingsResponse(data: data)
            var nextMap: [UUID: MarketplaceListingTuple] = [:]
            for var item in fetched {
                if item.name.isEmpty, let folder = inventorySnapshot.folders[item.listingFolderId] {
                    item.name = folder.name
                }
                nextMap[item.listingFolderId] = item
            }
            marketplaceListingsByFolderId = nextMap
            if marketplaceMerchantStatus == .unknown || marketplaceMerchantStatus == .initializing {
                marketplaceMerchantStatus = .merchant
            }
            return marketplaceListings(matching: .all)
        } catch let slmError as MarketplaceSlmError {
            marketplaceSyncError = slmError.bannerMessage()
            throw slmError
        } catch {
            let wrapped = MarketplaceSlmError.networkError(error.localizedDescription)
            marketplaceSyncError = wrapped.bannerMessage()
            throw wrapped
        }
    }

    /// Creates a new SLM listing for `folderId` via `POST <cap>/listings` (`LLMarketplaceData::createListing`).
    @discardableResult
    func createMarketplaceListing(
        folderId: UUID,
        name: String? = nil
    ) async throws -> MarketplaceListingTuple {
        let capURL = try validatedSlmCapabilityURL()
        guard let url = MarketplaceSlmClient.endpointURL(
            baseCapURL: capURL,
            route: "listings",
            policy: endpointSecurityPolicy
        ) else {
            throw MarketplaceSlmError.invalidCapabilityURL
        }

        let resolvedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? inventorySnapshot.folders[folderId]?.name
            ?? "Marketplace Listing"
        let versionId = inventorySnapshot.marketplaceVersionFolders(in: folderId).first?.id
        let countOnHand = versionId.map {
            MarketplaceListingValidator.computeStockCount(versionFolderId: $0, in: inventorySnapshot)
        }

        isSyncingMarketplaceListings = true
        marketplaceSyncError = nil
        defer { isSyncingMarketplaceListings = false }

        do {
            let body = try MarketplaceSlmClient.encodeCreateListingBody(
                folderId: folderId,
                name: resolvedName,
                versionFolderId: versionId,
                countOnHand: countOnHand
            )
            let request = MarketplaceSlmClient.makeRequest(url: url, method: "POST", body: body)
            let (data, response) = try await performMarketplaceSlmRequest(request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200 ... 299).contains(statusCode) else {
                throw MarketplaceSlmError.httpStatus(statusCode)
            }
            let created = try MarketplaceSlmClient.parseSingleListingResponse(
                data: data,
                fallbackFolderId: folderId,
                fallbackName: resolvedName
            )
            marketplaceListingsByFolderId[folderId] = created
            return created
        } catch let slmError as MarketplaceSlmError {
            marketplaceSyncError = slmError.bannerMessage()
            throw slmError
        } catch {
            let wrapped = MarketplaceSlmError.networkError(error.localizedDescription)
            marketplaceSyncError = wrapped.bannerMessage()
            throw wrapped
        }
    }

    /// Activates or deactivates an associated SLM listing via `PUT <cap>/listing/<id>`
    /// (`LLMarketplaceData::activateListing`). Runs local pre-activation validation
    /// before activating (`isListed == true`).
    @discardableResult
    func activateMarketplaceListing(
        folderId: UUID,
        isListed: Bool
    ) async throws -> MarketplaceListingTuple {
        guard var current = marketplaceListingsByFolderId[folderId], current.isAssociated else {
            throw MarketplaceSlmError.listingNotAssociated
        }
        if isListed {
            let validation = validateMarketplaceListing(
                folderId: folderId,
                versionFolderId: current.versionFolderId
            )
            guard validation.isValid else {
                let err = MarketplaceSlmError.validationFailed(validation.issues)
                marketplaceSyncError = err.bannerMessage()
                throw err
            }
            if current.versionFolderId == nil {
                current.versionFolderId = validation.versionFolderId
            }
        }
        return try await updateMarketplaceListingOnServer(
            listingId: current.listingId,
            folderId: folderId,
            versionFolderId: current.versionFolderId,
            isListed: isListed,
            countOnHand: nil,
            fallbackName: current.name
        )
    }

    /// Assigns the active version folder for a listing via `PUT <cap>/listing/<id>`
    /// (`LLMarketplaceData::setVersionFolder`).
    @discardableResult
    func setMarketplaceVersionFolder(
        listingFolderId: UUID,
        versionFolderId: UUID
    ) async throws -> MarketplaceListingTuple {
        guard let current = marketplaceListingsByFolderId[listingFolderId], current.isAssociated else {
            throw MarketplaceSlmError.listingNotAssociated
        }
        let stockCount = MarketplaceListingValidator.computeStockCount(
            versionFolderId: versionFolderId,
            in: inventorySnapshot
        )
        return try await updateMarketplaceListingOnServer(
            listingId: current.listingId,
            folderId: listingFolderId,
            versionFolderId: versionFolderId,
            isListed: nil,
            countOnHand: stockCount,
            fallbackName: current.name
        )
    }

    /// Associates a local listing folder with an existing SLM listing ID via
    /// `PUT <cap>/listing/<id>` (`LLMarketplaceData::associateListing`).
    @discardableResult
    func associateMarketplaceListing(
        folderId: UUID,
        listingId: Int
    ) async throws -> MarketplaceListingTuple {
        guard listingId > 0 else {
            throw MarketplaceSlmError.invalidListingId
        }
        let folderName = inventorySnapshot.folders[folderId]?.name ?? ""
        let versionId = inventorySnapshot.marketplaceVersionFolders(in: folderId).first?.id
        return try await updateMarketplaceListingOnServer(
            listingId: listingId,
            folderId: folderId,
            versionFolderId: versionId,
            isListed: nil,
            countOnHand: nil,
            fallbackName: folderName
        )
    }

    /// Recalculates stock count from `FT_MARKETPLACE_STOCK` folders inside the active
    /// version folder and syncs `count_on_hand` via `PUT <cap>/listing/<id>`
    /// (`LLMarketplaceData::updateCountOnHand`).
    @discardableResult
    func syncMarketplaceStockCount(
        listingFolderId: UUID
    ) async throws -> MarketplaceListingTuple {
        guard let current = marketplaceListingsByFolderId[listingFolderId], current.isAssociated else {
            throw MarketplaceSlmError.listingNotAssociated
        }
        let versionId = current.versionFolderId
            ?? inventorySnapshot.marketplaceVersionFolders(in: listingFolderId).first?.id
        let countOnHand = versionId.map {
            MarketplaceListingValidator.computeStockCount(versionFolderId: $0, in: inventorySnapshot)
        } ?? -1
        return try await updateMarketplaceListingOnServer(
            listingId: current.listingId,
            folderId: listingFolderId,
            versionFolderId: versionId,
            isListed: nil,
            countOnHand: countOnHand,
            fallbackName: current.name
        )
    }

    /// Deletes an SLM listing association via `DELETE <cap>/listing/<id>`
    /// (`LLMarketplaceData::deleteListing`).
    func deleteMarketplaceListing(folderId: UUID) async throws {
        guard let current = marketplaceListingsByFolderId[folderId], current.isAssociated else {
            throw MarketplaceSlmError.listingNotAssociated
        }
        let capURL = try validatedSlmCapabilityURL()
        guard let url = MarketplaceSlmClient.endpointURL(
            baseCapURL: capURL,
            route: "listing/\(current.listingId)",
            policy: endpointSecurityPolicy
        ) else {
            throw MarketplaceSlmError.invalidCapabilityURL
        }

        isSyncingMarketplaceListings = true
        marketplaceSyncError = nil
        defer { isSyncingMarketplaceListings = false }

        do {
            let request = MarketplaceSlmClient.makeRequest(url: url, method: "DELETE")
            let (_, response) = try await performMarketplaceSlmRequest(request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200 ... 299).contains(statusCode) else {
                throw MarketplaceSlmError.httpStatus(statusCode)
            }
            marketplaceListingsByFolderId.removeValue(forKey: folderId)
        } catch let slmError as MarketplaceSlmError {
            marketplaceSyncError = slmError.bannerMessage()
            throw slmError
        } catch {
            let wrapped = MarketplaceSlmError.networkError(error.localizedDescription)
            marketplaceSyncError = wrapped.bannerMessage()
            throw wrapped
        }
    }

    private func validatedSlmCapabilityURL() throws -> URL {
        guard hasActiveSession else {
            throw MarketplaceSlmError.noActiveSession
        }
        guard let capURL = marketplaceSlmCapUrl else {
            throw MarketplaceSlmError.capabilityUnavailable
        }
        return capURL
    }

    private func updateMarketplaceListingOnServer(
        listingId: Int,
        folderId: UUID,
        versionFolderId: UUID?,
        isListed: Bool?,
        countOnHand: Int?,
        fallbackName: String
    ) async throws -> MarketplaceListingTuple {
        let capURL = try validatedSlmCapabilityURL()
        guard let url = MarketplaceSlmClient.endpointURL(
            baseCapURL: capURL,
            route: "listing/\(listingId)",
            policy: endpointSecurityPolicy
        ) else {
            throw MarketplaceSlmError.invalidCapabilityURL
        }

        isSyncingMarketplaceListings = true
        marketplaceSyncError = nil
        defer { isSyncingMarketplaceListings = false }

        do {
            let body = try MarketplaceSlmClient.encodeUpdateListingBody(
                listingFolderId: folderId,
                versionFolderId: versionFolderId,
                isListed: isListed,
                countOnHand: countOnHand
            )
            let request = MarketplaceSlmClient.makeRequest(url: url, method: "PUT", body: body)
            let (data, response) = try await performMarketplaceSlmRequest(request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200 ... 299).contains(statusCode) else {
                throw MarketplaceSlmError.httpStatus(statusCode)
            }
            var updated: MarketplaceListingTuple
            if data.isEmpty {
                var existing = marketplaceListingsByFolderId[folderId] ?? MarketplaceListingTuple(
                    listingFolderId: folderId,
                    listingId: listingId,
                    name: fallbackName
                )
                existing.listingId = listingId
                if let versionFolderId { existing.versionFolderId = versionFolderId }
                if let isListed { existing.isListed = isListed }
                if let countOnHand { existing.countOnHand = countOnHand }
                updated = existing
            } else {
                updated = try MarketplaceSlmClient.parseSingleListingResponse(
                    data: data,
                    fallbackFolderId: folderId,
                    fallbackName: fallbackName
                )
                if updated.listingId == 0 {
                    updated.listingId = listingId
                }
                if updated.versionFolderId == nil {
                    updated.versionFolderId = versionFolderId
                }
            }
            marketplaceListingsByFolderId[folderId] = updated
            return updated
        } catch let slmError as MarketplaceSlmError {
            marketplaceSyncError = slmError.bannerMessage()
            throw slmError
        } catch {
            let wrapped = MarketplaceSlmError.networkError(error.localizedDescription)
            marketplaceSyncError = wrapped.bannerMessage()
            throw wrapped
        }
    }

    private func performMarketplaceSlmRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        if let customTransport = onPerformMarketplaceSlmRequest {
            return try await customTransport(request)
        }
        return try await capabilityHttpSessionHolder.boundedData(
            for: request,
            maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
        )
    }

    func clearPaymentState() {
        lindenBalance = nil
        paymentNotices = []
        paymentTarget = nil
        activeGridKey = nil
        activeSessionId = nil
        buyCurrencyUrl = nil
        marketplaceUrl = nil
        marketplaceMerchantStatus = .unknown
        marketplaceListingsByFolderId = [:]
        isSyncingMarketplaceListings = false
        marketplaceSyncError = nil
        lastMarketplaceValidation = nil
        let quoteService = lindeXQuoteService
        Task { await quoteService.clearCache() }
        objectOwnerIds = [:]
        groupOwnedObjects = [:]
        groupNames = [:]
        membershipGroupNames = [:]
        knownAgentNames = [:]
        requestedGroupNameIds = []
        objectPropertiesById = [:]
        taskInventoryByObjectId = [:]
        latestTransactionRecords = []
        nextLocalPaymentNoticeId = -1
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
        let nilId = GroupOwnedObjectOwnerResolver.nilUUID
        if let ownerId, ownerId != nilId {
            objectOwnerIds[objectId] = ownerId
        }
        guard hasActiveSession else {
            return .loadFailed(reason: "Not connected to Second Life.")
        }
        guard let handler = onRequestObjectPayPrice else {
            return .loadFailed(reason: "Pay-price service unavailable.")
        }
        return handler(objectId)
    }

    func requestObjectPayPrice(objectId: UUID, ownerId: UUID?) async -> PaymentPayPriceOutcome {
        let nilId = GroupOwnedObjectOwnerResolver.nilUUID
        if let ownerId, ownerId != nilId {
            objectOwnerIds[objectId] = ownerId
        }
        if objectPropertiesById[objectId] == nil {
            _ = await requestObjectProperties(objectId: objectId)
        }
        if let asyncHandler = onRequestObjectPayPriceAsync {
            return await asyncHandler(objectId)
        }
        guard let handler = onRequestObjectPayPrice else {
            return .pendingCoreVerb
        }
        return handler(objectId)
    }

    func requestObjectProperties(
        objectId: UUID,
        forceRefresh: Bool = false
    ) async -> ObjectSaleMetadata? {
        if !forceRefresh, let cached = objectPropertiesById[objectId] {
            return cached
        }
        guard hasActiveSession, let handler = onRequestObjectProperties else {
            return nil
        }
        guard let metadata = await handler(objectId) else {
            return nil
        }
        applyObjectSaleMetadata(metadata)
        return metadata
    }

    func requestTaskInventory(objectId: UUID) async -> [ShoppingTaskItem]? {
        guard hasActiveSession, let handler = onFetchShoppingTaskInventory else {
            return nil
        }
        let items = await handler(objectId)
        if let items {
            taskInventoryByObjectId[objectId] = items
        }
        return items
    }

    private func validateObjectBuyPreconditions(
        saleType: Int,
        salePrice: Int
    ) -> (clampedPrice: Int, denial: BuyObjectResult?) {
        guard hasActiveSession else {
            return (0, .disconnected)
        }
        guard ObjectBuySheetLogic.isForSale(saleType: saleType) else {
            return (0, .invalidSale(reason: "This object is not for sale."))
        }
        let clampedPrice = ObjectBuySheetLogic.clampedPrice(salePrice)
        if ObjectBuySheetLogic.isUnaffordable(balance: lindenBalance, price: clampedPrice),
           let balance = lindenBalance {
            return (clampedPrice, .insufficientBalance(balance: balance, price: clampedPrice))
        }
        if clampedPrice > 0,
           !LindenTransferGridPolicy.allowsLiveTransfer(
               gridKey: activeGridKey,
               maintainerFlagEnabled: maintainerLiveTransfersEnabled
           ) {
            return (
                clampedPrice,
                .invalidSale(reason: L10n.Shell.Payment.transferDisabled.localized(in: .current))
            )
        }
        return (clampedPrice, nil)
    }

    func buyObject(
        objectId: UUID,
        localId: Int64,
        saleType: Int,
        salePrice: Int,
        objectName: String
    ) async -> BuyObjectResult {
        let (clampedPrice, denial) = validateObjectBuyPreconditions(
            saleType: saleType,
            salePrice: salePrice
        )
        if let denial {
            return denial
        }
        let result: BuyObjectResult
        if let handler = onBuyObject {
            result = await handler(objectId, localId, saleType, clampedPrice, objectName)
        } else {
            result = await objectCommerceGateway.buyObject(
                localId: localId,
                saleType: saleType,
                salePrice: clampedPrice,
                hasSession: hasActiveSession
            )
        }
        if case .sent = result {
            refreshLindenBalance()
            if clampedPrice > 0 {
                recordOutgoingSpend(
                    id: allocateLocalPaymentNoticeId(),
                    amount: clampedPrice,
                    targetId: objectId,
                    targetName: objectName,
                    isResident: false,
                    timestampMs: spendLedgerClockMs()
                )
            }
        }
        return result
    }

    func paymentOwnerName(for target: PaymentTarget) -> String? {
        switch target {
        case .resident(_, let name):
            return name
        case .inWorldObject(let objectId, _, _, let ownerId):
            let nilId = GroupOwnedObjectOwnerResolver.nilUUID
            let resolvedOwnerId: UUID? = if let groupId = groupOwnedObjects[objectId], groupId != nilId {
                groupId
            } else {
                GroupOwnedObjectOwnerResolver.resolveOwnerId(
                    knownOwnerId: ownerId,
                    objectOwnerId: objectOwnerIds[objectId]
                )
            }
            return GroupOwnedObjectOwnerResolver.knownObjectOwnerName(
                objectId: objectId,
                ownerId: resolvedOwnerId,
                groupOwnedObjectIds: Set(groupOwnedObjects.keys),
                groupNames: groupNames,
                membershipNames: membershipGroupNames,
                knownAgentNames: knownAgentNames
            )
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
        let knownIds = Set(groupNames.keys).union(membershipGroupNames.keys)
        let missing = GroupOwnedObjectOwnerResolver.freshGroupNameRequests(
            wanted: wanted,
            knownGroupIds: knownIds,
            alreadyRequested: requestedGroupNameIds
        )
        for id in missing { requestedGroupNameIds.insert(id) }
        return missing
    }

    func noteGroupName(groupId: UUID, name: String) {
        groupNames[groupId] = name
        if !latestTransactionRecords.isEmpty {
            rebuildPaymentNoticesFromLedger()
        }
        onGroupNameResolved?(groupId, name)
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
        guard case .valid(let validatedAmount) = validation else {
            return .rejected(reason: validation)
        }
        if isResident {
            guard onPayResident != nil else { return .disconnected }
        } else {
            guard onPayObject != nil else { return .disconnected }
        }
        guard LindenTransferGridPolicy.allowsLiveTransfer(
            gridKey: activeGridKey,
            maintainerFlagEnabled: maintainerLiveTransfersEnabled
        ) else {
            return .transferGated
        }
        let cleanDescription = PaymentValidator.sanitizeDescription(description)
        switch target {
        case .resident(let id, _):
            onPayResident?(id, validatedAmount, cleanDescription)
        case .inWorldObject(let id, let name, _, _):
            let objectLabel = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let wireDescription = objectLabel.isEmpty ? cleanDescription : PaymentValidator.sanitizeDescription(objectLabel)
            onPayObject?(id, validatedAmount, wireDescription)
        }
        refreshLindenBalance()

        let noticeId = allocateLocalPaymentNoticeId()
        let timestampMs = spendLedgerClockMs()
        let notice = PaymentNotice(
            id: noticeId,
            direction: .outgoing,
            status: .sent,
            targetId: target.targetId,
            targetName: target.initialName,
            isResident: isResident,
            ownerName: ownerName,
            amount: validatedAmount,
            description: cleanDescription,
            simulatorMessage: "",
            balanceAfter: lindenBalance.map { $0 - validatedAmount },
            timestampMs: timestampMs
        )
        paymentNotices = LindenPaymentHistoryStore.record(notice, into: paymentNotices)
        persistPaymentHistory(nowMs: max(spendLedgerClockMs(), timestampMs))
        recordOutgoingSpend(
            id: noticeId,
            amount: validatedAmount,
            targetId: target.targetId,
            targetName: target.initialName,
            isResident: isResident,
            timestampMs: timestampMs
        )
        return .sent(notice: notice)
    }

    // MARK: - Inventory & Favourites (Reactive — No `.value_` Polling)

    /// No-op compatibility hook: `inventorySnapshot` updates reactively
    /// from `session.inventory` (`StateFlow`).
    func refreshInventorySnapshot() {}

    func isInventoryFavourite(itemId: UUID) -> Bool {
        inventoryFavouriteIds.contains(itemId)
    }

    func toggleInventoryFavourite(itemId: UUID, resolvedDestination: SlurlDestination? = nil) {
        let isNowFavourite: Bool
        if inventoryFavouriteIds.contains(itemId) {
            inventoryFavouriteIds.remove(itemId)
            isNowFavourite = false
        } else {
            inventoryFavouriteIds.insert(itemId)
            isNowFavourite = true
        }
        if let resolvedDestination {
            resolvedLandmarkDestinations[itemId] = resolvedDestination
        }
        guard let account = inventoryFavouritesAccount else { return }
        InventoryFavouritesStore.save(inventoryFavouriteIds, gridKey: account.gridKey, name: account.name)
        syncFavoriteLandmarkCacheForToggle(
            itemId: itemId,
            isFavourite: isNowFavourite,
            resolvedDestination: resolvedDestination,
            account: account
        )
    }

    /// Returns all currently cached landmark destinations resolved during this session.
    var cachedLandmarkDestinations: [UUID: SlurlDestination] {
        resolvedLandmarkDestinations
    }

    /// Returns the cached destination for `itemId`, if already resolved during this session.
    func resolvedLandmarkDestination(for itemId: UUID) -> SlurlDestination? {
        resolvedLandmarkDestinations[itemId]
    }

    /// Fetches and parses a Second Life / OpenSim landmark asset over the
    /// `ViewerAsset` capability when available.
    func fetchLandmarkAsset(assetId: UUID) async -> ParsedLandmarkAssetData? {
        // Session 1872 (Android 691e2e19): sentinel texture
        // ids name no landmark asset; refuse before session,
        // capability, handler, or disk use.
        guard CapabilityAssetSentinelPolicy.mayFetch(id: assetId) else {
            return nil
        }
        guard hasActiveSession,
              let capUrl = viewerAssetCapUrl,
              (try? endpointSecurityPolicy.validateUrl(capUrl)) != nil
        else {
            return nil
        }
        if let handler = onFetchLandmarkAsset {
            return await handler(assetId, capUrl, notecardSessionHolder.currentSession)
        }
        // Session 1832: no production assignment exists
        // for the handler seam, so the default path
        // downloads via the policy holder's bounded
        // pinned transport (like fetchGestureAsset /
        // fetchNotecard) instead of always returning nil
        // and leaving landmark resolution dead live.
        // Non-2xx and unparsable payloads fail closed.
        guard let url = LandmarkViewerAssetURL.build(
            capUrl: capUrl, assetId: assetId,
            policy: endpointSecurityPolicy
        ) else {
            return nil
        }
        let request = NotecardFetchSession.makeRequest(url: url)
        guard let (data, response) = try? await notecardSessionHolder.boundedData(
            for: request,
            maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
        ) else {
            return nil
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            return nil
        }
        return LandmarkOrganizationPolicy.parseLandmarkAsset(
            String(decoding: data, as: UTF8.self)
        )
    }

    /// Caches the resolved region and coordinates of a landmark during a live
    /// session. If the landmark is already starred, immediately persists it to
    /// `LoginDestinationStore` for the login `Start at` menu.
    func recordResolvedLandmarkDestination(
        itemId: UUID,
        label: String,
        destination: SlurlDestination
    ) {
        resolvedLandmarkDestinations[itemId] = destination
        guard inventoryFavouriteIds.contains(itemId),
              let account = inventoryFavouritesAccount else {
            return
        }
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLabel = trimmedLabel.isEmpty
            ? (inventoryItem(id: itemId)?.name ?? destination.region)
            : trimmedLabel
        LoginDestinationStore.saveFavoriteLandmark(
            gridKey: account.gridKey,
            name: account.name,
            label: resolvedLabel,
            regionName: destination.region,
            x: destination.x,
            y: destination.y,
            z: destination.z,
            defaults: loginDestinationDefaults
        )
    }

    private func inventoryItem(id: UUID) -> InventoryItemInfo? {
        for items in inventorySnapshot.items.values {
            if let match = items.first(where: { $0.id == id }) {
                return match
            }
        }
        return nil
    }

    private func syncFavoriteLandmarkCacheForToggle(
        itemId: UUID,
        isFavourite: Bool,
        resolvedDestination: SlurlDestination?,
        account: (gridKey: String, name: String)
    ) {
        guard let item = inventoryItem(id: itemId),
              item.assetType == InventoryActionPolicy.assetLandmark else {
            return
        }
        if isFavourite {
            let destination = resolvedDestination
                ?? resolvedLandmarkDestinations[itemId]
                ?? SlurlParser.parseUrl(item.description)
            if let destination {
                LoginDestinationStore.saveFavoriteLandmark(
                    gridKey: account.gridKey,
                    name: account.name,
                    label: item.name,
                    regionName: destination.region,
                    x: destination.x,
                    y: destination.y,
                    z: destination.z,
                    defaults: loginDestinationDefaults
                )
            }
        } else {
            LoginDestinationStore.removeFavoriteLandmark(
                gridKey: account.gridKey,
                name: account.name,
                label: item.name,
                defaults: loginDestinationDefaults
            )
        }
    }

    func gestures(triggers: [LocalChatGestureTrigger] = []) -> [TextModeGesture] {
        let triggersByItemId = Dictionary(
            triggers.map { ($0.itemId, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let allItems: [InventoryItemInfo] = inventorySnapshot.items.values.flatMap { $0 }
        return allItems
            .filter { $0.assetType == InventoryActionPolicy.assetGesture }
            .map { item in
                let liveTrigger = triggersByItemId[item.id]
                let cached = gestureMetadataByItemId[item.id]
                let rawTrigger = liveTrigger?.trigger ?? cached?.trigger
                let trigger = rawTrigger?.trimmingCharacters(in: .whitespacesAndNewlines)
                let rawReplaceWith = liveTrigger?.replaceWith ?? cached?.replaceWith
                let replaceWith = rawReplaceWith?.trimmingCharacters(in: .whitespacesAndNewlines)
                return TextModeGesture(
                    id: item.id.uuidString,
                    itemId: item.id,
                    assetId: item.assetId,
                    name: item.name,
                    description: item.description,
                    isActive: activeGestureIds.contains(item.id),
                    trigger: (trigger?.isEmpty == false) ? trigger : nil,
                    replaceWith: (replaceWith?.isEmpty == false) ? replaceWith : nil,
                    shortcutLabel: cached?.shortcutLabel,
                    canModify: item.canOwnerModify
                )
            }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    /// Looks up the full `InventoryItemInfo` for a loaded gesture item ID.
    func inventoryItemForGesture(id: UUID) -> InventoryItemInfo? {
        guard let item = inventoryItem(id: id),
              item.assetType == InventoryActionPolicy.assetGesture else {
            return nil
        }
        return item
    }

    /// Records metadata from a fetched gesture asset, guarded by
    /// item+asset (session 1527): if the item was replaced with a
    /// new asset or removed while the fetch was in flight, the stale
    /// metadata is dropped instead of overwriting the current
    /// entry. Returns whether the metadata was cached.
    @discardableResult
    func cacheGestureMetadata(
        itemId: UUID,
        fetchedAssetId: UUID,
        from asset: GestureAsset
    ) -> Bool {
        guard GestureLoadedMetadataPolicy.shouldCacheLoadedMetadata(
            fetchedAssetId: fetchedAssetId,
            currentAssetId: inventoryItemForGesture(id: itemId)?.assetId
        ) else {
            return false
        }
        cacheGestureMetadata(itemId: itemId, from: asset)
        return true
    }

    /// Records parsed trigger/shortcut metadata for a gesture item so the list
    /// displays badges immediately after loading or saving in the editor.
    /// Unguarded: for authored documents (create/save/initial draft),
    /// which are the newest state. Fetched assets use the
    /// `fetchedAssetId` overload above.
    func cacheGestureMetadata(itemId: UUID, from asset: GestureAsset) {
        let trimmedTrigger = asset.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReplace = asset.replaceWith.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedKey = max(asset.key, 0)
        let normalizedMask = normalizedKey == 0 ? 0 : max(asset.mask, 0)
        gestureMetadataByItemId[itemId] = GestureListMetadata(
            trigger: trimmedTrigger.isEmpty ? nil : trimmedTrigger,
            replaceWith: trimmedReplace.isEmpty ? nil : trimmedReplace,
            shortcutLabel: asset.shortcutDisplayLabel,
            key: normalizedKey,
            mask: normalizedMask
        )
    }

    /// Fetches and parses a Second Life v2 gesture asset via `ViewerAsset?gesture_id=<uuid>`.
    func fetchGestureAsset(assetId: UUID) async throws -> GestureAsset {
        // Session 1872 (Android 691e2e19): sentinel texture
        // ids name no gesture asset; refuse before session,
        // capability, handler, or disk use.
        guard CapabilityAssetSentinelPolicy.mayFetch(id: assetId) else {
            throw InventoryBridgeError.unsupportedVerb
        }
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        guard let capUrl = viewerAssetCapUrl else {
            throw InventoryBridgeError.noViewerAssetCap
        }
        guard let url = GestureViewerAssetURL.build(
            capUrl: capUrl,
            assetId: assetId,
            policy: endpointSecurityPolicy
        ) else {
            throw InventoryBridgeError.badCapUrl
        }
        let data: Data
        if let handler = onFetchGestureAsset {
            data = try await handler(assetId, url, notecardSessionHolder.currentSession)
        } else {
            let request = NotecardFetchSession.makeRequest(url: url)
            let (rawData, response) = try await notecardSessionHolder.boundedData(
                for: request,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200 ..< 300).contains(status) else {
                throw InventoryBridgeError.gestureFetchFailed(status)
            }
            data = rawData
        }
        guard let parsed = GestureAssetCodec.parse(data) else {
            throw InventoryBridgeError.gestureParseFailed
        }
        return parsed
    }

    /// Creates a new `AT_GESTURE` (asset type 21) inventory item in `folderId`
    /// (defaulting to the Gestures system folder) via `NewFileAgentInventory`
    /// (or an injected handler) and returns it.
    func createGesture(
        name: String,
        description: String = "",
        initialDocument: GestureAsset = .empty,
        folderId: UUID? = nil
    ) async throws -> InventoryItemInfo {
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedName = String(
            (trimmedName.isEmpty ? "New Gesture" : trimmedName)
                .prefix(AssetUploadPayloadPreparer.maxNameLength)
        )
        let cleanedDescription = String(
            description.trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(AssetUploadPayloadPreparer.maxDescriptionLength)
        )
        let folderId = folderId ?? uploadFolderId(forTypeDefault: InventoryActionPolicy.assetGesture)

        if let handler = onCreateGesture {
            let created = try await handler(folderId, cleanedName, cleanedDescription, initialDocument)
            guard hasActiveSession else { throw InventoryBridgeError.noSession }
            if let created {
                upsertLocalInventoryItem(created)
                cacheGestureMetadata(itemId: created.id, from: initialDocument)
                await refreshFolderBestEffort(folderId)
                return created
            }
            throw InventoryBridgeError.gestureUploadFailed("Could not create gesture inventory item.")
        }

        guard let capUrl = uploadCapabilityUrl else {
            throw InventoryBridgeError.gestureCreateUnavailable
        }
        guard (try? endpointSecurityPolicy.validateUrl(capUrl)) != nil else {
            throw InventoryBridgeError.badCapUrl
        }

        let encodedPayload = GestureAssetCodec.serialize(initialDocument)
        let request = NewFileAgentInventoryRequest(
            folderId: folderId,
            name: cleanedName,
            description: cleanedDescription,
            assetType: "gesture",
            inventoryType: "gesture",
            expectedUploadCost: 0,
            nextOwnerMask: AssetUploadLogic.fullPermissionsMask
        )
        let completion: CapabilityUploadCompletion
        do {
            completion = try await capabilityUploadClient.uploadNewFileAgentInventory(
                capUrl: capUrl,
                request: request,
                payload: encodedPayload,
                endpointPolicy: endpointSecurityPolicy
            )
        } catch let error as AssetUploadBridgeError {
            throw InventoryBridgeError.gestureUploadFailed(error.localizedDescription)
        }
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }

        if let itemId = completion.inventoryItemId {
            let created = InventoryItemInfo(
                id: itemId,
                parentId: folderId,
                name: cleanedName,
                assetType: InventoryActionPolicy.assetGesture,
                description: cleanedDescription,
                assetId: completion.assetId,
                invType: InventoryActionPolicy.assetGesture
            )
            upsertLocalInventoryItem(created)
            cacheGestureMetadata(itemId: created.id, from: initialDocument)
            await refreshFolderBestEffort(folderId)
            return created
        }

        await refreshFolderBestEffort(folderId)
        if let matched = (inventorySnapshot.items[folderId] ?? []).first(where: {
            $0.assetType == InventoryActionPolicy.assetGesture && $0.assetId == completion.assetId
        }) {
            cacheGestureMetadata(itemId: matched.id, from: initialDocument)
            return matched
        }

        let fallback = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: cleanedName,
            assetType: InventoryActionPolicy.assetGesture,
            description: cleanedDescription,
            assetId: completion.assetId,
            invType: InventoryActionPolicy.assetGesture
        )
        upsertLocalInventoryItem(fallback)
        cacheGestureMetadata(itemId: fallback.id, from: initialDocument)
        return fallback
    }

    /// Uploads edited gesture content in place via `UpdateGestureAgentInventory`,
    /// updates local inventory metadata, and refreshes active triggers and folder state.
    @discardableResult
    func saveGestureAsset(
        item: InventoryItemInfo,
        document: GestureAsset,
        description: String? = nil
    ) async throws -> UUID {
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        guard item.canOwnerModify else {
            throw InventoryBridgeError.gestureModifyPermissionDenied
        }
        let encodedPayload = GestureAssetCodec.serialize(document)
        let uploadedAssetId: UUID?
        if let handler = onSaveGesture {
            do {
                uploadedAssetId = try await handler(item.id, encodedPayload)
            } catch let error as InventoryBridgeError {
                throw error
            } catch {
                throw InventoryBridgeError.gestureUploadFailed(error.localizedDescription)
            }
        } else {
            guard let capUrl = updateGestureAgentInventoryCapUrl else {
                throw InventoryBridgeError.noUpdateGestureCap
            }
            guard (try? endpointSecurityPolicy.validateUrl(capUrl)) != nil else {
                throw InventoryBridgeError.badCapUrl
            }
            do {
                let completion = try await capabilityUploadClient.updateGestureAgentInventory(
                    capUrl: capUrl,
                    itemId: item.id,
                    encodedGestureData: encodedPayload,
                    endpointPolicy: endpointSecurityPolicy
                )
                uploadedAssetId = completion.assetId
            } catch let error as AssetUploadBridgeError {
                throw InventoryBridgeError.gestureUploadFailed(error.localizedDescription)
            }
        }
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }

        let updatedDescription: String
        if let description {
            updatedDescription = String(
                description.trimmingCharacters(in: .whitespacesAndNewlines)
                    .prefix(AssetUploadPayloadPreparer.maxDescriptionLength)
            )
        } else {
            updatedDescription = item.description
        }

        // A masked sentinel completion asset (null
        // marker from the update parser) keeps the
        // item's existing asset id until the folder
        // refresh lands; never stamp a sentinel.
        let readableAssetId = uploadedAssetId.flatMap {
            CapabilityAssetSentinelPolicy.newTextAssetIdAfterSave($0)
        } ?? item.assetId
        let updated = InventoryItemInfo(
            id: item.id,
            parentId: item.parentId,
            name: item.name,
            assetType: item.assetType,
            description: updatedDescription,
            assetId: readableAssetId,
            invType: item.invType,
            flags: item.flags,
            creatorId: item.creatorId,
            ownerId: item.ownerId,
            lastOwnerId: item.lastOwnerId,
            groupId: item.groupId,
            groupOwned: item.groupOwned,
            baseMask: item.baseMask,
            ownerMask: item.ownerMask,
            groupMask: item.groupMask,
            everyoneMask: item.everyoneMask,
            nextOwnerMask: item.nextOwnerMask,
            saleType: item.saleType,
            salePrice: item.salePrice,
            creationDate: item.creationDate,
            crc32: item.crc32
        )
        upsertLocalInventoryItem(updated)
        cacheGestureMetadata(itemId: item.id, from: document)
        onRefreshGestureTriggers?()
        await refreshFolderBestEffort(item.parentId)
        return readableAssetId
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

    /// Combines `landmarks()`, inventory item `assetId`/`isLink` metadata, and
    /// `LandmarkFavoritesStore.pinnedLandmarkIds` into a favorites-first,
    /// deduplicated evacuation candidate list filtered by
    /// `RegionRestartEvacuationPolicy.evacuationLandmarks`.
    func regionRestartEvacuationLandmarks() -> [RegionRestartLandmark] {
        let allItems: [InventoryItemInfo] = inventorySnapshot.items.values.flatMap { $0 }
        var itemsById: [String: InventoryItemInfo] = [:]
        itemsById.reserveCapacity(allItems.count)
        for item in allItems {
            itemsById[item.id.uuidString.lowercased()] = item
        }

        let pinnedOrder: [String: Int] = Dictionary(
            landmarkFavoritesStore.pinnedLandmarkIds.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )

        var candidates: [RegionRestartLandmark] = []
        var includedItemIds = Set<String>()

        for landmark in landmarks() {
            let normalizedId = landmark.id.lowercased()
            let item = itemsById[normalizedId]
            let assetId = item?.assetId?.uuidString.lowercased()
            let isLink = item?.isLink ?? false
            let isFavourite = landmarkFavoritesStore.isPinned(landmark.id)
            candidates.append(RegionRestartLandmark(
                itemId: landmark.id,
                assetId: assetId,
                label: landmark.name,
                isFavourite: isFavourite,
                isLink: isLink
            ))
            includedItemIds.insert(normalizedId)
        }

        for item in allItems where item.isLink {
            let normalizedId = item.id.uuidString.lowercased()
            guard !includedItemIds.contains(normalizedId) else { continue }
            let linkedTarget = item.assetId.flatMap { itemsById[$0.uuidString.lowercased()] }
            let isLandmarkLink = item.invType == InventoryActionPolicy.assetLandmark
                || linkedTarget?.assetType == InventoryActionPolicy.assetLandmark
            guard isLandmarkLink else { continue }
            let resolvedAssetId = (linkedTarget?.assetId ?? item.assetId)?.uuidString.lowercased()
            let isFavourite = landmarkFavoritesStore.isPinned(item.id.uuidString)
            candidates.append(RegionRestartLandmark(
                itemId: item.id.uuidString,
                assetId: resolvedAssetId,
                label: item.name,
                isFavourite: isFavourite,
                isLink: true
            ))
            includedItemIds.insert(normalizedId)
        }

        let orderedCandidates = candidates.enumerated().sorted { lhs, rhs in
            let lhsRank = pinnedOrder[lhs.element.itemId.lowercased()]
            let rhsRank = pinnedOrder[rhs.element.itemId.lowercased()]
            switch (lhsRank, rhsRank) {
            case (let l?, let r?):
                return l < r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.offset < rhs.offset
            }
        }.map(\.element)

        return RegionRestartEvacuationPolicy.evacuationLandmarks(orderedCandidates)
    }

    /// Resolves the resident's system Landmarks folder (`typeDefault == 3`),
    /// falling back to a folder named "Landmarks" when present.
    func landmarksFolderId() -> UUID? {
        if let systemFolder = inventorySnapshot.folders.values.first(
            where: { $0.typeDefault == InventoryActionPolicy.assetLandmark }
        ) {
            return systemFolder.id
        }
        return inventorySnapshot.folders.values.first(
            where: { $0.name.caseInsensitiveCompare("Landmarks") == .orderedSame }
        )?.id
    }

    /// Lazily fetches the Landmarks folder once when a region-restart warning
    /// activates and no evacuation landmarks are cached yet.
    @discardableResult
    func ensureRegionRestartLandmarksLoaded(forNotificationId notificationId: String? = nil) -> Bool {
        guard hasActiveSession else { return false }
        guard regionRestartEvacuationLandmarks().isEmpty else { return false }
        guard !isLoadingRegionRestartLandmarks else { return false }
        if let notificationId, lastRegionRestartLandmarkFetchNotificationId == notificationId {
            return false
        }
        guard let folderId = landmarksFolderId() else { return false }

        isLoadingRegionRestartLandmarks = true
        lastRegionRestartLandmarkFetchNotificationId = notificationId
        fetchInventoryFolder(id: folderId) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isLoadingRegionRestartLandmarks = false
            }
        }
        return true
    }

    func nearbyObjects() -> [TextModeObject] {
        onNearbyObjects?() ?? []
    }

    // MARK: - Object Properties, Commerce & Task Inventory Gateways

    var objectPropertiesCapabilityStatus: CapabilityAvailability {
        objectPropertiesGateway.capabilityStatus
    }

    var objectCommerceCapabilityStatus: CapabilityAvailability {
        objectCommerceGateway.capabilityStatus
    }

    var taskInventoryCapabilityStatus: CapabilityAvailability {
        taskInventoryGateway.capabilityStatus
    }

    var canPreviewObjectPurchase: Bool {
        objectCommerceCapabilityStatus == .available || baseCapabilities.buyObject
    }

    var canMutateTaskInventory: Bool {
        taskInventoryCapabilityStatus == .available || baseCapabilities.taskInventory
    }

    func objectProperties(localId: Int64) -> ObjectPropertiesSnapshot? {
        objectPropertiesGateway.cachedProperties(localId: localId, hasSession: hasActiveSession)
    }

    @discardableResult
    func requestObjectProperties(localId: Int64) -> CapabilityAvailability {
        objectPropertiesGateway.requestProperties(localId: localId, hasSession: hasActiveSession)
    }

    func taskInventoryContents(localId: Int64) -> [ShoppingTaskItem]? {
        taskInventoryGateway.cachedContents(localId: localId, hasSession: hasActiveSession)
    }

    @discardableResult
    func requestTaskInventory(localId: Int64) -> CapabilityAvailability {
        taskInventoryGateway.requestContents(localId: localId, hasSession: hasActiveSession)
    }

    func copyTaskInventoryToInventory(localId: Int64) -> TaskInventoryActionResult {
        taskInventoryGateway.copyToInventory(localId: localId, hasSession: hasActiveSession)
    }

    func copyTaskInventoryAndWear(localId: Int64) -> TaskInventoryActionResult {
        taskInventoryGateway.copyAndWear(localId: localId, hasSession: hasActiveSession)
    }

    func copyTaskInventoryItem(localId: Int64, item: ShoppingTaskItem) -> TaskInventoryActionResult {
        taskInventoryGateway.copyItem(localId: localId, item: item, hasSession: hasActiveSession)
    }

    func removeTaskInventoryItem(localId: Int64, item: ShoppingTaskItem) -> TaskInventoryActionResult {
        taskInventoryGateway.removeItem(localId: localId, item: item, hasSession: hasActiveSession)
    }

    @discardableResult
    func playGesture(itemId: String) -> Bool {
        // Session 1893: muted gestures never play, bridge
        // handler or fallback (Android areGesturesEnabled
        // gate in playGesture).
        guard gesturesEnabled else { return false }
        // Session 1872 (Android 691e2e19): a gesture item
        // whose asset id is a sentinel texture id is never
        // played or activated over the circuit.
        if let itemUuid = UUID(uuidString: itemId),
           let assetId = inventoryItemForGesture(id: itemUuid)?.assetId,
           !CapabilityAssetSentinelPolicy.mayFetch(id: assetId) {
            return false
        }
        if let onPlayGesture {
            return onPlayGesture(itemId)
        }
        // Mirror cycle 1017: no session-bridge player is
        // wired, so fall back to the s1891 host - fetch
        // the item's asset and execute its steps (Android
        // playGestureItem load-then-execute). Accepted
        // only when connected with a fetchable asset id;
        // the gestures-enabled gate above (s1893) covers
        // this fallback and the bridge handler alike.
        guard hasActiveSession,
              let itemUuid = UUID(uuidString: itemId),
              let assetId = inventoryItemForGesture(
                  id: itemUuid)?.assetId,
              CapabilityAssetSentinelPolicy.mayFetch(
                  id: assetId) else {
            return false
        }
        Task { [weak self] in
            _ = await self?.playGestureAsset(
                assetId: assetId, itemId: itemUuid)
        }
        return true
    }

    @discardableResult
    func playGestureAsset(assetId: String) -> Bool {
        // Session 1893: muted gestures never play (see
        // playGesture).
        guard gesturesEnabled else { return false }
        // Session 1872 (Android 691e2e19): sentinel texture
        // ids name no gesture asset to play.
        if let assetUuid = UUID(uuidString: assetId),
           !CapabilityAssetSentinelPolicy.mayFetch(id: assetUuid) {
            return false
        }
        if let onPlayGestureAsset {
            return onPlayGestureAsset(assetId)
        }
        guard hasActiveSession,
              let assetUuid = UUID(uuidString: assetId),
              CapabilityAssetSentinelPolicy.mayFetch(
                  id: assetUuid) else {
            return false
        }
        Task { [weak self] in
            _ = await self?.playGestureAsset(
                assetId: assetUuid)
        }
        return true
    }

    /// Mirror cycle 1017: fetch a gesture asset and run
    /// its steps through the s1891 host (Android
    /// playGesture load-then-executeGestureSteps).
    /// Sentinel ids and a missing session refuse before
    /// any fetch; a fetch/parse failure or cancellation
    /// reports false (the host stops started animations
    /// on cancellation). Fetched metadata is cached
    /// under the item+asset guard when the item is known.
    @discardableResult
    func playGestureAsset(
        assetId: UUID,
        itemId: UUID? = nil
    ) async -> Bool {
        // Session 1893: muted gestures refuse before any
        // fetch, like sentinel ids and a missing session.
        guard gesturesEnabled,
              CapabilityAssetSentinelPolicy.mayFetch(
                  id: assetId),
              hasActiveSession else {
            return false
        }
        do {
            let asset = try await fetchGestureAsset(
                assetId: assetId)
            if let itemId {
                cacheGestureMetadata(
                    itemId: itemId,
                    fetchedAssetId: assetId,
                    from: asset)
            }
            guard hasActiveSession else { return false }
            try await executeGestureSteps(asset)
            return true
        } catch {
            return false
        }
    }

    /// Session 1891: run a parsed gesture's steps through
    /// GestureStepExecutionHost (Android
    /// executeGestureSteps). Live animation steps go to
    /// the existing start/stop animation handlers; sound
    /// and chat steps fail closed when their sink is
    /// unwired. Local preview never touches live sinks.
    func executeGestureSteps(
        _ asset: GestureAsset,
        localOnly: Bool = false
    ) async throws {
        var sinks = GestureStepExecutionHost.Sinks()
        sinks.animation = { [weak self] assetId, start in
            guard let self else { return }
            if start {
                onStartAnimation?(assetId.uuidString)
            } else {
                onStopAnimation?(assetId.uuidString)
            }
        }
        sinks.sound = { [weak self] assetId in
            self?.onGestureSoundTrigger?(assetId)
        }
        sinks.chat = { [weak self] text in
            self?.onGestureChat?(text)
        }
        sinks.localChat = { [weak self] text in
            self?.onGestureLocalChat?(text)
        }
        sinks.localSound = { [weak self] assetId in
            self?.onGestureLocalSound?(assetId)
        }
        sinks.stopLocalPreview = { [weak self] in
            self?.onStopGestureLocalPreview?()
        }
        sinks.isConnected = { [weak self] in
            self?.hasActiveSession ?? false
        }
        try await GestureStepExecutionHost.execute(
            steps: asset.steps,
            localOnly: localOnly,
            sinks: sinks)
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

    /// Outcome of Avatar Health's Stop Animations & Revoke Permissions action.
    enum AvatarHealthRevokeResult: Equatable {
        case sent(wireIds: [UInt32])
        case offline
        case transportUnavailable(stoppedAnimations: Bool)
    }

    /// Stops all active animations and dispatches `RevokePermissions` (Low 193)
    /// followed by `ForceScriptControlRelease` (Low 192) when connected.
    @discardableResult
    func stopAnimationsAndRevokePermissions() -> AvatarHealthRevokeResult {
        guard isConnected else {
            return .offline
        }
        stopAllAnimations()
        guard let dispatcher = onDispatchScriptWireMessage else {
            return .transportUnavailable(stoppedAnimations: true)
        }
        let messages: [ScriptWireIdPolicy.Message] = [
            ScriptWireIdPolicy.revokePermissions,
            ScriptWireIdPolicy.forceScriptControlRelease,
        ]
        var dispatchedWireIds: [UInt32] = []
        for message in messages where dispatcher(message) {
            dispatchedWireIds.append(message.wireId)
        }
        guard !dispatchedWireIds.isEmpty else {
            return .transportUnavailable(stoppedAnimations: true)
        }
        return .sent(wireIds: dispatchedWireIds)
    }

    // MARK: - Docked Animation Explorer

    /// Replaces the published self-avatar animation history from the live core session stream.
    func applyRecentSelfAnimations(_ entries: [AnimationExplorerHistoryEntry]) {
        let bounded = entries.count > AnimationExplorerHistoryStore.maxEntries
            ? Array(entries.prefix(AnimationExplorerHistoryStore.maxEntries))
            : entries
        if bounded != recentSelfAnimations {
            recentSelfAnimations = bounded
            animationExplorerRevision &+= 1
        }
    }

    /// Merges signaled self-avatar `(animationId, sequenceId, sourceObjectId)` entries into
    /// the local bounded history store (self-avatar-only, newest-first, max 100).
    @discardableResult
    func applySignaledSelfAnimations(
        avatarId: UUID,
        signaled: [AnimationExplorerSignaledEntry],
        timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> Bool {
        selfAnimationHistoryStore.setSelfAvatarId(selfId)
        guard selfAnimationHistoryStore.applyAvatarAnimation(
            avatarId: avatarId,
            signaled: signaled,
            timestampMs: timestampMs
        ) else {
            return false
        }
        recentSelfAnimations = selfAnimationHistoryStore.entries
        animationExplorerRevision &+= 1
        return true
    }

    /// Evicts tracked self-avatar animation history if `avatarId` was removed from the scene.
    @discardableResult
    func evictSelfAnimationHistoryIfRemoved(avatarId: UUID) -> Bool {
        guard selfAnimationHistoryStore.evictOnAvatarRemoved(avatarId) else {
            return false
        }
        recentSelfAnimations = []
        animationExplorerRevision &+= 1
        return true
    }

    /// Prunes inactive (`active == false`) history entries on memory pressure while
    /// preserving currently playing animations.
    @discardableResult
    func pruneInactiveAnimationHistoryForMemoryPressure() -> Int {
        let prunedLocal = selfAnimationHistoryStore.pruneInactiveForMemoryPressure()
        let before = recentSelfAnimations.count
        recentSelfAnimations.removeAll { !$0.active }
        let prunedPublished = before - recentSelfAnimations.count
        if prunedPublished > 0 {
            animationExplorerRevision &+= 1
        }
        return max(prunedLocal, prunedPublished)
    }

    /// Stops a single animation on the self avatar without pausing client-side AO and
    /// optimistically marks it inactive in the published history.
    @discardableResult
    func stopSingleAnimationForExplorer(_ animationId: UUID) -> Bool {
        guard isConnected, AnimationExplorerPolicy.nonZeroUUID(animationId) != nil else {
            return false
        }
        stopAnimation(id: animationId.uuidString.lowercased())
        _ = selfAnimationHistoryStore.markAnimationStopped(animationId)
        var changed = false
        recentSelfAnimations = recentSelfAnimations.map { entry in
            if entry.animationId == animationId && entry.active {
                changed = true
                return AnimationExplorerHistoryEntry(
                    animationId: entry.animationId,
                    sequenceId: entry.sequenceId,
                    sourceObjectId: entry.sourceObjectId,
                    startedAtMs: entry.startedAtMs,
                    active: false
                )
            }
            return entry
        }
        if changed {
            animationExplorerRevision &+= 1
        }
        return true
    }

    /// Stops a single animation and sends targeted `RevokePermissions` for its paired
    /// `sourceObjectId` (never `Uuid.ZERO` and never self) without pausing client-side AO.
    @discardableResult
    func stopAndRevokeAnimationSourceForExplorer(
        animationId: UUID,
        sourceObjectId: UUID?
    ) -> (stopped: Bool, revoked: Bool) {
        guard isConnected else {
            return (false, false)
        }
        let stopped = stopSingleAnimationForExplorer(animationId)
        guard let cleanSource = AnimationExplorerPolicy.nonZeroUUID(sourceObjectId),
              cleanSource != selfId else {
            return (stopped, false)
        }
        let revoked = onRevokeObjectPermissions?(
            cleanSource,
            AnimationExplorerPolicy.allRevocablePermissionsMask
        ) ?? false
        return (stopped, revoked)
    }

    /// Requests missing object properties and avatar/owner names for animation sources,
    /// and resolves any decoded `.anim` `basePriority` values.
    func refreshAnimationExplorerMetadata(for entries: [AnimationExplorerHistoryEntry]) {
        guard isConnected, !entries.isEmpty else { return }
        let sourceIds = Array(
            Set(entries.compactMap { AnimationExplorerPolicy.nonZeroUUID($0.sourceObjectId) })
        )
        if !sourceIds.isEmpty {
            onRequestAnimationSourceMetadata?(sourceIds)
        }
        let animIds = Array(Set(entries.map(\.animationId)))
        if let resolved = onResolveAnimationPriorities?(animIds), !resolved.isEmpty {
            var updated = animationPrioritiesById
            var changed = false
            for (animId, priority) in resolved where updated[animId] != priority {
                updated[animId] = priority
                changed = true
            }
            if changed {
                animationPrioritiesById = updated
                animationExplorerRevision &+= 1
            }
        }
    }

    /// Builds resolved `AnimationExplorerRow` models for the docked Animation Explorer panel.
    func buildAnimationExplorerRows(
        activePreviewAnimId: UUID?,
        blacklistedIds: Set<UUID>,
        unknownSourceLabel: String
    ) -> [AnimationExplorerRow] {
        let sceneObjects = onSceneObjectsForAnimationExplorer?() ?? [:]
        let objectProps = onObjectPropertiesForAnimationExplorer?() ?? [:]
        let avatarNames = onAvatarNamesForAnimationExplorer?() ?? [:]
        var objectOwners: [UUID: UUID] = [:]
        for (fullId, props) in objectProps {
            if let ownerId = AnimationExplorerPolicy.nonZeroUUID(props.ownerId) {
                objectOwners[fullId] = ownerId
            }
        }
        return AnimationExplorerPolicy.buildRows(
            entries: recentSelfAnimations,
            selfId: selfId,
            sceneObjects: sceneObjects,
            objectProperties: objectProps,
            objectOwners: objectOwners,
            avatarNames: avatarNames,
            activePreviewAnimId: activePreviewAnimId,
            blacklistedIds: blacklistedIds,
            priorityLookup: { [animationPrioritiesById] animId in
                animationPrioritiesById[animId]
            },
            unknownSourceLabel: unknownSourceLabel
        )
    }

    /// Permanently blacklists an animation source object or avatar via `AssetBlacklistStore`.
    @discardableResult
    func blacklistAnimationSource(
        sourceObjectId: UUID,
        sourceName: String,
        isAvatar: Bool
    ) -> Bool {
        guard let cleanSource = AnimationExplorerPolicy.nonZeroUUID(sourceObjectId),
              cleanSource != selfId else {
            return false
        }
        let added = onBlacklistAnimationSource?(cleanSource, sourceName, isAvatar) ?? false
        if added {
            animationExplorerRevision &+= 1
        }
        return added
    }

    @discardableResult
    func createLandmark(name: String, description: String = "") -> Bool {
        onCreateLandmark?(name, description) ?? false
    }

    func touchObject(localId: Int64) {
        onTouchObject?(localId)
    }

    func touchObject(
        localId: Int64,
        face: Int,
        uv: (Float, Float),
        st: (Float, Float),
        position: (Float, Float, Float)? = nil
    ) {
        onTouchObjectFace?(localId, face, uv, st, position)
    }

    func grabObject(localId: Int64) {
        onGrabObject?(localId)
    }

    func releaseGrab(localId: Int64) {
        onReleaseGrab?(localId)
    }

    func sitOnGround() {
        let restrictions = RlvaRuntimeEnforcementCoordinator.runSitRestrictions(from: rlvaRestrictions)
        let decision = RlvaRunSitLockPolicy.sitOnGroundDecision(
            restrictions: restrictions,
            isSeatedOrParented: onIsAvatarSeated?() ?? false
        )
        switch decision {
        case .allow:
            rlvaSitBlockedNotice = nil
            onSitOnGround?()
        case .blocked(let block):
            rlvaSitBlockedNotice = RlvaRuntimeEnforcementCoordinator.sitBlockedNotice(for: block)
        }
    }

    @discardableResult
    func sitOnObject(
        objectId: UUID?,
        localId: Int64,
        avatarDistanceMeters: Double? = nil,
        forceSit: Bool = false
    ) -> Bool {
        let restrictions = RlvaRuntimeEnforcementCoordinator.runSitRestrictions(from: rlvaRestrictions)
        let resolvedDistance = avatarDistanceMeters ?? onAvatarDistanceToObject?(objectId, localId)
        let decision = RlvaRunSitLockPolicy.sitOnDecision(
            restrictions: restrictions,
            avatarDistanceMeters: resolvedDistance,
            isSeated: onIsAvatarSeated?() ?? false,
            forceSit: forceSit
        )
        switch decision {
        case .allow:
            rlvaSitBlockedNotice = nil
            return onSitOnObject?(objectId, localId) ?? false
        case .blocked(let block):
            rlvaSitBlockedNotice = RlvaRuntimeEnforcementCoordinator.sitBlockedNotice(for: block)
            return false
        }
    }

    func standUp() {
        let restrictions = RlvaRuntimeEnforcementCoordinator.runSitRestrictions(from: rlvaRestrictions)
        guard restrictions.canUnsit else {
            rlvaSitBlockedNotice = RlvaRuntimeEnforcementCoordinator.sitBlockedNotice(for: .unsitLocked)
            return
        }
        rlvaSitBlockedNotice = nil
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

    /// Session 1842: the scene/session's current
    /// `TextureEntry` for `localId`, or nil when no
    /// adapter supplies one. Read-only; dispatch still
    /// goes through `applyLegacyObjectTexture`.
    func textureEntryForObject(localId: Int64) -> TextureEntry? {
        guard localId > 0, let handler = onTextureEntryForObject else {
            return nil
        }
        return handler(localId)
    }

    /// Rezzes a new basic prim shape at `position` (`ObjectAdd`, Medium 1).
    @discardableResult
    func createPrim(
        preset: PrimCreationPreset,
        at position: SIMD3<Float>,
        scale: SIMD3<Float>? = nil
    ) -> Bool {
        guard hasActiveSession, let handler = onCreatePrim else {
            return false
        }
        return handler(preset, BuildStudioObjectTransform.clampPosition(position), scale.map(BuildStudioObjectTransform.clampScale))
    }

    /// Updates an object's position, rotation, and/or scale (`MultipleObjectUpdate`, Medium 2).
    @discardableResult
    func updateObjectTransform(
        localId: Int64,
        transform: BuildStudioObjectTransform,
        typeMask: Int = MultipleObjectUpdateTypeMask.allTransforms
    ) -> Bool {
        guard hasActiveSession,
              localId > 0,
              (typeMask & 0x07) != 0,
              transform.hasFiniteComponents,
              let handler = onUpdateObjectTransform else {
            return false
        }
        return handler(localId, transform, typeMask)
    }

    /// Updates a prim or linked child transform (`MultipleObjectUpdate`, Medium 2).
    /// When `isLinkedChild` is false, sets `MultipleObjectUpdateTypeMask.linkedSet` (`0x08`)
    /// so the simulator transforms the entire linkset; when true, omits `0x08` to edit only the target prim.
    @discardableResult
    func updateObjectTransform(
        localId: Int64,
        transform: BuildStudioObjectTransform,
        isLinkedChild: Bool
    ) -> Bool {
        let mask = isLinkedChild
            ? MultipleObjectUpdateTypeMask.allTransforms
            : (MultipleObjectUpdateTypeMask.allTransforms | MultipleObjectUpdateTypeMask.linkedSet)
        return updateObjectTransform(localId: localId, transform: transform, typeMask: mask)
    }

    /// Commits position-only updates for multiple objects (e.g., Align tool), using
    /// `MultipleObjectUpdateTypeMask.position` (plus `.linkedSet` when `editLinked` is false).
    @discardableResult
    func updateObjectPositions(
        _ updates: [(localId: Int64, transform: BuildStudioObjectTransform)],
        editLinked: Bool
    ) -> (allAccepted: Bool, rejectedLocalIds: [Int64]) {
        guard !updates.isEmpty else { return (false, []) }
        let mask = editLinked
            ? MultipleObjectUpdateTypeMask.position
            : (MultipleObjectUpdateTypeMask.position | MultipleObjectUpdateTypeMask.linkedSet)
        var rejected: [Int64] = []
        for entry in updates {
            let accepted = updateObjectTransform(
                localId: entry.localId,
                transform: entry.transform,
                typeMask: mask
            )
            if !accepted {
                rejected.append(entry.localId)
            }
        }
        return (rejected.isEmpty, rejected)
    }

    /// Updates a prim's geometric shape parameters (`ObjectShape`, Low 98).
    @discardableResult
    func updateObjectShape(
        localId: Int64,
        shape: BuildStudioPrimShapeDraft
    ) -> Bool {
        guard hasActiveSession, localId > 0, let handler = onUpdateObjectShape else {
            return false
        }
        return handler(localId, shape.clamped())
    }

    /// Updates an object's physics, temporary, and phantom flags (`ObjectFlagUpdate`, Low 94).
    @discardableResult
    func updateObjectFlags(
        localId: Int64,
        flags: BuildStudioObjectFlags
    ) -> Bool {
        guard hasActiveSession, localId > 0, let handler = onUpdateObjectFlags else {
            return false
        }
        return handler(localId, flags)
    }

    /// Updates an object's extra parameters block (`ObjectExtraParams`, Low 99).
    @discardableResult
    func updateObjectExtraParams(
        localId: Int64,
        paramType: Int,
        inUse: Bool,
        data: [UInt8]
    ) -> Bool {
        guard hasActiveSession, localId > 0, let handler = onUpdateObjectExtraParams else {
            return false
        }
        return handler(localId, paramType, inUse, data)
    }

    /// Updates an object's physical material (`ObjectMaterial`, Low 97).
    @discardableResult
    func setObjectMaterial(
        localId: Int64,
        material: BuildStudioPhysicalMaterial
    ) -> Bool {
        guard hasActiveSession, localId > 0, let handler = onSetObjectMaterial else {
            return false
        }
        return handler(localId, material.rawValue)
    }

    /// Updates an object's physics shape type and physical properties (`ObjectFlagUpdate` ExtraPhysics, Low 94).
    @discardableResult
    func updateObjectPhysics(
        localId: Int64,
        flags: BuildStudioObjectFlags,
        physics: BuildStudioPhysicsProperties
    ) -> Bool {
        guard hasActiveSession, localId > 0, let handler = onUpdateObjectPhysics else {
            return false
        }
        return handler(localId, flags, physics.clamped())
    }

    /// Dispatches all validated Features tab settings for a single object in one pass.
    @discardableResult
    func applyObjectFeatures(
        localId: Int64,
        flags: BuildStudioObjectFlags,
        draft: BuildStudioFeaturesDraft
    ) -> Bool {
        guard hasActiveSession, localId > 0 else {
            return false
        }
        let clamped = draft.clamped()
        let animeshOk = updateObjectExtraParams(
            localId: localId,
            paramType: BuildStudioExtraParamType.extendedMesh,
            inUse: clamped.animatedMesh,
            data: clamped.encodedAnimatedMeshBytes()
        )
        let flexOk = updateObjectExtraParams(
            localId: localId,
            paramType: BuildStudioExtraParamType.flexible,
            inUse: clamped.flexibleEnabled,
            data: clamped.encodedFlexibleBytes()
        )
        let lightOk = updateObjectExtraParams(
            localId: localId,
            paramType: BuildStudioExtraParamType.light,
            inUse: clamped.lightEnabled,
            data: clamped.encodedLightBytes()
        )
        let lightImageInUse = clamped.lightEnabled && clamped.lightImage.isSpotlight
        let lightImageOk = updateObjectExtraParams(
            localId: localId,
            paramType: BuildStudioExtraParamType.lightImage,
            inUse: lightImageInUse,
            data: clamped.encodedLightImageBytes()
        )
        let probeOk = updateObjectExtraParams(
            localId: localId,
            paramType: BuildStudioExtraParamType.reflectionProbe,
            inUse: clamped.reflectionProbeEnabled,
            data: clamped.encodedReflectionProbeBytes()
        )
        let materialOk = setObjectMaterial(localId: localId, material: clamped.physicalMaterial)
        let physicsOk = updateObjectPhysics(localId: localId, flags: flags, physics: clamped.physics)
        return animeshOk && flexOk && lightOk && lightImageOk && probeOk && materialOk && physicsOk
    }

    /// Links two or more prims into a linkset (`ObjectLink`, Low 115).
    @discardableResult
    func linkObjects(localIds: [Int64]) -> Bool {
        let valid = Array(Set(localIds.filter { $0 > 0 }))
        guard hasActiveSession, valid.count >= 2, let handler = onLinkObjects else {
            return false
        }
        return handler(localIds.filter { $0 > 0 })
    }

    /// Unlinks prims from a linkset (`ObjectDelink`, Low 116).
    @discardableResult
    func delinkObjects(localIds: [Int64]) -> Bool {
        let valid = localIds.filter { $0 > 0 }
        guard hasActiveSession, !valid.isEmpty, let handler = onDelinkObjects else {
            return false
        }
        return handler(valid)
    }

    /// Duplicates one or more prims with a region-space offset (`ObjectDuplicate`, Low 90).
    @discardableResult
    func duplicateObjects(
        localIds: [Int64],
        offset: SIMD3<Float> = SIMD3<Float>(0.5, 0.0, 0.0)
    ) -> Bool {
        let valid = localIds.filter { $0 > 0 }
        guard hasActiveSession, !valid.isEmpty, let handler = onDuplicateObjects else {
            return false
        }
        return handler(valid, offset)
    }

    /// Takes or takes a copy of one or more prims into inventory (`DeRezObject`, Low 291).
    @discardableResult
    func deRezObjects(
        localIds: [Int64],
        action: BuildStudioDeRezAction,
        destinationFolderId: UUID? = nil
    ) -> Bool {
        let valid = localIds.filter { $0 > 0 }
        guard hasActiveSession, !valid.isEmpty, let handler = onDeRezObjects else {
            return false
        }
        return handler(valid, action, destinationFolderId)
    }

    /// Resets an LSL script inside an object (`ScriptReset`, Low 246).
    @discardableResult
    func resetObjectScript(objectId: UUID, itemId: UUID) -> Bool {
        guard hasActiveSession, let handler = onResetObjectScript else {
            return false
        }
        return handler(objectId, itemId)
    }

    /// Renames an in-world object (`ObjectName`, Low 107; clamped to 63 UTF-8 bytes).
    @discardableResult
    func setObjectName(localId: Int64, name: String) -> Bool {
        guard hasActiveSession, localId > 0, let handler = onSetObjectName else {
            return false
        }
        let clamped = BuildStudioGeneralValidator.clampUtf8(
            name,
            maxBytes: BuildStudioGeneralValidator.maxNameBytes
        )
        return handler(localId, clamped)
    }

    /// Updates an in-world object's description (`ObjectDescription`, Low 108; clamped to 127 UTF-8 bytes).
    @discardableResult
    func setObjectDescription(localId: Int64, description: String) -> Bool {
        guard hasActiveSession, localId > 0, let handler = onSetObjectDescription else {
            return false
        }
        let clamped = BuildStudioGeneralValidator.clampUtf8(
            description,
            maxBytes: BuildStudioGeneralValidator.maxDescriptionBytes
        )
        return handler(localId, clamped)
    }

    /// Updates an object's permission bitmask (`ObjectPermissions`, Low 105).
    @discardableResult
    func setObjectPermissions(
        localId: Int64,
        field: BuildStudioPermissionField,
        set: Bool,
        mask: Int64,
        override: Bool = false
    ) -> Bool {
        guard hasActiveSession, localId > 0, mask != 0, let handler = onSetObjectPermissions else {
            return false
        }
        return handler(localId, field.rawValue, set, mask, override)
    }

    /// Updates an object's sale type and price (`ObjectSaleInfo`, Low 106).
    @discardableResult
    func setObjectSaleInfo(
        localId: Int64,
        saleType: Int,
        salePrice: Int
    ) -> Bool {
        guard hasActiveSession, localId > 0, salePrice >= 0, let handler = onSetObjectSaleInfo else {
            return false
        }
        let clampedType = min(max(saleType, 0), 3)
        return handler(localId, clampedType, salePrice)
    }

    /// Updates an object's left-click action (`ObjectClickAction`, Low 95).
    @discardableResult
    func setObjectClickAction(localId: Int64, clickAction: Int) -> Bool {
        guard hasActiveSession, localId > 0, let handler = onSetObjectClickAction else {
            return false
        }
        return handler(localId, clickAction)
    }

    /// Dispatches all validated Build Studio General tab UDP writes and refreshes
    /// `ObjectProperties` from the simulator so local caches match server-clamped state.
    func applyObjectGeneralProperties(
        localId: Int64,
        objectId: UUID?,
        update: BuildStudioValidatedGeneralUpdate
    ) async -> (
        dispatched: Bool,
        refreshedSaleMetadata: ObjectSaleMetadata?,
        refreshedWorldMetadata: WorldObjectMetadata?
    ) {
        guard hasActiveSession, localId > 0 else {
            return (false, nil, nil)
        }
        let nameSent = setObjectName(localId: localId, name: update.name)
        let descSent = setObjectDescription(localId: localId, description: update.descriptionText)
        var permsSent = true
        for command in update.permissionCommands {
            let sent = setObjectPermissions(
                localId: localId,
                field: command.field,
                set: command.set,
                mask: command.mask
            )
            permsSent = permsSent && sent
        }
        let saleSent = setObjectSaleInfo(
            localId: localId,
            saleType: update.saleType,
            salePrice: update.salePrice
        )
        let clickSent = setObjectClickAction(
            localId: localId,
            clickAction: update.clickAction
        )

        let dispatched = nameSent && descSent && permsSent && saleSent && clickSent
        guard dispatched else {
            return (false, nil, nil)
        }

        var refreshedSale: ObjectSaleMetadata?
        var refreshedWorld: WorldObjectMetadata?
        if let objectId {
            refreshedSale = await requestObjectProperties(objectId: objectId, forceRefresh: true)
            refreshedWorld = objectPropertiesByLocalId[localId]
        }
        if refreshedWorld == nil {
            refreshedWorld = await inspectObject(localId: localId)
        }
        return (true, refreshedSale, refreshedWorld)
    }

    /// Moves a currently grabbed object (`ObjectGrabUpdate`, Low 118).
    @discardableResult
    func moveGrabbedObject(
        localId: Int64,
        offset: [Float],
        position: [Float],
        timeSinceLastMs: Int64 = 50
    ) -> Bool {
        guard hasActiveSession, localId > 0, offset.count >= 3, position.count >= 3,
              let handler = onMoveGrabbedObject else {
            return false
        }
        return handler(localId, offset, position, timeSinceLastMs)
    }

    /// Executes a single batched multi-face PBR material commit via the wired session bridge.
    func commitPbrMaterialBatch(
        objectId: UUID?,
        localId: Int64? = nil,
        sides: [Int],
        nextState: BuildStudioPbrEditorState
    ) async throws -> Bool {
        guard hasActiveSession, let handler = onCommitPbrMaterialBatch else {
            return false
        }
        return try await handler(objectId, localId, sides, nextState)
    }

    /// Posts one batched `ModifyMaterialParams` LLSD XML request through
    /// `capabilityHttpSessionHolder` after validating `capabilities["ModifyMaterialParams"]`
    /// with `endpointSecurityPolicy.validateUrl`.
    func postModifyMaterialParamsBatch(
        objectId: UUID,
        sides: [Int],
        nextState: BuildStudioPbrEditorState,
        urlSession: URLSession? = nil
    ) async throws -> Bool {
        guard !LocalTextureRegistry.containsSyntheticUuid(in: nextState) else {
            return false
        }
        guard hasActiveSession,
              let rawCapUrl = modifyMaterialParamsCapUrl else {
            return false
        }
        let policy = endpointSecurityPolicy
        guard (try? policy.validateUrl(rawCapUrl)) != nil else {
            return false
        }
        let holder = capabilityHttpSessionHolder
        let client = ModifyMaterialParamsClient { request in
            let (data, response): (Data, URLResponse)
            if let urlSession {
                (data, response) = try await urlSession.boundedData(
                    for: request,
                    maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                )
            } else {
                (data, response) = try await holder.boundedData(
                    for: request,
                    maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                )
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (data, status)
        }
        return try await client.commitBatch(
            capabilityUrl: rawCapUrl,
            objectId: objectId,
            sides: sides,
            state: nextState,
            endpointPolicy: policy
        )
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

    /// The `ObjectMedia` capability URL from the active region's capability map.
    var objectMediaCapabilityUrl: String? {
        capabilities[ObjectMediaLlsdCodec.capabilityName]
    }

    /// True when the active region advertises a valid `ObjectMedia` capability URL.
    var hasObjectMediaCapability: Bool {
        guard let raw = objectMediaCapabilityUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return false
        }
        return (try? endpointSecurityPolicy.validateUrl(raw)) != nil
    }

    /// Returns a cached `ObjectMedia` snapshot for `objectId`, if available.
    func objectMedia(for objectId: UUID) -> ObjectMediaSnapshot? {
        objectMediaById[objectId]
    }

    /// Stores a parsed `ObjectMedia` snapshot in the per-session cache.
    func applyObjectMedia(_ snapshot: ObjectMediaSnapshot) {
        objectMediaById[snapshot.objectId] = snapshot
    }

    /// Restores or removes the cached `ObjectMedia` snapshot for `objectId` (used on rollback).
    func restoreObjectMediaCache(for objectId: UUID, snapshot: ObjectMediaSnapshot?) {
        if let snapshot {
            objectMediaById[objectId] = snapshot
        } else {
            objectMediaById.removeValue(forKey: objectId)
        }
    }

    /// Fetches `ObjectMedia` for `objectId` via the `SessionBridge` hook or directly
    /// through the `ObjectMedia` HTTP/LLSD capability, caching the parsed snapshot.
    @discardableResult
    func fetchObjectMedia(
        objectId: UUID,
        localId: Int64 = 0,
        objectName: String = "",
        forceRefresh: Bool = false
    ) async -> ObjectMediaSnapshot? {
        if !forceRefresh, let cached = objectMediaById[objectId] {
            return cached
        }
        guard !objectMediaLoadingIds.contains(objectId) else {
            return objectMediaById[objectId]
        }
        objectMediaLoadingIds.insert(objectId)
        defer { objectMediaLoadingIds.remove(objectId) }

        if let handler = onFetchObjectMedia,
           let fetched = await handler(objectId, localId, objectName) {
            objectMediaById[objectId] = fetched
            return fetched
        }
        guard let capUrl = objectMediaCapabilityUrl else {
            return objectMediaById[objectId]
        }
        return await fetchObjectMediaViaCapability(
            capabilityUrl: capUrl,
            objectId: objectId,
            localId: localId,
            objectName: objectName
        )
    }

    /// Posts an `ObjectMedia` `GET` LLSD XML request to `capabilityUrl` using
    /// `capabilityHttpSessionHolder` and caches any valid response.
    @discardableResult
    func fetchObjectMediaViaCapability(
        capabilityUrl rawCapUrl: String,
        objectId: UUID,
        localId: Int64 = 0,
        objectName: String = ""
    ) async -> ObjectMediaSnapshot? {
        guard let url = try? endpointSecurityPolicy.validateUrl(rawCapUrl) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = ObjectMediaLlsdCodec.encodeGetRequest(objectId: objectId)
        request.setValue(ObjectMediaLlsdCodec.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(ObjectMediaLlsdCodec.contentType, forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await capabilityHttpSessionHolder.boundedData(
                for: request,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
            if let http = response as? HTTPURLResponse,
               !(200 ..< 300).contains(http.statusCode) {
                return nil
            }
            guard let snapshot = ObjectMediaLlsdCodec.parseResponse(
                data: data,
                objectId: objectId,
                localId: localId,
                objectName: objectName
            ) else {
                return nil
            }
            objectMediaById[objectId] = snapshot
            return snapshot
        } catch {
            return nil
        }
    }

    /// Updates `ObjectMedia` for `objectId` via the `SessionBridge` hook or directly
    /// through the `ObjectMedia` HTTP/LLSD capability. Validates `LLMediaEntry` protocol
    /// limits before sending and leaves `objectMediaById` untouched on failure.
    @discardableResult
    func updateObjectMedia(
        objectId: UUID,
        localId: Int64 = 0,
        objectName: String = "",
        faces: [ObjectMediaFace],
        faceCount: Int,
        commitCache: Bool = true
    ) async -> Result<ObjectMediaSnapshot, ObjectMediaUpdateError> {
        guard hasActiveSession else {
            return .failure(.noActiveSession)
        }

        var validatedFaces: [ObjectMediaFace] = []
        validatedFaces.reserveCapacity(faces.count)
        for face in faces {
            switch ObjectMediaValidator.validate(face) {
            case .success(let normalized):
                validatedFaces.append(normalized)
            case .failure(let validationError):
                return .failure(.validationFailed(validationError))
            }
        }

        let previousSnapshot = objectMediaById[objectId]

        if let handler = onUpdateObjectMedia {
            let result = await handler(objectId, localId, objectName, validatedFaces, faceCount)
            switch result {
            case .success(let updated):
                if commitCache {
                    objectMediaById[objectId] = updated
                } else {
                    restoreObjectMediaCache(for: objectId, snapshot: previousSnapshot)
                }
                return .success(updated)
            case .failure(let error):
                restoreObjectMediaCache(for: objectId, snapshot: previousSnapshot)
                return .failure(error)
            }
        }

        guard let capUrl = objectMediaCapabilityUrl,
              !capUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.missingCapability)
        }
        return await updateObjectMediaViaCapability(
            capabilityUrl: capUrl,
            objectId: objectId,
            localId: localId,
            objectName: objectName,
            faces: validatedFaces,
            faceCount: faceCount,
            commitCache: commitCache
        )
    }

    /// Posts an `ObjectMedia` `UPDATE` LLSD XML request to `capabilityUrl` using
    /// `capabilityHttpSessionHolder` with URL validation and bounded response size.
    @discardableResult
    func updateObjectMediaViaCapability(
        capabilityUrl rawCapUrl: String,
        objectId: UUID,
        localId: Int64 = 0,
        objectName: String = "",
        faces: [ObjectMediaFace],
        faceCount: Int,
        commitCache: Bool = true
    ) async -> Result<ObjectMediaSnapshot, ObjectMediaUpdateError> {
        guard let url = try? endpointSecurityPolicy.validateUrl(rawCapUrl) else {
            return .failure(.invalidCapabilityUrl)
        }

        var validatedFaces: [ObjectMediaFace] = []
        validatedFaces.reserveCapacity(faces.count)
        for face in faces {
            switch ObjectMediaValidator.validate(face) {
            case .success(let normalized):
                validatedFaces.append(normalized)
            case .failure(let validationError):
                return .failure(.validationFailed(validationError))
            }
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = ObjectMediaLlsdCodec.encodeUpdateRequest(
            objectId: objectId,
            faces: validatedFaces,
            faceCount: faceCount
        )
        request.setValue(ObjectMediaLlsdCodec.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(ObjectMediaLlsdCodec.contentType, forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await capabilityHttpSessionHolder.boundedData(
                for: request,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
            if let http = response as? HTTPURLResponse,
               !(200 ..< 300).contains(http.statusCode) {
                return .failure(.httpStatus(http.statusCode))
            }

            let detailed = ObjectMediaLlsdCodec.parseResponseDetailed(
                data: data,
                objectId: objectId,
                localId: localId,
                objectName: objectName
            )
            let sortedFaces = validatedFaces.sorted { $0.faceIndex < $1.faceIndex }
            let resolvedVersion = detailed?.snapshot.version ?? objectMediaById[objectId]?.version
            let resolvedFaces = detailed?.hasMediaDataArray == true
                ? (detailed?.snapshot.faces ?? sortedFaces)
                : sortedFaces
            let updatedSnapshot = ObjectMediaSnapshot(
                objectId: objectId,
                localId: localId,
                objectName: objectName,
                version: resolvedVersion,
                faces: resolvedFaces
            )
            if commitCache {
                objectMediaById[objectId] = updatedSnapshot
            }
            return .success(updatedSnapshot)
        } catch {
            return .failure(.networkFailure(error.localizedDescription))
        }
    }

    /// Requests live object properties when `baseCapabilities.objectProperties` is available.
    func inspectObject(localId: Int64) async -> WorldObjectMetadata? {
        guard hasActiveSession, baseCapabilities.objectProperties, let handler = onInspectObjectProperties else {
            return objectPropertiesByLocalId[localId]
        }
        if let fetched = await handler(localId) {
            objectPropertiesByLocalId[localId] = fetched
            return fetched
        }
        return objectPropertiesByLocalId[localId]
    }

    /// Cancels any in-flight batch object-properties prefetch task.
    func cancelObjectPropertiesPrefetch() {
        activeObjectPropertiesPrefetchTask?.cancel()
        activeObjectPropertiesPrefetchTask = nil
    }

    /// Starts a throttled, deduplicated batch prefetch for missing object properties.
    /// Any previously running prefetch task is cancelled first so concurrent requests stay capped.
    func startObjectPropertiesPrefetch(for objects: [TextModeObject]) {
        cancelObjectPropertiesPrefetch()
        guard hasActiveSession, baseCapabilities.objectProperties, onRequestObjectPropertiesBatch != nil else {
            return
        }
        activeObjectPropertiesPrefetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.prefetchObjectProperties(for: objects)
        }
    }

    /// Requests missing object properties in bounded, throttled chunks and caches replies
    /// into `objectPropertiesByLocalId`. Root prims are prioritized ahead of child prims,
    /// and object UUIDs are deduplicated per region session.
    func prefetchObjectProperties(for objects: [TextModeObject]) async {
        guard hasActiveSession, baseCapabilities.objectProperties,
              let handler = onRequestObjectPropertiesBatch else {
            return
        }
        let candidates = ObjectPropertiesPrefetchPolicy.selectCandidates(
            from: objects,
            cachedByLocalId: objectPropertiesByLocalId,
            alreadyRequestedIds: requestedObjectPropertyIds,
            maxCount: ObjectPropertiesPrefetchPolicy.defaultMaxObjectsPerPass
        )
        guard !candidates.isEmpty else { return }

        let chunks = ObjectPropertiesPrefetchPolicy.chunked(
            candidates,
            chunkSize: objectPropertiesPrefetchChunkSize
        )
        for (index, chunk) in chunks.enumerated() {
            if Task.isCancelled || !hasActiveSession { break }
            let chunkIds = chunk.map(\.fullId)
            requestedObjectPropertyIds.formUnion(chunkIds)
            let fetched = await handler(chunkIds)
            if Task.isCancelled || !hasActiveSession { break }
            for metadata in fetched {
                applyObjectProperties(metadata)
            }
            if index + 1 < chunks.count && objectPropertiesPrefetchDelayNanoseconds > 0 {
                try? await Task.sleep(for: .nanoseconds(objectPropertiesPrefetchDelayNanoseconds))
            }
        }
    }

    /// Clears cached object metadata and per-region batch deduplication state
    /// when changing regions, disconnecting, or logging out.
    func resetObjectPropertiesForRegionChange() {
        cancelObjectPropertiesPrefetch()
        objectPropertiesByLocalId = [:]
        requestedObjectPropertyIds = []
    }

    /// Requests task inventory for an inspected object when `baseCapabilities.taskInventory` is available.
    func loadTaskInventory(localId: Int64) async -> [ShoppingTaskItem]? {
        guard hasActiveSession,
              baseCapabilities.taskInventoryRead || baseCapabilities.taskInventory,
              let requestHandler = onRequestTaskInventory else {
            return nil
        }
        guard requestHandler(localId) else {
            return taskInventoryByLocalId[localId]
        }
        if let entries = onTaskInventoryItems?(localId) {
            let items = entries.map { entry in
                ShoppingTaskItem(
                    itemId: entry.id,
                    name: entry.name,
                    assetType: entry.assetType,
                    typeLabel: entry.isScript ? "Script" : InventoryActionLogic.assetTypeLabel(entry.assetType),
                    nextOwnerMask: entry.canCopy ? 0x0000_8000 : 0,
                    assetId: entry.assetId,
                    ownerMask: entry.ownerMask
                )
            }
            taskInventoryByLocalId[localId] = items
            return items
        }
        return taskInventoryByLocalId[localId]
    }

    /// Copies selected task-inventory items into a destination inventory folder.
    @discardableResult
    func copyTaskInventory(localId: Int64, destinationFolderId: UUID, itemIds: [UUID]) async -> Bool {
        guard hasActiveSession,
              baseCapabilities.taskInventoryCopy || baseCapabilities.taskInventory,
              let handler = onCopyTaskInventoryToFolder, !itemIds.isEmpty else {
            return false
        }
        var copiedAny = false
        for itemId in itemIds where handler(localId, itemId, destinationFolderId) {
            copiedAny = true
        }
        return copiedAny
    }

    /// Creates a folder named after the object, copies task inventory into it, and wears outfit items.
    @discardableResult
    func copyAndWearTaskInventory(localId: Int64, objectName: String, itemIds: [UUID]) async -> Bool {
        guard hasActiveSession,
              baseCapabilities.taskInventoryCopy || baseCapabilities.taskInventory,
              let copyHandler = onCopyTaskInventoryToFolder,
              let createHandler = onCreateInventoryFolderReturningId,
              let rootId = inventorySnapshot.rootId, !itemIds.isEmpty else {
            return false
        }
        let folderName = objectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Object \(localId)" : objectName
        let createdFolderId: UUID? = await withCheckedContinuation { continuation in
            createHandler(rootId, folderName) { folderId, _ in
                continuation.resume(returning: folderId)
            }
        }
        guard let folderId = createdFolderId else { return false }
        var copiedAny = false
        for itemId in itemIds where copyHandler(localId, itemId, folderId) {
            copiedAny = true
        }
        guard copiedAny else { return false }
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
        guard hasActiveSession,
              baseCapabilities.taskInventoryRemove || baseCapabilities.taskInventory,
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

    /// Inserts an inventory item into an in-world object's task inventory and refreshes cached contents.
    @discardableResult
    func insertTaskInventoryItem(localId: Int64, itemId: UUID) async -> Bool {
        guard hasActiveSession,
              baseCapabilities.taskInventoryInsert || baseCapabilities.taskInventory,
              let handler = onInsertTaskInventoryItem else {
            return false
        }
        let inserted = await handler(localId, itemId)
        if inserted {
            _ = await loadTaskInventory(localId: localId)
        }
        return inserted
    }

    /// Creates a new LSL script inside an in-world object and refreshes cached contents.
    @discardableResult
    func createTaskScript(
        localId: Int64,
        name: String = LSLEditorRules.defaultNewScriptName,
        source: String = LSLEditorRules.defaultNewScriptSource,
        running: Bool = true,
        mono: Bool = true
    ) async -> Bool {
        guard hasActiveSession,
              baseCapabilities.taskInventoryInsert || baseCapabilities.scriptCompile || baseCapabilities.taskInventory,
              let handler = onCreateTaskScript else {
            return false
        }
        let created = await handler(localId, name, source, running, mono)
        if created {
            _ = await loadTaskInventory(localId: localId)
        }
        return created
    }

    /// Downloads LSL script source for either an inventory script or an object-contained script.
    func fetchScriptSource(target: LSLEditorTarget) async throws -> String {
        // Mirror cycle 1006: route through the cycle-1004
        // load-mode policy (Android resolveLoadMode,
        // precedence verbatim) instead of a bare sentinel
        // pre-check. Resolved once here, at sheet
        // presentation -- no polling, no background fetch
        // under iOS lifecycle limits; the sheet surfaces
        // the refusal in-sheet via loadError.
        // - taskRestrictedReadOnly / missingAssetError:
        //   fail closed before session, handler,
        //   capability, or disk use; never boilerplate
        //   over a masked existing script.
        // - taskTransfer: a modifiable object script with
        //   a masked/missing asset id may only load via
        //   the handler (task-transfer) seam; with no
        //   handler it fails closed rather than issuing
        //   a ViewerAsset fetch of a sentinel.
        // - viewerAsset: fetch only the readable id the
        //   policy carried through.
        // newScriptTemplate is unreachable here (creation
        // seeds LSLEditorRules.defaultNewScriptSource
        // before an editor target exists); it returns
        // that template only to stay exhaustive.
        let loadMode = LSLEditorRules.loadMode(for: target)
        switch loadMode {
        case .taskRestrictedReadOnly, .missingAssetError:
            throw InventoryBridgeError.unsupportedVerb
        case .newScriptTemplate:
            return LSLEditorRules.defaultNewScriptSource
        case .viewerAsset(let readableAssetId):
            guard hasActiveSession else {
                throw InventoryBridgeError.noSession
            }
            if let handler = onFetchScriptSource {
                return try await handler(target, notecardSessionHolder.currentSession)
            }
            // Session 1833: no production assignment
            // exists for the handler seam, so the
            // default path downloads via the existing
            // bounded pinned `ViewerAsset?lsltext_id=`
            // fetcher (like fetchNotecard /
            // fetchLandmarkAsset) instead of always
            // throwing unsupportedVerb and leaving the
            // LSL editor unable to open any script live.
            guard let capUrl = viewerAssetCapUrl else {
                throw InventoryBridgeError.noViewerAssetCap
            }
            return try await NotecardFetchSession.fetchScriptSource(
                assetId: readableAssetId,
                viewerAssetCapUrl: capUrl,
                policy: endpointSecurityPolicy
            )
        case .taskTransfer:
            guard hasActiveSession else {
                throw InventoryBridgeError.noSession
            }
            guard let handler = onFetchScriptSource else {
                throw InventoryBridgeError.unsupportedVerb
            }
            return try await handler(target, notecardSessionHolder.currentSession)
        }
    }

    /// Mirror cycle 1007: builds the per-run LSL include
    /// resolver (Android `InventoryLslIncludeResolver`)
    /// over a snapshot of the current inventory and the
    /// existing bounded pinned `ViewerAsset?lsltext_id=`
    /// fetcher. One resolver per preprocessor run, so its
    /// fetched-text cache never outlives the run and no
    /// include fetch happens in the background under iOS
    /// lifecycle limits. The optional local reader is a
    /// Files security-scoped reader the editor sheet
    /// supplies; the store invents no folder access.
    /// Session/capability are captured at creation: with
    /// no session or no ViewerAsset cap the fetch leg
    /// fails closed instead of issuing a request.
    func makeLSLIncludeResolver(
        localIncludeReader:
            (@Sendable (String) async throws -> String?)? = nil
    ) -> InventoryLSLIncludeResolver {
        let snapshot = inventorySnapshot
        let sessionActive = hasActiveSession
        let capUrl = viewerAssetCapUrl
        let policy = endpointSecurityPolicy
        return InventoryLSLIncludeResolver(
            inventoryProvider: { snapshot },
            fetchAssetText: { assetId in
                guard sessionActive else {
                    throw InventoryBridgeError.noSession
                }
                guard let capUrl else {
                    throw InventoryBridgeError.noViewerAssetCap
                }
                return try await NotecardFetchSession
                    .fetchScriptSource(
                        assetId: assetId,
                        viewerAssetCapUrl: capUrl,
                        policy: policy
                    )
            },
            localIncludeReader: localIncludeReader
        )
    }

    /// Saves and compiles an LSL script on the simulator.
    func saveAndCompileScript(
        target: LSLEditorTarget,
        source: String,
        running: Bool,
        mono: Bool
    ) async -> LSLCompileResult {
        guard hasActiveSession else {
            return .failed("Not connected to simulator.")
        }
        guard target.isModifiable else {
            return .failed("You do not have modify permission for this script.")
        }
        guard baseCapabilities.scriptCompile, let handler = onSaveCompileScript else {
            return .unavailable("Save & Compile is not available in this build yet.")
        }
        return await handler(target, source, running, mono)
    }

    /// Sets the Running state of a script inside a rezzed object.
    @discardableResult
    func setScriptRunning(localId: Int64, itemId: UUID, running: Bool) async -> Bool {
        guard hasActiveSession,
              baseCapabilities.scriptControl,
              let handler = onSetScriptRunning else {
            return false
        }
        return await handler(localId, itemId, running)
    }

    /// Resets a script inside a rezzed object.
    @discardableResult
    func resetScript(localId: Int64, itemId: UUID) async -> Bool {
        guard hasActiveSession,
              baseCapabilities.scriptControl,
              let handler = onResetScript else {
            return false
        }
        return await handler(localId, itemId)
    }

    /// Queries the current Running state of a script inside a rezzed object.
    func requestScriptRunning(localId: Int64, itemId: UUID) async -> Bool? {
        guard hasActiveSession,
              baseCapabilities.scriptControl,
              let handler = onRequestScriptRunning else {
            return nil
        }
        return await handler(localId, itemId)
    }

    /// Executes an in-world object purchase when `baseCapabilities.buyObject`
    /// or an injected `ObjectCommerceGateway` is available.
    func buyObject(
        localId: Int64,
        saleType: Int,
        salePrice: Int,
        categoryId: UUID? = nil
    ) async -> BuyObjectResult {
        let (clamped, denial) = validateObjectBuyPreconditions(
            saleType: saleType,
            salePrice: salePrice
        )
        if let denial {
            return denial
        }
        let result: BuyObjectResult
        if baseCapabilities.buyObject, let handler = onBuyObjectByLocalId {
            result = await handler(localId, saleType, clamped, categoryId)
        } else {
            result = await objectCommerceGateway.buyObject(
                localId: localId,
                saleType: saleType,
                salePrice: clamped,
                hasSession: hasActiveSession
            )
        }
        if case .sent = result {
            refreshLindenBalance()
            if clamped > 0 {
                let metadata = objectPropertiesByLocalId[localId]
                let fallbackName = objectProperties(localId: localId)?.name ?? ""
                let resolvedName = (metadata?.name.isEmpty == false ? metadata?.name : nil) ?? fallbackName
                recordOutgoingSpend(
                    id: allocateLocalPaymentNoticeId(),
                    amount: clamped,
                    targetId: metadata?.fullId,
                    targetName: resolvedName,
                    isResident: false,
                    timestampMs: spendLedgerClockMs()
                )
            }
        }
        return result
    }

    /// Deletes an in-world object when `baseCapabilities.deleteObject` is available.
    @discardableResult
    func deleteObject(localId: Int64) async -> Bool {
        guard hasActiveSession, baseCapabilities.deleteObject, let handler = onDeleteObject else {
            return false
        }
        let deleted = handler(localId, false)
        if deleted {
            objectPropertiesByLocalId.removeValue(forKey: localId)
            taskInventoryByLocalId.removeValue(forKey: localId)
        }
        return deleted
    }

    /// Takes an owned in-world object back into agent inventory (`DeRezObject`,
    /// destination `TAKE_INTO_AGENT_INVENTORY`), clearing cached local object
    /// metadata and task inventory on success.
    @discardableResult
    func takeObject(localId: Int64) async -> Bool {
        guard hasActiveSession, baseCapabilities.takeObject, let handler = onTakeObject else {
            return false
        }
        let taken = handler(localId)
        if taken {
            objectPropertiesByLocalId.removeValue(forKey: localId)
            taskInventoryByLocalId.removeValue(forKey: localId)
        }
        return taken
    }

    /// Takes a copy of an in-world object into agent inventory (`DeRezObject`,
    /// destination `ACQUIRE_TO_AGENT_INVENTORY`), retaining cached local object
    /// entries because the original remains in-world.
    @discardableResult
    func takeObjectCopy(localId: Int64) async -> Bool {
        guard hasActiveSession, baseCapabilities.takeObjectCopy, let handler = onTakeObjectCopy else {
            return false
        }
        return handler(localId)
    }

    func dismissUnpackProgress() {
        unpackProgress = .idle
    }

    /// Manually delete a temporary rezzed box kept in-world after an unconfirmed
    /// unpack via the shared `deleteObject` verb, returning `unpackProgress` to
    /// `.idle` on success.
    func deleteUnpackedBox(localId: Int64) {
        let itemName: String
        if case .unconfirmed(let name, _, _) = unpackProgress {
            itemName = name
        } else {
            unpackProgress = .idle
            return
        }
        guard hasActiveSession else {
            unpackProgress = .error(itemName: itemName, reason: UnpackStepLabels.notConnected)
            return
        }
        guard let deleteHandler = onDeleteObject else {
            unpackProgress = .error(
                itemName: itemName,
                reason: "Deleting the kept box (local id \(localId)) needs the base deleteObject verb — not yet available on iOS. The box is still in-world."
            )
            return
        }
        if deleteHandler(localId, false) {
            objectPropertiesByLocalId.removeValue(forKey: localId)
            taskInventoryByLocalId.removeValue(forKey: localId)
            unpackProgress = .idle
        } else {
            unpackProgress = .error(
                itemName: itemName,
                reason: "Could not delete temporary box (local id \(localId)). The box may still be in-world."
            )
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

    /// Fetches and decodes an inventory texture (`assetType == 0`) through the
    /// foreground-only `ViewerAssetTextureFetchSource` using Apple `ImageIO`.
    /// Session 1606: not UIKit-gated — the fetch source, decoded
    /// image, and preview types are cross-platform (CoreGraphics /
    /// ImageIO), and the macOS inventory sheet calls this too.
    func loadTexturePreview(assetId: UUID) async -> Result<TexturePreviewImage, Error> {
        // Mirror cycle 1019 (Android 3b1e7b45): the
        // inventory texture preview never fetches a
        // null or BoM sentinel id (baked avatar output
        // is not a fetchable texture); blank/invisible
        // stay fetchable, matching Android's preview
        // mask. Refused before any session/fetch work.
        guard assetId != AvatarTextureSlots.nullId,
              !AvatarTextureSlots.isBomSentinel(assetId)
        else {
            return .failure(TexturePreviewLoadError.noAssetId)
        }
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

    func unpackBoxItem(item: InventoryItemInfo) {
        activeUnpackTask?.cancel()
        activeUnpackTask = nil
        guard hasActiveSession else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            return
        }
        guard supportsQuickUnpack else {
            unpackProgress = .error(
                itemName: item.name,
                reason: UnpackStepLabels.baseVerbsPending
            )
            return
        }
        activeUnpackTask = Task { @MainActor [weak self] in
            await self?.runUnpackBoxFlow(item: item)
        }
    }

    /// Async entry point for the Quick Unpacker state machine.
    func unpackBoxItemAsync(item: InventoryItemInfo) async {
        guard hasActiveSession else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            return
        }
        guard supportsQuickUnpack else {
            unpackProgress = .error(
                itemName: item.name,
                reason: UnpackStepLabels.baseVerbsPending
            )
            return
        }
        await runUnpackBoxFlow(item: item)
    }

    private func runUnpackBoxFlow(item: InventoryItemInfo) async {
        defer { activeUnpackTask = nil }
        let timing = unpackTiming
        let beforeLocalIds = Set((onRezzedObjectCandidates?() ?? []).map(\.localId))
        unpackProgress = .working(itemName: item.name, stepLabel: UnpackStepLabels.rezzing)

        let rezError: Error? = await withCheckedContinuation { continuation in
            rezInventoryItem(itemId: item.id) { error in
                continuation.resume(returning: error)
            }
        }
        if Task.isCancelled || !hasActiveSession {
            if hasActiveSession || unpackProgress != .idle {
                unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            }
            return
        }
        if let rezError {
            unpackProgress = .error(
                itemName: item.name,
                reason: "Unable to rez \"\(item.name)\": \(rezError.localizedDescription)"
            )
            return
        }

        // Poll scene objects until the newly rezzed root object appears.
        var rezzedBox: RezzedObjectCandidate?
        var rezElapsedMs = 0
        while rezElapsedMs <= timing.rezTimeoutMs {
            if Task.isCancelled || !hasActiveSession {
                if unpackProgress != .idle {
                    unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
                }
                return
            }
            let candidates = onRezzedObjectCandidates?() ?? []
            if let matched = firstRezzedCandidate(
                beforeLocalIds: beforeLocalIds,
                objects: candidates,
                boxName: item.name
            ) {
                rezzedBox = matched
                break
            }
            if rezElapsedMs >= timing.rezTimeoutMs { break }
            let stepMs = max(1, timing.rezPollIntervalMs)
            try? await Task.sleep(for: .milliseconds(stepMs))
            rezElapsedMs += stepMs
        }

        guard let box = rezzedBox else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.boxDidNotRez)
            return
        }

        // Request and wait for task inventory.
        unpackProgress = .working(itemName: item.name, stepLabel: UnpackStepLabels.reading)
        let requestedTaskInventory: Bool = if let onRequestTaskInventory {
            onRequestTaskInventory(box.localId)
        } else {
            taskInventoryGateway.requestContents(localId: box.localId, hasSession: hasActiveSession) == .available
        }
        guard requestedTaskInventory else {
            unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
            return
        }

        var taskItems: [TaskInventoryEntry]?
        var invElapsedMs = 0
        while invElapsedMs <= timing.taskInventoryTimeoutMs {
            if Task.isCancelled || !hasActiveSession {
                if unpackProgress != .idle {
                    unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
                }
                return
            }
            if let fetched = onTaskInventoryItems?(box.localId) {
                taskItems = fetched
                break
            }
            if onTaskInventoryItems == nil,
               let gatewayItems = taskInventoryGateway.cachedContents(localId: box.localId, hasSession: hasActiveSession),
               !gatewayItems.isEmpty {
                taskItems = gatewayItems.map { item in
                    TaskInventoryEntry(
                        id: item.itemId,
                        name: item.name,
                        assetType: item.assetType,
                        canCopy: (item.nextOwnerMask & 0x0000_8000) != 0,
                        isScript: item.isScript,
                        assetId: item.assetId,
                        ownerMask: item.ownerMask
                    )
                }
                break
            }
            if invElapsedMs >= timing.taskInventoryTimeoutMs { break }
            let stepMs = max(1, timing.taskInventoryPollIntervalMs)
            try? await Task.sleep(for: .milliseconds(stepMs))
            invElapsedMs += stepMs
        }

        let unpackable = (taskItems ?? []).filter { !$0.isScript }
        guard !unpackable.isEmpty else {
            unpackProgress = .error(
                itemName: item.name,
                reason: UnpackStepLabels.noCopyableItems(boxName: item.name)
            )
            return
        }

        // Create destination folder and copy each item with spacing.
        unpackProgress = .working(itemName: item.name, stepLabel: UnpackStepLabels.copying(unpackable.count))
        let parentFolderId = inventorySnapshot.rootId ?? item.parentId
        let destinationFolderId: UUID
        do {
            destinationFolderId = try await createInventoryFolder(parentId: parentFolderId, name: item.name)
        } catch {
            unpackProgress = .error(
                itemName: item.name,
                reason: "Could not create folder \"\(item.name)\": \(error.localizedDescription)"
            )
            return
        }

        let preExistingIds = Set((inventorySnapshot.items[destinationFolderId] ?? []).map(\.id))
        var copiedCount = 0
        for taskItem in unpackable {
            if Task.isCancelled || !hasActiveSession {
                if unpackProgress != .idle {
                    unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
                }
                return
            }
            if let onCopyTaskInventoryToFolder {
                if onCopyTaskInventoryToFolder(box.localId, taskItem.id, destinationFolderId) {
                    copiedCount += 1
                }
            } else {
                let shoppingItem = ShoppingTaskItem(
                    itemId: taskItem.id,
                    name: taskItem.name,
                    assetType: taskItem.assetType,
                    typeLabel: taskItem.isScript ? "Script" : InventoryActionLogic.assetTypeLabel(taskItem.assetType),
                    nextOwnerMask: taskItem.canCopy ? 0x0000_8000 : 0,
                    assetId: taskItem.assetId,
                    ownerMask: taskItem.ownerMask
                )
                if case .succeeded = taskInventoryGateway.copyItem(
                    localId: box.localId,
                    item: shoppingItem,
                    hasSession: hasActiveSession
                ) {
                    copiedCount += 1
                }
            }
            if timing.copySpacingMs > 0 {
                try? await Task.sleep(for: .milliseconds(timing.copySpacingMs))
            }
        }

        guard copiedCount > 0 else {
            unpackProgress = .error(
                itemName: item.name,
                reason: UnpackStepLabels.noCopyableItems(boxName: item.name)
            )
            return
        }

        // Verify simulator delivery before deleting the temporary box (Guardrail 1).
        unpackProgress = .working(
            itemName: item.name,
            stepLabel: SafeUnpackPolicy.verifyingLabel(copied: copiedCount)
        )
        var tracker = UnpackVerificationTracker(
            expectedCount: copiedCount,
            deadlineMs: unpackTiming.verifyDeadlineMs
        )
        var verifyElapsedMs = 0
        var confirmedCount = 0
        while true {
            if Task.isCancelled || !hasActiveSession {
                if unpackProgress != .idle {
                    unpackProgress = .error(itemName: item.name, reason: UnpackStepLabels.notConnected)
                }
                return
            }
            let delivered = (inventorySnapshot.items[destinationFolderId] ?? []).map {
                (id: $0.id, parentId: $0.parentId)
            }
            let confirmedIds = SafeUnpackPolicy.confirmedIds(
                delivered: delivered,
                destinationFolderId: destinationFolderId,
                preExistingIds: preExistingIds
            )
            let decision = tracker.tick(elapsedMs: verifyElapsedMs, arrived: confirmedIds.count)
            if case .stop(let confirmed) = decision {
                confirmedCount = confirmed
                break
            }
            let stepMs = max(1, timing.verifyPollMs)
            try? await Task.sleep(for: .milliseconds(stepMs))
            verifyElapsedMs += stepMs
        }

        if confirmedCount == 0 {
            // Unconfirmed-copy safety rule: NEVER delete the temporary box before confirmation.
            unpackProgress = UnpackVerificationTracker.finalState(
                confirmed: 0,
                copied: copiedCount,
                boxName: item.name,
                boxLocalId: box.localId
            )
            return
        }

        unpackProgress = .working(itemName: item.name, stepLabel: UnpackStepLabels.cleaningUp)
        _ = onDeleteObject?(box.localId, false)
        objectPropertiesByLocalId.removeValue(forKey: box.localId)
        taskInventoryByLocalId.removeValue(forKey: box.localId)
        fetchInventoryFolder(id: destinationFolderId) { _ in }
        unpackProgress = UnpackVerificationTracker.finalState(
            confirmed: confirmedCount,
            copied: copiedCount,
            boxName: item.name,
            boxLocalId: box.localId
        )
    }

    func createNotecard(
        folderId: UUID,
        name: String,
        body: String,
        embeddedItemsBlock: [UInt8]? = nil
    ) async throws {
        guard hasActiveSession else { throw InventoryBridgeError.noSession }
        if let embeddedItemsBlock, !embeddedItemsBlock.isEmpty,
           !NotecardEmbeddedItemsPolicy.isValidEmbeddedBlock(embeddedItemsBlock) {
            throw InventoryBridgeError.notecardUploadFailed("invalid embedded items block")
        }
        if NotecardEditorRules.isSerializedPayloadOverLimit(body, embeddedItemsBlock: embeddedItemsBlock) {
            throw InventoryBridgeError.notecardPayloadTooLarge(
                limit: NotecardEditorRules.maxBodyBytes,
                overBy: NotecardEditorRules.serializedPayloadOverLimitBy(
                    body,
                    embeddedItemsBlock: embeddedItemsBlock
                )
            )
        }
        let cleanedName = NotecardEditorRules.cleanedNewTitle(name)
        let hasEmbeddedItems = embeddedItemsBlock.map { !$0.isEmpty } ?? false
        if !hasEmbeddedItems, let handler = onCreateNotecard {
            let created = try await handler(folderId, cleanedName, body)
            guard hasActiveSession else { throw InventoryBridgeError.noSession }
            if let created {
                upsertLocalInventoryItem(created)
            }
            fetchInventoryFolder(id: folderId) { _ in }
            return
        }
        guard let capUrl = uploadCapabilityUrl else {
            throw InventoryBridgeError.noNewFileAgentInventoryCap
        }
        let encodedPayload = Data(
            NotecardParser.encodeLindenNotecard(
                body,
                embeddedItemsBlock: embeddedItemsBlock
            )
        )
        let request = NewFileAgentInventoryRequest(
            folderId: folderId,
            name: cleanedName,
            description: "",
            assetType: "notecard",
            inventoryType: "notecard",
            expectedUploadCost: 0,
            nextOwnerMask: AssetUploadLogic.fullPermissionsMask
        )
        do {
            _ = try await capabilityUploadClient.uploadNewFileAgentInventory(
                capUrl: capUrl,
                request: request,
                payload: encodedPayload,
                endpointPolicy: endpointSecurityPolicy
            )
        } catch let error as AssetUploadBridgeError {
            throw InventoryBridgeError.notecardUploadFailed(error.localizedDescription)
        }
        await refreshFolderBestEffort(folderId)
    }

    // MARK: - Unified Inventory Create New coordinator

    /// Result of creating a new folder or inventory item through
    /// `createInventoryEntry(kind:in:name:description:)`.
    enum InventoryCreationResult: Equatable {
        case folder(UUID)
        case item(InventoryItemInfo)
    }

    /// Creates a new LSL script (`assetScript = 10`) inside `folderId` via
    /// `NewFileAgentInventory` with `LSLEditorRules.defaultNewScriptSource`.
    func createInventoryScript(
        folderId: UUID,
        name: String = LSLEditorRules.defaultNewScriptName,
        description: String = "",
        source: String = LSLEditorRules.defaultNewScriptSource
    ) async throws -> InventoryItemInfo {
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        guard let capUrl = uploadCapabilityUrl, !capUrl.isEmpty else {
            throw InventoryBridgeError.scriptCreateUnavailable
        }
        guard (try? endpointSecurityPolicy.validateUrl(capUrl)) != nil else {
            throw InventoryBridgeError.badCapUrl
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedName = String(
            (trimmedName.isEmpty ? LSLEditorRules.defaultNewScriptName : trimmedName)
                .prefix(AssetUploadPayloadPreparer.maxNameLength)
        )
        let cleanedDescription = String(
            description.trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(AssetUploadPayloadPreparer.maxDescriptionLength)
        )
        let request = NewFileAgentInventoryRequest(
            folderId: folderId,
            name: cleanedName,
            description: cleanedDescription,
            assetType: "lsltext",
            inventoryType: "script",
            expectedUploadCost: 0,
            nextOwnerMask: AssetUploadLogic.fullPermissionsMask
        )
        let completion: CapabilityUploadCompletion
        do {
            completion = try await capabilityUploadClient.uploadNewFileAgentInventory(
                capUrl: capUrl,
                request: request,
                payload: Data(source.utf8),
                endpointPolicy: endpointSecurityPolicy
            )
        } catch let error as AssetUploadBridgeError {
            throw InventoryBridgeError.creationFailed(error.localizedDescription)
        }
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        // Session 1877 (Android 60efefd2): a
        // sentinel new_asset from a script save is
        // masked like the null UUID -- never
        // stamped or matched on; refresh instead.
        let readableAssetId = CapabilityAssetSentinelPolicy
            .newTextAssetIdAfterSave(completion.assetId)
        if let itemId = completion.inventoryItemId {
            let created = InventoryItemInfo(
                id: itemId,
                parentId: folderId,
                name: cleanedName,
                assetType: InventoryActionLogic.assetScript,
                description: cleanedDescription,
                assetId: readableAssetId
                    ?? InventoryStreaming.nullUuid,
                invType: InventoryActionLogic.assetScript
            )
            upsertLocalInventoryItem(created)
            await refreshFolderBestEffort(folderId)
            return created
        }
        await refreshFolderBestEffort(folderId)
        if let readableAssetId,
           let matched = (inventorySnapshot.items[folderId] ?? []).first(where: {
            $0.assetType == InventoryActionLogic.assetScript && $0.assetId == readableAssetId
        }) {
            return matched
        }
        let fallback = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: cleanedName,
            assetType: InventoryActionLogic.assetScript,
            description: cleanedDescription,
            assetId: readableAssetId
                ?? InventoryStreaming.nullUuid,
            invType: InventoryActionLogic.assetScript
        )
        upsertLocalInventoryItem(fallback)
        return fallback
    }

    /// Creates a new glTF 2.0 PBR material (`assetMaterial = 57`) inside `folderId`
    /// via `uploadNewFileAgentInventory` with a valid default glTF JSON payload.
    func createInventoryMaterial(
        folderId: UUID,
        name: String = "New Material",
        description: String = ""
    ) async throws -> InventoryItemInfo {
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        guard let capUrl = uploadCapabilityUrl, !capUrl.isEmpty else {
            throw InventoryBridgeError.materialCreateUnavailable
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedName = String(
            (trimmedName.isEmpty ? "New Material" : trimmedName)
                .prefix(AssetUploadPayloadPreparer.maxNameLength)
        )
        let cleanedDescription = String(
            description.trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(AssetUploadPayloadPreparer.maxDescriptionLength)
        )
        let payload = InventoryCreatePayloadBuilder.defaultMaterialGltfPayload(name: cleanedName)
        let assetId: UUID
        do {
            assetId = try await uploadNewFileAgentInventory(
                name: cleanedName,
                description: cleanedDescription,
                assetType: "material",
                inventoryType: "material",
                expectedUploadCost: 0,
                payload: payload,
                targetFolderId: folderId
            )
        } catch AssetUploadBridgeError.noUploadCapability {
            throw InventoryBridgeError.materialCreateUnavailable
        } catch let error as AssetUploadBridgeError {
            throw InventoryBridgeError.creationFailed(error.localizedDescription)
        }
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        await refreshFolderBestEffort(folderId)
        if let matched = (inventorySnapshot.items[folderId] ?? []).first(where: {
            $0.assetType == InventoryActionLogic.assetMaterial && $0.assetId == assetId
        }) {
            return matched
        }
        let created = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: cleanedName,
            assetType: InventoryActionLogic.assetMaterial,
            description: cleanedDescription,
            assetId: assetId,
            invType: InventoryActionLogic.assetMaterial
        )
        upsertLocalInventoryItem(created)
        return created
    }

    /// Creates a new EEP environment settings asset (`assetSettings = 56`: Sky,
    /// Water, or Day Cycle) inside `folderId` via `uploadNewFileAgentInventory`.
    func createInventorySettings(
        folderId: UUID,
        kind: EepSettingsKind,
        name: String? = nil,
        description: String = ""
    ) async throws -> InventoryItemInfo {
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        guard let capUrl = uploadCapabilityUrl, !capUrl.isEmpty else {
            throw InventoryBridgeError.settingsCreateUnavailable
        }
        let fallbackName = InventoryCreateItemKind.settings(kind).defaultName
        let trimmedName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedName = String(
            (trimmedName.isEmpty ? fallbackName : trimmedName)
                .prefix(AssetUploadPayloadPreparer.maxNameLength)
        )
        let cleanedDescription = String(
            description.trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(AssetUploadPayloadPreparer.maxDescriptionLength)
        )
        let payload = InventoryCreatePayloadBuilder.defaultEepSettingsLlsdPayload(
            kind: kind,
            name: cleanedName
        )
        let assetId: UUID
        do {
            assetId = try await uploadNewFileAgentInventory(
                name: cleanedName,
                description: cleanedDescription,
                assetType: "settings",
                inventoryType: "settings",
                expectedUploadCost: 0,
                payload: payload,
                targetFolderId: folderId
            )
        } catch AssetUploadBridgeError.noUploadCapability {
            throw InventoryBridgeError.settingsCreateUnavailable
        } catch let error as AssetUploadBridgeError {
            throw InventoryBridgeError.creationFailed(error.localizedDescription)
        }
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        await refreshFolderBestEffort(folderId)
        if let matched = (inventorySnapshot.items[folderId] ?? []).first(where: {
            $0.assetType == InventoryActionLogic.assetSettings && $0.assetId == assetId
        }) {
            return matched
        }
        let created = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: cleanedName,
            assetType: InventoryActionLogic.assetSettings,
            description: cleanedDescription,
            assetId: assetId,
            invType: InventoryActionLogic.assetSettings,
            flags: Int(kind.flagSubtype)
        )
        upsertLocalInventoryItem(created)
        return created
    }

    /// Creates a new clothing item or body part inside `folderId` via the
    /// acknowledged UDP `CreateInventoryItem` pipeline (never `NewFileAgentInventory`).
    /// Never fabricates a synthetic item UUID on timeout or `nullUUID` reply.
    func createInventoryWearable(
        folderId: UUID,
        slot: WearableResolutionPolicy.Slot,
        name: String? = nil,
        description: String = ""
    ) async throws -> InventoryItemInfo {
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        precondition(
            !WearableUdpPersistencePolicy.usesNewFileAgentInventory(isWearable: true),
            "Wearables must never route through NewFileAgentInventory"
        )
        guard let params = InventoryCreatePayloadBuilder.wearableCreateParameters(
            slot: slot,
            name: name,
            description: description
        ) else {
            throw InventoryBridgeError.creationFailed("Invalid wearable creation parameters.")
        }
        guard let handler = onCreateUdpWearable else {
            throw InventoryBridgeError.wearableCreateUnavailable
        }
        let transactionId = UUID()
        let callbackId = nextUdpCreateCallbackId
        nextUdpCreateCallbackId = nextUdpCreateCallbackId == UInt32.max ? 1 : nextUdpCreateCallbackId + 1

        let deliveredItemId = try await handler(folderId, params, transactionId, callbackId)
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        switch WearableUdpPersistencePolicy.createOutcome(deliveredItemId: deliveredItemId) {
        case .retryableFailure:
            throw InventoryBridgeError.wearableCreationTimedOut
        case .created(let realItemId):
            if let existing = (inventorySnapshot.items[folderId] ?? []).first(where: { $0.id == realItemId }) {
                await refreshFolderBestEffort(folderId)
                return existing
            }
            let created = InventoryItemInfo(
                id: realItemId,
                parentId: folderId,
                name: params.name,
                assetType: params.assetType,
                description: params.description,
                assetId: nil,
                invType: params.invType,
                flags: params.wearableTypeCode
            )
            upsertLocalInventoryItem(created)
            await refreshFolderBestEffort(folderId)
            return created
        }
    }

    /// Shared creation coordinator routing every `InventoryCreateItemKind` to the
    /// required Second Life transport while enforcing folder writability guards.
    @discardableResult
    func createInventoryEntry(
        kind: InventoryCreateItemKind,
        in folderId: UUID,
        name: String? = nil,
        description: String = ""
    ) async throws -> InventoryCreationResult {
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        if let folder = inventorySnapshot.folders[folderId] {
            let caps = InventoryActionLogic.capabilitiesFor(
                state: inventorySnapshot,
                target: .folder(folder),
                isReadOnly: !hasActiveSession
            )
            guard caps.canCreateItems else {
                throw InventoryBridgeError.folderNotWritable
            }
        } else if inventorySnapshot.isInTrashSubtree(folderId)
            || inventorySnapshot.isCurrentOutfitFolder(folderId) {
            throw InventoryBridgeError.folderNotWritable
        }

        let resolvedName = name ?? kind.defaultName
        switch kind {
        case .folder:
            let createdFolderId = try await createInventoryFolder(parentId: folderId, name: resolvedName)
            return .folder(createdFolderId)
        case .script:
            let item = try await createInventoryScript(
                folderId: folderId,
                name: resolvedName,
                description: description,
                source: LSLEditorRules.defaultNewScriptSource
            )
            return .item(item)
        case .notecard:
            try await createNotecard(folderId: folderId, name: resolvedName, body: "")
            let cleanedName = NotecardEditorRules.cleanedNewTitle(resolvedName)
            if let matched = (inventorySnapshot.items[folderId] ?? []).last(where: {
                $0.assetType == InventoryActionLogic.assetNotecard && $0.name == cleanedName
            }) {
                return .item(matched)
            }
            let placeholder = InventoryItemInfo(
                id: UUID(),
                parentId: folderId,
                name: cleanedName,
                assetType: InventoryActionLogic.assetNotecard,
                description: description,
                assetId: nil,
                invType: InventoryActionLogic.assetNotecard
            )
            return .item(placeholder)
        case .gesture:
            let item = try await createGesture(
                name: resolvedName,
                description: description,
                initialDocument: .empty,
                folderId: folderId
            )
            return .item(item)
        case .material:
            let item = try await createInventoryMaterial(
                folderId: folderId,
                name: resolvedName,
                description: description
            )
            return .item(item)
        case .clothing(let slot), .bodyPart(let slot):
            let item = try await createInventoryWearable(
                folderId: folderId,
                slot: slot,
                name: resolvedName,
                description: description
            )
            return .item(item)
        case .settings(let settingsKind):
            let item = try await createInventorySettings(
                folderId: folderId,
                kind: settingsKind,
                name: resolvedName,
                description: description
            )
            return .item(item)
        }
    }

    var supportsCopyInventoryFromNotecard: Bool {
        hasActiveSession && onCopyInventoryFromNotecard != nil
    }

    /// Copies an embedded item out of a notecard into the user's inventory via
    /// `CopyInventoryFromNotecard` (Low 265) and refreshes the destination folder
    /// on success.
    @discardableResult
    func copyInventoryFromNotecard(
        notecardItemId: UUID,
        embeddedItem: NotecardEmbeddedItemsPolicy.EmbeddedItem,
        objectId: UUID = InventoryStreaming.nullUuid,
        targetFolderId: UUID? = nil
    ) async throws -> UUID {
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        guard let handler = onCopyInventoryFromNotecard else {
            throw InventoryBridgeError.unsupportedVerb
        }
        let destinationFolderId = targetFolderId
            ?? InventoryStreaming.destinationFolderId(
                for: embeddedItem.assetType,
                in: inventorySnapshot
            )
        guard destinationFolderId != InventoryStreaming.nullUuid else {
            throw InventoryBridgeError.notecardUploadFailed(
                "Could not resolve a destination inventory folder."
            )
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            handler(notecardItemId, objectId, embeddedItem.itemId, destinationFolderId) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        guard hasActiveSession else {
            throw InventoryBridgeError.noSession
        }
        await refreshFolderBestEffort(destinationFolderId)
        return destinationFolderId
    }

    func saveNotecardText(
        item: InventoryItemInfo,
        body: String,
        editContext: NotecardEmbeddedItemsPolicy.EditContext? = nil
    ) async throws {
        guard hasActiveSession else { throw InventoryBridgeError.noSession }
        guard item.canOwnerModify else {
            throw InventoryBridgeError.notecardModifyPermissionDenied
        }
        if let editContext, !editContext.applies(toItemId: item.id.uuidString) {
            throw InventoryBridgeError.notecardUploadFailed(
                "Embedded items context does not match notecard item ID."
            )
        }
        guard onSaveNotecardText != nil || updateNotecardAgentInventoryCapUrl != nil else {
            throw InventoryBridgeError.noUpdateNotecardCap
        }

        let resolvedBlock = try await resolveEmbeddedItemsBlockForSave(
            item: item,
            body: body,
            editContext: editContext
        )
        guard hasActiveSession else { throw InventoryBridgeError.noSession }
        if NotecardEditorRules.isSerializedPayloadOverLimit(
            body,
            embeddedItemsBlock: resolvedBlock
        ) {
            throw InventoryBridgeError.notecardPayloadTooLarge(
                limit: NotecardEditorRules.maxBodyBytes,
                overBy: NotecardEditorRules.serializedPayloadOverLimitBy(
                    body,
                    embeddedItemsBlock: resolvedBlock
                )
            )
        }

        if let handler = onSaveNotecardText {
            let savedAssetId = try await handler(item.id, body, resolvedBlock)
            guard hasActiveSession else { throw InventoryBridgeError.noSession }
            // Session 1877 (Android 60efefd2): a
            // sentinel new_asset is masked like the
            // null UUID -- never stamped onto the
            // item, whose existing asset id stands.
            if let newAssetId = CapabilityAssetSentinelPolicy
                .newTextAssetIdAfterSave(savedAssetId) {
                let updated = InventoryItemInfo(
                    id: item.id,
                    parentId: item.parentId,
                    name: item.name,
                    assetType: item.assetType,
                    description: item.description,
                    assetId: newAssetId,
                    invType: item.invType,
                    flags: item.flags,
                    creatorId: item.creatorId,
                    ownerId: item.ownerId,
                    lastOwnerId: item.lastOwnerId,
                    groupId: item.groupId,
                    groupOwned: item.groupOwned,
                    baseMask: item.baseMask,
                    ownerMask: item.ownerMask,
                    groupMask: item.groupMask,
                    everyoneMask: item.everyoneMask,
                    nextOwnerMask: item.nextOwnerMask,
                    saleType: item.saleType,
                    salePrice: item.salePrice,
                    creationDate: item.creationDate,
                    crc32: item.crc32
                )
                upsertLocalInventoryItem(updated)
            }
            return
        }

        _ = try await uploadNotecardUpdateViaCapability(
            itemId: item.id,
            body: body,
            embeddedItemsBlock: resolvedBlock
        )
        await refreshFolderBestEffort(item.parentId)
    }

    /// Returns the readable new asset id, or nil
    /// when the simulator masked `new_asset` to a
    /// sentinel (Android 60efefd2); the caller
    /// refreshes instead of stamping a sentinel.
    func uploadNotecardUpdateViaCapability(
        itemId: UUID,
        body: String,
        embeddedItemsBlock: [UInt8]?
    ) async throws -> UUID? {
        guard let capUrl = updateNotecardAgentInventoryCapUrl else {
            throw InventoryBridgeError.noUpdateNotecardCap
        }
        let encodedPayload = Data(
            NotecardParser.encodeLindenNotecard(
                body,
                embeddedItemsBlock: embeddedItemsBlock
            )
        )
        if encodedPayload.count > NotecardEditorRules.maxBodyBytes {
            throw InventoryBridgeError.notecardPayloadTooLarge(
                limit: NotecardEditorRules.maxBodyBytes,
                overBy: encodedPayload.count - NotecardEditorRules.maxBodyBytes
            )
        }
        do {
            let completion = try await capabilityUploadClient.updateNotecardAgentInventory(
                capUrl: capUrl,
                itemId: itemId,
                encodedNotecardData: encodedPayload,
                endpointPolicy: endpointSecurityPolicy
            )
            return CapabilityAssetSentinelPolicy
                .newTextAssetIdAfterSave(completion.assetId)
        } catch let error as AssetUploadBridgeError {
            throw InventoryBridgeError.notecardUploadFailed(error.localizedDescription)
        }
    }

    private func resolveEmbeddedItemsBlockForSave(
        item: InventoryItemInfo,
        body: String,
        editContext: NotecardEmbeddedItemsPolicy.EditContext?
    ) async throws -> [UInt8]? {
        if let editContext, editContext.embeddedItemsBlock == nil {
            let parsedContext = NotecardParser.ParsedNotecard(
                bodyText: body,
                embeddedItemsBlock: nil,
                embeddedItemCount: editContext.embeddedItemCount,
                embeddedSectionPresent: editContext.embeddedSectionPresent
            )
            switch NotecardEmbeddedItemsPolicy.loadedResolution(
                parsed: parsedContext,
                loadSucceeded: true
            ) {
            case .useLoadedBlock:
                return nil
            case .useEmptyBlock:
                return nil
            case .failClosed(let reason):
                throw InventoryBridgeError.notecardUploadFailed(reason)
            }
        }

        // Session 1875 (Android 27ad84c5): a sentinel
        // asset id is masked, not readable -- only the
        // null UUID was treated as unreadable here, so
        // a blank/invisible/BoM asset id was sent to
        // the ViewerAsset notecard fetch.
        let readableAssetId =
            CapabilityAssetSentinelPolicy.readableAssetId(
                item.assetId)

        let resolution = NotecardEmbeddedItemsPolicy.saveResolution(
            suppliedBlock: editContext?.embeddedItemsBlock,
            preserveExisting: true,
            isCreate: false,
            hasReadableAssetId: readableAssetId != nil
        )
        switch resolution {
        case .useSuppliedBlock:
            return editContext?.embeddedItemsBlock
        case .createWithoutPreservation:
            return nil
        case .failClosed(let reason):
            throw InventoryBridgeError.notecardUploadFailed(reason)
        case .loadExistingFirst:
            guard let assetId = readableAssetId else {
                throw InventoryBridgeError.notecardUploadFailed(
                    NotecardEmbeddedItemsPolicy.loadFailureMessage
                )
            }
            let loaded: NotecardParser.ParsedNotecard?
            let loadSucceeded: Bool
            do {
                loaded = try await fetchParsedNotecard(assetId: assetId)
                loadSucceeded = true
            } catch {
                loaded = nil
                loadSucceeded = false
            }
            switch NotecardEmbeddedItemsPolicy.loadedResolution(
                parsed: loaded,
                loadSucceeded: loadSucceeded
            ) {
            case .useLoadedBlock:
                return loaded?.embeddedItemsBlock
            case .useEmptyBlock:
                return nil
            case .failClosed(let reason):
                throw InventoryBridgeError.notecardUploadFailed(reason)
            }
        }
    }

    func refreshFolderBestEffort(_ folderId: UUID) async {
        guard hasActiveSession, let handler = onFetchInventoryFolder else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            handler(folderId) { _ in
                continuation.resume()
            }
        }
    }

    /// Offers an inventory item to another resident after enforcing all
    /// `InventoryRecentGivePolicy.giveDecision` permission guards.
    /// Removes the local copy of a no-copy item only after confirmed send completion.
    func giveInventoryItem(item: InventoryItemInfo, recipientId: UUID) async throws {
        let decision = evaluateGiveDecision(item: item, recipientId: recipientId)
        switch decision {
        case .denied(let reason):
            throw InventoryGiveError.denied(reason)
        case .allowed(_, let removesLocalCopyAfterConfirmedSend):
            guard let handler = onGiveInventoryItem else {
                throw InventoryBridgeError.unsupportedVerb
            }
            let sent = try await handler(item.id, recipientId)
            guard hasActiveSession else {
                throw InventoryGiveError.cancelled
            }
            guard sent else {
                throw InventoryGiveError.sendFailed
            }
            if removesLocalCopyAfterConfirmedSend {
                removeLocalInventoryItem(itemId: item.id)
            }
        }
    }

    /// Offers an inventory folder and its verified subtree to another resident
    /// via `IM_INVENTORY_OFFERED`, ensuring every descendant subfolder is loaded
    /// and passing `InventorySharePickerPolicy.evaluateFolder` before dispatch.
    /// Removes local copies of no-copy descendant items only after confirmed send.
    func giveInventoryFolder(folder: InventoryFolderInfo, recipientId: UUID) async throws {
        guard hasActiveSession else {
            throw InventoryShareFolderError.notConnected
        }
        guard recipientId != InventoryStreaming.nullUuid else {
            throw InventoryShareFolderError.invalidRecipient
        }
        if let selfId, recipientId == selfId {
            throw InventoryShareFolderError.selfRecipient
        }

        var evaluation = InventorySharePickerPolicy.evaluateFolder(
            state: inventorySnapshot,
            folder: folder
        )
        if let blocked = evaluation.blockedReason {
            throw InventoryShareFolderError.blocked(blocked)
        }

        if evaluation.hasUnloadedSubtree {
            await loadUnloadedSubtreeBestEffort(rootFolderId: folder.id)
            guard hasActiveSession else {
                throw InventoryGiveError.cancelled
            }
            evaluation = InventorySharePickerPolicy.evaluateFolder(
                state: inventorySnapshot,
                folder: folder
            )
            if let blocked = evaluation.blockedReason {
                throw InventoryShareFolderError.blocked(blocked)
            }
            if evaluation.hasUnloadedSubtree {
                throw InventoryShareFolderError.unloadedSubtree
            }
        }

        let subtreeIds = inventorySnapshot.subtreeFolderIds(folder.id)
        var noCopyDescendantItemIds = Set<UUID>()
        for folderId in subtreeIds {
            for item in inventorySnapshot.items[folderId] ?? [] where !item.isLink && !item.canOwnerCopy {
                noCopyDescendantItemIds.insert(item.id)
            }
        }

        guard let handler = onGiveInventoryFolder else {
            throw InventoryBridgeError.unsupportedVerb
        }
        let sent = try await handler(folder.id, recipientId)
        guard hasActiveSession else {
            throw InventoryGiveError.cancelled
        }
        guard sent else {
            throw InventoryGiveError.sendFailed
        }
        if !noCopyDescendantItemIds.isEmpty {
            removeLocalInventoryItems(itemIds: noCopyDescendantItemIds)
        }
    }

    private func loadUnloadedSubtreeBestEffort(rootFolderId: UUID, maxFetches: Int = 200) async {
        guard hasActiveSession, onFetchInventoryFolder != nil else { return }
        var attempted = Set<UUID>()
        while attempted.count < maxFetches, hasActiveSession {
            let unloaded = inventorySnapshot.subtreeFolderIds(rootFolderId)
                .filter { !inventorySnapshot.loaded.contains($0) && !attempted.contains($0) }
            guard !unloaded.isEmpty else { break }
            for folderId in unloaded {
                if attempted.count >= maxFetches || !hasActiveSession { break }
                attempted.insert(folderId)
                await refreshFolderBestEffort(folderId)
            }
        }
    }

    /// Wires `onShareInventoryTarget` for an active session so `.item` targets
    /// route through `giveInventoryItem(item:recipientId:)` and `.folder` targets
    /// route through `giveInventoryFolder(folder:recipientId:)`.
    func wireInventoryShareHandler() {
        onShareInventoryTarget = { [weak self] target, recipientId, completion in
            guard let self else {
                completion(InventoryBridgeError.noSession)
                return
            }
            Task { @MainActor in
                do {
                    switch target {
                    case .item(let item):
                        try await self.giveInventoryItem(item: item, recipientId: recipientId)
                    case .folder(let folder):
                        try await self.giveInventoryFolder(folder: folder, recipientId: recipientId)
                    }
                    completion(nil)
                } catch {
                    completion(error)
                }
            }
        }
    }

    /// Clears `onShareInventoryTarget` on session teardown so `supportsInventoryShare`
    /// cleanly reports unavailability when disconnected.
    func clearInventoryShareHandler() {
        onShareInventoryTarget = nil
    }

    private func upsertLocalInventoryItem(_ item: InventoryItemInfo) {
        commitInventorySnapshot(inventorySnapshot.upsertingItem(item))
    }

    private func removeLocalInventoryItem(itemId: UUID) {
        removeLocalInventoryItems(itemIds: [itemId])
    }

    private func removeLocalInventoryItems(itemIds: Set<UUID>) {
        let (next, changed) = inventorySnapshot.removingItems(ids: itemIds)
        if changed {
            commitInventorySnapshot(next)
        }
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

    var supportsCopyInventoryItem: Bool {
        onCopyInventoryItem != nil
    }

    var supportsCreateInventoryLink: Bool {
        hasActiveSession && inventoryApiV3CapUrl != nil
    }

    var supportsAisItemPropertiesPatch: Bool {
        guard hasActiveSession,
              let cap = inventoryApiV3CapUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cap.isEmpty
        else {
            return false
        }
        return true
    }

    var supportsBaseItemMetadataUpdate: Bool {
        hasActiveSession && (onUpdateInventoryItemMetadata != nil || onRenameInventoryItem != nil)
    }

    /// Errors surfaced when persisting inventory item properties edits.
    enum InventoryPropertiesError: Error, Equatable {
        case notConnected
        case itemNotFound
        case readOnlyOrLink
        case invalidUpdate
        case unsupportedPermissionsMutation
        case invalidCapabilityUrl
        case networkFailure(String)
        case httpStatus(Int)
        case baseMutationFailed(String)
    }

    /// Persists a validated `InventoryItemPropertiesUpdate` for `itemId`.
    /// Uses AISv3 `PATCH /item/{itemId}` when `inventoryApiV3CapUrl` is present
    /// (including `II_FLAGS_OBJECT_SLAM_PERM` when object permissions change),
    /// and falls back to base `updateInventoryItem(itemId:name:description:)`
    /// for name/description edits when AISv3 is unavailable.
    @discardableResult
    func updateInventoryItemProperties(
        itemId: UUID,
        update: InventoryItemPropertiesUpdate
    ) async throws -> InventoryItemInfo {
        guard hasActiveSession else {
            throw InventoryPropertiesError.notConnected
        }
        guard let item = inventorySnapshot.findItem(id: itemId) else {
            throw InventoryPropertiesError.itemNotFound
        }
        guard InventoryPropertiesPolicy.isEditable(hasActiveSession: hasActiveSession, item: item) else {
            throw InventoryPropertiesError.readOnlyOrLink
        }
        guard let sanitized = InventoryPropertiesPolicy.sanitized(item: item, update: update) else {
            throw InventoryPropertiesError.invalidUpdate
        }

        let effectiveFlags = InventoryPropertiesPolicy.effectiveFlags(for: item, update: sanitized)

        if let cap = inventoryApiV3CapUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cap.isEmpty {
            guard let body = LlsdXmlCodec.encodeInventoryItemPropertiesPatch(
                item: item,
                update: sanitized,
                flags: effectiveFlags
            ) else {
                return item
            }

            let trimmedCap = cap.hasSuffix("/") ? String(cap.dropLast()) : cap
            let targetUrlString = "\(trimmedCap)/item/\(itemId.uuidString.lowercased())"
            guard let url = try? endpointSecurityPolicy.validateUrl(targetUrlString) else {
                throw InventoryPropertiesError.invalidCapabilityUrl
            }

            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpMethod = "PATCH"
            request.setValue(LlsdXmlCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
            request.setValue(LlsdXmlCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
            request.httpBody = body

            let (_, status): (Data, Int)
            do {
                (_, status) = try await performAisHttpRequest(request)
            } catch {
                throw InventoryPropertiesError.networkFailure(error.localizedDescription)
            }
            guard (200 ... 299).contains(status) else {
                throw InventoryPropertiesError.httpStatus(status)
            }

            let applied = inventorySnapshot.applyingItemPropertiesUpdate(
                itemId: itemId,
                update: sanitized,
                flags: effectiveFlags
            )
            if applied.changed {
                commitInventorySnapshot(applied.snapshot)
            }
            return inventorySnapshot.findItem(id: itemId)
                ?? InventoryPropertiesPolicy.applying(sanitized, flags: effectiveFlags, to: item)
        }

        // Fallback when AISv3 is unavailable: only name/description updates are supported.
        if InventoryPropertiesPolicy.hasPermissionOrSaleChanges(in: sanitized, relativeTo: item) {
            throw InventoryPropertiesError.unsupportedPermissionsMutation
        }
        let targetName = sanitized.name ?? item.name
        let targetDescription = sanitized.description ?? item.description
        if targetName == item.name && targetDescription == item.description {
            return item
        }

        if let handler = onUpdateInventoryItemMetadata {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                handler(itemId, targetName, targetDescription) { error in
                    if let error {
                        continuation.resume(
                            throwing: InventoryPropertiesError.baseMutationFailed(error.localizedDescription)
                        )
                    } else {
                        continuation.resume()
                    }
                }
            }
        } else if targetDescription == item.description, let renameHandler = onRenameInventoryItem {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                renameHandler(itemId, targetName) { error in
                    if let error {
                        continuation.resume(
                            throwing: InventoryPropertiesError.baseMutationFailed(error.localizedDescription)
                        )
                    } else {
                        continuation.resume()
                    }
                }
            }
        } else {
            throw InventoryPropertiesError.unsupportedPermissionsMutation
        }

        let fallbackUpdate = InventoryItemPropertiesUpdate(
            name: targetName,
            description: targetDescription
        )
        let applied = inventorySnapshot.applyingItemPropertiesUpdate(
            itemId: itemId,
            update: fallbackUpdate
        )
        if applied.changed {
            commitInventorySnapshot(applied.snapshot)
        }
        return inventorySnapshot.findItem(id: itemId)
            ?? InventoryPropertiesPolicy.applying(fallbackUpdate, to: item)
    }

    func copyToInventoryClipboard(_ item: InventoryItemInfo) {
        let entry = InventoryClipboardItem(item: item)
        inventoryClipboard = entry
        inventoryClipboardItems = [entry]
    }

    /// Captures a multi-selection into the clipboard (bulk-bar
    /// Copy). Returns how many entries were captured; an empty
    /// capture leaves the previous clipboard untouched.
    @discardableResult
    func copySelectionToInventoryClipboard(
        _ items: [InventoryItemInfo]
    ) -> Int {
        let captured = InventoryActionLogic.captureSelection(
            state: inventorySnapshot, items: items
        )
        guard !captured.isEmpty else { return 0 }
        inventoryClipboardItems = captured
        inventoryClipboard = captured.first
        return captured.count
    }

    func clearInventoryClipboard() {
        inventoryClipboard = nil
        inventoryClipboardItems = []
    }

    private func clearClipboardIfItemInFolderSubtree(_ folderId: UUID) {
        // Pre-delete snapshot: entries whose item lived in the
        // folder subtree drop out, survivors stay pasteable.
        inventoryClipboardItems = InventoryActionLogic.pruneOnFolderDeleted(
            state: inventorySnapshot,
            clipboard: inventoryClipboardEntries,
            deletedFolderId: folderId
        )
        inventoryClipboard = inventoryClipboardItems.first
    }

    func copyInventoryItem(
        itemId: UUID,
        targetFolderId: UUID,
        newName: String = "",
        completion: @escaping (Error?) -> Void
    ) {
        guard hasActiveSession, let handler = onCopyInventoryItem else {
            completion(InventoryBridgeError.noSession)
            return
        }
        guard !inventorySnapshot.isInTrashSubtree(targetFolderId),
              !inventorySnapshot.isCurrentOutfitFolder(targetFolderId) else {
            completion(InventoryBridgeError.unsupportedVerb)
            return
        }
        if let item = inventorySnapshot.findItem(id: itemId) {
            guard item.canOwnerCopy, !item.isLink,
                  !inventorySnapshot.isItemInCurrentOutfit(item) else {
                completion(InventoryBridgeError.unsupportedVerb)
                return
            }
        }
        handler(itemId, targetFolderId, newName, completion)
    }

    func pasteClipboardItem(
        into targetFolderId: UUID,
        completion: @escaping (Error?) -> Void
    ) {
        guard hasActiveSession else {
            completion(InventoryBridgeError.noSession)
            return
        }
        guard let clipboard = inventoryClipboard,
              clipboard.canPasteCopy,
              !inventorySnapshot.isInTrashSubtree(targetFolderId),
              !inventorySnapshot.isCurrentOutfitFolder(targetFolderId) else {
            completion(InventoryBridgeError.unsupportedVerb)
            return
        }
        copyInventoryItem(
            itemId: clipboard.itemId,
            targetFolderId: targetFolderId,
            newName: clipboard.name
        ) { [weak self] error in
            if error == nil {
                Task { @MainActor in
                    self?.fetchInventoryFolder(id: targetFolderId) { _ in }
                    self?.refreshInventorySnapshot()
                }
            }
            completion(error)
        }
    }

    func pasteClipboardAsLink(into targetFolderId: UUID) async -> Result<UUID, Error> {
        guard hasActiveSession else {
            return .failure(InventoryBridgeError.noSession)
        }
        guard inventoryApiV3CapUrl != nil else {
            return .failure(InventoryBridgeError.unsupportedVerb)
        }
        guard !inventorySnapshot.isInTrashSubtree(targetFolderId),
              !inventorySnapshot.isCurrentOutfitFolder(targetFolderId),
              let payload = InventoryActionLogic.resolvePasteLinkTarget(
                  state: inventorySnapshot,
                  clipboard: inventoryClipboard
              ) else {
            return .failure(InventoryBridgeError.unsupportedVerb)
        }
        let linkId = await createInventoryLink(
            folderId: targetFolderId,
            targetId: payload.targetId,
            assetType: payload.assetType,
            invType: payload.invType,
            name: payload.name,
            description: payload.description
        )
        try? await fetchInventoryFolder(id: targetFolderId)
        _ = await refreshInventorySnapshot()
        return .success(linkId)
    }

    /// Pastes every paste-copyable clipboard entry into
    /// [targetFolderId], sequentially in clipboard order.
    /// Returns the count pasted and the first error seen;
    /// later entries still attempt after a failure.
    func pasteClipboardItems(
        into targetFolderId: UUID
    ) async -> (pasted: Int, error: Error?) {
        guard hasActiveSession else {
            return (0, InventoryBridgeError.noSession)
        }
        let entries = InventoryActionLogic.pasteCopyEntries(
            state: inventorySnapshot,
            folderId: targetFolderId,
            clipboard: inventoryClipboardEntries
        )
        guard !entries.isEmpty else {
            return (0, InventoryBridgeError.unsupportedVerb)
        }
        var pasted = 0
        var firstError: Error?
        for entry in entries {
            let error: Error? = await withCheckedContinuation { continuation in
                copyInventoryItem(
                    itemId: entry.itemId,
                    targetFolderId: targetFolderId,
                    newName: entry.name
                ) { continuation.resume(returning: $0) }
            }
            if let error {
                if firstError == nil { firstError = error }
            } else {
                pasted += 1
            }
        }
        if pasted > 0 {
            fetchInventoryFolder(id: targetFolderId) { _ in }
            _ = await refreshInventorySnapshot()
        }
        return (pasted, firstError)
    }

    /// Creates a link for every resolvable clipboard entry in
    /// [targetFolderId], sequentially in clipboard order
    /// (payloads already deduped by target). Returns the count
    /// created.
    func pasteClipboardAsLinks(
        into targetFolderId: UUID
    ) async -> Result<Int, Error> {
        guard hasActiveSession else {
            return .failure(InventoryBridgeError.noSession)
        }
        guard inventoryApiV3CapUrl != nil else {
            return .failure(InventoryBridgeError.unsupportedVerb)
        }
        let payloads = InventoryActionLogic.pasteLinkPayloads(
            state: inventorySnapshot,
            folderId: targetFolderId,
            clipboard: inventoryClipboardEntries
        )
        guard !payloads.isEmpty else {
            return .failure(InventoryBridgeError.unsupportedVerb)
        }
        for payload in payloads {
            _ = await createInventoryLink(
                folderId: targetFolderId,
                targetId: payload.targetId,
                assetType: payload.assetType,
                invType: payload.invType,
                name: payload.name,
                description: payload.description
            )
        }
        try? await fetchInventoryFolder(id: targetFolderId)
        _ = await refreshInventorySnapshot()
        return .success(payloads.count)
    }

    func restoreFromTrash(
        target: InventoryTarget,
        completion: @escaping (Result<InventoryRestoreDestination, Error>) -> Void
    ) {
        guard hasActiveSession else {
            completion(.failure(InventoryBridgeError.noSession))
            return
        }
        guard let destination = InventoryActionLogic.resolveRestoreDestination(
            state: inventorySnapshot,
            target: target
        ) else {
            completion(.failure(InventoryBridgeError.unsupportedVerb))
            return
        }
        let trashId = inventorySnapshot.trashFolderId()
        let finish: (Error?) -> Void = { [weak self] error in
            if let error {
                completion(.failure(error))
                return
            }
            Task { @MainActor in
                if let trashId {
                    self?.fetchInventoryFolder(id: trashId) { _ in }
                }
                self?.fetchInventoryFolder(id: destination.folderId) { _ in }
                self?.refreshInventorySnapshot()
            }
            completion(.success(destination))
        }
        switch target {
        case .item(let item):
            moveInventoryItem(itemId: item.id, newFolderId: destination.folderId, completion: finish)
        case .folder(let folder):
            moveInventoryFolder(folderId: folder.id, newParentId: destination.folderId, completion: finish)
        }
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
        handler(folderId) { [weak self] error in
            if error == nil {
                Task { @MainActor in
                    self?.clearClipboardIfItemInFolderSubtree(folderId)
                    self?.outfitLookbookStore.removeOutfitArtifacts(for: folderId)
                }
            }
            completion(error)
        }
    }

    func removeInventoryItem(itemId: UUID, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onRemoveInventoryItem else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(itemId) { [weak self] error in
            if error == nil {
                Task { @MainActor in
                    guard let self else { return }
                    self.inventoryClipboardItems =
                        InventoryActionLogic.pruneOnItemsDeleted(
                            clipboard: self.inventoryClipboardEntries,
                            deletedItemIds: [itemId]
                        )
                    self.inventoryClipboard =
                        self.inventoryClipboardItems.first
                }
            }
            completion(error)
        }
    }

    func purgeInventoryFolder(folderId: UUID, completion: @escaping (Error?) -> Void) {
        guard hasActiveSession, let handler = onPurgeInventoryFolder else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(folderId) { [weak self] error in
            if error == nil {
                Task { @MainActor in
                    self?.clearClipboardIfItemInFolderSubtree(folderId)
                    self?.outfitLookbookStore.removeOutfitArtifacts(for: folderId)
                }
            }
            completion(error)
        }
    }

    /// Dispatches an outbound inventory share (folder or item) to `recipientId`
    /// when `onShareInventoryTarget` is wired on an active session.
    func shareInventoryTarget(
        _ target: InventoryTarget,
        recipientId: UUID,
        completion: @escaping (Error?) -> Void
    ) {
        guard hasActiveSession, let handler = onShareInventoryTarget else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(target, recipientId, completion)
    }

    /// Actively worn item ids -- worn wearables plus COF
    /// attachments, link targets resolved -- for the
    /// destructive-action guards (Android a19e6e13: worn
    /// items and folders containing them cannot be
    /// permanently deleted, and Trash cannot be emptied
    /// over a worn descendant).
    var activeWornItemIds: Set<UUID> {
        var ids = Set(wearablesController.wornSorted.map(\.itemId))
        ids.formUnion(
            wearablesController.wornAttachments(in: inventorySnapshot).map(\.id)
        )
        for id in Array(ids) {
            if let item = inventorySnapshot.findItem(id: id) {
                ids.insert(inventorySnapshot.resolveLinkedItem(item).id)
            }
        }
        return ids
    }

    /// Derives `InventoryBulkTargetFacts` for the given targets using the current
    /// snapshot, worn wearables, COF attachments, and item permission masks.
    func bulkTargetFacts(for targets: [InventoryTarget]) -> [InventoryBulkTargetFacts] {
        Self.deriveBulkTargetFacts(
            snapshot: inventorySnapshot,
            targets: targets,
            worn: wearablesController.wornSorted
        )
    }

    /// Pure derivation of `InventoryBulkTargetFacts` from a snapshot, target list,
    /// and worn wearable list using `InventoryWearableActionSpec.evaluate` and
    /// `InventoryItemInfo` permission helpers (`isLink`, `canOwnerTransfer`, `canOwnerCopy`).
    nonisolated static func deriveBulkTargetFacts(
        snapshot: InventorySnapshot,
        targets: [InventoryTarget],
        worn: [WearableResolutionPolicy.Worn]
    ) -> [InventoryBulkTargetFacts] {
        var wornWearableIds = Set<UUID>()
        var attachedIds = Set<UUID>()
        var mandatoryBodyPartIds = Set<UUID>()
        var transferableItemIds = Set<UUID>()
        var noCopyItemIds = Set<UUID>()

        for target in targets {
            switch target {
            case .folder(let folder):
                for folderId in snapshot.subtreeFolderIds(folder.id) {
                    for item in snapshot.items[folderId] ?? [] where !item.isLink && !item.canOwnerCopy {
                        noCopyItemIds.insert(item.id)
                    }
                }
            case .item(let item):
                let spec = InventoryWearableActionSpec.evaluate(
                    item: item,
                    snapshot: snapshot,
                    worn: worn
                )
                if spec.isWearable && (spec.isCurrentlyWorn || spec.isInCurrentOutfit) {
                    wornWearableIds.insert(item.id)
                }
                if spec.isAttachment && (spec.isInCurrentOutfit || spec.isCurrentlyWorn) {
                    attachedIds.insert(item.id)
                }
                if spec.isMandatoryBodyPart {
                    mandatoryBodyPartIds.insert(item.id)
                }
                if !item.isLink && item.canOwnerTransfer {
                    transferableItemIds.insert(item.id)
                }
                if !item.isLink && !item.canOwnerCopy {
                    noCopyItemIds.insert(item.id)
                }
            }
        }

        return targets.map { target in
            InventoryMultiSelectBulkPolicy.facts(
                snapshot: snapshot,
                target: target,
                wornWearableIds: wornWearableIds,
                attachedIds: attachedIds,
                mandatoryBodyPartIds: mandatoryBodyPartIds,
                transferableItemIds: transferableItemIds,
                noCopyItemIds: noCopyItemIds
            )
        }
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
        // Session 1872 (Android 691e2e19): activating a
        // gesture whose asset id is a sentinel texture id
        // never reaches the circuit; deactivation (cleanup)
        // stays unguarded.
        if active,
           let assetId = inventoryItemForGesture(id: itemId)?.assetId,
           !CapabilityAssetSentinelPolicy.mayFetch(id: assetId) {
            completion(InventoryBridgeError.unsupportedVerb)
            return
        }
        guard hasActiveSession, let handler = onSetGestureActive else {
            completion(InventoryBridgeError.noSession)
            return
        }
        handler(itemId, active, completion)
    }

    func fetchNotecard(
        assetId: UUID,
        completion: @escaping (NotecardParser.ParsedNotecard?, Error?) -> Void
    ) {
        // Session 1872 (Android 691e2e19): sentinel texture
        // ids name no notecard asset; refuse before session,
        // capability, handler, or disk use.
        guard CapabilityAssetSentinelPolicy.mayFetch(id: assetId) else {
            completion(nil, InventoryBridgeError.notecardUploadFailed(
                "This notecard has no readable asset ID."))
            return
        }
        guard hasActiveSession else {
            completion(nil, InventoryBridgeError.noSession)
            return
        }
        guard let capUrl = viewerAssetCapUrl else {
            completion(nil, InventoryBridgeError.noViewerAssetCap)
            return
        }
        guard (try? endpointSecurityPolicy.validateUrl(capUrl)) != nil else {
            completion(nil, InventoryBridgeError.badCapUrl)
            return
        }
        if let handler = onFetchNotecard {
            handler(assetId, capUrl, notecardSessionHolder.currentSession, completion)
            return
        }
        if let textHandler = onFetchNotecardText {
            textHandler(assetId, capUrl, notecardSessionHolder.currentSession) { text, error in
                if let error {
                    completion(nil, error)
                } else if let text {
                    completion(NotecardParser.parse(Array(text.utf8)), nil)
                } else {
                    completion(nil, nil)
                }
            }
            return
        }
        // Session 1831: no injected handler is assigned in
        // production, so the default path downloads via
        // the policy holder's bounded pinned transport
        // (like fetchGestureAsset) instead of failing
        // with a misleading noSession error.
        Task {
            do {
                let data = try await fetchNotecardAssetData(
                    assetId: assetId, capUrl: capUrl
                )
                completion(NotecardParser.parse(Array(data)), nil)
            } catch {
                completion(nil, error)
            }
        }
    }

    /// Default `ViewerAsset` notecard download: policy-
    /// validated `?notecard_id=` URL, holder `boundedData`
    /// at the capability cap (cleartext opt-in rides the
    /// pinned transport, never a raw session), non-2xx
    /// fails closed.
    private func fetchNotecardAssetData(
        assetId: UUID, capUrl: String
    ) async throws -> Data {
        guard let url = NotecardViewerAssetURL.build(
            capUrl: capUrl, assetId: assetId,
            policy: endpointSecurityPolicy
        ) else {
            throw InventoryBridgeError.badCapUrl
        }
        let request = NotecardFetchSession.makeRequest(url: url)
        let (data, response) = try await notecardSessionHolder.boundedData(
            for: request,
            maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
        )
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ..< 300).contains(status) else {
            throw InventoryBridgeError.notecardUploadFailed(
                "Notecard fetch failed (HTTP \(status))."
            )
        }
        return data
    }

    private func fetchParsedNotecard(assetId: UUID) async throws -> NotecardParser.ParsedNotecard {
        try await withCheckedThrowingContinuation { continuation in
            fetchNotecard(assetId: assetId) { parsed, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let parsed {
                    continuation.resume(returning: parsed)
                } else {
                    continuation.resume(
                        throwing: InventoryBridgeError.notecardUploadFailed(
                            NotecardEmbeddedItemsPolicy.loadFailureMessage
                        )
                    )
                }
            }
        }
    }

    func fetchNotecardText(assetId: UUID, completion: @escaping (String?, Error?) -> Void) {
        // Session 1872 (Android 691e2e19): same sentinel
        // refusal as fetchNotecard, before any other work.
        guard CapabilityAssetSentinelPolicy.mayFetch(id: assetId) else {
            completion(nil, InventoryBridgeError.notecardUploadFailed(
                "This notecard has no readable asset ID."))
            return
        }
        guard hasActiveSession else {
            completion(nil, InventoryBridgeError.noSession)
            return
        }
        guard let capUrl = viewerAssetCapUrl else {
            completion(nil, InventoryBridgeError.noViewerAssetCap)
            return
        }
        guard (try? endpointSecurityPolicy.validateUrl(capUrl)) != nil else {
            completion(nil, InventoryBridgeError.badCapUrl)
            return
        }
        if let handler = onFetchNotecardText {
            handler(assetId, capUrl, notecardSessionHolder.currentSession, completion)
            return
        }
        if let handler = onFetchNotecard {
            handler(assetId, capUrl, notecardSessionHolder.currentSession) { parsed, error in
                completion(parsed?.bodyText, error)
            }
            return
        }
        // Session 1831: same default bounded download as
        // fetchNotecard; text stays body-only.
        Task {
            do {
                let data = try await fetchNotecardAssetData(
                    assetId: assetId, capUrl: capUrl
                )
                completion(NotecardParser.parse(Array(data)).bodyText, nil)
            } catch {
                completion(nil, error)
            }
        }
    }

    // MARK: - Asset Upload (Two-Step NewFileAgentInventory HTTP LLSD)

    func uploadFolderId(forTypeDefault typeDefault: Int) -> UUID {
        if let folder = inventorySnapshot.folders.values.first(where: { $0.typeDefault == typeDefault }) {
            return folder.id
        }
        return inventorySnapshot.rootId ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    }

    /// Step 1 of generalized `NewFileAgentInventory` upload: posts the LLSD XML
    /// quote request to `uploadCapabilityUrl`, validates the returned one-time
    /// `uploader` URL scheme, and returns the server-quoted `upload_price`
    /// without charging L$.
    func requestNewFileAgentInventoryQuote(
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        targetFolderId: UUID? = nil,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        assetResources: MeshAssetResourcesQuote? = nil,
        urlSession: URLSession? = nil
    ) async throws -> NewFileAgentInventoryQuote {
        guard hasActiveSession else {
            throw AssetUploadBridgeError.noSession
        }
        guard let capUrlString = uploadCapabilityUrl, !capUrlString.isEmpty else {
            throw AssetUploadBridgeError.noUploadCapability
        }
        guard let capURL = try? endpointSecurityPolicy.validateUrl(capUrlString),
              SnapshotLlsdCodec.isAllowedUploadURL(
                  capURL,
                  allowInsecureLocalHttp: endpointSecurityPolicy.allowsLocal && capURL.scheme?.lowercased() == "http"
              ) else {
            throw AssetUploadBridgeError.invalidCapabilityURL
        }

        let resolvedFolderId = targetFolderId
            ?? inventorySnapshot.rootId
            ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        let body = SnapshotLlsdCodec.encodeNewFileAgentInventoryQuote(
            folderId: resolvedFolderId,
            name: name,
            description: description,
            assetType: assetType,
            inventoryType: inventoryType,
            expectedUploadCost: expectedUploadCost,
            nextOwnerMask: nextOwnerMask,
            assetResources: assetResources
        )

        var httpRequest = NotecardFetchSession.makeRequest(url: capURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = body

        let (data, response): (Data, URLResponse)
        if let urlSession {
            (data, response) = try await urlSession.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        } else {
            (data, response) = try await capabilityHttpSessionHolder.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ... 299).contains(status) else {
            throw AssetUploadBridgeError.httpStatus(status)
        }

        let allowLocalHttp = endpointSecurityPolicy.allowsLocal && capURL.scheme?.lowercased() == "http"
        let parsed = try mapSnapshotUploadError {
            try SnapshotLlsdCodec.parseQuoteResponse(
                data,
                allowInsecureLocalHttp: allowLocalHttp
            ).get()
        }
        return NewFileAgentInventoryQuote(
            uploaderURL: parsed.uploaderURL,
            uploadPrice: parsed.uploadPrice,
            targetFolderId: resolvedFolderId,
            assetType: assetType,
            inventoryType: inventoryType,
            expectedUploadCost: expectedUploadCost,
            landImpactWeights: parsed.landImpactWeights
        )
    }

    /// Step 2 of generalized `NewFileAgentInventory` upload: posts the binary
    /// `application/octet-stream` payload to the one-time `uploaderURL`, parses
    /// `new_asset` and `new_inventory_item` from the LLSD XML response, and
    /// refreshes the target inventory folder via `onFetchInventoryFolder`.
    func confirmNewFileAgentInventoryUpload(
        quote: NewFileAgentInventoryQuote,
        payload: Data,
        urlSession: URLSession? = nil
    ) async throws -> NewFileAgentInventoryCompletion {
        guard hasActiveSession else {
            throw AssetUploadBridgeError.noSession
        }
        guard !payload.isEmpty else {
            throw AssetUploadBridgeError.emptyPayload
        }
        let allowLocalHttp = endpointSecurityPolicy.allowsLocal
            && uploadCapabilityUrl
            .flatMap(URL.init(string:))?
            .scheme?
            .lowercased() == "http"
        guard let validatedUploaderURL = try? endpointSecurityPolicy.validateUrl(quote.uploaderURL.absoluteString),
              SnapshotLlsdCodec.isAllowedUploadURL(
                  validatedUploaderURL,
                  allowInsecureLocalHttp: allowLocalHttp
              ) else {
            throw AssetUploadBridgeError.invalidUploaderURL
        }

        var httpRequest = NotecardFetchSession.makeRequest(url: validatedUploaderURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(SnapshotLlsdCodec.octetStreamContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = payload

        let (data, response): (Data, URLResponse)
        if let urlSession {
            (data, response) = try await urlSession.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        } else {
            (data, response) = try await capabilityHttpSessionHolder.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ... 299).contains(status) else {
            throw AssetUploadBridgeError.httpStatus(status)
        }

        let confirm = try mapSnapshotUploadError {
            try SnapshotLlsdCodec.parseConfirmResponse(data).get()
        }
        guard let resolved = CapabilityAssetSentinelPolicy
            .resolvedUploadCompletion(
                assetId: UUID(uuidString: confirm.assetID),
                itemId: confirm.inventoryItemID
                    .flatMap(UUID.init(uuidString:)),
                assetType: quote.assetType
            ) else {
            throw AssetUploadBridgeError.malformedResponse(
                "Asset upload completed without returning an asset or inventory item ID"
            )
        }
        onFetchInventoryFolder?(quote.targetFolderId) { _ in }
        return NewFileAgentInventoryCompletion(
            assetId: resolved.assetId,
            inventoryItemId: resolved.inventoryItemId)
    }

    /// Executes both Step 1 (LLSD quote) and Step 2 (binary payload upload)
    /// against `NewFileAgentInventory` and returns the created `new_asset` UUID.
    func uploadNewFileAgentInventory(
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        payload: Data,
        targetFolderId: UUID? = nil,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        assetResources: MeshAssetResourcesQuote? = nil,
        urlSession: URLSession? = nil,
        onServerUploadPrice: (@MainActor (Int) -> Void)? = nil
    ) async throws -> UUID {
        if uploadTransportOverride != nil, urlSession == nil {
            guard hasActiveSession else {
                throw AssetUploadBridgeError.noSession
            }
            guard let capUrl = uploadCapabilityUrl else {
                throw AssetUploadBridgeError.noUploadCapability
            }
            guard !payload.isEmpty else {
                throw AssetUploadBridgeError.invalidPayload("Upload payload is empty.")
            }
            let folderId = targetFolderId
                ?? inventorySnapshot.rootId
                ?? InventoryUploadLlsdCodec.nullUuid
            let request = NewFileAgentInventoryRequest(
                folderId: folderId,
                name: name,
                description: description,
                assetType: assetType,
                inventoryType: inventoryType,
                expectedUploadCost: expectedUploadCost,
                nextOwnerMask: nextOwnerMask,
                assetResources: assetResources
            )
            let completion = try await capabilityUploadClient.uploadNewFileAgentInventory(
                capUrl: capUrl,
                request: request,
                payload: payload,
                endpointPolicy: endpointSecurityPolicy,
                onQuote: onServerUploadPrice
            )
            await refreshFolderBestEffort(folderId)
            return completion.assetId
        }
        guard !payload.isEmpty else {
            throw AssetUploadBridgeError.emptyPayload
        }
        if urlSession == nil, let uploader = onUploadNewFileAgentInventory {
            guard hasActiveSession else {
                throw AssetUploadBridgeError.noSession
            }
            guard let capUrlString = uploadCapabilityUrl, !capUrlString.isEmpty else {
                throw AssetUploadBridgeError.noUploadCapability
            }
            let folder = targetFolderId ?? uploadFolderId(forTypeDefault: 0)
            return try await uploader(
                name,
                description,
                assetType,
                inventoryType,
                folder,
                payload,
                expectedUploadCost,
                nextOwnerMask
            )
        }
        let quote = try await requestNewFileAgentInventoryQuote(
            name: name,
            description: description,
            assetType: assetType,
            inventoryType: inventoryType,
            expectedUploadCost: expectedUploadCost,
            targetFolderId: targetFolderId,
            nextOwnerMask: nextOwnerMask,
            assetResources: assetResources,
            urlSession: urlSession
        )
        onServerUploadPrice?(quote.uploadPrice)
        let completion = try await confirmNewFileAgentInventoryUpload(
            quote: quote,
            payload: payload,
            urlSession: urlSession
        )
        return completion.assetId
    }

    /// Policy-enforced two-step `NewFileAgentInventory` upload routed through
    /// `capabilityUploadClient` (`InventoryCapabilityUploadClient`).
    func uploadNewFileAgentInventory(
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        targetFolderId: UUID? = nil,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        bytes: Data = Data(),
        urlSession: URLSession? = nil
    ) async throws -> UUID {
        guard hasActiveSession else {
            throw AssetUploadBridgeError.noSession
        }
        guard let capUrl = uploadCapabilityUrl, !capUrl.isEmpty else {
            throw AssetUploadBridgeError.noUploadCapability
        }
        let folderId = targetFolderId
            ?? inventorySnapshot.rootId
            ?? InventoryUploadLlsdCodec.nullUuid
        let request = NewFileAgentInventoryRequest(
            folderId: folderId,
            name: name,
            description: description,
            assetType: assetType,
            inventoryType: inventoryType,
            expectedUploadCost: expectedUploadCost,
            nextOwnerMask: nextOwnerMask
        )
        let client = urlSession.map {
            InventoryCapabilityUploadClient(
                transport: URLSessionCapabilityHTTPTransport(session: $0)
            )
        } ?? capabilityUploadClient
        let completion = try await client.uploadNewFileAgentInventory(
            capUrl: capUrl,
            request: request,
            payload: bytes,
            endpointPolicy: endpointSecurityPolicy
        )
        return completion.assetId
    }

    // MARK: - Phototools Two-Step Snapshot Upload (Photo Album, typeDefault = 15)

    /// Step 1 of Phototools snapshot upload: requests a fee quote and one-time
    /// uploader URL from `NewFileAgentInventory` targeting Photo Album
    /// (`typeDefault = 15`, `inventory_type = "snapshot"`). Charges `L$0` until
    /// `confirmSnapshotUpload` is explicitly invoked.
    func requestSnapshotUploadQuote(
        request quoteRequest: SnapshotPreviewPolicy.QuoteRequest,
        expectedUploadCost: Int = 10,
        urlSession: URLSession? = nil
    ) async throws -> SnapshotQuoteServerResponse {
        guard hasActiveSession else {
            throw SnapshotUploadError.notConnected
        }
        guard let capUrlString = uploadCapabilityUrl, !capUrlString.isEmpty else {
            throw SnapshotUploadError.missingUploadCapability
        }
        guard let capURL = try? endpointSecurityPolicy.validateUrl(capUrlString) else {
            throw SnapshotUploadError.invalidCapabilityURL
        }
        let photoAlbumFolderId = uploadFolderId(forTypeDefault: quoteRequest.typeDefaultFolder)
        let body = SnapshotLlsdCodec.encodeQuoteRequest(
            folderId: photoAlbumFolderId,
            request: quoteRequest,
            expectedUploadCost: expectedUploadCost
        )
        var httpRequest = NotecardFetchSession.makeRequest(url: capURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = body

        let (data, response): (Data, URLResponse)
        if let urlSession {
            (data, response) = try await urlSession.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        } else {
            (data, response) = try await capabilityHttpSessionHolder.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ... 299).contains(status) else {
            throw SnapshotUploadError.httpStatus(status)
        }
        let allowLocalHttp = endpointSecurityPolicy.allowsLocal && capURL.scheme?.lowercased() == "http"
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
        urlSession: URLSession? = nil
    ) async throws -> SnapshotConfirmServerResponse {
        guard hasActiveSession else {
            throw SnapshotUploadError.notConnected
        }
        guard let validatedURL = try? endpointSecurityPolicy.validateUrl(uploaderURL.absoluteString) else {
            throw SnapshotUploadError.invalidCapabilityURL
        }
        guard SnapshotCaptureLogic.isValidJ2kPayload(bytes: j2kBytes, width: width, height: height) else {
            throw SnapshotUploadError.invalidJ2kPayload
        }
        var httpRequest = NotecardFetchSession.makeRequest(url: validatedURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(SnapshotLlsdCodec.octetStreamContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = j2kBytes

        let (data, response): (Data, URLResponse)
        if let urlSession {
            (data, response) = try await urlSession.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        } else {
            (data, response) = try await capabilityHttpSessionHolder.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ... 299).contains(status) else {
            throw SnapshotUploadError.httpStatus(status)
        }
        let confirm = try SnapshotLlsdCodec.parseConfirmResponse(data).get()
        // Snapshot uploads are texture uploads:
        // blank/invisible stay real, a BoM or null
        // new_asset and any sentinel item are
        // masked, and the surviving id fills both
        // roles (Android 5d5a7f98).
        guard let resolved = CapabilityAssetSentinelPolicy
            .resolvedUploadCompletion(
                assetId: UUID(uuidString: confirm.assetID),
                itemId: confirm.inventoryItemID
                    .flatMap(UUID.init(uuidString:)),
                assetType: "texture"
            ) else {
            throw SnapshotUploadError.malformedResponse(
                "Asset upload completed without returning an asset or inventory item ID"
            )
        }
        return SnapshotConfirmServerResponse(
            assetID: resolved.assetId.uuidString.lowercased(),
            inventoryItemID: resolved.inventoryItemId
                .uuidString.lowercased())
    }

    // MARK: - Phototools Free Profile Feed Upload (L$0)

    /// Uploads a JPEG/PNG snapshot with caption and optional region/parcel location
    /// metadata to the resident's Second Life Profile Feed at `L$0`.
    func postSnapshotToProfileFeed(
        imageData: Data,
        format: SnapshotPreviewPolicy.LocalFormat,
        caption: String,
        includeLocation: Bool,
        location: SnapshotPreviewPolicy.ProfileFeedLocation?,
        endpointOverride: String? = nil,
        urlSession: URLSession? = nil
    ) async throws -> SnapshotProfileFeedResponse {
        let endpointString = endpointOverride ?? webProfileUploadCapabilityUrl ?? profileFeedCapabilityUrl
        let allowLocalHttp = endpointSecurityPolicy.allowsLocal
        let validatedRequest = try SnapshotProfileFeedCodec.validateRequest(
            isConnected: hasActiveSession,
            endpointURLString: endpointString,
            imageData: imageData,
            format: format,
            caption: caption,
            includeLocation: includeLocation,
            location: location,
            allowInsecureLocalHttp: allowLocalHttp
        ).get()

        guard let validatedURL = try? endpointSecurityPolicy.validateUrl(validatedRequest.endpointURL.absoluteString) else {
            throw SnapshotProfileFeedError.invalidEndpointURL
        }

        let boundary = "LinkpointProfileFeed-\(UUID().uuidString)"
        let multipartBody = await Task.detached(priority: .userInitiated) {
            SnapshotProfileFeedCodec.encodeMultipartBody(
                request: validatedRequest,
                boundary: boundary
            )
        }.value

        var httpRequest = NotecardFetchSession.makeRequest(url: validatedURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        httpRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        httpRequest.httpBody = multipartBody

        let (data, response): (Data, URLResponse)
        if let urlSession {
            (data, response) = try await urlSession.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        } else {
            (data, response) = try await capabilityHttpSessionHolder.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return try SnapshotProfileFeedCodec.parseResponse(statusCode: status, data: data).get()
    }

    /// Posts a filtered snapshot image to the resident's Second Life Profile Feed
    /// when the region advertises a Profile Feed capability (`ProfileFeed`,
    /// `PostToProfileFeed`, or `SnapshotConfig`).
    func uploadSnapshotToProfileFeed(
        caption: String,
        description: String,
        imageFormat: SnapshotPreviewPolicy.LocalFormat = .jpeg,
        imageData: Data,
        urlSession: URLSession? = nil
    ) async throws -> SnapshotShareServerResponse {
        guard hasActiveSession else {
            throw SnapshotUploadError.notConnected
        }
        guard let capUrlString = profileFeedCapabilityUrl, !capUrlString.isEmpty else {
            throw SnapshotUploadError.missingProfileFeedCapability
        }
        guard let capURL = try? endpointSecurityPolicy.validateUrl(capUrlString) else {
            throw SnapshotUploadError.invalidCapabilityURL
        }
        let body = SnapshotLlsdCodec.encodeProfileFeedRequest(
            caption: SnapshotCaptureLogic.resolvedUploadName(caption),
            description: SnapshotCaptureLogic.resolvedUploadDescription(description),
            imageFormat: imageFormat,
            imageBytes: imageData
        )
        var httpRequest = NotecardFetchSession.makeRequest(url: capURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = body

        let (data, response): (Data, URLResponse)
        if let urlSession {
            (data, response) = try await urlSession.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        } else {
            (data, response) = try await capabilityHttpSessionHolder.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ... 299).contains(status) else {
            throw SnapshotUploadError.httpStatus(status)
        }
        return try SnapshotLlsdCodec.parseProfileFeedResponse(data).get()
    }

    /// Sends a snapshot postcard by email via the region's `SendPostcard` capability.
    /// Supports both direct LLSD completion and two-step one-time `uploader` POST.
    func sendSnapshotPostcard(
        to recipientEmail: String,
        subject: String,
        message: String,
        senderName: String,
        jpegData: Data,
        urlSession: URLSession? = nil
    ) async throws -> SnapshotShareServerResponse {
        guard hasActiveSession else {
            throw SnapshotUploadError.notConnected
        }
        guard let capUrlString = sendPostcardCapabilityUrl, !capUrlString.isEmpty else {
            throw SnapshotUploadError.missingSendPostcardCapability
        }
        guard SnapshotCaptureLogic.isValidEmail(recipientEmail) else {
            throw SnapshotUploadError.invalidRecipientEmail
        }
        guard let capURL = try? endpointSecurityPolicy.validateUrl(capUrlString) else {
            throw SnapshotUploadError.invalidCapabilityURL
        }
        let body = SnapshotLlsdCodec.encodeSendPostcardRequest(
            to: recipientEmail,
            subject: SnapshotCaptureLogic.resolvedUploadName(subject),
            message: SnapshotCaptureLogic.resolvedUploadDescription(message),
            senderName: senderName.trimmingCharacters(in: .whitespacesAndNewlines),
            imageBytes: jpegData
        )
        var httpRequest = NotecardFetchSession.makeRequest(url: capURL)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        httpRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        httpRequest.httpBody = body

        let (data, response): (Data, URLResponse)
        if let urlSession {
            (data, response) = try await urlSession.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        } else {
            (data, response) = try await capabilityHttpSessionHolder.boundedData(
                for: httpRequest,
                maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ... 299).contains(status) else {
            throw SnapshotUploadError.httpStatus(status)
        }
        let allowLocalHttp = endpointSecurityPolicy.allowsLocal && capURL.scheme?.lowercased() == "http"
        let parsed = try SnapshotLlsdCodec.parseSendPostcardResponse(
            data,
            allowInsecureLocalHttp: allowLocalHttp
        ).get()
        switch parsed {
        case .completed(let shareResponse):
            return shareResponse
        case .requiresUpload(let uploaderURL):
            guard let validatedUploaderURL = try? endpointSecurityPolicy.validateUrl(uploaderURL.absoluteString) else {
                throw SnapshotUploadError.invalidUploaderURL
            }
            var uploadRequest = NotecardFetchSession.makeRequest(url: validatedUploaderURL)
            uploadRequest.httpMethod = "POST"
            uploadRequest.setValue(SnapshotPreviewPolicy.LocalFormat.jpeg.mimeType, forHTTPHeaderField: "Content-Type")
            uploadRequest.setValue(SnapshotLlsdCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
            uploadRequest.httpBody = jpegData

            let (uploadData, uploadResponse): (Data, URLResponse)
            if let urlSession {
                (uploadData, uploadResponse) = try await urlSession.boundedData(
                    for: uploadRequest,
                    maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                )
            } else {
                (uploadData, uploadResponse) = try await capabilityHttpSessionHolder.boundedData(
                    for: uploadRequest,
                    maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                )
            }
            let uploadStatus = (uploadResponse as? HTTPURLResponse)?.statusCode ?? 0
            guard (200 ... 299).contains(uploadStatus) else {
                throw SnapshotUploadError.httpStatus(uploadStatus)
            }
            let finalParsed = try SnapshotLlsdCodec.parseSendPostcardResponse(
                uploadData,
                allowInsecureLocalHttp: allowLocalHttp
            ).get()
            switch finalParsed {
            case .completed(let shareResponse):
                return shareResponse
            case .requiresUpload:
                return SnapshotShareServerResponse(statusMessage: "Postcard sent.", referenceID: nil)
            }
        }
    }

    /// Step 1 for `AssetUploadView`: validates raw encoding support before any
    /// network call, then requests a fee quote and one-time uploader URL.
    func requestAssetUploadQuote(
        kind: UploadAssetKind,
        name: String,
        description: String,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        targetFolderId: UUID? = nil,
        inspection: AssetInspection? = nil,
        fileName: String? = nil,
        rawBytes: Data? = nil,
        urlSession: URLSession? = nil
    ) async throws -> NewFileAgentInventoryQuote {
        if let unsupportedMessage = AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: kind,
            fileName: fileName,
            bytes: rawBytes,
            inspection: inspection
        ) {
            throw AssetUploadBridgeError.unsupportedRawEncoding(unsupportedMessage)
        }
        let descriptor = AssetUploadLogic.wireDescriptor(for: kind, inspection: inspection)
        let folder = targetFolderId ?? uploadFolderId(forTypeDefault: descriptor.defaultFolderType)
        let assetResources: MeshAssetResourcesQuote?
        if kind == .mesh {
            if case .mesh(let meshInspection) = inspection {
                assetResources = AssetUploadLogic.buildMeshAssetResourcesQuote(
                    for: meshInspection,
                    name: name
                )
            } else if let rawBytes, !rawBytes.isEmpty {
                assetResources = MeshAssetResourcesQuote(
                    meshName: name,
                    highLodBytes: rawBytes.count,
                    meshPayloadBytes: rawBytes
                )
            } else {
                assetResources = nil
            }
        } else {
            assetResources = nil
        }
        return try await requestNewFileAgentInventoryQuote(
            name: name,
            description: description,
            assetType: descriptor.assetType,
            inventoryType: descriptor.inventoryType,
            expectedUploadCost: descriptor.expectedUploadCost,
            targetFolderId: folder,
            nextOwnerMask: nextOwnerMask,
            assetResources: assetResources,
            urlSession: urlSession
        )
    }

    /// Step 2 for `AssetUploadView`: commits the binary payload to the quoted
    /// one-time uploader URL after user confirmation.
    func confirmAssetUpload(
        quote: NewFileAgentInventoryQuote,
        payload: Data,
        urlSession: URLSession? = nil
    ) async throws -> NewFileAgentInventoryCompletion {
        try await confirmNewFileAgentInventoryUpload(
            quote: quote,
            payload: payload,
            urlSession: urlSession
        )
    }

    func uploadAsset(
        kind: UploadAssetKind,
        name: String,
        description: String,
        bytes: Data,
        nextOwnerMask: Int = AssetUploadLogic.fullPermissionsMask,
        targetFolderId: UUID? = nil,
        inspection: AssetInspection? = nil,
        fileName: String? = nil,
        animationOptions: BvhAnimationOptions = BvhAnimationOptions(),
        labels: UploadDefaultAndThumbnailAssetLabels = .english,
        urlSession: URLSession? = nil,
        onServerUploadPrice: (@MainActor (Int) -> Void)? = nil
    ) async throws -> UUID {
        if uploadTransportOverride != nil, urlSession == nil {
            let prepared = try AssetUploadPayloadPreparer.prepare(
                kind: kind,
                name: name,
                description: description,
                bytes: bytes,
                inspection: inspection,
                fileName: fileName,
                animationOptions: animationOptions,
                defaultAssetName: labels.defaultAssetName
            )
            let folder = targetFolderId ?? uploadFolderId(forTypeDefault: kind.defaultFolderType)
            return try await uploadNewFileAgentInventory(
                name: prepared.sanitizedName,
                description: prepared.sanitizedDescription,
                assetType: prepared.assetType,
                inventoryType: prepared.inventoryType,
                expectedUploadCost: prepared.expectedUploadCost,
                payload: prepared.payload,
                targetFolderId: folder,
                nextOwnerMask: nextOwnerMask,
                assetResources: prepared.assetResources,
                onServerUploadPrice: onServerUploadPrice
            )
        }
        if let unsupportedMessage = AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: kind,
            fileName: fileName,
            bytes: bytes,
            inspection: inspection
        ) {
            throw AssetUploadBridgeError.unsupportedRawEncoding(unsupportedMessage)
        }
        let payload: Data
        if kind == .image {
            payload = try AssetUploadLogic.prepareImagePayload(bytes: bytes).bytes
        } else if kind == .sound {
            guard !bytes.isEmpty else {
                throw AssetUploadBridgeError.emptyPayload
            }
            payload = try AssetUploadLogic.prepareSoundPayload(bytes: bytes)
        } else if kind == .animation {
            guard !bytes.isEmpty else {
                throw AssetUploadBridgeError.emptyPayload
            }
            payload = try AssetUploadLogic.prepareAnimationPayload(
                bytes: bytes,
                fileName: fileName,
                options: animationOptions
            )
        } else {
            guard !bytes.isEmpty else {
                throw AssetUploadBridgeError.emptyPayload
            }
            payload = bytes
        }
        let descriptor = AssetUploadLogic.wireDescriptor(for: kind, inspection: inspection)
        let folder = targetFolderId ?? uploadFolderId(forTypeDefault: descriptor.defaultFolderType)
        let assetResources: MeshAssetResourcesQuote?
        if kind == .mesh {
            if case .mesh(let meshInspection) = inspection {
                assetResources = AssetUploadLogic.buildMeshAssetResourcesQuote(
                    for: meshInspection,
                    name: name
                )
            } else {
                assetResources = MeshAssetResourcesQuote(
                    meshName: name,
                    highLodBytes: payload.count,
                    meshPayloadBytes: payload
                )
            }
        } else {
            assetResources = nil
        }
        return try await uploadNewFileAgentInventory(
            name: name,
            description: description,
            assetType: descriptor.assetType,
            inventoryType: descriptor.inventoryType,
            expectedUploadCost: descriptor.expectedUploadCost,
            payload: payload,
            targetFolderId: folder,
            nextOwnerMask: nextOwnerMask,
            assetResources: assetResources,
            urlSession: urlSession,
            onServerUploadPrice: onServerUploadPrice
        )
    }

    private func mapSnapshotUploadError<T>(_ work: () throws -> T) throws -> T {
        do {
            return try work()
        } catch let error as SnapshotUploadError {
            switch error {
            case .notConnected:
                throw AssetUploadBridgeError.noSession
            case .missingUploadCapability:
                throw AssetUploadBridgeError.noUploadCapability
            case .missingProfileFeedCapability:
                throw AssetUploadBridgeError.invalidPayload(
                    SnapshotPreviewPolicy.profileFeedUnavailableMessage
                )
            case .missingSendPostcardCapability:
                throw AssetUploadBridgeError.invalidPayload(
                    SnapshotPreviewPolicy.postcardUnavailableMessage
                )
            case .invalidRecipientEmail:
                throw AssetUploadBridgeError.invalidPayload(
                    "Enter a valid recipient email address."
                )
            case .invalidCapabilityURL:
                throw AssetUploadBridgeError.invalidCapabilityURL
            case .invalidUploaderURL:
                throw AssetUploadBridgeError.invalidUploaderURL
            case .invalidJ2kPayload:
                throw AssetUploadBridgeError.invalidImagePayload
            case .httpStatus(let code):
                throw AssetUploadBridgeError.httpStatus(code)
            case .serverError(let message):
                throw AssetUploadBridgeError.serverError(message)
            case .malformedResponse(let detail):
                throw AssetUploadBridgeError.malformedResponse(detail)
            }
        }
    }

    // MARK: - Wave 1 Policy Evaluation (Recent/Give, Batch Fetch, Outfits, Body Shape)

    func recentInventoryItems(
        window: InventoryRecentTimeWindow,
        selectedAssetTypes: Set<Int> = [],
        query: String = "",
        filter: InventoryFilterState = InventoryFilterState(),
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
            sortOrder: sortOrder,
            filter: filter,
            selfId: selfId,
            lastLogoffEpochSec: lastLogoffEpochSec
        )
    }

    func filterAndSortInventoryItems(
        _ items: [InventoryItemInfo],
        selectedAssetTypes: Set<Int>,
        filter: InventoryFilterState = InventoryFilterState(),
        query: String = "",
        sortOrder: InventoryItemSortOrder,
        nowEpochSec: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> [InventoryItemInfo] {
        InventoryRecentGivePolicy.filterAndSort(
            state: inventorySnapshot,
            items: items,
            selectedAssetTypes: selectedAssetTypes,
            sortOrder: sortOrder,
            filter: filter,
            query: query,
            selfId: selfId,
            nowEpochSec: nowEpochSec,
            lastLogoffEpochSec: lastLogoffEpochSec,
            loginEpochSec: sessionLoginEpochSec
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
        guard supportsBodyShapeSave && hasUpdateAgentInventoryCapability else {
            return .error(reason: Self.bodyShapeCapabilityNotice)
        }
        let assetId = wornShapeEntry()?.assetId.uuidString.lowercased() ?? ""
        return .success(assetId: assetId, usedUdpFallback: false)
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
        guard supportsBodyShapeSave && hasNewFileAgentInventoryCapability else {
            return .error(reason: Self.bodyShapeCapabilityNotice)
        }
        return .success(assetId: "", usedUdpFallback: false)
    }

    /// Publishes draft 249-byte `visualParams` from `ShapeStudioSheet` for live
    /// client-side 3D preview on the self avatar.
    func updateLiveShapePreview(visualParams: [UInt8]) {
        let normalized = WearableCodecPolicy.ensureStandardParamArray(visualParams)
        if liveShapePreviewVisualParams != normalized {
            liveShapePreviewVisualParams = normalized
        }
    }

    /// Clears any active draft `visualParams` preview so the viewport restores
    /// the worn avatar proportions.
    func clearLiveShapePreview() {
        if liveShapePreviewVisualParams != nil {
            liveShapePreviewVisualParams = nil
        }
    }

    func shapeUploadRoute() -> BodyShapeEditorPolicy.UploadRoute {
        let hasUpdateCap = capabilities[BodyShapeEditorPolicy.updateAgentInventoryCap]
            .map { !$0.isEmpty } ?? false
        return BodyShapeEditorPolicy.uploadRoute(hasUpdateCap: hasUpdateCap)
    }

    // MARK: - SSA Wearable Studio & Manual Rebake

    /// Returns the currently worn entry for `slot` (0–16), falling back to any
    /// matching link inside the Current Outfit Folder if `wornBySlot` has not
    /// yet been populated from UDP.
    func wornWearableEntry(for slot: WearableResolutionPolicy.Slot) -> WearableResolutionPolicy.Worn? {
        if let direct = wearablesController.wornBySlot[slot] {
            return direct
        }
        guard let cofId = inventorySnapshot.currentOutfitFolderId(),
              let cofItems = inventorySnapshot.items[cofId] else {
            return nil
        }
        let policyInv = inventorySnapshot.toWearablePolicyInventory()
        for entry in cofItems {
            let resolved = inventorySnapshot.resolveLinkedItem(entry)
            let resolvedSlot = WearableResolutionPolicy.resolveWearableSlot(
                entry.toWearablePolicyItem(),
                inventory: policyInv,
                worn: wearablesController.wornSorted
            )
            if resolvedSlot == slot {
                return WearableResolutionPolicy.Worn(
                    slot: slot,
                    itemId: resolved.id,
                    assetId: resolved.assetId ?? WearablesController.nullUUID,
                    name: WearableResolutionPolicy.isBlank(resolved.name) ? entry.name : resolved.name
                )
            }
        }
        return nil
    }

    /// Returns the currently worn Shape entry (`slot == .shape`).
    func wornShapeEntry() -> WearableResolutionPolicy.Worn? {
        wornWearableEntry(for: .shape)
    }

    /// Resolves the `InventoryItemInfo` for the currently worn wearable in `slot`, if loaded.
    func wornWearableInventoryItem(for slot: WearableResolutionPolicy.Slot) -> InventoryItemInfo? {
        guard let worn = wornWearableEntry(for: slot) else { return nil }
        return inventorySnapshot.findItem(id: worn.itemId)
    }

    /// Resolves the `InventoryItemInfo` for the currently worn Shape, if loaded.
    func wornShapeInventoryItem() -> InventoryItemInfo? {
        wornWearableInventoryItem(for: .shape)
    }

    /// True when the worn wearable item for `slot` is loaded in inventory and its
    /// effective permissions (`ownerMask & baseMask`) allow modification.
    func canModifyWornWearable(slot: WearableResolutionPolicy.Slot) -> Bool {
        guard let item = wornWearableInventoryItem(for: slot) else { return false }
        let perms = CanonicalWearablePermissions(
            baseMask: item.baseMask,
            ownerMask: item.ownerMask
        )
        return perms.isModifiable
            && SsaShapeSaveBakePolicy.canModify(ownerMask: item.ownerMask, baseMask: item.baseMask)
    }

    /// True when the worn shape item is loaded in inventory and modifiable.
    var canModifyWornShape: Bool {
        canModifyWornWearable(slot: .shape)
    }

    /// Evaluates the RLVa triple gate for editing a wearable in `slot`.
    func rlvaBlocksWearableEdit(slot: WearableResolutionPolicy.Slot) -> Bool {
        let canAddGlobal = canAddOutfit(layer: nil)
        let canRemoveGlobal = canRemoveOutfit(layer: nil)
        let canModifyOutfit = AgentWearablesFoundationPolicy.canModifyOutfit(
            canAdd: canAddGlobal,
            canRemove: canRemoveGlobal
        )
        let layerName = slot.rlvaLayerName
        return BodyShapeEditorPolicy.rlvaBlocksShape(
            canModifyOutfit: canModifyOutfit,
            canAddShape: canAddOutfit(layer: layerName),
            canRemoveShape: canRemoveOutfit(layer: layerName)
        )
    }

    /// Evaluates the RLVa triple gate for shape editing.
    var rlvaBlocksShapeEdit: Bool {
        rlvaBlocksWearableEdit(slot: .shape)
    }

    /// Current COF folder version (used by `UpdateAvatarAppearance`).
    var currentOutfitFolderVersion: Int {
        guard let cofId = inventorySnapshot.currentOutfitFolderId(),
              let folder = inventorySnapshot.folders[cofId] else {
            return 0
        }
        return folder.version
    }

    /// Fetches and parses any worn wearable asset via `ViewerAsset`
    /// (`bodypart_id` for slots 0–3, `clothing_id` for slots 4–16).
    func fetchWornWearableAsset(
        slot: WearableResolutionPolicy.Slot,
        assetId: UUID
    ) async -> CanonicalWearable? {
        guard hasActiveSession else { return nil }
        return await shapeSyncCoordinator.fetchWornWearableAsset(
            viewerAssetCapUrl: viewerAssetCapUrl,
            assetId: assetId,
            slot: slot
        )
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

    /// Saves edited wearable parameters and textures for any of the 17 slots
    /// in-place (`UpdateAgentInventory`) or as a new wearable
    /// (`NewFileAgentInventory` in Body Parts or Clothing + COF link),
    /// then bakes appearance via `UpdateAvatarAppearance`.
    @discardableResult
    func saveEditedWearable(
        slot: WearableResolutionPolicy.Slot,
        editedParams: [Int: Float],
        editedTextures: [Int: String] = [:],
        saveAsNew: Bool,
        newName: String? = nil,
        newDescription: String? = nil,
        existingAsset: SsaParsedWearableAsset? = nil,
        existingWearable: CanonicalWearable? = nil,
        existingFetchFailed: Bool = false
    ) async -> SsaShapeSaveOutcome {
        lastAppearanceSyncRetry = .save(
            slot: slot,
            editedParams: editedParams,
            editedTextures: editedTextures,
            saveAsNew: saveAsNew,
            newShapeName: newName,
            newShapeDescription: newDescription,
            existingAsset: existingAsset,
            existingWearable: existingWearable,
            existingFetchFailed: existingFetchFailed
        )

        let worn = wornWearableEntry(for: slot)
        let invItem = wornWearableInventoryItem(for: slot)
        let ownerIdString = (selfId ?? WearablesController.nullUUID).uuidString.lowercased()
        let creatorIdString = (invItem?.creatorId ?? selfId ?? WearablesController.nullUUID).uuidString.lowercased()
        let targetFolderId = inventorySnapshot.wearableFolderId(for: slot) ?? inventorySnapshot.rootId

        let itemModifiable: Bool = invItem.map {
            let perms = CanonicalWearablePermissions(baseMask: $0.baseMask, ownerMask: $0.ownerMask)
            return perms.isModifiable
        } ?? false
        let assetModifiable = existingWearable?.permissions.isModifiable ?? true

        let request = SsaShapeSaveRequest(
            slot: slot,
            editedParams: editedParams,
            editedTextures: editedTextures,
            saveAsNew: saveAsNew,
            newShapeName: newName,
            newShapeDescription: newDescription,
            existingAsset: existingAsset,
            canonicalExistingAsset: existingWearable,
            existingFetchFailed: existingFetchFailed,
            wornItemId: worn?.itemId,
            wornItemName: invItem?.name ?? worn?.name,
            wornItemKnown: invItem != nil,
            wornItemCanModify: itemModifiable && assetModifiable,
            bodyPartsFolderId: targetFolderId,
            cofVersion: currentOutfitFolderVersion,
            ownerId: ownerIdString,
            creatorId: creatorIdString,
            rlvaBlocked: rlvaBlocksWearableEdit(slot: slot)
        )

        let outcome = await shapeSyncCoordinator.saveShape(
            request: request,
            connected: hasActiveSession,
            capabilities: capabilities,
            supportsLiveWearablePackets: supportsLiveWearablePackets,
            onLinkNewShapeToCof: { [weak self] itemId, assetId, name, desc in
                await self?.wearablesController.linkAndWearSavedWearable(
                    slot: slot,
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
        await saveEditedWearable(
            slot: .shape,
            editedParams: editedParams,
            saveAsNew: saveAsNew,
            newName: newShapeName,
            newDescription: newShapeDescription,
            existingAsset: existingAsset,
            existingFetchFailed: existingFetchFailed
        )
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
            let slot,
            let editedParams,
            let editedTextures,
            let saveAsNew,
            let newShapeName,
            let newShapeDescription,
            let existingAsset,
            let existingWearable,
            let existingFetchFailed
        ):
            _ = await saveEditedWearable(
                slot: slot,
                editedParams: editedParams,
                editedTextures: editedTextures,
                saveAsNew: saveAsNew,
                newName: newShapeName,
                newDescription: newShapeDescription,
                existingAsset: existingAsset,
                existingWearable: existingWearable,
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

    /// Cancels any in-flight unpack task cleanly on disconnect or backgrounding
    /// without deleting any kept unconfirmed box.
    func cancelInFlightInventoryOperationsForLifecycleBoundary(
        reason: String = UnpackStepLabels.notConnected
    ) {
        activeUnpackTask?.cancel()
        activeUnpackTask = nil
        if case .working(let itemName, _) = unpackProgress {
            unpackProgress = .error(itemName: itemName, reason: reason)
        }
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        activeUnpackTask?.cancel()
        activeUnpackTask = nil
        hasActiveSession = false
        clearInventoryShareHandler()
        selfId = nil
        recentSelfAnimations = []
        animationPrioritiesById = [:]
        selfAnimationHistoryStore.clearOnDisconnect()
        animationExplorerRevision &+= 1
        // Session 1837: stamp the persisted last-logoff anchor
        // for the bound account before the account tuple is
        // cleared below. A repeat reset finds no account and
        // never overwrites the stamp with a later time.
        if let account = inventoryFavouritesAccount {
            InventoryLastLogoffStore.save(
                Int64(Date().timeIntervalSince1970),
                gridKey: account.gridKey, name: account.name,
                defaults: inventoryLogoffDefaults
            )
        }
        lastLogoffEpochSec = nil
        sessionLoginEpochSec = nil
        capabilities = [:]
        clearPaymentState()
        commitInventorySnapshot(InventorySnapshot())
        folderThumbnailOverlay = [:]
        itemThumbnailOverlay = [:]
        hydratedThumbnailFolderIds = []
        currentInventoryFolderId = nil
        focusedInventoryPaneId = nil
        activeGestureIds = []
        gestureMetadataByItemId = [:]
        rlvaRestrictions.clearAll()
        rlvaRestrictions.enabled = false
        rlvaSitBlockedNotice = nil
        rlvaOutfitGateBox.update(rlvaRestrictions)
        onRlvaRestrictionsChanged?(rlvaRestrictions)
        wearablesController.resetForDisconnect()
        clearLiveShapePreview()
        cancelAppearanceSyncForLifecycleBoundary()
        inventoryFavouritesAccount = nil
        inventoryFavouriteIds = []
        resolvedLandmarkDestinations = [:]
        spendLedgerAccount = nil
        persistedSpendLedger = []
        paymentHistoryAccount = nil
        outfitLookbookStore.unbindAccount()
        landmarkFavoritesStore.unbindGrid()
        isLoadingRegionRestartLandmarks = false
        lastRegionRestartLandmarkFetchNotificationId = nil
        pendingInventoryReveal = nil
        inventoryClipboard = nil
        inventoryClipboardItems = []
        copiedLegacyTexture = nil
        unpackProgress = .idle
        baseCapabilities = .none
        resetObjectPropertiesForRegionChange()
        taskInventoryByLocalId = [:]
        objectMediaById = [:]
        objectMediaLoadingIds = []
        clearLocalTexturesForSessionReset()
        textureFetchSource.clearAll()
        endpointSecurityPolicy = .publicOnly
        notecardSessionHolder.resetAndInvalidate(policy: .publicOnly)
        capabilityHttpSessionHolder.resetAndInvalidate(policy: .publicOnly)
        textureFetchSource.invalidateSession(resettingPolicyTo: .publicOnly)
        shapeSyncCoordinator.resetEndpointSecurityPolicy(to: .publicOnly)
        capabilityUploadClient.resetEndpointSecurityPolicy(to: .publicOnly)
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
              let cap = inventoryApiV3CapUrl,
              (try? endpointSecurityPolicy.validateUrl(cap)) != nil else {
            let outcome = AgentWearablesCofSyncPolicy.createLinkOutcome(
                aisSucceeded: false, aisIdExtracted: false,
                udpSent: false, returnedIdParses: false
            )
            return outcome == .targetIdFallback ? targetId : UUID()
        }

        let trimmedCap = cap.hasSuffix("/") ? String(cap.dropLast()) : cap
        let targetUrlString = "\(trimmedCap)/category/\(folderId.uuidString.lowercased())"
        guard let url = try? endpointSecurityPolicy.validateUrl(targetUrlString) else {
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

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "POST"
        request.setValue("application/llsd+json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        do {
            let (data, status) = try await performAisHttpRequest(request)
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

    func createInventoryLinks(
        folderId: UUID,
        requests: [AisLinkRequest]
    ) async throws -> [UUID?] {
        guard !requests.isEmpty else { return [] }
        try Task.checkCancellation()

        let folderIdStr = folderId.uuidString.lowercased()
        let aisCap = hasActiveSession ? inventoryApiV3CapUrl : nil
        let initialTransport = AisBatchCofSyncPolicy.transport(
            aisAvailable: aisCap != nil,
            aisStatus: nil
        )
        guard initialTransport == .ais, let cap = aisCap else {
            return try await sequentialFallbackCreateLinks(
                folderId: folderId,
                requests: requests
            )
        }

        let trimmedCap = cap.hasSuffix("/") ? String(cap.dropLast()) : cap
        let urlString = trimmedCap + AisBatchCofSyncPolicy.categoryPath(folderId: folderIdStr)
        guard let url = try? endpointSecurityPolicy.validateUrl(urlString) else {
            return Array(repeating: nil, count: requests.count)
        }

        let chunks = AisBatchCofSyncPolicy.chunks(
            requests,
            maxPerBatch: AisBatchCofSyncPolicy.maxLinksPerBatch
        )
        var results: [UUID?] = []
        results.reserveCapacity(requests.count)

        for (chunkIndex, chunk) in chunks.enumerated() {
            try Task.checkCancellation()

            let linkDicts: [[String: Any]] = chunk.map { req in
                [
                    "linked_id": req.targetId.lowercased(),
                    "type": req.assetType,
                    "inv_type": req.invType,
                    "name": AgentWearablesCofSyncPolicy.linkNameTruncated(req.name),
                    "desc": req.description,
                ]
            }
            let payload: [String: Any] = ["links": linkDicts]
            guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
                results.append(contentsOf: Array(repeating: nil, count: chunk.count))
                continue
            }

            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpMethod = "POST"
            request.setValue("application/llsd+json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body

            let data: Data
            let status: Int
            do {
                (data, status) = try await performAisHttpRequest(request)
            } catch {
                let isCancel = (error is CancellationError)
                    || Task.isCancelled
                    || (error as? URLError)?.code == .cancelled
                switch AisBatchCofSyncPolicy.batchErrorRoute(
                    isCancellation: isCancel,
                    aisStatus: nil
                ) {
                case .propagateCancellation:
                    throw CancellationError()
                case .refreshOnly:
                    results.append(contentsOf: Array(repeating: nil, count: chunk.count))
                    continue
                case .failure:
                    throw error
                }
            }

            if AisBatchCofSyncPolicy.transport(aisAvailable: true, aisStatus: status) == .udpSequential {
                let remaining = chunks[chunkIndex...].flatMap { $0 }
                let fallbackIds = try await sequentialFallbackCreateLinks(
                    folderId: folderId,
                    requests: remaining
                )
                results.append(contentsOf: fallbackIds)
                return results
            }

            if !(200 ... 299).contains(status) {
                switch AisBatchCofSyncPolicy.batchErrorRoute(
                    isCancellation: Task.isCancelled,
                    aisStatus: status
                ) {
                case .propagateCancellation:
                    throw CancellationError()
                case .refreshOnly:
                    results.append(contentsOf: Array(repeating: nil, count: chunk.count))
                    continue
                case .failure:
                    throw AisBatchCofSyncPolicy.HttpError(statusCode: status)
                }
            }

            let bodyStr = String(data: data, encoding: .utf8) ?? ""
            let parsed = AisBatchCofSyncPolicy.parsedLinksFromJson(bodyStr)
            let singleFallbackId = chunk.count == 1
                ? Self.extractAisLinkUUID(from: data)?.uuidString.lowercased()
                : nil
            let matchedStrings = AisBatchCofSyncPolicy.matchLinkIds(
                folderId: folderIdStr,
                requests: chunk,
                parsed: parsed,
                singleFallbackId: singleFallbackId
            )

            for (req, matchedStr) in zip(chunk, matchedStrings) {
                switch AisBatchCofSyncPolicy.batchSlot(
                    returnedId: matchedStr,
                    targetId: req.targetId,
                    cofId: folderIdStr
                ) {
                case .created(let linkId):
                    results.append(UUID(uuidString: linkId))
                case .needsRefresh, .invalidUuid:
                    results.append(nil)
                }
            }
        }

        return results
    }

    // MARK: - AISv3 Thumbnail Sync (GET hydration, PATCH writes & texture upload)

    /// Hydrates `thumbnail.asset_id` metadata for `folderId`, its direct child
    /// folders, and its direct items via AISv3 `GET /category/{folderId}`.
    /// Returns `true` when metadata was fetched and merged.
    @discardableResult
    func hydrateCategoryThumbnails(folderId: UUID, force: Bool = false) async -> Bool {
        guard isAisThumbnailSupported,
              let cap = inventoryApiV3CapUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cap.isEmpty else {
            return false
        }
        if !force, hydratedThumbnailFolderIds.contains(folderId) {
            return true
        }
        let trimmedCap = cap.hasSuffix("/") ? String(cap.dropLast()) : cap
        let targetUrlString = "\(trimmedCap)/category/\(folderId.uuidString.lowercased())"
        guard let url = try? endpointSecurityPolicy.validateUrl(targetUrlString) else {
            return false
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue(LlsdXmlCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")

        do {
            let (data, status) = try await performAisHttpRequest(request)
            guard (200 ... 299).contains(status),
                  let parsed = LlsdXmlCodec.parseAisCategoryThumbnails(data) else {
                return false
            }
            if parsed.hasCategoryThumbnail {
                folderThumbnailOverlay[parsed.categoryId ?? folderId] = parsed.categoryThumbnailId
            }
            for (childId, thumb) in parsed.childFolderThumbnails {
                folderThumbnailOverlay[childId] = thumb
            }
            for (itemId, thumb) in parsed.itemThumbnails {
                itemThumbnailOverlay[itemId] = thumb
            }
            hydratedThumbnailFolderIds.insert(folderId)
            let overlaid = inventorySnapshot.applyingThumbnailOverlay(
                folderOverlay: folderThumbnailOverlay,
                itemOverlay: itemThumbnailOverlay
            )
            if overlaid.changed {
                commitInventorySnapshot(overlaid.snapshot)
            }

            if folderId == inventorySnapshot.myOutfitsFolderId() {
                await syncOutfitLookbookThumbnails(for: inventorySnapshot.children(of: folderId))
            }
            return true
        } catch {
            return false
        }
    }

    /// Reconciles `OutfitLookbookStore` cached outfit previews against server-synced
    /// `thumbnailId` values, downloading missing or changed textures via
    /// `ViewerAssetTextureFetchSource` (which honors `noAssetFetch`).
    func syncOutfitLookbookThumbnails(for folders: [InventoryFolderInfo]) async {
        for folder in folders {
            let remoteThumb = OutfitRemoteTexturePolicy
                .resolveRemoteTextureId(
                    folder: folder,
                    snapshot: inventorySnapshot)
            if remoteThumb == nil {
                outfitLookbookStore.clearSyncedThumbnailIfRemovedRemotely(
                    for: folder.id,
                    remoteAssetId: nil
                )
                continue
            }
            guard let assetId = remoteThumb,
                  outfitLookbookStore.needsSyncedThumbnailDownload(
                      for: folder.id,
                      remoteAssetId: assetId
                  ) else {
                continue
            }
            #if canImport(UIKit)
                let result = await textureFetchSource.fetchDecodedImage(
                    id: assetId,
                    maxDimension: 256,
                    isPreviewMip: false
                )
                if case .success(let decoded) = result {
                    let image = UIImage(cgImage: decoded.cgImage)
                    _ = outfitLookbookStore.saveSyncedThumbnail(
                        image: image,
                        assetId: assetId,
                        for: folder.id
                    )
                }
            #endif
        }
    }

    /// Updates or clears an inventory folder's synced AISv3 thumbnail
    /// (`PATCH /category/{folderId}`). Returns `true` when persisted via AISv3,
    /// or `false` when `InventoryAPIv3` is unavailable on the current grid.
    @discardableResult
    func updateInventoryFolderThumbnail(
        folderId: UUID,
        thumbnailId: UUID?
    ) async throws -> Bool {
        guard hasActiveSession else {
            throw InventoryThumbnailError.notConnected
        }
        _ = try InventoryThumbnailLogic.validateFolderThumbnailEdit(
            folderId: folderId,
            in: inventorySnapshot
        )
        guard let cap = inventoryApiV3CapUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cap.isEmpty else {
            return false
        }
        let trimmedCap = cap.hasSuffix("/") ? String(cap.dropLast()) : cap
        let targetUrlString = "\(trimmedCap)/category/\(folderId.uuidString.lowercased())"
        guard let url = try? endpointSecurityPolicy.validateUrl(targetUrlString) else {
            throw InventoryThumbnailError.invalidCapabilityUrl
        }

        let effectiveThumb = LlsdXmlCodec.normalizeThumbnailId(thumbnailId)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "PATCH"
        request.setValue(LlsdXmlCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        request.setValue(LlsdXmlCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        request.httpBody = LlsdXmlCodec.encodeThumbnailPatch(thumbnailId: effectiveThumb)

        let (_, status): (Data, Int)
        do {
            (_, status) = try await performAisHttpRequest(request)
        } catch {
            throw InventoryThumbnailError.networkFailure(error.localizedDescription)
        }
        guard (200 ... 299).contains(status) else {
            throw InventoryThumbnailError.httpStatus(status)
        }

        folderThumbnailOverlay[folderId] = effectiveThumb
        let overlaid = inventorySnapshot.applyingThumbnailOverlay(
            folderOverlay: folderThumbnailOverlay,
            itemOverlay: itemThumbnailOverlay
        )
        if overlaid.changed {
            commitInventorySnapshot(overlaid.snapshot)
        }
        if effectiveThumb == nil {
            outfitLookbookStore.removeThumbnail(for: folderId)
        }
        return true
    }

    /// Updates or clears an inventory item's synced AISv3 thumbnail
    /// (`PATCH /item/{itemId}`). Returns `true` when persisted via AISv3,
    /// or `false` when `InventoryAPIv3` is unavailable on the current grid.
    @discardableResult
    func updateInventoryItemThumbnail(
        itemId: UUID,
        thumbnailId: UUID?
    ) async throws -> Bool {
        guard hasActiveSession else {
            throw InventoryThumbnailError.notConnected
        }
        _ = try InventoryThumbnailLogic.validateItemThumbnailEdit(
            itemId: itemId,
            in: inventorySnapshot
        )
        guard let cap = inventoryApiV3CapUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cap.isEmpty else {
            return false
        }
        let trimmedCap = cap.hasSuffix("/") ? String(cap.dropLast()) : cap
        let targetUrlString = "\(trimmedCap)/item/\(itemId.uuidString.lowercased())"
        guard let url = try? endpointSecurityPolicy.validateUrl(targetUrlString) else {
            throw InventoryThumbnailError.invalidCapabilityUrl
        }

        let effectiveThumb = LlsdXmlCodec.normalizeThumbnailId(thumbnailId)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "PATCH"
        request.setValue(LlsdXmlCodec.llsdXmlContentType, forHTTPHeaderField: "Content-Type")
        request.setValue(LlsdXmlCodec.llsdXmlContentType, forHTTPHeaderField: "Accept")
        request.httpBody = LlsdXmlCodec.encodeThumbnailPatch(thumbnailId: effectiveThumb)

        let (_, status): (Data, Int)
        do {
            (_, status) = try await performAisHttpRequest(request)
        } catch {
            throw InventoryThumbnailError.networkFailure(error.localizedDescription)
        }
        guard (200 ... 299).contains(status) else {
            throw InventoryThumbnailError.httpStatus(status)
        }

        itemThumbnailOverlay[itemId] = effectiveThumb
        let overlaid = inventorySnapshot.applyingThumbnailOverlay(
            folderOverlay: folderThumbnailOverlay,
            itemOverlay: itemThumbnailOverlay
        )
        if overlaid.changed {
            commitInventorySnapshot(overlaid.snapshot)
        }
        return true
    }

    /// Step 1 of uploading a new thumbnail image: requests an L$ fee quote and
    /// one-time uploader URL from `NewFileAgentInventory` targeting the Textures
    /// folder (`typeDefault == 0`). Charges `L$0` until `completeThumbnailUpload`
    /// is explicitly called after user confirmation.
    func requestThumbnailUploadQuote(
        targetName: String,
        expectedUploadCost: Int = 10,
        labels: UploadDefaultAndThumbnailAssetLabels = .english,
        urlSession: URLSession? = nil
    ) async throws -> NewFileAgentInventoryQuote {
        let texturesFolderId = uploadFolderId(forTypeDefault: 0)
        return try await requestNewFileAgentInventoryQuote(
            name: InventoryThumbnailLogic.uploadTextureName(
                for: targetName, labels: labels
            ),
            description: labels.thumbnailDescription(
                targetName: targetName
            ),
            assetType: "texture",
            inventoryType: "texture",
            expectedUploadCost: expectedUploadCost,
            targetFolderId: texturesFolderId,
            nextOwnerMask: AssetUploadLogic.fullPermissionsMask,
            urlSession: urlSession
        )
    }

    /// Session texture-upload quote seam for the studio-plan
    /// wizard — Android `StudioPlanRezSession
    /// .requestTextureUploadQuote(name:description:)`
    /// (StudioPlanRezzer.kt:735-738,779-782 @98296cc4),
    /// whose default description is "Uploaded from
    /// Linkpoint" and which the wizard overrides with
    /// "Uploaded from <plan name>". Step 1 only: requests
    /// the fee quote and one-time uploader URL for a
    /// texture/texture upload at the image kind's expected
    /// cost, targeting the Textures folder
    /// (`typeDefault == 0`, as `requestThumbnailUploadQuote`
    /// does); no bytes move and no L$ is charged until a
    /// later step-2 confirm. Session/capability failures
    /// surface as the existing `AssetUploadBridgeError`
    /// cases from `requestNewFileAgentInventoryQuote`.
    func requestTextureUploadQuote(
        name: String,
        description: String = "Uploaded from Linkpoint",
        urlSession: URLSession? = nil
    ) async throws -> NewFileAgentInventoryQuote {
        try await requestNewFileAgentInventoryQuote(
            name: name,
            description: description,
            assetType: "texture",
            inventoryType: "texture",
            expectedUploadCost: UploadAssetKind.image.expectedUploadCostLinden,
            targetFolderId: uploadFolderId(forTypeDefault: 0),
            nextOwnerMask: AssetUploadLogic.fullPermissionsMask,
            urlSession: urlSession
        )
    }

    /// Quote a studio plan's referenced local textures
    /// through this session — supplies the injected
    /// `requestQuote` seam `StudioPlanQuotePolicy` (s1774)
    /// left owed, so the wizard/coordinator no longer
    /// needs a hand-rolled quoter. Sequential referenced
    /// order, missing payloads collected, and a throwing
    /// quote aborting with no partial summary all stay
    /// the policy's rules; an empty referenced set quotes
    /// nothing and needs no session.
    func quoteStudioPlanLocalTextures(
        plan: StudioPlan,
        sessionEntries: [UUID: StudioPlanSessionTextureEntry] = [:],
        urlSession: URLSession? = nil
    ) async throws -> StudioPlanTextureQuoteSummary {
        try await StudioPlanQuotePolicy
            .quoteLocalTextureUploads(
                plan: plan, sessionEntries: sessionEntries
            ) { name, description in
                try await self.requestTextureUploadQuote(
                    name: name, description: description,
                    urlSession: urlSession
                )
            }
    }

    /// Step 2 of uploading a new thumbnail image: uploads validated `.j2c` bytes
    /// to the confirmed one-time uploader URL and returns the created `assetId`.
    func completeThumbnailUpload(
        quote: NewFileAgentInventoryQuote,
        j2cBytes: Data,
        urlSession: URLSession? = nil
    ) async throws -> NewFileAgentInventoryCompletion {
        try await confirmNewFileAgentInventoryUpload(
            quote: quote,
            payload: j2cBytes,
            urlSession: urlSession
        )
    }

    private func performAisHttpRequest(_ request: URLRequest) async throws -> (Data, Int) {
        if let override = aisLinkTransportOverride {
            let (data, response) = try await override.send(request)
            return (data, response.statusCode)
        }
        if let transport = onPerformInventoryLinkRequest {
            let (data, response) = try await transport(request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (data, status)
        }
        let (data, response) = try await capabilityHttpSessionHolder.boundedData(
            for: request,
            maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
        )
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (data, status)
    }

    private func sequentialFallbackCreateLinks(
        folderId: UUID,
        requests: [AisLinkRequest]
    ) async throws -> [UUID?] {
        let folderIdStr = folderId.uuidString.lowercased()
        var results: [UUID?] = []
        results.reserveCapacity(requests.count)
        for req in requests {
            try Task.checkCancellation()
            guard let targetUUID = UUID(uuidString: req.targetId) else {
                results.append(nil)
                continue
            }
            let returnedId = await createInventoryLink(
                folderId: folderId,
                targetId: targetUUID,
                assetType: req.assetType,
                invType: req.invType,
                name: req.name,
                description: req.description
            )
            switch AisBatchCofSyncPolicy.batchSlot(
                returnedId: returnedId.uuidString.lowercased(),
                targetId: req.targetId,
                cofId: folderIdStr
            ) {
            case .created(let linkId):
                results.append(UUID(uuidString: linkId))
            case .needsRefresh, .invalidUuid:
                results.append(nil)
            }
        }
        return results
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

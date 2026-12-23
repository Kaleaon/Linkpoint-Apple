// Linkpoint for iOS — Ephemeral HTTP capability coordinator for
// Server-Side Appearance (SSA) shape asset fetch, two-step wearable
// upload (`UpdateAgentInventory` / `NewFileAgentInventory`), and
// `UpdateAvatarAppearance` bake requests.
//
// Pure-Swift in `LinkpointCore` so capability routing, LLSD XML
// serialization/parsing, no-modify and fetch-failure guards, and
// lifecycle cancellation are unit-tested without an iOS simulator.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Parsed key/value fields from an LLSD XML `<map>` response returned by
/// Second Life capabilities (`UpdateAgentInventory`, `NewFileAgentInventory`,
/// and `UpdateAvatarAppearance`).
struct SsaLlsdMap: Equatable {
    var strings: [String: String] = [:]
    var booleans: [String: Bool] = [:]
    var integers: [String: Int] = [:]

    func string(forKey key: String) -> String? {
        guard let value = strings[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }

    private static let nullUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    func uuid(forKey key: String) -> UUID? {
        guard let raw = string(forKey: key),
              let parsed = UUID(uuidString: raw),
              parsed != Self.nullUuid else {
            return nil
        }
        return parsed
    }

    func bool(forKey key: String) -> Bool? {
        if let value = booleans[key] {
            return value
        }
        if let raw = strings[key]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if raw == "true" || raw == "1" { return true }
            if raw == "false" || raw == "0" { return false }
        }
        if let intVal = integers[key] {
            return intVal != 0
        }
        return nil
    }
}

/// LLSD XML helper for SSA shape upload and appearance bake capabilities.
enum SsaLlsdXmlCodec {
    private static let mapParseOptions = LlsdXmlCodec.MapParseOptions(
        trimValues: true,
        storeEmptyStringForUndef: false,
        preserveNonEmptyOnDuplicateKey: true,
        includeBinaryScalarTag: false
    )

    static func escapeXml(_ raw: String) -> String {
        LlsdXmlCodec.xmlEscape(raw)
    }

    static func updateAgentInventoryStep1(itemId: UUID) -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
            + "<llsd><map>"
            + "<key>item_id</key><uuid>\(itemId.uuidString.lowercased())</uuid>"
            + "</map></llsd>"
    }

    static func newFileAgentInventoryStep1(
        folderId: UUID,
        name: String,
        description: String,
        assetType: String = SsaShapeSaveBakePolicy.newAssetType,
        inventoryType: String = SsaShapeSaveBakePolicy.newInventoryType,
        nextOwnerMask: UInt32 = 0x0008_2000,
        expectedUploadCost: Int = SsaShapeSaveBakePolicy.newExpectedCost
    ) -> String {
        let data = LlsdXmlCodec.encodeNewFileAgentInventoryQuote(
            folderId: folderId,
            name: name,
            description: description,
            assetType: assetType,
            inventoryType: inventoryType,
            expectedUploadCost: expectedUploadCost,
            nextOwnerMask: Int(nextOwnerMask),
            everyoneMask: 0,
            groupMask: 0
        )
        return String(decoding: data, as: UTF8.self)
    }

    static func updateAvatarAppearance(cofVersion: Int) -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
            + "<llsd><map>"
            + "<key>cof_version</key><integer>\(cofVersion)</integer>"
            + "</map></llsd>"
    }

    static func parseMap(from data: Data) -> SsaLlsdMap {
        guard let entries = LlsdXmlCodec.parseTopLevelMap(data, options: mapParseOptions) else {
            return SsaLlsdMap()
        }
        return SsaLlsdMap(strings: entries)
    }

    static var legacyBakeHashVersionPrefix: String {
        LegacyBakeHashScopePolicy.hashVersionPrefix
    }

    static func legacyBakeAffectedChannels(
        for kind: TextureWearableKind
    ) -> [BakedTextureChannel] {
        LegacyBakeHashScopePolicy.affectedChannels(kind: kind)
    }

    static func legacyBakeScopedWireIndices(
        channel: BakedTextureChannel,
        wireIndicesByKind: [TextureWearableKind: [Int]]
    ) -> [Int] {
        LegacyBakeHashScopePolicy.scopedWireIndices(
            channel: channel,
            wireIndicesByKind: wireIndicesByKind
        )
    }

    static func legacyBakeScopedParamBytes(
        channel: BakedTextureChannel,
        visualParams: [UInt8],
        wireIndicesByKind: [TextureWearableKind: [Int]]
    ) -> [UInt8] {
        LegacyBakeHashScopePolicy.scopedParamBytes(
            channel: channel,
            visualParams: visualParams,
            wireIndicesByKind: wireIndicesByKind
        )
    }

    static func legacyBakeCacheHash(
        channel: BakedTextureChannel,
        wearables: [TextureWearableKind: [LegacyBakeWornWearable]],
        visualParams: [UInt8],
        wireIndicesByKind: [TextureWearableKind: [Int]]
    ) -> UUID {
        LegacyBakeHashScopePolicy.computeCacheHash(
            channel: channel,
            wearables: wearables,
            visualParams: visualParams,
            wireIndicesByKind: wireIndicesByKind
        )
    }

    static func legacyBakeAllHashes(
        wearables: [TextureWearableKind: [LegacyBakeWornWearable]],
        visualParams: [UInt8],
        wireIndicesByKind: [TextureWearableKind: [Int]]
    ) -> [(bakeIndex: Int, hash: UUID)] {
        LegacyBakeHashScopePolicy.computeAllHashes(
            wearables: wearables,
            visualParams: visualParams,
            wireIndicesByKind: wireIndicesByKind
        )
    }
}

/// Request context passed to `SsaShapeSyncCoordinator.saveShape(...)`.
struct SsaShapeSaveRequest: Equatable {
    var slot: WearableResolutionPolicy.Slot = .shape
    var editedParams: [Int: Float]
    var editedTextures: [Int: String] = [:]
    var saveAsNew: Bool
    var newShapeName: String?
    var newShapeDescription: String?
    var existingAsset: SsaParsedWearableAsset?
    var canonicalExistingAsset: CanonicalWearable?
    var existingFetchFailed: Bool
    var wornItemId: UUID?
    var wornItemName: String?
    var wornItemKnown: Bool
    var wornItemCanModify: Bool
    var bodyPartsFolderId: UUID?
    var cofVersion: Int
    var ownerId: String
    var creatorId: String
    var rlvaBlocked: Bool
}

/// Result returned from a Save / Save-As operation so `ShapeStudioSheet`
/// can resolve `PendingShapeLeaveAction` and update its saved baseline.
struct SsaShapeSaveOutcome: Equatable {
    var result: ShapeSaveResult
    var state: SsaAppearanceSyncState
    var savedItemId: UUID?
    var savedAssetId: UUID?
    var savedName: String?
    var savedWearable: CanonicalWearable?
}

/// Ephemeral-`URLSession` coordinator for SSA shape fetch, two-step
/// capability upload (`UpdateAgentInventory` / `NewFileAgentInventory`),
/// COF link handoff, and `UpdateAvatarAppearance` rebake.
@MainActor
final class SsaShapeSyncCoordinator {
    private let transport: any CapabilityHTTPTransport
    private let ephemeralTransport: EphemeralCapabilityHTTPTransport?
    private let onStateChanged: ((SsaAppearanceSyncState) -> Void)?

    private(set) var endpointSecurityPolicy: EndpointSecurityPolicy
    private(set) var syncState: SsaAppearanceSyncState = .idle {
        didSet {
            onStateChanged?(syncState)
        }
    }

    private var activeTask: Task<Void, Never>?
    private var generation: Int64 = 0

    init(
        transport: (any CapabilityHTTPTransport)? = nil,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        onStateChanged: ((SsaAppearanceSyncState) -> Void)? = nil
    ) {
        self.endpointSecurityPolicy = endpointSecurityPolicy
        if let transport {
            self.transport = transport
            self.ephemeralTransport = transport as? EphemeralCapabilityHTTPTransport
        } else {
            let ephemeral = EphemeralCapabilityHTTPTransport(policy: endpointSecurityPolicy)
            self.transport = ephemeral
            self.ephemeralTransport = ephemeral
        }
        self.onStateChanged = onStateChanged
    }

    /// Exposes the ephemeral `URLSessionConfiguration` for unit tests.
    var sessionConfiguration: URLSessionConfiguration? {
        ephemeralTransport?.configuration
    }

    /// Exposes the ephemeral `URLSessionDelegate` for unit tests.
    var sessionDelegate: URLSessionDelegate? {
        ephemeralTransport?.sessionDelegate
    }

    /// Updates the active grid `EndpointSecurityPolicy` and invalidates prior
    /// sessions if the policy changed.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        endpointSecurityPolicy = policy
        ephemeralTransport?.updatePolicy(policy)
    }

    /// Invalidates the current session and resets the transport policy on grid
    /// switch or logout so stale `.allowLocal` policies never persist.
    func resetEndpointSecurityPolicy(to policy: EndpointSecurityPolicy = .publicOnly) {
        endpointSecurityPolicy = policy
        ephemeralTransport?.resetAndInvalidate(policy: policy)
    }

    func clearStatus() {
        syncState = syncState.cleared()
    }

    /// Cancels any active upload/bake task and resets state to `.idle`
    /// via `SsaAppearanceSyncState.resetForSessionBoundary()`.
    func cancelForLifecycleBoundary() {
        generation += 1
        activeTask?.cancel()
        activeTask = nil
        syncState = SsaAppearanceSyncState.resetForSessionBoundary()
    }

    // MARK: - ViewerAsset Fetch

    static func buildViewerAssetUrl(
        capUrl: String,
        assetId: UUID,
        isBodyPart: Bool = true
    ) -> URL? {
        let trimmed = capUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let query: String
        if isBodyPart {
            query = BodyShapeEditorPolicy.viewerAssetQuery(
                assetId: assetId.uuidString.lowercased()
            )
        } else {
            let paramName = SsaShapeSaveBakePolicy.viewerAssetParam(isBodyPart: false)
            query = "\(paramName)=\(assetId.uuidString.lowercased())"
        }
        let separator = trimmed.contains("?") ? "&" : "?"
        return URL(string: "\(trimmed)\(separator)\(query)")
    }

    /// Fetches and parses any worn `LLWearable` asset (slots 0–3 via `bodypart_id`,
    /// slots 4–16 via `clothing_id`) using `WearableCodecPolicy.parse(_:)`.
    /// Returns `nil` on any HTTP, transport, or parse error so callers never
    /// fabricate a blank default wearable.
    func fetchWornWearableAsset(
        viewerAssetCapUrl: String?,
        assetId: UUID,
        slot: WearableResolutionPolicy.Slot
    ) async -> CanonicalWearable? {
        guard let viewerAssetCapUrl,
              let url = Self.buildViewerAssetUrl(
                  capUrl: viewerAssetCapUrl,
                  assetId: assetId,
                  isBodyPart: slot.isBodyPart
              ),
              (try? endpointSecurityPolicy.validateUrl(url.absoluteString)) != nil else {
            return nil
        }

        var request = NotecardFetchSession.makeRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = TimeInterval(SsaShapeSaveBakePolicy.fetchTimeoutMs) / 1000.0

        do {
            let (data, response) = try await transport.send(request)
            guard (200 ... 299).contains(response.statusCode) else {
                return nil
            }
            return try? WearableCodecPolicy.parse(data)
        } catch {
            return nil
        }
    }

    /// Fetches and parses the currently worn shape `LLWearable` v22 asset
    /// via `ViewerAsset` (`bodypart_id=<uuid>`). Returns `nil` on any HTTP,
    /// transport, or parse error so callers set `existingFetchFailed = true`.
    func fetchWornShapeAsset(
        viewerAssetCapUrl: String?,
        assetId: UUID
    ) async -> SsaParsedWearableAsset? {
        guard let viewerAssetCapUrl,
              let url = Self.buildViewerAssetUrl(
                  capUrl: viewerAssetCapUrl,
                  assetId: assetId,
                  isBodyPart: true
              ),
              (try? endpointSecurityPolicy.validateUrl(url.absoluteString)) != nil else {
            return nil
        }

        var request = NotecardFetchSession.makeRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = TimeInterval(SsaShapeSaveBakePolicy.fetchTimeoutMs) / 1000.0

        do {
            let (data, response) = try await transport.send(request)
            guard (200 ... 299).contains(response.statusCode),
                  let text = String(data: data, encoding: .utf8) else {
                return nil
            }
            return SsaWearableAssetCodec.parse(text)
        } catch {
            return nil
        }
    }

    /// Builds and serializes a `CanonicalWearable` via `WearableCodecPolicy`
    /// while preserving unedited parameters, permissions, sale info, description,
    /// and textures from the fetched wearable.
    private static func buildCanonicalWearable(
        request: SsaShapeSaveRequest,
        targetName: String,
        targetDescription: String?
    ) -> CanonicalWearable {
        var wearable: CanonicalWearable
        if let canonical = request.canonicalExistingAsset {
            wearable = canonical
        } else if let legacy = request.existingAsset {
            let legacyText = SsaWearableAssetCodec.serializeShape(
                editedParams: [:],
                name: legacy.name,
                existing: legacy,
                ownerId: request.ownerId,
                creatorId: request.creatorId
            )
            wearable = (try? WearableCodecPolicy.parse(legacyText)) ?? CanonicalWearable(typeCode: request.slot.code)
            wearable.typeCode = request.slot.code
        } else {
            wearable = CanonicalWearable(
                version: WearableCodecPolicy.formatVersion,
                name: targetName,
                description: targetDescription ?? "",
                permissions: CanonicalWearablePermissions(
                    creatorId: request.creatorId.lowercased(),
                    ownerId: request.ownerId.lowercased(),
                    lastOwnerId: request.ownerId.lowercased()
                ),
                typeCode: request.slot.code
            )
        }

        wearable.version = WearableCodecPolicy.formatVersion
        wearable.typeCode = request.slot.code
        wearable.name = targetName
        if let targetDescription {
            wearable.description = targetDescription
        }
        for id in request.editedParams.keys.sorted() {
            if let value = request.editedParams[id] {
                wearable = wearable.withParameter(id, value)
            }
        }
        for teIndex in request.editedTextures.keys.sorted() {
            if let uuid = request.editedTextures[teIndex] {
                wearable = wearable.withTexture(teIndex, uuid)
            }
        }
        return wearable
    }

    // MARK: - Save / Save As Shape

    func saveShape(
        request: SsaShapeSaveRequest,
        connected: Bool,
        capabilities: [String: String],
        supportsLiveWearablePackets: Bool,
        onLinkNewShapeToCof: ((UUID, UUID, String, String) async -> Void)? = nil
    ) async -> SsaShapeSaveOutcome {
        // 1. BodyShapeEditorPolicy preflight (RLVa / worn item / modify / folder)
        if request.saveAsNew {
            if let preflightFailure = BodyShapeEditorPolicy.saveAsPreflight(
                rlvaBlocked: request.rlvaBlocked,
                hasBodyPartsFolder: request.bodyPartsFolderId != nil
            ) {
                let message: String
                switch preflightFailure {
                case .blockedByRlva(let reason), .notModifiable(let reason), .error(let reason):
                    message = reason
                case .success:
                    message = ""
                }
                let failedState = SsaAppearanceSyncState.failed(
                    message: message,
                    requiresSaveAsNew: false,
                    retryable: false
                )
                syncState = failedState
                return SsaShapeSaveOutcome(
                    result: preflightFailure,
                    state: failedState,
                    savedItemId: nil,
                    savedAssetId: nil,
                    savedName: nil
                )
            }
        } else if request.rlvaBlocked {
            let reason = BodyShapeEditorPolicy.rlvaReason
            let failedState = SsaAppearanceSyncState.failed(
                message: reason,
                requiresSaveAsNew: false,
                retryable: false
            )
            syncState = failedState
            return SsaShapeSaveOutcome(
                result: .blockedByRlva(reason: reason),
                state: failedState,
                savedItemId: nil,
                savedAssetId: nil,
                savedName: nil
            )
        }

        // 2. SsaShapeSaveBakePolicy routing plan
        let ssaCapUrl = nonEmptyCap(capabilities[SsaShapeSaveBakePolicy.ssaCap])
        let updateCapUrl = nonEmptyCap(capabilities[BodyShapeEditorPolicy.updateAgentInventoryCap])
        let newFileCapUrl = nonEmptyCap(capabilities[SsaShapeSaveBakePolicy.companionCap])

        let plan = SsaShapeSaveBakePolicy.savePlan(
            connected: connected,
            hasSsaCap: ssaCapUrl != nil,
            hasUpdateCap: updateCapUrl != nil,
            hasNewFileCap: newFileCapUrl != nil,
            saveAsNew: request.saveAsNew,
            shapeItemKnown: request.wornItemKnown,
            shapeCanModify: request.wornItemCanModify,
            hasInPlaceItemId: request.wornItemId != nil,
            existingFetchFailed: request.existingFetchFailed
        )

        if let planFailure = SsaShapeSaveBakePolicy.failure(for: plan) {
            syncState = planFailure
            let saveResult: ShapeSaveResult
            switch plan {
            case .refuseNoModify:
                saveResult = .notModifiable(reason: BodyShapeEditorPolicy.notModifiableReason)
            default:
                if case .failed(let message, _, _) = planFailure {
                    saveResult = .error(reason: message)
                } else {
                    saveResult = .error(reason: "Shape save could not proceed.")
                }
            }
            return SsaShapeSaveOutcome(
                result: saveResult,
                state: planFailure,
                savedItemId: nil,
                savedAssetId: nil,
                savedName: nil
            )
        }

        let token = beginOperation()

        switch plan {
        case .legacyAgentSetAppearance:
            let message = "This region does not advertise UpdateAvatarAppearance for Server-Side Appearance."
            let state = SsaAppearanceSyncState.failed(
                message: message,
                requiresSaveAsNew: false,
                retryable: false
            )
            return finishIfCurrent(
                token: token,
                outcome: SsaShapeSaveOutcome(
                    result: .error(reason: message),
                    state: state,
                    savedItemId: nil,
                    savedAssetId: nil,
                    savedName: nil
                )
            )

        case .updateInPlace:
            guard let updateCapUrl, let ssaCapUrl, let itemId = request.wornItemId else {
                let state = SsaAppearanceSyncState.failed(
                    message: "Missing UpdateAgentInventory capability or worn Shape item.",
                    requiresSaveAsNew: false,
                    retryable: true
                )
                return finishIfCurrent(
                    token: token,
                    outcome: SsaShapeSaveOutcome(
                        result: .error(reason: "Missing UpdateAgentInventory capability or worn Shape item."),
                        state: state,
                        savedItemId: nil,
                        savedAssetId: nil,
                        savedName: nil
                    )
                )
            }

            let targetName = SsaShapeSaveBakePolicy.targetName(
                itemName: request.wornItemName,
                wornName: request.wornItemName,
                assetName: request.canonicalExistingAsset?.name ?? request.existingAsset?.name,
                saveAsNew: false,
                newShapeName: nil
            )
            let canonical = Self.buildCanonicalWearable(
                request: request,
                targetName: targetName,
                targetDescription: nil
            )
            let serialized = canonical.serialize()

            syncState = SsaShapeSaveBakePolicy.uploadingState(saveAsNew: false)

            let uploadResult = await performUpdateAgentInventory(
                capUrl: updateCapUrl,
                itemId: itemId,
                wearableText: serialized
            )
            guard isCurrent(token) else {
                return cancelledOutcome()
            }

            let newAssetId: UUID
            switch uploadResult {
            case .success(let assetId):
                newAssetId = assetId
            case .failure(let error):
                let state = SsaAppearanceSyncState.failed(
                    message: error.message,
                    requiresSaveAsNew: false,
                    retryable: error.retryable
                )
                return finishIfCurrent(
                    token: token,
                    outcome: SsaShapeSaveOutcome(
                        result: .error(reason: error.message),
                        state: state,
                        savedItemId: nil,
                        savedAssetId: nil,
                        savedName: nil
                    )
                )
            }

            // Step 3: Request SSA bake
            syncState = .defaultBaking
            let bakeState = await performUpdateAvatarAppearance(
                capUrl: ssaCapUrl,
                cofVersion: request.cofVersion
            )
            guard isCurrent(token) else {
                return cancelledOutcome()
            }

            if case .succeeded = bakeState {
                let finalState = SsaShapeSaveBakePolicy.bakeSucceededState(
                    saveAsNew: false,
                    targetName: targetName
                )
                return finishIfCurrent(
                    token: token,
                    outcome: SsaShapeSaveOutcome(
                        result: .success(assetId: newAssetId.uuidString.lowercased(), usedUdpFallback: false),
                        state: finalState,
                        savedItemId: itemId,
                        savedAssetId: newAssetId,
                        savedName: targetName,
                        savedWearable: canonical
                    )
                )
            } else {
                let finalState = SsaShapeSaveBakePolicy.bakeAfterUploadFailed
                return finishIfCurrent(
                    token: token,
                    outcome: SsaShapeSaveOutcome(
                        result: .error(reason: "Shape uploaded, but the grid bake request failed. Tap Retry to rebake."),
                        state: finalState,
                        savedItemId: itemId,
                        savedAssetId: newAssetId,
                        savedName: targetName,
                        savedWearable: canonical
                    )
                )
            }

        case .createWearAndLinkCof:
            guard let newFileCapUrl, let ssaCapUrl else {
                let state = SsaAppearanceSyncState.failed(
                    message: "This region does not advertise NewFileAgentInventory to save a new Shape.",
                    requiresSaveAsNew: false,
                    retryable: true
                )
                return finishIfCurrent(
                    token: token,
                    outcome: SsaShapeSaveOutcome(
                        result: .error(reason: "This region does not advertise NewFileAgentInventory to save a new Shape."),
                        state: state,
                        savedItemId: nil,
                        savedAssetId: nil,
                        savedName: nil
                    )
                )
            }
            guard let folderId = request.bodyPartsFolderId else {
                let state = SsaAppearanceSyncState.failed(
                    message: BodyShapeEditorPolicy.noBodyPartsFolderReason,
                    requiresSaveAsNew: false,
                    retryable: false
                )
                return finishIfCurrent(
                    token: token,
                    outcome: SsaShapeSaveOutcome(
                        result: .error(reason: BodyShapeEditorPolicy.noBodyPartsFolderReason),
                        state: state,
                        savedItemId: nil,
                        savedAssetId: nil,
                        savedName: nil
                    )
                )
            }

            let targetName = SsaShapeSaveBakePolicy.targetName(
                itemName: request.wornItemName,
                wornName: request.wornItemName,
                assetName: request.canonicalExistingAsset?.name ?? request.existingAsset?.name,
                saveAsNew: true,
                newShapeName: request.newShapeName
            )
            let rawDesc = request.newShapeDescription ?? SsaShapeSaveBakePolicy.newDescription
            let targetDescription = BodyShapeEditorPolicy.sanitizeSaveAsDescription(rawDesc)
            let effectiveDesc = targetDescription.isEmpty
                ? SsaShapeSaveBakePolicy.newDescription
                : targetDescription

            let canonical = Self.buildCanonicalWearable(
                request: request,
                targetName: targetName,
                targetDescription: effectiveDesc
            )
            let serialized = canonical.serialize()
            let assetTypeString = SsaShapeSaveBakePolicy.newAssetType(forSlotCode: request.slot.code)

            syncState = SsaShapeSaveBakePolicy.uploadingState(saveAsNew: true)

            let uploadResult = await performNewFileAgentInventory(
                capUrl: newFileCapUrl,
                folderId: folderId,
                name: targetName,
                description: effectiveDesc,
                assetType: assetTypeString,
                wearableText: serialized
            )
            guard isCurrent(token) else {
                return cancelledOutcome()
            }

            let created: (itemId: UUID, assetId: UUID)
            switch uploadResult {
            case .success(let pair):
                created = pair
            case .failure(let error):
                let state = SsaAppearanceSyncState.failed(
                    message: error.message,
                    requiresSaveAsNew: false,
                    retryable: error.retryable
                )
                return finishIfCurrent(
                    token: token,
                    outcome: SsaShapeSaveOutcome(
                        result: .error(reason: error.message),
                        state: state,
                        savedItemId: nil,
                        savedAssetId: nil,
                        savedName: nil
                    )
                )
            }

            // Link into Current Outfit Folder via WearablesController
            await onLinkNewShapeToCof?(created.itemId, created.assetId, targetName, effectiveDesc)
            guard isCurrent(token) else {
                return cancelledOutcome()
            }

            // Request SSA bake
            syncState = .defaultBaking
            let bakeState = await performUpdateAvatarAppearance(
                capUrl: ssaCapUrl,
                cofVersion: request.cofVersion + 1
            )
            guard isCurrent(token) else {
                return cancelledOutcome()
            }

            if case .succeeded = bakeState {
                let finalState = SsaShapeSaveBakePolicy.bakeSucceededState(
                    saveAsNew: true,
                    targetName: targetName
                )
                return finishIfCurrent(
                    token: token,
                    outcome: SsaShapeSaveOutcome(
                        result: .success(assetId: created.assetId.uuidString.lowercased(), usedUdpFallback: false),
                        state: finalState,
                        savedItemId: created.itemId,
                        savedAssetId: created.assetId,
                        savedName: targetName,
                        savedWearable: canonical
                    )
                )
            } else {
                let finalState = SsaShapeSaveBakePolicy.bakeAfterUploadFailed
                return finishIfCurrent(
                    token: token,
                    outcome: SsaShapeSaveOutcome(
                        result: .error(reason: "Shape uploaded, but the grid bake request failed. Tap Retry to rebake."),
                        state: finalState,
                        savedItemId: created.itemId,
                        savedAssetId: created.assetId,
                        savedName: targetName,
                        savedWearable: canonical
                    )
                )
            }

        case .disconnected, .refuseNoModify, .refuseUnknownModify, .refuseExistingFetchFailed, .missingCap:
            let state = SsaShapeSaveBakePolicy.failure(for: plan)
                ?? .failed(message: "Shape save failed.", requiresSaveAsNew: false, retryable: true)
            return finishIfCurrent(
                token: token,
                outcome: SsaShapeSaveOutcome(
                    result: .error(reason: "Shape save failed."),
                    state: state,
                    savedItemId: nil,
                    savedAssetId: nil,
                    savedName: nil
                )
            )
        }
    }

    // MARK: - Manual Rebake

    @discardableResult
    func requestManualRebake(
        connected: Bool,
        capabilities: [String: String],
        cofVersion: Int
    ) async -> SsaAppearanceSyncState {
        guard SsaShapeSaveBakePolicy.rebakeEnabled(state: syncState) else {
            return syncState
        }
        guard connected else {
            let state = SsaAppearanceSyncState.failed(
                message: "Not connected to a grid.",
                requiresSaveAsNew: false,
                retryable: true
            )
            syncState = state
            return state
        }
        guard let ssaCapUrl = nonEmptyCap(capabilities[SsaShapeSaveBakePolicy.ssaCap]) else {
            let state = SsaAppearanceSyncState.failed(
                message: "This region does not advertise UpdateAvatarAppearance for rebake.",
                requiresSaveAsNew: false,
                retryable: false
            )
            syncState = state
            return state
        }

        let token = beginOperation()
        syncState = .defaultBaking

        let resultState = await performUpdateAvatarAppearance(
            capUrl: ssaCapUrl,
            cofVersion: cofVersion
        )
        guard isCurrent(token) else {
            return syncState
        }
        syncState = resultState
        return resultState
    }

    // MARK: - Two-Step Capability HTTP Calls

    private struct UploadFailure: Error {
        let message: String
        let retryable: Bool
    }

    private func validateCapabilityURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              InventoryUploadLlsdCodec.isAllowedUploadURL(
                  url,
                  endpointPolicy: endpointSecurityPolicy,
                  allowInsecureLocalHttp: endpointSecurityPolicy.allowsLocal
              ) else {
            return nil
        }
        return url
    }

    private func validateUploaderURL(_ raw: String, capabilityURL: URL) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed) else {
            return nil
        }
        let allowLocalHttp = endpointSecurityPolicy.allowsLocal
            && InventoryUploadLlsdCodec.allowsLocalHttpFallback(forCapabilityURL: capabilityURL)
        guard InventoryUploadLlsdCodec.isAllowedUploadURL(
            url,
            endpointPolicy: endpointSecurityPolicy,
            allowInsecureLocalHttp: allowLocalHttp
        ) else {
            return nil
        }
        return url
    }

    private func performUpdateAgentInventory(
        capUrl: String,
        itemId: UUID,
        wearableText: String
    ) async -> Result<UUID, UploadFailure> {
        guard let step1Url = validateCapabilityURL(capUrl),
              let step1Body = SsaLlsdXmlCodec.updateAgentInventoryStep1(itemId: itemId).data(using: .utf8),
              let wearableData = wearableText.data(using: .utf8) else {
            return .failure(UploadFailure(
                message: "UpdateAgentInventory capability URL is invalid or blocked by security policy.",
                retryable: false
            ))
        }

        var step1Req = NotecardFetchSession.makeRequest(url: step1Url)
        step1Req.httpMethod = "POST"
        step1Req.timeoutInterval = TimeInterval(SsaShapeSaveBakePolicy.updateStep1TimeoutMs) / 1000.0
        step1Req.setValue("application/llsd+xml", forHTTPHeaderField: "Content-Type")
        step1Req.httpBody = step1Body

        let uploaderUrlString: String
        do {
            let (data, response) = try await transport.send(step1Req)
            guard (200 ... 299).contains(response.statusCode) else {
                return .failure(UploadFailure(
                    message: "Shape upload authorization failed (HTTP \(response.statusCode)).",
                    retryable: Self.isRetryableStatus(response.statusCode)
                ))
            }
            let parsed = SsaLlsdXmlCodec.parseMap(from: data)
            guard let uploader = parsed.string(forKey: "uploader") else {
                let err = parsed.string(forKey: "error") ?? parsed.string(forKey: "message")
                    ?? "Shape upload response did not include an uploader URL."
                return .failure(UploadFailure(message: err, retryable: false))
            }
            uploaderUrlString = uploader
        } catch let error as EndpointBlockedError {
            return .failure(UploadFailure(
                message: error.message,
                retryable: false
            ))
        } catch {
            return .failure(UploadFailure(
                message: "Shape upload request failed: \(error.localizedDescription)",
                retryable: true
            ))
        }

        guard let step2Url = validateUploaderURL(uploaderUrlString, capabilityURL: step1Url) else {
            return .failure(UploadFailure(
                message: "Uploader URL returned by UpdateAgentInventory is invalid or blocked by security policy.",
                retryable: false
            ))
        }

        var step2Req = NotecardFetchSession.makeRequest(url: step2Url)
        step2Req.httpMethod = "POST"
        step2Req.timeoutInterval = TimeInterval(SsaShapeSaveBakePolicy.updateStep2TimeoutMs) / 1000.0
        step2Req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        step2Req.httpBody = wearableData

        do {
            let (data, response) = try await transport.send(step2Req)
            guard (200 ... 299).contains(response.statusCode) else {
                return .failure(UploadFailure(
                    message: "Shape asset upload failed (HTTP \(response.statusCode)).",
                    retryable: Self.isRetryableStatus(response.statusCode)
                ))
            }
            let parsed = SsaLlsdXmlCodec.parseMap(from: data)
            // Never fabricate a UUID if `new_asset` is missing (BodyShapeEditorPolicy contract).
            guard let newAsset = parsed.uuid(forKey: "new_asset") else {
                let err = parsed.string(forKey: "error") ?? parsed.string(forKey: "message")
                    ?? "Shape upload completed without a valid new_asset ID."
                return .failure(UploadFailure(message: err, retryable: false))
            }
            return .success(newAsset)
        } catch let error as EndpointBlockedError {
            return .failure(UploadFailure(
                message: error.message,
                retryable: false
            ))
        } catch {
            return .failure(UploadFailure(
                message: "Shape asset upload failed: \(error.localizedDescription)",
                retryable: true
            ))
        }
    }

    private func performNewFileAgentInventory(
        capUrl: String,
        folderId: UUID,
        name: String,
        description: String,
        assetType: String = SsaShapeSaveBakePolicy.newAssetType,
        wearableText: String
    ) async -> Result<(itemId: UUID, assetId: UUID), UploadFailure> {
        guard let step1Url = validateCapabilityURL(capUrl),
              let step1Body = SsaLlsdXmlCodec.newFileAgentInventoryStep1(
                  folderId: folderId,
                  name: name,
                  description: description,
                  assetType: assetType
              ).data(using: .utf8),
              let wearableData = wearableText.data(using: .utf8) else {
            return .failure(UploadFailure(
                message: "NewFileAgentInventory capability URL is invalid or blocked by security policy.",
                retryable: false
            ))
        }

        var step1Req = NotecardFetchSession.makeRequest(url: step1Url)
        step1Req.httpMethod = "POST"
        step1Req.timeoutInterval = TimeInterval(SsaShapeSaveBakePolicy.updateStep1TimeoutMs) / 1000.0
        step1Req.setValue("application/llsd+xml", forHTTPHeaderField: "Content-Type")
        step1Req.httpBody = step1Body

        let uploaderUrlString: String
        do {
            let (data, response) = try await transport.send(step1Req)
            guard (200 ... 299).contains(response.statusCode) else {
                return .failure(UploadFailure(
                    message: "New shape upload authorization failed (HTTP \(response.statusCode)).",
                    retryable: Self.isRetryableStatus(response.statusCode)
                ))
            }
            let parsed = SsaLlsdXmlCodec.parseMap(from: data)
            guard let uploader = parsed.string(forKey: "uploader") else {
                let err = parsed.string(forKey: "error") ?? parsed.string(forKey: "message")
                    ?? "NewFileAgentInventory response did not include an uploader URL."
                return .failure(UploadFailure(message: err, retryable: false))
            }
            uploaderUrlString = uploader
        } catch let error as EndpointBlockedError {
            return .failure(UploadFailure(
                message: error.message,
                retryable: false
            ))
        } catch {
            return .failure(UploadFailure(
                message: "New shape upload request failed: \(error.localizedDescription)",
                retryable: true
            ))
        }

        guard let step2Url = validateUploaderURL(uploaderUrlString, capabilityURL: step1Url) else {
            return .failure(UploadFailure(
                message: "Uploader URL returned by NewFileAgentInventory is invalid or blocked by security policy.",
                retryable: false
            ))
        }

        var step2Req = NotecardFetchSession.makeRequest(url: step2Url)
        step2Req.httpMethod = "POST"
        step2Req.timeoutInterval = TimeInterval(SsaShapeSaveBakePolicy.updateStep2TimeoutMs) / 1000.0
        step2Req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        step2Req.httpBody = wearableData

        do {
            let (data, response) = try await transport.send(step2Req)
            guard (200 ... 299).contains(response.statusCode) else {
                return .failure(UploadFailure(
                    message: "New shape asset upload failed (HTTP \(response.statusCode)).",
                    retryable: Self.isRetryableStatus(response.statusCode)
                ))
            }
            let parsed = SsaLlsdXmlCodec.parseMap(from: data)
            guard let newAsset = parsed.uuid(forKey: "new_asset"),
                  let newItem = parsed.uuid(forKey: "new_inventory_item") else {
                let err = parsed.string(forKey: "error") ?? parsed.string(forKey: "message")
                    ?? "New shape upload did not return new_inventory_item and new_asset."
                return .failure(UploadFailure(message: err, retryable: false))
            }
            return .success((itemId: newItem, assetId: newAsset))
        } catch let error as EndpointBlockedError {
            return .failure(UploadFailure(
                message: error.message,
                retryable: false
            ))
        } catch {
            return .failure(UploadFailure(
                message: "New shape asset upload failed: \(error.localizedDescription)",
                retryable: true
            ))
        }
    }

    private func performUpdateAvatarAppearance(
        capUrl: String,
        cofVersion: Int
    ) async -> SsaAppearanceSyncState {
        guard let url = validateCapabilityURL(capUrl),
              let body = SsaLlsdXmlCodec.updateAvatarAppearance(cofVersion: cofVersion).data(using: .utf8) else {
            return .failed(
                message: "UpdateAvatarAppearance capability URL is invalid or blocked by security policy.",
                requiresSaveAsNew: false,
                retryable: false
            )
        }

        var request = NotecardFetchSession.makeRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = TimeInterval(SsaShapeSaveBakePolicy.updateStep1TimeoutMs) / 1000.0
        request.setValue("application/llsd+xml", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        do {
            let (data, response) = try await transport.send(request)
            let parsed = SsaLlsdXmlCodec.parseMap(from: data)
            let successFlag = parsed.bool(forKey: "success")
            let errorText = parsed.string(forKey: "error") ?? parsed.string(forKey: "message") ?? ""
            let lowerError = errorText.lowercased()
            let versionMismatch = lowerError.contains("version") && lowerError.contains("mismatch")
                || lowerError.contains("expected_cof_version")
            return SsaShapeSaveBakePolicy.bakeHttpState(
                status: response.statusCode,
                versionMismatch: versionMismatch,
                successFlag: successFlag,
                errorText: errorText
            )
        } catch let error as EndpointBlockedError {
            return .failed(
                message: error.message,
                requiresSaveAsNew: false,
                retryable: false
            )
        } catch {
            return .failed(
                message: "Grid bake request failed: \(error.localizedDescription)",
                requiresSaveAsNew: false,
                retryable: true
            )
        }
    }

    // MARK: - Helpers

    private func nonEmptyCap(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func beginOperation() -> Int64 {
        generation += 1
        return generation
    }

    private func isCurrent(_ token: Int64) -> Bool {
        token == generation && !Task.isCancelled
    }

    private func finishIfCurrent(
        token: Int64,
        outcome: SsaShapeSaveOutcome
    ) -> SsaShapeSaveOutcome {
        guard isCurrent(token) else {
            return cancelledOutcome()
        }
        syncState = outcome.state
        return outcome
    }

    private func cancelledOutcome() -> SsaShapeSaveOutcome {
        SsaShapeSaveOutcome(
            result: .error(reason: "Shape save cancelled."),
            state: syncState,
            savedItemId: nil,
            savedAssetId: nil,
            savedName: nil
        )
    }

    private static func isRetryableStatus(_ status: Int) -> Bool {
        status == 408 || status == 429 || (500 ... 599).contains(status)
    }
}

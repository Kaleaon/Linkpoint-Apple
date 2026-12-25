// Linkpoint for iOS — local asset upload studio, pure model + logic (mirror cycle 120).
//
// The Swift mirror of Android trunk commit 6bb511b5 (`AssetUploadLogic.kt`,
// "feat: add asset upload workflow and render settings"), upload half only.
// The render-settings half of that commit was mirrored in cycle 116; the
// avatar-system hunks that rode in the same commit (AvatarAppearance /
// AvatarRig / SceneStore baked-appearance work) are a separate chunk and
// are NOT in this file — they are queued as a later avatar-system cycle.
//
// SCOPE: kinds, conversion stages, pre-flight inspection, SL permission
// bitmasks, kind detection, and upload-readiness gating — pure functions,
// no session, no UI. The live upload leg (NewFileAgentInventory capability
// POST) lives in SessionBridge ("Asset upload (mirror cycle 120)") and is
// fail-closed until the base verbs land (base follow-up F120-B1: base has
// no uploadNewFileAgentInventory / uploadTexture / uploadMeshModel /
// uploadSoundAsset / uploadAnimationAsset / uploadMaterialAsset /
// uploadNotecardAsset / uploadScriptAsset yet).
//
// iOS parameters: file picking is PHPickerViewController for images
// (zero-permission, the iOS analogue of Android's Photo Picker) and
// UIDocumentPickerViewController otherwise; .glb save uses a
// UIDocumentPickerViewController in export mode. See AssetUploadViews.swift.
//
// Test vectors: the trunk's AssetUploadLogicTest goldens are transliterated
// in vectors.py R37 (minimal Collada crate, detectKind cases, WAV 1 s
// mono 44100 Hz, BVH 2 joints / 60 frames, full-perms mask 581632).

import Foundation
#if canImport(CoreGraphics)
    import CoreGraphics
#endif
#if canImport(ImageIO)
    import ImageIO
#endif
#if canImport(linkpoint_base)
    import linkpoint_base
#endif
#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// Upload fee policy for an asset category.
enum UploadFeePolicy: Equatable, Sendable {
    case fixed(Int)
    case quotedByServer
}

/// Auxiliary mesh file slots selectable in the 3D Mesh upload pipeline.
enum MeshLodTier: String, CaseIterable, Identifiable, Sendable {
    case medium
    case low
    case lowest
    case physics

    var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .medium: return "Medium LOD"
        case .low: return "Low LOD"
        case .lowest: return "Lowest LOD"
        case .physics: return "Physics Shape"
        }
    }
}

/// Physics collision shape generation mode for 3D mesh uploads.
enum MeshPhysicsMode: String, CaseIterable, Identifiable, Sendable {
    case none
    case boundingBoxHull
    case fromHighLod
    case customFile

    var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .none: return "None"
        case .boundingBoxHull: return "Bounding Box Hull"
        case .fromHighLod: return "Use High LOD"
        case .customFile: return "Custom Physics File"
        }
    }
}

/// Parsed auxiliary mesh file attached to a Medium/Low/Lowest LOD or Physics slot.
struct MeshTierSource {
    let fileName: String
    let parsedModel: ParsedModel
}

/// Multi-file LOD, physics shape, and rigging options for a 3D mesh upload.
struct MeshUploadConfiguration {
    var mediumLod: MeshTierSource?
    var lowLod: MeshTierSource?
    var lowestLod: MeshTierSource?
    var physicsMode: MeshPhysicsMode
    var customPhysics: MeshTierSource?
    var includeSkinWeights: Bool

    init(
        mediumLod: MeshTierSource? = nil,
        lowLod: MeshTierSource? = nil,
        lowestLod: MeshTierSource? = nil,
        physicsMode: MeshPhysicsMode = .none,
        customPhysics: MeshTierSource? = nil,
        includeSkinWeights: Bool = false
    ) {
        self.mediumLod = mediumLod
        self.lowLod = lowLod
        self.lowestLod = lowestLod
        self.physicsMode = physicsMode
        self.customPhysics = customPhysics
        self.includeSkinWeights = includeSkinWeights
    }

    func tierSource(for tier: MeshLodTier) -> MeshTierSource? {
        switch tier {
        case .medium: return mediumLod
        case .low: return lowLod
        case .lowest: return lowestLod
        case .physics: return customPhysics
        }
    }
}

/// Categories supported by the Local Asset Upload Studio (trunk `UploadAssetKind`).
enum UploadAssetKind: String, CaseIterable, Identifiable {
    case mesh = "MESH"
    case image = "IMAGE"
    case animation = "ANIMATION"
    case sound = "SOUND"
    case material = "MATERIAL"
    case text = "TEXT"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .mesh: return "3D Mesh"
        case .image: return "Image"
        case .animation: return "Animation"
        case .sound: return "Sound"
        case .material: return "Material"
        case .text: return "Notecard / LSL"
        }
    }

    var title: String {
        switch self {
        case .mesh: return "3D Mesh (.dae → glTF 2.0 / .glb)"
        case .image: return "Texture / Image"
        case .animation: return "Avatar Animation"
        case .sound: return "Audio Clip"
        case .material: return "PBR Material (glTF)"
        case .text: return "Notecard or LSL Script"
        }
    }

    var extensionsLabel: String {
        switch self {
        case .mesh: return ".dae, .glb, .gltf"
        case .image: return ".png, .jpg, .webp, .tga, .j2k"
        case .animation: return ".anim, .bvh"
        case .sound: return ".wav, .ogg"
        case .material: return ".gltf, .json"
        case .text: return ".txt, .lsl"
        }
    }

    /// iOS wording: the Android Photo Picker hint is re-expressed for PHPicker.
    var hint: String {
        switch self {
        case .mesh:
            return "Collada (.dae) models are automatically converted to spec-compliant glTF 2.0 (.glb) and validated before uploading to the grid."
        case .image:
            return "Select via the zero-permission photo picker or the document picker. Power-of-two dimensions (e.g. 512×512, 1024×1024) work best in-world."
        case .animation:
            return "Second Life binary .anim or Biovision Hierarchy (.bvh) motion capture files for avatar playback."
        case .sound:
            return "Uncompressed 16-bit PCM .wav or .ogg clips (44.1 kHz, up to 30 seconds on Second Life / OpenSim)."
        case .material:
            return "glTF 2.0 PBR Metallic-Roughness material JSON asset (AT_MATERIAL = 57) for prims and meshes."
        case .text:
            return "Plain UTF-8 text uploaded as a Notecard (.txt) or Linden Scripting Language source (.lsl)."
        }
    }

    var uploadFeePolicy: UploadFeePolicy {
        switch self {
        case .mesh: return .quotedByServer
        case .image, .animation, .sound: return .fixed(10)
        case .material, .text: return .fixed(0)
        }
    }

    var requiresServerFeeQuote: Bool {
        uploadFeePolicy == .quotedByServer
    }

    var expectedUploadCostLinden: Int {
        switch uploadFeePolicy {
        case .fixed(let cost): return cost
        case .quotedByServer: return 0
        }
    }

    /// Default inventory folder type (FT_* / `typeDefault`) for this kind.
    var defaultFolderType: Int {
        switch self {
        case .mesh: return 49
        case .image: return 0
        case .animation: return 20
        case .sound: return 1
        case .material: return 57
        case .text: return 7
        }
    }

    var defaultFolderLabel: String {
        switch self {
        case .mesh: return "Objects / Meshes"
        case .image: return "Textures"
        case .animation: return "Animations"
        case .sound: return "Sounds"
        case .material: return "Materials"
        case .text: return "Notecards / Scripts"
        }
    }
}

/// Explicit stages of the Collada (.dae) -> glTF 2.0 -> Grid Upload pipeline.
enum MeshConversionStage: String, CaseIterable {
    case noFile = "NO_FILE"
    case colladaLoadedPendingConversion = "COLLADA_LOADED_PENDING_CONVERSION"
    case convertingColladaToGltf = "CONVERTING_COLLADA_TO_GLTF"
    case gltfReady = "GLTF_READY"
    case directGltfReady = "DIRECT_GLTF_READY"
    case conversionFailed = "CONVERSION_FAILED"

    var badgeLabel: String {
        switch self {
        case .noFile: return "Idle"
        case .colladaLoadedPendingConversion: return "Needs glTF Convert"
        case .convertingColladaToGltf: return "Converting…"
        case .gltfReady: return "glTF 2.0 Ready"
        case .directGltfReady: return "glTF Ready"
        case .conversionFailed: return "Error"
        }
    }
}

/// A glTF 2.0 PBR material parsed from JSON in pure Swift
/// (see `AssetUploadLogic.inspectMaterial` for why the trunk's
/// base `GltfMaterial.parseGltf` is not called here).
/// Defaults follow the glTF 2.0 spec: baseColor white,
/// metallic 0, roughness 1, emissive black, alphaMode OPAQUE,
/// alphaCutoff 0.5.
struct ParsedGltfMaterial {
    let name: String?
    let baseColorFactor: [Float]
    let metallicFactor: Float
    let roughnessFactor: Float
    let emissiveFactor: [Float]
    let alphaMode: String
    let alphaCutoff: Float

    init?(json root: [String: Any]) {
        guard let materials = root["materials"] as? [[String: Any]],
              let first = materials.first else { return nil }
        self.name = first["name"] as? String
        let pbr = first["pbrMetallicRoughness"] as? [String: Any] ?? [:]
        self.baseColorFactor = ParsedGltfMaterial.floatArray(pbr["baseColorFactor"], count: 4, fallback: [1, 1, 1, 1])
        self.metallicFactor = ParsedGltfMaterial.floatValue(pbr["metallicFactor"], fallback: 0)
        self.roughnessFactor = ParsedGltfMaterial.floatValue(pbr["roughnessFactor"], fallback: 1)
        self.emissiveFactor = ParsedGltfMaterial.floatArray(first["emissiveFactor"], count: 3, fallback: [0, 0, 0])
        self.alphaMode = (first["alphaMode"] as? String) ?? "OPAQUE"
        self.alphaCutoff = ParsedGltfMaterial.floatValue(first["alphaCutoff"], fallback: 0.5)
    }

    private static func floatValue(_ value: Any?, fallback: Float) -> Float {
        if let n = value as? NSNumber { return n.floatValue }
        return fallback
    }

    private static func floatArray(_ value: Any?, count: Int, fallback: [Float]) -> [Float] {
        guard let arr = value as? [Any], arr.count >= count else { return fallback }
        return (0 ..< count).map { i in floatValue(arr[i], fallback: fallback[i]) }
    }
}

/// Format-specific pre-flight inspection metadata displayed before the grid upload.
enum AssetInspection {
    struct Mesh {
        let isColladaSource: Bool
        let conversionResult: ColladaConversionResult?
        let parsedModel: ParsedModel
        let glbBytes: Data?
        let llMeshBytes: Data
        let diagnostics: MeshAssetDiagnosticReport
        let configuration: MeshUploadConfiguration
        let blockSizes: MeshEncodedBlockSizes

        init(
            isColladaSource: Bool,
            conversionResult: ColladaConversionResult?,
            parsedModel: ParsedModel,
            glbBytes: Data?,
            llMeshBytes: Data,
            diagnostics: MeshAssetDiagnosticReport,
            configuration: MeshUploadConfiguration? = nil,
            blockSizes: MeshEncodedBlockSizes? = nil
        ) {
            self.isColladaSource = isColladaSource
            self.conversionResult = conversionResult
            self.parsedModel = parsedModel
            self.glbBytes = glbBytes
            self.llMeshBytes = llMeshBytes
            self.diagnostics = diagnostics
            self.configuration = configuration ?? MeshUploadConfiguration(
                includeSkinWeights: parsedModel.hasRigging
            )
            self.blockSizes = blockSizes ?? MeshEncodedBlockSizes(
                highLod: llMeshBytes.count,
                mediumLod: nil,
                lowLod: nil,
                lowestLod: nil,
                physicsShape: nil,
                physicsConvex: nil,
                skin: nil,
                totalBytes: llMeshBytes.count
            )
        }
    }

    struct Image {
        let formatLabel: String
        let widthPx: Int
        let heightPx: Int
        let byteSize: Int
        let isPowerOfTwo: Bool
    }

    struct Animation {
        let formatLabel: String
        let jointCount: Int?
        let frameCount: Int?
        let durationSec: Float?
        let priority: Int?
        let warning: String?
        let byteSize: Int
    }

    struct Sound {
        let formatLabel: String
        let channels: Int?
        let sampleRateHz: Int?
        let bitsPerSample: Int?
        let durationSec: Float?
        let warning: String?
        let byteSize: Int
    }

    struct Material {
        let parsed: ParsedGltfMaterial
        let byteSize: Int
    }

    struct Text {
        let isLslScript: Bool
        let lineCount: Int
        let charCount: Int
        let previewSnippet: String
        let byteSize: Int
    }

    case mesh(Mesh)
    case image(Image)
    case animation(Animation)
    case sound(Sound)
    case material(Material)
    case text(Text)
}

/// Status of one queued file inside the multi-file upload studio.
enum UploadQueueItemStatus: Equatable, Sendable {
    case inspecting
    case ready
    case invalid(String)
    case quoting
    case quoted(Int)
    case uploading
    case completed(UUID)
    case failed(String)
    case cancelled

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    var isBlockingValidationError: Bool {
        if case .invalid = self { return true }
        return false
    }

    var badgeLabel: String {
        switch self {
        case .inspecting: return "Inspecting…"
        case .ready: return "Ready"
        case .invalid: return "Invalid"
        case .quoting: return "Quoting…"
        case let .quoted(price): return price > 0 ? "Quoted L$\(price)" : "Quoted Free"
        case .uploading: return "Uploading…"
        case .completed: return "Uploaded"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }
}

/// One queued file in `AssetUploadView`'s multi-file upload queue.
struct UploadQueueItem: Identifiable {
    let id: UUID
    var fileName: String
    var rawBytes: Data
    var kind: UploadAssetKind
    var displayName: String
    var inspection: AssetInspection?
    var meshStage: MeshConversionStage
    var parseError: String?
    var status: UploadQueueItemStatus
    var quote: NewFileAgentInventoryQuote?
    var receiptAssetId: UUID?
    var convertedFromCollada: Bool

    init(
        id: UUID = UUID(),
        fileName: String,
        rawBytes: Data,
        kind: UploadAssetKind,
        displayName: String? = nil,
        inspection: AssetInspection? = nil,
        meshStage: MeshConversionStage = .noFile,
        parseError: String? = nil,
        status: UploadQueueItemStatus = .inspecting,
        quote: NewFileAgentInventoryQuote? = nil,
        receiptAssetId: UUID? = nil,
        convertedFromCollada: Bool = false
    ) {
        self.id = id
        self.fileName = fileName
        self.rawBytes = rawBytes
        self.kind = kind
        let baseName = fileName.split(separator: ".").dropLast().joined(separator: ".")
        let defaultName = baseName.isEmpty ? fileName : baseName
        self.displayName = String((displayName ?? defaultName).prefix(63))
        self.inspection = inspection
        self.meshStage = meshStage
        self.parseError = parseError
        self.status = status
        self.quote = quote
        self.receiptAssetId = receiptAssetId
        self.convertedFromCollada = convertedFromCollada
    }

    var unsupportedFormatMessage: String? {
        AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: kind,
            fileName: fileName,
            bytes: rawBytes,
            inspection: inspection
        )
    }

    var blockingValidationMessage: String? {
        if let parseError, !parseError.isEmpty {
            return parseError
        }
        if let unsupportedFormatMessage, !unsupportedFormatMessage.isEmpty {
            return unsupportedFormatMessage
        }
        if kind == .mesh, meshStage == .colladaLoadedPendingConversion {
            return "Convert .dae to glTF 2.0 before uploading."
        }
        return nil
    }

    var isReadyForUpload: Bool {
        AssetUploadLogic.isReadyForGridUpload(
            kind: kind,
            meshStage: meshStage,
            inspection: inspection,
            rawBytes: rawBytes,
            parseError: parseError,
            fileName: fileName
        )
    }
}

/// A receipt for one completed grid upload, kept in the studio.
struct UploadedAssetReceipt: Identifiable, Equatable {
    let kind: UploadAssetKind
    let name: String
    let assetId: UUID
    let convertedFromCollada: Bool
    var id: UUID { assetId }
}

/// Lifecycle state of a single item in the bulk upload queue.
enum AssetUploadQueueItemStatus: Equatable, Sendable {
    case ready
    case quoting
    case quoted(uploadPrice: Int)
    case uploading
    case succeeded(assetId: UUID)
    case failed(String)

    var label: String {
        switch self {
        case .ready: return "Ready"
        case .quoting: return "Quoting…"
        case let .quoted(price): return price > 0 ? "Quoted L$\(price)" : "Quoted Free"
        case .uploading: return "Uploading…"
        case .succeeded: return "Uploaded"
        case .failed: return "Failed"
        }
    }

    var isTerminalSuccess: Bool {
        if case .succeeded = self { return true }
        return false
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    var failureMessage: String? {
        if case let .failed(message) = self { return message }
        return nil
    }
}

/// One queued asset inside the Local Asset Upload Studio bulk queue.
struct AssetUploadQueueItem: Identifiable {
    let id: UUID
    let fileName: String
    let rawBytes: Data
    var kind: UploadAssetKind
    var assetName: String
    var assetDescription: String
    var inspection: AssetInspection?
    var meshStage: MeshConversionStage
    var animationOptions: BvhAnimationOptions?
    var validationError: String?
    var status: AssetUploadQueueItemStatus
    var meshQuote: NewFileAgentInventoryQuote?

    init(
        id: UUID = UUID(),
        fileName: String,
        rawBytes: Data,
        kind: UploadAssetKind,
        assetName: String? = nil,
        assetDescription: String = "Uploaded from Linkpoint",
        inspection: AssetInspection? = nil,
        meshStage: MeshConversionStage = .noFile,
        animationOptions: BvhAnimationOptions? = nil,
        validationError: String? = nil,
        status: AssetUploadQueueItemStatus = .ready,
        meshQuote: NewFileAgentInventoryQuote? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.rawBytes = rawBytes
        self.kind = kind
        let defaultStem = AssetUploadQueueItem.defaultAssetName(from: fileName)
        self.assetName = AssetUploadQueueItem.clampName(assetName ?? defaultStem)
        self.assetDescription = AssetUploadQueueItem.clampDescription(assetDescription)
        self.inspection = inspection
        self.meshStage = meshStage
        self.animationOptions = animationOptions
        self.validationError = validationError
        self.status = status
        self.meshQuote = meshQuote
    }

    static func defaultAssetName(from fileName: String) -> String {
        let components = fileName.split(separator: ".")
        let stem = components.count > 1 ? components.dropLast().joined(separator: ".") : fileName
        return clampName(stem)
    }

    static func clampName(_ value: String) -> String {
        String(value.prefix(AssetUploadPayloadPreparer.maxNameLength))
    }

    static func clampDescription(_ value: String) -> String {
        String(value.prefix(AssetUploadPayloadPreparer.maxDescriptionLength))
    }

    var displayName: String {
        let trimmed = assetName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fileName : trimmed
    }

    var isBvhAnimation: Bool {
        kind == .animation && AssetUploadLogic.isBvhAnimation(
            bytes: rawBytes,
            fileName: fileName,
            inspection: inspection
        )
    }

    var unsupportedFormatMessage: String? {
        AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: kind,
            fileName: fileName,
            bytes: rawBytes,
            inspection: inspection
        )
    }

    var effectiveValidationError: String? {
        if let validationError, !validationError.isEmpty {
            return validationError
        }
        return unsupportedFormatMessage
    }

    var isReadyForGridUpload: Bool {
        AssetUploadLogic.isReadyForGridUpload(
            kind: kind,
            meshStage: meshStage,
            inspection: inspection,
            rawBytes: rawBytes,
            parseError: validationError,
            fileName: fileName
        )
    }

    /// Eligible to participate in a Step 1 batch quote run.
    var isEligibleForBatchUpload: Bool {
        guard !status.isTerminalSuccess else { return false }
        return isReadyForGridUpload
    }

    var estimatedUploadCostLinden: Int {
        if kind.requiresServerFeeQuote {
            return meshQuote?.uploadPrice ?? quotedUploadPrice ?? 0
        }
        return kind.expectedUploadCostLinden
    }

    var requiresServerFeeQuote: Bool {
        kind.requiresServerFeeQuote
    }

    var hasValidServerFeeQuote: Bool {
        meshQuote != nil && quotedUploadPrice != nil
    }

    /// True when this item is ready to proceed to upload confirmation.
    /// Mesh items require a fresh server-negotiated fee quote first.
    var canConfirmUpload: Bool {
        guard isReadyForGridUpload else { return false }
        if kind.requiresServerFeeQuote {
            return hasValidServerFeeQuote
        }
        return true
    }

    var quotedUploadPrice: Int? {
        if case let .quoted(price) = status { return price }
        return meshQuote?.uploadPrice
    }

    var convertedFromCollada: Bool {
        guard kind == .mesh, case let .mesh(mesh) = inspection else { return false }
        return mesh.isColladaSource
    }
}

/// Aggregate Step 1 quote summary and L$ balance check for a bulk upload batch.
struct AssetUploadBatchQuoteSummary: Equatable, Sendable {
    let quotedItemCount: Int
    let failedQuoteCount: Int
    let totalQuotedPrice: Int
    let totalExpectedPrice: Int
    let lindenBalance: Int?

    var balanceShortfall: Int? {
        guard let lindenBalance, totalQuotedPrice > lindenBalance else { return nil }
        return totalQuotedPrice - lindenBalance
    }

    var canProceedWithBalance: Bool {
        balanceShortfall == nil
    }

    var requiresConfirmation: Bool {
        AssetUploadLogic.requiresFeeConfirmation(
            quotedPrice: totalQuotedPrice,
            expectedPrice: totalExpectedPrice
        )
    }

    var confirmationTitle: String {
        let noun = quotedItemCount == 1 ? "Asset" : "\(quotedItemCount) Assets"
        if totalQuotedPrice > 0 {
            return "Confirm Upload of \(noun) (L$\(totalQuotedPrice))"
        }
        return "Confirm Upload of \(noun)"
    }

    var confirmationButtonLabel: String {
        if totalQuotedPrice > 0 {
            return "Upload for L$\(totalQuotedPrice)"
        }
        return "Confirm Upload"
    }

    var shortfallMessage: String? {
        guard let shortfall = balanceShortfall, let balance = lindenBalance else { return nil }
        return "Insufficient L$ balance: batch total is L$\(totalQuotedPrice), your balance is L$\(balance) (short by L$\(shortfall)). Remove items or add L$ before confirming."
    }

    func confirmationMessage(singleAssetName: String? = nil) -> String {
        if quotedItemCount == 1, let singleAssetName {
            return AssetUploadLogic.feeConfirmationMessage(
                assetName: singleAssetName,
                quotedPrice: totalQuotedPrice,
                expectedPrice: totalExpectedPrice
            )
        }
        let feeText = totalQuotedPrice > 0 ? "L$\(totalQuotedPrice)" : "L$0 (Free)"
        let itemLabel = quotedItemCount == 1 ? "1 asset" : "\(quotedItemCount) assets"
        var message: String
        if totalQuotedPrice != totalExpectedPrice {
            let expectedText = totalExpectedPrice > 0 ? "L$\(totalExpectedPrice)" : "L$0 (Free)"
            message = "The region quoted \(feeText) to upload \(itemLabel) (estimated \(expectedText)). Confirm to charge \(feeText) and complete the upload."
        } else {
            message = "The region quoted \(feeText) to upload \(itemLabel). Confirm to charge \(feeText) and complete the upload."
        }
        if failedQuoteCount > 0 {
            let skipped = failedQuoteCount == 1 ? "1 item failed quoting and was excluded." : "\(failedQuoteCount) items failed quoting and were excluded."
            message += " \(skipped)"
        }
        return message
    }
}

/// Pure-Swift queue state and reducer backing multi-file and single-file uploads.
struct AssetUploadQueueState {
    private(set) var items: [AssetUploadQueueItem] = []
    var selectedItemId: UUID?

    init(items: [AssetUploadQueueItem] = [], selectedItemId: UUID? = nil) {
        self.items = items
        self.selectedItemId = selectedItemId ?? items.first?.id
    }

    var isEmpty: Bool { items.isEmpty }
    var count: Int { items.count }

    var selectedItem: AssetUploadQueueItem? {
        if let selectedItemId, let found = items.first(where: { $0.id == selectedItemId }) {
            return found
        }
        return items.first
    }

    var readyItems: [AssetUploadQueueItem] {
        items.filter(\.isEligibleForBatchUpload)
    }

    var failedItems: [AssetUploadQueueItem] {
        items.filter { $0.status.isFailed }
    }

    var succeededItems: [AssetUploadQueueItem] {
        items.filter { $0.status.isTerminalSuccess }
    }

    var invalidItems: [AssetUploadQueueItem] {
        items.filter { !$0.status.isTerminalSuccess && !$0.isReadyForGridUpload }
    }

    var estimatedTotalCostLinden: Int {
        readyItems.reduce(0) { $0 + $1.estimatedUploadCostLinden }
    }

    var hasReadyItems: Bool { !readyItems.isEmpty }
    var hasFailedItems: Bool { !failedItems.isEmpty }
    var hasSucceededItems: Bool { !succeededItems.isEmpty }

    /// Ready `.mesh` items that do not yet have a valid server fee quote.
    var meshItemsNeedingQuote: [AssetUploadQueueItem] {
        readyItems.filter { $0.kind.requiresServerFeeQuote && !$0.hasValidServerFeeQuote }
    }

    /// True when the primary upload button can be enabled: at least one ready
    /// item exists and every ready `.mesh` item has a valid server fee quote.
    var canSubmitPrimaryUpload: Bool {
        hasReadyItems && meshItemsNeedingQuote.isEmpty
    }

    func item(for id: UUID) -> AssetUploadQueueItem? {
        items.first(where: { $0.id == id })
    }

    /// Enqueues one or more picked files, auto-detecting `UploadAssetKind`,
    /// running synchronous local inspections (animation, sound, material, text),
    /// and returning the IDs of newly queued items.
    @discardableResult
    mutating func enqueue(
        files: [(data: Data, fileName: String)],
        fallbackKind: UploadAssetKind,
        defaultDescription: String = "Uploaded from Linkpoint",
        replaceExisting: Bool = false
    ) -> [UUID] {
        if replaceExisting {
            items.removeAll()
            selectedItemId = nil
        }
        var insertedIds: [UUID] = []
        insertedIds.reserveCapacity(files.count)
        for (data, fileName) in files {
            let detected = AssetUploadLogic.detectKind(
                fileName: fileName,
                bytes: data,
                fallback: fallbackKind
            )
            let initial = AssetUploadLogic.initialLoadState(
                for: detected,
                fileName: fileName,
                bytes: data
            )
            var inspection = initial.inspection
            let meshStage = initial.meshStage
            var validationError: String?
            var animationOptions: BvhAnimationOptions?

            if data.isEmpty {
                validationError = AssetUploadError.emptyPayload.localizedDescription
            } else {
                switch detected {
                case .animation:
                    let animInspection = AssetUploadLogic.inspectAnimation(bytes: data, fileName: fileName)
                    inspection = .animation(animInspection)
                    if AssetUploadLogic.isBvhAnimation(bytes: data, fileName: fileName, inspection: inspection) {
                        animationOptions = BvhAnimationOptions()
                    }
                    if let formatIssue = AssetUploadLogic.unsupportedRawEncodingMessage(
                        kind: .animation,
                        fileName: fileName,
                        bytes: data,
                        inspection: inspection
                    ) {
                        validationError = formatIssue
                    } else if let warning = animInspection.warning {
                        validationError = warning
                    }
                case .sound:
                    let soundInspection = AssetUploadLogic.inspectSound(bytes: data, fileName: fileName)
                    inspection = .sound(soundInspection)
                    if let formatIssue = AssetUploadLogic.unsupportedRawEncodingMessage(
                        kind: .sound,
                        fileName: fileName,
                        bytes: data,
                        inspection: inspection
                    ) {
                        validationError = formatIssue
                    }
                case .material:
                    do {
                        inspection = .material(try AssetUploadLogic.inspectMaterial(bytes: data))
                    } catch {
                        validationError = error.localizedDescription
                    }
                case .text:
                    inspection = .text(AssetUploadLogic.inspectText(bytes: data, fileName: fileName))
                case .mesh, .image:
                    break
                }
            }

            let item = AssetUploadQueueItem(
                fileName: fileName,
                rawBytes: data,
                kind: detected,
                assetDescription: defaultDescription,
                inspection: inspection,
                meshStage: meshStage,
                animationOptions: animationOptions,
                validationError: validationError,
                status: .ready
            )
            items.append(item)
            insertedIds.append(item.id)
        }
        if let firstNew = insertedIds.first, selectedItemId == nil || replaceExisting {
            selectedItemId = firstNew
        }
        return insertedIds
    }

    mutating func select(id: UUID) {
        if items.contains(where: { $0.id == id }) {
            selectedItemId = id
        }
    }

    mutating func remove(id: UUID) {
        items.removeAll { $0.id == id }
        if selectedItemId == id {
            selectedItemId = items.first?.id
        }
    }

    mutating func clearCompleted() {
        items.removeAll { $0.status.isTerminalSuccess }
        if let selectedItemId, !items.contains(where: { $0.id == selectedItemId }) {
            self.selectedItemId = items.first?.id
        }
    }

    mutating func clearAll() {
        items.removeAll()
        selectedItemId = nil
    }

    mutating func updateName(id: UUID, name: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].assetName = AssetUploadQueueItem.clampName(name)
        resetQuoteStatusIfNeeded(at: idx)
    }

    mutating func updateDescription(id: UUID, description: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].assetDescription = AssetUploadQueueItem.clampDescription(description)
        resetQuoteStatusIfNeeded(at: idx)
    }

    mutating func updateAnimationOptions(id: UUID, options: BvhAnimationOptions) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].animationOptions = options
        resetQuoteStatusIfNeeded(at: idx)
    }

    mutating func updateInspection(
        id: UUID,
        inspection: AssetInspection?,
        meshStage: MeshConversionStage? = nil,
        validationError: String? = nil
    ) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].inspection = inspection
        if let meshStage {
            items[idx].meshStage = meshStage
        }
        items[idx].validationError = validationError
        resetQuoteStatusIfNeeded(at: idx)
    }

    mutating func updateMeshStage(id: UUID, stage: MeshConversionStage, validationError: String? = nil) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].meshStage = stage
        items[idx].validationError = validationError
        resetQuoteStatusIfNeeded(at: idx)
    }

    /// Re-encodes a queued `.mesh` item with updated LOD, physics, or skin
    /// configuration and invalidates any previously negotiated server fee quote.
    mutating func updateMeshConfiguration(
        id: UUID,
        configuration: MeshUploadConfiguration
    ) throws {
        guard let idx = items.firstIndex(where: { $0.id == id }),
              case let .mesh(existing) = items[idx].inspection else { return }
        let rebuilt = try AssetUploadLogic.rebuildMeshInspection(
            existing,
            configuration: configuration
        )
        items[idx].inspection = .mesh(rebuilt)
        items[idx].validationError = nil
        resetQuoteStatusIfNeeded(at: idx)
    }

    mutating func markQuoting(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].meshQuote = nil
        items[idx].status = .quoting
    }

    mutating func markQuoted(
        id: UUID,
        uploadPrice: Int,
        quote: NewFileAgentInventoryQuote? = nil
    ) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].meshQuote = quote
        items[idx].status = .quoted(uploadPrice: uploadPrice)
    }

    mutating func markUploading(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].status = .uploading
    }

    mutating func markSucceeded(id: UUID, assetId: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].status = .succeeded(assetId: assetId)
    }

    mutating func markFailed(id: UUID, error: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].meshQuote = nil
        items[idx].status = .failed(error)
    }

    /// Resets any quoted items back to `.ready` (for example after user cancels
    /// confirmation or edits shared permissions/folder).
    mutating func invalidateQuotes() {
        for idx in items.indices {
            items[idx].meshQuote = nil
            if case .quoted = items[idx].status {
                items[idx].status = .ready
            }
        }
    }

    /// Resets all failed items back to `.ready` so they can be retried without re-picking.
    @discardableResult
    mutating func resetFailedForRetry() -> [UUID] {
        var resetIds: [UUID] = []
        for idx in items.indices where items[idx].status.isFailed {
            items[idx].status = .ready
            resetIds.append(items[idx].id)
        }
        return resetIds
    }

    mutating func resetItemForRetry(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }),
              items[idx].status.isFailed else { return }
        items[idx].status = .ready
    }

    static func summarizeBatchQuotes(
        quotedItems: [(quotedPrice: Int, expectedPrice: Int)],
        failedQuoteCount: Int = 0,
        lindenBalance: Int?
    ) -> AssetUploadBatchQuoteSummary {
        let totalQuoted = quotedItems.reduce(0) { $0 + $1.quotedPrice }
        let totalExpected = quotedItems.reduce(0) { $0 + $1.expectedPrice }
        return AssetUploadBatchQuoteSummary(
            quotedItemCount: quotedItems.count,
            failedQuoteCount: failedQuoteCount,
            totalQuotedPrice: totalQuoted,
            totalExpectedPrice: totalExpected,
            lindenBalance: lindenBalance
        )
    }

    private mutating func resetQuoteStatusIfNeeded(at idx: Int) {
        items[idx].meshQuote = nil
        if case .quoted = items[idx].status {
            items[idx].status = .ready
        }
    }
}

/// Step 1 quote returned by `NewFileAgentInventory` (`L$0` charged until Step 2).
struct NewFileAgentInventoryQuote: Equatable, Sendable {
    let uploaderURL: URL
    let uploadPrice: Int
    let targetFolderId: UUID
    let assetType: String
    let inventoryType: String
    let expectedUploadCost: Int
    let landImpactWeights: MeshLandImpactWeights?

    init(
        uploaderURL: URL,
        uploadPrice: Int,
        targetFolderId: UUID,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        landImpactWeights: MeshLandImpactWeights? = nil
    ) {
        self.uploaderURL = uploaderURL
        self.uploadPrice = uploadPrice
        self.targetFolderId = targetFolderId
        self.assetType = assetType
        self.inventoryType = inventoryType
        self.expectedUploadCost = expectedUploadCost
        self.landImpactWeights = landImpactWeights
    }
}

/// Step 2 completion returned by the one-time `NewFileAgentInventory` uploader URL.
struct NewFileAgentInventoryCompletion: Equatable {
    let assetId: UUID
    let inventoryItemId: UUID?
}

/// Wire-level Second Life `NewFileAgentInventory` metadata for an upload kind.
struct AssetUploadWireDescriptor: Equatable {
    let assetType: String
    let inventoryType: String
    let expectedUploadCost: Int
    let defaultFolderType: Int
}

/// Pure, testable rules for local asset type detection, Collada -> glTF 2.0
/// preparation, pre-flight header inspection, SL permission bitmasks, and
/// upload readiness gating (trunk `AssetUploadLogic`).
enum AssetUploadLogic {
    static let permTransfer: Int = 0x00002000
    static let permModify: Int = 0x00004000
    static let permCopy: Int = 0x00008000
    static let permMove: Int = 0x00080000
    /// Full permissions (MOVE | MODIFY | COPY | TRANSFER) = 581632.
    static let fullPermissionsMask: Int = permMove | permModify | permCopy | permTransfer

    /// Maximum raw picked-file bytes for on-device
    /// ingestion of `kind` on `tier` (Android
    /// `maxIngestionBytes(kind, deviceTier)`, 3fd3e5a3;
    /// session 1909). Default tier is standard, matching
    /// Android's default overload.
    static func maxIngestionBytes(
        kind: UploadAssetKind,
        tier: DeviceTier = .standard
    ) -> Int64 {
        DeviceTierUploadCaps.forTier(tier).maxBytes(for: kind)
    }

    /// Highest single-asset ingestion ceiling across
    /// kinds for `tier` (Android `maxAnyIngestionBytes`).
    static func maxAnyIngestionBytes(
        tier: DeviceTier = .standard
    ) -> Int64 {
        DeviceTierUploadCaps.forTier(tier).maxAnyBytes
    }

    /// Compute standard Second Life `next_owner_mask` from Modify / Copy / Transfer toggles.
    static func nextOwnerPermissionsMask(modify: Bool, copy: Bool, transfer: Bool) -> Int {
        // SL enforces at least Copy OR Transfer on next-owner permissions;
        // fall back to Transfer if both are off.
        let effectiveTransfer = (!copy && !transfer) ? true : transfer
        var mask = permMove
        if modify { mask |= permModify }
        if copy { mask |= permCopy }
        if effectiveTransfer { mask |= permTransfer }
        return mask
    }

    /// True when the file is a Collada `.dae` source (by extension or XML `<COLLADA` tag).
    static func isColladaSource(fileName: String, bytes: Data) -> Bool {
        if fileName.lowercased().hasSuffix(".dae") { return true }
        guard bytes.count >= 16 else { return false }
        let head = String(decoding: bytes.prefix(512), as: UTF8.self)
        return head.range(of: "<COLLADA", options: .caseInsensitive) != nil
    }

    /// Auto-detect the best `UploadAssetKind` from file name and leading magic bytes.
    static func detectKind(fileName: String, bytes: Data, fallback: UploadAssetKind) -> UploadAssetKind {
        let lower = fileName.lowercased()
        if isColladaSource(fileName: fileName, bytes: bytes) { return .mesh }
        if lower.hasSuffix(".glb") { return .mesh }
        if bytes.count >= 4 && bytes[0] == 0x67 && bytes[1] == 0x6C && bytes[2] == 0x54 && bytes[3] == 0x46 {
            return .mesh
        }
        if lower.hasSuffix(".gltf") {
            let head = String(decoding: bytes.prefix(4096), as: UTF8.self)
            return head.contains("\"meshes\"") ? .mesh : .material
        }
        if lower.hasSuffix(".json") {
            let head = String(decoding: bytes.prefix(2048), as: UTF8.self)
            if head.contains("pbrMetallicRoughness") || head.contains("\"materials\"") { return .material }
        }
        if lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")
            || lower.hasSuffix(".webp") || lower.hasSuffix(".tga") || lower.hasSuffix(".j2k")
            || lower.hasSuffix(".jp2") || lower.hasSuffix(".bmp") {
            return .image
        }
        if lower.hasSuffix(".anim") || lower.hasSuffix(".bvh") { return .animation }
        if lower.hasSuffix(".wav") || lower.hasSuffix(".ogg") { return .sound }
        if lower.hasSuffix(".lsl") || lower.hasSuffix(".txt") { return .text }

        // Magic-byte fallback.
        if bytes.count >= 4 {
            if bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 { return .image } // PNG
            if bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF { return .image } // JPEG
            let fourCC = String(decoding: bytes.prefix(4), as: UTF8.self)
            if fourCC == "RIFF" || fourCC == "OggS" { return .sound }
        }
        if bytes.count >= 9 {
            let head = String(decoding: bytes.prefix(64), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if head.hasPrefix("HIERARCHY") { return .animation }
        }
        return fallback
    }

    private struct CachedColladaMetadata: Codable {
        let modelName: String
        let sourceUpAxis: String
        let unitMeterScale: Float
        let authoringTool: String
        let convertedToYUp: Bool
        let appliedUnitScale: Bool
        let materials: [ColladaMaterialInfo]
    }

    private static func extractPrettyGltfJson(fromGlb bytes: Data) -> String? {
        guard bytes.count >= 20, readUInt32LE(bytes, at: 0) == 0x46546C67 else { return nil }
        var pos = 12
        while pos + 8 <= bytes.count {
            let chunkLen = Int(readUInt32LE(bytes, at: pos))
            let chunkType = readUInt32LE(bytes, at: pos + 4)
            guard chunkLen >= 0, chunkLen <= bytes.count - (pos + 8) else { return nil }
            if chunkType == 0x4E4F534A {
                let chunkData = bytes.subdata(in: (pos + 8) ..< (pos + 8 + chunkLen))
                guard let obj = try? JSONSerialization.jsonObject(with: chunkData),
                      let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
                      let text = String(data: pretty, encoding: .utf8) else {
                    return nil
                }
                return text
            }
            pos += 8 + chunkLen
        }
        return nil
    }

    /// Execute the full Collada (`.dae`) -> glTF 2.0 (`.glb`) -> `LLMesh` preparation
    /// pipeline. Round-trips the generated `.glb` through `MeshUploadEncoder.parseGlb`
    /// before encoding `LLMesh` so the converted glTF 2.0 payload is guaranteed
    /// structurally valid prior to grid upload.
    static func convertColladaToGltfAndPrepareMesh(
        daeBytes: Data,
        fileName: String,
        options: ColladaToGltfOptions = ColladaToGltfOptions(),
        gltfCache: DiskByteCache? = nil
    ) throws -> AssetInspection.Mesh {
        guard !daeBytes.isEmpty else { throw AssetUploadError.emptyPayload }

        let cacheKey: String?
        let metaKey: String?
        if let cache = gltfCache {
            let key = "gltf_conv_" + BackgroundAssetCacheEngine.contentHashKey(daeBytes, salt: options.description)
            let mKey = "\(key)_meta"
            cacheKey = key
            metaKey = mKey

            if let cachedGlb = cache.get(key: key),
               let cachedMetaData = cache.get(key: mKey),
               let meta = try? JSONDecoder().decode(CachedColladaMetadata.self, from: cachedMetaData) {
                let started = Date()
                if let verifiedModel = try? MeshUploadEncoder.parseGlb(cachedGlb, fileName: "\(meta.modelName).glb"),
                   let gltfJson = extractPrettyGltfJson(fromGlb: cachedGlb),
                   let encoded = try? MeshUploadEncoder.encodeToLlMeshWithBlockSizes(
                       verifiedModel,
                       skin: verifiedModel.skin
                   ) {
                    let diagFaces = verifiedModel.submeshes.enumerated().map { idx, sm in
                        MeshFace(faceIndex: idx, positions: sm.positions, normals: sm.normals, uvs: sm.uvs, indices: sm.indices)
                    }
                    let diagnostics = MeshAssetDiagnostics.analyzeAsset(
                        assetId: "local:\(fileName)",
                        name: meta.modelName,
                        sourceKind: .llmesh,
                        lod: "HIGH",
                        faces: diagFaces,
                        skin: verifiedModel.skin
                    )
                    let elapsedMs = max(0, Int64(Date().timeIntervalSince(started) * 1000))
                    let conversionResult = ColladaConversionResult(
                        modelName: meta.modelName,
                        sourceUpAxis: meta.sourceUpAxis,
                        unitMeterScale: meta.unitMeterScale,
                        authoringTool: meta.authoringTool,
                        convertedToYUp: meta.convertedToYUp,
                        appliedUnitScale: meta.appliedUnitScale,
                        materials: meta.materials,
                        gltfJson: gltfJson,
                        glbBytes: cachedGlb,
                        parsedModel: verifiedModel,
                        diagnostics: diagnostics,
                        conversionMs: elapsedMs
                    )
                    return AssetInspection.Mesh(
                        isColladaSource: true,
                        conversionResult: conversionResult,
                        parsedModel: verifiedModel,
                        glbBytes: cachedGlb,
                        llMeshBytes: encoded.data,
                        diagnostics: diagnostics,
                        configuration: MeshUploadConfiguration(includeSkinWeights: verifiedModel.hasRigging),
                        blockSizes: encoded.blockSizes
                    )
                }
            }
        } else {
            cacheKey = nil
            metaKey = nil
        }

        let converted = try ColladaToGltfConverter.convert(daeBytes, fileName: fileName, options: options)
        let glbBytes = converted.glbBytes
        if let cache = gltfCache, let key = cacheKey, let mKey = metaKey {
            cache.put(key: key, data: glbBytes)
            let meta = CachedColladaMetadata(
                modelName: converted.modelName,
                sourceUpAxis: converted.sourceUpAxis,
                unitMeterScale: converted.unitMeterScale,
                authoringTool: converted.authoringTool,
                convertedToYUp: converted.convertedToYUp,
                appliedUnitScale: converted.appliedUnitScale,
                materials: converted.materials
            )
            if let metaData = try? JSONEncoder().encode(meta) {
                cache.put(key: mKey, data: metaData)
            }
        }
        let verifiedModel = try MeshUploadEncoder.parseGlb(glbBytes, fileName: "\(converted.modelName).glb")
        let encoded = try MeshUploadEncoder.encodeToLlMeshWithBlockSizes(
            verifiedModel,
            skin: verifiedModel.skin
        )
        return AssetInspection.Mesh(
            isColladaSource: true,
            conversionResult: converted,
            parsedModel: verifiedModel,
            glbBytes: glbBytes,
            llMeshBytes: encoded.data,
            diagnostics: converted.diagnostics,
            configuration: MeshUploadConfiguration(includeSkinWeights: verifiedModel.hasRigging),
            blockSizes: encoded.blockSizes
        )
    }

    /// Prepare a direct `.glb` or embedded `.gltf` 3D mesh for grid upload + diagnostics.
    static func prepareDirectGltfMesh(bytes: Data, fileName: String) throws -> AssetInspection.Mesh {
        let parsed = try MeshUploadEncoder.parseModel(bytes, fileName: fileName)
        let encoded = try MeshUploadEncoder.encodeToLlMeshWithBlockSizes(
            parsed,
            skin: parsed.skin
        )
        let diagFaces = parsed.submeshes.enumerated().map { idx, sm in
            MeshFace(faceIndex: idx, positions: sm.positions, normals: sm.normals, uvs: sm.uvs, indices: sm.indices)
        }
        let diagnostics = MeshAssetDiagnostics.analyzeAsset(
            assetId: "local:\(fileName)",
            name: parsed.name,
            sourceKind: .llmesh,
            lod: "HIGH",
            faces: diagFaces,
            skin: parsed.skin
        )
        let isGlb = bytes.count >= 4 && bytes[0] == 0x67 && bytes[1] == 0x6C && bytes[2] == 0x54 && bytes[3] == 0x46
        return AssetInspection.Mesh(
            isColladaSource: false,
            conversionResult: nil,
            parsedModel: parsed,
            glbBytes: isGlb ? bytes : nil,
            llMeshBytes: encoded.data,
            diagnostics: diagnostics,
            configuration: MeshUploadConfiguration(includeSkinWeights: parsed.hasRigging),
            blockSizes: encoded.blockSizes
        )
    }

    /// Parses and validates an auxiliary mesh file (`.dae`, `.glb`, `.gltf`) for a
    /// Medium/Low/Lowest LOD or custom Physics Shape slot, failing closed on invalid geometry.
    static func parseAuxiliaryMeshTier(bytes: Data, fileName: String) throws -> MeshTierSource {
        guard !bytes.isEmpty else { throw AssetUploadError.emptyPayload }
        let parsed = try MeshUploadEncoder.parseModel(bytes, fileName: fileName, includeSkin: false)
        for (index, submesh) in parsed.submeshes.enumerated() {
            let vertexCount = submesh.positions.count / 3
            guard vertexCount > 0, vertexCount <= 65535 else {
                throw AssetUploadError.malformedMesh(
                    "Auxiliary mesh '\(fileName)' submesh \(index) has \(vertexCount) vertices (limit 65,535)."
                )
            }
        }
        return MeshTierSource(fileName: fileName, parsedModel: parsed)
    }

    /// Re-encodes an inspected 3D mesh with the supplied LOD, physics, and rigging
    /// configuration, failing closed if any LOD, physics, or skin buffer is malformed.
    static func rebuildMeshInspection(
        _ mesh: AssetInspection.Mesh,
        configuration: MeshUploadConfiguration
    ) throws -> AssetInspection.Mesh {
        let physicsShape: ParsedModel?
        let physicsConvex: MeshPhysicsConvexHull?
        switch configuration.physicsMode {
        case .none:
            physicsShape = nil
            physicsConvex = nil
        case .boundingBoxHull:
            physicsShape = nil
            physicsConvex = try MeshUploadEncoder.generateBoundingBoxConvexHull(from: mesh.parsedModel)
        case .fromHighLod:
            physicsShape = mesh.parsedModel
            physicsConvex = nil
        case .customFile:
            physicsShape = configuration.customPhysics?.parsedModel
            physicsConvex = nil
        }

        let activeSkin: MeshSkin? = configuration.includeSkinWeights ? mesh.parsedModel.skin : nil
        let encoded = try MeshUploadEncoder.encodeToLlMeshWithBlockSizes(
            mesh.parsedModel,
            mediumLod: configuration.mediumLod?.parsedModel,
            lowLod: configuration.lowLod?.parsedModel,
            lowestLod: configuration.lowestLod?.parsedModel,
            physicsShape: physicsShape,
            physicsConvex: physicsConvex,
            skin: activeSkin
        )
        let diagFaces = mesh.parsedModel.submeshes.enumerated().map { idx, sm in
            MeshFace(faceIndex: idx, positions: sm.positions, normals: sm.normals, uvs: sm.uvs, indices: sm.indices)
        }
        let diagnostics = MeshAssetDiagnostics.analyzeAsset(
            assetId: mesh.diagnostics.assetId,
            name: mesh.parsedModel.name,
            sourceKind: .llmesh,
            lod: "HIGH",
            faces: diagFaces,
            skin: activeSkin
        )
        return AssetInspection.Mesh(
            isColladaSource: mesh.isColladaSource,
            conversionResult: mesh.conversionResult,
            parsedModel: mesh.parsedModel,
            glbBytes: mesh.glbBytes,
            llMeshBytes: encoded.data,
            diagnostics: diagnostics,
            configuration: configuration,
            blockSizes: encoded.blockSizes
        )
    }

    /// Builds the `asset_resources` LLSD metadata for Step 1 of `NewFileAgentInventory`
    /// from an inspected 3D mesh.
    static func buildMeshAssetResourcesQuote(
        for mesh: AssetInspection.Mesh,
        name: String
    ) -> MeshAssetResourcesQuote {
        var minX = Float.greatestFiniteMagnitude
        var minY = Float.greatestFiniteMagnitude
        var minZ = Float.greatestFiniteMagnitude
        var maxX = -Float.greatestFiniteMagnitude
        var maxY = -Float.greatestFiniteMagnitude
        var maxZ = -Float.greatestFiniteMagnitude
        var hasVerts = false
        for submesh in mesh.parsedModel.submeshes {
            let count = submesh.positions.count / 3
            for idx in 0 ..< count {
                let x = submesh.positions[idx * 3]
                let y = submesh.positions[idx * 3 + 1]
                let z = submesh.positions[idx * 3 + 2]
                if x.isFinite, y.isFinite, z.isFinite {
                    hasVerts = true
                    if x < minX { minX = x }
                    if y < minY { minY = y }
                    if z < minZ { minZ = z }
                    if x > maxX { maxX = x }
                    if y > maxY { maxY = y }
                    if z > maxZ { maxZ = z }
                }
            }
        }
        let scaleX = hasVerts ? max(Double(maxX - minX), 0.01) : 1.0
        let scaleY = hasVerts ? max(Double(maxY - minY), 0.01) : 1.0
        let scaleZ = hasVerts ? max(Double(maxZ - minZ), 0.01) : 1.0
        return MeshAssetResourcesQuote(
            meshName: name.isEmpty ? mesh.parsedModel.name : name,
            scaleX: scaleX,
            scaleY: scaleY,
            scaleZ: scaleZ,
            highLodBytes: mesh.blockSizes.highLod,
            mediumLodBytes: mesh.blockSizes.mediumLod ?? 0,
            lowLodBytes: mesh.blockSizes.lowLod ?? 0,
            lowestLodBytes: mesh.blockSizes.lowestLod ?? 0,
            physicsShapeBytes: mesh.blockSizes.physicsShape ?? 0,
            physicsConvexBytes: mesh.blockSizes.physicsConvex ?? 0,
            skinBytes: mesh.blockSizes.skin ?? 0,
            submeshCount: mesh.parsedModel.submeshes.count,
            hasSkin: (mesh.blockSizes.skin ?? 0) > 0,
            meshPayloadBytes: mesh.llMeshBytes
        )
    }

    /// Inspect image format and dimensions.
    static func inspectImage(bytes: Data, fileName: String, widthPx: Int, heightPx: Int) -> AssetInspection.Image {
        let lower = fileName.lowercased()
        let format: String
        if bytes.count >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50 {
            format = "PNG"
        } else if bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 {
            format = "JPEG"
        } else if bytes.count >= 12 && String(decoding: bytes.prefix(4), as: UTF8.self) == "RIFF"
            && String(decoding: bytes.subdata(in: 8 ..< 12), as: UTF8.self) == "WEBP" {
            format = "WebP"
        } else if bytes.count >= 4 && bytes[0] == 0xFF && bytes[1] == 0x4F {
            format = "JPEG 2000"
        } else if lower.hasSuffix(".tga") {
            format = "TGA"
        } else if lower.hasSuffix(".j2k") || lower.hasSuffix(".jp2") {
            format = "JPEG 2000"
        } else {
            format = fileName.split(separator: ".").last.map(String.init)?.uppercased() ?? "IMAGE"
        }
        let isPot = widthPx > 0 && heightPx > 0 && isPowerOfTwo(widthPx) && isPowerOfTwo(heightPx)
        return AssetInspection.Image(
            formatLabel: format, widthPx: widthPx, heightPx: heightPx,
            byteSize: bytes.count, isPowerOfTwo: isPot
        )
    }

    /// Inspect `.wav` PCM or `.ogg` audio headers.
    static func inspectSound(bytes: Data, fileName: String) -> AssetInspection.Sound {
        if bytes.count >= 4 && String(decoding: bytes.prefix(4), as: UTF8.self) == "OggS" {
            return AssetInspection.Sound(
                formatLabel: "Ogg Vorbis (.ogg)", channels: nil, sampleRateHz: nil,
                bitsPerSample: nil, durationSec: nil, warning: nil, byteSize: bytes.count
            )
        }
        if bytes.count >= 44
            && String(decoding: bytes.prefix(4), as: UTF8.self) == "RIFF"
            && String(decoding: bytes.subdata(in: 8 ..< 12), as: UTF8.self) == "WAVE" {
            var audioFormat = -1
            var channels: Int?
            var sampleRate: Int?
            var byteRate = 0
            var bitsPerSample: Int?
            var dataBytes = 0
            var pos = 12
            while pos + 8 <= bytes.count {
                let chunkId = String(decoding: bytes.subdata(in: pos ..< (pos + 4)), as: UTF8.self)
                let chunkSize = Int(readInt32LE(bytes, at: pos + 4))
                let dataStart = pos + 8
                if chunkSize < 0 || dataStart > bytes.count { break }
                if chunkId == "fmt " && chunkSize >= 16 && dataStart + 16 <= bytes.count {
                    audioFormat = Int(readInt16LE(bytes, at: dataStart)) & 0xFFFF
                    channels = Int(readInt16LE(bytes, at: dataStart + 2)) & 0xFFFF
                    sampleRate = Int(readInt32LE(bytes, at: dataStart + 4))
                    byteRate = Int(readInt32LE(bytes, at: dataStart + 8))
                    bitsPerSample = Int(readInt16LE(bytes, at: dataStart + 14)) & 0xFFFF
                } else if chunkId == "data" {
                    dataBytes = min(chunkSize, bytes.count - dataStart)
                }
                pos = dataStart + chunkSize + (chunkSize & 1)
            }
            let duration: Float? = (byteRate > 0 && dataBytes > 0) ? Float(dataBytes) / Float(byteRate) : nil
            let warning: String?
            if audioFormat != -1 && audioFormat != 1 {
                warning = "WAV audio format \(audioFormat) is not uncompressed PCM (format 1)."
            } else if let duration, duration > 30.05 {
                warning = "Clip is \(String(format: "%.1fs", duration)); Second Life limits sound uploads to 30 seconds."
            } else if let sampleRate, sampleRate != 44100 {
                warning = "Sample rate is \(sampleRate) Hz (44,100 Hz PCM is recommended)."
            } else {
                warning = nil
            }
            return AssetInspection.Sound(
                formatLabel: "RIFF WAVE (.wav)", channels: channels, sampleRateHz: sampleRate,
                bitsPerSample: bitsPerSample, durationSec: duration, warning: warning, byteSize: bytes.count
            )
        }
        return AssetInspection.Sound(
            formatLabel: fileName.split(separator: ".").last.map(String.init)?.uppercased() ?? "AUDIO",
            channels: nil, sampleRateHz: nil, bitsPerSample: nil, durationSec: nil,
            warning: "Unrecognized audio header; Second Life requires 16-bit PCM .wav or .ogg.",
            byteSize: bytes.count
        )
    }

    /// Inspect Second Life `.anim` binary or `.bvh` text animation headers.
    static func inspectAnimation(bytes: Data, fileName: String) -> AssetInspection.Animation {
        let headText = String(decoding: bytes.prefix(4096), as: UTF8.self)
        let isBvh = BvhAnimationEncoder.isBvhData(bytes, fileName: fileName)
        if isBvh {
            if let parsed = try? BvhAnimationEncoder.parse(bytes) {
                let activeJointCount = parsed.joints.filter { !$0.channels.isEmpty }.count
                return AssetInspection.Animation(
                    formatLabel: "Biovision Hierarchy (.bvh)",
                    jointCount: activeJointCount > 0 ? activeJointCount : parsed.joints.count,
                    frameCount: parsed.frameCount,
                    durationSec: parsed.durationSeconds,
                    priority: nil,
                    warning: nil,
                    byteSize: bytes.count
                )
            }
            let fullText = bytes.count <= 512_000 ? String(decoding: bytes, as: UTF8.self) : headText
            let joints = bvhJointCount(fullText)
            let frames = firstRegexGroup(fullText, pattern: "Frames:\\s*(\\d+)").flatMap(Int.init)
            let frameTime = firstRegexGroup(fullText, pattern: "Frame Time:\\s*([0-9.eE+-]+)").flatMap(Float.init)
            let duration: Float? = (frames != nil && frameTime != nil && frameTime! > 0) ? Float(frames!) * frameTime! : nil
            let warning: String?
            if joints == 0 {
                warning = "No ROOT/JOINT hierarchy found in BVH file."
            } else if let duration, duration > BvhAnimationEncoder.maxDurationSeconds {
                warning = "Duration is \(String(format: "%.1fs", duration)); Second Life limits animations to 60 seconds."
            } else {
                warning = BvhAnimationEncoder.validateBvhForUpload(bytes)
            }
            return AssetInspection.Animation(
                formatLabel: "Biovision Hierarchy (.bvh)",
                jointCount: joints > 0 ? joints : nil,
                frameCount: frames, durationSec: duration, priority: nil,
                warning: warning, byteSize: bytes.count
            )
        }

        // SL binary .anim header: version(u16), subVersion(u16), basePriority(i32), duration(f32)
        if bytes.count >= 12 {
            let version = Int(readUInt16LE(bytes, at: 0))
            let subVersion = Int(readUInt16LE(bytes, at: 2))
            let priority = Int(readInt32LE(bytes, at: 4))
            let duration = readFloat32LE(bytes, at: 8)
            let plausible = version == 1 && subVersion == 0 && (-1 ... 6).contains(priority)
                && duration.isFinite && duration >= 0 && duration <= 600
            return AssetInspection.Animation(
                formatLabel: plausible ? "Second Life Binary (.anim v\(version).\(subVersion))" : "Animation Binary",
                jointCount: nil, frameCount: nil,
                durationSec: plausible ? duration : nil,
                priority: plausible ? priority : nil,
                warning: plausible ? nil : "Binary header does not match standard SL .anim v1.0 format.",
                byteSize: bytes.count
            )
        }
        return AssetInspection.Animation(
            formatLabel: "Animation", jointCount: nil, frameCount: nil, durationSec: nil, priority: nil,
            warning: "Animation file is too small to inspect.", byteSize: bytes.count
        )
    }

    /// Inspect glTF 2.0 PBR Material JSON.
    ///
    /// Divergence from the trunk: the trunk parses via base
    /// `GltfMaterial.parseGltf` — but base's `parseGltf(data:)`
    /// carries NO `@Throws`, so a Kotlin-side throw would abort
    /// and `try` does not compile in Swift. This is a pure-Swift
    /// `JSONSerialization` parse of the same fields (the first
    /// material's `pbrMetallicRoughness` + `emissiveFactor` +
    /// `alphaMode`/`alphaCutoff`); verify against base's parser
    /// at the first Xcode build (TODO: first-Xcode-build).
    static func inspectMaterial(bytes: Data) throws -> AssetInspection.Material {
        let text = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("{") else {
            throw AssetUploadError.notAMaterialJson
        }
        guard let jsonData = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let parsed = ParsedGltfMaterial(json: root) else {
            throw AssetUploadError.notAMaterialJson
        }
        return AssetInspection.Material(parsed: parsed, byteSize: bytes.count)
    }

    /// Inspect plain text (.txt) or LSL script (.lsl).
    static func inspectText(bytes: Data, fileName: String) -> AssetInspection.Text {
        let text = String(decoding: bytes, as: UTF8.self)
        let lines = text.components(separatedBy: "\n")
        let isLsl = fileName.lowercased().hasSuffix(".lsl")
            || (text.contains("default") && text.contains("state_entry"))
        return AssetInspection.Text(
            isLslScript: isLsl,
            lineCount: lines.count,
            charCount: text.count,
            previewSnippet: String(lines.prefix(8).joined(separator: "\n").prefix(420)),
            byteSize: bytes.count
        )
    }

    /// Wire-level Second Life `NewFileAgentInventory` type and cost mapping.
    static func wireDescriptor(
        for kind: UploadAssetKind,
        inspection: AssetInspection? = nil
    ) -> AssetUploadWireDescriptor {
        let assetType: String
        let inventoryType: String
        let expectedUploadCost: Int
        switch kind {
        case .mesh:
            assetType = "mesh"
            inventoryType = "mesh"
            expectedUploadCost = kind.expectedUploadCostLinden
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
        return AssetUploadWireDescriptor(
            assetType: assetType,
            inventoryType: inventoryType,
            expectedUploadCost: expectedUploadCost,
            defaultFolderType: kind.defaultFolderType
        )
    }

    /// True when the given animation payload is a raw `.bvh` motion-capture file
    /// rather than a pre-encoded Second Life binary `.anim` asset.
    static func isBvhAnimation(
        bytes: Data? = nil,
        fileName: String? = nil,
        inspection: AssetInspection? = nil
    ) -> Bool {
        let lower = fileName?.lowercased() ?? ""
        if lower.hasSuffix(".bvh") { return true }
        if let bytes, bytes.count >= 9 {
            let head = String(decoding: bytes.prefix(64), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if head.hasPrefix("HIERARCHY") { return true }
        }
        if case .animation(let anim) = inspection,
           anim.formatLabel.lowercased().contains(".bvh") {
            return true
        }
        return false
    }

    /// Returns an actionable format-guidance message when the selected file uses an
    /// invalid raw encoding (`.bvh` or `.wav`) that cannot be transcoded locally.
    /// Valid `.bvh`, valid 16-bit PCM `.wav`, and pre-encoded `.anim`/`.ogg` files
    /// return `nil`.
    static func unsupportedRawEncodingMessage(
        kind: UploadAssetKind,
        fileName: String? = nil,
        bytes: Data? = nil,
        inspection: AssetInspection? = nil
    ) -> String? {
        let lower = fileName?.lowercased() ?? ""
        switch kind {
        case .animation:
            if isBvhAnimation(bytes: bytes, fileName: fileName, inspection: inspection) {
                guard let bytes, !bytes.isEmpty else {
                    return "BVH animation payload is empty. Provide a valid .bvh (up to 60 s) or a pre-encoded .anim file."
                }
                if let reason = BvhAnimationEncoder.validateBvhForUpload(bytes) {
                    return "\(reason) Provide a valid .bvh (up to 60 s) or a pre-encoded .anim file."
                }
                return nil
            }
            return nil
        case .sound:
            let isWavByName = lower.hasSuffix(".wav")
            let isWavByMagic: Bool
            if let bytes, bytes.count >= 12 {
                let riff = String(decoding: bytes.prefix(4), as: UTF8.self)
                let wave = String(decoding: bytes.subdata(in: 8 ..< 12), as: UTF8.self)
                isWavByMagic = riff == "RIFF" && wave == "WAVE"
            } else {
                isWavByMagic = false
            }
            let isWavByInspection: Bool
            if case .sound(let sound) = inspection {
                isWavByInspection = sound.formatLabel.lowercased().contains(".wav")
            } else {
                isWavByInspection = false
            }
            if isWavByName || isWavByMagic || isWavByInspection {
                guard let bytes, !bytes.isEmpty else {
                    return "WAV audio payload is empty. Provide a valid 16-bit PCM .wav (up to 30 s) or a pre-encoded .ogg file."
                }
                if let reason = OggVorbisCodec.validateWavForUpload(bytes) {
                    return "\(reason) Provide a valid 16-bit PCM .wav (up to 30 s) or a pre-encoded .ogg file."
                }
                return nil
            }
            return nil
        case .mesh, .image, .material, .text:
            return nil
        }
    }

    /// Prepares an animation upload payload: passes pre-encoded `.anim` bytes
    /// through unchanged and compiles valid `.bvh` files to Second Life
    /// `LLKeyframeMotion` v1.0 binary bytes via `BvhAnimationEncoder`.
    static func prepareAnimationPayload(
        bytes: Data,
        fileName: String? = nil,
        options: BvhAnimationOptions = BvhAnimationOptions()
    ) throws -> Data {
        guard !bytes.isEmpty else {
            throw BvhAnimationEncoderError.emptyInput
        }
        if isBvhAnimation(bytes: bytes, fileName: fileName) ||
            BvhAnimationEncoder.isBvhData(bytes, fileName: fileName) {
            let compiled = try BvhAnimationEncoder.encode(bytes, options: options)
            let inspection = inspectAnimation(bytes: compiled, fileName: "compiled.anim")
            if let warning = inspection.warning {
                throw BvhAnimationEncoderError.malformedSyntax(warning)
            }
            return compiled
        }
        return bytes
    }

    /// Prepares a sound upload payload: passes pre-encoded `.ogg` bytes through
    /// unchanged and transcodes valid 16-bit PCM `.wav` payloads to 44.1 kHz
    /// Ogg Vorbis in memory using `OggVorbisCodec`.
    static func prepareSoundPayload(bytes: Data) throws -> Data {
        guard !bytes.isEmpty else {
            throw OggVorbisCodecError.emptyInput
        }
        if bytes.count >= 12 {
            let riff = String(decoding: bytes.prefix(4), as: UTF8.self)
            let wave = String(decoding: bytes.subdata(in: 8 ..< 12), as: UTF8.self)
            if riff == "RIFF" && wave == "WAVE" {
                return try OggVorbisCodec.encodeWavToOgg(bytes)
            }
        }
        return bytes
    }

    /// True whenever Step 2 must pause for explicit user confirmation:
    /// any non-zero server-quoted fee or any fee that differs from the estimate.
    static func requiresFeeConfirmation(quotedPrice: Int, expectedPrice: Int) -> Bool {
        quotedPrice > 0 || quotedPrice != expectedPrice
    }

    /// True whenever a multi-file batch must pause for one combined fee confirmation.
    static func requiresBatchFeeConfirmation(totalQuotedPrice: Int, totalExpectedPrice: Int) -> Bool {
        requiresFeeConfirmation(quotedPrice: totalQuotedPrice, expectedPrice: totalExpectedPrice)
    }

    /// Formats the explicit Step 1 -> Step 2 fee confirmation prompt for `AssetUploadView`.
    static func feeConfirmationMessage(
        assetName: String,
        quotedPrice: Int,
        expectedPrice: Int
    ) -> String {
        let displayName = assetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "this asset" : "\"\(assetName)\""
        let feeText = quotedPrice > 0 ? "L$\(quotedPrice)" : "L$0 (Free)"
        if quotedPrice != expectedPrice {
            let expectedText = expectedPrice > 0 ? "L$\(expectedPrice)" : "L$0 (Free)"
            return "The region quoted \(feeText) to upload \(displayName) (estimated \(expectedText)). Confirm to charge \(feeText) and complete the upload."
        }
        return "The region quoted \(feeText) to upload \(displayName). Confirm to charge \(feeText) and complete the upload."
    }

    /// Formats one combined Step 1 -> Step 2 fee confirmation prompt for a multi-file batch.
    static func aggregateFeeConfirmationMessage(
        itemCount: Int,
        totalQuotedPrice: Int,
        totalExpectedPrice: Int
    ) -> String {
        let countLabel = itemCount == 1 ? "1 asset" : "\(itemCount) assets"
        let feeText = totalQuotedPrice > 0 ? "L$\(totalQuotedPrice)" : "L$0 (Free)"
        if totalQuotedPrice != totalExpectedPrice {
            let expectedText = totalExpectedPrice > 0 ? "L$\(totalExpectedPrice)" : "L$0 (Free)"
            return "The region quoted \(feeText) to upload \(countLabel) (estimated \(expectedText)). Confirm to charge \(feeText) and complete the batch upload."
        }
        return "The region quoted \(feeText) to upload \(countLabel). Confirm to charge \(feeText) and complete the batch upload."
    }

    /// Parses image width and height from an ISO 15444-1 JPEG 2000 codestream SIZ marker (`FF 4F FF 51 ...`).
    static func parseJ2kCodestreamDimensions(_ data: Data) -> (width: Int, height: Int)? {
        guard data.count >= 24 else { return nil }
        let bytes = [UInt8](data.prefix(24))
        guard bytes[0] == 0xFF, bytes[1] == 0x4F, bytes[2] == 0xFF, bytes[3] == 0x51 else {
            return nil
        }
        func readUInt32BE(_ offset: Int) -> UInt32 {
            (UInt32(bytes[offset]) << 24)
                | (UInt32(bytes[offset + 1]) << 16)
                | (UInt32(bytes[offset + 2]) << 8)
                | UInt32(bytes[offset + 3])
        }
        let xSiz = readUInt32BE(8)
        let ySiz = readUInt32BE(12)
        let xOSiz = readUInt32BE(16)
        let yOSiz = readUInt32BE(20)
        guard xSiz > xOSiz, ySiz > yOSiz else { return nil }
        return (width: Int(xSiz - xOSiz), height: Int(ySiz - yOSiz))
    }

    /// Prepares `.image` upload bytes for `NewFileAgentInventory`:
    /// - Raw `.j2k`/`.j2c` codestreams and JP2 containers pass through directly.
    /// - Non-`.j2k` images (PNG, JPEG, WebP) transcode to power-of-two `<= 1024×1024`
    ///   ISO 15444-1 `.j2c` codestreams verified by `SnapshotCaptureLogic.isValidJ2kPayload`.
    static func prepareImagePayload(
        bytes: Data,
        transcoder: ((Data) throws -> (bytes: Data, width: Int, height: Int))? = nil
    ) throws -> (bytes: Data, width: Int, height: Int) {
        guard !bytes.isEmpty else {
            throw AssetUploadBridgeError.emptyPayload
        }
        if let codestream = SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: bytes) {
            let dims = parseJ2kCodestreamDimensions(codestream)
            return (codestream, dims?.width ?? 0, dims?.height ?? 0)
        }
        if let transcoder {
            let encoded = try transcoder(bytes)
            guard SnapshotCaptureLogic.isValidJ2kPayload(
                bytes: encoded.bytes,
                width: encoded.width,
                height: encoded.height
            ) else {
                throw AssetUploadBridgeError.invalidImagePayload
            }
            return encoded
        }
        #if canImport(ImageIO) && canImport(CoreGraphics)
            return try encodeImageDataToJ2kCodestream(bytes)
        #else
            throw AssetUploadBridgeError.invalidImagePayload
        #endif
    }

    #if canImport(ImageIO) && canImport(CoreGraphics)
        private static func encodeImageDataToJ2kCodestream(
            _ data: Data
        ) throws -> (bytes: Data, width: Int, height: Int) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw AssetUploadBridgeError.invalidImagePayload
            }
            let uploadDims = SnapshotCaptureLogic.computeUploadDimensions(
                sourceWidth: max(cgImage.width, 1),
                sourceHeight: max(cgImage.height, 1),
                resolution: .screen
            )
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
            guard let context = CGContext(
                data: nil,
                width: uploadDims.width,
                height: uploadDims.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                throw AssetUploadBridgeError.invalidImagePayload
            }
            context.interpolationQuality = .high
            context.draw(
                cgImage,
                in: CGRect(x: 0, y: 0, width: uploadDims.width, height: uploadDims.height)
            )
            guard let resized = context.makeImage() else {
                throw AssetUploadBridgeError.invalidImagePayload
            }
            let jp2Data = NSMutableData()
            #if canImport(UniformTypeIdentifiers)
                let jp2Type = UTType("public.jpeg-2000")?.identifier ?? "public.jpeg-2000"
            #else
                let jp2Type = "public.jpeg-2000"
            #endif
            guard let destination = CGImageDestinationCreateWithData(
                jp2Data as CFMutableData,
                jp2Type as CFString,
                1,
                nil
            ) else {
                throw AssetUploadBridgeError.invalidImagePayload
            }
            let options: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: 0.88,
            ]
            CGImageDestinationAddImage(destination, resized, options as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                throw AssetUploadBridgeError.invalidImagePayload
            }
            guard let codestream = SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: jp2Data as Data),
                  SnapshotCaptureLogic.isValidJ2kPayload(
                      bytes: codestream,
                      width: uploadDims.width,
                      height: uploadDims.height
                  ) else {
                throw AssetUploadBridgeError.invalidImagePayload
            }
            return (codestream, uploadDims.width, uploadDims.height)
        }
    #endif

    /// Gate grid upload trigger:
    /// - Collada (`.dae`) meshes: conversion MUST have succeeded (`GLTF_READY`
    ///   with non-null `glbBytes` and non-empty `llMeshBytes`).
    /// - Direct `.glb`/`.gltf` meshes: `DIRECT_GLTF_READY` with non-empty `llMeshBytes`.
    /// - Raw `.bvh` animations and uncompressed `.wav` audio clips are blocked until
    ///   converted to `.anim` or `.ogg`.
    /// - All other asset types: non-empty raw bytes and no blocking parse error.
    static func isReadyForGridUpload(
        kind: UploadAssetKind,
        meshStage: MeshConversionStage,
        inspection: AssetInspection?,
        rawBytes: Data?,
        parseError: String?,
        fileName: String? = nil
    ) -> Bool {
        guard parseError == nil else { return false }
        guard unsupportedRawEncodingMessage(
            kind: kind,
            fileName: fileName,
            bytes: rawBytes,
            inspection: inspection
        ) == nil else {
            return false
        }
        switch kind {
        case .mesh:
            guard case let .mesh(mesh) = inspection else { return false }
            let stageOk: Bool
            if mesh.isColladaSource {
                stageOk = meshStage == .gltfReady && mesh.glbBytes != nil
            } else {
                stageOk = meshStage == .directGltfReady
            }
            return stageOk && !mesh.llMeshBytes.isEmpty
        case .material:
            guard case .material = inspection else { return false }
            return rawBytes?.isEmpty == false
        case .image, .animation, .sound, .text:
            return rawBytes?.isEmpty == false
        }
    }

    /// True when `ColladaToGltfPipelineCard` should be rendered for the active
    /// upload kind and mesh pipeline stage (including pending Collada files
    /// whose `inspection` is still `nil`).
    static func shouldShowMeshPipelineCard(
        kind: UploadAssetKind,
        meshStage: MeshConversionStage
    ) -> Bool {
        kind == .mesh && meshStage != .noFile
    }

    /// True when the Collada-to-glTF conversion trigger should be enabled.
    /// Disabled while conversion is in flight, for direct glTF/GLB uploads,
    /// and when no mesh file is loaded.
    static func canTriggerColladaConversion(stage: MeshConversionStage) -> Bool {
        switch stage {
        case .colladaLoadedPendingConversion, .gltfReady, .conversionFailed:
            return true
        case .noFile, .convertingColladaToGltf, .directGltfReady:
            return false
        }
    }

    /// Initial cleared inspection and mesh stage when loading a newly picked
    /// file, ensuring stale inspection data from a previously loaded file does
    /// not leak across file switches.
    static func initialLoadState(
        for detectedKind: UploadAssetKind,
        fileName: String,
        bytes: Data
    ) -> (inspection: AssetInspection?, meshStage: MeshConversionStage) {
        if detectedKind == .mesh, isColladaSource(fileName: fileName, bytes: bytes) {
            return (nil, .colladaLoadedPendingConversion)
        }
        return (nil, .noFile)
    }

    /// Resolve the destination folder ID for an upload. Returns `nil` when
    /// `useCurrentFolder` is disabled (routing to the asset kind's default
    /// system folder) or when no inventory folder is available yet.
    static func resolveUploadFolderId(
        useCurrentFolder: Bool,
        initialFolderId: UUID?,
        currentInventoryFolderId: UUID?,
        rootFolderId: UUID?
    ) -> UUID? {
        guard useCurrentFolder else { return nil }
        return initialFolderId ?? currentInventoryFolderId ?? rootFolderId
    }

    /// Human-readable destination folder subtitle displayed in `AssetUploadView.folderRow`.
    static func uploadFolderDescription(
        useCurrentFolder: Bool,
        resolvedFolderId: UUID?,
        resolvedFolderName: String?,
        kind: UploadAssetKind
    ) -> String {
        guard useCurrentFolder else {
            return "Default: \(kind.defaultFolderLabel) (type \(kind.defaultFolderType))"
        }
        if let folderName = resolvedFolderName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !folderName.isEmpty {
            return "Current: \(folderName)"
        }
        if let resolvedFolderId {
            return "Current folder (\(resolvedFolderId.uuidString))"
        }
        return "No inventory folder loaded — using default: \(kind.defaultFolderLabel) (type \(kind.defaultFolderType))"
    }

    static func formatByteSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Float(bytes) / 1024) }
        return String(format: "%.2f MB", Float(bytes) / (1024 * 1024))
    }

    static func formatDuration(_ sec: Float?) -> String {
        guard let sec, sec.isFinite, abs(sec) <= 86400 else { return "—" }
        return String(format: "%.2fs", sec)
    }

    // MARK: - Private helpers

    static func isPowerOfTwo(_ v: Int) -> Bool { v > 0 && (v & (v - 1)) == 0 }

    private static func bvhJointCount(_ text: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: "\\b(ROOT|JOINT)\\b") else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func firstRegexGroup(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}

enum AssetUploadError: Error, LocalizedError {
    case notAMaterialJson
    case conversionFailed(String)
    case noTriangulatedGeometry
    case malformedMesh(String)
    case emptyPayload

    var errorDescription: String? {
        switch self {
        case .notAMaterialJson: return "Not a valid glTF 2.0 PBR material JSON document."
        case let .conversionFailed(message): return message
        case .noTriangulatedGeometry: return "Collada file contains no triangulated mesh geometry"
        case let .malformedMesh(message): return message
        case .emptyPayload: return "Empty payload"
        }
    }
}

// MARK: - Little-endian readers (shared by the upload files)

func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
    guard offset + 2 <= data.count else { return 0 }
    return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
}

func readInt16LE(_ data: Data, at offset: Int) -> Int16 {
    Int16(bitPattern: readUInt16LE(data, at: offset))
}

func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
    guard offset + 4 <= data.count else { return 0 }
    var value: UInt32 = 0
    for i in 0 ..< 4 { value |= UInt32(data[offset + i]) << (8 * i) }
    return value
}

func readInt32LE(_ data: Data, at offset: Int) -> Int32 {
    Int32(bitPattern: readUInt32LE(data, at: offset))
}

func readFloat32LE(_ data: Data, at offset: Int) -> Float {
    Float(bitPattern: readUInt32LE(data, at: offset))
}

func readFloat64LE(_ data: Data, at offset: Int) -> Double {
    guard offset + 8 <= data.count else { return 0 }
    var bits: UInt64 = 0
    for i in 0 ..< 8 { bits |= UInt64(data[offset + i]) << (8 * i) }
    return Double(bitPattern: bits)
}

// Session 1929: bulk-upload bounded parallelism +
// coalesced folder sync (Android 9550d392). Android
// runs quotes and uploads with a semaphore: 4 workers
// standard/high-end, 2 constrained, permit acquired
// BEFORE loading the payload so peak memory stays
// bounded; results are reassembled in input order
// regardless of completion order; per-item folder
// sync and balance refresh are suppressed during the
// batch and replaced by ONE coalesced sync of the
// touched folders (null UUID excluded) afterwards,
// whose failure keeps the optimistic entries. This
// policy is the pure decision layer for the iOS host
// runner; scheduling itself stays with the caller.
// UNVERIFIED-ON-APPLE.

enum BulkUploadConcurrencyPolicy {
    static let standardConcurrency = 4
    static let constrainedConcurrency = 2

    /// Android `bulkUploadConcurrencyForTier`: only the
    /// constrained tier narrows the window.
    static func concurrency(forTier tier: DeviceTier) -> Int {
        tier == .constrained
            ? constrainedConcurrency : standardConcurrency
    }

    /// Android `maxConcurrency.coerceAtLeast(1)`: a
    /// non-positive request still runs sequentially
    /// rather than deadlocking on zero permits.
    static func permits(requested: Int) -> Int {
        max(requested, 1)
    }

    /// Indices admitted at batch start; each completion
    /// admits exactly the next index (sliding window,
    /// not fixed waves), so at most `permits` payloads
    /// are resident at once.
    static func initiallyAdmittedIndices(
        itemCount: Int, permits: Int
    ) -> [Int] {
        let window = min(self.permits(requested: permits),
                         max(itemCount, 0))
        return Array(0 ..< window)
    }

    /// Next index to admit after one completion, or nil
    /// when every item has been admitted. `admittedCount`
    /// is how many indices have ever been admitted.
    static func nextIndexToAdmit(
        itemCount: Int, admittedCount: Int
    ) -> Int? {
        admittedCount < itemCount && admittedCount >= 0
            ? admittedCount : nil
    }

    /// Reassemble per-index outcomes in input order
    /// (Android `succeededByIndex`/`failedByIndex`):
    /// completion order never leaks into the result,
    /// and an index with neither outcome is dropped.
    static func orderedOutcomes<ID>(
        itemCount: Int,
        succeededByIndex: [Int: ID],
        failedByIndex: [Int: (id: ID, message: String)]
    ) -> (succeeded: [ID], failed: [(id: ID, message: String)]) {
        var succeeded: [ID] = []
        var failed: [(id: ID, message: String)] = []
        for index in 0 ..< max(itemCount, 0) {
            if let id = succeededByIndex[index] {
                succeeded.append(id)
            }
            if let failure = failedByIndex[index] {
                failed.append(failure)
            }
        }
        return (succeeded, failed)
    }

    /// The one coalesced post-batch folder sync:
    /// touched folders in first-touch order, duplicates
    /// collapsed, the null UUID excluded (Android
    /// `touchedFolderIds.filter { it != NULL_UUID }`).
    /// Empty means no sync call at all; a sync failure
    /// keeps optimistic entries, so callers must not
    /// roll back uploads on its error.
    static func foldersToSync(
        touchedFolderIds: [UUID]
    ) -> [UUID] {
        let nullUUID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000000")!
        var seen: Set<UUID> = []
        return touchedFolderIds.filter {
            $0 != nullUUID && seen.insert($0).inserted
        }
    }
}

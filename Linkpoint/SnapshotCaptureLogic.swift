// Linkpoint for iOS — pure-Swift Phototools snapshot capture, framing,
// J2K codestream extraction, LLSD upload codec, and two-step preview state
// machine (LinkpointCore, parity with Linkpoint-Android PR #301).
//
// Zero UIKit/SwiftUI/linkpoint_base dependencies so every rule is unit-tested
// directly via `swift test` and `xcodebuild test`.

import Foundation
#if canImport(FoundationXML)
    import FoundationXML
#endif

// MARK: - Upload Quote & Status Models

/// Server fee quote returned by Step 1 of `NewFileAgentInventory`
/// (`L$0` deducted until explicit Step 2 confirmation).
struct SnapshotUploadQuote: Equatable {
    let uploaderURL: URL
    let fee: Int
    let generation: Int
    let payloadDimensions: SnapshotPreviewPolicy.Dimensions
    let payloadByteCount: Int
}

/// Local device save progress for the Snapshot Preview sheet.
enum SnapshotLocalSaveStatus: Equatable {
    case idle
    case saving
    case saved(String)
    case failed(String)
}

/// Typed errors surfaced during snapshot J2K encoding or two-step upload.
enum SnapshotUploadError: Error, LocalizedError, Equatable {
    case notConnected
    case missingUploadCapability
    case invalidCapabilityURL
    case invalidUploaderURL
    case invalidJ2kPayload
    case httpStatus(Int)
    case serverError(String)
    case malformedResponse(String)

    var errorDescription: String? {
        switch self {
        case .notConnected, .missingUploadCapability:
            return SnapshotPreviewPolicy.unavailableMessage
        case .invalidCapabilityURL:
            return "The region returned an invalid upload capability URL."
        case .invalidUploaderURL:
            return "The server returned an invalid one-time upload URL."
        case .invalidJ2kPayload:
            return "Failed to encode a valid JPEG2000 snapshot payload."
        case .httpStatus(let code):
            return "Snapshot upload request failed with HTTP \(code)."
        case .serverError(let message):
            return message.isEmpty ? "The region rejected the snapshot upload." : message
        case .malformedResponse(let detail):
            return "Unexpected server response: \(detail)"
        }
    }
}

/// Parsed Step 1 (`NewFileAgentInventory`) server quote response.
struct SnapshotQuoteServerResponse: Equatable {
    let uploaderURL: URL
    let uploadPrice: Int
}

/// Parsed Step 2 (one-time uploader POST) server completion response.
struct SnapshotConfirmServerResponse: Equatable {
    let assetID: String
    let inventoryItemID: String?
}

// MARK: - Pure-Swift Snapshot Capture Logic

/// Pure-Swift framing geometry, power-of-two upload sizing, naming/description
/// clamping, and ISO 15444-1 JP2->J2C codestream extraction helpers.
enum SnapshotCaptureLogic {
    static let maxNameLength = SnapshotPreviewPolicy.maxNameLength
    static let maxDescriptionLength = SnapshotPreviewPolicy.maxDescriptionLength
    static let photoAlbumTypeDefault = SnapshotPreviewPolicy.photoAlbumTypeDefault
    static let slMaxTextureDimension = SnapshotPreviewPolicy.slMaxTextureDimension
    static let minPowerOfTwoDimension = SnapshotPreviewPolicy.minPowerOfTwoDimension

    /// Resolves preset target dimensions (`Screen` uses the frozen viewport size,
    /// clamped to at least 1×1).
    static func computeTargetDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        resolution: SnapshotPreviewPolicy.Resolution
    ) -> SnapshotPreviewPolicy.Dimensions {
        SnapshotPreviewPolicy.targetDimensions(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            resolution: resolution
        )
    }

    /// Computes the largest centered crop rectangle in source coordinates that
    /// matches the target aspect ratio without stretching; returns `nil` on
    /// non-positive dimensions.
    static func computeCenterCropRect(
        sourceWidth: Int,
        sourceHeight: Int,
        targetWidth: Int,
        targetHeight: Int
    ) -> SnapshotPreviewPolicy.Rect? {
        SnapshotPreviewPolicy.centerCropRect(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            targetWidth: targetWidth,
            targetHeight: targetHeight
        )
    }

    /// Computes centered aspect-preserving letterbox/pillarbox placement of the
    /// source inside the target canvas; returns `nil` on non-positive dimensions.
    static func computeFitPlacement(
        sourceWidth: Int,
        sourceHeight: Int,
        targetWidth: Int,
        targetHeight: Int
    ) -> SnapshotPreviewPolicy.Rect? {
        SnapshotPreviewPolicy.fitPlacement(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            targetWidth: targetWidth,
            targetHeight: targetHeight
        )
    }

    /// Snaps `value` to the nearest power of two in `[4, maxDimension]`, breaking
    /// exact midpoint ties toward the lower power of two.
    static func nearestPowerOfTwoClamped(
        _ value: Int,
        maxDimension: Int = slMaxTextureDimension
    ) -> Int {
        SnapshotPreviewPolicy.nearestPowerOfTwoClamped(value, maxDimension: maxDimension)
    }

    /// Computes power-of-two `<= 1024×1024` upload dimensions for a preset while
    /// preserving the target aspect ratio as closely as possible.
    static func computeUploadDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        resolution: SnapshotPreviewPolicy.Resolution,
        maxDimension: Int = slMaxTextureDimension
    ) -> SnapshotPreviewPolicy.Dimensions {
        SnapshotPreviewPolicy.j2kUploadDimensions(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            resolution: resolution,
            maxDimension: maxDimension
        )
    }

    /// Default timestamped snapshot name (`Linkpoint Snapshot yyyyMMdd_HHmmss`).
    static func defaultSnapshotName(
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        SnapshotPreviewPolicy.defaultSnapshotName(now: now, timeZone: timeZone)
    }

    /// Clamps editable snapshot name to at most 63 grapheme clusters.
    static func clampName(_ raw: String) -> String {
        SnapshotPreviewPolicy.sanitizeName(raw)
    }

    /// Clamps editable snapshot description to at most 127 grapheme clusters.
    static func clampDescription(_ raw: String) -> String {
        SnapshotPreviewPolicy.sanitizeDescription(raw)
    }

    /// Trims and clamps snapshot name, falling back to a fresh timestamped default
    /// if the edited name is blank.
    static func resolvedUploadName(
        _ raw: String,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        let cleaned = clampName(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        return cleaned.isEmpty ? defaultSnapshotName(now: now, timeZone: timeZone) : cleaned
    }

    /// Trims and clamps snapshot description.
    static func resolvedUploadDescription(_ raw: String) -> String {
        SnapshotPreviewPolicy.cleanDescription(raw)
    }

    /// Sanitizes a user-provided snapshot name into a safe local file-name prefix.
    static func sanitizeFileNamePrefix(_ raw: String?, fallback: String) -> String {
        SnapshotPreviewPolicy.sanitizeFileNamePrefix(raw, fallback: fallback)
    }

    /// Builds the `NewFileAgentInventory` Photo Album quote request
    /// (`typeDefault = 15`, `inventory_type = "snapshot"`, `asset_type = "texture"`).
    static func makePhotoAlbumQuoteRequest(
        name: String,
        description: String,
        nextOwnerMask: Int = SnapshotPreviewPolicy.defaultNextOwnerMask,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> SnapshotPreviewPolicy.QuoteRequest {
        SnapshotPreviewPolicy.QuoteRequest(
            assetType: SnapshotPreviewPolicy.assetType,
            inventoryType: SnapshotPreviewPolicy.inventoryType,
            assetTypeCode: SnapshotPreviewPolicy.assetTypeCode,
            inventoryTypeCode: SnapshotPreviewPolicy.inventoryTypeCode,
            typeDefaultFolder: SnapshotPreviewPolicy.photoAlbumTypeDefault,
            name: resolvedUploadName(name, now: now, timeZone: timeZone),
            description: resolvedUploadDescription(description),
            nextOwnerMask: nextOwnerMask
        )
    }

    /// Validates that `bytes` starts with an ISO 15444-1 JPEG2000 codestream header
    /// (`FF 4F FF 51`) and uses power-of-two dimensions in `4...1024`.
    static func isValidJ2kPayload(bytes: Data, width: Int, height: Int) -> Bool {
        guard bytes.count >= 4 else { return false }
        let header = [bytes[bytes.startIndex],
                      bytes[bytes.index(bytes.startIndex, offsetBy: 1)],
                      bytes[bytes.index(bytes.startIndex, offsetBy: 2)],
                      bytes[bytes.index(bytes.startIndex, offsetBy: 3)]]
        return SnapshotPreviewPolicy.isValidJ2kPayload(bytes: header, width: width, height: height)
    }

    /// Extracts a raw ISO 15444-1 `.j2c` codestream (`FF 4F FF 51 ...`) from either:
    /// - an already-raw `.j2c` codestream, or
    /// - an Apple `ImageIO` JP2 container (`public.jpeg-2000`) by locating its `jp2c` box.
    static func extractJ2kCodestream(fromJp2 data: Data) -> Data? {
        guard data.count >= 4 else { return nil }
        let bytes = [UInt8](data)

        // Already a raw ISO 15444-1 codestream (SOC + SIZ).
        if bytes[0] == 0xFF, bytes[1] == 0x4F, bytes[2] == 0xFF, bytes[3] == 0x51 {
            return data
        }

        // Parse ISO Base Media / JP2 box sequence to find the `jp2c` box.
        var offset = 0
        while offset + 8 <= bytes.count {
            let lbox = (UInt64(bytes[offset]) << 24)
                | (UInt64(bytes[offset + 1]) << 16)
                | (UInt64(bytes[offset + 2]) << 8)
                | UInt64(bytes[offset + 3])
            let isJp2c = bytes[offset + 4] == 0x6A // 'j'
                && bytes[offset + 5] == 0x70 // 'p'
                && bytes[offset + 6] == 0x32 // '2'
                && bytes[offset + 7] == 0x63 // 'c'

            let headerSize: Int
            let boxEnd: Int
            if lbox == 0 {
                headerSize = 8
                boxEnd = bytes.count
            } else if lbox == 1 {
                guard offset + 16 <= bytes.count else { return nil }
                var xlbox: UInt64 = 0
                for i in 0 ..< 8 {
                    xlbox = (xlbox << 8) | UInt64(bytes[offset + 8 + i])
                }
                guard xlbox >= 16, xlbox <= UInt64(bytes.count - offset) else { return nil }
                headerSize = 16
                boxEnd = offset + Int(xlbox)
            } else {
                guard lbox >= 8, lbox <= UInt64(bytes.count - offset) else { return nil }
                headerSize = 8
                boxEnd = offset + Int(lbox)
            }

            if isJp2c {
                let payloadStart = offset + headerSize
                guard boxEnd - payloadStart >= 4,
                      bytes[payloadStart] == 0xFF,
                      bytes[payloadStart + 1] == 0x4F,
                      bytes[payloadStart + 2] == 0xFF,
                      bytes[payloadStart + 3] == 0x51 else {
                    return nil
                }
                return Data(bytes[payloadStart ..< boxEnd])
            }

            offset = boxEnd
        }

        return nil
    }
}

// MARK: - LLSD XML Codec for Two-Step NewFileAgentInventory

/// Pure-Swift LLSD XML serializer & parser for Second Life's two-step
/// `NewFileAgentInventory` snapshot upload protocol.
enum SnapshotLlsdCodec {
    static let llsdXmlContentType = "application/llsd+xml"
    static let octetStreamContentType = "application/octet-stream"

    static func encodeQuoteRequest(
        folderId: UUID,
        request: SnapshotPreviewPolicy.QuoteRequest,
        expectedUploadCost: Int = 10
    ) -> Data {
        encodeNewFileAgentInventoryQuote(
            folderId: folderId,
            name: request.name,
            description: request.description,
            assetType: request.assetType,
            inventoryType: request.inventoryType,
            expectedUploadCost: expectedUploadCost,
            nextOwnerMask: request.nextOwnerMask
        )
    }

    static func encodeNewFileAgentInventoryQuote(
        folderId: UUID,
        name: String,
        description: String,
        assetType: String,
        inventoryType: String,
        expectedUploadCost: Int,
        nextOwnerMask: Int,
        everyoneMask: Int = 0,
        groupMask: Int = 0
    ) -> Data {
        let escapedName = xmlEscape(name)
        let escapedDescription = xmlEscape(description)
        let escapedAssetType = xmlEscape(assetType)
        let escapedInventoryType = xmlEscape(inventoryType)
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        <key>asset_type</key><string>\(escapedAssetType)</string>\
        <key>description</key><string>\(escapedDescription)</string>\
        <key>everyone_mask</key><integer>\(everyoneMask)</integer>\
        <key>expected_upload_cost</key><integer>\(expectedUploadCost)</integer>\
        <key>folder_id</key><uuid>\(folderId.uuidString.lowercased())</uuid>\
        <key>group_mask</key><integer>\(groupMask)</integer>\
        <key>inventory_type</key><string>\(escapedInventoryType)</string>\
        <key>name</key><string>\(escapedName)</string>\
        <key>next_owner_mask</key><integer>\(nextOwnerMask)</integer>\
        </map></llsd>
        """
        return Data(xml.utf8)
    }

    static func parseQuoteResponse(
        _ data: Data,
        allowInsecureLocalHttp: Bool = false
    ) -> Result<SnapshotQuoteServerResponse, SnapshotUploadError> {
        guard let map = parseTopLevelLlsdMap(data) else {
            return .failure(.malformedResponse("Unable to parse LLSD quote map."))
        }
        let state = (map["state"] ?? "").lowercased()
        if state == "error" {
            return .failure(.serverError(map["message"] ?? ""))
        }
        guard state == "upload" else {
            let detail = map["message"] ?? "state=\(state.isEmpty ? "missing" : state)"
            return .failure(.malformedResponse(detail))
        }
        guard let uploaderString = map["uploader"],
              !uploaderString.isEmpty,
              let uploaderURL = URL(string: uploaderString),
              isAllowedUploadURL(uploaderURL, allowInsecureLocalHttp: allowInsecureLocalHttp) else {
            return .failure(.invalidUploaderURL)
        }
        let price = parseIntValue(map["upload_price"]) ?? 0
        return .success(SnapshotQuoteServerResponse(uploaderURL: uploaderURL, uploadPrice: max(price, 0)))
    }

    static func parseConfirmResponse(
        _ data: Data
    ) -> Result<SnapshotConfirmServerResponse, SnapshotUploadError> {
        guard let map = parseTopLevelLlsdMap(data) else {
            return .failure(.malformedResponse("Unable to parse LLSD upload confirmation map."))
        }
        let state = (map["state"] ?? "").lowercased()
        if state == "error" {
            return .failure(.serverError(map["message"] ?? ""))
        }
        guard state == "complete" else {
            let detail = map["message"] ?? "state=\(state.isEmpty ? "missing" : state)"
            return .failure(.malformedResponse(detail))
        }
        let assetID = map["new_asset"] ?? map["asset_id"] ?? ""
        guard !assetID.isEmpty else {
            return .failure(.malformedResponse("Missing new_asset UUID in upload completion."))
        }
        let itemID = map["new_inventory_item"].flatMap { $0.isEmpty ? nil : $0 }
        return .success(SnapshotConfirmServerResponse(assetID: assetID, inventoryItemID: itemID))
    }

    static func xmlEscape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            case "\"": out.append("&quot;")
            case "'": out.append("&apos;")
            default: out.append(ch)
            }
        }
        return out
    }

    static func isAllowedUploadURL(_ url: URL, allowInsecureLocalHttp: Bool) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else {
            return false
        }
        if scheme == "https" { return true }
        if scheme == "http" && allowInsecureLocalHttp { return true }
        return false
    }

    private static func parseIntValue(_ raw: String?) -> Int? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let i = Int(raw) { return i }
        if let d = Double(raw), d.isFinite { return Int(d.rounded()) }
        return nil
    }

    /// Parses the top-level `<llsd><map>...</map></llsd>` into a flat `[key: value]`
    /// dictionary without relying on external XML libraries.
    private static func parseTopLevelLlsdMap(_ data: Data) -> [String: String]? {
        let delegate = LlsdMapParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else { return nil }
        return delegate.entries
    }

    private final class LlsdMapParserDelegate: NSObject, XMLParserDelegate {
        private static let scalarTags: Set<String> = [
            "string", "integer", "real", "uuid", "uri", "boolean", "date",
        ]

        var foundRootMap = false
        var entries: [String: String] = [:]

        private var mapDepth = 0
        private var currentKey: String?
        private var capturingKey = false
        private var capturingValue = false
        private var buffer = ""

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            let tag = elementName.lowercased()
            if tag == "map" {
                mapDepth += 1
                if mapDepth == 1 {
                    foundRootMap = true
                }
                return
            }
            guard mapDepth == 1 else { return }
            if tag == "key" {
                capturingKey = true
                buffer = ""
            } else if Self.scalarTags.contains(tag), currentKey != nil {
                capturingValue = true
                buffer = ""
            } else if tag == "undef", let key = currentKey {
                entries[key] = ""
                currentKey = nil
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if capturingKey || capturingValue {
                buffer.append(string)
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let tag = elementName.lowercased()
            if tag == "map" {
                mapDepth = max(0, mapDepth - 1)
                return
            }
            guard mapDepth == 1 else { return }
            if tag == "key", capturingKey {
                currentKey = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                capturingKey = false
                buffer = ""
            } else if Self.scalarTags.contains(tag), capturingValue {
                if let key = currentKey {
                    entries[key] = buffer
                    currentKey = nil
                }
                capturingValue = false
                buffer = ""
            }
        }
    }
}

// MARK: - Snapshot Preview State Machine

/// Pure-Swift, unit-testable state machine for the Phototools Snapshot Preview
/// sheet: owns framing/preset/format/metadata edits, two-step quote/confirm
/// upload gating, stale-quote invalidation, and disconnect reset.
struct SnapshotPreviewState: Equatable {
    private(set) var resolution: SnapshotPreviewPolicy.Resolution
    private(set) var localFormat: SnapshotPreviewPolicy.LocalFormat
    private(set) var framingMode: SnapshotPreviewPolicy.FramingMode
    private(set) var name: String
    private(set) var description: String
    private(set) var hideHudBeforeCapture: Bool
    private(set) var sourceDimensions: SnapshotPreviewPolicy.Dimensions
    private(set) var isConnected: Bool
    private(set) var uploadCapabilityURL: String?
    private(set) var uploadGate: SnapshotPreviewUploadGate
    private(set) var pendingQuote: SnapshotUploadQuote?
    private(set) var localSaveStatus: SnapshotLocalSaveStatus

    init(
        sourceDimensions: SnapshotPreviewPolicy.Dimensions,
        isConnected: Bool,
        uploadCapabilityURL: String?,
        resolution: SnapshotPreviewPolicy.Resolution = .screen,
        localFormat: SnapshotPreviewPolicy.LocalFormat = .jpeg,
        framingMode: SnapshotPreviewPolicy.FramingMode = .crop,
        hideHudBeforeCapture: Bool = false,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) {
        self.resolution = resolution
        self.localFormat = localFormat
        self.framingMode = framingMode
        self.name = SnapshotCaptureLogic.defaultSnapshotName(now: now, timeZone: timeZone)
        self.description = SnapshotPreviewPolicy.defaultDescription
        self.hideHudBeforeCapture = hideHudBeforeCapture
        self.sourceDimensions = SnapshotPreviewPolicy.Dimensions(
            width: max(sourceDimensions.width, 1),
            height: max(sourceDimensions.height, 1)
        )
        self.isConnected = isConnected
        self.uploadCapabilityURL = uploadCapabilityURL
        self.uploadGate = SnapshotPreviewUploadGate()
        self.pendingQuote = nil
        self.localSaveStatus = .idle
    }

    // MARK: - Derived Properties

    var canUpload: Bool {
        SnapshotPreviewPolicy.canUpload(
            isConnected: isConnected,
            capabilityURL: uploadCapabilityURL
        )
    }

    var canDismiss: Bool {
        uploadGate.canDismiss
    }

    var isBusy: Bool {
        uploadGate.isBusy
    }

    var targetDimensions: SnapshotPreviewPolicy.Dimensions {
        SnapshotCaptureLogic.computeTargetDimensions(
            sourceWidth: sourceDimensions.width,
            sourceHeight: sourceDimensions.height,
            resolution: resolution
        )
    }

    var uploadDimensions: SnapshotPreviewPolicy.Dimensions {
        SnapshotCaptureLogic.computeUploadDimensions(
            sourceWidth: sourceDimensions.width,
            sourceHeight: sourceDimensions.height,
            resolution: resolution
        )
    }

    var cropRect: SnapshotPreviewPolicy.Rect? {
        let target = targetDimensions
        return SnapshotCaptureLogic.computeCenterCropRect(
            sourceWidth: sourceDimensions.width,
            sourceHeight: sourceDimensions.height,
            targetWidth: target.width,
            targetHeight: target.height
        )
    }

    var fitRect: SnapshotPreviewPolicy.Rect? {
        let target = targetDimensions
        return SnapshotCaptureLogic.computeFitPlacement(
            sourceWidth: sourceDimensions.width,
            sourceHeight: sourceDimensions.height,
            targetWidth: target.width,
            targetHeight: target.height
        )
    }

    var feeText: String {
        SnapshotPreviewPolicy.feeText(state: uploadGate.state)
    }

    var primaryButtonTitle: String {
        SnapshotPreviewPolicy.primaryButtonTitle(state: uploadGate.state)
    }

    var inlineNotice: String? {
        canUpload ? nil : SnapshotPreviewPolicy.unavailableMessage
    }

    var hasActiveQuote: Bool {
        if case .quoted = uploadGate.state, pendingQuote != nil {
            return true
        }
        return false
    }

    func makeQuoteRequest(
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> SnapshotPreviewPolicy.QuoteRequest {
        SnapshotCaptureLogic.makePhotoAlbumQuoteRequest(
            name: name,
            description: description,
            now: now,
            timeZone: timeZone
        )
    }

    // MARK: - User Edit Mutations (Invalidate Stale Quotes)

    @discardableResult
    mutating func updateName(_ raw: String) -> Bool {
        let clamped = SnapshotCaptureLogic.clampName(raw)
        guard clamped != name else { return false }
        name = clamped
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func updateDescription(_ raw: String) -> Bool {
        let clamped = SnapshotCaptureLogic.clampDescription(raw)
        guard clamped != description else { return false }
        description = clamped
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func selectResolution(_ next: SnapshotPreviewPolicy.Resolution) -> Bool {
        guard next != resolution else { return false }
        resolution = next
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func selectFramingMode(_ next: SnapshotPreviewPolicy.FramingMode) -> Bool {
        guard next != framingMode else { return false }
        framingMode = next
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func selectLocalFormat(_ next: SnapshotPreviewPolicy.LocalFormat) -> Bool {
        guard next != localFormat else { return false }
        localFormat = next
        return invalidatePendingQuote()
    }

    mutating func setHideHudBeforeCapture(_ hide: Bool) {
        hideHudBeforeCapture = hide
    }

    /// Replaces the frozen frame dimensions on Retake and drops any pending quote.
    mutating func applyRetake(
        newSourceDimensions: SnapshotPreviewPolicy.Dimensions,
        refreshDefaultName: Bool = false,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) {
        sourceDimensions = SnapshotPreviewPolicy.Dimensions(
            width: max(newSourceDimensions.width, 1),
            height: max(newSourceDimensions.height, 1)
        )
        if refreshDefaultName {
            name = SnapshotCaptureLogic.defaultSnapshotName(now: now, timeZone: timeZone)
        }
        invalidatePendingQuote()
        localSaveStatus = .idle
    }

    // MARK: - Local Save Status

    mutating func setLocalSaveStatus(_ status: SnapshotLocalSaveStatus) {
        localSaveStatus = status
    }

    // MARK: - Two-Step Upload State Machine

    /// Step 1: start J2K encode + server fee quote (`L$0` deducted).
    /// Returns the generation token if accepted, or `nil` if unavailable or busy.
    mutating func beginQuote() -> Int? {
        guard canUpload else { return nil }
        guard let generation = uploadGate.beginQuote() else { return nil }
        pendingQuote = nil
        return generation
    }

    /// Step 1 completion: accepts the server quote only if `generation` matches
    /// the active quoting request (refusing stale responses after edit/retake).
    @discardableResult
    mutating func completeQuote(generation: Int, quote: SnapshotUploadQuote) -> Bool {
        guard quote.generation == generation else { return false }
        guard uploadGate.quoteSucceeded(generation: generation, fee: quote.fee) else {
            return false
        }
        pendingQuote = quote
        return true
    }

    @discardableResult
    mutating func failQuote(
        generation: Int,
        message: String,
        unknownError: String = "Unable to request upload fee quote."
    ) -> Bool {
        guard uploadGate.quoteFailed(
            generation: generation,
            message: message,
            unknownError: unknownError
        ) else {
            return false
        }
        pendingQuote = nil
        return true
    }

    /// Step 2: explicit second-tap confirmation. Returns the `SnapshotUploadQuote`
    /// exactly once per valid quote so the caller can POST the `.j2c` bytes once.
    mutating func confirmUpload() -> SnapshotUploadQuote? {
        guard canUpload, let quote = pendingQuote else { return nil }
        guard uploadGate.confirm() else { return nil }
        return quote
    }

    @discardableResult
    mutating func completeUpload(assetID: String) -> Bool {
        guard uploadGate.uploadSucceeded(assetID: assetID) else { return false }
        pendingQuote = nil
        return true
    }

    @discardableResult
    mutating func failUpload(
        message: String,
        unknownError: String = "Snapshot upload failed."
    ) -> Bool {
        guard uploadGate.uploadFailed(message: message, unknownError: unknownError) else {
            return false
        }
        pendingQuote = nil
        return true
    }

    /// Cancels quoting and drops any unconfirmed quote (e.g., on edit, retake,
    /// scene backgrounding, or sheet dismiss before confirm).
    @discardableResult
    mutating func invalidatePendingQuote() -> Bool {
        let invalidated = uploadGate.invalidate()
        if invalidated || pendingQuote != nil {
            pendingQuote = nil
            return true
        }
        return false
    }

    // MARK: - Connection & Disconnect Handling

    mutating func updateConnection(isConnected: Bool, capabilityURL: String?) {
        self.isConnected = isConnected
        self.uploadCapabilityURL = capabilityURL
        if !canUpload {
            invalidatePendingQuote()
        }
    }

    /// Clean state reset on disconnect or logout: clears connection, capability,
    /// pending quote, upload gate, and local save banner.
    mutating func resetForDisconnect() {
        isConnected = false
        uploadCapabilityURL = nil
        pendingQuote = nil
        uploadGate = SnapshotPreviewUploadGate()
        localSaveStatus = .idle
    }
}

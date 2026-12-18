// Linkpoint for iOS — pure-Swift Phototools snapshot capture, framing,
// J2K codestream extraction, LLSD upload codec, and two-step preview state
// machine (LinkpointCore, parity with Linkpoint-Android PR #301).
//
// Zero UIKit/SwiftUI/linkpoint_base dependencies so every rule is unit-tested
// directly via `swift test` and `xcodebuild test`.

import Foundation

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

/// Network share progress for Profile Feed and Postcard Email destinations.
enum SnapshotShareSubmissionStatus: Equatable {
    case idle
    case submitting(String)
    case submitted(String)
    case failed(String)
}

/// Typed errors surfaced during snapshot J2K encoding or two-step upload.
enum SnapshotUploadError: Error, LocalizedError, Equatable {
    case notConnected
    case missingUploadCapability
    case missingProfileFeedCapability
    case missingSendPostcardCapability
    case invalidRecipientEmail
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
        case .missingProfileFeedCapability:
            return SnapshotPreviewPolicy.profileFeedUnavailableMessage
        case .missingSendPostcardCapability:
            return SnapshotPreviewPolicy.postcardUnavailableMessage
        case .invalidRecipientEmail:
            return "Enter a valid recipient email address."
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

    static var offlineDestinationMessage: String {
        SnapshotPreviewPolicy.offlineDestinationMessage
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

/// Parsed response for Profile Feed or Postcard Email submission.
struct SnapshotShareServerResponse: Equatable {
    let statusMessage: String
    let referenceID: String?
}

/// Parsed response for `SendPostcard`, supporting either direct completion
/// or a two-step one-time `uploader` URL for the image payload.
enum SnapshotPostcardServerResponse: Equatable {
    case completed(SnapshotShareServerResponse)
    case requiresUpload(uploaderURL: URL)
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
    static let minCustomDimension = SnapshotPreviewPolicy.minCustomDimension
    static let maxCustomDimension = SnapshotPreviewPolicy.maxCustomDimension
    static let minJpegQuality = SnapshotPreviewPolicy.minJpegQuality
    static let maxJpegQuality = SnapshotPreviewPolicy.maxJpegQuality
    static let defaultJpegQuality = SnapshotPreviewPolicy.defaultJpegQuality
    static let offlineDestinationMessage = SnapshotPreviewPolicy.offlineDestinationMessage

    /// Clamps a custom snapshot dimension to `[32, 6016]`.
    static func clampCustomDimension(_ value: Int) -> Int {
        SnapshotPreviewPolicy.clampCustomDimension(value)
    }

    /// Computes a clamped height preserving `aspectRatio` (`width / height`).
    static func aspectLockedHeight(forWidth width: Int, aspectRatio: Double) -> Int {
        SnapshotPreviewPolicy.aspectLockedHeight(forWidth: width, aspectRatio: aspectRatio)
    }

    /// Computes a clamped width preserving `aspectRatio` (`width / height`).
    static func aspectLockedWidth(forHeight height: Int, aspectRatio: Double) -> Int {
        SnapshotPreviewPolicy.aspectLockedWidth(forHeight: height, aspectRatio: aspectRatio)
    }

    /// Clamps JPEG quality percentage to `[0, 100]`.
    static func clampJpegQuality(_ value: Int) -> Int {
        SnapshotPreviewPolicy.clampJpegQuality(value)
    }

    /// Converts JPEG quality percentage (`0...100`) to `0.0...1.0`.
    static func jpegCompressionFactor(quality: Int) -> Double {
        SnapshotPreviewPolicy.jpegCompressionFactor(quality: quality)
    }

    /// Formats an estimated encoded byte count in B, KB, or MB.
    static func formatEstimatedFileSize(byteCount: Int) -> String {
        SnapshotPreviewPolicy.formatEstimatedFileSize(byteCount: byteCount)
    }

    /// Lightweight RFC-style email validation for `SendPostcard` recipients.
    static func isValidEmail(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return false }
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let domain = parts[1]
        guard domain.contains("."), !domain.hasPrefix("."), !domain.hasSuffix(".") else {
            return false
        }
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count >= 2 && labels.allSatisfy { !$0.isEmpty }
    }

    /// Resolves preset or custom target dimensions (`Screen` uses the frozen viewport size,
    /// clamped to at least 1×1; `Custom` clamps both axes to `32...6016`).
    static func computeTargetDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        resolution: SnapshotPreviewPolicy.Resolution,
        customDimensions: SnapshotPreviewPolicy.Dimensions? = nil
    ) -> SnapshotPreviewPolicy.Dimensions {
        SnapshotPreviewPolicy.targetDimensions(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            resolution: resolution,
            customDimensions: customDimensions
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

    /// Computes power-of-two `<= 1024×1024` upload dimensions for a preset or custom size
    /// while preserving the target aspect ratio as closely as possible.
    static func computeUploadDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        resolution: SnapshotPreviewPolicy.Resolution,
        customDimensions: SnapshotPreviewPolicy.Dimensions? = nil,
        maxDimension: Int = slMaxTextureDimension
    ) -> SnapshotPreviewPolicy.Dimensions {
        SnapshotPreviewPolicy.j2kUploadDimensions(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            resolution: resolution,
            customDimensions: customDimensions,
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
    static let llsdXmlContentType = LlsdXmlCodec.llsdXmlContentType
    static let octetStreamContentType = LlsdXmlCodec.octetStreamContentType

    private static let mapParseOptions = LlsdXmlCodec.MapParseOptions(
        trimValues: false,
        storeEmptyStringForUndef: true,
        preserveNonEmptyOnDuplicateKey: false,
        includeBinaryScalarTag: false
    )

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
        LlsdXmlCodec.encodeNewFileAgentInventoryQuote(
            folderId: folderId,
            name: name,
            description: description,
            assetType: assetType,
            inventoryType: inventoryType,
            expectedUploadCost: expectedUploadCost,
            nextOwnerMask: nextOwnerMask,
            everyoneMask: everyoneMask,
            groupMask: groupMask
        )
    }

    static func parseQuoteResponse(
        _ data: Data,
        allowInsecureLocalHttp: Bool = false
    ) -> Result<SnapshotQuoteServerResponse, SnapshotUploadError> {
        guard let map = LlsdXmlCodec.parseTopLevelMap(data, options: mapParseOptions) else {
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
        let price = LlsdXmlCodec.parseIntValue(map["upload_price"]) ?? 0
        return .success(SnapshotQuoteServerResponse(uploaderURL: uploaderURL, uploadPrice: max(price, 0)))
    }

    static func parseConfirmResponse(
        _ data: Data
    ) -> Result<SnapshotConfirmServerResponse, SnapshotUploadError> {
        guard let map = LlsdXmlCodec.parseTopLevelMap(data, options: mapParseOptions) else {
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

    static func encodeProfileFeedRequest(
        caption: String,
        description: String,
        imageFormat: SnapshotPreviewPolicy.LocalFormat = .jpeg,
        imageBytes: Data
    ) -> Data {
        let escapedCaption = xmlEscape(caption)
        let escapedDescription = xmlEscape(description)
        let escapedMime = xmlEscape(imageFormat.mimeType)
        let base64Payload = imageBytes.base64EncodedString()
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        <key>caption</key><string>\(escapedCaption)</string>\
        <key>description</key><string>\(escapedDescription)</string>\
        <key>content_type</key><string>\(escapedMime)</string>\
        <key>image</key><binary encoding="base64">\(base64Payload)</binary>\
        </map></llsd>
        """
        return Data(xml.utf8)
    }

    static func parseProfileFeedResponse(
        _ data: Data
    ) -> Result<SnapshotShareServerResponse, SnapshotUploadError> {
        if data.isEmpty {
            return .success(
                SnapshotShareServerResponse(
                    statusMessage: "Posted snapshot to Profile Feed.",
                    referenceID: nil
                )
            )
        }
        guard let map = LlsdXmlCodec.parseTopLevelMap(data, options: mapParseOptions) else {
            return .failure(.malformedResponse("Unable to parse Profile Feed LLSD response."))
        }
        let state = (map["state"] ?? "").lowercased()
        if state == "error" || map["error"] != nil {
            let message = map["message"] ?? map["error"] ?? ""
            return .failure(.serverError(message))
        }
        let referenceID = map["post_id"] ?? map["snapshot_id"] ?? map["id"]
        let message = map["message"].flatMap { $0.isEmpty ? nil : $0 }
            ?? "Posted snapshot to Profile Feed."
        return .success(
            SnapshotShareServerResponse(
                statusMessage: message,
                referenceID: referenceID?.isEmpty == true ? nil : referenceID
            )
        )
    }

    static func encodeSendPostcardRequest(
        to recipientEmail: String,
        subject: String,
        message: String,
        senderName: String,
        position: (Double, Double, Double) = (0, 0, 0),
        imageBytes: Data? = nil
    ) -> Data {
        let escapedTo = xmlEscape(recipientEmail.trimmingCharacters(in: .whitespacesAndNewlines))
        let escapedSubject = xmlEscape(subject)
        let escapedMessage = xmlEscape(message)
        let escapedSender = xmlEscape(senderName)
        let imageEntry: String
        if let imageBytes, !imageBytes.isEmpty {
            imageEntry = "<key>image</key><binary encoding=\"base64\">\(imageBytes.base64EncodedString())</binary>"
        } else {
            imageEntry = ""
        }
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        <key>msg</key><string>\(escapedMessage)</string>\
        <key>name</key><string>\(escapedSender)</string>\
        <key>pos-global</key><array><real>\(position.0)</real><real>\(position.1)</real><real>\(position.2)</real></array>\
        <key>subject</key><string>\(escapedSubject)</string>\
        <key>to</key><string>\(escapedTo)</string>\
        \(imageEntry)\
        </map></llsd>
        """
        return Data(xml.utf8)
    }

    static func parseSendPostcardResponse(
        _ data: Data,
        allowInsecureLocalHttp: Bool = false
    ) -> Result<SnapshotPostcardServerResponse, SnapshotUploadError> {
        if data.isEmpty {
            return .success(
                .completed(
                    SnapshotShareServerResponse(
                        statusMessage: "Postcard sent.",
                        referenceID: nil
                    )
                )
            )
        }
        guard let map = LlsdXmlCodec.parseTopLevelMap(data, options: mapParseOptions) else {
            return .failure(.malformedResponse("Unable to parse SendPostcard LLSD response."))
        }
        let state = (map["state"] ?? "").lowercased()
        if state == "error" || map["error"] != nil {
            let message = map["message"] ?? map["error"] ?? ""
            return .failure(.serverError(message))
        }
        if let uploaderString = map["uploader"], !uploaderString.isEmpty {
            guard let uploaderURL = URL(string: uploaderString),
                  isAllowedUploadURL(uploaderURL, allowInsecureLocalHttp: allowInsecureLocalHttp) else {
                return .failure(.invalidUploaderURL)
            }
            return .success(.requiresUpload(uploaderURL: uploaderURL))
        }
        let message = map["message"].flatMap { $0.isEmpty ? nil : $0 } ?? "Postcard sent."
        let referenceID = map["postcard_id"] ?? map["id"]
        return .success(
            .completed(
                SnapshotShareServerResponse(
                    statusMessage: message,
                    referenceID: referenceID?.isEmpty == true ? nil : referenceID
                )
            )
        )
    }

    static func xmlEscape(_ text: String) -> String {
        LlsdXmlCodec.xmlEscape(text)
    }

    static func isAllowedUploadURL(_ url: URL, allowInsecureLocalHttp: Bool) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else {
            return false
        }
        if scheme == "https" { return true }
        if scheme == "http" && allowInsecureLocalHttp { return true }
        return false
    }
}

// MARK: - Snapshot Preview State Machine

/// Pure-Swift, unit-testable state machine for the Phototools Snapshot Preview
/// sheet: owns framing/preset/format/metadata edits, two-step quote/confirm
/// upload gating, stale-quote invalidation, and disconnect reset.
struct SnapshotPreviewState: Equatable {
    private(set) var resolution: SnapshotPreviewPolicy.Resolution
    private(set) var customWidth: Int
    private(set) var customHeight: Int
    private(set) var constrainProportions: Bool
    private(set) var lockedAspectRatio: Double
    private(set) var localFormat: SnapshotPreviewPolicy.LocalFormat
    private(set) var jpegQuality: Int
    private(set) var estimatedFileSizeBytes: Int?
    private(set) var filter: SnapshotPreviewPolicy.ImageFilter
    private(set) var framingMode: SnapshotPreviewPolicy.FramingMode
    private(set) var name: String
    private(set) var description: String
    private(set) var hideHudBeforeCapture: Bool
    private(set) var hideInterfaceBeforeCapture: Bool
    private(set) var freezeFrame: Bool
    private(set) var autoRefresh: Bool
    private(set) var destination: SnapshotPreviewPolicy.Destination
    private(set) var sourceDimensions: SnapshotPreviewPolicy.Dimensions
    private(set) var isConnected: Bool
    private(set) var uploadCapabilityURL: String?
    private(set) var profileFeedCapabilityURL: String?
    private(set) var sendPostcardCapabilityURL: String?
    private(set) var postcardRecipientEmail: String
    private(set) var postcardSubject: String
    private(set) var postcardMessage: String
    private(set) var uploadGate: SnapshotPreviewUploadGate
    private(set) var pendingQuote: SnapshotUploadQuote?
    private(set) var localSaveStatus: SnapshotLocalSaveStatus
    private(set) var shareSubmissionStatus: SnapshotShareSubmissionStatus

    init(
        sourceDimensions: SnapshotPreviewPolicy.Dimensions,
        isConnected: Bool,
        uploadCapabilityURL: String?,
        profileFeedCapabilityURL: String? = nil,
        sendPostcardCapabilityURL: String? = nil,
        resolution: SnapshotPreviewPolicy.Resolution = .screen,
        customWidth: Int? = nil,
        customHeight: Int? = nil,
        constrainProportions: Bool = true,
        localFormat: SnapshotPreviewPolicy.LocalFormat = .jpeg,
        jpegQuality: Int = SnapshotPreviewPolicy.defaultJpegQuality,
        filter: SnapshotPreviewPolicy.ImageFilter = .none,
        framingMode: SnapshotPreviewPolicy.FramingMode = .crop,
        hideHudBeforeCapture: Bool = false,
        hideInterfaceBeforeCapture: Bool = false,
        freezeFrame: Bool = true,
        autoRefresh: Bool = false,
        destination: SnapshotPreviewPolicy.Destination = .photoAlbum,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) {
        let safeSource = SnapshotPreviewPolicy.Dimensions(
            width: max(sourceDimensions.width, 1),
            height: max(sourceDimensions.height, 1)
        )
        let resolvedCustomWidth = SnapshotCaptureLogic.clampCustomDimension(customWidth ?? safeSource.width)
        let resolvedCustomHeight = SnapshotCaptureLogic.clampCustomDimension(customHeight ?? safeSource.height)
        self.resolution = resolution
        self.customWidth = resolvedCustomWidth
        self.customHeight = resolvedCustomHeight
        self.constrainProportions = constrainProportions
        self.lockedAspectRatio = Double(resolvedCustomWidth) / Double(max(resolvedCustomHeight, 1))
        self.localFormat = localFormat
        self.jpegQuality = SnapshotCaptureLogic.clampJpegQuality(jpegQuality)
        self.estimatedFileSizeBytes = nil
        self.filter = filter
        self.framingMode = framingMode
        let defaultName = SnapshotCaptureLogic.defaultSnapshotName(now: now, timeZone: timeZone)
        self.name = defaultName
        self.description = SnapshotPreviewPolicy.defaultDescription
        self.hideHudBeforeCapture = hideHudBeforeCapture
        self.hideInterfaceBeforeCapture = hideInterfaceBeforeCapture
        self.freezeFrame = freezeFrame
        self.autoRefresh = autoRefresh
        self.destination = destination
        self.sourceDimensions = safeSource
        self.isConnected = isConnected
        self.uploadCapabilityURL = uploadCapabilityURL
        self.profileFeedCapabilityURL = profileFeedCapabilityURL
        self.sendPostcardCapabilityURL = sendPostcardCapabilityURL
        self.postcardRecipientEmail = ""
        self.postcardSubject = defaultName
        self.postcardMessage = SnapshotPreviewPolicy.defaultDescription
        self.uploadGate = SnapshotPreviewUploadGate()
        self.pendingQuote = nil
        self.localSaveStatus = .idle
        self.shareSubmissionStatus = .idle
    }

    // MARK: - Derived Properties

    var customDimensions: SnapshotPreviewPolicy.Dimensions {
        SnapshotPreviewPolicy.Dimensions(width: customWidth, height: customHeight)
    }

    var capabilities: SnapshotPreviewPolicy.CapabilityEndpoints {
        SnapshotPreviewPolicy.CapabilityEndpoints(
            uploadCapabilityURL: uploadCapabilityURL,
            profileFeedCapabilityURL: profileFeedCapabilityURL,
            sendPostcardCapabilityURL: sendPostcardCapabilityURL
        )
    }

    var canUpload: Bool {
        SnapshotPreviewPolicy.canUpload(
            isConnected: isConnected,
            capabilityURL: uploadCapabilityURL
        )
    }

    func destinationAvailability(
        for target: SnapshotPreviewPolicy.Destination
    ) -> SnapshotPreviewPolicy.DestinationAvailability {
        SnapshotPreviewPolicy.availability(
            for: target,
            isConnected: isConnected,
            capabilities: capabilities
        )
    }

    var selectedDestinationAvailability: SnapshotPreviewPolicy.DestinationAvailability {
        destinationAvailability(for: destination)
    }

    var canSubmitPostcard: Bool {
        destinationAvailability(for: .postcardEmail).isAvailable
            && SnapshotCaptureLogic.isValidEmail(postcardRecipientEmail)
    }

    var isSubmittingShare: Bool {
        if case .submitting = shareSubmissionStatus { return true }
        return false
    }

    var canDismiss: Bool {
        uploadGate.canDismiss && !isSubmittingShare
    }

    var isBusy: Bool {
        uploadGate.isBusy || isSubmittingShare
    }

    var targetDimensions: SnapshotPreviewPolicy.Dimensions {
        SnapshotCaptureLogic.computeTargetDimensions(
            sourceWidth: sourceDimensions.width,
            sourceHeight: sourceDimensions.height,
            resolution: resolution,
            customDimensions: customDimensions
        )
    }

    var uploadDimensions: SnapshotPreviewPolicy.Dimensions {
        SnapshotCaptureLogic.computeUploadDimensions(
            sourceWidth: sourceDimensions.width,
            sourceHeight: sourceDimensions.height,
            resolution: resolution,
            customDimensions: customDimensions
        )
    }

    var estimatedFileSizeText: String {
        guard let bytes = estimatedFileSizeBytes else {
            return SnapshotPreviewPolicy.calculatingSizeText
        }
        return SnapshotCaptureLogic.formatEstimatedFileSize(byteCount: bytes)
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
        switch destination {
        case .localSave:
            return SnapshotPreviewPolicy.Destination.localSave.label
        case .photoAlbum:
            return SnapshotPreviewPolicy.primaryButtonTitle(state: uploadGate.state)
        case .profileFeed:
            return isSubmittingShare ? "Posting to Profile Feed…" : SnapshotPreviewPolicy.profileFeedActionLabel
        case .postcardEmail:
            return isSubmittingShare ? "Sending Postcard…" : SnapshotPreviewPolicy.postcardActionLabel
        case .shareSheet:
            return SnapshotPreviewPolicy.shareSheetActionLabel
        }
    }

    var inlineNotice: String? {
        if let reason = selectedDestinationAvailability.unavailableReason {
            return reason
        }
        if !isConnected, destination == .profileFeed || destination == .postcardEmail {
            return SnapshotPreviewPolicy.offlineDestinationMessage
        }
        return nil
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
        estimatedFileSizeBytes = nil
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func updateCustomWidth(_ rawWidth: Int) -> Bool {
        let clampedWidth = SnapshotCaptureLogic.clampCustomDimension(rawWidth)
        let nextHeight: Int
        if constrainProportions {
            nextHeight = SnapshotCaptureLogic.aspectLockedHeight(
                forWidth: clampedWidth,
                aspectRatio: lockedAspectRatio
            )
        } else {
            nextHeight = customHeight
        }
        guard clampedWidth != customWidth || nextHeight != customHeight else { return false }
        customWidth = clampedWidth
        customHeight = nextHeight
        if !constrainProportions {
            lockedAspectRatio = Double(customWidth) / Double(max(customHeight, 1))
        }
        estimatedFileSizeBytes = nil
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func updateCustomHeight(_ rawHeight: Int) -> Bool {
        let clampedHeight = SnapshotCaptureLogic.clampCustomDimension(rawHeight)
        let nextWidth: Int
        if constrainProportions {
            nextWidth = SnapshotCaptureLogic.aspectLockedWidth(
                forHeight: clampedHeight,
                aspectRatio: lockedAspectRatio
            )
        } else {
            nextWidth = customWidth
        }
        guard nextWidth != customWidth || clampedHeight != customHeight else { return false }
        customWidth = nextWidth
        customHeight = clampedHeight
        if !constrainProportions {
            lockedAspectRatio = Double(customWidth) / Double(max(customHeight, 1))
        }
        estimatedFileSizeBytes = nil
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func setConstrainProportions(_ locked: Bool) -> Bool {
        guard locked != constrainProportions else { return false }
        constrainProportions = locked
        if locked {
            lockedAspectRatio = Double(customWidth) / Double(max(customHeight, 1))
        }
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func selectFramingMode(_ next: SnapshotPreviewPolicy.FramingMode) -> Bool {
        guard next != framingMode else { return false }
        framingMode = next
        estimatedFileSizeBytes = nil
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func selectLocalFormat(_ next: SnapshotPreviewPolicy.LocalFormat) -> Bool {
        guard next != localFormat else { return false }
        localFormat = next
        estimatedFileSizeBytes = nil
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func updateJpegQuality(_ rawQuality: Int) -> Bool {
        let clamped = SnapshotCaptureLogic.clampJpegQuality(rawQuality)
        guard clamped != jpegQuality else { return false }
        jpegQuality = clamped
        estimatedFileSizeBytes = nil
        return true
    }

    mutating func setEstimatedFileSizeBytes(_ bytes: Int?) {
        estimatedFileSizeBytes = bytes.map { max($0, 0) }
    }

    @discardableResult
    mutating func selectFilter(_ next: SnapshotPreviewPolicy.ImageFilter) -> Bool {
        guard next != filter else { return false }
        filter = next
        estimatedFileSizeBytes = nil
        return invalidatePendingQuote()
    }

    mutating func selectDestination(_ next: SnapshotPreviewPolicy.Destination) {
        guard next != destination else { return }
        destination = next
        shareSubmissionStatus = .idle
    }

    mutating func updatePostcardRecipientEmail(_ raw: String) {
        postcardRecipientEmail = String(raw.prefix(254))
    }

    mutating func updatePostcardSubject(_ raw: String) {
        postcardSubject = SnapshotCaptureLogic.clampName(raw)
    }

    mutating func updatePostcardMessage(_ raw: String) {
        postcardMessage = SnapshotCaptureLogic.clampDescription(raw)
    }

    mutating func setShareSubmissionStatus(_ status: SnapshotShareSubmissionStatus) {
        shareSubmissionStatus = status
    }

    mutating func setHideHudBeforeCapture(_ hide: Bool) {
        hideHudBeforeCapture = hide
    }

    mutating func setHideInterfaceBeforeCapture(_ hide: Bool) {
        hideInterfaceBeforeCapture = hide
    }

    mutating func setFreezeFrame(_ frozen: Bool) {
        freezeFrame = frozen
    }

    mutating func setAutoRefresh(_ enabled: Bool) {
        autoRefresh = enabled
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
        estimatedFileSizeBytes = nil
        invalidatePendingQuote()
        localSaveStatus = .idle
        shareSubmissionStatus = .idle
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

    mutating func updateCapabilities(
        isConnected: Bool,
        uploadCapabilityURL: String?,
        profileFeedCapabilityURL: String?,
        sendPostcardCapabilityURL: String?
    ) {
        self.isConnected = isConnected
        self.uploadCapabilityURL = uploadCapabilityURL
        self.profileFeedCapabilityURL = profileFeedCapabilityURL
        self.sendPostcardCapabilityURL = sendPostcardCapabilityURL
        if !canUpload {
            invalidatePendingQuote()
        }
    }

    /// Clean state reset on disconnect or logout: clears connection, capabilities,
    /// pending quote, upload gate, and status banners.
    mutating func resetForDisconnect() {
        isConnected = false
        uploadCapabilityURL = nil
        profileFeedCapabilityURL = nil
        sendPostcardCapabilityURL = nil
        pendingQuote = nil
        uploadGate = SnapshotPreviewUploadGate()
        localSaveStatus = .idle
        shareSubmissionStatus = .idle
    }
}

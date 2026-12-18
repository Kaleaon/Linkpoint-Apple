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

/// Profile Feed upload progress for the Snapshot Preview sheet (`L$0`).
enum SnapshotProfileFeedStatus: Equatable {
    case idle
    case uploading
    case posted(String)
    case failed(String)
}

/// Request parameters for native offscreen 3D rendering at target pixel dimensions.
struct SnapshotOffscreenCaptureRequest: Equatable {
    let width: Int
    let height: Int
    let includeHuds: Bool
    let includeNameTags: Bool
    let optedOutAvatarLocalIds: Set<Int64>
    let mutedAvatarLocalIds: Set<Int64>
    let maxAllowedDimension: Int

    init(
        width: Int,
        height: Int,
        includeHuds: Bool = false,
        includeNameTags: Bool = false,
        optedOutAvatarLocalIds: Set<Int64> = [],
        mutedAvatarLocalIds: Set<Int64> = [],
        maxAllowedDimension: Int = SnapshotPreviewPolicy.maxCustomDimension
    ) {
        let clamped = SnapshotPreviewPolicy.clampCustomDimensions(
            width: width,
            height: height,
            maxDimension: maxAllowedDimension
        )
        self.width = clamped.width
        self.height = clamped.height
        self.includeHuds = includeHuds
        self.includeNameTags = includeNameTags
        self.optedOutAvatarLocalIds = optedOutAvatarLocalIds
        self.mutedAvatarLocalIds = mutedAvatarLocalIds
        self.maxAllowedDimension = maxAllowedDimension
    }
}

/// Raw RGBA8 pixel buffer produced by an offscreen 3D render pass.
struct SnapshotOffscreenFrame: Equatable {
    let rgbaPixels: Data
    let width: Int
    let height: Int

    var expectedByteCount: Int {
        width * height * 4
    }

    var isValid: Bool {
        width > 0 && height > 0 && rgbaPixels.count >= expectedByteCount
    }
}

/// Pure-Swift recording-consent evaluator enforced during every snapshot capture.
enum SnapshotRecordingConsentEvaluator {
    /// Resolves avatar render mode during snapshot capture:
    /// muted -> hidden; non-self opted-out -> silhouette; self -> live decision.
    static func avatarRenderDecision(
        liveDecision: LiveRenderDecision = .full,
        recordingConsent: Bool?,
        isSelf: Bool,
        isMuted: Bool
    ) -> LiveRenderDecision {
        captureRenderDecision(
            live: liveDecision,
            recordingConsent: recordingConsent,
            isSelf: isSelf,
            isMuted: isMuted,
            isCapturing: true
        )
    }

    /// True if an avatar's name tag should be shown in the captured frame.
    /// Opted-out non-self avatars are always suppressed even when `includeNameTags` is true.
    static func shouldShowNameTagInCapture(
        includeNameTags: Bool,
        recordingConsent: Bool?,
        isSelf: Bool,
        isMuted: Bool = false
    ) -> Bool {
        guard includeNameTags, !isMuted else { return false }
        return !isNameTagHiddenInCapture(
            recordingConsent: recordingConsent,
            isSelf: isSelf,
            isCapturing: true
        )
    }
}

/// Validated Profile Feed snapshot post request (`L$0`, authenticated HTTPS).
struct SnapshotProfileFeedRequest: Equatable {
    let endpointURL: URL
    let imageData: Data
    let format: SnapshotPreviewPolicy.LocalFormat
    let caption: String
    let location: SnapshotPreviewPolicy.ProfileFeedLocation?
}

/// Parsed response from a Second Life Profile Feed upload.
struct SnapshotProfileFeedResponse: Equatable {
    let postID: String?
    let feedURL: URL?
    let message: String
}

/// Typed errors surfaced during Second Life Profile Feed snapshot upload.
enum SnapshotProfileFeedError: Error, LocalizedError, Equatable {
    case notConnected
    case missingWebProfileSession
    case invalidEndpointURL
    case emptyImagePayload
    case httpStatus(Int)
    case authenticationRequired
    case serverError(String)
    case malformedResponse(String)

    var errorDescription: String? {
        switch self {
        case .notConnected, .missingWebProfileSession:
            return SnapshotPreviewPolicy.profileFeedUnavailableMessage
        case .invalidEndpointURL:
            return "The grid returned an invalid Profile Feed upload URL."
        case .emptyImagePayload:
            return "Unable to encode snapshot image for Profile Feed."
        case .authenticationRequired:
            return "Web Profile authentication expired. Sign in again to post to your Profile Feed."
        case .httpStatus(let code):
            return "Profile Feed upload failed with HTTP \(code)."
        case .serverError(let message):
            return message.isEmpty ? "The Profile Feed service rejected the snapshot." : message
        case .malformedResponse(let detail):
            return "Unexpected Profile Feed response: \(detail)"
        }
    }
}

/// Pure-Swift validator, multipart/form-data encoder, and response parser for
/// Second Life Web Profile Feed (`LLWebProfile::uploadImage`) snapshot posts.
enum SnapshotProfileFeedCodec {
    static func resolveEndpointURL(from capabilities: [String: String]) -> String? {
        for key in SnapshotPreviewPolicy.webProfileCapabilityKeys {
            if let raw = capabilities[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty {
                return raw
            }
        }
        return nil
    }

    static func validateRequest(
        isConnected: Bool,
        endpointURLString: String?,
        imageData: Data,
        format: SnapshotPreviewPolicy.LocalFormat,
        caption: String,
        includeLocation: Bool,
        location: SnapshotPreviewPolicy.ProfileFeedLocation?,
        allowInsecureLocalHttp: Bool = false
    ) -> Result<SnapshotProfileFeedRequest, SnapshotProfileFeedError> {
        guard isConnected else {
            return .failure(.notConnected)
        }
        let trimmedEndpoint = (endpointURLString ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEndpoint.isEmpty else {
            return .failure(.missingWebProfileSession)
        }
        guard let url = URL(string: trimmedEndpoint),
              SnapshotLlsdCodec.isAllowedUploadURL(url, allowInsecureLocalHttp: allowInsecureLocalHttp) else {
            return .failure(.invalidEndpointURL)
        }
        guard !imageData.isEmpty else {
            return .failure(.emptyImagePayload)
        }
        let sanitizedCaption = SnapshotPreviewPolicy.cleanProfileFeedCaption(caption)
        let resolvedLocation: SnapshotPreviewPolicy.ProfileFeedLocation?
        if includeLocation, let location, location.isValid {
            resolvedLocation = location
        } else {
            resolvedLocation = nil
        }
        return .success(
            SnapshotProfileFeedRequest(
                endpointURL: url,
                imageData: imageData,
                format: format,
                caption: sanitizedCaption,
                location: resolvedLocation
            )
        )
    }

    static func encodeMultipartBody(
        request: SnapshotProfileFeedRequest,
        boundary: String
    ) -> Data {
        var body = Data()
        func appendText(_ text: String) {
            body.append(Data(text.utf8))
        }
        func appendField(name: String, value: String) {
            appendText("--\(boundary)\r\n")
            appendText("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            appendText("\(value)\r\n")
        }

        appendField(name: "caption", value: request.caption)
        if let location = request.location {
            appendField(name: "include_location", value: "true")
            appendField(name: "region", value: location.regionName)
            appendField(name: "x", value: "\(location.x)")
            appendField(name: "y", value: "\(location.y)")
            appendField(name: "z", value: "\(location.z)")
            if let parcelName = location.parcelName {
                appendField(name: "parcel_name", value: parcelName)
            }
            if let slurl = location.slurl {
                appendField(name: "location_url", value: slurl)
            }
        } else {
            appendField(name: "include_location", value: "false")
        }

        appendText("--\(boundary)\r\n")
        appendText(
            "Content-Disposition: form-data; name=\"image\"; filename=\"snapshot.\(request.format.fileExtension)\"\r\n"
        )
        appendText("Content-Type: \(request.format.mimeType)\r\n\r\n")
        body.append(request.imageData)
        appendText("\r\n--\(boundary)--\r\n")
        return body
    }

    static func parseResponse(
        statusCode: Int,
        data: Data
    ) -> Result<SnapshotProfileFeedResponse, SnapshotProfileFeedError> {
        if statusCode == 401 || statusCode == 403 {
            return .failure(.authenticationRequired)
        }
        guard (200 ... 299).contains(statusCode) else {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = (json["error"] as? String) ?? (json["message"] as? String),
               !err.isEmpty {
                return .failure(.serverError(err))
            }
            return .failure(.httpStatus(statusCode))
        }
        if data.isEmpty {
            return .success(
                SnapshotProfileFeedResponse(
                    postID: nil,
                    feedURL: nil,
                    message: "Posted snapshot to your Second Life Profile Feed (L$0)."
                )
            )
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let success = json["success"] as? Bool, !success {
                let err = (json["error"] as? String) ?? (json["message"] as? String) ?? ""
                return .failure(.serverError(err))
            }
            let postID = (json["id"] as? String) ?? (json["post_id"] as? String)
            let feedURL = ((json["url"] as? String) ?? (json["feed_url"] as? String)).flatMap(URL.init(string:))
            return .success(
                SnapshotProfileFeedResponse(
                    postID: postID,
                    feedURL: feedURL,
                    message: "Posted snapshot to your Second Life Profile Feed (L$0)."
                )
            )
        }
        return .success(
            SnapshotProfileFeedResponse(
                postID: nil,
                feedURL: nil,
                message: "Posted snapshot to your Second Life Profile Feed (L$0)."
            )
        )
    }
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

    /// Computes power-of-two `<= 1024×1024` upload dimensions for an explicit target size
    /// (including custom high-resolution dimensions).
    static func computeUploadDimensions(
        targetDimensions: SnapshotPreviewPolicy.Dimensions,
        maxDimension: Int = slMaxTextureDimension
    ) -> SnapshotPreviewPolicy.Dimensions {
        SnapshotPreviewPolicy.j2kUploadDimensions(
            targetDimensions: targetDimensions,
            maxDimension: maxDimension
        )
    }

    /// Resolves effective target dimensions (preset or custom clamped to safe GPU/thermal bounds).
    static func computeEffectiveTargetDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        resolution: SnapshotPreviewPolicy.Resolution,
        useCustomDimensions: Bool,
        customWidth: Int,
        customHeight: Int,
        maxOffscreenDimension: Int = SnapshotPreviewPolicy.maxCustomDimension
    ) -> SnapshotPreviewPolicy.Dimensions {
        if useCustomDimensions {
            return SnapshotPreviewPolicy.clampCustomDimensions(
                width: customWidth,
                height: customHeight,
                maxDimension: maxOffscreenDimension
            )
        }
        return computeTargetDimensions(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            resolution: resolution
        )
    }

    /// True when the requested output requires offscreen 3D rendering rather than
    /// reusing the frozen viewport frame (e.g., pure 3D capture at custom or larger-than-screen dimensions).
    static func shouldRenderOffscreen(
        sourceDimensions: SnapshotPreviewPolicy.Dimensions,
        targetDimensions: SnapshotPreviewPolicy.Dimensions,
        visibilityOptions: SnapshotPreviewPolicy.CaptureVisibilityOptions
    ) -> Bool {
        guard visibilityOptions.canUsePureOffscreenCapture else { return false }
        return targetDimensions.width > sourceDimensions.width
            || targetDimensions.height > sourceDimensions.height
            || targetDimensions.width != sourceDimensions.width
            || targetDimensions.height != sourceDimensions.height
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
    private(set) var destination: SnapshotPreviewPolicy.Destination
    private(set) var resolution: SnapshotPreviewPolicy.Resolution
    private(set) var useCustomDimensions: Bool
    private(set) var customWidth: Int
    private(set) var customHeight: Int
    private(set) var lockAspectRatio: Bool
    private(set) var lockedAspectRatio: Double
    private(set) var maxOffscreenDimension: Int
    private(set) var localFormat: SnapshotPreviewPolicy.LocalFormat
    private(set) var framingMode: SnapshotPreviewPolicy.FramingMode
    private(set) var name: String
    private(set) var description: String
    private(set) var profileFeedCaption: String
    private(set) var includeLocationInProfileFeed: Bool
    private(set) var locationMetadata: SnapshotPreviewPolicy.ProfileFeedLocation?
    private(set) var visibilityOptions: SnapshotPreviewPolicy.CaptureVisibilityOptions
    private(set) var hideHudBeforeCapture: Bool
    private(set) var sourceDimensions: SnapshotPreviewPolicy.Dimensions
    private(set) var isConnected: Bool
    private(set) var uploadCapabilityURL: String?
    private(set) var webProfileCapabilityURL: String?
    private(set) var uploadGate: SnapshotPreviewUploadGate
    private(set) var pendingQuote: SnapshotUploadQuote?
    private(set) var localSaveStatus: SnapshotLocalSaveStatus
    private(set) var profileFeedStatus: SnapshotProfileFeedStatus

    init(
        sourceDimensions: SnapshotPreviewPolicy.Dimensions,
        isConnected: Bool,
        uploadCapabilityURL: String?,
        webProfileCapabilityURL: String? = nil,
        locationMetadata: SnapshotPreviewPolicy.ProfileFeedLocation? = nil,
        destination: SnapshotPreviewPolicy.Destination = .photoAlbum,
        resolution: SnapshotPreviewPolicy.Resolution = .screen,
        localFormat: SnapshotPreviewPolicy.LocalFormat = .jpeg,
        framingMode: SnapshotPreviewPolicy.FramingMode = .crop,
        hideHudBeforeCapture: Bool = false,
        visibilityOptions: SnapshotPreviewPolicy.CaptureVisibilityOptions? = nil,
        maxOffscreenDimension: Int = SnapshotPreviewPolicy.maxCustomDimension,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) {
        let safeSource = SnapshotPreviewPolicy.Dimensions(
            width: max(sourceDimensions.width, 1),
            height: max(sourceDimensions.height, 1)
        )
        let safeMaxOffscreen = SnapshotPreviewPolicy.clampCustomDimension(maxOffscreenDimension)
        let initialTarget = SnapshotCaptureLogic.computeTargetDimensions(
            sourceWidth: safeSource.width,
            sourceHeight: safeSource.height,
            resolution: resolution
        )
        let clampedCustom = SnapshotPreviewPolicy.clampCustomDimensions(
            width: initialTarget.width,
            height: initialTarget.height,
            maxDimension: safeMaxOffscreen
        )
        self.destination = destination
        self.resolution = resolution
        self.useCustomDimensions = false
        self.customWidth = clampedCustom.width
        self.customHeight = clampedCustom.height
        self.lockAspectRatio = true
        self.lockedAspectRatio = Double(clampedCustom.width) / Double(max(clampedCustom.height, 1))
        self.maxOffscreenDimension = safeMaxOffscreen
        self.localFormat = localFormat
        self.framingMode = framingMode
        self.name = SnapshotCaptureLogic.defaultSnapshotName(now: now, timeZone: timeZone)
        self.description = SnapshotPreviewPolicy.defaultDescription
        self.profileFeedCaption = ""
        self.locationMetadata = locationMetadata
        self.includeLocationInProfileFeed = locationMetadata?.isValid == true
        self.visibilityOptions = visibilityOptions
            ?? SnapshotPreviewPolicy.CaptureVisibilityOptions(hideHudBeforeCapture: hideHudBeforeCapture)
        self.hideHudBeforeCapture = hideHudBeforeCapture
        self.sourceDimensions = safeSource
        self.isConnected = isConnected
        self.uploadCapabilityURL = uploadCapabilityURL
        self.webProfileCapabilityURL = webProfileCapabilityURL
        self.uploadGate = SnapshotPreviewUploadGate()
        self.pendingQuote = nil
        self.localSaveStatus = .idle
        self.profileFeedStatus = .idle
    }

    // MARK: - Derived Properties

    var canUpload: Bool {
        SnapshotPreviewPolicy.canUpload(
            isConnected: isConnected,
            capabilityURL: uploadCapabilityURL
        )
    }

    var canPostToProfileFeed: Bool {
        SnapshotPreviewPolicy.canPostToProfileFeed(
            isConnected: isConnected,
            webProfileCapabilityURL: webProfileCapabilityURL
        )
    }

    var canDismiss: Bool {
        uploadGate.canDismiss && profileFeedStatus != .uploading
    }

    var isBusy: Bool {
        uploadGate.isBusy || profileFeedStatus == .uploading
    }

    var targetDimensions: SnapshotPreviewPolicy.Dimensions {
        SnapshotCaptureLogic.computeEffectiveTargetDimensions(
            sourceWidth: sourceDimensions.width,
            sourceHeight: sourceDimensions.height,
            resolution: resolution,
            useCustomDimensions: useCustomDimensions,
            customWidth: customWidth,
            customHeight: customHeight,
            maxOffscreenDimension: maxOffscreenDimension
        )
    }

    var uploadDimensions: SnapshotPreviewPolicy.Dimensions {
        SnapshotCaptureLogic.computeUploadDimensions(
            targetDimensions: targetDimensions
        )
    }

    var requiresOffscreenRender: Bool {
        SnapshotCaptureLogic.shouldRenderOffscreen(
            sourceDimensions: sourceDimensions,
            targetDimensions: targetDimensions,
            visibilityOptions: visibilityOptions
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
        SnapshotPreviewPolicy.feeText(
            destination: destination,
            state: uploadGate.state
        )
    }

    var primaryButtonTitle: String {
        switch destination {
        case .saveToPhotos:
            return localSaveStatus == .saving ? "Saving to Photos…" : "Save to Photos"
        case .profileFeed:
            return profileFeedStatus == .uploading ? "Posting to Profile Feed…" : "Post to Profile Feed (L$0)"
        case .photoAlbum:
            return SnapshotPreviewPolicy.primaryButtonTitle(state: uploadGate.state)
        }
    }

    var inlineNotice: String? {
        switch destination {
        case .saveToPhotos:
            return nil
        case .profileFeed:
            return canPostToProfileFeed ? nil : SnapshotPreviewPolicy.profileFeedUnavailableMessage
        case .photoAlbum:
            return canUpload ? nil : SnapshotPreviewPolicy.unavailableMessage
        }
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
    mutating func selectDestination(_ next: SnapshotPreviewPolicy.Destination) -> Bool {
        guard next != destination else { return false }
        destination = next
        return invalidatePendingQuote()
    }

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
    mutating func updateProfileFeedCaption(_ raw: String) -> Bool {
        let clamped = SnapshotPreviewPolicy.sanitizeProfileFeedCaption(raw)
        guard clamped != profileFeedCaption else { return false }
        profileFeedCaption = clamped
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func setIncludeLocationInProfileFeed(_ include: Bool) -> Bool {
        guard include != includeLocationInProfileFeed else { return false }
        includeLocationInProfileFeed = include
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func selectResolution(_ next: SnapshotPreviewPolicy.Resolution) -> Bool {
        guard next != resolution || useCustomDimensions else { return false }
        resolution = next
        useCustomDimensions = false
        let resolved = SnapshotCaptureLogic.computeTargetDimensions(
            sourceWidth: sourceDimensions.width,
            sourceHeight: sourceDimensions.height,
            resolution: next
        )
        let clamped = SnapshotPreviewPolicy.clampCustomDimensions(
            width: resolved.width,
            height: resolved.height,
            maxDimension: maxOffscreenDimension
        )
        customWidth = clamped.width
        customHeight = clamped.height
        lockedAspectRatio = Double(clamped.width) / Double(max(clamped.height, 1))
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func enableCustomDimensions() -> Bool {
        guard !useCustomDimensions else { return false }
        useCustomDimensions = true
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func setLockAspectRatio(_ locked: Bool) -> Bool {
        guard locked != lockAspectRatio else { return false }
        lockAspectRatio = locked
        if locked {
            lockedAspectRatio = Double(max(customWidth, 1)) / Double(max(customHeight, 1))
        }
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func updateCustomWidth(_ rawWidth: Int) -> Bool {
        let nextDims: SnapshotPreviewPolicy.Dimensions
        if lockAspectRatio {
            nextDims = SnapshotPreviewPolicy.aspectLockedDimensions(
                forWidth: rawWidth,
                aspectRatio: lockedAspectRatio,
                maxDimension: maxOffscreenDimension
            )
        } else {
            nextDims = SnapshotPreviewPolicy.Dimensions(
                width: SnapshotPreviewPolicy.clampCustomDimension(rawWidth, maxDimension: maxOffscreenDimension),
                height: SnapshotPreviewPolicy.clampCustomDimension(customHeight, maxDimension: maxOffscreenDimension)
            )
        }
        guard !useCustomDimensions || nextDims.width != customWidth || nextDims.height != customHeight else {
            return false
        }
        useCustomDimensions = true
        customWidth = nextDims.width
        customHeight = nextDims.height
        if !lockAspectRatio {
            lockedAspectRatio = Double(customWidth) / Double(max(customHeight, 1))
        }
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func updateCustomHeight(_ rawHeight: Int) -> Bool {
        let nextDims: SnapshotPreviewPolicy.Dimensions
        if lockAspectRatio {
            nextDims = SnapshotPreviewPolicy.aspectLockedDimensions(
                forHeight: rawHeight,
                aspectRatio: lockedAspectRatio,
                maxDimension: maxOffscreenDimension
            )
        } else {
            nextDims = SnapshotPreviewPolicy.Dimensions(
                width: SnapshotPreviewPolicy.clampCustomDimension(customWidth, maxDimension: maxOffscreenDimension),
                height: SnapshotPreviewPolicy.clampCustomDimension(rawHeight, maxDimension: maxOffscreenDimension)
            )
        }
        guard !useCustomDimensions || nextDims.width != customWidth || nextDims.height != customHeight else {
            return false
        }
        useCustomDimensions = true
        customWidth = nextDims.width
        customHeight = nextDims.height
        if !lockAspectRatio {
            lockedAspectRatio = Double(customWidth) / Double(max(customHeight, 1))
        }
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func updateMaxOffscreenDimension(_ cap: Int) -> Bool {
        let clampedCap = SnapshotPreviewPolicy.clampCustomDimension(cap)
        guard clampedCap != maxOffscreenDimension else { return false }
        maxOffscreenDimension = clampedCap
        let clamped = SnapshotPreviewPolicy.clampCustomDimensions(
            width: customWidth,
            height: customHeight,
            maxDimension: clampedCap
        )
        customWidth = clamped.width
        customHeight = clamped.height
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
        visibilityOptions = SnapshotPreviewPolicy.CaptureVisibilityOptions(hideHudBeforeCapture: hide)
    }

    @discardableResult
    mutating func setIncludeInterfaceUI(_ include: Bool) -> Bool {
        guard include != visibilityOptions.includeInterfaceUI else { return false }
        visibilityOptions.includeInterfaceUI = include
        hideHudBeforeCapture = !visibilityOptions.includeInterfaceUI && !visibilityOptions.includeHuds
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func setIncludeHuds(_ include: Bool) -> Bool {
        guard include != visibilityOptions.includeHuds else { return false }
        visibilityOptions.includeHuds = include
        hideHudBeforeCapture = !visibilityOptions.includeInterfaceUI && !visibilityOptions.includeHuds
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func setIncludeNameTags(_ include: Bool) -> Bool {
        guard include != visibilityOptions.includeNameTags else { return false }
        visibilityOptions.includeNameTags = include
        return invalidatePendingQuote()
    }

    mutating func setProfileFeedStatus(_ status: SnapshotProfileFeedStatus) {
        profileFeedStatus = status
    }

    mutating func updateLocationMetadata(_ location: SnapshotPreviewPolicy.ProfileFeedLocation?) {
        locationMetadata = location
        if location?.isValid != true {
            includeLocationInProfileFeed = false
        }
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

    mutating func updateConnection(
        isConnected: Bool,
        capabilityURL: String?,
        webProfileCapabilityURL: String? = nil
    ) {
        self.isConnected = isConnected
        self.uploadCapabilityURL = capabilityURL
        if let webProfileCapabilityURL {
            self.webProfileCapabilityURL = webProfileCapabilityURL
        } else if !isConnected {
            self.webProfileCapabilityURL = nil
        }
        if !canUpload {
            invalidatePendingQuote()
        }
    }

    /// Clean state reset on disconnect or logout: clears connection, capabilities,
    /// pending quote, upload gate, profile feed status, and local save banner.
    mutating func resetForDisconnect() {
        isConnected = false
        uploadCapabilityURL = nil
        webProfileCapabilityURL = nil
        pendingQuote = nil
        uploadGate = SnapshotPreviewUploadGate()
        localSaveStatus = .idle
        profileFeedStatus = .idle
    }
}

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
        case .notConnected:
            return SnapshotPreviewPolicy.offlineDestinationMessage
        case .missingWebProfileSession:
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
        let sanitizedCaption = String(
            SnapshotPreviewPolicy.cleanProfileFeedCaption(caption)
                .prefix(SnapshotPreviewPolicy.maxProfileFeedCaptionLength)
        )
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
    let landImpactWeights: MeshLandImpactWeights?

    init(
        uploaderURL: URL,
        uploadPrice: Int,
        landImpactWeights: MeshLandImpactWeights? = nil
    ) {
        self.uploaderURL = uploaderURL
        self.uploadPrice = uploadPrice
        self.landImpactWeights = landImpactWeights
    }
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
        groupMask: Int = 0,
        assetResources: MeshAssetResourcesQuote? = nil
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
            groupMask: groupMask,
            assetResources: assetResources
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
        let weights = LlsdXmlCodec.parseLandImpactWeights(from: map)
        return .success(
            SnapshotQuoteServerResponse(
                uploaderURL: uploaderURL,
                uploadPrice: max(price, 0),
                landImpactWeights: weights
            )
        )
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
        let itemID = map["new_inventory_item"].flatMap { $0.isEmpty ? nil : $0 }
        // Either id may be the surviving real one
        // when the other is masked as a sentinel
        // (Android 5d5a7f98); only a reply with
        // neither is malformed here. The caller
        // resolves the sentinel masking.
        guard !assetID.isEmpty || itemID != nil else {
            return .failure(.malformedResponse("Missing new_asset UUID in upload completion."))
        }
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
    private(set) var destination: SnapshotPreviewPolicy.Destination
    private(set) var resolution: SnapshotPreviewPolicy.Resolution
    private(set) var useCustomDimensions: Bool
    private(set) var customWidth: Int
    private(set) var customHeight: Int
    private(set) var constrainProportions: Bool
    private(set) var lockedAspectRatio: Double
    private(set) var maxOffscreenDimension: Int
    private(set) var localFormat: SnapshotPreviewPolicy.LocalFormat
    private(set) var jpegQuality: Int
    private(set) var estimatedFileSizeBytes: Int?
    private(set) var filter: SnapshotPreviewPolicy.ImageFilter
    private(set) var framingMode: SnapshotPreviewPolicy.FramingMode
    private(set) var name: String
    private(set) var description: String
    private(set) var profileFeedCaption: String
    private(set) var includeLocationInProfileFeed: Bool
    private(set) var locationMetadata: SnapshotPreviewPolicy.ProfileFeedLocation?
    private(set) var visibilityOptions: SnapshotPreviewPolicy.CaptureVisibilityOptions
    private(set) var hideHudBeforeCapture: Bool
    private(set) var hideInterfaceBeforeCapture: Bool
    private(set) var freezeFrame: Bool
    private(set) var autoRefresh: Bool
    private(set) var sourceDimensions: SnapshotPreviewPolicy.Dimensions
    private(set) var isConnected: Bool
    private(set) var uploadCapabilityURL: String?
    private(set) var webProfileCapabilityURL: String?
    private(set) var profileFeedCapabilityURL: String?
    private(set) var sendPostcardCapabilityURL: String?
    private(set) var postcardRecipientEmail: String
    private(set) var postcardSubject: String
    private(set) var postcardMessage: String
    private(set) var uploadGate: SnapshotPreviewUploadGate
    private(set) var pendingQuote: SnapshotUploadQuote?
    private(set) var localSaveStatus: SnapshotLocalSaveStatus
    private(set) var profileFeedStatus: SnapshotProfileFeedStatus
    private(set) var shareSubmissionStatus: SnapshotShareSubmissionStatus

    init(
        sourceDimensions: SnapshotPreviewPolicy.Dimensions,
        isConnected: Bool,
        uploadCapabilityURL: String?,
        webProfileCapabilityURL: String? = nil,
        profileFeedCapabilityURL: String? = nil,
        sendPostcardCapabilityURL: String? = nil,
        locationMetadata: SnapshotPreviewPolicy.ProfileFeedLocation? = nil,
        destination: SnapshotPreviewPolicy.Destination = .photoAlbum,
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
        visibilityOptions: SnapshotPreviewPolicy.CaptureVisibilityOptions? = nil,
        freezeFrame: Bool = true,
        autoRefresh: Bool = false,
        maxOffscreenDimension: Int = SnapshotPreviewPolicy.maxCustomDimension,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) {
        let safeSource = SnapshotPreviewPolicy.Dimensions(
            width: max(sourceDimensions.width, 1),
            height: max(sourceDimensions.height, 1)
        )
        let safeMaxOffscreen = SnapshotPreviewPolicy.clampCustomDimension(maxOffscreenDimension)
        let resolvedCustomWidth = SnapshotPreviewPolicy.clampCustomDimension(
            customWidth ?? safeSource.width,
            maxDimension: safeMaxOffscreen
        )
        let resolvedCustomHeight = SnapshotPreviewPolicy.clampCustomDimension(
            customHeight ?? safeSource.height,
            maxDimension: safeMaxOffscreen
        )
        self.destination = destination
        self.resolution = resolution
        self.useCustomDimensions = (resolution == .custom)
        self.customWidth = resolvedCustomWidth
        self.customHeight = resolvedCustomHeight
        self.constrainProportions = constrainProportions
        self.lockedAspectRatio = Double(resolvedCustomWidth) / Double(max(resolvedCustomHeight, 1))
        self.maxOffscreenDimension = safeMaxOffscreen
        self.localFormat = localFormat
        self.jpegQuality = SnapshotCaptureLogic.clampJpegQuality(jpegQuality)
        self.estimatedFileSizeBytes = nil
        self.filter = filter
        self.framingMode = framingMode
        let defaultName = SnapshotCaptureLogic.defaultSnapshotName(now: now, timeZone: timeZone)
        self.name = defaultName
        self.description = SnapshotPreviewPolicy.defaultDescription
        self.profileFeedCaption = ""
        self.locationMetadata = locationMetadata
        self.includeLocationInProfileFeed = locationMetadata?.isValid == true
        self.visibilityOptions = visibilityOptions
            ?? SnapshotPreviewPolicy.CaptureVisibilityOptions(
                includeInterfaceUI: !hideInterfaceBeforeCapture && !hideHudBeforeCapture,
                includeHuds: !hideHudBeforeCapture,
                includeNameTags: !hideHudBeforeCapture
            )
        self.hideHudBeforeCapture = hideHudBeforeCapture
        self.hideInterfaceBeforeCapture = hideInterfaceBeforeCapture
        self.freezeFrame = freezeFrame
        self.autoRefresh = autoRefresh
        self.sourceDimensions = safeSource
        self.isConnected = isConnected
        self.uploadCapabilityURL = uploadCapabilityURL
        self.webProfileCapabilityURL = webProfileCapabilityURL
        self.profileFeedCapabilityURL = profileFeedCapabilityURL
        self.sendPostcardCapabilityURL = sendPostcardCapabilityURL
        self.postcardRecipientEmail = ""
        self.postcardSubject = defaultName
        self.postcardMessage = SnapshotPreviewPolicy.defaultDescription
        self.uploadGate = SnapshotPreviewUploadGate()
        self.pendingQuote = nil
        self.localSaveStatus = .idle
        self.profileFeedStatus = .idle
        self.shareSubmissionStatus = .idle
    }

    init(
        sourceDimensions: SnapshotPreviewPolicy.Dimensions,
        isConnected: Bool,
        capabilities: SnapshotPreviewPolicy.CapabilityEndpoints,
        destination: SnapshotPreviewPolicy.Destination = .photoAlbum,
        resolution: SnapshotPreviewPolicy.Resolution = .screen,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) {
        self.init(
            sourceDimensions: sourceDimensions,
            isConnected: isConnected,
            uploadCapabilityURL: capabilities.uploadCapabilityURL,
            profileFeedCapabilityURL: capabilities.profileFeedCapabilityURL,
            sendPostcardCapabilityURL: capabilities.sendPostcardCapabilityURL,
            destination: destination,
            resolution: resolution,
            now: now,
            timeZone: timeZone
        )
    }

    // MARK: - Derived Properties

    var lockAspectRatio: Bool {
        constrainProportions
    }

    var selectedFilter: SnapshotPreviewPolicy.ImageFilter {
        filter
    }

    var jpegCompressionFactor: Double {
        SnapshotCaptureLogic.jpegCompressionFactor(quality: jpegQuality)
    }

    var customDimensions: SnapshotPreviewPolicy.Dimensions {
        SnapshotPreviewPolicy.Dimensions(width: customWidth, height: customHeight)
    }

    var effectiveProfileFeedCapabilityURL: String? {
        if let profileFeedCapabilityURL,
           !profileFeedCapabilityURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return profileFeedCapabilityURL
        }
        return webProfileCapabilityURL
    }

    var capabilities: SnapshotPreviewPolicy.CapabilityEndpoints {
        SnapshotPreviewPolicy.CapabilityEndpoints(
            uploadCapabilityURL: uploadCapabilityURL,
            profileFeedCapabilityURL: effectiveProfileFeedCapabilityURL,
            sendPostcardCapabilityURL: sendPostcardCapabilityURL
        )
    }

    var canUpload: Bool {
        SnapshotPreviewPolicy.canUpload(
            isConnected: isConnected,
            capabilityURL: uploadCapabilityURL
        )
    }

    var canPostToProfileFeed: Bool {
        destinationAvailability(for: .profileFeed).isAvailable
    }

    var canSendPostcard: Bool {
        destinationAvailability(for: .postcardEmail).isAvailable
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
        uploadGate.canDismiss && profileFeedStatus != .uploading && !isSubmittingShare
    }

    var isBusy: Bool {
        uploadGate.isBusy || profileFeedStatus == .uploading || isSubmittingShare
    }

    var targetDimensions: SnapshotPreviewPolicy.Dimensions {
        SnapshotCaptureLogic.computeEffectiveTargetDimensions(
            sourceWidth: sourceDimensions.width,
            sourceHeight: sourceDimensions.height,
            resolution: resolution,
            useCustomDimensions: useCustomDimensions || resolution == .custom,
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
        SnapshotPreviewPolicy.feeText(
            destination: destination,
            state: uploadGate.state
        )
    }

    var primaryButtonTitle: String {
        switch destination {
        case .localSave:
            return localSaveStatus == .saving ? "Saving…" : SnapshotPreviewPolicy.Destination.localSave.label
        case .photoAlbum:
            return SnapshotPreviewPolicy.primaryButtonTitle(state: uploadGate.state)
        case .profileFeed:
            return (isSubmittingShare || profileFeedStatus == .uploading)
                ? "Posting to Profile Feed…"
                : SnapshotPreviewPolicy.profileFeedActionLabel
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
    mutating func selectDestination(_ next: SnapshotPreviewPolicy.Destination) -> Bool {
        guard next != destination else { return false }
        destination = next
        shareSubmissionStatus = .idle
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
        let nextUseCustom = (next == .custom)
        guard next != resolution || nextUseCustom != useCustomDimensions else { return false }
        resolution = next
        useCustomDimensions = nextUseCustom
        if !nextUseCustom {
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
        }
        estimatedFileSizeBytes = nil
        _ = invalidatePendingQuote()
        return true
    }

    @discardableResult
    mutating func enableCustomDimensions() -> Bool {
        guard !useCustomDimensions || resolution != .custom else { return false }
        useCustomDimensions = true
        resolution = .custom
        estimatedFileSizeBytes = nil
        _ = invalidatePendingQuote()
        return true
    }

    @discardableResult
    mutating func setLockAspectRatio(_ locked: Bool) -> Bool {
        setConstrainProportions(locked)
    }

    @discardableResult
    mutating func updateCustomWidth(_ rawWidth: Int) -> Bool {
        let nextDims: SnapshotPreviewPolicy.Dimensions
        if constrainProportions {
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
        resolution = .custom
        customWidth = nextDims.width
        customHeight = nextDims.height
        if !constrainProportions {
            lockedAspectRatio = Double(customWidth) / Double(max(customHeight, 1))
        }
        estimatedFileSizeBytes = nil
        _ = invalidatePendingQuote()
        return true
    }

    @discardableResult
    mutating func updateCustomHeight(_ rawHeight: Int) -> Bool {
        let nextDims: SnapshotPreviewPolicy.Dimensions
        if constrainProportions {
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
        resolution = .custom
        customWidth = nextDims.width
        customHeight = nextDims.height
        if !constrainProportions {
            lockedAspectRatio = Double(customWidth) / Double(max(customHeight, 1))
        }
        estimatedFileSizeBytes = nil
        _ = invalidatePendingQuote()
        return true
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
        estimatedFileSizeBytes = nil
        _ = invalidatePendingQuote()
        return true
    }

    @discardableResult
    mutating func setConstrainProportions(_ locked: Bool) -> Bool {
        guard locked != constrainProportions else { return false }
        constrainProportions = locked
        if locked {
            lockedAspectRatio = Double(max(customWidth, 1)) / Double(max(customHeight, 1))
        }
        _ = invalidatePendingQuote()
        return true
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
        _ = invalidatePendingQuote()
        return true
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
        visibilityOptions.includeHuds = !hide
    }

    @discardableResult
    mutating func setIncludeInterfaceUI(_ include: Bool) -> Bool {
        guard include != visibilityOptions.includeInterfaceUI else { return false }
        visibilityOptions.includeInterfaceUI = include
        hideInterfaceBeforeCapture = !include
        return invalidatePendingQuote()
    }

    @discardableResult
    mutating func setIncludeHuds(_ include: Bool) -> Bool {
        guard include != visibilityOptions.includeHuds else { return false }
        visibilityOptions.includeHuds = include
        hideHudBeforeCapture = !include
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

    mutating func setHideInterfaceBeforeCapture(_ hide: Bool) {
        hideInterfaceBeforeCapture = hide
        visibilityOptions.includeInterfaceUI = !hide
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

    mutating func updateCapabilities(
        isConnected: Bool,
        uploadCapabilityURL: String?,
        profileFeedCapabilityURL: String?,
        sendPostcardCapabilityURL: String?,
        webProfileCapabilityURL: String? = nil
    ) {
        self.isConnected = isConnected
        self.uploadCapabilityURL = uploadCapabilityURL
        self.profileFeedCapabilityURL = profileFeedCapabilityURL
        self.sendPostcardCapabilityURL = sendPostcardCapabilityURL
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
    /// pending quote, upload gate, profile feed status, and status banners.
    mutating func resetForDisconnect() {
        isConnected = false
        uploadCapabilityURL = nil
        webProfileCapabilityURL = nil
        profileFeedCapabilityURL = nil
        sendPostcardCapabilityURL = nil
        pendingQuote = nil
        uploadGate = SnapshotPreviewUploadGate()
        localSaveStatus = .idle
        profileFeedStatus = .idle
        shareSubmissionStatus = .idle
    }
}

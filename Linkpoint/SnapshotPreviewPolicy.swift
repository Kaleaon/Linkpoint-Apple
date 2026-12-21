// Mirror cycle 492 (iOS): Android PR #301 merge
// f1e2af0f2b6736062b53c935f2b5ca667f671090 "feat(phototools):
// add snapshot preview sheet with J2K Photo Album upload"
// (11 files +1791/-99; parents f9413493 + 486311da).
//
// Android semantics, read from the PR diff:
//  - Phototools "Upload to SL" no longer uploads immediately.
//    It freezes the Filament viewport frame and opens a
//    SnapshotPreviewSheet: 16:9 frozen preview, Crop/Fit corner
//    toggle (default Crop), Retake + Close header actions,
//    resolution chips Screen / 1080p / 1:1 Square / Hi-Res 2K,
//    local format chips JPEG / PNG, editable Snapshot Name
//    (max 63) and Description (max 127), "Hide HUD before
//    capture" switch, "Destination: Photo Album" + fee row,
//    inline capability/disconnect notice, progress states, and
//    dual Save to Device / Upload to SL actions. L$0 is charged
//    until the explicit second tap "Confirm Upload (L$...)".
//  - Step 1 encodes ISO 15444-1 JPEG2000 (.j2c) off the main
//    thread and requests the server fee quote via
//    NewFileAgentInventory: asset_type "texture" (code 0),
//    inventory_type "snapshot" (invTypeCode 15), typeDefault
//    folder 15 (Photo Album), nextOwnerMask default 581632,
//    default description "Snapshot from Linkpoint". Step 2
//    (confirmAssetUpload) transmits the .j2c bytes exactly once
//    to the one-time uploader URL from the quote.
//  - Geometry is aspect-preserving, never stretching: center
//    crop rect / fit placement (letterbox), target dimensions
//    from the preset (Screen = source size), and .j2c upload
//    dimensions proportionally clamped to <=1024 then snapped
//    to nearest power of two (min 4, ties to the lower value).
//    Verified vectors: 1920x1080@1080p -> 1024x512, square and
//    Hi-Res 2K -> 1024x1024, portrait 1080x2400@Screen ->
//    512x1024; 1920x1080 cropped to square -> centered
//    1080x1080; 1080x2400 fitted in 1920x1080 -> 486x1080.
//  - Default name "Linkpoint Snapshot yyyyMMdd_HHmmss"; blank
//    edited name falls back to a fresh default. Save to Device
//    writes the full preset-resolution JPEG/PNG (not the .j2c)
//    under a sanitized file-name prefix (max 63).
//  - Upload is available only when connected AND the
//    NewFileAgentInventory capability URL is non-blank;
//    otherwise "Sign in to a region to upload snapshots."
//    Dismiss is blocked only while Uploading; dismissing or
//    retaking during quoting cancels the job and no confirm
//    ever fires. Name/description edits invalidate a quote.
//
// iOS translation (never a copy): a SwiftUI sheet with detents
// inside the safe area (notch/home indicator), 44pt minimum
// touch targets, VoiceOver labels from the Android strings,
// Save to Device via Photos add-only authorization (iOS
// sandbox; no Pictures/Linkpoint folder), encode+quote as a
// cancellable structured-concurrency task that also cancels
// on scene-phase backgrounding before confirm, and the frozen
// frame released on retake/dismiss. Existing iOS credit:
// AssetUpload.swift / AssetUploadViews.swift already model
// upload kinds, typeDefault folders and power-of-two checks;
// this policy adds the snapshot-preview contract on top.
// Android defects not copied: name/description truncation by
// UTF-16 unit (can split a surrogate pair) becomes grapheme
// prefix here; quote invalidation covers resolution/framing/
// format edits too, not only text edits, so a stale payload
// can never be confirmed against a changed preview; geometry
// helpers return nil on non-positive input instead of
// crashing via require().
//
// UNVERIFIED-ON-APPLE: no Xcode in this sandbox; Appetize
// verdict owed. Live sheet wiring, Filament frame freeze and
// the J2K encoder itself are follow-ups; this chunk is the
// pure policy contract + tests.

import Foundation

enum SnapshotPreviewPolicy {
    static let maxNameLength = 63
    static let maxDescriptionLength = 127
    static let maxProfileFeedCaptionLength = 1024
    static let photoAlbumTypeDefault = 15
    static let inventoryTypeCode = 15
    static let assetTypeCode = 0
    static let assetType = "texture"
    static let inventoryType = "snapshot"
    static let defaultNextOwnerMask = 581_632
    static let defaultDescription = "Snapshot from Linkpoint"
    static let destinationLabel = "Photo Album"
    static let uploadCapability = "NewFileAgentInventory"
    static let webProfileCapabilityKeys = [
        "WebProfileURL",
        "SnapshotConfig",
        "OpenID",
    ]
    static let profileFeedCapabilities = ["ProfileFeed", "PostToProfileFeed", "SnapshotConfig"]
    static let sendPostcardCapability = "SendPostcard"
    static let slMaxTextureDimension = 1024
    static let minPowerOfTwoDimension = 4
    static let minCustomDimension = 32
    static let maxCustomDimension = 6016
    private static let nominalMaxOffscreenDimension = 4096
    private static let thermalElevatedMaxOffscreenDimension = 2048
    private static let thermalCriticalMaxOffscreenDimension = 1024
    static let minJpegQuality = 0
    static let maxJpegQuality = 100
    static let defaultJpegQuality = 92
    static let aspectEpsilon = 1e-3
    static let unavailableMessage = "Sign in to a region to upload snapshots."
    static let profileFeedUnavailableMessage = "This region does not advertise Profile Feed upload. Use Local Save or Share Sheet instead."
    static let postcardUnavailableMessage = "This region does not advertise Postcard Email (SendPostcard). Use Local Save or Share Sheet instead."
    static let offlineDestinationMessage = "Sign in to a region to share snapshots online, or use Local Save / Share Sheet."
    static let hideHudsLabel = "Hide HUDs"
    static let hideInterfaceLabel = "Hide Interface"
    static let includeNameTagsLabel = "Name Tags"
    static let freezeFrameLabel = "Freeze Frame"
    static let autoRefreshLabel = "Auto-Refresh"
    static let refreshFrameLabel = "Refresh"
    static let constrainProportionsLabel = "Constrain Proportions"
    static let jpegQualityLabel = "JPEG Quality"
    static let customWidthLabel = "Width (px)"
    static let customHeightLabel = "Height (px)"
    static let estimatedSizePrefix = "Est. Size"
    static let calculatingSizeText = "Estimating…"
    static let filterSectionTitle = "Image Filter"
    static let captureOptionsSectionTitle = "Capture Options"
    static let destinationSectionTitle = "Destination"
    static let postcardRecipientLabel = "Recipient Email"
    static let postcardSubjectLabel = "Subject"
    static let postcardMessageLabel = "Message"
    static let shareSheetActionLabel = "Share…"
    static let profileFeedActionLabel = "Post to Profile Feed"
    static let postcardActionLabel = "Send Postcard"
    static let fallbackLocalSaveLabel = "Local Save"
    static let fallbackShareSheetLabel = "Share Sheet"
    static let minimumTouchTarget: Double = 44

    struct CaptureVisibilityOptions: Equatable, Hashable, Sendable {
        var includeInterfaceUI: Bool
        var includeHuds: Bool
        var includeNameTags: Bool

        init(
            includeInterfaceUI: Bool = false,
            includeHuds: Bool = false,
            includeNameTags: Bool = true
        ) {
            self.includeInterfaceUI = includeInterfaceUI
            self.includeHuds = includeHuds
            self.includeNameTags = includeNameTags
        }

        /// Compatibility bridge for legacy callers that only passed `hideHudBeforeCapture`.
        init(hideHudBeforeCapture: Bool) {
            self.includeInterfaceUI = !hideHudBeforeCapture
            self.includeHuds = !hideHudBeforeCapture
            self.includeNameTags = !hideHudBeforeCapture
        }

        /// True when pure 3D offscreen rendering can bypass screen-level HUD hiding.
        var canUsePureOffscreenCapture: Bool {
            !includeInterfaceUI
        }
    }

    struct ProfileFeedLocation: Equatable, Hashable, Sendable {
        var regionName: String
        var parcelName: String?
        var x: Int
        var y: Int
        var z: Int

        init(
            regionName: String,
            parcelName: String? = nil,
            x: Int,
            y: Int,
            z: Int
        ) {
            self.regionName = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedParcel = parcelName?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.parcelName = (trimmedParcel?.isEmpty == false) ? trimmedParcel : nil
            self.x = min(max(x, 0), 255)
            self.y = min(max(y, 0), 255)
            self.z = min(max(z, 0), 4096)
        }

        var isValid: Bool {
            !regionName.isEmpty
        }

        var displayText: String {
            guard isValid else { return "" }
            if let parcelName {
                return "\(parcelName) — \(regionName) (\(x), \(y), \(z))"
            }
            return "\(regionName) (\(x), \(y), \(z))"
        }

        var slurl: String? {
            guard isValid else { return nil }
            let encodedRegion = regionName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? regionName
            return "https://maps.secondlife.com/secondlife/\(encodedRegion)/\(x)/\(y)/\(z)"
        }
    }

    enum Resolution: String, CaseIterable, Equatable, Hashable, Sendable {
        case screen, hd1080p, square1080, hiRes2K, custom
        var label: String {
            switch self {
            case .screen: return "Screen"
            case .hd1080p: return "1080p"
            case .square1080: return "1:1 Square"
            case .hiRes2K: return "Hi-Res 2K"
            case .custom: return "Custom"
            }
        }

        var width: Int {
            switch self {
            case .screen, .custom: return 0
            case .hd1080p: return 1920
            case .square1080: return 1080
            case .hiRes2K: return 2048
            }
        }

        var height: Int {
            switch self {
            case .screen, .custom: return 0
            case .hd1080p: return 1080
            case .square1080: return 1080
            case .hiRes2K: return 2048
            }
        }
    }

    enum LocalFormat: String, CaseIterable, Equatable, Hashable, Sendable {
        case jpeg, png, livePhoto, animatedLoop, motionPhoto

        var label: String {
            switch self {
            case .jpeg: return "JPEG"
            case .png: return "PNG"
            case .livePhoto: return "Live Photo"
            case .animatedLoop: return "Animated"
            case .motionPhoto: return "Motion Photo"
            }
        }

        var mimeType: String {
            switch self {
            case .jpeg, .livePhoto, .motionPhoto: return "image/jpeg"
            case .png: return "image/png"
            case .animatedLoop: return "image/webp"
            }
        }

        var fileExtension: String {
            switch self {
            case .jpeg, .livePhoto, .motionPhoto: return "jpg"
            case .png: return "png"
            case .animatedLoop: return "webp"
            }
        }

        var isMotionFormat: Bool {
            switch self {
            case .jpeg, .png: return false
            case .livePhoto, .animatedLoop, .motionPhoto: return true
            }
        }

        var supportsJpegQuality: Bool {
            switch self {
            case .jpeg, .livePhoto, .motionPhoto: return true
            case .png, .animatedLoop: return false
            }
        }
    }

    enum FramingMode: String, CaseIterable, Equatable, Hashable, Sendable {
        case crop, fit
        var label: String { self == .crop ? "Crop" : "Fit" }
    }

    enum ImageFilter: String, CaseIterable, Equatable, Hashable, Sendable {
        case none, monochrome, noir, sepia, vibrant, warm, cool, vignette

        var label: String {
            switch self {
            case .none: return "None"
            case .monochrome: return "Monochrome"
            case .noir: return "Noir"
            case .sepia: return "Sepia"
            case .vibrant: return "Vibrant"
            case .warm: return "Warm"
            case .cool: return "Cool"
            case .vignette: return "Vignette"
            }
        }
    }

    enum Destination: String, CaseIterable, Equatable, Hashable, Sendable {
        case localSave, photoAlbum, profileFeed, postcardEmail, shareSheet

        var label: String {
            switch self {
            case .localSave: return "Local Save"
            case .photoAlbum: return "Photo Album"
            case .profileFeed: return "Profile Feed"
            case .postcardEmail: return "Postcard Email"
            case .shareSheet: return "Share Sheet"
            }
        }

        var systemImage: String {
            switch self {
            case .localSave: return "square.and.arrow.down"
            case .photoAlbum: return "photo.on.rectangle"
            case .profileFeed: return "person.crop.rectangle"
            case .postcardEmail: return "envelope"
            case .shareSheet: return "square.and.arrow.up"
            }
        }

        var requiresNetwork: Bool {
            switch self {
            case .localSave, .shareSheet:
                return false
            case .photoAlbum, .profileFeed, .postcardEmail:
                return true
            }
        }

        var isFree: Bool {
            self != .photoAlbum
        }
    }

    struct CapabilityEndpoints: Equatable, Sendable {
        var uploadCapabilityURL: String?
        var profileFeedCapabilityURL: String?
        var sendPostcardCapabilityURL: String?

        init(
            uploadCapabilityURL: String? = nil,
            profileFeedCapabilityURL: String? = nil,
            sendPostcardCapabilityURL: String? = nil
        ) {
            self.uploadCapabilityURL = uploadCapabilityURL
            self.profileFeedCapabilityURL = profileFeedCapabilityURL
            self.sendPostcardCapabilityURL = sendPostcardCapabilityURL
        }

        init(
            photoAlbumURL: String?,
            profileFeedURL: String? = nil,
            sendPostcardURL: String? = nil
        ) {
            self.uploadCapabilityURL = photoAlbumURL
            self.profileFeedCapabilityURL = profileFeedURL
            self.sendPostcardCapabilityURL = sendPostcardURL
        }
    }

    enum DestinationAvailability: Equatable, Sendable {
        case available
        case unavailable(reason: String)

        var isAvailable: Bool {
            if case .available = self { return true }
            return false
        }

        var unavailableReason: String? {
            if case .unavailable(let reason) = self { return reason }
            return nil
        }

        var reason: String? {
            unavailableReason
        }
    }

    struct Rect: Equatable, Sendable {
        var left: Int
        var top: Int
        var width: Int
        var height: Int
    }

    struct Dimensions: Equatable, Sendable {
        var width: Int
        var height: Int
    }

    static func customDimensions(width: Int, height: Int) -> Dimensions {
        Dimensions(
            width: clampCustomDimension(width),
            height: clampCustomDimension(height)
        )
    }

    static func aspectLockedHeight(forWidth width: Int, aspectRatio: Double) -> Int {
        let clampedWidth = clampCustomDimension(width)
        guard aspectRatio > 0, aspectRatio.isFinite else { return clampedWidth }
        let computed = Int((Double(clampedWidth) / aspectRatio).rounded())
        return clampCustomDimension(computed)
    }

    static func aspectLockedWidth(forHeight height: Int, aspectRatio: Double) -> Int {
        let clampedHeight = clampCustomDimension(height)
        guard aspectRatio > 0, aspectRatio.isFinite else { return clampedHeight }
        let computed = Int((Double(clampedHeight) * aspectRatio).rounded())
        return clampCustomDimension(computed)
    }

    static func clampJpegQuality(_ value: Int) -> Int {
        min(max(value, minJpegQuality), maxJpegQuality)
    }

    static func jpegCompressionFactor(quality: Int) -> Double {
        Double(clampJpegQuality(quality)) / 100.0
    }

    static func formatEstimatedFileSize(byteCount: Int) -> String {
        let clamped = max(byteCount, 0)
        if clamped == 0 {
            return "0 B"
        }
        if clamped < 1024 {
            return "\(clamped) B"
        }
        if clamped < 1_048_576 {
            let kb = Double(clamped) / 1024.0
            if kb < 100.0 {
                return String(format: "%.1f KB", locale: Locale(identifier: "en_US_POSIX"), kb)
            }
            return "\(Int(kb.rounded())) KB"
        }
        let mb = Double(clamped) / 1_048_576.0
        return String(format: "%.2f MB", locale: Locale(identifier: "en_US_POSIX"), mb)
    }

    /// Preset dimensions; Screen (0x0) resolves to the source
    /// viewport size, clamped to at least 1x1 (Android
    /// computeTargetDimensions). Custom clamps both axes to 32...6016.
    static func targetDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        resolution: Resolution,
        customDimensions: Dimensions? = nil
    ) -> Dimensions {
        switch resolution {
        case .custom:
            if let customDimensions {
                return Self.customDimensions(
                    width: customDimensions.width,
                    height: customDimensions.height
                )
            }
            return Self.customDimensions(
                width: max(sourceWidth, minCustomDimension),
                height: max(sourceHeight, minCustomDimension)
            )
        case .screen:
            return Dimensions(width: max(sourceWidth, 1), height: max(sourceHeight, 1))
        case .hd1080p, .square1080, .hiRes2K:
            return Dimensions(width: resolution.width, height: resolution.height)
        }
    }

    enum ThermalLevel: Equatable, Hashable {
        case nominal
        case fair
        case serious
        case critical
    }

    /// Maximum safe offscreen capture dimension along either axis under the
    /// current thermal level, low-power mode, or low-memory pressure.
    static func maxOffscreenDimension(
        thermalLevel: ThermalLevel = .nominal,
        isLowPowerMode: Bool = false,
        lowMemory: Bool = false
    ) -> Int {
        if lowMemory || thermalLevel == .critical {
            return thermalCriticalMaxOffscreenDimension
        }
        if isLowPowerMode || thermalLevel == .serious {
            return thermalElevatedMaxOffscreenDimension
        }
        return nominalMaxOffscreenDimension
    }

    #if canImport(Darwin)
        static func maxOffscreenDimension(
            thermalState: ProcessInfo.ThermalState,
            isLowPowerMode: Bool = false,
            lowMemory: Bool = false
        ) -> Int {
            let level: ThermalLevel
            switch thermalState {
            case .nominal: level = .nominal
            case .fair: level = .fair
            case .serious: level = .serious
            case .critical: level = .critical
            @unknown default: level = .nominal
            }
            return maxOffscreenDimension(
                thermalLevel: level,
                isLowPowerMode: isLowPowerMode,
                lowMemory: lowMemory
            )
        }
    #endif

    /// Clamps a custom snapshot dimension to safe GPU bounds `[64, maxDimension]`.
    static func clampCustomDimension(
        _ value: Int,
        maxDimension: Int = maxCustomDimension
    ) -> Int {
        let upper = min(max(maxDimension, minCustomDimension), maxCustomDimension)
        return min(max(value, minCustomDimension), upper)
    }

    /// Clamps a custom width/height pair to safe GPU bounds.
    static func clampCustomDimensions(
        width: Int,
        height: Int,
        maxDimension: Int = maxCustomDimension
    ) -> Dimensions {
        Dimensions(
            width: clampCustomDimension(width, maxDimension: maxDimension),
            height: clampCustomDimension(height, maxDimension: maxDimension)
        )
    }

    /// Computes proportional height when width changes with aspect-ratio lock enabled.
    static func aspectLockedDimensions(
        forWidth width: Int,
        aspectRatio: Double,
        maxDimension: Int = maxCustomDimension
    ) -> Dimensions {
        let clampedW = clampCustomDimension(width, maxDimension: maxDimension)
        let safeRatio = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 1.0
        let rawH = Int((Double(clampedW) / safeRatio).rounded())
        let clampedH = clampCustomDimension(rawH, maxDimension: maxDimension)
        return Dimensions(width: clampedW, height: clampedH)
    }

    /// Computes proportional width when height changes with aspect-ratio lock enabled.
    static func aspectLockedDimensions(
        forHeight height: Int,
        aspectRatio: Double,
        maxDimension: Int = maxCustomDimension
    ) -> Dimensions {
        let clampedH = clampCustomDimension(height, maxDimension: maxDimension)
        let safeRatio = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 1.0
        let rawW = Int((Double(clampedH) * safeRatio).rounded())
        let clampedW = clampCustomDimension(rawW, maxDimension: maxDimension)
        return Dimensions(width: clampedW, height: clampedH)
    }

    /// Computes power-of-two `<= 1024×1024` .j2c upload dimensions from an explicit
    /// target size (used for both quick presets and custom high-res dimensions).
    static func j2kUploadDimensions(
        targetDimensions target: Dimensions,
        maxDimension: Int = slMaxTextureDimension
    ) -> Dimensions {
        let safeW = max(target.width, 1)
        let safeH = max(target.height, 1)
        let clampedMax = min(max(maxDimension, minPowerOfTwoDimension), slMaxTextureDimension)
        var scaledW = safeW
        var scaledH = safeH
        let longest = max(safeW, safeH)
        if longest > clampedMax {
            let scale = Double(clampedMax) / Double(longest)
            scaledW = min(max(Int((Double(safeW) * scale).rounded()), 1), clampedMax)
            scaledH = min(max(Int((Double(safeH) * scale).rounded()), 1), clampedMax)
        }
        return Dimensions(
            width: nearestPowerOfTwoClamped(scaledW, maxDimension: clampedMax),
            height: nearestPowerOfTwoClamped(scaledH, maxDimension: clampedMax)
        )
    }

    /// Largest centered crop of the source matching the target
    /// aspect; nil on non-positive input.
    static func centerCropRect(sourceWidth: Int, sourceHeight: Int,
                               targetWidth: Int, targetHeight: Int) -> Rect? {
        guard sourceWidth > 0, sourceHeight > 0, targetWidth > 0, targetHeight > 0 else { return nil }
        let sourceRatio = Double(sourceWidth) / Double(sourceHeight)
        let targetRatio = Double(targetWidth) / Double(targetHeight)
        if abs(sourceRatio - targetRatio) < aspectEpsilon {
            return Rect(left: 0, top: 0, width: sourceWidth, height: sourceHeight)
        }
        if sourceRatio > targetRatio {
            let cropW = min(max(Int((Double(sourceHeight) * targetRatio).rounded()), 1), sourceWidth)
            return Rect(left: max((sourceWidth - cropW) / 2, 0), top: 0,
                        width: cropW, height: sourceHeight)
        }
        let cropH = min(max(Int((Double(sourceWidth) / targetRatio).rounded()), 1), sourceHeight)
        return Rect(left: 0, top: max((sourceHeight - cropH) / 2, 0),
                    width: sourceWidth, height: cropH)
    }

    /// Centered aspect-preserving fit (letterbox/pillarbox)
    /// placement of the source inside the target; nil on
    /// non-positive input.
    static func fitPlacement(sourceWidth: Int, sourceHeight: Int,
                             targetWidth: Int, targetHeight: Int) -> Rect? {
        guard sourceWidth > 0, sourceHeight > 0, targetWidth > 0, targetHeight > 0 else { return nil }
        let sourceRatio = Double(sourceWidth) / Double(sourceHeight)
        let targetRatio = Double(targetWidth) / Double(targetHeight)
        let fitW: Int
        let fitH: Int
        if sourceRatio > targetRatio {
            fitW = targetWidth
            fitH = min(max(Int((Double(targetWidth) / sourceRatio).rounded()), 1), targetHeight)
        } else {
            fitW = min(max(Int((Double(targetHeight) * sourceRatio).rounded()), 1), targetWidth)
            fitH = targetHeight
        }
        return Rect(left: max((targetWidth - fitW) / 2, 0),
                    top: max((targetHeight - fitH) / 2, 0),
                    width: fitW, height: fitH)
    }

    /// Nearest power of two in [4, maxDimension]; ties resolve
    /// to the lower value (Android nearestPowerOfTwoClamped).
    static func nearestPowerOfTwoClamped(_ value: Int, maxDimension: Int) -> Int {
        let clampedMax = min(max(maxDimension, minPowerOfTwoDimension), slMaxTextureDimension)
        let clamped = min(max(value, minPowerOfTwoDimension), clampedMax)
        var lo = minPowerOfTwoDimension
        while (lo << 1) <= clamped && (lo << 1) <= clampedMax { lo <<= 1 }
        let hi = min(lo << 1, clampedMax)
        return (hi == lo || clamped - lo <= hi - clamped) ? lo : hi
    }

    /// .j2c upload dimensions: preset or custom target proportionally
    /// clamped to maxDimension, then snapped per-axis to the
    /// nearest power of two.
    static func j2kUploadDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        resolution: Resolution,
        customDimensions: Dimensions? = nil,
        maxDimension: Int = slMaxTextureDimension
    ) -> Dimensions {
        let target = targetDimensions(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            resolution: resolution,
            customDimensions: customDimensions
        )
        let clampedMax = min(max(maxDimension, minPowerOfTwoDimension), slMaxTextureDimension)
        var scaledW = target.width
        var scaledH = target.height
        let longest = max(target.width, target.height)
        if longest > clampedMax {
            let scale = Double(clampedMax) / Double(longest)
            scaledW = min(max(Int((Double(target.width) * scale).rounded()), 1), clampedMax)
            scaledH = min(max(Int((Double(target.height) * scale).rounded()), 1), clampedMax)
        }
        return Dimensions(
            width: nearestPowerOfTwoClamped(scaledW, maxDimension: clampedMax),
            height: nearestPowerOfTwoClamped(scaledH, maxDimension: clampedMax)
        )
    }

    static func sanitizeName(_ raw: String) -> String {
        String(raw.prefix(maxNameLength))
    }

    static func sanitizeDescription(_ raw: String) -> String {
        String(raw.prefix(maxDescriptionLength))
    }

    static func sanitizeProfileFeedCaption(_ raw: String) -> String {
        String(raw.prefix(maxProfileFeedCaptionLength))
    }

    static func cleanProfileFeedCaption(_ raw: String) -> String {
        sanitizeProfileFeedCaption(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Trim, clamp, and fall back to a fresh timestamped
    /// default when blank (Android requestSnapshotQuoteAndEncode).
    static func cleanName(_ raw: String, now: Date = Date()) -> String {
        let cleaned = sanitizeName(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        return cleaned.isEmpty ? defaultSnapshotName(now: now) : cleaned
    }

    static func cleanDescription(_ raw: String) -> String {
        sanitizeDescription(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func defaultSnapshotName(now: Date = Date(),
                                    timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return "Linkpoint Snapshot \(formatter.string(from: now))"
    }

    /// Local-save file-name prefix: keep [A-Za-z0-9._ -],
    /// collapse whitespace to "_", trim "_" / "." edges,
    /// clamp to 63; blank falls back to the caller's stamp.
    static func sanitizeFileNamePrefix(_ raw: String?, fallback: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._ -"))
        var cleaned = ""
        for scalar in (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            cleaned.unicodeScalars.append(allowed.contains(scalar) ? scalar : "_")
        }
        cleaned = cleaned.split(whereSeparator: { $0 == " " || $0 == "\t" })
            .joined(separator: "_")
        while let first = cleaned.first, first == "_" || first == "." { cleaned.removeFirst() }
        while let last = cleaned.last, last == "_" || last == "." { cleaned.removeLast() }
        let clamped = String(cleaned.prefix(maxNameLength))
        return clamped.isEmpty ? fallback : clamped
    }

    /// A valid upload payload is an ISO 15444-1 codestream:
    /// SOC (FF 4F) then SIZ (FF 51), never JPEG (FF D8) or PNG
    /// (89 50 4E 47), with power-of-two dimensions in 4...1024.
    static func isValidJ2kPayload(bytes: [UInt8], width: Int, height: Int) -> Bool {
        guard bytes.count >= 4 else { return false }
        guard bytes[0] == 0xFF, bytes[1] == 0x4F, bytes[2] == 0xFF, bytes[3] == 0x51 else { return false }
        func isPowerOfTwo(_ v: Int) -> Bool {
            v >= minPowerOfTwoDimension && v <= slMaxTextureDimension && (v & (v - 1)) == 0
        }
        return isPowerOfTwo(width) && isPowerOfTwo(height)
    }

    /// The exact NewFileAgentInventory quote fields for a
    /// snapshot upload (Android requestSnapshotUploadQuote).
    struct QuoteRequest: Equatable {
        var assetType: String
        var inventoryType: String
        var assetTypeCode: Int
        var inventoryTypeCode: Int
        var typeDefaultFolder: Int
        var name: String
        var description: String
        var nextOwnerMask: Int
    }

    static func quoteRequest(name: String, description: String,
                             nextOwnerMask: Int = defaultNextOwnerMask,
                             now: Date = Date()) -> QuoteRequest {
        QuoteRequest(assetType: assetType, inventoryType: inventoryType,
                     assetTypeCode: assetTypeCode, inventoryTypeCode: inventoryTypeCode,
                     typeDefaultFolder: photoAlbumTypeDefault,
                     name: cleanName(name, now: now),
                     description: cleanDescription(description),
                     nextOwnerMask: nextOwnerMask)
    }

    static func canUpload(isConnected: Bool, capabilityURL: String?) -> Bool {
        isConnected && !(capabilityURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func availability(
        for destination: Destination,
        isConnected: Bool,
        capabilities: CapabilityEndpoints
    ) -> DestinationAvailability {
        switch destination {
        case .localSave, .shareSheet:
            return .available
        case .photoAlbum:
            if canUpload(isConnected: isConnected, capabilityURL: capabilities.uploadCapabilityURL) {
                return .available
            }
            return .unavailable(reason: unavailableMessage)
        case .profileFeed:
            if canUpload(isConnected: isConnected, capabilityURL: capabilities.profileFeedCapabilityURL) {
                return .available
            }
            return .unavailable(reason: isConnected ? profileFeedUnavailableMessage : offlineDestinationMessage)
        case .postcardEmail:
            if canUpload(isConnected: isConnected, capabilityURL: capabilities.sendPostcardCapabilityURL) {
                return .available
            }
            return .unavailable(reason: isConnected ? postcardUnavailableMessage : offlineDestinationMessage)
        }
    }

    static func canPostToProfileFeed(isConnected: Bool, webProfileCapabilityURL: String?) -> Bool {
        isConnected && !(webProfileCapabilityURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func feeText(
        destination: Destination,
        state: SnapshotPreviewUploadGate.State
    ) -> String {
        switch destination {
        case .localSave, .shareSheet:
            return "Fee: Free (L$0)"
        case .profileFeed, .postcardEmail:
            return "Fee: L$0 (Free)"
        case .photoAlbum:
            return feeText(state: state)
        }
    }

    static func feeText(state: SnapshotPreviewUploadGate.State) -> String {
        switch state {
        case .quoted(let fee, _):
            return fee > 0 ? "Fee: L$\(fee)" : "Fee: Free"
        case .uploaded(_, let feePaid):
            return "Paid: L$\(feePaid)"
        default:
            return "Fee: Quote on upload"
        }
    }

    static func primaryButtonTitle(state: SnapshotPreviewUploadGate.State) -> String {
        switch state {
        case .encodingAndQuoting:
            return "Encoding JPEG2000 & requesting fee quote…"
        case .uploading:
            return "Uploading snapshot to Photo Album…"
        case .quoted(let fee, _):
            return fee > 0 ? "Confirm Upload (L$\(fee))" : "Confirm Upload (Free)"
        default:
            return "Upload to SL"
        }
    }
}

/// Two-step upload gate: quoting never charges; confirm fires
/// exactly once per quote; any edit/retake/dismiss before
/// confirm invalidates the quote via a generation bump so a
/// late quote response can never resurrect a stale payload.
struct SnapshotPreviewUploadGate: Equatable {
    enum State: Equatable {
        case idle
        case encodingAndQuoting(generation: Int)
        case quoted(fee: Int, generation: Int)
        case uploading(generation: Int)
        case uploaded(assetID: String, feePaid: Int)
        case failed(message: String)
    }

    private(set) var state: State = .idle
    private(set) var generation = 0
    private var quotedFee = 0

    var canDismiss: Bool {
        if case .uploading = state { return false }
        return true
    }

    var isBusy: Bool {
        switch state {
        case .encodingAndQuoting, .uploading: return true
        default: return false
        }
    }

    /// Step 1: begin encode + quote. Returns the generation
    /// the async result must present, or nil if already busy.
    mutating func beginQuote() -> Int? {
        guard !isBusy else { return nil }
        generation += 1
        state = .encodingAndQuoting(generation: generation)
        return generation
    }

    mutating func quoteSucceeded(generation gen: Int, fee: Int) -> Bool {
        guard state == .encodingAndQuoting(generation: gen), gen == generation else { return false }
        quotedFee = fee
        state = .quoted(fee: fee, generation: gen)
        return true
    }

    mutating func quoteFailed(generation gen: Int, message: String, unknownError: String) -> Bool {
        guard state == .encodingAndQuoting(generation: gen), gen == generation else { return false }
        state = .failed(message: message.isEmpty ? unknownError : message)
        return true
    }

    /// Step 2: the explicit confirm tap. True exactly once per
    /// quote; every other state refuses, so no double charge.
    mutating func confirm() -> Bool {
        guard case .quoted(_, let gen) = state, gen == generation else { return false }
        state = .uploading(generation: gen)
        return true
    }

    mutating func uploadSucceeded(assetID: String) -> Bool {
        guard case .uploading = state else { return false }
        state = .uploaded(assetID: assetID, feePaid: quotedFee)
        return true
    }

    mutating func uploadFailed(message: String, unknownError: String) -> Bool {
        guard case .uploading = state else { return false }
        state = .failed(message: message.isEmpty ? unknownError : message)
        return true
    }

    /// Edit (name/description/resolution/framing/format),
    /// retake, or dismiss before confirm: cancel quoting and
    /// drop any quote. Uploading is never invalidated.
    @discardableResult
    mutating func invalidate() -> Bool {
        switch state {
        case .encodingAndQuoting, .quoted, .failed:
            generation += 1
            quotedFee = 0
            state = .idle
            return true
        case .idle, .uploading, .uploaded:
            return false
        }
    }
}

// Linkpoint for iOS — ObjectMedia (Media on a Prim) data model and LLSD XML codec.
//
// Pure Foundation (no UIKit/WebKit) so both the Xcode app target and SwiftPM
// `LinkpointCore` unit tests verify the exact same LLSD parsing rules.

import Foundation

/// Navigation control style advertised by an `ObjectMedia` prim face
/// (`LLMediaEntry::MEDIA_CONTROLS_STANDARD = 0`, `MEDIA_CONTROLS_MINI = 1`).
public enum ObjectMediaControlStyle: Int, Equatable, Hashable, Sendable, CaseIterable, Codable {
    case standard = 0
    case mini = 1

    public var label: String {
        switch self {
        case .standard: return "Standard"
        case .mini: return "Mini"
        }
    }
}

/// Permission bitmask constants for `ObjectMedia` faces matching
/// Second Life Viewer's `LLMediaEntry::PERM_*` flags.
public enum ObjectMediaPermissions {
    public static let none: Int = 0x00
    public static let owner: Int = 0x01
    public static let group: Int = 0x02
    public static let anyone: Int = 0x04
    public static let all: Int = owner | group | anyone
    public static let mask: Int = all

    public static func contains(_ maskValue: Int, flag: Int) -> Bool {
        (maskValue & flag) != 0
    }

    public static func toggling(_ maskValue: Int, flag: Int, enabled: Bool) -> Int {
        let clamped = maskValue & mask
        return enabled ? (clamped | (flag & mask)) : (clamped & ~(flag & mask))
    }
}

/// Canonical `LLMediaEntry` protocol limits enforced before sending `ObjectMedia` `UPDATE`.
public enum ObjectMediaLimits {
    public static let minDimensionPixels: Int = 0
    public static let maxDimensionPixels: Int = 2048
    public static let maxUrlBytes: Int = 1024
    public static let maxWhitelistEntries: Int = 64
    public static let maxWhitelistTotalBytes: Int = 1024
}

/// Validation errors returned when an `ObjectMediaFace` violates `LLMediaEntry` protocol limits.
public enum ObjectMediaValidationError: Error, Equatable, Sendable {
    case missingUrl
    case invalidHomeUrl
    case invalidCurrentUrl
    case homeUrlTooLong(bytes: Int, maxBytes: Int)
    case currentUrlTooLong(bytes: Int, maxBytes: Int)
    case widthOutOfRange(value: Int, min: Int, max: Int)
    case heightOutOfRange(value: Int, min: Int, max: Int)
    case invalidWhitelistPattern(String)
    case whitelistTooManyEntries(count: Int, maxEntries: Int)
    case whitelistTooLarge(bytes: Int, maxBytes: Int)

    public var message: String {
        switch self {
        case .missingUrl:
            return "Enter a Home URL or Current URL before saving."
        case .invalidHomeUrl:
            return "Home URL must be a valid http:// or https:// URL without embedded credentials."
        case .invalidCurrentUrl:
            return "Current URL must be a valid http:// or https:// URL without embedded credentials."
        case .homeUrlTooLong(let bytes, let maxBytes):
            return "Home URL is \(bytes) bytes (maximum is \(maxBytes) bytes)."
        case .currentUrlTooLong(let bytes, let maxBytes):
            return "Current URL is \(bytes) bytes (maximum is \(maxBytes) bytes)."
        case .widthOutOfRange(let value, let minVal, let maxVal):
            return "Width (\(value) px) must be between \(minVal) and \(maxVal) pixels."
        case .heightOutOfRange(let value, let minVal, let maxVal):
            return "Height (\(value) px) must be between \(minVal) and \(maxVal) pixels."
        case .invalidWhitelistPattern(let raw):
            return "Invalid allowlist pattern '\(raw)'."
        case .whitelistTooManyEntries(let count, let maxEntries):
            return "Allowlist has \(count) entries (maximum is \(maxEntries))."
        case .whitelistTooLarge(let bytes, let maxBytes):
            return "Allowlist is \(bytes) bytes (maximum is \(maxBytes) bytes)."
        }
    }
}

/// Typed failure reasons for `ObjectMedia` `UPDATE` capability requests.
public enum ObjectMediaUpdateError: Error, Equatable, Sendable {
    case noActiveSession
    case missingCapability
    case invalidCapabilityUrl
    case validationFailed(ObjectMediaValidationError)
    case httpStatus(Int)
    case networkFailure(String)

    public var message: String {
        switch self {
        case .noActiveSession:
            return "An active simulator session is required to update Shared Media."
        case .missingCapability:
            return "This region does not advertise the ObjectMedia capability."
        case .invalidCapabilityUrl:
            return "Blocked ObjectMedia capability URL by endpoint security policy."
        case .validationFailed(let error):
            return error.message
        case .httpStatus(let code):
            return "ObjectMedia update failed with HTTP status \(code)."
        case .networkFailure(let detail):
            return "ObjectMedia update failed: \(detail)"
        }
    }
}

/// Validates and normalizes `ObjectMediaFace` drafts against `LLMediaEntry` protocol limits.
public enum ObjectMediaValidator {
    public static func validate(_ face: ObjectMediaFace) -> Result<ObjectMediaFace, ObjectMediaValidationError> {
        let trimmedHome = face.homeUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCurrent = face.currentUrl.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedHome.isEmpty, trimmedCurrent.isEmpty {
            return .failure(.missingUrl)
        }

        if !trimmedHome.isEmpty {
            let bytes = trimmedHome.utf8.count
            if bytes > ObjectMediaLimits.maxUrlBytes {
                return .failure(.homeUrlTooLong(bytes: bytes, maxBytes: ObjectMediaLimits.maxUrlBytes))
            }
            if !isValidMediaUrl(trimmedHome) {
                return .failure(.invalidHomeUrl)
            }
        }

        if !trimmedCurrent.isEmpty {
            let bytes = trimmedCurrent.utf8.count
            if bytes > ObjectMediaLimits.maxUrlBytes {
                return .failure(.currentUrlTooLong(bytes: bytes, maxBytes: ObjectMediaLimits.maxUrlBytes))
            }
            if !isValidMediaUrl(trimmedCurrent) {
                return .failure(.invalidCurrentUrl)
            }
        }

        if !(ObjectMediaLimits.minDimensionPixels ... ObjectMediaLimits.maxDimensionPixels).contains(face.widthPixels) {
            return .failure(
                .widthOutOfRange(
                    value: face.widthPixels,
                    min: ObjectMediaLimits.minDimensionPixels,
                    max: ObjectMediaLimits.maxDimensionPixels
                )
            )
        }

        if !(ObjectMediaLimits.minDimensionPixels ... ObjectMediaLimits.maxDimensionPixels).contains(face.heightPixels) {
            return .failure(
                .heightOutOfRange(
                    value: face.heightPixels,
                    min: ObjectMediaLimits.minDimensionPixels,
                    max: ObjectMediaLimits.maxDimensionPixels
                )
            )
        }

        var normalizedWhitelist: [String] = []
        var totalWhitelistBytes = 0
        for rawEntry in face.whitelist {
            guard let normalized = SharedMediaDomainMatcher.normalizePattern(rawEntry) else {
                return .failure(.invalidWhitelistPattern(rawEntry))
            }
            normalizedWhitelist.append(normalized)
            totalWhitelistBytes += normalized.utf8.count
        }

        if normalizedWhitelist.count > ObjectMediaLimits.maxWhitelistEntries {
            return .failure(
                .whitelistTooManyEntries(
                    count: normalizedWhitelist.count,
                    maxEntries: ObjectMediaLimits.maxWhitelistEntries
                )
            )
        }

        if totalWhitelistBytes > ObjectMediaLimits.maxWhitelistTotalBytes {
            return .failure(
                .whitelistTooLarge(
                    bytes: totalWhitelistBytes,
                    maxBytes: ObjectMediaLimits.maxWhitelistTotalBytes
                )
            )
        }

        return .success(
            ObjectMediaFace(
                faceIndex: face.faceIndex,
                currentUrl: trimmedCurrent,
                homeUrl: trimmedHome,
                autoPlay: face.autoPlay,
                autoLoop: face.autoLoop,
                autoScale: face.autoScale,
                autoZoom: face.autoZoom,
                firstClickInteract: face.firstClickInteract,
                widthPixels: face.widthPixels,
                heightPixels: face.heightPixels,
                controls: face.controls,
                whitelistEnabled: face.whitelistEnabled,
                whitelist: normalizedWhitelist,
                permsInteract: face.permsInteract & ObjectMediaPermissions.mask,
                permsControl: face.permsControl & ObjectMediaPermissions.mask,
                altImageEnabled: face.altImageEnabled
            )
        )
    }

    public static func totalWhitelistBytes(_ entries: [String]) -> Int {
        entries.reduce(0) { $0 + $1.utf8.count }
    }

    public static func isValidMediaUrl(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(where: \.isWhitespace),
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty,
              components.user == nil,
              components.password == nil else {
            return false
        }
        return true
    }
}

/// Shared Media metadata for a single prim face returned by the `ObjectMedia` capability.
public struct ObjectMediaFace: Equatable, Hashable, Identifiable, Sendable, Codable {
    public let faceIndex: Int
    public let currentUrl: String
    public let homeUrl: String
    public let autoPlay: Bool
    public let autoLoop: Bool
    public let autoScale: Bool
    public let autoZoom: Bool
    public let firstClickInteract: Bool
    public let widthPixels: Int
    public let heightPixels: Int
    public let controls: ObjectMediaControlStyle
    public let whitelistEnabled: Bool
    public let whitelist: [String]
    public let permsInteract: Int
    public let permsControl: Int
    public let altImageEnabled: Bool

    public var id: Int { faceIndex }

    public init(
        faceIndex: Int,
        currentUrl: String = "",
        homeUrl: String = "",
        autoPlay: Bool = false,
        autoLoop: Bool = false,
        autoScale: Bool = true,
        autoZoom: Bool = false,
        firstClickInteract: Bool = false,
        widthPixels: Int = 1024,
        heightPixels: Int = 1024,
        controls: ObjectMediaControlStyle = .standard,
        whitelistEnabled: Bool = false,
        whitelist: [String] = [],
        permsInteract: Int = ObjectMediaPermissions.all,
        permsControl: Int = ObjectMediaPermissions.all,
        altImageEnabled: Bool = false
    ) {
        self.faceIndex = faceIndex
        self.currentUrl = currentUrl
        self.homeUrl = homeUrl
        self.autoPlay = autoPlay
        self.autoLoop = autoLoop
        self.autoScale = autoScale
        self.autoZoom = autoZoom
        self.firstClickInteract = firstClickInteract
        self.widthPixels = widthPixels
        self.heightPixels = heightPixels
        self.controls = controls
        self.whitelistEnabled = whitelistEnabled
        self.whitelist = whitelist
        self.permsInteract = permsInteract & ObjectMediaPermissions.mask
        self.permsControl = permsControl & ObjectMediaPermissions.mask
        self.altImageEnabled = altImageEnabled
    }

    /// Initial URL to open for this face: `currentUrl` when non-blank, otherwise `homeUrl`.
    public var effectiveInitialUrl: String {
        let current = currentUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !current.isEmpty {
            return current
        }
        return homeUrl.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Trimmed home URL, or `effectiveInitialUrl` when `homeUrl` is blank.
    public var effectiveHomeUrl: String {
        let home = homeUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        return home.isEmpty ? effectiveInitialUrl : home
    }

    /// True when this face carries a non-empty current or home URL.
    public var hasNavigableUrl: Bool {
        !effectiveInitialUrl.isEmpty
    }
}

/// Parsed `ObjectMedia` snapshot for one in-world prim.
public struct ObjectMediaSnapshot: Equatable, Hashable, Identifiable, Sendable, Codable {
    public let objectId: UUID
    public let localId: Int64
    public let objectName: String
    public let version: String?
    public let faces: [ObjectMediaFace]

    public var id: UUID { objectId }

    public init(
        objectId: UUID,
        localId: Int64 = 0,
        objectName: String = "",
        version: String? = nil,
        faces: [ObjectMediaFace]
    ) {
        self.objectId = objectId
        self.localId = localId
        self.objectName = objectName
        self.version = version
        self.faces = faces
    }

    /// Faces that have a non-empty current or home URL, sorted by `faceIndex`.
    public var navigableFaces: [ObjectMediaFace] {
        faces.filter(\.hasNavigableUrl).sorted { $0.faceIndex < $1.faceIndex }
    }

    /// True when at least one face on this object has a navigable media URL.
    public var hasMedia: Bool {
        !navigableFaces.isEmpty
    }

    /// Returns the `ObjectMediaFace` at `faceIndex`, if present.
    public func face(at faceIndex: Int) -> ObjectMediaFace? {
        faces.first { $0.faceIndex == faceIndex }
    }

    /// Returns a copy of this snapshot with `face` inserted or replaced at `face.faceIndex`.
    public func updatingFace(_ face: ObjectMediaFace) -> ObjectMediaSnapshot {
        var nextFaces = faces.filter { $0.faceIndex != face.faceIndex }
        nextFaces.append(face)
        nextFaces.sort { $0.faceIndex < $1.faceIndex }
        return ObjectMediaSnapshot(
            objectId: objectId,
            localId: localId,
            objectName: objectName,
            version: version,
            faces: nextFaces
        )
    }

    /// Returns a copy of this snapshot with any media entry at `faceIndex` removed.
    public func removingFace(at faceIndex: Int) -> ObjectMediaSnapshot {
        let nextFaces = faces
            .filter { $0.faceIndex != faceIndex }
            .sorted { $0.faceIndex < $1.faceIndex }
        return ObjectMediaSnapshot(
            objectId: objectId,
            localId: localId,
            objectName: objectName,
            version: version,
            faces: nextFaces
        )
    }
}

/// Pure-Swift LLSD XML codec for Second Life / OpenSim `ObjectMedia` capability requests and responses.
public enum ObjectMediaLlsdCodec {
    public static let contentType = "application/llsd+xml"
    public static let capabilityName = "ObjectMedia"

    /// Encodes an `ObjectMedia` `GET` request payload for `objectId`.
    public static func encodeGetRequest(objectId: UUID) -> Data {
        let uuidString = objectId.uuidString.lowercased()
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map><key>verb</key><string>GET</string><key>object_id</key><uuid>\(uuidString)</uuid></map></llsd>
        """
        return Data(xml.utf8)
    }

    /// Encodes an `ObjectMedia` `UPDATE` request payload containing all canonical
    /// `LLMediaEntry` fields for present faces and `<undef/>` placeholders for cleared faces.
    public static func encodeUpdateRequest(
        objectId: UUID,
        faces: [ObjectMediaFace],
        faceCount: Int
    ) -> Data {
        let uuidString = objectId.uuidString.lowercased()
        var faceByIndex: [Int: ObjectMediaFace] = [:]
        var maxFaceIndex = -1
        for face in faces where face.faceIndex >= 0 {
            faceByIndex[face.faceIndex] = face
            if face.faceIndex > maxFaceIndex {
                maxFaceIndex = face.faceIndex
            }
        }
        let slotCount = max(max(faceCount, 0), maxFaceIndex + 1)

        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        xml += "<llsd><map>"
        xml += "<key>verb</key><string>UPDATE</string>"
        xml += "<key>object_id</key><uuid>\(uuidString)</uuid>"
        xml += "<key>object_media_data</key><array>"
        for index in 0 ..< slotCount {
            if let face = faceByIndex[index] {
                xml += encodeFaceMap(face)
            } else {
                xml += "<undef/>"
            }
        }
        xml += "</array></map></llsd>"
        return Data(xml.utf8)
    }

    /// Parses an `ObjectMedia` LLSD XML response body into an `ObjectMediaSnapshot`.
    /// Returns `nil` when `data` is not valid LLSD XML or lacks a root `<map>`.
    public static func parseResponse(
        data: Data,
        objectId: UUID,
        localId: Int64 = 0,
        objectName: String = ""
    ) -> ObjectMediaSnapshot? {
        parseResponseDetailed(
            data: data,
            objectId: objectId,
            localId: localId,
            objectName: objectName
        )?.snapshot
    }

    /// Parses an `ObjectMedia` LLSD XML response body and reports whether the payload
    /// explicitly included an `object_media_data` / `media_data` array.
    static func parseResponseDetailed(
        data: Data,
        objectId: UUID,
        localId: Int64 = 0,
        objectName: String = ""
    ) -> (snapshot: ObjectMediaSnapshot, hasMediaDataArray: Bool)? {
        guard !data.isEmpty,
              case .map(let rootPairs) = LlsdXmlCodec.parseLlsdValue(data) else {
            return nil
        }

        var mediaVersion: String?
        var sawMediaArray = false
        var faces: [ObjectMediaFace] = []

        for (rawKey, value) in rootPairs {
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if key == "object_media_version", let scalar = trimmedScalarString(from: value), !scalar.isEmpty {
                mediaVersion = scalar
            } else if key == "object_media_data" || key == "media_data", case .array(let slots) = value {
                sawMediaArray = true
                var nextFaceIndex = 0
                for slot in slots {
                    switch slot {
                    case .undef:
                        nextFaceIndex += 1
                    case .map(let facePairs):
                        let face = buildFace(index: nextFaceIndex, pairs: facePairs)
                        if face.hasNavigableUrl || !face.whitelist.isEmpty || face.whitelistEnabled {
                            faces.append(face)
                        }
                        nextFaceIndex += 1
                    default:
                        break
                    }
                }
            }
        }

        let snapshot = ObjectMediaSnapshot(
            objectId: objectId,
            localId: localId,
            objectName: objectName,
            version: mediaVersion,
            faces: faces
        )
        return (snapshot, sawMediaArray)
    }

    private static func encodeFaceMap(_ face: ObjectMediaFace) -> String {
        let clampedWidth = min(max(face.widthPixels, ObjectMediaLimits.minDimensionPixels), ObjectMediaLimits.maxDimensionPixels)
        let clampedHeight = min(max(face.heightPixels, ObjectMediaLimits.minDimensionPixels), ObjectMediaLimits.maxDimensionPixels)
        let permsInteract = face.permsInteract & ObjectMediaPermissions.mask
        let permsControl = face.permsControl & ObjectMediaPermissions.mask

        var map = "<map>"
        map += "<key>alt_image_enable</key><boolean>\(face.altImageEnabled ? 1 : 0)</boolean>"
        map += "<key>auto_loop</key><boolean>\(face.autoLoop ? 1 : 0)</boolean>"
        map += "<key>auto_play</key><boolean>\(face.autoPlay ? 1 : 0)</boolean>"
        map += "<key>auto_scale</key><boolean>\(face.autoScale ? 1 : 0)</boolean>"
        map += "<key>auto_zoom</key><boolean>\(face.autoZoom ? 1 : 0)</boolean>"
        map += "<key>controls</key><integer>\(face.controls.rawValue)</integer>"
        map += "<key>current_url</key><string>\(XmlSupportPolicy.escapeXml(face.currentUrl, escapeQuotes: true))</string>"
        map += "<key>first_click_interact</key><boolean>\(face.firstClickInteract ? 1 : 0)</boolean>"
        map += "<key>height_pixels</key><integer>\(clampedHeight)</integer>"
        map += "<key>home_url</key><string>\(XmlSupportPolicy.escapeXml(face.homeUrl, escapeQuotes: true))</string>"
        map += "<key>perms_control</key><integer>\(permsControl)</integer>"
        map += "<key>perms_interact</key><integer>\(permsInteract)</integer>"
        map += "<key>whitelist</key><array>"
        for entry in face.whitelist {
            map += "<string>\(XmlSupportPolicy.escapeXml(entry, escapeQuotes: true))</string>"
        }
        map += "</array>"
        map += "<key>whitelist_enable</key><boolean>\(face.whitelistEnabled ? 1 : 0)</boolean>"
        map += "<key>width_pixels</key><integer>\(clampedWidth)</integer>"
        map += "</map>"
        return map
    }

    private static func trimmedScalarString(from value: LlsdValue) -> String? {
        switch value {
        case .string(let raw), .scalar(let raw):
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        default:
            return nil
        }
    }

    private static func buildFace(index: Int, pairs: [(String, LlsdValue)]) -> ObjectMediaFace {
        var scalars: [String: String] = [:]
        var whitelist: [String] = []

        for (rawKey, value) in pairs {
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if key == "whitelist", case .array(let items) = value {
                for item in items {
                    if let entry = trimmedScalarString(from: item), !entry.isEmpty {
                        whitelist.append(entry)
                    }
                }
            } else if let scalar = trimmedScalarString(from: value) {
                scalars[key] = scalar
            }
        }

        let currentUrl = scalars["current_url"] ?? ""
        let homeUrl = scalars["home_url"] ?? ""
        let controlsRaw = Int(scalars["controls"] ?? "") ?? 0
        let controls = ObjectMediaControlStyle(rawValue: controlsRaw) ?? .standard
        let permsInteract = Int(scalars["perms_interact"] ?? "") ?? ObjectMediaPermissions.all
        let permsControl = Int(scalars["perms_control"] ?? "") ?? ObjectMediaPermissions.all
        return ObjectMediaFace(
            faceIndex: index,
            currentUrl: currentUrl,
            homeUrl: homeUrl,
            autoPlay: parseLlsdBool(scalars["auto_play"], defaultValue: false),
            autoLoop: parseLlsdBool(scalars["auto_loop"], defaultValue: false),
            autoScale: parseLlsdBool(scalars["auto_scale"], defaultValue: true),
            autoZoom: parseLlsdBool(scalars["auto_zoom"], defaultValue: false),
            firstClickInteract: parseLlsdBool(scalars["first_click_interact"], defaultValue: false),
            widthPixels: Int(scalars["width_pixels"] ?? "") ?? 1024,
            heightPixels: Int(scalars["height_pixels"] ?? "") ?? 1024,
            controls: controls,
            whitelistEnabled: parseLlsdBool(scalars["whitelist_enable"], defaultValue: false),
            whitelist: whitelist,
            permsInteract: permsInteract,
            permsControl: permsControl,
            altImageEnabled: parseLlsdBool(scalars["alt_image_enable"], defaultValue: false)
        )
    }

    private static func parseLlsdBool(_ raw: String?, defaultValue: Bool) -> Bool {
        guard let raw else { return defaultValue }
        switch raw.lowercased() {
        case "1", "true": return true
        case "0", "false", "": return false
        default: return defaultValue
        }
    }
}

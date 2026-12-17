// Linkpoint for iOS — ObjectMedia (Media on a Prim) data model and LLSD XML codec.
//
// Pure Foundation (no UIKit/WebKit) so both the Xcode app target and SwiftPM
// `LinkpointCore` unit tests verify the exact same LLSD parsing rules.

import Foundation
#if canImport(FoundationXML)
    import FoundationXML
#endif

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
        whitelist: [String] = []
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

    /// Parses an `ObjectMedia` LLSD XML response body into an `ObjectMediaSnapshot`.
    /// Returns `nil` when `data` is not valid LLSD XML or lacks a root `<map>`.
    public static func parseResponse(
        data: Data,
        objectId: UUID,
        localId: Int64 = 0,
        objectName: String = ""
    ) -> ObjectMediaSnapshot? {
        guard !data.isEmpty else { return nil }
        let delegate = ObjectMediaLlsdParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else {
            return nil
        }
        return ObjectMediaSnapshot(
            objectId: objectId,
            localId: localId,
            objectName: objectName,
            version: delegate.mediaVersion,
            faces: delegate.faces
        )
    }
}

private final class ObjectMediaLlsdParserDelegate: NSObject, XMLParserDelegate {
    private static let scalarTags: Set<String> = [
        "string", "integer", "real", "uuid", "uri", "boolean", "date",
    ]

    var foundRootMap = false
    var mediaVersion: String?
    var faces: [ObjectMediaFace] = []

    private var mapDepth = 0
    private var inMediaArray = false
    private var mediaArrayDepth = 0
    private var nextFaceIndex = 0

    private var currentTopKey: String?
    private var currentFaceKey: String?
    private var currentFaceScalars: [String: String] = [:]
    private var currentFaceWhitelist: [String] = []
    private var inFaceMap = false
    private var inWhitelistArray = false

    private var capturingKey = false
    private var capturingScalar = false
    private var buffer = ""

    func parser(
        _: XMLParser,
        didStartElement elementName: String,
        namespaceURI _: String?,
        qualifiedName _: String?,
        attributes _: [String: String] = [:]
    ) {
        let tag = elementName.lowercased()
        switch tag {
        case "map":
            mapDepth += 1
            if mapDepth == 1 {
                foundRootMap = true
            } else if inMediaArray, mediaArrayDepth == 1, !inFaceMap {
                inFaceMap = true
                currentFaceScalars = [:]
                currentFaceWhitelist = []
                currentFaceKey = nil
            }
        case "array":
            if inMediaArray {
                mediaArrayDepth += 1
                if inFaceMap, currentFaceKey == "whitelist" {
                    inWhitelistArray = true
                }
            } else if mapDepth == 1, currentTopKey == "object_media_data" || currentTopKey == "media_data" {
                inMediaArray = true
                mediaArrayDepth = 1
                nextFaceIndex = 0
            }
        case "undef":
            if inMediaArray, mediaArrayDepth == 1, !inFaceMap {
                nextFaceIndex += 1
            } else if inFaceMap, !inWhitelistArray {
                currentFaceKey = nil
            } else if mapDepth == 1, !inMediaArray {
                currentTopKey = nil
            }
        case "key":
            capturingKey = true
            buffer = ""
        default:
            if Self.scalarTags.contains(tag) {
                capturingScalar = true
                buffer = ""
            }
        }
    }

    func parser(_: XMLParser, foundCharacters string: String) {
        if capturingKey || capturingScalar {
            buffer.append(string)
        }
    }

    func parser(
        _: XMLParser,
        didEndElement elementName: String,
        namespaceURI _: String?,
        qualifiedName _: String?
    ) {
        let tag = elementName.lowercased()
        if tag == "key" {
            let keyName = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if inFaceMap, !inWhitelistArray {
                currentFaceKey = keyName
            } else if mapDepth == 1, !inMediaArray {
                currentTopKey = keyName
            }
            capturingKey = false
            buffer = ""
            return
        }

        if Self.scalarTags.contains(tag), capturingScalar {
            let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if inWhitelistArray {
                if !value.isEmpty {
                    currentFaceWhitelist.append(value)
                }
            } else if inFaceMap, let key = currentFaceKey {
                currentFaceScalars[key] = value
                currentFaceKey = nil
            } else if mapDepth == 1, !inMediaArray, let key = currentTopKey {
                if key == "object_media_version", !value.isEmpty {
                    mediaVersion = value
                }
                currentTopKey = nil
            }
            capturingScalar = false
            buffer = ""
            return
        }

        if tag == "array" {
            if inWhitelistArray {
                inWhitelistArray = false
                currentFaceKey = nil
                mediaArrayDepth = max(0, mediaArrayDepth - 1)
            } else if inMediaArray {
                mediaArrayDepth -= 1
                if mediaArrayDepth <= 0 {
                    inMediaArray = false
                    mediaArrayDepth = 0
                    currentTopKey = nil
                }
            }
            return
        }

        if tag == "map" {
            if inFaceMap, mapDepth == 2 {
                let face = buildFace(index: nextFaceIndex)
                if face.hasNavigableUrl || !face.whitelist.isEmpty || face.whitelistEnabled {
                    faces.append(face)
                }
                nextFaceIndex += 1
                inFaceMap = false
                currentFaceKey = nil
                currentFaceScalars = [:]
                currentFaceWhitelist = []
            }
            mapDepth = max(0, mapDepth - 1)
        }
    }

    private func buildFace(index: Int) -> ObjectMediaFace {
        let currentUrl = currentFaceScalars["current_url"] ?? ""
        let homeUrl = currentFaceScalars["home_url"] ?? ""
        let controlsRaw = Int(currentFaceScalars["controls"] ?? "") ?? 0
        let controls = ObjectMediaControlStyle(rawValue: controlsRaw) ?? .standard
        return ObjectMediaFace(
            faceIndex: index,
            currentUrl: currentUrl,
            homeUrl: homeUrl,
            autoPlay: parseLlsdBool(currentFaceScalars["auto_play"], defaultValue: false),
            autoLoop: parseLlsdBool(currentFaceScalars["auto_loop"], defaultValue: false),
            autoScale: parseLlsdBool(currentFaceScalars["auto_scale"], defaultValue: true),
            autoZoom: parseLlsdBool(currentFaceScalars["auto_zoom"], defaultValue: false),
            firstClickInteract: parseLlsdBool(currentFaceScalars["first_click_interact"], defaultValue: false),
            widthPixels: Int(currentFaceScalars["width_pixels"] ?? "") ?? 1024,
            heightPixels: Int(currentFaceScalars["height_pixels"] ?? "") ?? 1024,
            controls: controls,
            whitelistEnabled: parseLlsdBool(currentFaceScalars["whitelist_enable"], defaultValue: false),
            whitelist: currentFaceWhitelist
        )
    }

    private func parseLlsdBool(_ raw: String?, defaultValue: Bool) -> Bool {
        guard let raw else { return defaultValue }
        switch raw.lowercased() {
        case "1", "true": return true
        case "0", "false", "": return false
        default: return defaultValue
        }
    }
}

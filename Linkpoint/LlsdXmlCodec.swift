// LlsdXmlCodec.swift — Shared pure-Foundation LLSD XML serializer, escaping,
// integer parsing, and XMLParserDelegate map parser for Second Life / OpenSim
// HTTP capabilities (`NewFileAgentInventory`, `UpdateNotecardAgentInventory`,
// `AgentProfile`, and `ModifyMaterialParams`).
//
// Pure Foundation (no UIKit or `linkpoint_base` imports) with
// `#if canImport(FoundationXML)` so `Package.swift` compiles and unit-tests it
// directly on both macOS and Linux.

import Foundation
#if canImport(FoundationXML)
    import FoundationXML
#endif

/// Shared pure-Foundation LLSD XML encoding, escaping, integer parsing, and
/// top-level map parsing helpers.
enum LlsdXmlCodec {
    static let llsdXmlContentType = "application/llsd+xml"
    static let octetStreamContentType = "application/octet-stream"

    /// Controls caller-specific scalar parsing behavior so each capability
    /// codec preserves exact runtime semantics.
    struct MapParseOptions: Equatable, Sendable {
        var trimValues: Bool
        var storeEmptyStringForUndef: Bool
        var preserveNonEmptyOnDuplicateKey: Bool
        var includeBinaryScalarTag: Bool

        init(
            trimValues: Bool = true,
            storeEmptyStringForUndef: Bool = true,
            preserveNonEmptyOnDuplicateKey: Bool = false,
            includeBinaryScalarTag: Bool = false
        ) {
            self.trimValues = trimValues
            self.storeEmptyStringForUndef = storeEmptyStringForUndef
            self.preserveNonEmptyOnDuplicateKey = preserveNonEmptyOnDuplicateKey
            self.includeBinaryScalarTag = includeBinaryScalarTag
        }

        static let `default` = MapParseOptions()
    }

    /// Parsed top-level LLSD map together with maps extracted from a named
    /// top-level `<array>` of `<map>` entries (e.g. `AgentProfile` `groups`).
    struct MapWithArrayOfMapsResult: Equatable, Sendable {
        let entries: [String: String]
        let arrayMaps: [[String: String]]
    }

    static func xmlEscape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for char in text {
            switch char {
            case "&": out.append("&amp;")
            case "<": out.append("&lt;")
            case ">": out.append("&gt;")
            case "\"": out.append("&quot;")
            case "'": out.append("&apos;")
            default: out.append(char)
            }
        }
        return out
    }

    static func parseIntValue(_ raw: String?) -> Int? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let intValue = Int(raw) { return intValue }
        // Session 1455: Int(Double) traps when the rounded
        // value is outside Int range, and these strings are
        // server-supplied LLSD scalars (upload cost, masks)
        // — "1e30" or a long digit run crashed the parse.
        // Int(exactly:) keeps in-range rounding identical
        // and returns nil instead of trapping out of range.
        if let doubleValue = Double(raw), doubleValue.isFinite {
            return Int(exactly: doubleValue.rounded())
        }
        return nil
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

    /// Parses the top-level `<llsd><map>...</map></llsd>` into a flat
    /// `[key: value]` dictionary with external entity resolution disabled.
    static func parseTopLevelMap(
        _ data: Data,
        options: MapParseOptions = .default
    ) -> [String: String]? {
        let delegate = LlsdMapParserDelegate(options: options, targetArrayKey: nil)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else { return nil }
        return delegate.entries
    }

    /// Parses the top-level `<llsd><map>...</map></llsd>` plus any nested
    /// `<map>` elements inside `<key>\(arrayKey)</key><array>...</array>`,
    /// with external entity resolution disabled.
    static func parseTopLevelMapWithArrayOfMaps(
        _ data: Data,
        arrayKey: String,
        options: MapParseOptions = .default
    ) -> MapWithArrayOfMapsResult? {
        let delegate = LlsdMapParserDelegate(options: options, targetArrayKey: arrayKey)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else { return nil }
        return MapWithArrayOfMapsResult(
            entries: delegate.entries,
            arrayMaps: delegate.arrayMaps
        )
    }
}

private final class LlsdMapParserDelegate: NSObject, XMLParserDelegate {
    private static let baseScalarTags: Set<String> = [
        "string", "integer", "real", "uuid", "uri", "boolean", "date",
    ]
    private static let scalarTagsWithBinary: Set<String> = [
        "string", "integer", "real", "uuid", "uri", "boolean", "date", "binary",
    ]

    private let options: LlsdXmlCodec.MapParseOptions
    private let scalarTags: Set<String>
    private let targetArrayKey: String?

    var foundRootMap = false
    var entries: [String: String] = [:]
    var arrayMaps: [[String: String]] = []

    private var mapDepth = 0
    private var inTargetArray = false
    private var targetArrayDepth = 0
    private var currentTopKey: String?
    private var currentNestedKey: String?
    private var currentNestedMap: [String: String] = [:]
    private var capturingKey = false
    private var capturingValue = false
    private var buffer = ""

    init(options: LlsdXmlCodec.MapParseOptions, targetArrayKey: String?) {
        self.options = options
        self.scalarTags = options.includeBinaryScalarTag
            ? Self.scalarTagsWithBinary
            : Self.baseScalarTags
        self.targetArrayKey = targetArrayKey
    }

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
            } else if mapDepth == 2 {
                if inTargetArray, targetArrayDepth == 1 {
                    currentNestedMap = [:]
                    currentNestedKey = nil
                } else {
                    currentTopKey = nil
                }
            }
            return
        }
        if tag == "array" {
            if inTargetArray {
                targetArrayDepth += 1
            } else if mapDepth == 1, let targetArrayKey, currentTopKey == targetArrayKey {
                inTargetArray = true
                targetArrayDepth = 1
                currentTopKey = nil
            } else if mapDepth == 1 {
                currentTopKey = nil
            }
            return
        }
        if mapDepth == 1 {
            if tag == "key" {
                capturingKey = true
                buffer = ""
            } else if currentTopKey != nil, scalarTags.contains(tag) {
                capturingValue = true
                buffer = ""
            } else if tag == "undef", let key = currentTopKey {
                if options.storeEmptyStringForUndef {
                    entries[key] = ""
                }
                currentTopKey = nil
            }
        } else if mapDepth == 2, inTargetArray, targetArrayDepth == 1 {
            if tag == "key" {
                capturingKey = true
                buffer = ""
            } else if currentNestedKey != nil, scalarTags.contains(tag) {
                capturingValue = true
                buffer = ""
            } else if tag == "undef" {
                currentNestedKey = nil
            }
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
            if mapDepth == 2, inTargetArray, targetArrayDepth == 1 {
                arrayMaps.append(currentNestedMap)
                currentNestedMap = [:]
                currentNestedKey = nil
            }
            mapDepth = max(0, mapDepth - 1)
            return
        }
        if tag == "array", inTargetArray {
            targetArrayDepth = max(0, targetArrayDepth - 1)
            if targetArrayDepth == 0 {
                inTargetArray = false
            }
            return
        }
        if mapDepth == 1 {
            if tag == "key", capturingKey {
                currentTopKey = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                capturingKey = false
                buffer = ""
            } else if scalarTags.contains(tag), capturingValue {
                if let key = currentTopKey {
                    let value = options.trimValues
                        ? buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                        : buffer
                    if !options.preserveNonEmptyOnDuplicateKey || entries[key] == nil || !value.isEmpty {
                        entries[key] = value
                    }
                }
                capturingValue = false
                currentTopKey = nil
                buffer = ""
            }
        } else if mapDepth == 2, inTargetArray, targetArrayDepth == 1 {
            if tag == "key", capturingKey {
                currentNestedKey = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                capturingKey = false
                buffer = ""
            } else if scalarTags.contains(tag), capturingValue {
                if let key = currentNestedKey {
                    let value = options.trimValues
                        ? buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                        : buffer
                    currentNestedMap[key] = value
                }
                capturingValue = false
                currentNestedKey = nil
                buffer = ""
            }
        }
    }
}

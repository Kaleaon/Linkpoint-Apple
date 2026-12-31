// AutoReplaceLlsdCodec.swift — Pure-Foundation Firestorm `autoreplace.xml` LLSD
// import/export codec for `LinkpointCore`.
//
// Reuses `LlsdXmlCodec.xmlEscape` and `LlsdXmlCodec.parseLlsdValue` (backed by
// `XmlSupportPolicy.hardenedParser`) with a 2 MiB safety cap. Supports both
// Firestorm full (`Order` + `Lists`) and single-list (`Name` + `List`) schemas.

import Foundation

/// High-level failure category when importing a Firestorm `autoreplace.xml` LLSD file.
enum AutoReplaceImportError: Equatable, Sendable {
    case emptyInput
    case tooLarge
    case malformedXml
    case invalidSchema
    case noValidLists
}

/// Structured failure reason mapped exhaustively to localized UI strings without
/// interpolating raw XML parser prose.
enum AutoReplaceImportFailureReason: Equatable, Sendable {
    case emptyInput
    case tooLarge
    case malformedXml
    case rootElementNotMap
    case missingExpectedKeys
    case noValidLists
}

/// Outcome of importing a Firestorm `autoreplace.xml` payload.
enum AutoReplaceImportResult: Equatable, Sendable {
    case success([AutoReplaceList])
    case failure(
        error: AutoReplaceImportError,
        reason: AutoReplaceImportFailureReason,
        debugMessage: String
    )
}

/// LLSD XML import/export codec compatible with Firestorm and Official Second Life
/// Viewer `autoreplace.xml` files.
enum AutoReplaceLlsdCodec {
    static let keyOrder = "Order"
    static let keyLists = "Lists"
    static let keySingleName = "Name"
    static let keySingleList = "List"
    static let maxImportBytes = 2 * 1024 * 1024 // 2 MiB safety cap

    /// Serializes `lists` into a Firestorm-compatible LLSD XML document (`Order` + `Lists`).
    static func exportToXml(_ lists: [AutoReplaceList]) -> String {
        var order: [String] = []
        var listsByName: [String: [String: String]] = [:]
        order.reserveCapacity(lists.count)

        for list in lists {
            let cleanName = list.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty, listsByName[cleanName] == nil else { continue }
            order.append(cleanName)
            var entriesCopy: [String: String] = [:]
            entriesCopy.reserveCapacity(list.entries.count)
            for (keyword, replacement) in list.entries where !keyword.isEmpty {
                entriesCopy[keyword] = replacement
            }
            listsByName[cleanName] = entriesCopy
        }

        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<llsd>\n  <map>\n"
        xml += "    <key>\(LlsdXmlCodec.xmlEscape(keyOrder))</key>\n"
        if order.isEmpty {
            xml += "    <array />\n"
        } else {
            xml += "    <array>\n"
            for name in order {
                xml += "      <string>\(LlsdXmlCodec.xmlEscape(name))</string>\n"
            }
            xml += "    </array>\n"
        }
        xml += "    <key>\(LlsdXmlCodec.xmlEscape(keyLists))</key>\n"
        if order.isEmpty {
            xml += "    <map />\n"
        } else {
            xml += "    <map>\n"
            for name in order {
                let entries = listsByName[name] ?? [:]
                xml += "      <key>\(LlsdXmlCodec.xmlEscape(name))</key>\n"
                if entries.isEmpty {
                    xml += "      <map />\n"
                } else {
                    xml += "      <map>\n"
                    for keyword in entries.keys.sorted() {
                        let replacement = entries[keyword] ?? ""
                        xml += "        <key>\(LlsdXmlCodec.xmlEscape(keyword))</key>"
                        xml += "<string>\(LlsdXmlCodec.xmlEscape(replacement))</string>\n"
                    }
                    xml += "      </map>\n"
                }
            }
            xml += "    </map>\n"
        }
        xml += "  </map>\n</llsd>\n"
        return xml
    }

    /// Parses a UTF-8 Firestorm `autoreplace.xml` `Data` payload with a 2 MiB size limit
    /// and external entity resolution disabled.
    static func importFromXmlData(_ data: Data) -> AutoReplaceImportResult {
        if data.count > maxImportBytes {
            return .failure(
                error: .tooLarge,
                reason: .tooLarge,
                debugMessage: "Auto-replace XML payload exceeds \(maxImportBytes) bytes."
            )
        }
        guard let xml = String(data: data, encoding: .utf8) else {
            return .failure(
                error: .malformedXml,
                reason: .malformedXml,
                debugMessage: "Auto-replace XML payload is not valid UTF-8."
            )
        }
        return importFromXml(xml)
    }

    /// Parses a Firestorm `autoreplace.xml` string with a 2 MiB size limit and DTD/XXE rejection.
    static func importFromXml(_ xml: String) -> AutoReplaceImportResult {
        if xml.utf8.count > maxImportBytes {
            return .failure(
                error: .tooLarge,
                reason: .tooLarge,
                debugMessage: "Auto-replace XML payload exceeds \(maxImportBytes) bytes."
            )
        }
        if xml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failure(
                error: .emptyInput,
                reason: .emptyInput,
                debugMessage: "Selected auto-replace XML input is empty."
            )
        }

        guard let rootValue = LlsdXmlCodec.parseLlsdValue(
            Data(xml.utf8),
            requireLlsdRoot: true
        ) else {
            return .failure(
                error: .malformedXml,
                reason: .malformedXml,
                debugMessage: "Malformed or disallowed LLSD XML"
            )
        }

        guard case .map(let rootEntries) = rootValue else {
            return .failure(
                error: .invalidSchema,
                reason: .rootElementNotMap,
                debugMessage: "Root LLSD element must be a <map>"
            )
        }

        let rootLookup = Dictionary(rootEntries, uniquingKeysWith: { _, latest in latest })

        // Format 1: Firestorm full autoreplace.xml (`Lists` map + optional `Order` array)
        if case .map(let rawLists)? = rootLookup[keyLists] {
            var parsedListsByName: [String: AutoReplaceList] = [:]
            var insertionOrder: [String] = []
            for (rawName, rawEntries) in rawLists {
                let listName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !listName.isEmpty else { continue }
                guard case .map(let entryPairs) = rawEntries else { continue }
                if parsedListsByName[listName] == nil {
                    insertionOrder.append(listName)
                }
                parsedListsByName[listName] = AutoReplaceList(
                    name: listName,
                    entries: extractStringEntries(from: entryPairs)
                )
            }

            var ordered: [AutoReplaceList] = []
            ordered.reserveCapacity(parsedListsByName.count)
            var seen: Set<String> = []

            if case .array(let rawOrder)? = rootLookup[keyOrder] {
                for item in rawOrder {
                    guard case .string(let rawName) = item else { continue }
                    let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let match = parsedListsByName[name], seen.insert(name).inserted {
                        ordered.append(match)
                    }
                }
            }
            for name in insertionOrder {
                if let list = parsedListsByName[name], seen.insert(name).inserted {
                    ordered.append(list)
                }
            }

            if ordered.isEmpty, !rawLists.isEmpty {
                return .failure(
                    error: .noValidLists,
                    reason: .noValidLists,
                    debugMessage: "No valid replacement lists were found in the XML document."
                )
            }
            return .success(ordered)
        }

        // Format 2: Firestorm single-list export (`Name` string + `List` map)
        if case .string(let rawSingleName)? = rootLookup[keySingleName],
           case .map(let singleEntryPairs)? = rootLookup[keySingleList] {
            let singleName = rawSingleName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !singleName.isEmpty {
                return .success([
                    AutoReplaceList(
                        name: singleName,
                        entries: extractStringEntries(from: singleEntryPairs)
                    ),
                ])
            }
        }

        return .failure(
            error: .invalidSchema,
            reason: .missingExpectedKeys,
            debugMessage: "Expected Firestorm autoreplace.xml with 'Lists' map or single-list 'Name'/'List' keys"
        )
    }

    private static func extractStringEntries(
        from pairs: [(String, LlsdValue)]
    ) -> [String: String] {
        var entries: [String: String] = [:]
        entries.reserveCapacity(pairs.count)
        for (key, value) in pairs {
            guard !key.isEmpty else { continue }
            if case .string(let replacement) = value {
                entries[key] = replacement
            }
        }
        return entries
    }
}

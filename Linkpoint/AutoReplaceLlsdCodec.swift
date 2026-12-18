// AutoReplaceLlsdCodec.swift — Pure-Foundation Firestorm `autoreplace.xml` LLSD
// import/export codec for `LinkpointCore`.
//
// Reuses `LlsdXmlCodec.xmlEscape` and Foundation `XMLParser` with external entity
// resolution disabled and a 2 MiB safety cap. Supports both Firestorm full
// (`Order` + `Lists`) and single-list (`Name` + `List`) schemas.

import Foundation
#if canImport(FoundationXML)
    import FoundationXML
#endif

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

        // Fail closed on DTD / entity declarations before invoking XMLParser.
        let upper = xml.uppercased()
        if upper.contains("<!DOCTYPE") || upper.contains("<!ENTITY") {
            return .failure(
                error: .malformedXml,
                reason: .malformedXml,
                debugMessage: "DTD and entity declarations are disallowed in auto-replace XML."
            )
        }

        let data = Data(xml.utf8)
        let delegate = LlsdValueParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate

        guard parser.parse(), !delegate.rejectedDtd, let rootValue = delegate.rootValue else {
            let detail = parser.parserError?.localizedDescription ?? "Malformed LLSD XML"
            return .failure(
                error: .malformedXml,
                reason: .malformedXml,
                debugMessage: detail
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
        from pairs: [(String, LlsdNode)]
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

// MARK: - Recursive LLSD XML value tree parser

private enum LlsdNode {
    case map([(String, LlsdNode)])
    case array([LlsdNode])
    case string(String)
    case other
}

private final class LlsdValueParserDelegate: NSObject, XMLParserDelegate {
    private enum Container {
        case map(entries: [(String, LlsdNode)], pendingKey: String?)
        case array(items: [LlsdNode])
    }

    private static let scalarTags: Set<String> = [
        "integer", "real", "uuid", "uri", "boolean", "date", "binary", "undef",
    ]

    var rootValue: LlsdNode?
    var rejectedDtd = false

    private var insideLlsd = false
    private var containerStack: [Container] = []
    private var capturingKey = false
    private var capturingString = false
    private var buffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.lowercased()
        if tag == "llsd" {
            insideLlsd = true
            return
        }
        guard insideLlsd else { return }

        switch tag {
        case "map":
            containerStack.append(.map(entries: [], pendingKey: nil))
        case "array":
            containerStack.append(.array(items: []))
        case "key":
            capturingKey = true
            buffer = ""
        case "string":
            capturingString = true
            buffer = ""
        default:
            if Self.scalarTags.contains(tag) {
                appendValue(.other)
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if capturingKey || capturingString {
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
        if tag == "llsd" {
            insideLlsd = false
            return
        }
        guard insideLlsd else { return }

        switch tag {
        case "key":
            if capturingKey {
                setPendingKey(buffer)
                capturingKey = false
                buffer = ""
            }
        case "string":
            if capturingString {
                let value = buffer
                capturingString = false
                buffer = ""
                appendValue(.string(value))
            }
        case "map":
            guard let top = containerStack.popLast(), case .map(let entries, _) = top else { return }
            appendValue(.map(entries))
        case "array":
            guard let top = containerStack.popLast(), case .array(let items) = top else { return }
            appendValue(.array(items))
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        foundInternalEntityDeclarationWithName name: String,
        value: String?
    ) {
        rejectedDtd = true
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser,
        foundExternalEntityDeclarationWithName name: String,
        publicID: String?,
        systemID: String?
    ) {
        rejectedDtd = true
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser,
        foundUnparsedEntityDeclarationWithName name: String,
        publicID: String?,
        systemID: String?,
        notationName: String?
    ) {
        rejectedDtd = true
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser,
        foundNotationDeclarationWithName name: String,
        publicID: String?,
        systemID: String?
    ) {
        rejectedDtd = true
        parser.abortParsing()
    }

    private func setPendingKey(_ key: String) {
        guard !containerStack.isEmpty else { return }
        let idx = containerStack.count - 1
        if case .map(let entries, _) = containerStack[idx] {
            containerStack[idx] = .map(entries: entries, pendingKey: key)
        }
    }

    private func appendValue(_ node: LlsdNode) {
        if containerStack.isEmpty {
            if rootValue == nil {
                rootValue = node
            }
            return
        }
        let idx = containerStack.count - 1
        switch containerStack[idx] {
        case .map(var entries, let pendingKey):
            if let key = pendingKey {
                entries.append((key, node))
            }
            containerStack[idx] = .map(entries: entries, pendingKey: nil)
        case .array(var items):
            items.append(node)
            containerStack[idx] = .array(items: items)
        }
    }
}

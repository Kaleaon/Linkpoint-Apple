import Foundation

// MARK: - Password hashing & constant-time auth comparison

extension LocalRegion {
    /// Second Life / OpenSimulator login password hash format:
    /// `"$1$" + md5Hex(password.prefix(16))`. Already-hashed values
    /// starting with `"$1$"` are returned verbatim.
    static func hashPassword(_ password: String) -> String {
        if password.hasPrefix("$1$") {
            return password
        }
        let truncated = String(password.prefix(16))
        let digest = md5(Array(truncated.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "$1$\(hex)"
    }

    /// Constant-time UTF-8 string comparison for secret and invite-code checks.
    static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for index in 0 ..< a.count {
            diff |= a[index] ^ b[index]
        }
        return diff == 0
    }

    /// Generates an ephemeral 16-hex-character (64-bit) runtime active secret.
    /// Length 16 matches the Second Life password MD5 truncation boundary.
    static func generateActiveSecret() -> String {
        var generator = SystemRandomNumberGenerator()
        let value = UInt64.random(in: 0 ... UInt64.max, using: &generator)
        return String(format: "%016llx", value)
    }
}

// MARK: - HTTP/1.1 framing (pure Swift, enforces maxHeaderBytes / maxBodyBytes)

enum LocalRegionHTTPParseError: Error, Equatable {
    case headerTooLarge
    case bodyTooLarge
    case malformedRequest
}

enum LocalRegionHTTPParseResult: Equatable {
    case incomplete
    case complete(LocalRegionHTTPRequest)
}

struct LocalRegionHTTPRequest: Equatable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    /// Incrementally parses an HTTP/1.1 request buffer, enforcing
    /// `LocalRegion.maxHeaderBytes` (16 KiB) and `LocalRegion.maxBodyBytes` (1 MiB).
    static func parse(from buffer: Data) throws -> LocalRegionHTTPParseResult {
        let separator = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
        guard let headerRange = buffer.range(of: separator) else {
            if buffer.count > LocalRegion.maxHeaderBytes {
                throw LocalRegionHTTPParseError.headerTooLarge
            }
            return .incomplete
        }

        let headerByteCount = buffer.distance(from: buffer.startIndex, to: headerRange.upperBound)
        if headerByteCount > LocalRegion.maxHeaderBytes {
            throw LocalRegionHTTPParseError.headerTooLarge
        }

        let headerData = buffer[buffer.startIndex ..< headerRange.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            throw LocalRegionHTTPParseError.malformedRequest
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            throw LocalRegionHTTPParseError.malformedRequest
        }

        let requestParts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard requestParts.count >= 2 else {
            throw LocalRegionHTTPParseError.malformedRequest
        }

        let method = String(requestParts[0]).uppercased()
        let rawTarget = String(requestParts[1])
        let path = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget

        var headers: [String: String] = [:]
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colonIndex = line.firstIndex(of: ":") else {
                continue
            }
            let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let contentLength: Int
        if let rawLength = headers["content-length"] {
            guard let parsed = Int(rawLength), parsed >= 0 else {
                throw LocalRegionHTTPParseError.malformedRequest
            }
            if parsed > LocalRegion.maxBodyBytes {
                throw LocalRegionHTTPParseError.bodyTooLarge
            }
            contentLength = parsed
        } else {
            contentLength = 0
        }

        let bodyStart = headerRange.upperBound
        let availableBodyBytes = buffer.distance(from: bodyStart, to: buffer.endIndex)
        if availableBodyBytes > LocalRegion.maxBodyBytes {
            throw LocalRegionHTTPParseError.bodyTooLarge
        }
        if availableBodyBytes < contentLength {
            return .incomplete
        }

        let bodyEnd = buffer.index(bodyStart, offsetBy: contentLength)
        let body = Data(buffer[bodyStart ..< bodyEnd])
        return .complete(LocalRegionHTTPRequest(method: method, path: path, headers: headers, body: body))
    }
}

struct LocalRegionHTTPResponse: Equatable {
    let statusCode: Int
    let reasonPhrase: String
    let contentType: String
    let body: Data

    init(
        statusCode: Int,
        reasonPhrase: String,
        contentType: String = "text/plain; charset=utf-8",
        body: Data = Data()
    ) {
        self.statusCode = statusCode
        self.reasonPhrase = reasonPhrase
        self.contentType = contentType
        self.body = body
    }

    func serialize() -> Data {
        var header = "HTTP/1.1 \(statusCode) \(reasonPhrase)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n"
        header += "\r\n"
        var data = Data(header.utf8)
        data.append(body)
        return data
    }
}

// MARK: - XXE-hardened XML-RPC codec

enum LocalRegionXmlRpcValue: Equatable {
    case string(String)
    case int(Int)
    case boolean(Bool)
    case array([LocalRegionXmlRpcValue])
    case dictionary([(String, LocalRegionXmlRpcValue)])

    static func == (lhs: LocalRegionXmlRpcValue, rhs: LocalRegionXmlRpcValue) -> Bool {
        switch (lhs, rhs) {
        case (.string(let a), .string(let b)):
            return a == b
        case (.int(let a), .int(let b)):
            return a == b
        case (.boolean(let a), .boolean(let b)):
            return a == b
        case (.array(let a), .array(let b)):
            return a == b
        case (.dictionary(let a), .dictionary(let b)):
            guard a.count == b.count else { return false }
            return zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default:
            return false
        }
    }
}

struct LocalRegionXmlRpcCall: Equatable {
    let methodName: String
    let params: [String: String]
}

enum LocalRegionXmlRpc {
    /// Parses an XML-RPC `<methodCall>` using `XmlSupportPolicy.hardenedParser(data:)`
    /// so DOCTYPE/ENTITY declarations and external entity resolution are rejected.
    static func parseMethodCall(_ data: Data) -> LocalRegionXmlRpcCall? {
        guard let parser = XmlSupportPolicy.hardenedParser(data: data) else {
            return nil
        }
        let delegate = MethodCallParserDelegate()
        parser.delegate = delegate
        guard parser.parse(), !delegate.hadError, !delegate.methodName.isEmpty else {
            return nil
        }
        return LocalRegionXmlRpcCall(methodName: delegate.methodName, params: delegate.params)
    }

    /// Encodes a top-level `<methodResponse>` struct with XML-escaped strings.
    static func encodeMethodResponse(_ members: [(String, LocalRegionXmlRpcValue)]) -> Data {
        var xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>"
        xml += "<methodResponse><params><param><value>"
        xml += encodeValue(.dictionary(members))
        xml += "</value></param></params></methodResponse>"
        return Data(xml.utf8)
    }

    private static func encodeValue(_ value: LocalRegionXmlRpcValue) -> String {
        switch value {
        case .string(let text):
            return "<string>\(XmlSupportPolicy.escapeXml(text))</string>"
        case .int(let number):
            return "<i4>\(number)</i4>"
        case .boolean(let flag):
            return "<boolean>\(flag ? 1 : 0)</boolean>"
        case .array(let items):
            var xml = "<array><data>"
            for item in items {
                xml += "<value>\(encodeValue(item))</value>"
            }
            xml += "</data></array>"
            return xml
        case .dictionary(let entries):
            var xml = "<struct>"
            for (key, entryValue) in entries {
                xml += "<member><name>\(XmlSupportPolicy.escapeXml(key))</name>"
                xml += "<value>\(encodeValue(entryValue))</value></member>"
            }
            xml += "</struct>"
            return xml
        }
    }

    private final class MethodCallParserDelegate: NSObject, XMLParserDelegate {
        var methodName = ""
        var params: [String: String] = [:]
        var hadError = false

        private var elementStack: [String] = []
        private var currentText = ""
        private var currentMemberName: String?
        private var structDepth = 0

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            elementStack.append(elementName)
            currentText = ""
            if elementName == "struct" {
                structDepth += 1
            } else if elementName == "member", structDepth == 1 {
                currentMemberName = nil
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            currentText += string
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            if elementName == "methodName" {
                methodName = trimmed
            } else if elementName == "name", structDepth == 1 {
                currentMemberName = trimmed
            } else if structDepth == 1, let key = currentMemberName {
                switch elementName {
                case "string":
                    params[key] = currentText
                case "i4", "int", "boolean", "double":
                    params[key] = trimmed
                case "value":
                    // Handle bare `<value>text</value>` without an inner type tag.
                    if params[key] == nil, !trimmed.isEmpty {
                        params[key] = currentText
                    }
                default:
                    break
                }
            } else if elementName == "struct" {
                structDepth = max(0, structDepth - 1)
            }
            if !elementStack.isEmpty {
                elementStack.removeLast()
            }
            currentText = ""
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
            hadError = true
        }

        func parser(_ parser: XMLParser, foundUnparsedEntityDeclarationWithName name: String, publicID: String?, systemID: String?, notationName: String?) {
            hadError = true
        }
    }
}

// MARK: - XXE-hardened LLSD XML helpers (/seed, /eq, /inv)

enum LocalRegionLLSD {
    static func encodeSeedCapabilities(host: String, httpPort: Int, token: String) -> Data {
        let eqURL = XmlSupportPolicy.escapeXml("http://\(host):\(httpPort)/eq/\(token)")
        let invURL = XmlSupportPolicy.escapeXml("http://\(host):\(httpPort)/inv/\(token)")
        let xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>"
            + "<llsd><map>"
            + "<key>EventQueueGet</key><string>\(eqURL)</string>"
            + "<key>FetchInventoryDescendents2</key><string>\(invURL)</string>"
            + "</map></llsd>"
        return Data(xml.utf8)
    }

    static func encodeEmptyEventQueue(id: Int = 1) -> Data {
        let xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>"
            + "<llsd><map>"
            + "<key>events</key><array/>"
            + "<key>id</key><integer>\(id)</integer>"
            + "</map></llsd>"
        return Data(xml.utf8)
    }

    /// Extracts requested `folder_id` UUIDs from a `FetchInventoryDescendents2` LLSD XML body.
    static func parseRequestedFolderIDs(from data: Data) -> [UUID] {
        guard !data.isEmpty, let parser = XmlSupportPolicy.hardenedParser(data: data) else {
            return []
        }
        let delegate = FolderIDParserDelegate()
        parser.delegate = delegate
        guard parser.parse(), !delegate.hadError else {
            return []
        }
        return delegate.folderIDs
    }

    static func encodeInventoryDescendents(
        agentID: UUID,
        rootID: UUID,
        requestedFolderIDs: [UUID]
    ) -> Data {
        let skeleton = LocalRegion.inventorySkeleton(root: rootID)
        let starterItems = LocalRegion.starterItems(root: rootID)
        let targetIDs = requestedFolderIDs.isEmpty ? skeleton.map(\.id) : requestedFolderIDs
        let agentHex = agentID.uuidString.lowercased()

        var xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?><llsd><map><key>folders</key><array>"
        for folderID in targetIDs {
            let childFolders = skeleton.filter { $0.parentID == folderID }
            let items = starterItems.filter { $0.folderID == folderID }
            let folderHex = folderID.uuidString.lowercased()
            xml += "<map>"
            xml += "<key>agent_id</key><uuid>\(agentHex)</uuid>"
            xml += "<key>folder_id</key><uuid>\(folderHex)</uuid>"
            xml += "<key>version</key><integer>1</integer>"
            xml += "<key>descendents</key><integer>\(childFolders.count + items.count)</integer>"
            xml += "<key>categories</key><array>"
            for child in childFolders {
                xml += "<map>"
                xml += "<key>folder_id</key><uuid>\(child.id.uuidString.lowercased())</uuid>"
                xml += "<key>parent_id</key><uuid>\(child.parentID.uuidString.lowercased())</uuid>"
                xml += "<key>name</key><string>\(XmlSupportPolicy.escapeXml(child.name))</string>"
                xml += "<key>type_default</key><integer>\(child.type)</integer>"
                xml += "<key>version</key><integer>1</integer>"
                xml += "</map>"
            }
            xml += "</array>"
            xml += "<key>items</key><array>"
            for item in items {
                xml += "<map>"
                xml += "<key>item_id</key><uuid>\(item.itemID.uuidString.lowercased())</uuid>"
                xml += "<key>parent_id</key><uuid>\(item.folderID.uuidString.lowercased())</uuid>"
                xml += "<key>agent_id</key><uuid>\(agentHex)</uuid>"
                xml += "<key>asset_id</key><uuid>\(item.assetID.uuidString.lowercased())</uuid>"
                xml += "<key>name</key><string>\(XmlSupportPolicy.escapeXml(item.name))</string>"
                xml += "<key>desc</key><string></string>"
                xml += "<key>type</key><integer>\(item.type)</integer>"
                xml += "<key>inv_type</key><integer>\(item.type)</integer>"
                xml += "<key>flags</key><integer>0</integer>"
                xml += "<key>created_at</key><integer>0</integer>"
                xml += "</map>"
            }
            xml += "</array>"
            xml += "</map>"
        }
        xml += "</array></map></llsd>"
        return Data(xml.utf8)
    }

    private final class FolderIDParserDelegate: NSObject, XMLParserDelegate {
        var folderIDs: [UUID] = []
        var hadError = false

        private var lastKey: String?
        private var currentText = ""

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            currentText = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            currentText += string
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
            if elementName == "key" {
                lastKey = trimmed
            } else if (elementName == "uuid" || elementName == "string"), lastKey == "folder_id" {
                if let parsed = UUID(uuidString: trimmed) {
                    folderIDs.append(parsed)
                }
                lastKey = nil
            } else if elementName != "map", elementName != "array", elementName != "llsd" {
                lastKey = nil
            }
            currentText = ""
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
            hadError = true
        }
    }
}

// MARK: - Second Life UDP wire codec

enum LocalRegionWireMessageID {
    static let startPingCheck: UInt32 = 1
    static let completePingCheck: UInt32 = 2
    static let agentUpdate: UInt32 = 4
    static let layerData: UInt32 = 11
    static let objectUpdate: UInt32 = 12
    static let useCircuitCode: UInt32 = 0xFFFF_0003
    static let chatFromViewer: UInt32 = 0xFFFF_0050
    static let chatFromSimulator: UInt32 = 0xFFFF_008B
    static let regionHandshake: UInt32 = 0xFFFF_0094
    static let completeAgentMovement: UInt32 = 0xFFFF_00F9
    static let agentMovementComplete: UInt32 = 0xFFFF_00FA
    static let logoutRequest: UInt32 = 0xFFFF_00FC
    static let logoutReply: UInt32 = 0xFFFF_00FD
    static let packetAck: UInt32 = 0xFFFF_FFFB
}

struct LocalRegionUDPPacket: Equatable {
    static let flagZerocoded: UInt8 = 0x80
    static let flagReliable: UInt8 = 0x40
    static let flagResent: UInt8 = 0x20
    static let flagAppendedAcks: UInt8 = 0x10

    let flags: UInt8
    let sequence: UInt32
    let messageID: UInt32
    let body: Data

    var isReliable: Bool {
        (flags & Self.flagReliable) != 0
    }
}

enum LocalRegionIncomingUDPMessage: Equatable {
    case useCircuitCode(circuitCode: UInt32, sessionID: UUID, agentID: UUID)
    case completeAgentMovement(agentID: UUID, sessionID: UUID, circuitCode: UInt32)
    case agentUpdate(agentID: UUID, sessionID: UUID, controlFlags: UInt32)
    case chatFromViewer(agentID: UUID, sessionID: UUID, message: String, chatType: UInt8, channel: Int32)
    case logoutRequest(agentID: UUID, sessionID: UUID)
    case packetAck(sequences: [UInt32])
    case startPingCheck(pingID: UInt8)
    case unknown(messageID: UInt32)
}

enum LocalRegionWireCodec {
    static var regionHandle: UInt64 {
        (UInt64(LocalRegion.regionX * 256) << 32) | UInt64(LocalRegion.regionY * 256)
    }

    static func decodePacket(_ data: Data) -> LocalRegionUDPPacket? {
        let bytes = Array(data)
        guard bytes.count >= 7 else { return nil }

        let flags = bytes[0]
        let sequence = (UInt32(bytes[1]) << 24)
            | (UInt32(bytes[2]) << 16)
            | (UInt32(bytes[3]) << 8)
            | UInt32(bytes[4])
        let extraHeaderLength = Int(bytes[5])
        let payloadStart = 6 + extraHeaderLength
        guard payloadStart < bytes.count else { return nil }

        var payloadEnd = bytes.count
        if (flags & LocalRegionUDPPacket.flagAppendedAcks) != 0 {
            let ackCount = Int(bytes[bytes.count - 1])
            let ackBytes = 1 + ackCount * 4
            guard payloadEnd - ackBytes >= payloadStart else { return nil }
            payloadEnd -= ackBytes
        }

        let rawPayload = Array(bytes[payloadStart ..< payloadEnd])
        let payload: [UInt8]
        if (flags & LocalRegionUDPPacket.flagZerocoded) != 0 {
            guard let expanded = zeroDecode(rawPayload) else { return nil }
            payload = expanded
        } else {
            payload = rawPayload
        }

        guard !payload.isEmpty else { return nil }
        let messageID: UInt32
        let bodyOffset: Int
        if payload[0] != 0xFF {
            messageID = UInt32(payload[0])
            bodyOffset = 1
        } else if payload.count >= 2, payload[1] != 0xFF {
            messageID = 0xFF00 | UInt32(payload[1])
            bodyOffset = 2
        } else if payload.count >= 4 {
            messageID = 0xFFFF_0000 | (UInt32(payload[2]) << 8) | UInt32(payload[3])
            bodyOffset = 4
        } else {
            return nil
        }

        return LocalRegionUDPPacket(
            flags: flags,
            sequence: sequence,
            messageID: messageID,
            body: Data(payload[bodyOffset...])
        )
    }

    static func encodePacket(
        messageID: UInt32,
        body: Data,
        sequence: UInt32,
        reliable: Bool
    ) -> Data {
        var bytes = [UInt8]()
        bytes.reserveCapacity(10 + body.count)
        bytes.append(reliable ? LocalRegionUDPPacket.flagReliable : 0)
        bytes.append(UInt8((sequence >> 24) & 0xFF))
        bytes.append(UInt8((sequence >> 16) & 0xFF))
        bytes.append(UInt8((sequence >> 8) & 0xFF))
        bytes.append(UInt8(sequence & 0xFF))
        bytes.append(0) // extra header length

        if messageID < 0xFF {
            bytes.append(UInt8(messageID))
        } else if (messageID & 0xFFFF_FF00) == 0xFF00 {
            bytes.append(0xFF)
            bytes.append(UInt8(messageID & 0xFF))
        } else {
            bytes.append(0xFF)
            bytes.append(0xFF)
            bytes.append(UInt8((messageID >> 8) & 0xFF))
            bytes.append(UInt8(messageID & 0xFF))
        }

        bytes.append(contentsOf: body)
        return Data(bytes)
    }

    static func decodeMessage(_ packet: LocalRegionUDPPacket) -> LocalRegionIncomingUDPMessage? {
        var reader = WireReader(data: packet.body)
        switch packet.messageID {
        case LocalRegionWireMessageID.useCircuitCode:
            guard let code = reader.readUInt32LE(),
                  let sessionID = reader.readUUID(),
                  let agentID = reader.readUUID() else {
                return nil
            }
            return .useCircuitCode(circuitCode: code, sessionID: sessionID, agentID: agentID)

        case LocalRegionWireMessageID.completeAgentMovement:
            guard let agentID = reader.readUUID(),
                  let sessionID = reader.readUUID(),
                  let circuitCode = reader.readUInt32LE() else {
                return nil
            }
            return .completeAgentMovement(agentID: agentID, sessionID: sessionID, circuitCode: circuitCode)

        case LocalRegionWireMessageID.agentUpdate:
            guard let agentID = reader.readUUID(),
                  let sessionID = reader.readUUID() else {
                return nil
            }
            // BodyRotation(16) + HeadRotation(16) + State(1) + Camera(48) + Far(4) = 85 bytes.
            guard reader.skip(85), let controlFlags = reader.readUInt32LE() else {
                return nil
            }
            return .agentUpdate(agentID: agentID, sessionID: sessionID, controlFlags: controlFlags)

        case LocalRegionWireMessageID.chatFromViewer:
            guard let agentID = reader.readUUID(),
                  let sessionID = reader.readUUID(),
                  let message = reader.readStringVar2(),
                  let chatType = reader.readUInt8(),
                  let channel = reader.readInt32LE() else {
                return nil
            }
            return .chatFromViewer(
                agentID: agentID,
                sessionID: sessionID,
                message: message,
                chatType: chatType,
                channel: channel
            )

        case LocalRegionWireMessageID.logoutRequest:
            guard let agentID = reader.readUUID(),
                  let sessionID = reader.readUUID() else {
                return nil
            }
            return .logoutRequest(agentID: agentID, sessionID: sessionID)

        case LocalRegionWireMessageID.packetAck:
            guard let count = reader.readUInt8() else { return nil }
            var sequences: [UInt32] = []
            sequences.reserveCapacity(Int(count))
            for _ in 0 ..< Int(count) {
                guard let seq = reader.readUInt32LE() else { break }
                sequences.append(seq)
            }
            return .packetAck(sequences: sequences)

        case LocalRegionWireMessageID.startPingCheck:
            guard let pingID = reader.readUInt8() else { return nil }
            return .startPingCheck(pingID: pingID)

        default:
            return .unknown(messageID: packet.messageID)
        }
    }

    // MARK: - Outgoing packet builders

    static func buildPacketAck(ackedSequence: UInt32, sequence: UInt32) -> Data {
        var writer = WireWriter()
        writer.writeUInt8(1)
        writer.writeUInt32LE(ackedSequence)
        return encodePacket(
            messageID: LocalRegionWireMessageID.packetAck,
            body: writer.data,
            sequence: sequence,
            reliable: false
        )
    }

    static func buildCompletePingCheck(pingID: UInt8, sequence: UInt32) -> Data {
        var writer = WireWriter()
        writer.writeUInt8(pingID)
        return encodePacket(
            messageID: LocalRegionWireMessageID.completePingCheck,
            body: writer.data,
            sequence: sequence,
            reliable: false
        )
    }

    static func buildAgentMovementComplete(
        agentID: UUID,
        sessionID: UUID,
        x: Float,
        y: Float,
        z: Float,
        sequence: UInt32
    ) -> Data {
        var writer = WireWriter()
        writer.writeUUID(agentID)
        writer.writeUUID(sessionID)
        writer.writeFloat32LE(x)
        writer.writeFloat32LE(y)
        writer.writeFloat32LE(z)
        writer.writeFloat32LE(1)
        writer.writeFloat32LE(0)
        writer.writeFloat32LE(0)
        writer.writeUInt64LE(regionHandle)
        writer.writeUInt32LE(UInt32(Date().timeIntervalSince1970))
        writer.writeStringVar2(LocalRegion.regionName)
        return encodePacket(
            messageID: LocalRegionWireMessageID.agentMovementComplete,
            body: writer.data,
            sequence: sequence,
            reliable: true
        )
    }

    static func buildRegionHandshake(sequence: UInt32) -> Data {
        let zeroUUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        var writer = WireWriter()
        // RegionInfo
        writer.writeUInt32LE(0) // RegionFlags
        writer.writeUInt8(13) // SimAccess (PG/General)
        writer.writeStringVar1(LocalRegion.regionName)
        writer.writeUUID(zeroUUID) // SimOwner
        writer.writeUInt8(0) // IsEstateManager
        writer.writeFloat32LE(LocalRegion.waterHeight)
        writer.writeFloat32LE(1.0) // BillableFactor
        writer.writeUUID(LocalRegion.regionID) // CacheID
        for _ in 0 ..< 4 { writer.writeUUID(zeroUUID) } // TerrainBase0..3
        for _ in 0 ..< 4 { writer.writeUUID(zeroUUID) } // TerrainDetail0..3
        for _ in 0 ..< 4 { writer.writeFloat32LE(10.0) } // TerrainStartHeight00..11
        for _ in 0 ..< 4 { writer.writeFloat32LE(60.0) } // TerrainHeightRange00..11
        // RegionInfo2
        writer.writeUUID(LocalRegion.regionID)
        // RegionInfo3
        writer.writeInt32LE(0) // CPUClassID
        writer.writeInt32LE(1) // CPURatio
        writer.writeStringVar1("") // ColoName
        writer.writeStringVar1("") // ProductSKU
        writer.writeStringVar1(LocalRegion.regionName) // ProductName
        return encodePacket(
            messageID: LocalRegionWireMessageID.regionHandshake,
            body: writer.data,
            sequence: sequence,
            reliable: true
        )
    }

    /// Encodes all 256 flat terrain patches (`16 x 16` patches covering `256 x 256` m)
    /// at `height` (default `LocalRegion.terrainHeight` = 24 m) into MTU-safe `LayerData`
    /// UDP packets (16 patches per packet = 16 packets).
    static func buildFlatTerrainLayerDataPackets(
        height: Float = LocalRegion.terrainHeight,
        startingSequence: UInt32
    ) -> [Data] {
        var packets: [Data] = []
        packets.reserveCapacity(16)
        var seq = startingSequence
        for py in 0 ..< 16 {
            let patchPayload = encodeFlatTerrainPatchBatch(
                patchCoordinates: (0 ..< 16).map { (px: $0, py: py) },
                height: height
            )
            var writer = WireWriter()
            writer.writeUInt8(0x4C) // LayerID.Type = 'L' (Land)
            writer.writeBytesVar2(patchPayload)
            packets.append(encodePacket(
                messageID: LocalRegionWireMessageID.layerData,
                body: writer.data,
                sequence: seq,
                reliable: false
            ))
            seq &+= 1
        }
        return packets
    }

    /// Bit-packs a batch of flat `16x16` Second Life DCT terrain patches at `height`.
    /// Each patch uses `quant = 0`, `wordBits = 4` (`quantWbits = 2`), `dcOffset = height`,
    /// `range = 1`, `patchIDs = (px << 5) | py`, and `ZERO_EOB` (`0b10`) so all 256
    /// quantized DCT coefficients decode to `0`, yielding `height` at every cell.
    static func encodeFlatTerrainPatchBatch(
        patchCoordinates: [(px: Int, py: Int)],
        height: Float = LocalRegion.terrainHeight
    ) -> Data {
        var bytes: [UInt8] = [
            0x08, 0x01, // stride = 264 (U16 LE)
            0x10, // patchSize = 16
            0x4C, // type = 'L' (Land)
        ]

        var bitWriter = MSBFirstBitWriter()
        let dcBits = height.bitPattern
        let dcBytes: [UInt8] = [
            UInt8(dcBits & 0xFF),
            UInt8((dcBits >> 8) & 0xFF),
            UInt8((dcBits >> 16) & 0xFF),
            UInt8((dcBits >> 24) & 0xFF),
        ]
        for coord in patchCoordinates {
            bitWriter.writeBits(0x02, count: 8) // quant = 0, wordBits = 4 (4 - 2 = 2)
            for byte in dcBytes {
                bitWriter.writeBits(UInt32(byte), count: 8)
            }
            // range = 1 (U16 LE)
            bitWriter.writeBits(0x01, count: 8)
            bitWriter.writeBits(0x00, count: 8)
            // patchIDs = (px << 5) | py (10 bits)
            let patchIDs = UInt32(((coord.px & 0x1F) << 5) | (coord.py & 0x1F))
            bitWriter.writeBits(patchIDs, count: 10)
            // ZERO_EOB = 0b10 (all 256 DCT coefficients are 0 -> flat dcOffset)
            bitWriter.writeBits(0b10, count: 2)
        }
        // END_OF_PATCHES = 97 (0x61)
        bitWriter.writeBits(97, count: 8)
        bytes.append(contentsOf: bitWriter.finish())
        return Data(bytes)
    }

    static func buildPrimObjectUpdate(
        _ object: LocalRegion.SceneObject,
        sequence: UInt32
    ) -> Data {
        let fullID = LocalRegion.nameUUID(from: "linkpoint-local-prim:\(object.localID)")
        return buildObjectUpdate(
            localID: UInt32(object.localID),
            fullID: fullID,
            pCode: 9, // PCODE_PRIM
            x: object.x,
            y: object.y,
            z: object.z,
            scaleX: object.sizeX,
            scaleY: object.sizeY,
            scaleZ: object.sizeZ,
            nameValue: "",
            sequence: sequence
        )
    }

    static func buildAvatarObjectUpdate(
        agentID: UUID,
        firstName: String,
        lastName: String,
        x: Float,
        y: Float,
        z: Float,
        sequence: UInt32
    ) -> Data {
        let localID = UInt32(LocalRegion.avatarLocalID(agentID: agentID))
        let nameValue = "FirstName STRING RW SV \(firstName)\nLastName STRING RW SV \(lastName)"
        return buildObjectUpdate(
            localID: localID,
            fullID: agentID,
            pCode: 47, // PCODE_AVATAR
            x: x,
            y: y,
            z: z,
            scaleX: 0.45,
            scaleY: 0.6,
            scaleZ: 1.9,
            nameValue: nameValue,
            sequence: sequence
        )
    }

    static func buildChatFromSimulator(
        fromName: String,
        sourceID: UUID,
        chatType: UInt8,
        x: Float,
        y: Float,
        z: Float,
        message: String,
        sequence: UInt32
    ) -> Data {
        var writer = WireWriter()
        writer.writeStringVar1(fromName)
        writer.writeUUID(sourceID)
        writer.writeUUID(sourceID) // OwnerID
        writer.writeUInt8(1) // SourceType = Agent
        writer.writeUInt8(chatType)
        writer.writeUInt8(1) // Audible = Fully
        writer.writeFloat32LE(x)
        writer.writeFloat32LE(y)
        writer.writeFloat32LE(z)
        writer.writeStringVar2(message)
        return encodePacket(
            messageID: LocalRegionWireMessageID.chatFromSimulator,
            body: writer.data,
            sequence: sequence,
            reliable: true
        )
    }

    static func buildLogoutReply(
        agentID: UUID,
        sessionID: UUID,
        sequence: UInt32
    ) -> Data {
        var writer = WireWriter()
        writer.writeUUID(agentID)
        writer.writeUUID(sessionID)
        writer.writeUInt8(0) // InventoryData count = 0
        return encodePacket(
            messageID: LocalRegionWireMessageID.logoutReply,
            body: writer.data,
            sequence: sequence,
            reliable: true
        )
    }

    private static func buildObjectUpdate(
        localID: UInt32,
        fullID: UUID,
        pCode: UInt8,
        x: Float,
        y: Float,
        z: Float,
        scaleX: Float,
        scaleY: Float,
        scaleZ: Float,
        nameValue: String,
        sequence: UInt32
    ) -> Data {
        let zeroUUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        var objectDataBlock = WireWriter()
        // 60-byte standard ObjectData: Position, Velocity, Acceleration, Rotation, AngularVelocity.
        objectDataBlock.writeFloat32LE(x)
        objectDataBlock.writeFloat32LE(y)
        objectDataBlock.writeFloat32LE(z)
        for _ in 0 ..< 12 { objectDataBlock.writeFloat32LE(0) }

        var writer = WireWriter()
        // RegionData
        writer.writeUInt64LE(regionHandle)
        writer.writeUInt16LE(0xFFFF) // TimeDilation = 1.0
        // ObjectData (1 entry)
        writer.writeUInt8(1)
        writer.writeUInt32LE(localID)
        writer.writeUInt8(0) // State
        writer.writeUUID(fullID)
        writer.writeUInt32LE(0) // CRC
        writer.writeUInt8(pCode)
        writer.writeUInt8(3) // Material = Wood
        writer.writeUInt8(0) // ClickAction
        writer.writeFloat32LE(scaleX)
        writer.writeFloat32LE(scaleY)
        writer.writeFloat32LE(scaleZ)
        writer.writeBytesVar1(objectDataBlock.data)
        writer.writeUInt32LE(0) // ParentID
        writer.writeUInt32LE(0) // UpdateFlags
        writer.writeUInt8(16) // PathCurve = Line
        writer.writeUInt8(1) // ProfileCurve = Square
        writer.writeUInt16LE(0) // PathBegin
        writer.writeUInt16LE(0) // PathEnd
        writer.writeUInt8(100) // PathScaleX
        writer.writeUInt8(100) // PathScaleY
        writer.writeUInt8(0) // PathShearX
        writer.writeUInt8(0) // PathShearY
        writer.writeUInt8(0) // PathTwist
        writer.writeUInt8(0) // PathTwistBegin
        writer.writeUInt8(0) // PathRadiusOffset
        writer.writeUInt8(0) // PathTaperX
        writer.writeUInt8(0) // PathTaperY
        writer.writeUInt8(0) // PathRevolutions
        writer.writeUInt8(0) // PathSkew
        writer.writeUInt16LE(0) // ProfileBegin
        writer.writeUInt16LE(0) // ProfileEnd
        writer.writeUInt16LE(0) // ProfileHollow
        writer.writeBytesVar2(Data()) // TextureEntry
        writer.writeBytesVar1(Data()) // TextureAnim
        writer.writeStringVar2(nameValue)
        writer.writeBytesVar2(Data()) // Data
        writer.writeStringVar1("") // Text
        writer.writeUInt8(0)
        writer.writeUInt8(0)
        writer.writeUInt8(0)
        writer.writeUInt8(255) // TextColor
        writer.writeStringVar1("") // MediaURL
        writer.writeBytesVar1(Data()) // PSBlock
        writer.writeBytesVar1(Data()) // ExtraParams
        writer.writeUUID(zeroUUID) // Sound
        writer.writeUUID(zeroUUID) // OwnerID
        writer.writeFloat32LE(0) // Gain
        writer.writeUInt8(0) // Flags
        writer.writeFloat32LE(0) // Radius
        writer.writeUInt8(0) // JointType
        for _ in 0 ..< 6 { writer.writeFloat32LE(0) } // JointPivot + JointAxisOrAnchor

        return encodePacket(
            messageID: LocalRegionWireMessageID.objectUpdate,
            body: writer.data,
            sequence: sequence,
            reliable: true
        )
    }

    private static func zeroDecode(_ input: [UInt8]) -> [UInt8]? {
        var output: [UInt8] = []
        output.reserveCapacity(input.count * 2)
        var index = 0
        while index < input.count {
            let byte = input[index]
            index += 1
            if byte == 0 {
                guard index < input.count else { return nil }
                let count = Int(input[index])
                index += 1
                if count > 0 {
                    output.append(contentsOf: repeatElement(0, count: count))
                }
            } else {
                output.append(byte)
            }
            if output.count > 65_536 {
                return nil
            }
        }
        return output
    }
}

// MARK: - Low-level wire helpers

private struct MSBFirstBitWriter {
    private var bytes: [UInt8] = []
    private var currentByte: UInt8 = 0
    private var bitCount = 0

    mutating func writeBits(_ value: UInt32, count: Int) {
        guard count > 0 else { return }
        for shift in stride(from: count - 1, through: 0, by: -1) {
            let bit = UInt8((value >> shift) & 1)
            currentByte = (currentByte << 1) | bit
            bitCount += 1
            if bitCount == 8 {
                bytes.append(currentByte)
                currentByte = 0
                bitCount = 0
            }
        }
    }

    mutating func finish() -> [UInt8] {
        if bitCount > 0 {
            bytes.append(currentByte << (8 - bitCount))
            currentByte = 0
            bitCount = 0
        }
        return bytes
    }
}

private struct WireReader {
    private let bytes: [UInt8]
    private var offset = 0

    init(data: Data) {
        bytes = Array(data)
    }

    mutating func skip(_ count: Int) -> Bool {
        guard offset + count <= bytes.count else { return false }
        offset += count
        return true
    }

    mutating func readUInt8() -> UInt8? {
        guard offset < bytes.count else { return nil }
        defer { offset += 1 }
        return bytes[offset]
    }

    mutating func readUInt16LE() -> UInt16? {
        guard offset + 2 <= bytes.count else { return nil }
        defer { offset += 2 }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    mutating func readUInt32LE() -> UInt32? {
        guard offset + 4 <= bytes.count else { return nil }
        defer { offset += 4 }
        return UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    mutating func readInt32LE() -> Int32? {
        readUInt32LE().map { Int32(bitPattern: $0) }
    }

    mutating func readUUID() -> UUID? {
        guard offset + 16 <= bytes.count else { return nil }
        let b = bytes[offset ..< offset + 16]
        offset += 16
        return UUID(uuid: (
            b[b.startIndex], b[b.startIndex + 1], b[b.startIndex + 2], b[b.startIndex + 3],
            b[b.startIndex + 4], b[b.startIndex + 5], b[b.startIndex + 6], b[b.startIndex + 7],
            b[b.startIndex + 8], b[b.startIndex + 9], b[b.startIndex + 10], b[b.startIndex + 11],
            b[b.startIndex + 12], b[b.startIndex + 13], b[b.startIndex + 14], b[b.startIndex + 15]
        ))
    }

    mutating func readStringVar2() -> String? {
        guard let length = readUInt16LE().map(Int.init), offset + length <= bytes.count else {
            return nil
        }
        var slice = Array(bytes[offset ..< offset + length])
        offset += length
        while slice.last == 0 {
            slice.removeLast()
        }
        return String(decoding: slice, as: UTF8.self)
    }
}

private struct WireWriter {
    private(set) var data = Data()

    mutating func writeUInt8(_ value: UInt8) {
        data.append(value)
    }

    mutating func writeUInt16LE(_ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    mutating func writeUInt32LE(_ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    mutating func writeInt32LE(_ value: Int32) {
        writeUInt32LE(UInt32(bitPattern: value))
    }

    mutating func writeUInt64LE(_ value: UInt64) {
        for shift in 0 ..< 8 {
            data.append(UInt8((value >> (shift * 8)) & 0xFF))
        }
    }

    mutating func writeFloat32LE(_ value: Float) {
        writeUInt32LE(value.bitPattern)
    }

    mutating func writeUUID(_ uuid: UUID) {
        let u = uuid.uuid
        data.append(contentsOf: [
            u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7,
            u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15,
        ])
    }

    mutating func writeBytesVar1(_ payload: Data) {
        let capped = payload.prefix(255)
        writeUInt8(UInt8(capped.count))
        data.append(capped)
    }

    mutating func writeBytesVar2(_ payload: Data) {
        let capped = payload.prefix(65_535)
        writeUInt16LE(UInt16(capped.count))
        data.append(capped)
    }

    mutating func writeStringVar1(_ text: String) {
        if text.isEmpty {
            writeUInt8(0)
            return
        }
        var bytes = Array(text.utf8.prefix(254))
        bytes.append(0)
        writeUInt8(UInt8(bytes.count))
        data.append(contentsOf: bytes)
    }

    mutating func writeStringVar2(_ text: String) {
        if text.isEmpty {
            writeUInt16LE(0)
            return
        }
        var bytes = Array(text.utf8.prefix(65_534))
        bytes.append(0)
        writeUInt16LE(UInt16(bytes.count))
        data.append(contentsOf: bytes)
    }
}

// MARK: - Pure-Swift protocol state machine (shared by Network server & unit tests)

enum LocalRegionHTTPAction: Equatable {
    case respond(LocalRegionHTTPResponse)
    case longPollEventQueue(delayMilliseconds: Int, response: LocalRegionHTTPResponse)
}

struct LocalRegionUDPAction: Equatable {
    enum Recipient: Equatable {
        case sender
        case peer(String)
        case allPeers
    }

    let recipient: Recipient
    let datagram: Data
}

final class LocalRegionEngineState {
    struct SessionRecord {
        let token: String
        let circuitCode: UInt32
        let agentID: UUID
        let sessionID: UUID
        let secureSessionID: UUID
        let firstName: String
        let lastName: String
        let inventoryRoot: UUID
    }

    struct PeerState {
        let peerID: String
        let circuitCode: UInt32
        let agentID: UUID
        let sessionID: UUID
        let firstName: String
        let lastName: String
        var x: Float
        var y: Float
        var z: Float
        var nextSequence: UInt32
    }

    private let lock = NSLock()
    private let advertisedHost: String
    private let httpPort: Int
    private let udpPort: Int
    private let shareable: Bool
    private let inviteCode: String?
    private let activeSecret: String?
    private let eventQueuePollMilliseconds: Int

    private var sessionsByToken: [String: SessionRecord] = [:]
    private var sessionsByCircuitCode: [UInt32: SessionRecord] = [:]
    private var peersByID: [String: PeerState] = [:]
    private var eventQueueCounter = 0

    init(
        advertisedHost: String,
        httpPort: Int,
        udpPort: Int,
        shareable: Bool,
        inviteCode: String?,
        activeSecret: String?,
        eventQueuePollMilliseconds: Int = LocalRegion.eventQueuePollMilliseconds
    ) {
        self.advertisedHost = advertisedHost
        self.httpPort = httpPort
        self.udpPort = udpPort
        self.shareable = shareable
        self.inviteCode = inviteCode
        self.activeSecret = activeSecret
        self.eventQueuePollMilliseconds = eventQueuePollMilliseconds
    }

    func handleHTTP(_ request: LocalRegionHTTPRequest) -> LocalRegionHTTPAction {
        let path = request.path
        if request.method == "GET", path == "/get_grid_info" {
            let xml = LocalRegion.gridInfoXML(host: advertisedHost, httpPort: httpPort)
            return .respond(LocalRegionHTTPResponse(
                statusCode: 200,
                reasonPhrase: "OK",
                contentType: "application/xml; charset=utf-8",
                body: Data(xml.utf8)
            ))
        }

        if request.method == "POST", path == "/login" || path == "/" {
            return .respond(handleLogin(body: request.body))
        }

        if path.hasPrefix("/seed/") {
            let token = String(path.dropFirst("/seed/".count))
            guard session(forToken: token) != nil else {
                return .respond(LocalRegionHTTPResponse(statusCode: 404, reasonPhrase: "Not Found"))
            }
            let body = LocalRegionLLSD.encodeSeedCapabilities(
                host: advertisedHost,
                httpPort: httpPort,
                token: token
            )
            return .respond(LocalRegionHTTPResponse(
                statusCode: 200,
                reasonPhrase: "OK",
                contentType: "application/llsd+xml; charset=utf-8",
                body: body
            ))
        }

        if path.hasPrefix("/eq/") {
            let token = String(path.dropFirst("/eq/".count))
            guard session(forToken: token) != nil else {
                return .respond(LocalRegionHTTPResponse(statusCode: 404, reasonPhrase: "Not Found"))
            }
            let nextID = nextEventQueueID()
            let response = LocalRegionHTTPResponse(
                statusCode: 200,
                reasonPhrase: "OK",
                contentType: "application/llsd+xml; charset=utf-8",
                body: LocalRegionLLSD.encodeEmptyEventQueue(id: nextID)
            )
            return .longPollEventQueue(
                delayMilliseconds: eventQueuePollMilliseconds,
                response: response
            )
        }

        if path.hasPrefix("/inv/") {
            let token = String(path.dropFirst("/inv/".count))
            guard let session = session(forToken: token) else {
                return .respond(LocalRegionHTTPResponse(statusCode: 404, reasonPhrase: "Not Found"))
            }
            let requestedIDs = LocalRegionLLSD.parseRequestedFolderIDs(from: request.body)
            let body = LocalRegionLLSD.encodeInventoryDescendents(
                agentID: session.agentID,
                rootID: session.inventoryRoot,
                requestedFolderIDs: requestedIDs
            )
            return .respond(LocalRegionHTTPResponse(
                statusCode: 200,
                reasonPhrase: "OK",
                contentType: "application/llsd+xml; charset=utf-8",
                body: body
            ))
        }

        return .respond(LocalRegionHTTPResponse(statusCode: 404, reasonPhrase: "Not Found"))
    }

    func handleUDPDatagram(_ data: Data, from peerID: String) -> [LocalRegionUDPAction] {
        guard let packet = LocalRegionWireCodec.decodePacket(data) else {
            return []
        }

        var actions: [LocalRegionUDPAction] = []
        if packet.isReliable {
            let ackSeq = nextSequenceForPeer(peerID) ?? 1
            actions.append(LocalRegionUDPAction(
                recipient: .sender,
                datagram: LocalRegionWireCodec.buildPacketAck(
                    ackedSequence: packet.sequence,
                    sequence: ackSeq
                )
            ))
        }

        guard let message = LocalRegionWireCodec.decodeMessage(packet) else {
            return actions
        }

        switch message {
        case .useCircuitCode(let circuitCode, let sessionID, let agentID):
            registerPeer(peerID: peerID, circuitCode: circuitCode, sessionID: sessionID, agentID: agentID)

        case .completeAgentMovement(let agentID, let sessionID, let circuitCode):
            actions.append(contentsOf: completeMovement(
                peerID: peerID,
                agentID: agentID,
                sessionID: sessionID,
                circuitCode: circuitCode
            ))

        case .agentUpdate(_, _, let controlFlags):
            if let update = applyAgentMovement(peerID: peerID, controlFlags: controlFlags) {
                actions.append(update)
            }

        case .chatFromViewer(_, _, let text, let chatType, let channel):
            if channel == 0, !text.isEmpty {
                actions.append(contentsOf: broadcastChat(from: peerID, message: text, chatType: chatType))
            }

        case .logoutRequest(let agentID, let sessionID):
            actions.append(contentsOf: handleLogout(peerID: peerID, agentID: agentID, sessionID: sessionID))

        case .startPingCheck(let pingID):
            let seq = nextSequenceForPeer(peerID) ?? 1
            actions.append(LocalRegionUDPAction(
                recipient: .sender,
                datagram: LocalRegionWireCodec.buildCompletePingCheck(pingID: pingID, sequence: seq)
            ))

        case .packetAck, .unknown:
            break
        }

        return actions
    }

    func activePeerPosition(for peerID: String) -> (x: Float, y: Float, z: Float)? {
        lock.lock()
        defer { lock.unlock() }
        guard let peer = peersByID[peerID] else { return nil }
        return (peer.x, peer.y, peer.z)
    }

    func activePeerIDs() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(peersByID.keys)
    }

    func removePeer(_ peerID: String) {
        lock.lock()
        peersByID.removeValue(forKey: peerID)
        lock.unlock()
    }

    // MARK: - Private HTTP handlers

    private func handleLogin(body: Data) -> LocalRegionHTTPResponse {
        guard let call = LocalRegionXmlRpc.parseMethodCall(body),
              call.methodName == "login_to_simulator" else {
            return LocalRegionHTTPResponse(
                statusCode: 400,
                reasonPhrase: "Bad Request",
                contentType: "text/xml; charset=utf-8",
                body: LocalRegionXmlRpc.encodeMethodResponse([
                    ("login", .string("false")),
                    ("reason", .string("bad_request")),
                    ("message", .string("Invalid XML-RPC login request.")),
                ])
            )
        }

        let submittedPassword = call.params["passwd"] ?? ""
        guard isPasswordAuthorized(submittedPassword) else {
            return LocalRegionHTTPResponse(
                statusCode: 200,
                reasonPhrase: "OK",
                contentType: "text/xml; charset=utf-8",
                body: LocalRegionXmlRpc.encodeMethodResponse([
                    ("login", .string("false")),
                    ("reason", .string("key")),
                    ("message", .string("Invalid local region invite code.")),
                ])
            )
        }

        let firstName = LocalRegion.normalizeName(call.params["first"], fallback: "Resident")
        let lastName = LocalRegion.normalizeName(call.params["last"], fallback: "Visitor")
        let agentID = LocalRegion.agentID(first: firstName, last: lastName)
        let inventoryRoot = LocalRegion.inventoryRootID(first: firstName, last: lastName)
        let sessionID = UUID()
        let secureSessionID = UUID()
        let circuitCode = UInt32.random(in: 1 ... UInt32(Int32.max))
        let token = UUID().uuidString.lowercased()

        let record = SessionRecord(
            token: token,
            circuitCode: circuitCode,
            agentID: agentID,
            sessionID: sessionID,
            secureSessionID: secureSessionID,
            firstName: firstName,
            lastName: lastName,
            inventoryRoot: inventoryRoot
        )

        lock.lock()
        sessionsByToken[token] = record
        sessionsByCircuitCode[circuitCode] = record
        lock.unlock()

        let skeleton = LocalRegion.inventorySkeleton(root: inventoryRoot)
        let skeletonEntries: [LocalRegionXmlRpcValue] = skeleton.map { folder in
            .dictionary([
                ("folder_id", .string(folder.id.uuidString.lowercased())),
                ("parent_id", .string(folder.parentID.uuidString.lowercased())),
                ("name", .string(folder.name)),
                ("type_default", .int(folder.type)),
                ("version", .int(1)),
            ])
        }

        let regionX = LocalRegion.regionX * 256
        let regionY = LocalRegion.regionY * 256
        let seedURL = "http://\(advertisedHost):\(httpPort)/seed/\(token)"
        let home = "{'region_handle':[r\(regionX),r\(regionY)], 'position':[r128,r128,r25], 'look_at':[r1,r0,r0]}"

        let responseBody = LocalRegionXmlRpc.encodeMethodResponse([
            ("login", .string("true")),
            ("first_name", .string(firstName)),
            ("last_name", .string(lastName)),
            ("agent_id", .string(agentID.uuidString.lowercased())),
            ("session_id", .string(sessionID.uuidString.lowercased())),
            ("secure_session_id", .string(secureSessionID.uuidString.lowercased())),
            ("circuit_code", .int(Int(circuitCode))),
            ("sim_ip", .string(advertisedHost)),
            ("sim_port", .int(udpPort)),
            ("seed_capability", .string(seedURL)),
            ("region_x", .int(regionX)),
            ("region_y", .int(regionY)),
            ("region_size_x", .int(256)),
            ("region_size_y", .int(256)),
            ("start_location", .string("last")),
            ("look_at", .string("[r1,r0,r0]")),
            ("home", .string(home)),
            ("message", .string("Welcome to \(LocalRegion.regionName)")),
            ("inventory-root", .array([
                .dictionary([("folder_id", .string(inventoryRoot.uuidString.lowercased()))]),
            ])),
            ("inventory-skeleton", .array(skeletonEntries)),
            ("buddy-list", .array([])),
        ])

        return LocalRegionHTTPResponse(
            statusCode: 200,
            reasonPhrase: "OK",
            contentType: "text/xml; charset=utf-8",
            body: responseBody
        )
    }

    private func isPasswordAuthorized(_ submitted: String) -> Bool {
        if let activeSecret, !activeSecret.isEmpty {
            let expectedActiveHash = LocalRegion.hashPassword(activeSecret)
            if LocalRegion.constantTimeEqual(submitted, expectedActiveHash)
                || LocalRegion.constantTimeEqual(submitted, activeSecret) {
                return true
            }
        }

        if shareable {
            guard let inviteCode, !inviteCode.isEmpty else {
                return false
            }
            let expectedInviteHash = LocalRegion.hashPassword(inviteCode)
            return LocalRegion.constantTimeEqual(submitted, expectedInviteHash)
                || LocalRegion.constantTimeEqual(submitted, inviteCode)
        }

        // Device-only loopback mode: allow blank password or active secret.
        if submitted.isEmpty
            || LocalRegion.constantTimeEqual(submitted, LocalRegion.hashPassword("")) {
            return true
        }
        return false
    }

    private func session(forToken token: String) -> SessionRecord? {
        lock.lock()
        defer { lock.unlock() }
        return sessionsByToken[token]
    }

    private func nextEventQueueID() -> Int {
        lock.lock()
        defer { lock.unlock() }
        eventQueueCounter += 1
        return eventQueueCounter
    }

    // MARK: - Private UDP handlers

    private func nextSequenceForPeer(_ peerID: String) -> UInt32? {
        lock.lock()
        defer { lock.unlock() }
        guard var peer = peersByID[peerID] else { return nil }
        let seq = peer.nextSequence
        peer.nextSequence &+= 1
        peersByID[peerID] = peer
        return seq
    }

    private func registerPeer(peerID: String, circuitCode: UInt32, sessionID: UUID, agentID: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard let session = sessionsByCircuitCode[circuitCode],
              session.sessionID == sessionID,
              session.agentID == agentID else {
            return
        }
        if peersByID[peerID] == nil {
            peersByID[peerID] = PeerState(
                peerID: peerID,
                circuitCode: circuitCode,
                agentID: session.agentID,
                sessionID: session.sessionID,
                firstName: session.firstName,
                lastName: session.lastName,
                x: 128,
                y: 128,
                z: LocalRegion.terrainHeight + 1,
                nextSequence: 2
            )
        }
    }

    private func completeMovement(
        peerID: String,
        agentID: UUID,
        sessionID: UUID,
        circuitCode: UInt32
    ) -> [LocalRegionUDPAction] {
        lock.lock()
        if peersByID[peerID] == nil,
           let session = sessionsByCircuitCode[circuitCode],
           session.sessionID == sessionID,
           session.agentID == agentID {
            peersByID[peerID] = PeerState(
                peerID: peerID,
                circuitCode: circuitCode,
                agentID: session.agentID,
                sessionID: session.sessionID,
                firstName: session.firstName,
                lastName: session.lastName,
                x: 128,
                y: 128,
                z: LocalRegion.terrainHeight + 1,
                nextSequence: 2
            )
        }
        guard var peer = peersByID[peerID] else {
            lock.unlock()
            return []
        }

        var actions: [LocalRegionUDPAction] = []
        let movementSeq = peer.nextSequence
        peer.nextSequence &+= 1
        actions.append(LocalRegionUDPAction(
            recipient: .sender,
            datagram: LocalRegionWireCodec.buildAgentMovementComplete(
                agentID: peer.agentID,
                sessionID: peer.sessionID,
                x: peer.x,
                y: peer.y,
                z: peer.z,
                sequence: movementSeq
            )
        ))

        let handshakeSeq = peer.nextSequence
        peer.nextSequence &+= 1
        actions.append(LocalRegionUDPAction(
            recipient: .sender,
            datagram: LocalRegionWireCodec.buildRegionHandshake(sequence: handshakeSeq)
        ))

        let terrainPackets = LocalRegionWireCodec.buildFlatTerrainLayerDataPackets(
            height: LocalRegion.terrainHeight,
            startingSequence: peer.nextSequence
        )
        peer.nextSequence &+= UInt32(terrainPackets.count)
        for terrainPacket in terrainPackets {
            actions.append(LocalRegionUDPAction(recipient: .sender, datagram: terrainPacket))
        }

        for sceneObject in LocalRegion.sceneObjects {
            let seq = peer.nextSequence
            peer.nextSequence &+= 1
            actions.append(LocalRegionUDPAction(
                recipient: .sender,
                datagram: LocalRegionWireCodec.buildPrimObjectUpdate(sceneObject, sequence: seq)
            ))
        }

        let avatarSeq = peer.nextSequence
        peer.nextSequence &+= 1
        actions.append(LocalRegionUDPAction(
            recipient: .sender,
            datagram: LocalRegionWireCodec.buildAvatarObjectUpdate(
                agentID: peer.agentID,
                firstName: peer.firstName,
                lastName: peer.lastName,
                x: peer.x,
                y: peer.y,
                z: peer.z,
                sequence: avatarSeq
            )
        ))

        peersByID[peerID] = peer
        lock.unlock()
        return actions
    }

    private func applyAgentMovement(peerID: String, controlFlags: UInt32) -> LocalRegionUDPAction? {
        let movementMask = LocalRegion.controlForward
            | LocalRegion.controlBack
            | LocalRegion.controlLeft
            | LocalRegion.controlRight
        guard (controlFlags & movementMask) != 0 else { return nil }

        lock.lock()
        guard var peer = peersByID[peerID] else {
            lock.unlock()
            return nil
        }
        let next = LocalRegion.applyMovement(x: peer.x, y: peer.y, controls: controlFlags)
        peer.x = next.x
        peer.y = next.y
        peer.z = next.z
        let seq = peer.nextSequence
        peer.nextSequence &+= 1
        peersByID[peerID] = peer
        lock.unlock()

        return LocalRegionUDPAction(
            recipient: .allPeers,
            datagram: LocalRegionWireCodec.buildAvatarObjectUpdate(
                agentID: peer.agentID,
                firstName: peer.firstName,
                lastName: peer.lastName,
                x: peer.x,
                y: peer.y,
                z: peer.z,
                sequence: seq
            )
        )
    }

    private func broadcastChat(
        from peerID: String,
        message: String,
        chatType: UInt8
    ) -> [LocalRegionUDPAction] {
        lock.lock()
        guard let sender = peersByID[peerID] else {
            lock.unlock()
            return []
        }
        let senderName = "\(sender.firstName) \(sender.lastName)"
        var actions: [LocalRegionUDPAction] = []
        for (targetID, var targetPeer) in peersByID {
            let seq = targetPeer.nextSequence
            targetPeer.nextSequence &+= 1
            peersByID[targetID] = targetPeer
            actions.append(LocalRegionUDPAction(
                recipient: .peer(targetID),
                datagram: LocalRegionWireCodec.buildChatFromSimulator(
                    fromName: senderName,
                    sourceID: sender.agentID,
                    chatType: chatType,
                    x: sender.x,
                    y: sender.y,
                    z: sender.z,
                    message: message,
                    sequence: seq
                )
            ))
        }
        lock.unlock()
        return actions
    }

    private func handleLogout(
        peerID: String,
        agentID: UUID,
        sessionID: UUID
    ) -> [LocalRegionUDPAction] {
        lock.lock()
        let peer = peersByID.removeValue(forKey: peerID)
        let seq = peer?.nextSequence ?? 1
        lock.unlock()
        return [
            LocalRegionUDPAction(
                recipient: .sender,
                datagram: LocalRegionWireCodec.buildLogoutReply(
                    agentID: agentID,
                    sessionID: sessionID,
                    sequence: seq
                )
            ),
        ]
    }
}

import Foundation

/// Pure-Swift protocol engine for the embedded On-device Local Region
/// simulator (`Linkpoint Local`): HTTP request parsing with size caps,
/// XML-RPC `login_to_simulator`, LLSD capabilities (`/seed`, `/eq`, `/inv`),
/// and Second Life / OpenSim UDP circuit packet handling (`UseCircuitCode`,
/// `CompleteAgentMovement`, `AgentUpdate`, `ChatFromViewer`, `LogoutRequest`,
/// `PacketAck`, `AgentMovementComplete`, `RegionHandshake`, 256 flat 24 m
/// `LayerData` patches, starter prims, and avatar `ObjectUpdate`).
///
/// Kept free of `Network.framework` and Apple-only imports so `LinkpointCore`
/// and `swift test` compile and test every protocol path on both Apple and
/// Linux hosts.
enum LocalRegionProtocol {
    // MARK: - Password Hashing & Verification

    /// Matches `LoginClient.hashPassword(password, truncate: false)`:
    /// returns `"$1$" + md5Hex(password)` unless already hashed.
    static func hashPassword(_ password: String) -> String {
        if password.count == 35 || password.hasPrefix("$1$") {
            return password
        }
        return "$1$" + md5Hex(password)
    }

    /// Lowercase 32-char hex MD5 of UTF-8 bytes via `LocalRegion.md5`.
    static func md5Hex(_ text: String) -> String {
        LocalRegion.md5(Array(text.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// Constant-time string comparison over UTF-8 bytes so secret checks
    /// do not leak prefix length via timing.
    static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for index in 0 ..< a.count {
            diff |= a[index] ^ b[index]
        }
        return diff == 0
    }

    /// Verifies an incoming XML-RPC `passwd` against the accepted secrets
    /// (both raw and `$1$<md5>` hashed forms).
    static func verifyPassword(receivedPasswd: String, acceptedSecrets: [String]) -> Bool {
        guard !receivedPasswd.isEmpty else { return false }
        var matched = false
        for secret in acceptedSecrets where !secret.isEmpty {
            let hashed = hashPassword(secret)
            if constantTimeEquals(receivedPasswd, hashed) || constantTimeEquals(receivedPasswd, secret) {
                matched = true
            }
        }
        return matched
    }

    // MARK: - XML Escaping

    static func escapeXML(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for char in text {
            switch char {
            case "&":
                result.append("&amp;")
            case "<":
                result.append("&lt;")
            case ">":
                result.append("&gt;")
            case "\"":
                result.append("&quot;")
            default:
                result.append(char)
            }
        }
        return result
    }

    static func unescapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    // MARK: - XML-RPC Value, Parser & Encoder

    enum XmlRpcValue: Equatable {
        case string(String)
        case int(Int)
        case boolean(Bool)
        case array([XmlRpcValue])
        case structValue([(String, XmlRpcValue)])

        static func == (lhs: XmlRpcValue, rhs: XmlRpcValue) -> Bool {
            switch (lhs, rhs) {
            case (.string(let a), .string(let b)):
                return a == b
            case (.int(let a), .int(let b)):
                return a == b
            case (.boolean(let a), .boolean(let b)):
                return a == b
            case (.array(let a), .array(let b)):
                return a == b
            case (.structValue(let a), .structValue(let b)):
                guard a.count == b.count else { return false }
                return zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
            default:
                return false
            }
        }

        var stringValue: String? {
            if case .string(let value) = self { return value }
            return nil
        }

        var intValue: Int? {
            if case .int(let value) = self { return value }
            return nil
        }
    }

    struct XmlRpcMethodCall: Equatable {
        let methodName: String
        let params: [String: XmlRpcValue]
    }

    /// Parses an XML-RPC `<methodCall>` with a single `<struct>` parameter
    /// (as sent by `LoginClient.login`). Rejects `<!DOCTYPE` / `<!ENTITY`
    /// declarations to prevent XXE.
    static func parseXmlRpcMethodCall(_ xml: String) -> XmlRpcMethodCall? {
        if xml.range(of: "<!DOCTYPE", options: .caseInsensitive) != nil
            || xml.range(of: "<!ENTITY", options: .caseInsensitive) != nil {
            return nil
        }
        guard let methodName = extractTagContent(in: xml, tag: "methodName")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !methodName.isEmpty else {
            return nil
        }
        guard let structRange = extractTagRange(in: xml, tag: "struct") else {
            return XmlRpcMethodCall(methodName: methodName, params: [:])
        }
        let structBody = String(xml[structRange])
        let members = parseXmlRpcStructMembers(structBody)
        return XmlRpcMethodCall(methodName: methodName, params: members)
    }

    /// Encodes a single XML-RPC `<methodResponse>` value.
    static func encodeXmlRpcResponse(_ value: XmlRpcValue) -> String {
        var out = "<?xml version=\"1.0\"?>\n<methodResponse>\n<params>\n<param>\n"
        appendXmlRpcValue(value, to: &out)
        out.append("\n</param>\n</params>\n</methodResponse>\n")
        return out
    }

    private static func appendXmlRpcValue(_ value: XmlRpcValue, to out: inout String) {
        out.append("<value>")
        switch value {
        case .string(let text):
            out.append("<string>")
            out.append(escapeXML(text))
            out.append("</string>")
        case .int(let number):
            out.append("<int>\(number)</int>")
        case .boolean(let flag):
            out.append("<boolean>\(flag ? 1 : 0)</boolean>")
        case .array(let items):
            out.append("<array><data>")
            for item in items {
                appendXmlRpcValue(item, to: &out)
            }
            out.append("</data></array>")
        case .structValue(let pairs):
            out.append("<struct>")
            for (key, val) in pairs {
                out.append("<member><name>")
                out.append(escapeXML(key))
                out.append("</name>")
                appendXmlRpcValue(val, to: &out)
                out.append("</member>")
            }
            out.append("</struct>")
        }
        out.append("</value>")
    }

    private static func parseXmlRpcStructMembers(_ body: String) -> [String: XmlRpcValue] {
        var result: [String: XmlRpcValue] = [:]
        var cursor = body.startIndex
        while let memberStart = body.range(of: "<member>", range: cursor ..< body.endIndex) {
            guard let memberEnd = findMatchingCloseTag(
                in: body,
                tag: "member",
                from: memberStart.upperBound
            ) else {
                break
            }
            let memberSlice = String(body[memberStart.upperBound ..< memberEnd.lowerBound])
            if let name = extractTagContent(in: memberSlice, tag: "name")
                .map({ unescapeXML($0).trimmingCharacters(in: .whitespacesAndNewlines) }),
               let valueRange = extractTagRange(in: memberSlice, tag: "value") {
                let valueSlice = String(memberSlice[valueRange])
                result[name] = parseXmlRpcValueBody(valueSlice)
            }
            cursor = memberEnd.upperBound
        }
        return result
    }

    private static func parseXmlRpcValueBody(_ body: String) -> XmlRpcValue {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if let inner = extractTagContent(in: trimmed, tag: "string") {
            return .string(unescapeXML(inner))
        }
        if let inner = extractTagContent(in: trimmed, tag: "int")
            ?? extractTagContent(in: trimmed, tag: "i4") {
            return .int(Int(inner.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
        }
        if let inner = extractTagContent(in: trimmed, tag: "boolean") {
            let norm = inner.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return .boolean(norm == "1" || norm == "true")
        }
        if trimmed.contains("<array>") {
            return .array([])
        }
        if trimmed.contains("<struct>") {
            return .structValue([])
        }
        return .string(unescapeXML(trimmed))
    }

    private static func extractTagContent(in text: String, tag: String) -> String? {
        guard let range = extractTagRange(in: text, tag: tag) else { return nil }
        return String(text[range])
    }

    private static func extractTagRange(in text: String, tag: String) -> Range<String.Index>? {
        let openTag = "<\(tag)>"
        guard let openRange = text.range(of: openTag) else { return nil }
        guard let closeRange = findMatchingCloseTag(in: text, tag: tag, from: openRange.upperBound) else {
            return nil
        }
        return openRange.upperBound ..< closeRange.lowerBound
    }

    private static func findMatchingCloseTag(
        in text: String,
        tag: String,
        from start: String.Index
    ) -> Range<String.Index>? {
        let openTag = "<\(tag)>"
        let closeTag = "</\(tag)>"
        var depth = 1
        var cursor = start
        while cursor < text.endIndex {
            let nextOpen = text.range(of: openTag, range: cursor ..< text.endIndex)
            let nextClose = text.range(of: closeTag, range: cursor ..< text.endIndex)
            guard let closeRange = nextClose else { return nil }
            if let openRange = nextOpen, openRange.lowerBound < closeRange.lowerBound {
                depth += 1
                cursor = openRange.upperBound
            } else {
                depth -= 1
                if depth == 0 {
                    return closeRange
                }
                cursor = closeRange.upperBound
            }
        }
        return nil
    }

    // MARK: - LLSD XML Encoder & Folder-ID Parser

    enum LlsdValue: Equatable {
        case undef
        case boolean(Bool)
        case integer(Int)
        case string(String)
        case uuid(UUID)
        case array([LlsdValue])
        case map([(String, LlsdValue)])

        static func == (lhs: LlsdValue, rhs: LlsdValue) -> Bool {
            switch (lhs, rhs) {
            case (.undef, .undef):
                return true
            case (.boolean(let a), .boolean(let b)):
                return a == b
            case (.integer(let a), .integer(let b)):
                return a == b
            case (.string(let a), .string(let b)):
                return a == b
            case (.uuid(let a), .uuid(let b)):
                return a == b
            case (.array(let a), .array(let b)):
                return a == b
            case (.map(let a), .map(let b)):
                guard a.count == b.count else { return false }
                return zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
            default:
                return false
            }
        }
    }

    static func encodeLlsd(_ value: LlsdValue) -> String {
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<llsd>"
        appendLlsdValue(value, to: &out)
        out.append("</llsd>\n")
        return out
    }

    private static func appendLlsdValue(_ value: LlsdValue, to out: inout String) {
        switch value {
        case .undef:
            out.append("<undef />")
        case .boolean(let flag):
            out.append("<boolean>\(flag ? 1 : 0)</boolean>")
        case .integer(let number):
            out.append("<integer>\(number)</integer>")
        case .string(let text):
            out.append("<string>")
            out.append(escapeXML(text))
            out.append("</string>")
        case .uuid(let id):
            out.append("<uuid>\(id.uuidString.lowercased())</uuid>")
        case .array(let items):
            out.append("<array>")
            for item in items {
                appendLlsdValue(item, to: &out)
            }
            out.append("</array>")
        case .map(let pairs):
            out.append("<map>")
            for (key, val) in pairs {
                out.append("<key>")
                out.append(escapeXML(key))
                out.append("</key>")
                appendLlsdValue(val, to: &out)
            }
            out.append("</map>")
        }
    }

    /// Extracts requested `folder_id` UUIDs from a `FetchInventoryDescendents2`
    /// LLSD XML request body.
    static func parseLlsdRequestedFolderIDs(_ xml: String) -> [UUID] {
        var ids: [UUID] = []
        var cursor = xml.startIndex
        let marker = "<key>folder_id</key>"
        while let keyRange = xml.range(of: marker, range: cursor ..< xml.endIndex) {
            let searchStart = keyRange.upperBound
            if let uuidOpen = xml.range(of: "<uuid>", range: searchStart ..< xml.endIndex),
               let uuidClose = xml.range(of: "</uuid>", range: uuidOpen.upperBound ..< xml.endIndex) {
                let raw = xml[uuidOpen.upperBound ..< uuidClose.lowerBound]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let parsed = UUID(uuidString: raw) {
                    ids.append(parsed)
                }
                cursor = uuidClose.upperBound
            } else if let strOpen = xml.range(of: "<string>", range: searchStart ..< xml.endIndex),
                      let strClose = xml.range(of: "</string>", range: strOpen.upperBound ..< xml.endIndex) {
                let raw = xml[strOpen.upperBound ..< strClose.lowerBound]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let parsed = UUID(uuidString: raw) {
                    ids.append(parsed)
                }
                cursor = strClose.upperBound
            } else {
                break
            }
        }
        return ids
    }

    // MARK: - HTTP/1.1 Framing

    struct HttpRequest: Equatable {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    enum HttpParseResult: Equatable {
        case incomplete
        case complete(HttpRequest)
        case tooLargeHeader
        case tooLargeBody
        case malformed
    }

    /// Parses one HTTP/1.1 request from a raw TCP byte buffer while enforcing
    /// `LocalRegion.maxHeaderBytes` (16 KiB) and `LocalRegion.maxBodyBytes` (1 MiB).
    static func parseHttpRequest(_ buffer: Data) -> HttpParseResult {
        let delimiter = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
        guard let headerEndRange = buffer.range(of: delimiter) else {
            if buffer.count > LocalRegion.maxHeaderBytes {
                return .tooLargeHeader
            }
            return .incomplete
        }

        let headerByteCount = headerEndRange.upperBound - buffer.startIndex
        if headerByteCount > LocalRegion.maxHeaderBytes {
            return .tooLargeHeader
        }

        let headerData = buffer[buffer.startIndex ..< headerEndRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return .malformed
        }

        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return .malformed
        }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return .malformed }
        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let path = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget

        var headers: [String: String] = [:]
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = val
        }

        let contentLength: Int
        if let rawLength = headers["content-length"] {
            guard let parsed = Int(rawLength), parsed >= 0 else {
                return .malformed
            }
            contentLength = parsed
        } else {
            contentLength = 0
        }

        if contentLength > LocalRegion.maxBodyBytes {
            return .tooLargeBody
        }

        let bodyStart = headerEndRange.upperBound
        let availableBodyBytes = buffer.endIndex - bodyStart
        if availableBodyBytes > LocalRegion.maxBodyBytes {
            return .tooLargeBody
        }
        if availableBodyBytes < contentLength {
            return .incomplete
        }

        let body = Data(buffer[bodyStart ..< (bodyStart + contentLength)])
        return .complete(HttpRequest(method: method, path: path, headers: headers, body: body))
    }

    static func encodeHttpResponse(
        status: Int,
        reason: String,
        contentType: String,
        body: Data
    ) -> Data {
        let header = "HTTP/1.1 \(status) \(reason)\r\n"
            + "Content-Type: \(contentType)\r\n"
            + "Content-Length: \(body.count)\r\n"
            + "Connection: close\r\n"
            + "\r\n"
        var out = Data(header.utf8)
        out.append(body)
        return out
    }
}

// MARK: - UDP Wire Codec (matching linkpoint-base Wire.kt / Messages.kt / TerrainDecoder.kt)

enum LocalRegionUDPCodec {
    enum PacketFlags {
        static let zeroCode: UInt8 = 0x80
        static let reliable: UInt8 = 0x40
        static let resent: UInt8 = 0x20
        static let ack: UInt8 = 0x10
    }

    enum MessageID {
        static let agentUpdate: UInt32 = 4
        static let layerData: UInt32 = 11
        static let objectUpdate: UInt32 = 12

        static let useCircuitCode: UInt32 = 0xFFFF_0003
        static let chatFromViewer: UInt32 = 0xFFFF_0050 // Low 80
        static let chatFromSimulator: UInt32 = 0xFFFF_008B // Low 139
        static let regionHandshake: UInt32 = 0xFFFF_0094 // Low 148
        static let regionHandshakeReply: UInt32 = 0xFFFF_0095 // Low 149
        static let completeAgentMovement: UInt32 = 0xFFFF_00F9 // Low 249
        static let agentMovementComplete: UInt32 = 0xFFFF_00FA // Low 250
        static let logoutRequest: UInt32 = 0xFFFF_00FC // Low 252
        static let logoutReply: UInt32 = 0xFFFF_00FD // Low 253

        static let packetAck: UInt32 = 0xFFFF_FFFB // Fixed 0xFB
    }

    struct Packet: Equatable {
        let flags: UInt8
        let sequence: UInt32
        let messageID: UInt32
        let body: Data
        let acks: [UInt32]

        var isReliable: Bool { (flags & PacketFlags.reliable) != 0 }
    }

    static func encodePacket(
        sequence: UInt32,
        flags: UInt8,
        messageID: UInt32,
        body: Data,
        appendedAcks: [UInt32] = []
    ) -> Data {
        var effectiveFlags = flags & ~PacketFlags.zeroCode & ~PacketFlags.ack
        if !appendedAcks.isEmpty {
            effectiveFlags |= PacketFlags.ack
        }
        var out = Data()
        out.reserveCapacity(6 + 4 + body.count + (appendedAcks.isEmpty ? 0 : appendedAcks.count * 4 + 1))
        out.append(effectiveFlags)
        out.append(UInt8((sequence >> 24) & 0xFF))
        out.append(UInt8((sequence >> 16) & 0xFF))
        out.append(UInt8((sequence >> 8) & 0xFF))
        out.append(UInt8(sequence & 0xFF))
        out.append(0) // extra header length

        if (messageID >> 8) == 0x00FF_FFFF {
            out.append(contentsOf: [0xFF, 0xFF, 0xFF, UInt8(messageID & 0xFF)])
        } else if (messageID >> 16) == 0xFFFF {
            out.append(contentsOf: [0xFF, 0xFF, UInt8((messageID >> 8) & 0xFF), UInt8(messageID & 0xFF)])
        } else if (messageID >> 8) == 0xFF {
            out.append(contentsOf: [0xFF, UInt8(messageID & 0xFF)])
        } else {
            out.append(UInt8(messageID & 0xFF))
        }

        out.append(body)

        if !appendedAcks.isEmpty {
            for ack in appendedAcks {
                out.append(UInt8((ack >> 24) & 0xFF))
                out.append(UInt8((ack >> 16) & 0xFF))
                out.append(UInt8((ack >> 8) & 0xFF))
                out.append(UInt8(ack & 0xFF))
            }
            out.append(UInt8(appendedAcks.count & 0xFF))
        }
        return out
    }

    static func decodePacket(_ data: Data) -> Packet? {
        let bytes = Array(data)
        guard bytes.count >= 7 else { return nil }
        let flags = bytes[0]
        let sequence = (UInt32(bytes[1]) << 24)
            | (UInt32(bytes[2]) << 16)
            | (UInt32(bytes[3]) << 8)
            | UInt32(bytes[4])
        let extra = Int(bytes[5])
        var end = bytes.count
        var acks: [UInt32] = []

        if (flags & PacketFlags.ack) != 0 {
            guard end > 6 + extra else { return nil }
            let count = Int(bytes[end - 1])
            end -= 1
            guard end - count * 4 >= 6 + extra else { return nil }
            for index in 0 ..< count {
                let offset = end - (count - index) * 4
                let ack = (UInt32(bytes[offset]) << 24)
                    | (UInt32(bytes[offset + 1]) << 16)
                    | (UInt32(bytes[offset + 2]) << 8)
                    | UInt32(bytes[offset + 3])
                acks.append(ack)
            }
            end -= count * 4
        }

        let payloadStart = 6 + extra
        guard payloadStart < end else { return nil }

        let payload: [UInt8]
        if (flags & PacketFlags.zeroCode) != 0 {
            payload = zeroDecode(bytes, from: payloadStart, to: end)
        } else {
            payload = Array(bytes[payloadStart ..< end])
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
            if payload[2] == 0xFF {
                messageID = 0xFFFF_FF00 | UInt32(payload[3])
            } else {
                messageID = 0xFFFF_0000 | (UInt32(payload[2]) << 8) | UInt32(payload[3])
            }
            bodyOffset = 4
        } else {
            return nil
        }

        let body = Data(payload[bodyOffset...])
        return Packet(flags: flags, sequence: sequence, messageID: messageID, body: body, acks: acks)
    }

    static func zeroDecode(_ src: [UInt8], from: Int, to: Int) -> [UInt8] {
        var out: [UInt8] = []
        var index = from
        while index < to {
            let byte = src[index]
            index += 1
            if byte == 0 {
                let count = index < to ? Int(src[index]) : 1
                if index < to { index += 1 }
                out.append(contentsOf: repeatElement(0, count: count))
            } else {
                out.append(byte)
            }
        }
        return out
    }

    // MARK: - Little-Endian Wire Writer & Reader

    struct WireWriter {
        private(set) var data = Data()

        mutating func u8(_ value: UInt8) { data.append(value) }
        mutating func bool(_ value: Bool) { data.append(value ? 1 : 0) }

        mutating func u16(_ value: UInt16) {
            data.append(UInt8(value & 0xFF))
            data.append(UInt8((value >> 8) & 0xFF))
        }

        mutating func u32(_ value: UInt32) {
            data.append(UInt8(value & 0xFF))
            data.append(UInt8((value >> 8) & 0xFF))
            data.append(UInt8((value >> 16) & 0xFF))
            data.append(UInt8((value >> 24) & 0xFF))
        }

        mutating func s32(_ value: Int32) {
            u32(UInt32(bitPattern: value))
        }

        mutating func u64(_ value: UInt64) {
            for shift in stride(from: 0, through: 56, by: 8) {
                data.append(UInt8((value >> shift) & 0xFF))
            }
        }

        mutating func f32(_ value: Float) {
            u32(value.bitPattern)
        }

        mutating func vec3(_ x: Float, _ y: Float, _ z: Float) {
            f32(x)
            f32(y)
            f32(z)
        }

        mutating func uuid(_ id: UUID) {
            let u = id.uuid
            data.append(contentsOf: [
                u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7,
                u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15,
            ])
        }

        mutating func str1(_ text: String) {
            var bytes = Array(text.utf8.prefix(254))
            bytes.append(0)
            u8(UInt8(bytes.count))
            data.append(contentsOf: bytes)
        }

        mutating func str2(_ text: String) {
            var bytes = Array(text.utf8.prefix(65534))
            bytes.append(0)
            u16(UInt16(bytes.count))
            data.append(contentsOf: bytes)
        }

        mutating func bin1(_ bytes: Data) {
            u8(UInt8(min(bytes.count, 255)))
            data.append(bytes.prefix(255))
        }

        mutating func bin2(_ bytes: Data) {
            u16(UInt16(min(bytes.count, 65535)))
            data.append(bytes.prefix(65535))
        }

        mutating func zeros(_ count: Int) {
            data.append(contentsOf: repeatElement(UInt8(0), count: count))
        }
    }

    struct WireReader {
        private let bytes: [UInt8]
        private var pos = 0

        init(_ data: Data) {
            self.bytes = Array(data)
        }

        var remaining: Int { bytes.count - pos }

        mutating func u8() -> UInt8? {
            guard remaining >= 1 else { return nil }
            defer { pos += 1 }
            return bytes[pos]
        }

        mutating func u16() -> UInt16? {
            guard remaining >= 2 else { return nil }
            defer { pos += 2 }
            return UInt16(bytes[pos]) | (UInt16(bytes[pos + 1]) << 8)
        }

        mutating func u32() -> UInt32? {
            guard remaining >= 4 else { return nil }
            defer { pos += 4 }
            return UInt32(bytes[pos])
                | (UInt32(bytes[pos + 1]) << 8)
                | (UInt32(bytes[pos + 2]) << 16)
                | (UInt32(bytes[pos + 3]) << 24)
        }

        mutating func s32() -> Int32? {
            u32().map { Int32(bitPattern: $0) }
        }

        mutating func f32() -> Float? {
            u32().map { Float(bitPattern: $0) }
        }

        mutating func uuid() -> UUID? {
            guard remaining >= 16 else { return nil }
            defer { pos += 16 }
            return UUID(uuid: (
                bytes[pos], bytes[pos + 1], bytes[pos + 2], bytes[pos + 3],
                bytes[pos + 4], bytes[pos + 5], bytes[pos + 6], bytes[pos + 7],
                bytes[pos + 8], bytes[pos + 9], bytes[pos + 10], bytes[pos + 11],
                bytes[pos + 12], bytes[pos + 13], bytes[pos + 14], bytes[pos + 15]
            ))
        }

        mutating func skip(_ count: Int) -> Bool {
            guard count >= 0, remaining >= count else { return false }
            pos += count
            return true
        }

        mutating func str2() -> String? {
            guard let length = u16().map(Int.init), remaining >= length else { return nil }
            var end = pos + length
            let start = pos
            pos += length
            while end > start, bytes[end - 1] == 0 {
                end -= 1
            }
            return String(decoding: bytes[start ..< end], as: UTF8.self)
        }
    }

    // MARK: - LayerData Flat Terrain Encoder (matching TerrainDecoder.kt / BitReader.kt)

    struct BitWriter {
        private var bytes: [UInt8] = []
        private var bitPos = 0

        mutating func writeBits(_ value: UInt64, count: Int) {
            var left = count
            var byteIndex = 0
            while left > 0 {
                let take = min(8, left)
                let chunk = UInt8((value >> (8 * byteIndex)) & 0xFF)
                for shift in stride(from: take - 1, through: 0, by: -1) {
                    if bitPos == 0 {
                        bytes.append(0)
                    }
                    let bit = (chunk >> shift) & 1
                    if bit != 0 {
                        bytes[bytes.count - 1] |= UInt8(0x80 >> bitPos)
                    }
                    bitPos += 1
                    if bitPos >= 8 {
                        bitPos = 0
                    }
                }
                byteIndex += 1
                left -= take
            }
        }

        mutating func writeInt(_ value: Int, count: Int) {
            writeBits(UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: value))), count: count)
        }

        mutating func writeFloat(_ value: Float) {
            writeBits(UInt64(value.bitPattern), count: 32)
        }

        var data: Data { Data(bytes) }
    }

    /// Encodes a batch of flat 16×16 terrain patches at `height` (24 m)
    /// into a `LayerData` message body compatible with `TerrainDecoder.decode`.
    /// Each patch uses `quantWBits = 0x20` (`prequant = 4`, `wordBits = 2`),
    /// `dcOffset = height`, `range = 0`, and End-Of-Block (`10`) so every
    /// reconstructed sample is exactly `height` metres.
    static func encodeFlatTerrainLayerData(
        patches: [(px: Int, py: Int)],
        height: Float = LocalRegion.terrainHeight
    ) -> Data {
        var bits = BitWriter()
        bits.writeInt(264, count: 16) // stride
        bits.writeInt(16, count: 8) // patchSize = 16
        bits.writeInt(0x4C, count: 8) // LAYER_LAND ('L')

        for patch in patches {
            bits.writeInt(0x20, count: 8) // quantWBits (!= 97 END_OF_PATCHES)
            bits.writeFloat(height) // dcOffset
            bits.writeInt(0, count: 16) // range = 0 -> exact flat height
            let patchIDs = ((patch.px & 0x1F) << 5) | (patch.py & 0x1F)
            bits.writeInt(patchIDs, count: 10)
            bits.writeBits(0b10, count: 2) // 10 = End-Of-Block (all 256 coeffs = 0)
        }
        bits.writeInt(97, count: 8) // END_OF_PATCHES

        var writer = WireWriter()
        writer.u8(0x4C) // LayerID.Type = LAYER_LAND
        writer.bin2(bits.data)
        return writer.data
    }

    // MARK: - Message Builders

    static let zeroUUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    static var regionHandle: UInt64 {
        (UInt64(LocalRegion.regionX * 256) << 32) | UInt64(LocalRegion.regionY * 256)
    }

    static func buildPacketAckBody(sequences: [UInt32]) -> Data {
        var w = WireWriter()
        w.u8(UInt8(min(sequences.count, 255)))
        for seq in sequences.prefix(255) {
            w.u32(seq)
        }
        return w.data
    }

    static func buildAgentMovementCompleteBody(
        agentID: UUID,
        sessionID: UUID,
        x: Float,
        y: Float,
        z: Float
    ) -> Data {
        var w = WireWriter()
        w.uuid(agentID)
        w.uuid(sessionID)
        w.vec3(x, y, z)
        w.vec3(1, 0, 0) // lookAt
        w.u64(regionHandle)
        w.u32(UInt32(Date().timeIntervalSince1970))
        return w.data
    }

    static func buildRegionHandshakeBody() -> Data {
        var w = WireWriter()
        w.u32(0) // RegionFlags
        w.u8(13) // SimAccess (PG)
        w.str1(LocalRegion.regionName)
        w.uuid(zeroUUID) // SimOwner
        w.bool(false) // IsEstateManager
        w.f32(LocalRegion.waterHeight)
        w.f32(1.0) // BillableFactor
        w.uuid(LocalRegion.regionID) // CacheID
        for _ in 0 ..< 4 { w.uuid(zeroUUID) } // TerrainBase0..3
        for _ in 0 ..< 4 { w.uuid(zeroUUID) } // TerrainDetail0..3
        for _ in 0 ..< 4 { w.f32(10.0) } // TerrainStartHeight0..3
        for _ in 0 ..< 4 { w.f32(20.0) } // TerrainHeightRange0..3
        return w.data
    }

    /// Builds a single-object `ObjectUpdate` body compatible with
    /// `ObjectDecoder.full` in `linkpoint-base`.
    static func buildObjectUpdateBody(
        localID: UInt32,
        fullID: UUID,
        pcode: UInt8,
        x: Float,
        y: Float,
        z: Float,
        scaleX: Float,
        scaleY: Float,
        scaleZ: Float,
        text: String = "",
        clickAction: UInt8 = 0
    ) -> Data {
        var w = WireWriter()
        w.u64(regionHandle)
        w.u16(0) // TimeDilation
        w.u8(1) // ObjectData block count = 1

        w.u32(localID)
        w.u8(0) // State
        w.uuid(fullID)
        w.u32(0) // CRC
        w.u8(pcode) // 9 = prim, 47 = avatar
        w.u8(3) // Material (wood)
        w.u8(clickAction) // ClickAction
        w.vec3(scaleX, scaleY, scaleZ)

        // 60-byte ObjectData: position (12), velocity (12), acceleration (12),
        // packed rotation quat xyz (12), angular velocity (12).
        var motion = WireWriter()
        motion.vec3(x, y, z)
        motion.zeros(24) // velocity + acceleration
        motion.vec3(0, 0, 0) // identity packed quat (w = 1 implied)
        motion.zeros(12) // angular velocity
        w.bin1(motion.data)

        w.u32(0) // ParentID
        w.u32(0) // UpdateFlags
        w.u8(16) // PathCurve (box)
        w.u8(1) // ProfileCurve (square)
        w.u16(0) // PathBegin
        w.u16(0) // PathEnd
        w.u8(100) // PathScaleX (1.0)
        w.u8(100) // PathScaleY (1.0)
        w.u8(0) // PathShearX
        w.u8(0) // PathShearY
        w.u8(0) // PathTwist
        w.u8(0) // PathTwistBegin
        w.u8(0) // PathRadiusOffset
        w.u8(0) // PathTaperX
        w.u8(0) // PathTaperY
        w.u8(0) // PathRevolutions
        w.u8(0) // PathSkew
        w.u16(0) // ProfileBegin
        w.u16(0) // ProfileEnd
        w.u16(0) // ProfileHollow
        w.bin2(Data()) // TextureEntry
        w.bin1(Data()) // TextureAnim
        w.bin2(Data()) // NameValue
        w.bin2(Data()) // Data
        w.str1(text) // Text
        w.zeros(4) // TextColor
        w.bin1(Data()) // MediaURL
        w.bin1(Data()) // PSBlock
        w.bin1(Data()) // ExtraParams
        w.uuid(zeroUUID) // Sound
        w.uuid(zeroUUID) // OwnerID
        w.f32(0) // Gain
        w.u8(0) // Flags
        w.f32(0) // Radius
        w.u8(0) // JointType
        w.zeros(24) // JointPivot + JointAxisOrAnchor
        return w.data
    }

    static func buildChatFromSimulatorBody(
        fromName: String,
        sourceID: UUID,
        ownerID: UUID,
        chatType: UInt8,
        x: Float,
        y: Float,
        z: Float,
        message: String
    ) -> Data {
        var w = WireWriter()
        w.str1(fromName)
        w.uuid(sourceID)
        w.uuid(ownerID)
        w.u8(1) // SourceType = Agent
        w.u8(chatType)
        w.u8(1) // Audible = Fully
        w.vec3(x, y, z)
        w.str2(message)
        return w.data
    }

    static func buildLogoutReplyBody(agentID: UUID, sessionID: UUID) -> Data {
        var w = WireWriter()
        w.uuid(agentID)
        w.uuid(sessionID)
        w.u8(0) // InventoryData count = 0
        return w.data
    }
}

// MARK: - Stateful Local Region Protocol Engine Core

/// Thread-safe pure-Swift engine handling HTTP routes and UDP circuit state
/// for one hosted local region instance.
final class LocalRegionEngineCore: @unchecked Sendable {
    struct Configuration: Equatable, Sendable {
        let advertisedHost: String
        let httpPort: Int
        let udpPort: Int
        let shareable: Bool
        let activeSecret: String
        let inviteCode: String?
        let eventQueuePollMilliseconds: Int

        init(
            advertisedHost: String,
            httpPort: Int = LocalRegion.defaultHTTPPort,
            udpPort: Int = LocalRegion.defaultUDPPort,
            shareable: Bool = false,
            activeSecret: String,
            inviteCode: String? = nil,
            eventQueuePollMilliseconds: Int = LocalRegion.eventQueuePollMilliseconds
        ) {
            self.advertisedHost = advertisedHost
            self.httpPort = httpPort
            self.udpPort = udpPort
            self.shareable = shareable
            self.activeSecret = activeSecret
            self.inviteCode = inviteCode
            self.eventQueuePollMilliseconds = eventQueuePollMilliseconds
        }
    }

    struct HttpAction: Equatable {
        let status: Int
        let reason: String
        let contentType: String
        let body: Data
        let delayMilliseconds: Int

        var encodedResponse: Data {
            LocalRegionProtocol.encodeHttpResponse(
                status: status,
                reason: reason,
                contentType: contentType,
                body: body
            )
        }
    }

    struct UdpOutgoing: Equatable {
        let peerID: String
        let datagram: Data
    }

    private struct SessionRecord {
        let firstName: String
        let lastName: String
        let agentID: UUID
        let sessionID: UUID
        let secureSessionID: UUID
        let inventoryRootID: UUID
        let circuitCode: UInt32
        let capToken: String
        var eventQueueSeq: Int = 1

        var fullName: String { "\(firstName) \(lastName)" }
    }

    private struct PeerState {
        let peerID: String
        let circuitCode: UInt32
        let agentID: UUID
        let sessionID: UUID
        let fullName: String
        var x: Float = 128
        var y: Float = 128
        var z: Float = LocalRegion.terrainHeight + 1
    }

    private let lock = NSLock()
    private let config: Configuration
    private var nextCircuitCode: UInt32 = 1000
    private var nextSequence: UInt32 = 1
    private var sessionsByToken: [String: SessionRecord] = [:]
    private var sessionsByCircuit: [UInt32: SessionRecord] = [:]
    private var peersByID: [String: PeerState] = [:]

    init(configuration: Configuration) {
        self.config = configuration
    }

    // MARK: - HTTP Routing

    func handleHttpRequest(_ request: LocalRegionProtocol.HttpRequest) -> HttpAction {
        let path = request.path
        if request.method == "GET", path == "/get_grid_info" {
            let xml = LocalRegion.gridInfoXML(host: config.advertisedHost, httpPort: config.httpPort)
            return HttpAction(
                status: 200,
                reason: "OK",
                contentType: "application/xml; charset=utf-8",
                body: Data(xml.utf8),
                delayMilliseconds: 0
            )
        }

        if request.method == "POST", path == "/login" || path == "/" {
            return handleLogin(body: request.body)
        }

        if request.method == "POST", path.hasPrefix("/seed/") {
            let token = String(path.dropFirst("/seed/".count))
            return handleSeed(token: token)
        }

        if request.method == "POST", path.hasPrefix("/eq/") {
            let token = String(path.dropFirst("/eq/".count))
            return handleEventQueue(token: token)
        }

        if request.method == "POST", path.hasPrefix("/inv/") {
            let token = String(path.dropFirst("/inv/".count))
            return handleInventory(token: token, body: request.body)
        }

        return notFoundAction()
    }

    private func handleLogin(body: Data) -> HttpAction {
        guard let xml = String(data: body, encoding: .utf8),
              let call = LocalRegionProtocol.parseXmlRpcMethodCall(xml),
              call.methodName == "login_to_simulator" else {
            return HttpAction(
                status: 400,
                reason: "Bad Request",
                contentType: "text/xml; charset=utf-8",
                body: Data(loginFailureXML(reason: "invalid", message: "Invalid XML-RPC login request.").utf8),
                delayMilliseconds: 0
            )
        }

        let receivedPasswd = call.params["passwd"]?.stringValue ?? ""
        var acceptedSecrets = [config.activeSecret]
        if config.shareable, let inviteCode = config.inviteCode, !inviteCode.isEmpty {
            acceptedSecrets.append(inviteCode)
        }

        guard LocalRegionProtocol.verifyPassword(
            receivedPasswd: receivedPasswd,
            acceptedSecrets: acceptedSecrets
        ) else {
            return HttpAction(
                status: 200,
                reason: "OK",
                contentType: "text/xml; charset=utf-8",
                body: Data(loginFailureXML(reason: "key", message: "Invalid invite code or credentials.").utf8),
                delayMilliseconds: 0
            )
        }

        let first = LocalRegion.normalizeName(call.params["first"]?.stringValue, fallback: "Resident")
        let last = LocalRegion.normalizeName(call.params["last"]?.stringValue, fallback: "Visitor")
        let agentID = LocalRegion.agentID(first: first, last: last)
        let rootID = LocalRegion.inventoryRootID(first: first, last: last)
        let sessionID = UUID()
        let secureSessionID = UUID()
        let capToken = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")

        let circuitCode: UInt32 = lock.withLock {
            let code = nextCircuitCode
            nextCircuitCode &+= 1
            let record = SessionRecord(
                firstName: first,
                lastName: last,
                agentID: agentID,
                sessionID: sessionID,
                secureSessionID: secureSessionID,
                inventoryRootID: rootID,
                circuitCode: code,
                capToken: capToken
            )
            sessionsByToken[capToken] = record
            sessionsByCircuit[code] = record
            return code
        }

        let skeleton = LocalRegion.inventorySkeleton(root: rootID)
        let skeletonXML: [LocalRegionProtocol.XmlRpcValue] = skeleton.map { folder in
            .structValue([
                ("folder_id", .string(folder.id.uuidString.lowercased())),
                ("parent_id", .string(folder.parentID.uuidString.lowercased())),
                ("name", .string(folder.name)),
                ("type_default", .int(folder.type)),
                ("version", .int(1)),
            ])
        }

        let seedURL = "http://\(config.advertisedHost):\(config.httpPort)/seed/\(capToken)"
        let responseValue: LocalRegionProtocol.XmlRpcValue = .structValue([
            ("login", .string("true")),
            ("agent_id", .string(agentID.uuidString.lowercased())),
            ("session_id", .string(sessionID.uuidString.lowercased())),
            ("secure_session_id", .string(secureSessionID.uuidString.lowercased())),
            ("circuit_code", .int(Int(circuitCode))),
            ("sim_ip", .string(config.advertisedHost)),
            ("sim_port", .int(config.udpPort)),
            ("seed_capability", .string(seedURL)),
            ("first_name", .string(first)),
            ("last_name", .string(last)),
            ("region_x", .int(LocalRegion.regionX * 256)),
            ("region_y", .int(LocalRegion.regionY * 256)),
            ("message", .string("Welcome to \(LocalRegion.regionName).")),
            ("first_login", .string("false")),
            ("inventory-root", .array([.structValue([("folder_id", .string(rootID.uuidString.lowercased()))])])),
            ("inventory-skeleton", .array(skeletonXML)),
            ("buddy-list", .array([])),
        ])

        let responseXML = LocalRegionProtocol.encodeXmlRpcResponse(responseValue)
        return HttpAction(
            status: 200,
            reason: "OK",
            contentType: "text/xml; charset=utf-8",
            body: Data(responseXML.utf8),
            delayMilliseconds: 0
        )
    }

    private func handleSeed(token: String) -> HttpAction {
        let hasSession = lock.withLock { sessionsByToken[token] != nil }
        guard hasSession else { return notFoundAction() }
        let base = "http://\(config.advertisedHost):\(config.httpPort)"
        let xml = LocalRegionProtocol.encodeLlsd(.map([
            ("EventQueueGet", .string("\(base)/eq/\(token)")),
            ("FetchInventoryDescendents2", .string("\(base)/inv/\(token)")),
        ]))
        return HttpAction(
            status: 200,
            reason: "OK",
            contentType: "application/llsd+xml; charset=utf-8",
            body: Data(xml.utf8),
            delayMilliseconds: 0
        )
    }

    private func handleEventQueue(token: String) -> HttpAction {
        let nextID: Int? = lock.withLock {
            guard var session = sessionsByToken[token] else { return nil }
            let current = session.eventQueueSeq
            session.eventQueueSeq += 1
            sessionsByToken[token] = session
            return current
        }
        guard let eventID = nextID else { return notFoundAction() }
        let xml = LocalRegionProtocol.encodeLlsd(.map([
            ("id", .integer(eventID)),
            ("events", .array([])),
        ]))
        return HttpAction(
            status: 200,
            reason: "OK",
            contentType: "application/llsd+xml; charset=utf-8",
            body: Data(xml.utf8),
            delayMilliseconds: config.eventQueuePollMilliseconds
        )
    }

    private func handleInventory(token: String, body: Data) -> HttpAction {
        guard let session = lock.withLock({ sessionsByToken[token] }) else {
            return notFoundAction()
        }
        let xmlBody = String(data: body, encoding: .utf8) ?? ""
        let requested = LocalRegionProtocol.parseLlsdRequestedFolderIDs(xmlBody)
        let skeleton = LocalRegion.inventorySkeleton(root: session.inventoryRootID)
        let starterItems = LocalRegion.starterItems(root: session.inventoryRootID)

        let targetFolderIDs = requested.isEmpty ? skeleton.map(\.id) : requested
        let folderMaps: [LocalRegionProtocol.LlsdValue] = targetFolderIDs.map { folderID in
            let childCategories: [LocalRegionProtocol.LlsdValue] = skeleton
                .filter { $0.parentID == folderID }
                .map { child in
                    .map([
                        ("category_id", .uuid(child.id)),
                        ("parent_id", .uuid(child.parentID)),
                        ("name", .string(child.name)),
                        ("type_default", .integer(child.type)),
                        ("version", .integer(1)),
                    ])
                }
            let folderItems: [LocalRegionProtocol.LlsdValue] = starterItems
                .filter { $0.folderID == folderID }
                .map { item in
                    .map([
                        ("item_id", .uuid(item.itemID)),
                        ("parent_id", .uuid(item.folderID)),
                        ("name", .string(item.name)),
                        ("type", .integer(item.type)),
                        ("inv_type", .integer(item.type)),
                        ("desc", .string("Starter item in \(LocalRegion.regionName)")),
                        ("asset_id", .uuid(item.assetID)),
                        ("flags", .integer(0)),
                        ("created_at", .integer(0)),
                        ("permissions", .map([
                            ("creator_id", .uuid(session.agentID)),
                            ("owner_id", .uuid(session.agentID)),
                            ("group_id", .uuid(LocalRegionUDPCodec.zeroUUID)),
                            ("base_mask", .integer(0x7FFF_FFFF)),
                            ("owner_mask", .integer(0x7FFF_FFFF)),
                            ("group_mask", .integer(0)),
                            ("everyone_mask", .integer(0)),
                            ("next_owner_mask", .integer(0x7FFF_FFFF)),
                            ("is_owner_group", .boolean(false)),
                        ])),
                        ("sale_info", .map([
                            ("sale_type", .integer(0)),
                            ("sale_price", .integer(0)),
                        ])),
                    ])
                }
            return .map([
                ("folder_id", .uuid(folderID)),
                ("agent_id", .uuid(session.agentID)),
                ("owner_id", .uuid(session.agentID)),
                ("version", .integer(1)),
                ("descendents", .integer(childCategories.count + folderItems.count)),
                ("categories", .array(childCategories)),
                ("items", .array(folderItems)),
            ])
        }

        let xml = LocalRegionProtocol.encodeLlsd(.map([
            ("folders", .array(folderMaps)),
        ]))
        return HttpAction(
            status: 200,
            reason: "OK",
            contentType: "application/llsd+xml; charset=utf-8",
            body: Data(xml.utf8),
            delayMilliseconds: 0
        )
    }

    private func loginFailureXML(reason: String, message: String) -> String {
        LocalRegionProtocol.encodeXmlRpcResponse(.structValue([
            ("login", .string("false")),
            ("reason", .string(reason)),
            ("message", .string(message)),
        ]))
    }

    private func notFoundAction() -> HttpAction {
        HttpAction(
            status: 404,
            reason: "Not Found",
            contentType: "text/plain; charset=utf-8",
            body: Data("Not Found".utf8),
            delayMilliseconds: 0
        )
    }

    // MARK: - UDP Circuit Handling

    func handleUdpDatagram(_ data: Data, from peerID: String) -> [UdpOutgoing] {
        guard let packet = LocalRegionUDPCodec.decodePacket(data) else {
            return []
        }

        return lock.withLock {
            var outgoing: [UdpOutgoing] = []
            if packet.isReliable {
                outgoing.append(makePacket(
                    to: peerID,
                    flags: 0,
                    messageID: LocalRegionUDPCodec.MessageID.packetAck,
                    body: LocalRegionUDPCodec.buildPacketAckBody(sequences: [packet.sequence])
                ))
            }

            switch packet.messageID {
            case LocalRegionUDPCodec.MessageID.packetAck,
                 LocalRegionUDPCodec.MessageID.regionHandshakeReply:
                break

            case LocalRegionUDPCodec.MessageID.useCircuitCode:
                handleUseCircuitCode(body: packet.body, peerID: peerID)

            case LocalRegionUDPCodec.MessageID.completeAgentMovement:
                outgoing.append(contentsOf: handleCompleteAgentMovement(body: packet.body, peerID: peerID))

            case LocalRegionUDPCodec.MessageID.agentUpdate:
                outgoing.append(contentsOf: handleAgentUpdate(body: packet.body, peerID: peerID))

            case LocalRegionUDPCodec.MessageID.chatFromViewer:
                outgoing.append(contentsOf: handleChatFromViewer(body: packet.body, peerID: peerID))

            case LocalRegionUDPCodec.MessageID.logoutRequest:
                outgoing.append(contentsOf: handleLogoutRequest(body: packet.body, peerID: peerID))

            default:
                break
            }
            return outgoing
        }
    }

    /// Current tracked position for a connected peer (used by tests).
    func peerPosition(for peerID: String) -> (x: Float, y: Float, z: Float)? {
        lock.withLock {
            guard let peer = peersByID[peerID] else { return nil }
            return (peer.x, peer.y, peer.z)
        }
    }

    private func handleUseCircuitCode(body: Data, peerID: String) {
        var reader = LocalRegionUDPCodec.WireReader(body)
        guard let code = reader.u32(),
              let sessionID = reader.uuid(),
              let agentID = reader.uuid(),
              let session = sessionsByCircuit[code],
              session.sessionID == sessionID,
              session.agentID == agentID else {
            return
        }
        peersByID[peerID] = PeerState(
            peerID: peerID,
            circuitCode: code,
            agentID: agentID,
            sessionID: sessionID,
            fullName: session.fullName
        )
    }

    private func handleCompleteAgentMovement(body: Data, peerID: String) -> [UdpOutgoing] {
        var reader = LocalRegionUDPCodec.WireReader(body)
        guard let agentID = reader.uuid(),
              let sessionID = reader.uuid(),
              let code = reader.u32() else {
            return []
        }

        if peersByID[peerID] == nil {
            guard let session = sessionsByCircuit[code],
                  session.sessionID == sessionID,
                  session.agentID == agentID else {
                return []
            }
            peersByID[peerID] = PeerState(
                peerID: peerID,
                circuitCode: code,
                agentID: agentID,
                sessionID: sessionID,
                fullName: session.fullName
            )
        }

        guard let peer = peersByID[peerID] else { return [] }
        var outgoing: [UdpOutgoing] = []

        // 1. AgentMovementComplete
        outgoing.append(makePacket(
            to: peerID,
            flags: LocalRegionUDPCodec.PacketFlags.reliable,
            messageID: LocalRegionUDPCodec.MessageID.agentMovementComplete,
            body: LocalRegionUDPCodec.buildAgentMovementCompleteBody(
                agentID: peer.agentID,
                sessionID: peer.sessionID,
                x: peer.x,
                y: peer.y,
                z: peer.z
            )
        ))

        // 2. RegionHandshake
        outgoing.append(makePacket(
            to: peerID,
            flags: LocalRegionUDPCodec.PacketFlags.reliable,
            messageID: LocalRegionUDPCodec.MessageID.regionHandshake,
            body: LocalRegionUDPCodec.buildRegionHandshakeBody()
        ))

        // 3. 256 flat 24 m LayerData terrain patches (16 rows × 16 patches per packet)
        for py in 0 ..< 16 {
            let rowPatches = (0 ..< 16).map { px in (px: px, py: py) }
            outgoing.append(makePacket(
                to: peerID,
                flags: 0,
                messageID: LocalRegionUDPCodec.MessageID.layerData,
                body: LocalRegionUDPCodec.encodeFlatTerrainLayerData(patches: rowPatches)
            ))
        }

        // 4. Four starter prim ObjectUpdates from LocalRegion.sceneObjects
        for obj in LocalRegion.sceneObjects {
            let primUUID = LocalRegion.nameUUID(from: "linkpoint-local-prim:\(obj.localID)")
            outgoing.append(makePacket(
                to: peerID,
                flags: 0,
                messageID: LocalRegionUDPCodec.MessageID.objectUpdate,
                body: LocalRegionUDPCodec.buildObjectUpdateBody(
                    localID: UInt32(obj.localID),
                    fullID: primUUID,
                    pcode: 9,
                    x: obj.x,
                    y: obj.y,
                    z: obj.z,
                    scaleX: obj.sizeX,
                    scaleY: obj.sizeY,
                    scaleZ: obj.sizeZ,
                    clickAction: obj.clickAction
                )
            ))
        }

        // 5. Avatar ObjectUpdate for this peer (and any already-present peers)
        for otherPeer in peersByID.values {
            let avatarBody = avatarObjectUpdateBody(for: otherPeer)
            outgoing.append(makePacket(
                to: peerID,
                flags: 0,
                messageID: LocalRegionUDPCodec.MessageID.objectUpdate,
                body: avatarBody
            ))
            if otherPeer.peerID != peerID {
                outgoing.append(makePacket(
                    to: otherPeer.peerID,
                    flags: 0,
                    messageID: LocalRegionUDPCodec.MessageID.objectUpdate,
                    body: avatarObjectUpdateBody(for: peer)
                ))
            }
        }

        return outgoing
    }

    private func handleAgentUpdate(body: Data, peerID: String) -> [UdpOutgoing] {
        var reader = LocalRegionUDPCodec.WireReader(body)
        guard let agentID = reader.uuid(),
              let sessionID = reader.uuid(),
              // bodyRot(12) + headRot(12) + state(1) + 4*vec3(48) + far(4) = 77 bytes
              reader.skip(77),
              let controlFlags = reader.u32() else {
            return []
        }

        guard var peer = peersByID[peerID],
              peer.agentID == agentID,
              peer.sessionID == sessionID else {
            return []
        }

        let moveMask = LocalRegion.controlForward
            | LocalRegion.controlBack
            | LocalRegion.controlLeft
            | LocalRegion.controlRight
        guard (controlFlags & moveMask) != 0 else { return [] }

        let next = LocalRegion.applyMovement(x: peer.x, y: peer.y, controls: controlFlags)
        peer.x = next.x
        peer.y = next.y
        peer.z = next.z
        peersByID[peerID] = peer

        let avatarBody = avatarObjectUpdateBody(for: peer)
        return peersByID.keys.map { targetPeerID in
            makePacket(
                to: targetPeerID,
                flags: 0,
                messageID: LocalRegionUDPCodec.MessageID.objectUpdate,
                body: avatarBody
            )
        }
    }

    private func handleChatFromViewer(body: Data, peerID: String) -> [UdpOutgoing] {
        var reader = LocalRegionUDPCodec.WireReader(body)
        guard let agentID = reader.uuid(),
              let sessionID = reader.uuid(),
              let message = reader.str2(),
              let chatType = reader.u8(),
              let channel = reader.s32() else {
            return []
        }

        guard let peer = peersByID[peerID],
              peer.agentID == agentID,
              peer.sessionID == sessionID else {
            return []
        }

        guard channel == 0, !message.isEmpty else { return [] }

        let chatBody = LocalRegionUDPCodec.buildChatFromSimulatorBody(
            fromName: peer.fullName,
            sourceID: peer.agentID,
            ownerID: peer.agentID,
            chatType: chatType,
            x: peer.x,
            y: peer.y,
            z: peer.z,
            message: message
        )
        return peersByID.keys.map { targetPeerID in
            makePacket(
                to: targetPeerID,
                flags: LocalRegionUDPCodec.PacketFlags.reliable,
                messageID: LocalRegionUDPCodec.MessageID.chatFromSimulator,
                body: chatBody
            )
        }
    }

    private func handleLogoutRequest(body: Data, peerID: String) -> [UdpOutgoing] {
        var reader = LocalRegionUDPCodec.WireReader(body)
        guard let agentID = reader.uuid(),
              let sessionID = reader.uuid() else {
            return []
        }
        peersByID.removeValue(forKey: peerID)
        return [
            makePacket(
                to: peerID,
                flags: LocalRegionUDPCodec.PacketFlags.reliable,
                messageID: LocalRegionUDPCodec.MessageID.logoutReply,
                body: LocalRegionUDPCodec.buildLogoutReplyBody(agentID: agentID, sessionID: sessionID)
            ),
        ]
    }

    private func avatarObjectUpdateBody(for peer: PeerState) -> Data {
        LocalRegionUDPCodec.buildObjectUpdateBody(
            localID: UInt32(LocalRegion.avatarLocalID(agentID: peer.agentID)),
            fullID: peer.agentID,
            pcode: 47,
            x: peer.x,
            y: peer.y,
            z: peer.z,
            scaleX: 0.45,
            scaleY: 0.6,
            scaleZ: 1.8
        )
    }

    private func makePacket(
        to peerID: String,
        flags: UInt8,
        messageID: UInt32,
        body: Data
    ) -> UdpOutgoing {
        let seq = nextSequence
        nextSequence &+= 1
        let datagram = LocalRegionUDPCodec.encodePacket(
            sequence: seq,
            flags: flags,
            messageID: messageID,
            body: body
        )
        return UdpOutgoing(peerID: peerID, datagram: datagram)
    }
}

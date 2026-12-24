// McpLocalHttpServer.swift — Native Network.framework HTTP/1.1 + JSON-RPC 2.0
// listener for the Linkpoint MCP automation bridge across macOS, iOS, and visionOS.
//
// Enforces `McpLocalServerPolicy` (Host allowlist, Origin check, 64 KiB body
// cap, constant-time Bearer token check) and `McpAuthRateLimiter` (5 failed
// auth attempts -> HTTP 429 with `Retry-After: 60`), serving authenticated
// `GET /health` and `POST /mcp` JSON-RPC 2.0 endpoints.

import Foundation
#if canImport(Network)
    import Network
#endif

// MARK: - Platform Server Identity

/// Platform-appropriate MCP server name (never ships `"linkpoint-android"`).
public enum McpPlatformIdentity {
    public static var serverName: String {
        #if os(macOS)
            return "linkpoint-macos"
        #elseif os(visionOS)
            return "linkpoint-visionos"
        #else
            return "linkpoint-ios"
        #endif
    }

    public static var platformDisplayName: String {
        #if os(macOS)
            return "macOS"
        #elseif os(visionOS)
            return "visionOS"
        #else
            return "iOS"
        #endif
    }

    public static func initializeInstructions(scope: McpAccessScope) -> String {
        "Linkpoint \(platformDisplayName) MCP server (\(scope.label)). Supports full app control, diagnostics, and automated QA testing. Guarded tools obey user policy, RLVa locks, and the Emergency Kill Switch."
    }
}

// MARK: - HTTP Request / Response Models

public struct McpHttpRequest: Equatable {
    public var method: String
    public var path: String
    public var headers: [String: String]
    public var body: Data

    public init(
        method: String,
        path: String,
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.method = method
        self.path = path
        self.headers = headers
        self.body = body
    }

    /// Case-insensitive header lookup.
    public func header(_ name: String) -> String? {
        let needle = name.lowercased()
        for (key, value) in headers where key.lowercased() == needle {
            return value
        }
        return nil
    }
}

public struct McpHttpResponse: Equatable {
    public var statusCode: Int
    public var reasonPhrase: String
    public var headers: [String: String]
    public var body: Data

    public init(
        statusCode: Int,
        reasonPhrase: String,
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.statusCode = statusCode
        self.reasonPhrase = reasonPhrase
        self.headers = headers
        self.body = body
    }

    public var bodyString: String {
        String(data: body, encoding: .utf8) ?? ""
    }

    public func serialize() -> Data {
        var allHeaders = headers
        allHeaders["Content-Length"] = "\(body.count)"
        allHeaders["Connection"] = "close"
        if allHeaders["Content-Type"] == nil && !body.isEmpty {
            allHeaders["Content-Type"] = "application/json; charset=utf-8"
        }
        var lines: [String] = ["HTTP/1.1 \(statusCode) \(reasonPhrase)"]
        for key in allHeaders.keys.sorted() {
            if let value = allHeaders[key] {
                lines.append("\(key): \(value)")
            }
        }
        lines.append("")
        lines.append("")
        var data = Data(lines.joined(separator: "\r\n").utf8)
        data.append(body)
        return data
    }

    public static func json(
        statusCode: Int,
        reasonPhrase: String,
        object: [String: Any],
        extraHeaders: [String: String] = [:]
    ) -> McpHttpResponse {
        let body = (try? JSONSerialization.data(
            withJSONObject: object,
            options: [.sortedKeys]
        )) ?? Data("{}".utf8)
        var headers = extraHeaders
        headers["Content-Type"] = "application/json; charset=utf-8"
        return McpHttpResponse(
            statusCode: statusCode,
            reasonPhrase: reasonPhrase,
            headers: headers,
            body: body
        )
    }

    public static func jsonRaw(
        statusCode: Int,
        reasonPhrase: String,
        jsonText: String,
        extraHeaders: [String: String] = [:]
    ) -> McpHttpResponse {
        var headers = extraHeaders
        headers["Content-Type"] = "application/json; charset=utf-8"
        return McpHttpResponse(
            statusCode: statusCode,
            reasonPhrase: reasonPhrase,
            headers: headers,
            body: Data(jsonText.utf8)
        )
    }
}

// MARK: - HTTP/1.1 Parser

public enum McpHttpParseResult: Equatable {
    case incomplete
    case parsed(McpHttpRequest)
    case payloadTooLarge
    case malformed(String)
}

public enum McpHttpRequestParser {
    private static let headerTerminator = Data("\r\n\r\n".utf8)
    private static let maxHeaderBytes = 16 * 1024

    public static func parse(_ buffer: Data) -> McpHttpParseResult {
        guard let headerRange = buffer.range(of: headerTerminator) else {
            if buffer.count > maxHeaderBytes {
                return .malformed("HTTP headers exceed maximum size")
            }
            return .incomplete
        }

        let headerData = buffer[buffer.startIndex ..< headerRange.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return .malformed("HTTP headers are not valid UTF-8")
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return .malformed("Missing HTTP request line")
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            return .malformed("Malformed HTTP request line")
        }
        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let path = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colonIndex]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colonIndex)...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty {
                headers[key] = value
            }
        }

        let contentLength: Int
        if let rawLength = headers.first(where: { $0.key.lowercased() == "content-length" })?.value {
            guard let parsedLength = Int(rawLength), parsedLength >= 0 else {
                return .malformed("Invalid Content-Length header")
            }
            contentLength = parsedLength
        } else {
            contentLength = 0
        }

        if contentLength > McpLocalServerPolicy.maxBodyBytes {
            return .payloadTooLarge
        }

        let bodyStart = headerRange.upperBound
        let availableBodyBytes = buffer.count - buffer.distance(from: buffer.startIndex, to: bodyStart)
        if availableBodyBytes < contentLength {
            return .incomplete
        }

        let bodyEnd = buffer.index(bodyStart, offsetBy: contentLength)
        let body = Data(buffer[bodyStart ..< bodyEnd])
        return .parsed(McpHttpRequest(method: method, path: path, headers: headers, body: body))
    }
}

// MARK: - HTTP Policy Evaluator (Pure-Swift, Unit-Testable)

/// Configuration snapshot for evaluating incoming MCP HTTP requests.
public struct McpHttpServerConfig: Equatable {
    public var scope: McpAccessScope
    public var bindAddress: String
    public var advertisedHost: String
    public var port: Int
    public var publicEndpointUrl: String?
    public var allowedPublicHosts: Set<String>
    public var serverName: String

    public init(
        scope: McpAccessScope,
        bindAddress: String,
        advertisedHost: String,
        port: Int = McpLocalServerPolicy.defaultPort,
        publicEndpointUrl: String? = nil,
        allowedPublicHosts: Set<String> = [],
        serverName: String = McpPlatformIdentity.serverName
    ) {
        self.scope = scope
        self.bindAddress = bindAddress
        self.advertisedHost = advertisedHost
        self.port = McpViewerHostPolicy.clampPort(port)
        self.publicEndpointUrl = publicEndpointUrl
        self.allowedPublicHosts = allowedPublicHosts
        self.serverName = serverName
    }

    public var endpointUrl: String {
        McpLocalServerPolicy.mcpUrl(
            scope: scope,
            publicEndpointUrl: publicEndpointUrl,
            advertisedHost: advertisedHost,
            port: port,
            tlsEnabled: McpLocalServerPolicy.requiresTls(
                bindAddress: bindAddress
            )
        )
    }

    public var localLoopbackUrl: String {
        McpBridgeServicePolicy.localUrl(advertisedHost: advertisedHost, port: port)
    }
}

/// Evaluates HTTP requests against `McpLocalServerPolicy` and `McpAuthRateLimiter`
/// before forwarding authenticated JSON-RPC calls to the coordinator.
public final class McpHttpRequestEvaluator {
    public typealias JsonRpcHandler = (String, String) -> String?
    public typealias TokenProvider = () -> String
    public typealias KillSwitchProvider = () -> Bool
    public typealias ClockProvider = () -> Int64

    public let config: McpHttpServerConfig
    private let tokenProvider: TokenProvider
    private let killSwitchProvider: KillSwitchProvider
    private let jsonRpcHandler: JsonRpcHandler
    private let clockProvider: ClockProvider
    private let lock = NSLock()
    private var rateLimiter = McpAuthRateLimiter()

    public init(
        config: McpHttpServerConfig,
        tokenProvider: @escaping TokenProvider,
        killSwitchProvider: @escaping KillSwitchProvider,
        jsonRpcHandler: @escaping JsonRpcHandler,
        clockProvider: @escaping ClockProvider = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.config = config
        self.tokenProvider = tokenProvider
        self.killSwitchProvider = killSwitchProvider
        self.jsonRpcHandler = jsonRpcHandler
        self.clockProvider = clockProvider
    }

    public func evaluate(_ request: McpHttpRequest, remoteIp: String) -> McpHttpResponse {
        // 1. Host header allowlist (DNS rebinding protection)
        guard McpLocalServerPolicy.isAllowedHostHeader(
            request.header("Host"),
            advertisedHost: config.advertisedHost,
            bindAddress: config.bindAddress,
            scope: config.scope,
            allowedPublicHosts: config.allowedPublicHosts
        ) else {
            return .json(
                statusCode: 403,
                reasonPhrase: "Forbidden",
                object: ["error": "Forbidden: disallowed Host header"]
            )
        }

        // 2. Origin header check (browser CSRF protection when Origin is present)
        if let origin = request.header("Origin"),
           !origin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard McpLocalServerPolicy.isAllowedOriginHeader(
                origin,
                advertisedHost: config.advertisedHost,
                allowedPublicHosts: config.allowedPublicHosts
            ) else {
                return .json(
                    statusCode: 403,
                    reasonPhrase: "Forbidden",
                    object: ["error": "Forbidden: disallowed Origin header"]
                )
            }
        }

        // 3. Body size guard (64 KiB)
        if request.body.count > McpLocalServerPolicy.maxBodyBytes {
            return .json(
                statusCode: 413,
                reasonPhrase: "Payload Too Large",
                object: ["error": "Request body exceeds 64 KiB limit"]
            )
        }

        // 4. Per-IP brute-force rate limit check
        let nowMs = clockProvider()
        let limited = withLock {
            rateLimiter.isRateLimited(remoteIp, nowMs: nowMs)
        }
        if limited {
            return .json(
                statusCode: 429,
                reasonPhrase: "Too Many Requests",
                object: ["error": "Too many failed authentication attempts. Retry later."],
                extraHeaders: ["Retry-After": "\(McpLocalServerPolicy.retryAfterSeconds)"]
            )
        }

        // 5. Constant-time Bearer token authentication
        let expectedToken = tokenProvider()
        guard McpLocalServerPolicy.verifyBearerToken(
            request.header("Authorization"),
            expected: expectedToken
        ) else {
            let nowLimited = withLock { () -> Bool in
                rateLimiter.recordAuthFailure(remoteIp, nowMs: nowMs)
                return rateLimiter.isRateLimited(remoteIp, nowMs: nowMs)
            }
            if nowLimited {
                return .json(
                    statusCode: 429,
                    reasonPhrase: "Too Many Requests",
                    object: ["error": "Too many failed authentication attempts. Retry later."],
                    extraHeaders: ["Retry-After": "\(McpLocalServerPolicy.retryAfterSeconds)"]
                )
            }
            return .json(
                statusCode: 401,
                reasonPhrase: "Unauthorized",
                object: ["error": "Unauthorized: valid Bearer token required"],
                extraHeaders: ["WWW-Authenticate": "Bearer realm=\"Linkpoint MCP\""]
            )
        }

        withLock {
            rateLimiter.recordAuthSuccess(remoteIp)
        }

        // 6. Authenticated route dispatch
        if request.method == "GET" && request.path == "/health" {
            let fields = McpLocalServerPolicy.healthFields(
                scope: config.scope,
                killSwitchEngaged: killSwitchProvider(),
                serverName: config.serverName
            )
            return .json(statusCode: 200, reasonPhrase: "OK", object: fields)
        }

        if request.method == "POST" && (request.path == "/mcp" || request.path == "/") {
            guard let bodyText = String(data: request.body, encoding: .utf8) else {
                return .json(
                    statusCode: 400,
                    reasonPhrase: "Bad Request",
                    object: [
                        "jsonrpc": "2.0",
                        "id": NSNull(),
                        "error": ["code": -32700, "message": "Parse error: invalid UTF-8"],
                    ]
                )
            }
            let rawClient = request.header("X-Linkpoint-Client")
                ?? request.header("User-Agent")
                ?? "Local MCP Client"
            let clientName = String(
                rawClient.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48)
            )
            guard let responseJson = jsonRpcHandler(
                bodyText,
                clientName.isEmpty ? "Local MCP Client" : clientName
            ) else {
                return McpHttpResponse(statusCode: 202, reasonPhrase: "Accepted")
            }
            return .jsonRaw(statusCode: 200, reasonPhrase: "OK", jsonText: responseJson)
        }

        return .json(
            statusCode: 404,
            reasonPhrase: "Not Found",
            object: ["error": "Not found: \(request.method) \(request.path)"]
        )
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

// MARK: - Local Server Transport Protocol

public protocol McpLocalServerTransporting: AnyObject {
    var isRunning: Bool { get }
    var boundPort: Int { get }
    func start(
        config: McpHttpServerConfig,
        evaluator: McpHttpRequestEvaluator,
        onReady: @escaping (Result<Int, Error>) -> Void
    )
    func stop()
}

public enum McpLocalServerError: LocalizedError, Equatable {
    case invalidPort(Int)
    case invalidBindAddress(String)
    case tlsRequiredForNonLoopback(String)
    case networkFrameworkUnavailable
    case listenerFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidPort(let port):
            return "Invalid MCP listen port: \(port)"
        case .invalidBindAddress(let message):
            return message
        case .tlsRequiredForNonLoopback(let bindAddress):
            return "MCP LAN mode requires TLS with a pinned "
                + "self-signed certificate (Android parity); "
                + "refusing plaintext bind on \(bindAddress). "
                + "Use Device Only or WSS Relay until the "
                + "iOS TLS identity lands."
        case .networkFrameworkUnavailable:
            return "Network.framework is unavailable on this platform."
        case .listenerFailed(let message):
            return message
        }
    }
}

// MARK: - Native Network.framework Listener

#if canImport(Network)
    public final class McpLocalHttpServer: McpLocalServerTransporting {
        private let queue = DispatchQueue(
            label: "app.linkpoint.mcp.local-http-server",
            qos: .userInitiated,
            attributes: .concurrent
        )
        private let stateLock = NSLock()
        private var listener: NWListener?
        private var evaluator: McpHttpRequestEvaluator?
        private var activeConnections: [ObjectIdentifier: NWConnection] = [:]
        private var _isRunning = false
        private var _boundPort = McpLocalServerPolicy.defaultPort

        public var isRunning: Bool {
            withLock { _isRunning }
        }

        public var boundPort: Int {
            withLock { _boundPort }
        }

        public init() {}

        public func start(
            config: McpHttpServerConfig,
            evaluator: McpHttpRequestEvaluator,
            onReady: @escaping (Result<Int, Error>) -> Void
        ) {
            stop()

            // Session 1887: Android bind invariants,
            // fail closed. No iOS TLS identity yet, so a
            // non-loopback (LAN) bind refuses plaintext
            // instead of silently serving http on every
            // interface as the old 0.0.0.0 path did.
            if let refusal = McpLocalServerPolicy
                .validateBindAddress(
                    config.bindAddress,
                    advertisedHost: config.advertisedHost,
                    scope: config.scope
                ) {
                onReady(.failure(
                    McpLocalServerError.invalidBindAddress(refusal)
                ))
                return
            }
            if McpLocalServerPolicy.requiresTls(
                bindAddress: config.bindAddress
            ) {
                onReady(.failure(
                    McpLocalServerError.tlsRequiredForNonLoopback(
                        config.bindAddress
                    )
                ))
                return
            }

            guard let nwPort = NWEndpoint.Port(rawValue: UInt16(config.port)) else {
                onReady(.failure(McpLocalServerError.invalidPort(config.port)))
                return
            }

            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            // Bind strictly to the validated address;
            // NWListener(using:on:) alone binds all
            // interfaces regardless of bindAddress.
            parameters.requiredLocalEndpoint = .hostPort(
                host: NWEndpoint.Host(config.bindAddress),
                port: nwPort
            )
            if McpLocalServerPolicy.isLoopbackBindAddress(
                config.bindAddress
            ) {
                parameters.requiredInterfaceType = .loopback
            }

            let newListener: NWListener
            do {
                newListener = try NWListener(using: parameters, on: nwPort)
            } catch {
                onReady(.failure(McpLocalServerError.listenerFailed(error.localizedDescription)))
                return
            }

            var readyDelivered = false
            let deliverReady: (Result<Int, Error>) -> Void = { [weak self] result in
                let shouldDeliver = self?.withLock { () -> Bool in
                    if readyDelivered { return false }
                    readyDelivered = true
                    return true
                } ?? false
                if shouldDeliver {
                    onReady(result)
                }
            }

            withLock {
                self.listener = newListener
                self.evaluator = evaluator
            }

            newListener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    let actualPort = Int(newListener.port?.rawValue ?? UInt16(config.port))
                    self.withLock {
                        self._isRunning = true
                        self._boundPort = actualPort
                    }
                    deliverReady(.success(actualPort))
                case .failed(let error):
                    self.withLock {
                        self._isRunning = false
                    }
                    deliverReady(.failure(McpLocalServerError.listenerFailed(error.localizedDescription)))
                case .cancelled:
                    self.withLock {
                        self._isRunning = false
                    }
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }

            newListener.start(queue: queue)
        }

        public func stop() {
            let (oldListener, oldConnections) = withLock { () -> (NWListener?, [NWConnection]) in
                let listener = self.listener
                let connections = Array(self.activeConnections.values)
                self.listener = nil
                self.evaluator = nil
                self.activeConnections.removeAll()
                self._isRunning = false
                return (listener, connections)
            }
            oldListener?.stateUpdateHandler = nil
            oldListener?.newConnectionHandler = nil
            oldListener?.cancel()
            for connection in oldConnections {
                connection.cancel()
            }
        }

        private func accept(_ connection: NWConnection) {
            let id = ObjectIdentifier(connection)
            withLock {
                activeConnections[id] = connection
            }
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.receiveLoop(on: connection, buffer: Data())
                case .failed, .cancelled:
                    self?.removeConnection(id)
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }

        private func receiveLoop(on connection: NWConnection, buffer: Data) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
                guard let self else { return }
                if error != nil {
                    self.close(connection)
                    return
                }
                var updated = buffer
                if let data, !data.isEmpty {
                    updated.append(data)
                }

                switch McpHttpRequestParser.parse(updated) {
                case .incomplete:
                    if isComplete || updated.count > McpLocalServerPolicy.maxBodyBytes + 16 * 1024 {
                        let response = McpHttpResponse.json(
                            statusCode: 400,
                            reasonPhrase: "Bad Request",
                            object: ["error": "Incomplete or malformed HTTP request"]
                        )
                        self.send(response, on: connection)
                    } else {
                        self.receiveLoop(on: connection, buffer: updated)
                    }
                case .payloadTooLarge:
                    let response = McpHttpResponse.json(
                        statusCode: 413,
                        reasonPhrase: "Payload Too Large",
                        object: ["error": "Request body exceeds 64 KiB limit"]
                    )
                    self.send(response, on: connection)
                case .malformed(let reason):
                    let response = McpHttpResponse.json(
                        statusCode: 400,
                        reasonPhrase: "Bad Request",
                        object: ["error": reason]
                    )
                    self.send(response, on: connection)
                case .parsed(let request):
                    guard let evaluator = self.withLock({ self.evaluator }) else {
                        self.close(connection)
                        return
                    }
                    let remoteIp = Self.remoteIpString(for: connection)
                    let response = evaluator.evaluate(request, remoteIp: remoteIp)
                    self.send(response, on: connection)
                }
            }
        }

        private func send(_ response: McpHttpResponse, on connection: NWConnection) {
            let payload = response.serialize()
            connection.send(content: payload, completion: .contentProcessed { [weak self] _ in
                self?.close(connection)
            })
        }

        private func close(_ connection: NWConnection) {
            let id = ObjectIdentifier(connection)
            removeConnection(id)
            connection.cancel()
        }

        private func removeConnection(_ id: ObjectIdentifier) {
            withLock {
                activeConnections.removeValue(forKey: id)
            }
        }

        private static func remoteIpString(for connection: NWConnection) -> String {
            if case .hostPort(let host, _) = connection.endpoint {
                return "\(host)"
            }
            return McpLocalServerPolicy.defaultLoopbackHost
        }

        private func withLock<T>(_ body: () -> T) -> T {
            stateLock.lock()
            defer { stateLock.unlock() }
            return body()
        }
    }
#else
    public final class McpLocalHttpServer: McpLocalServerTransporting {
        public var isRunning: Bool { false }
        public var boundPort: Int { McpLocalServerPolicy.defaultPort }
        public init() {}

        public func start(
            config: McpHttpServerConfig,
            evaluator: McpHttpRequestEvaluator,
            onReady: @escaping (Result<Int, Error>) -> Void
        ) {
            onReady(.failure(McpLocalServerError.networkFrameworkUnavailable))
        }

        public func stop() {}
    }
#endif

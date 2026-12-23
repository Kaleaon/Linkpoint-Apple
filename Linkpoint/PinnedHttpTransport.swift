// Linkpoint for iOS/macOS/visionOS — unified Network.framework pinned HTTP/1.1 transport.
//
// Executes `DnsRebindingPinPolicy` (`PinnedHopPlan`, `PinnedConnectAttempts`,
// `redirectPlan`, `isInformational`, `bodyKind`) over `NWConnection` connected
// directly to validated IP-literal `NWEndpoint.hostPort` targets, eliminating
// DNS rebinding TOCTOU and resolved-IP SSRF (CWE-918) across all outbound
// grid HTTP requests while enforcing `HttpResponseCapPolicy` streaming bounds.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(Network)
    import Network
#endif
#if canImport(Security)
    import Security
#endif

/// Byte-stream abstraction for a single connected TCP/TLS hop.
/// Production Apple builds always use `NWConnectionPinnedStream`; tests may
/// inject a fake stream to verify connect fallback, redirects, and framing
/// deterministically on every platform.
protocol PinnedByteStream: AnyObject, Sendable {
    func send(_ data: Data) async throws
    func receive(maxLength: Int) async throws -> Data?
    func close()
}

/// Distinguishes TCP connect failures (eligible for `PinnedConnectAttempts`
/// fallback to the next validated address) from TLS/handshake failures (which
/// propagate immediately without trying another IP).
enum PinnedConnectFailure: Error {
    case connectFailed(Error)
    case tlsFailed(Error)
}

/// Thread-safe one-shot wrapper ensuring a `CheckedContinuation` is resumed
/// strictly once even when connection state callbacks, timeouts, and task
/// cancellation race.
private final class OnceContinuation<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?

    init(_ continuation: CheckedContinuation<T, Error>) {
        self.continuation = continuation
    }

    func resume(returning value: T) {
        take()?.resume(returning: value)
    }

    func resume(throwing error: Error) {
        take()?.resume(throwing: error)
    }

    private func take() -> CheckedContinuation<T, Error>? {
        lock.lock()
        defer { lock.unlock() }
        let current = continuation
        continuation = nil
        return current
    }
}

/// Buffered incremental reader over a `PinnedByteStream` enforcing line-length
/// and streaming byte bounds without over-reading into unbounded memory.
final class BufferedStreamReader {
    private let stream: any PinnedByteStream
    private var buffer = Data()
    private var offset = 0

    init(stream: any PinnedByteStream) {
        self.stream = stream
    }

    private var availableCount: Int {
        buffer.count - offset
    }

    private func compactIfNeeded() {
        if offset >= buffer.count {
            buffer.removeAll(keepingCapacity: true)
            offset = 0
        } else if offset >= 4096 {
            buffer.removeSubrange(0 ..< offset)
            offset = 0
        }
    }

    /// Reads one CRLF- or LF-terminated ASCII/UTF-8 line, decrementing
    /// `budgetRemaining` by the raw bytes consumed (including line terminator).
    func readLine(budgetRemaining: inout Int) async throws -> String {
        var lineBytes = Data()
        while true {
            if offset < buffer.count {
                let slice = buffer[offset ..< buffer.count]
                if let newlineIndex = slice.firstIndex(of: 0x0A) {
                    let countWithNewline = newlineIndex - offset + 1
                    if countWithNewline > budgetRemaining {
                        throw URLError(.cannotParseResponse)
                    }
                    budgetRemaining -= countWithNewline
                    let endOfLine = newlineIndex
                    if endOfLine > offset {
                        lineBytes.append(buffer[offset ..< endOfLine])
                    }
                    offset = newlineIndex + 1
                    compactIfNeeded()
                    if lineBytes.last == 0x0D {
                        lineBytes.removeLast()
                    }
                    return String(decoding: lineBytes, as: UTF8.self)
                }
                let available = buffer.count - offset
                if available > budgetRemaining {
                    throw URLError(.cannotParseResponse)
                }
                budgetRemaining -= available
                lineBytes.append(buffer[offset ..< buffer.count])
                buffer.removeAll(keepingCapacity: true)
                offset = 0
            }

            guard budgetRemaining > 0 else {
                throw URLError(.cannotParseResponse)
            }
            let readSize = min(HttpResponseCapPolicy.chunkBytes, budgetRemaining)
            guard let chunk = try await stream.receive(maxLength: readSize), !chunk.isEmpty else {
                throw URLError(.networkConnectionLost)
            }
            buffer.append(chunk)
        }
    }

    /// Reads exactly `count` bytes in bounded chunks, delivering each chunk to
    /// `onChunk` before requesting more data from the socket.
    func readExact(_ count: Int, onChunk: (Data) throws -> Void) async throws {
        var remaining = count
        while remaining > 0 {
            if availableCount > 0 {
                let take = min(remaining, availableCount)
                let slice = Data(buffer[offset ..< (offset + take)])
                offset += take
                compactIfNeeded()
                try onChunk(slice)
                remaining -= take
                continue
            }
            let readSize = min(remaining, HttpResponseCapPolicy.chunkBytes)
            guard let chunk = try await stream.receive(maxLength: readSize), !chunk.isEmpty else {
                throw URLError(.networkConnectionLost)
            }
            buffer.append(chunk)
        }
    }

    /// Reads chunks until EOF, delivering each chunk to `onChunk`.
    func readUntilEOF(onChunk: (Data) throws -> Void) async throws {
        if availableCount > 0 {
            let slice = Data(buffer[offset ..< buffer.count])
            buffer.removeAll(keepingCapacity: true)
            offset = 0
            try onChunk(slice)
        }
        while true {
            guard let chunk = try await stream.receive(maxLength: HttpResponseCapPolicy.chunkBytes),
                  !chunk.isEmpty else {
                return
            }
            try onChunk(chunk)
        }
    }
}

/// Pure HTTP/1.1 wire serializer and response parser obeying
/// `DnsRebindingPinPolicy` framing and `HttpResponseCapPolicy` byte bounds.
enum PinnedHttpWire {
    /// Serializes one `PinnedHopPlan` and optional body to HTTP/1.1 wire bytes.
    static func serializeRequest(plan: PinnedHopPlan, body: Data?) -> Data {
        var head = "\(plan.method) \(plan.pathAndQuery) HTTP/1.1\r\n"
        head += "Host: \(plan.hostHeader)\r\n"
        head += "Connection: close\r\n"

        var hasAcceptEncoding = false
        for header in plan.headers {
            if header.name.lowercased() == "accept-encoding" {
                hasAcceptEncoding = true
            }
            head += "\(header.name): \(header.value)\r\n"
        }
        if !hasAcceptEncoding {
            head += "Accept-Encoding: identity\r\n"
        }
        if let contentType = plan.contentType {
            head += "Content-Type: \(contentType)\r\n"
        }
        if plan.sendContentLength {
            head += "Content-Length: \(body?.count ?? 0)\r\n"
        }
        head += "\r\n"

        var wire = Data(head.utf8)
        if let body, !body.isEmpty {
            wire.append(body)
        }
        return wire
    }

    /// Reads the HTTP/1.1 response status line and headers, skipping any 1xx
    /// informational responses (except 101) under a shared 64 KiB header-byte
    /// budget (`HttpResponseCapPolicy.maxHeaderBytes`).
    static func readResponseHead(
        from reader: BufferedStreamReader
    ) async throws -> (statusCode: Int, headers: [String: String]) {
        var headerBudget = HttpResponseCapPolicy.maxHeaderBytes
        while true {
            let statusLine = try await reader.readLine(budgetRemaining: &headerBudget)
            let statusCode = try parseStatusLine(statusLine)

            var headers: [String: String] = [:]
            var canonicalNames: [String: String] = [:]
            var seenContentLength: String?

            while true {
                let line = try await reader.readLine(budgetRemaining: &headerBudget)
                if line.isEmpty {
                    break
                }
                guard let colonIndex = line.firstIndex(of: ":") else {
                    throw URLError(.cannotParseResponse)
                }
                let rawName = String(line[..<colonIndex]).trimmingCharacters(in: .whitespaces)
                let rawValue = String(line[line.index(after: colonIndex)...])
                    .trimmingCharacters(in: .whitespaces)
                guard !rawName.isEmpty else {
                    throw URLError(.cannotParseResponse)
                }
                let lower = rawName.lowercased()
                if lower == "content-length" {
                    if let previous = seenContentLength, previous != rawValue {
                        throw EndpointBlockedError("Conflicting Content-Length headers")
                    }
                    seenContentLength = rawValue
                }
                if let existingKey = canonicalNames[lower] {
                    if lower == "content-length" {
                        headers[existingKey] = rawValue
                    } else if let existing = headers[existingKey] {
                        headers[existingKey] = "\(existing), \(rawValue)"
                    } else {
                        headers[existingKey] = rawValue
                    }
                } else {
                    canonicalNames[lower] = rawName
                    headers[rawName] = rawValue
                }
            }

            if DnsRebindingPinPolicy.isInformational(status: statusCode) {
                continue
            }
            return (statusCode, headers)
        }
    }

    /// Reads a response body according to `DnsRebindingPinPolicy.bodyKind`
    /// while enforcing `HttpResponseCapPolicy` limits on declared length,
    /// chunked frames, and streamed bytes.
    static func readResponseBody(
        method: String,
        statusCode: Int,
        headers: [String: String],
        from reader: BufferedStreamReader,
        maxResponseBytes: Int
    ) async throws -> Data {
        let effectiveLimit = try mapCapError {
            try HttpResponseCapPolicy.effectiveCap(
                status: statusCode,
                maxResponseBytes: maxResponseBytes
            )
        }
        let bodyKind = try DnsRebindingPinPolicy.bodyKind(
            method: method,
            status: statusCode,
            headers: headers
        )

        switch bodyKind {
        case .empty:
            return Data()

        case .fixedLength(let length):
            try mapCapError {
                try HttpResponseCapPolicy.checkDeclaredLength(
                    Int64(length),
                    limit: effectiveLimit
                )
            }
            if length == 0 {
                return Data()
            }
            var total = 0
            var buffer = Data(
                capacity: HttpResponseCapPolicy.initialCapacity(
                    declaredLength: Int64(length),
                    limit: effectiveLimit
                )
            )
            try await reader.readExact(length) { chunk in
                total = try mapCapError {
                    try HttpResponseCapPolicy.accumulate(
                        total: total,
                        chunkCount: chunk.count,
                        limit: effectiveLimit
                    )
                }
                buffer.append(chunk)
            }
            return buffer

        case .chunked:
            return try await readChunkedBody(
                from: reader,
                effectiveLimit: effectiveLimit
            )

        case .untilClose:
            var total = 0
            var buffer = Data(
                capacity: HttpResponseCapPolicy.initialCapacity(
                    declaredLength: -1,
                    limit: effectiveLimit
                )
            )
            try await reader.readUntilEOF { chunk in
                total = try mapCapError {
                    try HttpResponseCapPolicy.accumulate(
                        total: total,
                        chunkCount: chunk.count,
                        limit: effectiveLimit
                    )
                }
                buffer.append(chunk)
            }
            return buffer
        }
    }

    private static func readChunkedBody(
        from reader: BufferedStreamReader,
        effectiveLimit: Int
    ) async throws -> Data {
        var total = 0
        var buffer = Data(
            capacity: HttpResponseCapPolicy.initialCapacity(
                declaredLength: -1,
                limit: effectiveLimit
            )
        )
        var trailerBudget = HttpResponseCapPolicy.maxHeaderBytes

        while true {
            var lineBudget = HttpResponseCapPolicy.maxHeaderBytes
            let sizeLine = try await reader.readLine(budgetRemaining: &lineBudget)
            let chunkSize = try parseChunkSize(sizeLine)

            if chunkSize == 0 {
                // Consume optional trailer headers until the terminating empty line.
                while true {
                    let trailerLine = try await reader.readLine(budgetRemaining: &trailerBudget)
                    if trailerLine.isEmpty {
                        break
                    }
                }
                return buffer
            }

            try mapCapError {
                try HttpResponseCapPolicy.checkChunk(
                    chunkSize: chunkSize,
                    total: total,
                    limit: effectiveLimit
                )
            }
            try await reader.readExact(chunkSize) { chunk in
                total = try mapCapError {
                    try HttpResponseCapPolicy.accumulate(
                        total: total,
                        chunkCount: chunk.count,
                        limit: effectiveLimit
                    )
                }
                buffer.append(chunk)
            }
            // Each chunk is followed by CRLF (empty line).
            var crlfBudget = 2
            let separator = try await reader.readLine(budgetRemaining: &crlfBudget)
            guard separator.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
        }
    }

    static func parseStatusLine(_ line: String) throws -> Int {
        let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard parts.count >= 2,
              parts[0].hasPrefix("HTTP/1."),
              parts[1].count == 3,
              parts[1].allSatisfy(\.isNumber),
              let status = Int(parts[1]),
              (100 ... 599).contains(status) else {
            throw URLError(.cannotParseResponse)
        }
        return status
    }

    static func parseChunkSize(_ rawLine: String) throws -> Int {
        let token = rawLine.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !token.isEmpty,
              !token.hasPrefix("+"),
              !token.hasPrefix("-"),
              token.allSatisfy(\.isHexDigit),
              let size = Int(token, radix: 16),
              size >= 0 else {
            throw URLError(.cannotParseResponse)
        }
        return size
    }

    static func headerValue(named target: String, in headers: [String: String]) -> String? {
        let lower = target.lowercased()
        return headers.first(where: { $0.key.lowercased() == lower })?.value
    }

    private static func mapCapError<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as HttpResponseCapError {
            if let tooLarge = error.tooLarge {
                throw tooLarge
            }
            throw error
        }
    }
}

#if canImport(Network)
    /// Live `Network.framework` (`NWConnection`) stream pinned to a single
    /// validated IP-literal `NWEndpoint.hostPort`, with TLS SNI and `SecTrust`
    /// hostname verification configured from `PinnedHopPlan`.
    final class NWConnectionPinnedStream: PinnedByteStream, @unchecked Sendable {
        private let connection: NWConnection
        private let queue: DispatchQueue
        private let lock = NSLock()
        private var isClosed = false

        private init(connection: NWConnection, queue: DispatchQueue) {
            self.connection = connection
            self.queue = queue
        }

        /// Builds `NWProtocolTLS.Options` for a `PinnedHopPlan`:
        /// - Sets SNI from `plan.tlsServerName` (leaving SNI unset for IP-literal hosts).
        /// - Verifies the server certificate against `plan.verificationHost` using
        ///   `SecPolicyCreateSSL(true, verificationHost as CFString)` and `SecTrustEvaluateWithError`.
        /// - c964: when the active grid opted into unverified TLS
        ///   (`allowInsecureTls`, Android 13c99ecc NoVerifySSLCert) and no
        ///   test evaluator is injected, chain and hostname verification
        ///   are both skipped; strict grids always verify.
        static func makeTLSOptions(
            plan: PinnedHopPlan,
            queue: DispatchQueue,
            trustEvaluator: (@Sendable (SecTrust, String) -> Bool)? = nil,
            allowInsecureTls: Bool = false
        ) -> NWProtocolTLS.Options {
            let tlsOptions = NWProtocolTLS.Options()
            let secOptions = tlsOptions.securityProtocolOptions
            sec_protocol_options_set_min_tls_protocol_version(secOptions, .TLSv12)
            sec_protocol_options_add_tls_application_protocol(secOptions, "http/1.1")
            if let serverName = plan.tlsServerName {
                serverName.withCString { cString in
                    sec_protocol_options_set_tls_server_name(secOptions, cString)
                }
            }
            let verificationHost = plan.verificationHost
            sec_protocol_options_set_verify_block(
                secOptions,
                { _, trust, verifyComplete in
                    let secTrust = sec_trust_copy_ref(trust).takeRetainedValue()
                    let trusted: Bool
                    if allowInsecureTls, trustEvaluator == nil {
                        // c964 per-grid opt-in only; the
                        // transport is rebuilt on grid
                        // switch, so this never leaks
                        // into a strict grid's session.
                        trusted = true
                    } else if let trustEvaluator {
                        trusted = trustEvaluator(secTrust, verificationHost)
                    } else {
                        let policy = SecPolicyCreateSSL(true, verificationHost as CFString)
                        SecTrustSetPolicies(secTrust, policy)
                        var cfError: CFError?
                        trusted = SecTrustEvaluateWithError(secTrust, &cfError)
                    }
                    verifyComplete(trusted)
                },
                queue
            )
            return tlsOptions
        }

        static func open(
            address: PinnedAddress,
            plan: PinnedHopPlan,
            timeoutMs: Int,
            queue: DispatchQueue,
            trustEvaluator: (@Sendable (SecTrust, String) -> Bool)? = nil,
            allowInsecureTls: Bool = false
        ) async throws -> NWConnectionPinnedStream {
            guard plan.port > 0, plan.port <= 65_535,
                  let nwPort = NWEndpoint.Port(rawValue: UInt16(plan.port)) else {
                throw EndpointBlockedError("Invalid port \(plan.port)")
            }
            guard timeoutMs > 0 else {
                throw PinnedConnectFailure.connectFailed(URLError(.timedOut))
            }

            let tcpOptions = NWProtocolTCP.Options()
            tcpOptions.connectionTimeout = max(1, (timeoutMs + 999) / 1000)
            let tlsOptions = plan.isHttps
                ? makeTLSOptions(
                    plan: plan, queue: queue,
                    trustEvaluator: trustEvaluator,
                    allowInsecureTls: allowInsecureTls)
                : nil
            let parameters = NWParameters(tls: tlsOptions, tcp: tcpOptions)
            let endpoint = NWEndpoint.hostPort(host: address.nwEndpointHost, port: nwPort)
            let connection = NWConnection(to: endpoint, using: parameters)
            let stream = NWConnectionPinnedStream(connection: connection, queue: queue)

            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    let once = OnceContinuation(continuation)
                    let timeoutWork = DispatchWorkItem {
                        connection.cancel()
                        once.resume(throwing: PinnedConnectFailure.connectFailed(URLError(.timedOut)))
                    }
                    queue.asyncAfter(
                        deadline: .now() + .milliseconds(timeoutMs),
                        execute: timeoutWork
                    )

                    connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            timeoutWork.cancel()
                            connection.stateUpdateHandler = nil
                            once.resume(returning: ())
                        case .failed(let error):
                            timeoutWork.cancel()
                            connection.stateUpdateHandler = nil
                            connection.cancel()
                            once.resume(throwing: Self.classifyConnectError(error))
                        case .waiting(let error):
                            if Self.isImmediateFailureWaitingError(error) {
                                timeoutWork.cancel()
                                connection.stateUpdateHandler = nil
                                connection.cancel()
                                once.resume(throwing: Self.classifyConnectError(error))
                            }
                        case .cancelled:
                            timeoutWork.cancel()
                            connection.stateUpdateHandler = nil
                            once.resume(throwing: PinnedConnectFailure.connectFailed(CancellationError()))
                        default:
                            break
                        }
                    }
                    connection.start(queue: queue)
                }
            } onCancel: {
                stream.close()
            }

            return stream
        }

        private static func classifyConnectError(_ error: NWError) -> PinnedConnectFailure {
            switch error {
            case .tls:
                return .tlsFailed(error)
            default:
                return .connectFailed(error)
            }
        }

        private static func isImmediateFailureWaitingError(_ error: NWError) -> Bool {
            switch error {
            case .tls:
                return true
            case .posix(let code):
                switch code {
                case .ECONNREFUSED, .EHOSTUNREACH, .ENETUNREACH,
                     .ECONNRESET, .ETIMEDOUT, .EADDRNOTAVAIL:
                    return true
                default:
                    return false
                }
            default:
                return false
            }
        }

        func send(_ data: Data) async throws {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    let once = OnceContinuation(continuation)
                    if checkClosed() {
                        once.resume(throwing: CancellationError())
                        return
                    }
                    connection.send(
                        content: data,
                        completion: .contentProcessed { error in
                            if let error {
                                once.resume(throwing: error)
                            } else {
                                once.resume(returning: ())
                            }
                        }
                    )
                }
            } onCancel: {
                self.close()
            }
        }

        func receive(maxLength: Int) async throws -> Data? {
            let clamped = max(1, maxLength)
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data?, Error>) in
                    let once = OnceContinuation(continuation)
                    if checkClosed() {
                        once.resume(throwing: CancellationError())
                        return
                    }
                    connection.receive(minimumIncompleteLength: 1, maximumLength: clamped) { data, _, _, error in
                        if let error {
                            once.resume(throwing: error)
                        } else if let data, !data.isEmpty {
                            once.resume(returning: data)
                        } else {
                            once.resume(returning: nil)
                        }
                    }
                }
            } onCancel: {
                self.close()
            }
        }

        func close() {
            lock.lock()
            let alreadyClosed = isClosed
            isClosed = true
            lock.unlock()
            if !alreadyClosed {
                connection.stateUpdateHandler = nil
                connection.cancel()
            }
        }

        private func checkClosed() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return isClosed
        }
    }
#endif

/// Unified `Network.framework` (`NWConnection`) HTTP/1.1 transport driven by
/// `DnsRebindingPinPolicy` and `HttpResponseCapPolicy`.
///
/// Security invariants:
/// - Never caches or reuses a `PinnedHopPlan` across requests or redirects.
/// - Resolves DNS at most once per hop via `DnsRebindingPinPolicy.resolveAndValidate`
///   and connects directly to validated IP-literal bytes (`NWEndpoint.hostPort`).
/// - Shares a single timeout budget across connect fallback attempts via
///   `PinnedConnectAttempts.attemptTimeoutMs`.
/// - Propagates TLS and post-connect errors without falling through to other IPs.
/// - Enforces bounded redirects (`maxRedirects == 5`), re-resolves/re-validates
///   every redirect hop, and strips `Authorization`/`Cookie` cross-host.
/// - Enforces `HttpResponseCapPolicy` on every response body.
public final class PinnedHttpTransport: @unchecked Sendable {
    typealias ConnectionOpener = @Sendable (PinnedAddress, PinnedHopPlan, Int) async throws -> any PinnedByteStream

    public static let defaultTimeoutSeconds: TimeInterval = 60

    public let endpointPolicy: EndpointSecurityPolicy
    private let resolver: (String) throws -> [PinnedAddress]
    private let defaultTimeoutInterval: TimeInterval
    private let connectionOpener: ConnectionOpener
    private let lock = NSLock()
    private var activeStreams: [ObjectIdentifier: any PinnedByteStream] = [:]

    public convenience init(
        endpointPolicy: EndpointSecurityPolicy = .publicOnly,
        defaultTimeoutInterval: TimeInterval = defaultTimeoutSeconds,
        resolver: @escaping (String) throws -> [PinnedAddress] = PinnedDnsResolver.resolve
    ) {
        #if canImport(Network)
            let queue = DispatchQueue(
                label: "app.linkpoint.pinned-http-transport",
                qos: .userInitiated,
                attributes: .concurrent
            )
            self.init(
                endpointPolicy: endpointPolicy,
                defaultTimeoutInterval: defaultTimeoutInterval,
                resolver: resolver,
                connectionOpener: { address, plan, timeoutMs in
                    try await NWConnectionPinnedStream.open(
                        address: address,
                        plan: plan,
                        timeoutMs: timeoutMs,
                        queue: queue,
                        allowInsecureTls:
                            endpointPolicy.allowInsecureTls
                    )
                }
            )
        #else
            self.init(
                endpointPolicy: endpointPolicy,
                defaultTimeoutInterval: defaultTimeoutInterval,
                resolver: resolver,
                connectionOpener: { _, _, _ in
                    throw URLError(.unsupportedURL)
                }
            )
        #endif
    }

    #if canImport(Network) && canImport(Security)
        /// Internal initializer allowing TLS verification tests to inject a
        /// self-signed test anchor evaluator while exercising live `NWConnection`
        /// and `NWProtocolTLS.Options`.
        convenience init(
            endpointPolicy: EndpointSecurityPolicy = .publicOnly,
            defaultTimeoutInterval: TimeInterval = defaultTimeoutSeconds,
            resolver: @escaping (String) throws -> [PinnedAddress] = PinnedDnsResolver.resolve,
            tlsTrustEvaluator: @escaping @Sendable (SecTrust, String) -> Bool
        ) {
            let queue = DispatchQueue(
                label: "app.linkpoint.pinned-http-transport.test",
                qos: .userInitiated,
                attributes: .concurrent
            )
            self.init(
                endpointPolicy: endpointPolicy,
                defaultTimeoutInterval: defaultTimeoutInterval,
                resolver: resolver,
                connectionOpener: { address, plan, timeoutMs in
                    try await NWConnectionPinnedStream.open(
                        address: address,
                        plan: plan,
                        timeoutMs: timeoutMs,
                        queue: queue,
                        trustEvaluator: tlsTrustEvaluator
                    )
                }
            )
        }
    #endif

    init(
        endpointPolicy: EndpointSecurityPolicy = .publicOnly,
        defaultTimeoutInterval: TimeInterval = defaultTimeoutSeconds,
        resolver: @escaping (String) throws -> [PinnedAddress] = PinnedDnsResolver.resolve,
        connectionOpener: @escaping ConnectionOpener
    ) {
        self.endpointPolicy = endpointPolicy
        self.defaultTimeoutInterval = defaultTimeoutInterval > 0
            ? defaultTimeoutInterval
            : Self.defaultTimeoutSeconds
        self.resolver = resolver
        self.connectionOpener = connectionOpener
    }

    deinit {
        cancelAll()
    }

    /// Cancels all in-flight pinned socket connections (called on policy switch,
    /// logout, or session invalidation).
    public func cancelAll() {
        lock.lock()
        let streams = Array(activeStreams.values)
        activeStreams.removeAll()
        lock.unlock()
        for stream in streams {
            stream.close()
        }
    }

    /// Executes an HTTP/1.1 request from a `URLRequest` using a fresh per-hop
    /// `PinnedHopPlan` and streaming `HttpResponseCapPolicy` enforcement.
    public func execute(
        request: URLRequest,
        timeoutInterval: TimeInterval? = nil,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (data: Data, response: HTTPURLResponse) {
        guard let url = request.url else {
            throw EndpointBlockedError("Request is missing a URL")
        }
        let method = request.httpMethod ?? "GET"
        let headers: [(name: String, value: String)] = (request.allHTTPHeaderFields ?? [:])
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { (name: $0.key, value: $0.value) }
        let body = request.httpBody ?? Self.readBodyStream(request.httpBodyStream)
        let contentType = request.value(forHTTPHeaderField: "Content-Type")
        let effectiveTimeout: TimeInterval?
        if let timeoutInterval {
            effectiveTimeout = timeoutInterval
        } else if request.timeoutInterval > 0 {
            effectiveTimeout = request.timeoutInterval
        } else {
            effectiveTimeout = defaultTimeoutInterval
        }
        return try await execute(
            url: url,
            method: method,
            headers: headers,
            body: body,
            contentType: contentType,
            timeoutInterval: effectiveTimeout,
            maxResponseBytes: maxResponseBytes
        )
    }

    /// Executes an HTTP/1.1 request through `DnsRebindingPinPolicy`, resolving
    /// and validating DNS once per hop and connecting directly to validated
    /// IP-literal endpoints.
    public func execute(
        url: URL,
        method: String = "GET",
        headers: [(name: String, value: String)] = [],
        body: Data? = nil,
        contentType: String? = nil,
        timeoutInterval: TimeInterval? = nil,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (data: Data, response: HTTPURLResponse) {
        try HttpResponseCapPolicy.validate(maxResponseBytes: maxResponseBytes)
        let startedAt = ProcessInfo.processInfo.systemUptime
        let effectiveTimeout = (timeoutInterval ?? defaultTimeoutInterval) > 0
            ? (timeoutInterval ?? defaultTimeoutInterval)
            : defaultTimeoutInterval
        let budgetMs = max(1, Int((effectiveTimeout * 1000).rounded(.up)))

        // Fresh policy per request: plans are single-hop and never reused.
        let pinPolicy = DnsRebindingPinPolicy(
            endpointPolicy: endpointPolicy,
            resolver: resolver
        )

        var currentPlan = try pinPolicy.plan(
            url: url.absoluteString,
            method: method,
            headers: headers,
            hasBody: body != nil,
            contentType: contentType
        )
        var currentBody = body
        var redirectsSoFar = 0

        while true {
            try Task.checkCancellation()
            let (statusCode, responseHeaders, responseBody) = try await executeSingleHop(
                plan: currentPlan,
                body: currentBody,
                startedAt: startedAt,
                budgetMs: budgetMs,
                maxResponseBytes: maxResponseBytes
            )

            let location = PinnedHttpWire.headerValue(named: "location", in: responseHeaders)
            if let redirect = try pinPolicy.redirectPlan(
                status: statusCode,
                method: currentPlan.method,
                current: currentPlan.url,
                location: location,
                redirectsSoFar: redirectsSoFar,
                headers: Self.headersForRedirect(
                    currentPlan.headers,
                    status: statusCode,
                    method: currentPlan.method
                ),
                hasBody: currentBody != nil,
                contentType: currentPlan.contentType
            ) {
                redirectsSoFar += 1
                currentPlan = redirect.plan
                if redirect.dropBody {
                    currentBody = nil
                }
                continue
            }

            guard let httpResponse = HTTPURLResponse(
                url: currentPlan.url,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: responseHeaders
            ) else {
                throw URLError(.badServerResponse)
            }
            return (responseBody, httpResponse)
        }
    }

    private func executeSingleHop(
        plan: PinnedHopPlan,
        body: Data?,
        startedAt: TimeInterval,
        budgetMs: Int,
        maxResponseBytes: Int
    ) async throws -> (statusCode: Int, headers: [String: String], body: Data) {
        let stream = try await connectWithFallback(
            plan: plan,
            startedAt: startedAt,
            budgetMs: budgetMs
        )
        let streamKey = ObjectIdentifier(stream)
        registerStream(stream, key: streamKey)
        defer {
            unregisterStream(key: streamKey)
            stream.close()
        }

        let wireRequest = PinnedHttpWire.serializeRequest(plan: plan, body: body)
        try await stream.send(wireRequest)

        let reader = BufferedStreamReader(stream: stream)
        let (statusCode, responseHeaders) = try await PinnedHttpWire.readResponseHead(from: reader)

        // When a redirect status carries a non-blank Location, skip reading the
        // redirect body; the caller will either follow the redirect via
        // `redirectPlan` or throw if the redirect target is blocked.
        if DnsRebindingPinPolicy.redirectStatuses.contains(statusCode),
           let location = PinnedHttpWire.headerValue(named: "location", in: responseHeaders),
           !location.trimmingCharacters(in: .whitespaces).isEmpty {
            return (statusCode, responseHeaders, Data())
        }

        let responseBody = try await PinnedHttpWire.readResponseBody(
            method: plan.method,
            statusCode: statusCode,
            headers: responseHeaders,
            from: reader,
            maxResponseBytes: maxResponseBytes
        )
        return (statusCode, responseHeaders, responseBody)
    }

    /// Connects across `plan.addresses` in order using `PinnedConnectAttempts`
    /// and a single shared deadline (`PinnedConnectAttempts.attemptTimeoutMs`).
    /// Never re-resolves DNS, never falls through on TLS errors, and never
    /// falls through after a connection succeeds.
    private func connectWithFallback(
        plan: PinnedHopPlan,
        startedAt: TimeInterval,
        budgetMs: Int
    ) async throws -> any PinnedByteStream {
        var attempts = PinnedConnectAttempts(addresses: plan.addresses)
        var lastError: Error = URLError(.cannotConnectToHost)

        while let address = attempts.current {
            try Task.checkCancellation()
            let elapsedMs = Int((max(0, ProcessInfo.processInfo.systemUptime - startedAt) * 1000).rounded(.down))
            let remainingMs = PinnedConnectAttempts.attemptTimeoutMs(
                budgetMs: budgetMs,
                elapsedMs: elapsedMs
            )
            guard remainingMs > 0 else {
                throw URLError(.timedOut)
            }

            do {
                let stream = try await connectionOpener(address, plan, remainingMs)
                attempts.recordConnected()
                return stream
            } catch let error as PinnedConnectFailure {
                switch error {
                case .tlsFailed(let underlying):
                    throw underlying
                case .connectFailed(let underlying):
                    if underlying is CancellationError {
                        throw underlying
                    }
                    lastError = underlying
                    attempts.recordConnectFailure()
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                attempts.recordConnectFailure()
            }
        }

        throw lastError
    }

    private static func headersForRedirect(
        _ headers: [(name: String, value: String)],
        status: Int,
        method: String
    ) -> [(name: String, value: String)] {
        let upper = method.uppercased()
        let willDropBody = (status == 303 && upper != "HEAD")
            || ((status == 301 || status == 302) && upper == "POST")
        guard willDropBody else { return headers }
        return headers.filter { $0.name.lowercased() != "content-type" }
    }

    private func registerStream(_ stream: any PinnedByteStream, key: ObjectIdentifier) {
        lock.lock()
        activeStreams[key] = stream
        lock.unlock()
    }

    private func unregisterStream(key: ObjectIdentifier) {
        lock.lock()
        activeStreams.removeValue(forKey: key)
        lock.unlock()
    }

    private static func readBodyStream(_ stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: HttpResponseCapPolicy.chunkBytes)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 {
                data.append(buffer, count: count)
            } else {
                break
            }
        }
        return data
    }
}

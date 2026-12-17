import Foundation
#if canImport(Darwin)
    import Darwin
#endif
#if canImport(Network)
    import Network
#endif

/// Typed startup/binding failures surfaced by the embedded local region
/// server engine and presented in `LocalRegionView` / `SessionBridge`.
enum LocalRegionServerError: Error, Equatable, LocalizedError {
    case unsupportedPlatform
    case noPrivateLanAddress
    case untrustedLoginURL(String)
    case bindFailed(port: UInt16, detail: String)

    var errorDescription: String? {
        switch self {
        case .unsupportedPlatform:
            return "On-device local region hosting is not supported on this platform."
        case .noPrivateLanAddress:
            return "Connect to a private Wi-Fi or LAN network before sharing your local region."
        case .untrustedLoginURL(let url):
            return "Refusing untrusted local login URL: \(url)"
        case .bindFailed(let port, let detail):
            return "Could not bind local region port \(port): \(detail)"
        }
    }
}

/// Active server handle returned when both HTTP and UDP listeners are bound
/// and ready to accept connections.
struct LocalRegionRunningHandle: Equatable, Sendable {
    let loginURL: String
    let advertisedHost: String
    let httpPort: Int
    let udpPort: Int
    let shareable: Bool
    let inviteCode: String?
}

/// Abstraction over the embedded HTTP + UDP listener backend so
/// `LocalRegionRuntime` can run on native `Network.framework` in production
/// and on deterministic fakes in unit tests.
protocol LocalRegionHostEngine: AnyObject {
    var isSupported: Bool { get }

    func start(
        shareable: Bool,
        httpPort: UInt16,
        udpPort: UInt16,
        activeSecret: String,
        inviteCode: String?,
        eventQueuePollMilliseconds: Int,
        onUnexpectedStop: @escaping @Sendable (String) -> Void
    ) async throws -> LocalRegionRunningHandle

    func stop()
}

/// Factory creating the default platform host engine.
enum LocalRegionHostEngineFactory {
    static var isNativeHostingSupported: Bool {
        #if canImport(Network)
            return true
        #else
            return false
        #endif
    }

    static func makeDefault() -> LocalRegionHostEngine {
        #if canImport(Network)
            return NetworkLocalRegionServer()
        #else
            return UnsupportedLocalRegionHostEngine()
        #endif
    }
}

/// Fallback engine on platforms without `Network.framework` (such as Linux
/// SwiftPM test hosts that do not inject a test double).
final class UnsupportedLocalRegionHostEngine: LocalRegionHostEngine {
    var isSupported: Bool { false }

    func start(
        shareable _: Bool,
        httpPort _: UInt16,
        udpPort _: UInt16,
        activeSecret _: String,
        inviteCode _: String?,
        eventQueuePollMilliseconds _: Int,
        onUnexpectedStop _: @escaping @Sendable (String) -> Void
    ) async throws -> LocalRegionRunningHandle {
        throw LocalRegionServerError.unsupportedPlatform
    }

    func stop() {}
}

#if canImport(Network)
    /// Native Apple `Network.framework` (`NWListener`) HTTP + UDP server
    /// engine backing `Linkpoint Local` across iOS, macOS, and visionOS.
    final class NetworkLocalRegionServer: LocalRegionHostEngine, @unchecked Sendable {
        var isSupported: Bool { true }

        private let queue = DispatchQueue(label: "app.linkpoint.local-region.server", qos: .userInitiated)
        private let stateLock = NSLock()
        private var httpListener: NWListener?
        private var udpListener: NWListener?
        private var engineCore: LocalRegionEngineCore?
        private var activeConnections: [ObjectIdentifier: NWConnection] = [:]
        private var udpPeersByID: [String: NWConnection] = [:]
        private var pendingPollWorkItems: [UUID: DispatchWorkItem] = [:]
        private var isRunning = false

        deinit {
            stop()
        }

        func start(
            shareable: Bool,
            httpPort: UInt16 = UInt16(LocalRegion.defaultHTTPPort),
            udpPort: UInt16 = UInt16(LocalRegion.defaultUDPPort),
            activeSecret: String,
            inviteCode: String?,
            eventQueuePollMilliseconds: Int = LocalRegion.eventQueuePollMilliseconds,
            onUnexpectedStop: @escaping @Sendable (String) -> Void
        ) async throws -> LocalRegionRunningHandle {
            stop()

            let advertisedHost: String
            if shareable {
                guard let lanIP = Self.detectPrivateLanIPv4() else {
                    throw LocalRegionServerError.noPrivateLanAddress
                }
                advertisedHost = lanIP
            } else {
                advertisedHost = "127.0.0.1"
            }

            let bindHost: NWEndpoint.Host = shareable ? .ipv4(.any) : .ipv4(.loopback)

            let httpParams = NWParameters.tcp
            httpParams.allowLocalEndpointReuse = true
            let nwHttpPort: NWEndpoint.Port = httpPort == 0
                ? .any
                : (NWEndpoint.Port(rawValue: httpPort) ?? .any)
            httpParams.requiredLocalEndpoint = .hostPort(host: bindHost, port: nwHttpPort)

            let udpParams = NWParameters.udp
            udpParams.allowLocalEndpointReuse = true
            let nwUdpPort: NWEndpoint.Port = udpPort == 0
                ? .any
                : (NWEndpoint.Port(rawValue: udpPort) ?? .any)
            udpParams.requiredLocalEndpoint = .hostPort(host: bindHost, port: nwUdpPort)

            let createdHttpListener: NWListener
            let createdUdpListener: NWListener
            do {
                createdHttpListener = try NWListener(using: httpParams)
            } catch {
                throw LocalRegionServerError.bindFailed(port: httpPort, detail: error.localizedDescription)
            }
            do {
                createdUdpListener = try NWListener(using: udpParams)
            } catch {
                createdHttpListener.cancel()
                throw LocalRegionServerError.bindFailed(port: udpPort, detail: error.localizedDescription)
            }

            createdHttpListener.newConnectionHandler = { [weak self] connection in
                self?.acceptHttpConnection(connection)
            }
            createdUdpListener.newConnectionHandler = { [weak self] connection in
                self?.acceptUdpConnection(connection)
            }

            let boundHttpPort: UInt16
            let boundUdpPort: UInt16
            do {
                boundHttpPort = try await startListenerAndAwaitReady(
                    createdHttpListener,
                    requestedPort: httpPort,
                    onUnexpectedFailure: { [weak self] detail in
                        self?.handleListenerFailure(detail: detail, onUnexpectedStop: onUnexpectedStop)
                    }
                )
                boundUdpPort = try await startListenerAndAwaitReady(
                    createdUdpListener,
                    requestedPort: udpPort,
                    onUnexpectedFailure: { [weak self] detail in
                        self?.handleListenerFailure(detail: detail, onUnexpectedStop: onUnexpectedStop)
                    }
                )
            } catch {
                createdHttpListener.newConnectionHandler = nil
                createdUdpListener.newConnectionHandler = nil
                createdHttpListener.cancel()
                createdUdpListener.cancel()
                throw error
            }

            let resolvedLoginURL = LocalRegion.loginURL(host: advertisedHost, httpPort: Int(boundHttpPort))
            guard LocalSimulatorAutoStartPolicy.isTrustedLocalLoginURL(resolvedLoginURL) else {
                createdHttpListener.newConnectionHandler = nil
                createdUdpListener.newConnectionHandler = nil
                createdHttpListener.cancel()
                createdUdpListener.cancel()
                throw LocalRegionServerError.untrustedLoginURL(resolvedLoginURL)
            }

            let core = LocalRegionEngineCore(configuration: .init(
                advertisedHost: advertisedHost,
                httpPort: Int(boundHttpPort),
                udpPort: Int(boundUdpPort),
                shareable: shareable,
                activeSecret: activeSecret,
                inviteCode: shareable ? inviteCode : nil,
                eventQueuePollMilliseconds: eventQueuePollMilliseconds
            ))

            stateLock.withLock {
                self.httpListener = createdHttpListener
                self.udpListener = createdUdpListener
                self.engineCore = core
                self.isRunning = true
            }

            return LocalRegionRunningHandle(
                loginURL: resolvedLoginURL,
                advertisedHost: advertisedHost,
                httpPort: Int(boundHttpPort),
                udpPort: Int(boundUdpPort),
                shareable: shareable,
                inviteCode: shareable ? inviteCode : nil
            )
        }

        func stop() {
            let (http, udp, connections, polls) = stateLock.withLock {
                let h = httpListener
                let u = udpListener
                let conns = Array(activeConnections.values)
                let workItems = Array(pendingPollWorkItems.values)
                httpListener = nil
                udpListener = nil
                engineCore = nil
                activeConnections.removeAll()
                udpPeersByID.removeAll()
                pendingPollWorkItems.removeAll()
                isRunning = false
                return (h, u, conns, workItems)
            }

            for item in polls {
                item.cancel()
            }
            http?.stateUpdateHandler = nil
            http?.newConnectionHandler = nil
            http?.cancel()
            udp?.stateUpdateHandler = nil
            udp?.newConnectionHandler = nil
            udp?.cancel()
            for conn in connections {
                conn.cancel()
            }
        }

        // MARK: - Listener Startup

        private func startListenerAndAwaitReady(
            _ listener: NWListener,
            requestedPort: UInt16,
            onUnexpectedFailure: @escaping @Sendable (String) -> Void
        ) async throws -> UInt16 {
            try await withCheckedThrowingContinuation { continuation in
                let gate = NSLock()
                var resumed = false

                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        let port = listener.port?.rawValue ?? requestedPort
                        let shouldResume = gate.withLock { () -> Bool in
                            guard !resumed else { return false }
                            resumed = true
                            return true
                        }
                        if shouldResume {
                            continuation.resume(returning: port)
                        }
                    case .failed(let error):
                        let detail = error.localizedDescription
                        let shouldResume = gate.withLock { () -> Bool in
                            guard !resumed else { return false }
                            resumed = true
                            return true
                        }
                        if shouldResume {
                            continuation.resume(throwing: LocalRegionServerError.bindFailed(
                                port: requestedPort,
                                detail: detail
                            ))
                        } else {
                            onUnexpectedFailure(detail)
                        }
                    case .cancelled:
                        let shouldResume = gate.withLock { () -> Bool in
                            guard !resumed else { return false }
                            resumed = true
                            return true
                        }
                        if shouldResume {
                            continuation.resume(throwing: LocalRegionServerError.bindFailed(
                                port: requestedPort,
                                detail: "Listener cancelled before becoming ready."
                            ))
                        }
                    default:
                        break
                    }
                }
                listener.start(queue: queue)
            }
        }

        private func handleListenerFailure(
            detail: String,
            onUnexpectedStop: @escaping @Sendable (String) -> Void
        ) {
            let wasRunning = stateLock.withLock { isRunning }
            guard wasRunning else { return }
            stop()
            onUnexpectedStop(detail)
        }

        // MARK: - HTTP Connection Handling

        private func acceptHttpConnection(_ connection: NWConnection) {
            let id = ObjectIdentifier(connection)
            let allowed = stateLock.withLock { () -> Bool in
                guard isRunning else { return false }
                activeConnections[id] = connection
                return true
            }
            guard allowed else {
                connection.cancel()
                return
            }

            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled:
                    self?.removeConnection(id)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            receiveHttpChunk(connection: connection, id: id, accumulated: Data())
        }

        private func receiveHttpChunk(
            connection: NWConnection,
            id: ObjectIdentifier,
            accumulated: Data
        ) {
            let maxTotal = LocalRegion.maxHeaderBytes + LocalRegion.maxBodyBytes + 1
            let remainingBudget = max(1, min(65536, maxTotal - accumulated.count))
            connection.receive(minimumIncompleteLength: 1, maximumLength: remainingBudget) { [weak self] data, _, isComplete, error in
                guard let self else {
                    connection.cancel()
                    return
                }
                if error != nil {
                    self.closeConnection(connection, id: id)
                    return
                }

                var buffer = accumulated
                if let data, !data.isEmpty {
                    buffer.append(data)
                }

                switch LocalRegionProtocol.parseHttpRequest(buffer) {
                case .incomplete:
                    if isComplete {
                        self.sendHttpAndClose(
                            connection: connection,
                            id: id,
                            payload: LocalRegionProtocol.encodeHttpResponse(
                                status: 400,
                                reason: "Bad Request",
                                contentType: "text/plain; charset=utf-8",
                                body: Data("Incomplete HTTP request".utf8)
                            )
                        )
                    } else {
                        self.receiveHttpChunk(connection: connection, id: id, accumulated: buffer)
                    }

                case .tooLargeHeader:
                    self.sendHttpAndClose(
                        connection: connection,
                        id: id,
                        payload: LocalRegionProtocol.encodeHttpResponse(
                            status: 431,
                            reason: "Request Header Fields Too Large",
                            contentType: "text/plain; charset=utf-8",
                            body: Data("Request header too large".utf8)
                        )
                    )

                case .tooLargeBody:
                    self.sendHttpAndClose(
                        connection: connection,
                        id: id,
                        payload: LocalRegionProtocol.encodeHttpResponse(
                            status: 413,
                            reason: "Payload Too Large",
                            contentType: "text/plain; charset=utf-8",
                            body: Data("Request body too large".utf8)
                        )
                    )

                case .malformed:
                    self.sendHttpAndClose(
                        connection: connection,
                        id: id,
                        payload: LocalRegionProtocol.encodeHttpResponse(
                            status: 400,
                            reason: "Bad Request",
                            contentType: "text/plain; charset=utf-8",
                            body: Data("Malformed HTTP request".utf8)
                        )
                    )

                case .complete(let request):
                    guard let core = self.stateLock.withLock({ self.engineCore }) else {
                        self.closeConnection(connection, id: id)
                        return
                    }
                    let action = core.handleHttpRequest(request)
                    let payload = action.encodedResponse
                    if action.delayMilliseconds > 0 {
                        let pollID = UUID()
                        let workItem = DispatchWorkItem { [weak self] in
                            guard let self else {
                                connection.cancel()
                                return
                            }
                            let stillActive = self.stateLock.withLock { () -> Bool in
                                self.pendingPollWorkItems.removeValue(forKey: pollID)
                                return self.isRunning
                            }
                            if stillActive {
                                self.sendHttpAndClose(connection: connection, id: id, payload: payload)
                            } else {
                                self.closeConnection(connection, id: id)
                            }
                        }
                        self.stateLock.withLock {
                            self.pendingPollWorkItems[pollID] = workItem
                        }
                        self.queue.asyncAfter(
                            deadline: .now() + .milliseconds(action.delayMilliseconds),
                            execute: workItem
                        )
                    } else {
                        self.sendHttpAndClose(connection: connection, id: id, payload: payload)
                    }
                }
            }
        }

        private func sendHttpAndClose(connection: NWConnection, id: ObjectIdentifier, payload: Data) {
            connection.send(content: payload, completion: .contentProcessed { [weak self] _ in
                self?.closeConnection(connection, id: id)
            })
        }

        // MARK: - UDP Connection Handling

        private func acceptUdpConnection(_ connection: NWConnection) {
            let id = ObjectIdentifier(connection)
            let peerID = "\(connection.endpoint)"
            let allowed = stateLock.withLock { () -> Bool in
                guard isRunning else { return false }
                activeConnections[id] = connection
                udpPeersByID[peerID] = connection
                return true
            }
            guard allowed else {
                connection.cancel()
                return
            }

            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled:
                    self?.removeUdpConnection(id, peerID: peerID)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            receiveUdpDatagram(connection: connection, id: id, peerID: peerID)
        }

        private func receiveUdpDatagram(
            connection: NWConnection,
            id: ObjectIdentifier,
            peerID: String
        ) {
            connection.receiveMessage { [weak self] data, _, _, error in
                guard let self else {
                    connection.cancel()
                    return
                }
                if error != nil {
                    self.removeUdpConnection(id, peerID: peerID)
                    connection.cancel()
                    return
                }
                if let data, !data.isEmpty,
                   let core = self.stateLock.withLock({ self.engineCore }) {
                    let responses = core.handleUdpDatagram(data, from: peerID)
                    for item in responses {
                        let target = self.stateLock.withLock { self.udpPeersByID[item.peerID] }
                        target?.send(content: item.datagram, completion: .idempotent)
                    }
                }
                let stillRunning = self.stateLock.withLock { self.isRunning }
                if stillRunning {
                    self.receiveUdpDatagram(connection: connection, id: id, peerID: peerID)
                }
            }
        }

        private func removeConnection(_ id: ObjectIdentifier) {
            stateLock.withLock {
                _ = activeConnections.removeValue(forKey: id)
            }
        }

        private func removeUdpConnection(_ id: ObjectIdentifier, peerID: String) {
            stateLock.withLock {
                _ = activeConnections.removeValue(forKey: id)
                if let existing = udpPeersByID[peerID], ObjectIdentifier(existing) == id {
                    udpPeersByID.removeValue(forKey: peerID)
                }
            }
        }

        private func closeConnection(_ connection: NWConnection, id: ObjectIdentifier) {
            removeConnection(id)
            connection.cancel()
        }

        // MARK: - Private LAN IPv4 Discovery

        /// Detects an active private IPv4 LAN interface address (`10/8`,
        /// `172.16/12`, `192.168/16`), preferring Wi-Fi/Ethernet (`en*`).
        static func detectPrivateLanIPv4() -> String? {
            #if canImport(Darwin)
                var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
                guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
                    return nil
                }
                defer { freeifaddrs(ifaddrPointer) }

                var preferred: [String] = []
                var fallback: [String] = []

                var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
                while let ptr = cursor {
                    let interface = ptr.pointee
                    cursor = interface.ifa_next

                    let flags = Int32(interface.ifa_flags)
                    guard (flags & IFF_UP) != 0,
                          (flags & IFF_LOOPBACK) == 0,
                          let sockaddrPtr = interface.ifa_addr,
                          sockaddrPtr.pointee.sa_family == UInt8(AF_INET) else {
                        continue
                    }

                    var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let result = getnameinfo(
                        sockaddrPtr,
                        socklen_t(sockaddrPtr.pointee.sa_len),
                        &hostBuffer,
                        socklen_t(hostBuffer.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    guard result == 0 else { continue }
                    let address = String(cString: hostBuffer)
                    guard LocalRegion.isPrivateLanAddress(address) else { continue }

                    let name = interface.ifa_name.map { String(cString: $0) } ?? ""
                    if name.hasPrefix("en") {
                        preferred.append(address)
                    } else {
                        fallback.append(address)
                    }
                }
                return preferred.first ?? fallback.first
            #else
                return nil
            #endif
        }
    }
#endif

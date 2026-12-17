import Foundation
#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
#if canImport(Network)
    import Network
#endif

// MARK: - Server configuration & transport abstraction

struct LocalRegionServerConfig: Equatable {
    let bindHost: String
    let advertisedHost: String
    let httpPort: Int
    let udpPort: Int
    let shareable: Bool
    let inviteCode: String?
    let activeSecret: String
    let eventQueuePollMilliseconds: Int

    init(
        bindHost: String,
        advertisedHost: String,
        httpPort: Int = LocalRegion.defaultHTTPPort,
        udpPort: Int = LocalRegion.defaultUDPPort,
        shareable: Bool,
        inviteCode: String?,
        activeSecret: String,
        eventQueuePollMilliseconds: Int = LocalRegion.eventQueuePollMilliseconds
    ) {
        self.bindHost = bindHost
        self.advertisedHost = advertisedHost
        self.httpPort = httpPort
        self.udpPort = udpPort
        self.shareable = shareable
        self.inviteCode = inviteCode
        self.activeSecret = activeSecret
        self.eventQueuePollMilliseconds = eventQueuePollMilliseconds
    }
}

struct LocalRegionServerBinding: Equatable {
    let advertisedHost: String
    let httpPort: Int
    let udpPort: Int
}

enum LocalRegionServerError: Error, LocalizedError, Equatable {
    case unsupportedPlatform
    case noPrivateLanAddress
    case untrustedAdvertisedHost(String)
    case bindFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedPlatform:
            return "On-device local region hosting is not supported on this platform."
        case .noPrivateLanAddress:
            return "No private Wi-Fi or LAN IPv4 address was found on this device."
        case .untrustedAdvertisedHost:
            return "Refused to advertise a non-private network address for local region hosting."
        case .bindFailed(let reason):
            return reason
        }
    }
}

protocol LocalRegionServerTransport: AnyObject {
    func start(config: LocalRegionServerConfig) async throws -> LocalRegionServerBinding
    func stop()
}

// MARK: - Private LAN IPv4 detection

enum LocalRegionLANAddressDetector {
    /// Returns the preferred private IPv4 address on an active, non-loopback interface
    /// (matching `LocalRegion.isPrivateLanAddress`), preferring Wi-Fi/Ethernet (`en*`).
    static func detectPrivateLanIPv4() -> String? {
        #if canImport(Darwin) || canImport(Glibc)
            var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
            guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
                return nil
            }
            defer { freeifaddrs(ifaddrPointer) }

            var candidates: [(name: String, address: String)] = []
            var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
            while let current = cursor {
                let flags = Int32(current.pointee.ifa_flags)
                let isUp = (flags & IFF_UP) != 0
                let isLoopback = (flags & IFF_LOOPBACK) != 0
                if isUp, !isLoopback, let sa = current.pointee.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET) {
                    var sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    if inet_ntop(AF_INET, &sin.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                        let address = String(cString: buffer)
                        if LocalRegion.isPrivateLanAddress(address),
                           LocalSimulatorAutoStartPolicy.isTrustedLocalLoginURL(LocalRegion.loginURL(host: address)) {
                            let name = String(cString: current.pointee.ifa_name)
                            candidates.append((name: name, address: address))
                        }
                    }
                }
                cursor = current.pointee.ifa_next
            }

            if let wifi = candidates.first(where: { $0.name == "en0" }) {
                return wifi.address
            }
            if let ethernet = candidates.first(where: { $0.name.hasPrefix("en") }) {
                return ethernet.address
            }
            return candidates.first?.address
        #else
            return nil
        #endif
    }
}

// MARK: - Network.framework HTTP + UDP server engine

#if canImport(Network)
    final class LocalRegionNetworkServer: LocalRegionServerTransport {
        private let queue = DispatchQueue(label: "app.linkpoint.local-region-server")
        private var httpListener: NWListener?
        private var udpListener: NWListener?
        private var engineState: LocalRegionEngineState?
        private var activeHTTPConnections: [ObjectIdentifier: NWConnection] = [:]
        private var udpPeers: [String: NWConnection] = [:]
        private var pendingEventQueueWorkItems: [UUID: DispatchWorkItem] = [:]
        private var isRunning = false

        func start(config: LocalRegionServerConfig) async throws -> LocalRegionServerBinding {
            guard LocalSimulatorAutoStartPolicy.isTrustedLocalLoginURL(
                LocalRegion.loginURL(host: config.advertisedHost, httpPort: max(config.httpPort, 1))
            ) else {
                throw LocalRegionServerError.untrustedAdvertisedHost(config.advertisedHost)
            }

            stop()

            let bindLoopback = (config.bindHost == "127.0.0.1")

            let (httpListener, boundHTTPPort) = try await startListener(
                parameters: NWParameters.tcp,
                port: config.httpPort,
                bindLoopback: bindLoopback,
                label: "HTTP",
                connectionHandler: { [weak self] connection in
                    self?.acceptHTTPConnection(connection)
                }
            )

            let udpListener: NWListener
            let boundUDPPort: Int
            do {
                (udpListener, boundUDPPort) = try await startListener(
                    parameters: NWParameters.udp,
                    port: config.udpPort,
                    bindLoopback: bindLoopback,
                    label: "UDP",
                    connectionHandler: { [weak self] connection in
                        self?.acceptUDPConnection(connection)
                    }
                )
            } catch {
                httpListener.cancel()
                throw error
            }

            let state = LocalRegionEngineState(
                advertisedHost: config.advertisedHost,
                httpPort: boundHTTPPort,
                udpPort: boundUDPPort,
                shareable: config.shareable,
                inviteCode: config.inviteCode,
                activeSecret: config.activeSecret,
                eventQueuePollMilliseconds: config.eventQueuePollMilliseconds
            )

            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                queue.async { [weak self] in
                    guard let self else {
                        continuation.resume()
                        return
                    }
                    self.httpListener = httpListener
                    self.udpListener = udpListener
                    self.engineState = state
                    self.isRunning = true
                    continuation.resume()
                }
            }

            return LocalRegionServerBinding(
                advertisedHost: config.advertisedHost,
                httpPort: boundHTTPPort,
                udpPort: boundUDPPort
            )
        }

        func stop() {
            queue.sync {
                isRunning = false
                for (_, workItem) in pendingEventQueueWorkItems {
                    workItem.cancel()
                }
                pendingEventQueueWorkItems.removeAll()

                for (_, connection) in activeHTTPConnections {
                    connection.cancel()
                }
                activeHTTPConnections.removeAll()

                for (_, connection) in udpPeers {
                    connection.cancel()
                }
                udpPeers.removeAll()

                httpListener?.stateUpdateHandler = nil
                httpListener?.newConnectionHandler = nil
                httpListener?.cancel()
                httpListener = nil

                udpListener?.stateUpdateHandler = nil
                udpListener?.newConnectionHandler = nil
                udpListener?.cancel()
                udpListener = nil

                engineState = nil
            }
        }

        deinit {
            stop()
        }

        // MARK: - Listener bootstrap

        private func startListener(
            parameters: NWParameters,
            port: Int,
            bindLoopback: Bool,
            label: String,
            connectionHandler: @escaping (NWConnection) -> Void
        ) async throws -> (NWListener, Int) {
            parameters.allowLocalEndpointReuse = true

            let listener: NWListener
            do {
                if bindLoopback {
                    let nwPort: NWEndpoint.Port
                    if port == 0 {
                        nwPort = .any
                    } else if port > 0, port <= Int(UInt16.max), let resolved = NWEndpoint.Port(rawValue: UInt16(port)) {
                        nwPort = resolved
                    } else {
                        throw LocalRegionServerError.bindFailed("Invalid \(label) port \(port).")
                    }
                    parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
                    listener = try NWListener(using: parameters)
                } else {
                    if port == 0 {
                        listener = try NWListener(using: parameters)
                    } else if port > 0, port <= Int(UInt16.max), let resolved = NWEndpoint.Port(rawValue: UInt16(port)) {
                        listener = try NWListener(using: parameters, on: resolved)
                    } else {
                        throw LocalRegionServerError.bindFailed("Invalid \(label) port \(port).")
                    }
                }
            } catch let serverError as LocalRegionServerError {
                throw serverError
            } catch {
                throw LocalRegionServerError.bindFailed("Could not bind \(label) listener on port \(port): \(error.localizedDescription)")
            }

            listener.newConnectionHandler = connectionHandler

            return try await withCheckedThrowingContinuation { continuation in
                var resumed = false
                listener.stateUpdateHandler = { state in
                    guard !resumed else { return }
                    switch state {
                    case .ready:
                        resumed = true
                        let actualPort = Int(listener.port?.rawValue ?? UInt16(max(port, 0)))
                        continuation.resume(returning: (listener, actualPort))
                    case .failed(let error):
                        resumed = true
                        listener.cancel()
                        continuation.resume(throwing: LocalRegionServerError.bindFailed(
                            "Could not start \(label) listener on port \(port): \(error.localizedDescription)"
                        ))
                    case .cancelled:
                        resumed = true
                        continuation.resume(throwing: LocalRegionServerError.bindFailed(
                            "\(label) listener was cancelled before becoming ready."
                        ))
                    default:
                        break
                    }
                }
                listener.start(queue: queue)
            }
        }

        // MARK: - HTTP connection handling

        private func acceptHTTPConnection(_ connection: NWConnection) {
            guard isRunning else {
                connection.cancel()
                return
            }
            let key = ObjectIdentifier(connection)
            activeHTTPConnections[key] = connection
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled:
                    self?.activeHTTPConnections.removeValue(forKey: key)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            receiveHTTPChunk(on: connection, key: key, buffer: Data())
        }

        private func receiveHTTPChunk(on connection: NWConnection, key: ObjectIdentifier, buffer: Data) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] content, _, isComplete, error in
                guard let self else {
                    connection.cancel()
                    return
                }
                if error != nil {
                    self.closeHTTPConnection(connection, key: key)
                    return
                }
                var updatedBuffer = buffer
                if let content, !content.isEmpty {
                    updatedBuffer.append(content)
                }

                do {
                    switch try LocalRegionHTTPRequest.parse(from: updatedBuffer) {
                    case .incomplete:
                        if isComplete {
                            self.sendHTTPResponse(
                                LocalRegionHTTPResponse(statusCode: 400, reasonPhrase: "Bad Request"),
                                on: connection,
                                key: key
                            )
                        } else {
                            self.receiveHTTPChunk(on: connection, key: key, buffer: updatedBuffer)
                        }
                    case .complete(let request):
                        self.dispatchHTTPRequest(request, on: connection, key: key)
                    }
                } catch LocalRegionHTTPParseError.headerTooLarge {
                    self.sendHTTPResponse(
                        LocalRegionHTTPResponse(statusCode: 431, reasonPhrase: "Request Header Fields Too Large"),
                        on: connection,
                        key: key
                    )
                } catch LocalRegionHTTPParseError.bodyTooLarge {
                    self.sendHTTPResponse(
                        LocalRegionHTTPResponse(statusCode: 413, reasonPhrase: "Payload Too Large"),
                        on: connection,
                        key: key
                    )
                } catch {
                    self.sendHTTPResponse(
                        LocalRegionHTTPResponse(statusCode: 400, reasonPhrase: "Bad Request"),
                        on: connection,
                        key: key
                    )
                }
            }
        }

        private func dispatchHTTPRequest(
            _ request: LocalRegionHTTPRequest,
            on connection: NWConnection,
            key: ObjectIdentifier
        ) {
            guard isRunning, let state = engineState else {
                closeHTTPConnection(connection, key: key)
                return
            }

            switch state.handleHTTP(request) {
            case .respond(let response):
                sendHTTPResponse(response, on: connection, key: key)

            case .longPollEventQueue(let delayMilliseconds, let response):
                let workID = UUID()
                let workItem = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.pendingEventQueueWorkItems.removeValue(forKey: workID)
                    guard self.isRunning, self.activeHTTPConnections[key] != nil else { return }
                    self.sendHTTPResponse(response, on: connection, key: key)
                }
                pendingEventQueueWorkItems[workID] = workItem
                queue.asyncAfter(
                    deadline: .now() + .milliseconds(max(delayMilliseconds, 0)),
                    execute: workItem
                )
            }
        }

        private func sendHTTPResponse(
            _ response: LocalRegionHTTPResponse,
            on connection: NWConnection,
            key: ObjectIdentifier
        ) {
            let payload = response.serialize()
            connection.send(content: payload, completion: .contentProcessed { [weak self] _ in
                self?.closeHTTPConnection(connection, key: key)
            })
        }

        private func closeHTTPConnection(_ connection: NWConnection, key: ObjectIdentifier) {
            activeHTTPConnections.removeValue(forKey: key)
            connection.cancel()
        }

        // MARK: - UDP connection handling

        private func acceptUDPConnection(_ connection: NWConnection) {
            guard isRunning else {
                connection.cancel()
                return
            }
            let peerID = "\(ObjectIdentifier(connection))"
            udpPeers[peerID] = connection
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .failed, .cancelled:
                    self?.udpPeers.removeValue(forKey: peerID)
                    self?.engineState?.removePeer(peerID)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            receiveUDPMessage(on: connection, peerID: peerID)
        }

        private func receiveUDPMessage(on connection: NWConnection, peerID: String) {
            connection.receiveMessage { [weak self] content, _, _, error in
                guard let self, self.isRunning else {
                    connection.cancel()
                    return
                }
                if error != nil {
                    self.udpPeers.removeValue(forKey: peerID)
                    self.engineState?.removePeer(peerID)
                    connection.cancel()
                    return
                }
                if let content, !content.isEmpty, let state = self.engineState {
                    let actions = state.handleUDPDatagram(content, from: peerID)
                    for action in actions {
                        self.executeUDPAction(action, sender: connection)
                    }
                }
                self.receiveUDPMessage(on: connection, peerID: peerID)
            }
        }

        private func executeUDPAction(_ action: LocalRegionUDPAction, sender: NWConnection) {
            switch action.recipient {
            case .sender:
                sender.send(content: action.datagram, completion: .contentProcessed { _ in })
            case .peer(let targetID):
                udpPeers[targetID]?.send(content: action.datagram, completion: .contentProcessed { _ in })
            case .allPeers:
                for (_, peerConnection) in udpPeers {
                    peerConnection.send(content: action.datagram, completion: .contentProcessed { _ in })
                }
            }
        }
    }
#endif

// Behavioral XCTest suite for PinnedDnsResolver, PinnedHttpTransport,
// CachingHttp, EndpointPolicySessionHolder, and NotecardFetchSession pinning.

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(Network)
    import Network
#endif
#if canImport(Security)
    import Security
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class FakePinnedByteStream: PinnedByteStream, @unchecked Sendable {
    private let lock = NSLock()
    private var incomingChunks: [Data]
    private var sentData = Data()
    private var closed = false
    private let sendError: Error?

    init(responseChunks: [Data], sendError: Error? = nil) {
        self.incomingChunks = responseChunks
        self.sendError = sendError
    }

    var recordedRequest: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: sentData, as: UTF8.self)
    }

    var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return closed
    }

    func send(_ data: Data) async throws {
        if let sendError {
            throw sendError
        }
        lock.lock()
        sentData.append(data)
        lock.unlock()
    }

    func receive(maxLength: Int) async throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard !incomingChunks.isEmpty else { return nil }
        let chunk = incomingChunks.removeFirst()
        if chunk.count <= maxLength {
            return chunk
        }
        let head = Data(chunk.prefix(maxLength))
        let tail = Data(chunk.dropFirst(maxLength))
        incomingChunks.insert(tail, at: 0)
        return head
    }

    func close() {
        lock.lock()
        closed = true
        lock.unlock()
    }
}

private final class AtomicRecorder<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []

    func append(_ value: T) {
        lock.lock()
        items.append(value)
        lock.unlock()
    }

    var snapshot: [T] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

final class PinnedHttpTransportTests: XCTestCase {
    private func addr(_ bytes: [UInt8]) -> PinnedAddress {
        PinnedAddress(bytes: bytes)!
    }

    private func ipv6Loopback() -> PinnedAddress {
        addr([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1])
    }

    // MARK: - PinnedDnsResolver

    func testPinnedDnsResolverResolvesLoopbackLiteralsAndRejectsEmptyHost() throws {
        let ipv4 = try PinnedDnsResolver.resolve("127.0.0.1")
        XCTAssertEqual(ipv4, [addr([127, 0, 0, 1])])
        XCTAssertEqual(ipv4.first?.ipLiteral, "127.0.0.1")

        let ipv6 = try PinnedDnsResolver.resolve("[::1]")
        XCTAssertEqual(ipv6, [ipv6Loopback()])
        XCTAssertEqual(ipv6.first?.ipLiteral, "::1")

        XCTAssertThrowsError(try PinnedDnsResolver.resolve("")) { error in
            XCTAssertEqual(error as? DnsPinError, .unknownHost(""))
        }
        XCTAssertThrowsError(try PinnedDnsResolver.resolve("   ")) { error in
            XCTAssertEqual(error as? DnsPinError, .unknownHost("   "))
        }
    }

    // MARK: - Resolved-IP SSRF Blocking

    func testDisallowedResolvedIpsBlockedBeforeSocketConnects() async throws {
        let disallowedAnswers: [(String, [PinnedAddress])] = [
            ("loopback.example", [addr([127, 0, 0, 1])]),
            ("lan.example", [addr([192, 168, 1, 1])]),
            ("metadata.example", [addr([169, 254, 169, 254])]),
            ("ipv6-loopback.example", [ipv6Loopback()]),
            ("mixed.example", [addr([8, 8, 8, 8]), addr([192, 168, 1, 1])]),
        ]

        for (host, answer) in disallowedAnswers {
            let connectAttempts = AtomicRecorder<PinnedAddress>()
            let transport = PinnedHttpTransport(
                endpointPolicy: .publicOnly,
                resolver: { _ in answer },
                connectionOpener: { address, _, _ in
                    connectAttempts.append(address)
                    return FakePinnedByteStream(responseChunks: [Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok".utf8)])
                }
            )

            let url = try XCTUnwrap(URL(string: "https://\(host)/cap"))
            do {
                _ = try await transport.execute(url: url)
                XCTFail("Expected EndpointBlockedError for \(host)")
            } catch is EndpointBlockedError {
                XCTAssertTrue(
                    connectAttempts.snapshot.isEmpty,
                    "Socket must never connect for blocked host \(host)"
                )
            }
        }
    }

    // MARK: - DNS Rebinding (Single Lookup Per Hop)

    func testDnsRebindingResolvesOnceAndConnectsOnlyToValidatedLookupOneIp() async throws {
        let lookupCount = AtomicRecorder<String>()
        let connectedAddresses = AtomicRecorder<PinnedAddress>()
        let publicIp = addr([192, 0, 2, 1])
        let loopbackIp = addr([127, 0, 0, 1])

        let transport = PinnedHttpTransport(
            endpointPolicy: .publicOnly,
            resolver: { host in
                lookupCount.append(host)
                return lookupCount.snapshot.count == 1 ? [publicIp] : [loopbackIp]
            },
            connectionOpener: { address, plan, _ in
                connectedAddresses.append(address)
                XCTAssertEqual(plan.tlsServerName, "rebind.example")
                XCTAssertEqual(plan.verificationHost, "rebind.example")
                return FakePinnedByteStream(
                    responseChunks: [Data("HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\npong".utf8)]
                )
            }
        )

        let url = try XCTUnwrap(URL(string: "https://rebind.example/probe"))
        let (data, response) = try await transport.execute(url: url)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "pong")
        XCTAssertEqual(lookupCount.snapshot.count, 1)
        XCTAssertEqual(connectedAddresses.snapshot, [publicIp])
    }

    // MARK: - Connect Fallback & TLS Error Propagation

    func testConnectFallsBackAcrossValidatedIpsOnlyOnConnectFailure() async throws {
        let first = addr([192, 0, 2, 10])
        let second = addr([192, 0, 2, 20])
        let attempts = AtomicRecorder<PinnedAddress>()
        let lookupCount = AtomicRecorder<String>()

        let transport = PinnedHttpTransport(
            endpointPolicy: .publicOnly,
            resolver: { host in
                lookupCount.append(host)
                return [first, second]
            },
            connectionOpener: { address, _, _ in
                attempts.append(address)
                if address == first {
                    throw PinnedConnectFailure.connectFailed(URLError(.cannotConnectToHost))
                }
                return FakePinnedByteStream(
                    responseChunks: [Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok".utf8)]
                )
            }
        )

        let url = try XCTUnwrap(URL(string: "https://multi.example/health"))
        let (data, response) = try await transport.execute(url: url)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "ok")
        XCTAssertEqual(lookupCount.snapshot.count, 1)
        XCTAssertEqual(attempts.snapshot, [first, second])
    }

    func testTlsFailureDoesNotFallBackToSecondAddress() async throws {
        let first = addr([192, 0, 2, 10])
        let second = addr([192, 0, 2, 20])
        let attempts = AtomicRecorder<PinnedAddress>()

        let transport = PinnedHttpTransport(
            endpointPolicy: .publicOnly,
            resolver: { _ in [first, second] },
            connectionOpener: { address, _, _ in
                attempts.append(address)
                throw PinnedConnectFailure.tlsFailed(URLError(.secureConnectionFailed))
            }
        )

        let url = try XCTUnwrap(URL(string: "https://badcert.example/"))
        do {
            _ = try await transport.execute(url: url)
            XCTFail("Expected TLS failure to propagate")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .secureConnectionFailed)
        }
        XCTAssertEqual(attempts.snapshot, [first])
    }

    // MARK: - Redirects

    func testRedirectToPrivateResolvedHostBlockedBeforeConnect() async throws {
        let connectedHosts = AtomicRecorder<String>()
        let transport = PinnedHttpTransport(
            endpointPolicy: .publicOnly,
            resolver: { host in
                if host == "public.example" {
                    return [self.addr([192, 0, 2, 1])]
                }
                return [self.addr([192, 168, 1, 50])]
            },
            connectionOpener: { _, plan, _ in
                connectedHosts.append(plan.peerHost)
                return FakePinnedByteStream(
                    responseChunks: [
                        Data("HTTP/1.1 302 Found\r\nLocation: https://internal.example/secret\r\nContent-Length: 0\r\n\r\n".utf8),
                    ]
                )
            }
        )

        let url = try XCTUnwrap(URL(string: "https://public.example/start"))
        do {
            _ = try await transport.execute(url: url)
            XCTFail("Expected redirect to private-IP host to be blocked")
        } catch is EndpointBlockedError {
            XCTAssertEqual(connectedHosts.snapshot, ["public.example"])
        }
    }

    func testCrossHostRedirectStripsAuthorizationAndCookieHeaders() async throws {
        let capturedRequests = AtomicRecorder<String>()
        let transport = PinnedHttpTransport(
            endpointPolicy: .publicOnly,
            resolver: { host in
                host == "hop1.example" ? [self.addr([192, 0, 2, 1])] : [self.addr([192, 0, 2, 2])]
            },
            connectionOpener: { _, plan, _ in
                if plan.peerHost == "hop1.example" {
                    let stream = FakePinnedByteStream(
                        responseChunks: [
                            Data("HTTP/1.1 302 Found\r\nLocation: https://hop2.example/final\r\n\r\n".utf8),
                        ]
                    )
                    let req = PinnedHttpWire.serializeRequest(plan: plan, body: nil)
                    capturedRequests.append(String(decoding: req, as: UTF8.self))
                    return stream
                }
                let req = PinnedHttpWire.serializeRequest(plan: plan, body: nil)
                capturedRequests.append(String(decoding: req, as: UTF8.self))
                return FakePinnedByteStream(
                    responseChunks: [Data("HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\ndone".utf8)]
                )
            }
        )

        let url = try XCTUnwrap(URL(string: "https://hop1.example/start"))
        let (data, response) = try await transport.execute(
            url: url,
            headers: [
                ("Authorization", "Bearer top-secret"),
                ("Cookie", "sid=123"),
                ("X-Trace", "keep-me"),
            ]
        )
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(response.url?.absoluteString, "https://hop2.example/final")
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "done")
        XCTAssertEqual(capturedRequests.snapshot.count, 2)
        XCTAssertTrue(capturedRequests.snapshot[0].contains("Authorization: Bearer top-secret"))
        XCTAssertTrue(capturedRequests.snapshot[0].contains("Cookie: sid=123"))
        XCTAssertFalse(capturedRequests.snapshot[1].contains("Authorization:"))
        XCTAssertFalse(capturedRequests.snapshot[1].contains("Cookie:"))
        XCTAssertTrue(capturedRequests.snapshot[1].contains("X-Trace: keep-me"))
    }

    // MARK: - Response Framing & Byte Caps

    func testInformationalSkippingChunkedDecodingAndByteCaps() async throws {
        // 1xx informational skipped + chunked body decoded.
        let chunkedTransport = PinnedHttpTransport(
            endpointPolicy: .publicOnly,
            resolver: { _ in [self.addr([192, 0, 2, 1])] },
            connectionOpener: { _, _, _ in
                FakePinnedByteStream(
                    responseChunks: [
                        Data("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n6;ext=1\r\n world\r\n0\r\n\r\n".utf8),
                    ]
                )
            }
        )
        let url = try XCTUnwrap(URL(string: "https://caps.example/chunked"))
        let (chunkedData, chunkedResp) = try await chunkedTransport.execute(url: url, maxResponseBytes: 11)
        XCTAssertEqual(chunkedResp.statusCode, 200)
        XCTAssertEqual(String(decoding: chunkedData, as: UTF8.self), "hello world")

        // Chunked body exceeding cap throws HttpResponseTooLarge(.chunked).
        do {
            _ = try await chunkedTransport.execute(url: url, maxResponseBytes: 10)
            XCTFail("Expected HttpResponseTooLarge for chunked overflow")
        } catch let error as HttpResponseTooLarge {
            XCTAssertEqual(error, HttpResponseTooLarge(kind: .chunked, maxBytes: 10))
        }

        // Declared Content-Length exceeding cap throws HttpResponseTooLarge(.declaredLength).
        let fixedTransport = PinnedHttpTransport(
            endpointPolicy: .publicOnly,
            resolver: { _ in [self.addr([192, 0, 2, 1])] },
            connectionOpener: { _, _, _ in
                FakePinnedByteStream(
                    responseChunks: [Data("HTTP/1.1 200 OK\r\nContent-Length: 500\r\n\r\n".utf8)]
                )
            }
        )
        do {
            _ = try await fixedTransport.execute(url: url, maxResponseBytes: 100)
            XCTFail("Expected HttpResponseTooLarge for declared length overflow")
        } catch let error as HttpResponseTooLarge {
            XCTAssertEqual(
                error,
                HttpResponseTooLarge(kind: .declaredLength, maxBytes: 100, declaredLength: 500)
            )
        }
    }

    // MARK: - High-Level Client Wiring

    func testCachingHttpAndSessionHolderRouteThroughPinnedTransport() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-pinned-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let diskCache = DiskByteCache(directory: tempDir, maxBytes: 1024 * 1024)

        let connectAttempts = AtomicRecorder<PinnedAddress>()
        let transport = PinnedHttpTransport(
            endpointPolicy: .publicOnly,
            resolver: { _ in [self.addr([127, 0, 0, 1])] },
            connectionOpener: { address, _, _ in
                connectAttempts.append(address)
                return FakePinnedByteStream(
                    responseChunks: [Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok".utf8)]
                )
            }
        )

        let cachingHttp = CachingHttp(
            diskCache: diskCache,
            endpointPolicy: .publicOnly,
            pinnedTransport: transport
        )
        let evilUrl = try XCTUnwrap(URL(string: "https://rebind-cache.example/asset"))
        do {
            _ = try await cachingHttp.get(url: evilUrl)
            XCTFail("Expected CachingHttp to block hostname resolving to 127.0.0.1")
        } catch is EndpointBlockedError {
            XCTAssertTrue(connectAttempts.snapshot.isEmpty)
        }

        // EndpointPolicySessionHolder enforces resolved-IP blocking under .publicOnly
        // and permits local after updatePolicy(.allowLocal).
        let holder = EndpointPolicySessionHolder(
            policy: .publicOnly,
            transportFactory: { activePolicy, timeout in
                PinnedHttpTransport(
                    endpointPolicy: activePolicy,
                    defaultTimeoutInterval: timeout,
                    resolver: { _ in [self.addr([127, 0, 0, 1])] },
                    connectionOpener: { address, _, _ in
                        connectAttempts.append(address)
                        return FakePinnedByteStream(
                            responseChunks: [Data("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nlocal".utf8)]
                        )
                    }
                )
            }
        )

        do {
            _ = try await holder.boundedData(from: evilUrl)
            XCTFail("Expected EndpointPolicySessionHolder to block 127.0.0.1 under .publicOnly")
        } catch is EndpointBlockedError {
            XCTAssertTrue(connectAttempts.snapshot.isEmpty)
        }

        holder.updatePolicy(.allowLocal)
        let (localData, localResponse) = try await holder.boundedData(
            from: try XCTUnwrap(URL(string: "http://local-dev.example:9000/tile"))
        )
        XCTAssertEqual((localResponse as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(String(decoding: localData, as: UTF8.self), "local")
        XCTAssertEqual(connectAttempts.snapshot, [addr([127, 0, 0, 1])])

        // NotecardFetchSession.boundedData blocks hostnames resolving to private IPs.
        let notecardReq = NotecardFetchSession.makeRequest(url: evilUrl)
        do {
            _ = try await NotecardFetchSession.boundedData(
                for: notecardReq,
                policy: .publicOnly,
                resolver: { _ in [self.addr([192, 168, 1, 1])] }
            )
            XCTFail("Expected NotecardFetchSession.boundedData to block 192.168.1.1")
        } catch is EndpointBlockedError {
            // Expected.
        }
    }

    // MARK: - Live Network.framework Loopback & TLS Configuration Tests

    #if canImport(Network)
        func testLiveNWConnectionPinnedLoopbackRoundTripAndPublicOnlyBlock() async throws {
            let queue = DispatchQueue(label: "PinnedHttpTransportTests.listener")
            let listener = try NWListener(using: .tcp, on: .any)
            let serverHits = AtomicRecorder<String>()

            listener.newConnectionHandler = { connection in
                connection.start(queue: queue)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                    let requestText = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
                    serverHits.append(requestText)
                    let body = "pinned-ok"
                    let reply = "HTTP/1.1 200 OK\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                    connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
            }

            let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
                final class OncePort: @unchecked Sendable {
                    private let lock = NSLock()
                    private var cont: CheckedContinuation<UInt16, Error>?
                    init(_ cont: CheckedContinuation<UInt16, Error>) { self.cont = cont }
                    func resume(_ result: Result<UInt16, Error>) {
                        lock.lock()
                        let c = cont
                        cont = nil
                        lock.unlock()
                        c?.resume(with: result)
                    }
                }
                let once = OncePort(continuation)
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        if let boundPort = listener.port?.rawValue {
                            once.resume(.success(boundPort))
                        }
                    case .failed(let error):
                        once.resume(.failure(error))
                    default:
                        break
                    }
                }
                listener.start(queue: queue)
            }
            defer { listener.cancel() }

            // 1. Under .publicOnly, hostname resolving to 127.0.0.1 is blocked before connecting.
            let publicTransport = PinnedHttpTransport(
                endpointPolicy: .publicOnly,
                resolver: { _ in [self.addr([127, 0, 0, 1])] }
            )
            let url = try XCTUnwrap(URL(string: "http://rebind-live.example:\(port)/hello"))
            do {
                _ = try await publicTransport.execute(url: url)
                XCTFail("Expected .publicOnly to block live loopback connection")
            } catch is EndpointBlockedError {
                XCTAssertTrue(serverHits.snapshot.isEmpty)
            }

            // 2. Under .allowLocal, pinned NWConnection connects directly to 127.0.0.1
            // while sending the original Host header.
            let localTransport = PinnedHttpTransport(
                endpointPolicy: .allowLocal,
                resolver: { _ in [self.addr([127, 0, 0, 1])] }
            )
            let (data, response) = try await localTransport.execute(url: url)
            XCTAssertEqual(response.statusCode, 200)
            XCTAssertEqual(String(decoding: data, as: UTF8.self), "pinned-ok")
            XCTAssertEqual(serverHits.snapshot.count, 1)
            XCTAssertTrue(serverHits.snapshot[0].contains("Host: rebind-live.example:\(port)"))
        }
    #endif

    #if canImport(Network) && canImport(Security)
        func testTlsOptionsHonorSniForHostnamesAndOmitSniForIpLiterals() throws {
            let policy = DnsRebindingPinPolicy(endpointPolicy: .publicOnly) { _ in
                [self.addr([8, 8, 8, 8])]
            }
            let queue = DispatchQueue(label: "PinnedHttpTransportTests.tls")

            let hostnamePlan = try policy.plan(url: "https://caps.example/path", method: "GET")
            XCTAssertEqual(hostnamePlan.tlsServerName, "caps.example")
            XCTAssertEqual(hostnamePlan.verificationHost, "caps.example")
            _ = NWConnectionPinnedStream.makeTLSOptions(plan: hostnamePlan, queue: queue)

            let ipLiteralPlan = try policy.plan(url: "https://8.8.8.8/path", method: "GET")
            XCTAssertNil(ipLiteralPlan.tlsServerName)
            XCTAssertEqual(ipLiteralPlan.verificationHost, "8.8.8.8")
            _ = NWConnectionPinnedStream.makeTLSOptions(plan: ipLiteralPlan, queue: queue)
        }
    #endif
}

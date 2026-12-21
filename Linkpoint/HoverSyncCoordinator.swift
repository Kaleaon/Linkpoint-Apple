// Linkpoint for iOS — Generation-gated ephemeral HTTP coordinator for
// Quick-Prefs hover height (`AgentPreferences` LLSD XML POST).
//
// Wires `HoverSyncGate` and `HoverHeightSyncPolicy` into an ephemeral
// `URLSession` (matching `NotecardFetchSession`) with a 220 ms drag
// debounce, immediate stepper/reset sync, and clean cancellation on
// disconnect, logout, and app backgrounding.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Minimal HTTP transport abstraction shared by capability sync
/// coordinators so unit tests can inject deterministic stubs while
/// production uses an ephemeral `URLSession` (no disk cache or cookies).
protocol CapabilityHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Production `CapabilityHTTPTransport` backed by a lifecycle-managed
/// `EndpointPolicySessionHolder` (ephemeral `URLSession` matching
/// `NotecardFetchSession.makeConfiguration()` with pre-request
/// `EndpointSecurityPolicy.validateUrl` and `EndpointPolicyRedirectDelegate`).
final class EphemeralCapabilityHTTPTransport: CapabilityHTTPTransport, @unchecked Sendable {
    private let sessionHolder: EndpointPolicySessionHolder
    let maxResponseBytes: Int

    init(
        policy: EndpointSecurityPolicy = .publicOnly,
        timeoutIntervalForRequest: TimeInterval? = nil,
        timeoutIntervalForResource: TimeInterval? = nil,
        maxResponseBytes: Int = HttpResponseCapPolicy.maxCapabilityResponseBytes
    ) {
        self.sessionHolder = EndpointPolicySessionHolder(
            policy: policy,
            timeoutIntervalForRequest: timeoutIntervalForRequest,
            timeoutIntervalForResource: timeoutIntervalForResource
        )
        self.maxResponseBytes = maxResponseBytes
    }

    var currentPolicy: EndpointSecurityPolicy {
        sessionHolder.currentPolicy
    }

    var session: URLSession {
        sessionHolder.currentSession
    }

    var configuration: URLSessionConfiguration {
        sessionHolder.currentConfiguration
    }

    var sessionDelegate: URLSessionDelegate? {
        sessionHolder.currentSession.delegate
    }

    func updatePolicy(_ policy: EndpointSecurityPolicy) {
        sessionHolder.updatePolicy(policy)
    }

    func resetAndInvalidate(policy: EndpointSecurityPolicy = .publicOnly) {
        sessionHolder.resetAndInvalidate(policy: policy)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await sessionHolder.boundedData(
            for: request,
            maxResponseBytes: maxResponseBytes
        )
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}

/// Typed outcome of a hover-height sync attempt for diagnostics and tests.
enum HoverSyncOutcome: Equatable {
    case idle
    case localOnly(HoverLocalOnlyReason)
    case rejected
    case succeeded(hoverMetres: Float, statusCode: Int)
    case failed(statusCode: Int?, reason: String)
    case cancelled
}

/// Main-actor coordinator that drives `HoverSyncGate`, coalesces touch
/// slider drags after a 220 ms pause, posts immediate stepper/reset
/// updates to `AgentPreferences`, and cancels in-flight work cleanly on
/// disconnect, backgrounding, or teardown.
@MainActor
final class HoverSyncCoordinator {
    static let defaultDebounceNanoseconds: UInt64 = 220_000_000

    private let transport: any CapabilityHTTPTransport
    private let ephemeralTransport: EphemeralCapabilityHTTPTransport?
    private let debounceNanoseconds: UInt64

    private(set) var gate = HoverSyncGate()
    private(set) var lastOutcome: HoverSyncOutcome = .idle
    private(set) var endpointSecurityPolicy: EndpointSecurityPolicy

    private var debounceTask: Task<Void, Never>?
    private var inFlightTask: Task<Void, Never>?

    init(
        transport: (any CapabilityHTTPTransport)? = nil,
        endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly,
        debounceNanoseconds: UInt64 = HoverSyncCoordinator.defaultDebounceNanoseconds
    ) {
        self.endpointSecurityPolicy = endpointSecurityPolicy
        if let transport {
            self.transport = transport
            self.ephemeralTransport = transport as? EphemeralCapabilityHTTPTransport
        } else {
            let ephemeral = EphemeralCapabilityHTTPTransport(policy: endpointSecurityPolicy)
            self.transport = ephemeral
            self.ephemeralTransport = ephemeral
        }
        self.debounceNanoseconds = debounceNanoseconds
    }

    /// Exposes the ephemeral `URLSessionConfiguration` for unit tests.
    var sessionConfiguration: URLSessionConfiguration? {
        ephemeralTransport?.configuration
    }

    /// Exposes the ephemeral `URLSessionDelegate` for unit tests.
    var sessionDelegate: URLSessionDelegate? {
        ephemeralTransport?.sessionDelegate
    }

    /// Updates the active grid `EndpointSecurityPolicy` and invalidates prior
    /// sessions if the policy changed.
    func updateEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        endpointSecurityPolicy = policy
        ephemeralTransport?.updatePolicy(policy)
    }

    /// Invalidates the current session and resets the transport policy on grid
    /// switch or logout so stale `.allowLocal` policies never persist.
    func resetEndpointSecurityPolicy(to policy: EndpointSecurityPolicy = .publicOnly) {
        endpointSecurityPolicy = policy
        ephemeralTransport?.resetAndInvalidate(policy: policy)
    }

    /// Records a hover height change, updates `gate.localHover`, and
    /// either POSTs immediately (`syncImmediately == true`) or schedules
    /// a 220 ms debounced POST (`syncImmediately == false`).
    ///
    /// Returns the clamped local hover value, or `nil` if input was non-finite.
    @discardableResult
    func setHover(
        _ metres: Float,
        syncImmediately: Bool,
        connected: Bool,
        capURL: String?,
        connectedProvider: @escaping @MainActor () -> Bool,
        capURLProvider: @escaping @MainActor () -> String?
    ) -> Float? {
        cancelTasks()

        let decision = gate.setHover(
            metres,
            syncImmediately: syncImmediately,
            connected: connected,
            capURL: capURL
        )

        switch decision {
        case .rejected:
            lastOutcome = .rejected
            return nil

        case .localOnly(let reason):
            lastOutcome = .localOnly(reason)
            if reason == .syncNotRequested {
                let targetHover = gate.localHover
                let scheduledGeneration = gate.generation
                scheduleDebouncedPost(
                    hoverMetres: targetHover,
                    expectedGeneration: scheduledGeneration,
                    connectedProvider: connectedProvider,
                    capURLProvider: capURLProvider
                )
            }
            return gate.localHover

        case .post(let urlString, let payload, let ticket):
            startPost(
                urlString: urlString,
                payload: payload,
                hoverMetres: gate.localHover,
                ticket: ticket
            )
            return gate.localHover
        }
    }

    /// Cancels any pending debounce or in-flight POST on disconnect or
    /// app backgrounding while preserving `gate.localHover` for reconnect.
    func disconnectOrBackground() {
        cancelTasks()
        gate.disconnect()
        lastOutcome = .cancelled
    }

    /// Cancels all tasks, clears `gate.localHover` to 0, and resets the
    /// transport policy back to `.publicOnly` on full logout.
    func teardown() {
        cancelTasks()
        gate.teardown()
        lastOutcome = .idle
        resetEndpointSecurityPolicy(to: .publicOnly)
    }

    // MARK: - Private

    private func cancelTasks() {
        debounceTask?.cancel()
        debounceTask = nil
        inFlightTask?.cancel()
        inFlightTask = nil
    }

    private func scheduleDebouncedPost(
        hoverMetres: Float,
        expectedGeneration: Int64,
        connectedProvider: @escaping @MainActor () -> Bool,
        capURLProvider: @escaping @MainActor () -> String?
    ) {
        let delay = debounceNanoseconds
        debounceTask = Task { @MainActor [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .nanoseconds(delay))
            }
            guard let self, !Task.isCancelled else { return }
            guard self.gate.generation == expectedGeneration else { return }

            let decision = self.gate.setHover(
                hoverMetres,
                syncImmediately: true,
                connected: connectedProvider(),
                capURL: capURLProvider()
            )
            switch decision {
            case .post(let urlString, let payload, let ticket):
                self.startPost(
                    urlString: urlString,
                    payload: payload,
                    hoverMetres: self.gate.localHover,
                    ticket: ticket
                )
            case .localOnly(let reason):
                self.lastOutcome = .localOnly(reason)
            case .rejected:
                self.lastOutcome = .rejected
            }
        }
    }

    private func startPost(
        urlString: String,
        payload: String,
        hoverMetres: Float,
        ticket: Int64
    ) {
        guard let url = URL(string: urlString),
              let body = payload.data(using: .utf8) else {
            _ = gate.complete(ticket: ticket)
            lastOutcome = .localOnly(.capUnavailable)
            return
        }

        var request = NotecardFetchSession.makeRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = TimeInterval(HoverHeightSyncPolicy.postTimeoutMs) / 1000.0
        request.setValue("application/llsd+xml", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let transport = self.transport
        inFlightTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            guard self.gate.maySend(ticket: ticket) else { return }

            do {
                let (_, response) = try await transport.send(request)
                guard !Task.isCancelled else { return }
                guard self.gate.complete(ticket: ticket) else { return }
                if (200 ... 299).contains(response.statusCode) {
                    self.lastOutcome = .succeeded(
                        hoverMetres: hoverMetres,
                        statusCode: response.statusCode
                    )
                } else {
                    self.lastOutcome = .failed(
                        statusCode: response.statusCode,
                        reason: "AgentPreferences HTTP \(response.statusCode)"
                    )
                }
            } catch is CancellationError {
                guard self.gate.maySend(ticket: ticket) else { return }
                _ = self.gate.complete(ticket: ticket)
                self.lastOutcome = .cancelled
            } catch {
                guard !Task.isCancelled else { return }
                guard self.gate.complete(ticket: ticket) else { return }
                self.lastOutcome = .failed(
                    statusCode: nil,
                    reason: error.localizedDescription
                )
            }
        }
    }
}

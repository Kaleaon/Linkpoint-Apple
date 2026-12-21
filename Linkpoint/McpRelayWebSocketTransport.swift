// McpRelayWebSocketTransport.swift — Outbound URLSessionWebSocketTask relay
// client following `McpRelayClientPolicy` and `McpRelayProtocol`.
//
// Runs only while the app is foregrounded (or during a bounded OS background
// assertion); never logs bearer tokens or embeds credentials in `helloFrame()`.
// Dispatches incoming JSON-RPC frames off the socket callback thread so
// interactive approval waits never stall 25-second keepalive pings.

import Foundation

// MARK: - Relay Transport Protocol

public protocol McpRelayTransporting: AnyObject {
    func start(
        rawRelayUrl: String,
        bearerToken: String,
        serverSeam: McpRelayProtocol.ServerSeam,
        onStateChanged: @escaping (McpRelayConnectionState) -> Void
    ) throws
    func close()
}

public enum McpRelayTransportError: LocalizedError, Equatable {
    case invalidUrl(String)

    public var errorDescription: String? {
        switch self {
        case .invalidUrl(let reason):
            return reason
        }
    }
}

// MARK: - Native URLSessionWebSocketTask Relay Client

public final class McpRelayWebSocketTransport: NSObject, McpRelayTransporting, URLSessionWebSocketDelegate {
    private let stateLock = NSLock()
    private let workerQueue = DispatchQueue(
        label: McpRelayClientPolicy.workerThreadName,
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let retryQueue = DispatchQueue(
        label: McpRelayClientPolicy.retryThreadName,
        qos: .utility
    )

    private var urlSession: URLSession?
    private var webSocketTask: URLSessionWebSocketTask?
    private var pingTimer: DispatchSourceTimer?
    private var reconnectWorkItem: DispatchWorkItem?

    private var closed = false
    private var validatedUrl = ""
    private var bearerToken = ""
    private var serverSeam: McpRelayProtocol.ServerSeam?
    private var onStateChanged: ((McpRelayConnectionState) -> Void)?
    private var reconnectAttempt = 0

    override public init() {
        super.init()
    }

    public func start(
        rawRelayUrl: String,
        bearerToken: String,
        serverSeam: McpRelayProtocol.ServerSeam,
        onStateChanged: @escaping (McpRelayConnectionState) -> Void
    ) throws {
        switch McpRelayClientPolicy.start(rawRelayUrl: rawRelayUrl) {
        case .invalid(let state, let throwReason):
            onStateChanged(state)
            throw McpRelayTransportError.invalidUrl(throwReason)
        case .dial(let normalizedUrl):
            withLock {
                self.closed = false
                self.validatedUrl = normalizedUrl
                self.bearerToken = bearerToken
                self.serverSeam = serverSeam
                self.onStateChanged = onStateChanged
                self.reconnectAttempt = 0
            }
            dial()
        }
    }

    public func close() {
        let (wasClosed, url, task, session, timer, workItem, callback) = withLock {
            () -> (
                Bool,
                String,
                URLSessionWebSocketTask?,
                URLSession?,
                DispatchSourceTimer?,
                DispatchWorkItem?,
                ((McpRelayConnectionState) -> Void)?
            ) in
            if self.closed {
                return (true, self.validatedUrl, nil, nil, nil, nil, nil)
            }
            self.closed = true
            let task = self.webSocketTask
            let session = self.urlSession
            let timer = self.pingTimer
            let workItem = self.reconnectWorkItem
            let callback = self.onStateChanged
            self.webSocketTask = nil
            self.urlSession = nil
            self.pingTimer = nil
            self.reconnectWorkItem = nil
            return (false, self.validatedUrl, task, session, timer, workItem, callback)
        }
        guard !wasClosed else { return }

        workItem?.cancel()
        timer?.cancel()
        task?.cancel(with: .normalClosure, reason: Data("Stopped".utf8))
        session?.invalidateAndCancel()
        callback?(McpRelayClientPolicy.disconnectedState(validatedUrl: url))
    }

    private func dial() {
        let snapshot = withLock {
            (
                closed: self.closed,
                urlString: self.validatedUrl,
                token: self.bearerToken,
                callback: self.onStateChanged
            )
        }
        guard let connectingState = McpRelayClientPolicy.dialState(
                  closed: snapshot.closed,
                  validatedUrl: snapshot.urlString
              ),
              let url = URL(string: snapshot.urlString) else {
            return
        }

        snapshot.callback?(connectingState)

        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = TimeInterval(McpRelayClientPolicy.connectTimeoutSeconds)
        config.waitsForConnectivity = McpRelayClientPolicy.retryOnConnectionFailure

        let delegateQueue = OperationQueue()
        delegateQueue.name = "app.linkpoint.mcp.relay.delegate"
        delegateQueue.maxConcurrentOperationCount = 1

        let session = URLSession(configuration: config, delegate: self, delegateQueue: delegateQueue)

        var request = URLRequest(url: url)
        request.timeoutInterval = TimeInterval(McpRelayClientPolicy.connectTimeoutSeconds)
        // Bearer token rides the handshake header only; never logged or included in helloFrame().
        request.setValue(
            McpRelayClientPolicy.authorizationValue(bearerToken: snapshot.token),
            forHTTPHeaderField: McpRelayClientPolicy.authorizationHeader
        )
        request.setValue(
            McpCatalogPins.protocolVersion,
            forHTTPHeaderField: McpRelayClientPolicy.protocolHeader
        )

        let task = session.webSocketTask(with: request)
        withLock {
            self.urlSession?.invalidateAndCancel()
            self.urlSession = session
            self.webSocketTask = task
        }
        task.resume()
        receiveNextMessage(on: task)
    }

    private func startKeepalivePingTimer(for task: URLSessionWebSocketTask) {
        let timer = DispatchSource.makeTimerSource(queue: retryQueue)
        let interval = DispatchTimeInterval.seconds(McpRelayClientPolicy.pingIntervalSeconds)
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self, weak task] in
            guard let self, let task else { return }
            let isClosed = self.withLock { self.closed }
            guard !isClosed else { return }
            task.sendPing { [weak self] error in
                if let error {
                    self?.handleFailure(httpCode: nil, errorTypeName: String(describing: type(of: error)))
                }
            }
        }
        withLock {
            self.pingTimer?.cancel()
            self.pingTimer = timer
        }
        timer.resume()
    }

    private func stopKeepalivePingTimer() {
        let timer = withLock { () -> DispatchSourceTimer? in
            let current = self.pingTimer
            self.pingTimer = nil
            return current
        }
        timer?.cancel()
    }

    private func receiveNextMessage(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                let isClosed = self.withLock { self.closed }
                guard McpRelayClientPolicy.shouldDispatchMessage(closed: isClosed) else { return }
                let text: String?
                switch message {
                case .string(let str):
                    text = str
                case .data(let data):
                    text = String(data: data, encoding: .utf8)
                @unknown default:
                    text = nil
                }
                if let text {
                    self.dispatchIncomingFrame(text, on: task)
                }
                self.receiveNextMessage(on: task)
            case .failure(let error):
                let httpCode = (task.response as? HTTPURLResponse)?.statusCode
                self.handleFailure(
                    httpCode: httpCode,
                    errorTypeName: String(describing: type(of: error))
                )
            }
        }
    }

    private func dispatchIncomingFrame(_ rawText: String, on task: URLSessionWebSocketTask) {
        // Dispatch off the socket callback thread so interactive approval waits
        // never block keepalive pings or concurrent reads.
        workerQueue.async { [weak self] in
            guard let self else { return }
            let (isClosed, seam) = self.withLock { (self.closed, self.serverSeam) }
            guard !isClosed, let seam else { return }

            let outcome = McpRelayProtocol.handleIncomingRelayFrame(
                rawText,
                server: seam,
                allowUnenvelopedOnAuthenticatedSocket: McpRelayClientPolicy.allowUnenvelopedOnAuthenticatedSocket,
                defaultClientName: McpRelayClientPolicy.defaultClientName
            )
            if let reply = McpRelayClientPolicy.replyText(for: outcome) {
                task.send(.string(reply)) { _ in }
            }
        }
    }

    private func handleFailure(httpCode: Int?, errorTypeName: String?) {
        stopKeepalivePingTimer()
        let isClosed = withLock { self.closed }
        guard let detail = McpRelayClientPolicy
            .failureReconnectDetail(
                closed: isClosed,
                httpCode: httpCode,
                errorTypeName: errorTypeName
            ) else {
            return
        }
        scheduleReconnect(reconnectingDetail: detail)
    }

    private func scheduleReconnect(reconnectingDetail: String) {
        scheduleReconnect { attempt, url in
            McpRelayClientPolicy.reconnectingRetryState(
                detail: reconnectingDetail,
                attemptAfterIncrement: attempt,
                validatedUrl: url
            )
        }
    }

    private func scheduleReconnect(closedCode: Int) {
        scheduleReconnect { attempt, url in
            McpRelayClientPolicy.closedRetryState(
                code: closedCode,
                attemptAfterIncrement: attempt,
                validatedUrl: url
            )
        }
    }

    private func scheduleReconnect(
        makeState: (Int, String) -> McpRelayConnectionState
    ) {
        let (isClosed, attempt, url, callback) = withLock {
            () -> (Bool, Int, String, ((McpRelayConnectionState) -> Void)?) in
            if self.closed {
                return (true, 0, self.validatedUrl, nil)
            }
            self.reconnectAttempt += 1
            self.reconnectWorkItem?.cancel()
            return (false, self.reconnectAttempt, self.validatedUrl, self.onStateChanged)
        }
        guard !isClosed else { return }

        let state = makeState(attempt, url)
        callback?(state)

        let delay = McpRelayClientPolicy.reconnectDelaySeconds(attemptAfterIncrement: attempt)
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let stillClosed = self.withLock { self.closed }
            guard !stillClosed else { return }
            self.dial()
        }
        withLock {
            self.reconnectWorkItem = workItem
        }
        retryQueue.asyncAfter(deadline: .now() + .seconds(delay), execute: workItem)
    }

    // MARK: - URLSessionTaskDelegate

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    // MARK: - URLSessionWebSocketDelegate

    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        let (isClosed, url, callback) = withLock {
            (self.closed, self.validatedUrl, self.onStateChanged)
        }
        switch McpRelayClientPolicy.onOpen(closed: isClosed, validatedUrl: url) {
        case .closeImmediately(_, let reason):
            webSocketTask.cancel(with: .normalClosure, reason: Data(reason.utf8))
        case .connected(let state, let helloFrame, let resetReconnectAttempt):
            if resetReconnectAttempt {
                withLock { self.reconnectAttempt = 0 }
            }
            callback?(state)
            webSocketTask.send(.string(helloFrame)) { _ in }
            startKeepalivePingTimer(for: webSocketTask)
        }
    }

    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        stopKeepalivePingTimer()
        let isClosed = withLock { self.closed }
        if !isClosed {
            scheduleReconnect(closedCode: closeCode.rawValue)
        }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }
}

public extension McpRelayClientPolicy {
    /// onClosing: always answer close(1000, nil); schedule reconnect
    /// only when not closed, status "Relay closed (<code>)".
    static func closingReconnectStatus(
        closed: Bool,
        code: Int
    ) -> String? {
        if closed { return nil }
        return "Relay closed (\(code))"
    }

    /// onFailure: dropped when closed. Code message is "HTTP <code>"
    /// when a response exists, else the error type name, else
    /// "Network error". Status "Reconnecting (<codeMsg>)…".
    static func failureReconnectStatus(
        closed: Bool,
        httpCode: Int?,
        errorTypeName: String?
    ) -> String? {
        if closed { return nil }
        let codeMsg: String
        if let httpCode = httpCode {
            codeMsg = "HTTP \(httpCode)"
        } else if let errorTypeName = errorTypeName {
            codeMsg = errorTypeName
        } else {
            codeMsg = "Network error"
        }
        return "Reconnecting (\(codeMsg))…"
    }

    static func reconnectState(
        status: String,
        attemptAfterIncrement: Int,
        validatedUrl: String
    ) -> McpRelayConnectionState {
        let delay = reconnectDelaySeconds(
            attemptAfterIncrement: attemptAfterIncrement
        )
        return McpRelayConnectionState(
            active: true,
            connected: false,
            relayUrl: validatedUrl,
            statusText: "\(status) · retry in \(delay)s"
        )
    }
}

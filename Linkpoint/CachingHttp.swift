// Linkpoint for iOS — caching HTTP layer (mirror cycle 75).
//
// Swift translation of the trunk's `CachingHttp`
// (Linkpoint-Android remote main 5de41303,
// core/.../cache/CachingHttp.kt, blob
// 1e0033cb7486c2e4ef0fcef51283ba382c9d4092): a GET-only cache
// wrapper backed by a DiskByteCache. Stateful / real-time
// endpoints bypass the cache so live simulator state is never
// served stale.
//
// iOS PARAMETERS:
// - Foundation URLSession (ephemeral — no cookie jar, no
//   shared credential storage) replaces OkHttp. The session is
//   injected so tests and the controller can share one; the
//   default is `.ephemeral`.
// - Credentials are NEVER cached (D75.4): any request carrying
//   an Authorization header is refused by `isCacheableGet`,
//   an iOS hardening the trunk rule does not have. No login,
//   session-key or circuit-code response is ever written
//   through this cache.
// - POST is never cached and always passes through (trunk
//   rule, verbatim).
// - No live HTTP leg: the wrapper is exercised by the test
//   vectors against the local OpenSim grid root (HTTP 404 =
//   grid listening) for the bypass rule only — a 404 is not a
//   cacheable success, so nothing is ever stored from it.
//
// Test vectors: docs/STREAMING-CACHE-IOS.md §Test vectors —
// `vectors.py` (R1 cacheable-GET goldens).

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Task delegate enforcing `EndpointSecurityPolicy.redirectDecision`
/// on every HTTP redirect hop (bounded chain, no SSRF to loopback/private
/// targets, no HTTPS-to-HTTP downgrade outside cleartext-opted grids /
/// Linden GETs, no cross-origin POST, same-host cap POST body preserved,
/// and cross-host `Authorization`/`Cookie` stripping). Does not retain
/// `URLSession`.
final class CachingHttpRedirectDelegate: NSObject, URLSessionTaskDelegate {
    let endpointPolicy: EndpointSecurityPolicy
    private let lock = NSLock()
    private var redirectCounts: [Int: Int] = [:]

    init(endpointPolicy: EndpointSecurityPolicy = .publicOnly) {
        self.endpointPolicy = endpointPolicy
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let currentUrl = response.url
            ?? task.currentRequest?.url
            ?? task.originalRequest?.url else {
            completionHandler(nil)
            return
        }
        let method = task.currentRequest?.httpMethod
            ?? task.originalRequest?.httpMethod
            ?? "GET"
        let location = response.value(forHTTPHeaderField: "Location")
            ?? request.url?.absoluteString
            ?? ""
        let taskId = task.taskIdentifier
        let redirectsSoFar = lock.withLock { redirectCounts[taskId] ?? 0 }

        let decision: EndpointSecurityPolicy.RedirectDecision
        do {
            decision = try endpointPolicy.redirectDecision(
                status: response.statusCode,
                method: method,
                current: currentUrl,
                location: location,
                redirectsSoFar: redirectsSoFar
            )
        } catch {
            completionHandler(nil)
            return
        }

        lock.withLock {
            redirectCounts[taskId] = redirectsSoFar + 1
        }

        var nextRequest = request
        nextRequest.url = decision.nextUrl
        nextRequest.httpMethod = decision.nextMethod
        if decision.dropBody {
            nextRequest.httpBody = nil
            nextRequest.httpBodyStream = nil
            if let headers = nextRequest.allHTTPHeaderFields {
                for key in headers.keys
                    where ["content-length", "content-type"].contains(key.lowercased()) {
                    nextRequest.setValue(nil, forHTTPHeaderField: key)
                }
            }
        } else if nextRequest.httpBody == nil,
                  nextRequest.httpBodyStream == nil,
                  let original = task.currentRequest
                      ?? task.originalRequest {
            // Preserved cap POST: restore the body
            // URLSession stripped from its proposal.
            nextRequest.httpBody = original.httpBody
            nextRequest.httpBodyStream = original.httpBodyStream
            for name in ["Content-Type", "Content-Length"] {
                if nextRequest.value(forHTTPHeaderField: name) == nil,
                   let value = original
                       .value(forHTTPHeaderField: name) {
                    nextRequest.setValue(value, forHTTPHeaderField: name)
                }
            }
        }
        if decision.stripSensitiveHeaders, let headers = nextRequest.allHTTPHeaderFields {
            for key in headers.keys
                where ["authorization", "cookie"].contains(key.lowercased()) {
                nextRequest.setValue(nil, forHTTPHeaderField: key)
            }
        }
        completionHandler(nextRequest)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        let taskId = task.taskIdentifier
        lock.withLock {
            redirectCounts.removeValue(forKey: taskId)
        }
    }
}

/// A GET-only caching HTTP wrapper backed by a DiskByteCache
/// (trunk `CachingHttp`). Cacheable GETs are served from disk
/// when present and stored after a successful fetch; everything
/// else passes straight through to the delegate session with
/// streaming byte caps enforced via `HttpResponseCapPolicy`.
final class CachingHttp: @unchecked Sendable {
    /// The largest single entry the cache will store (trunk
    /// `maxCacheableEntryBytes`, 32 MiB). A larger successful
    /// response is returned to the caller but never stored.
    static let defaultMaxCacheableEntryBytes: Int = 32 * 1024 * 1024

    /// The cache-key prefix (trunk `keyPrefix`).
    static let keyPrefix = "http_get:"

    static func makeRedirectDelegate(
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) -> CachingHttpRedirectDelegate {
        CachingHttpRedirectDelegate(endpointPolicy: endpointPolicy)
    }

    private let session: URLSession
    private let diskCache: DiskByteCache
    private let maxCacheableEntryBytes: Int
    /// SSRF endpoint policy (mirror cycle 469, Android PR
    /// #296): default public-only; a local/OpenSim grid
    /// injects `.allowLocal` (EndpointSecurityPolicy
    /// .policyForGrid). Validated before cache lookup so a
    /// cached entry can never bypass the policy.
    private let endpointPolicy: EndpointSecurityPolicy
    private let pinnedTransport: PinnedHttpTransport?
    let redirectDelegate: CachingHttpRedirectDelegate

    init(
        session: URLSession? = nil,
        diskCache: DiskByteCache,
        maxCacheableEntryBytes: Int = defaultMaxCacheableEntryBytes,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly,
        pinnedTransport: PinnedHttpTransport? = nil
    ) {
        self.session = session ?? URLSession(configuration: .ephemeral)
        self.diskCache = diskCache
        self.maxCacheableEntryBytes = maxCacheableEntryBytes
        self.endpointPolicy = endpointPolicy
        self.redirectDelegate = Self.makeRedirectDelegate(endpointPolicy: endpointPolicy)
        if let pinnedTransport {
            self.pinnedTransport = pinnedTransport
        } else if session == nil {
            self.pinnedTransport = PinnedHttpTransport(endpointPolicy: endpointPolicy)
        } else {
            self.pinnedTransport = nil
        }
    }

    /// A cacheable GET: serve from disk when present (subject to
    /// `HttpResponseCapPolicy.checkCached`), else stream with
    /// `HttpResponseCapPolicy` bounds and store on a 2xx,
    /// non-empty response within the entry limit (trunk `get`).
    /// Returns the HTTP status code and the body. A cached hit
    /// returns status 200 with the stored bytes — the trunk
    /// returns `HttpResponse(200, cached)` and this file does
    /// the same.
    func get(
        url: URL,
        headers: [String: String] = [:],
        timeoutInterval: TimeInterval? = nil,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (statusCode: Int, body: Data) {
        // Deadline starts at entry (c746): validation and
        // cache-lookup queueing count against the budget.
        let startedAt = ProcessInfo.processInfo.systemUptime
        try HttpResponseCapPolicy.validate(maxResponseBytes: maxResponseBytes)
        try endpointPolicy.validateUrl(url.absoluteString)
        let cacheable = CachingHttp.isCacheableGet(url: url, headers: headers)
        let cacheKey = Self.keyPrefix + url.absoluteString
        if cacheable, let cached = diskCache.get(key: cacheKey) {
            try Self.mapCapError {
                try HttpResponseCapPolicy.checkCached(
                    size: cached.count,
                    maxResponseBytes: maxResponseBytes
                )
            }
            return (200, cached)
        }
        var request = URLRequest(url: url)
        try applyDeadline(
            to: &request,
            timeoutInterval: timeoutInterval,
            startedAt: startedAt
        )
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let (status, data) = try await executeBoundedRequest(
            request,
            maxResponseBytes: maxResponseBytes
        )
        if cacheable && (200 ..< 300).contains(status) && !data.isEmpty
            && data.count <= maxCacheableEntryBytes {
            diskCache.put(key: cacheKey, data: data)
        }
        return (status, data)
    }

    /// POST is never cached (trunk `post`): straight through to
    /// the delegate session with streaming byte caps enforced.
    func post(
        url: URL,
        body: Data,
        contentType: String,
        headers: [String: String] = [:],
        timeoutInterval: TimeInterval? = nil,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (statusCode: Int, body: Data) {
        let startedAt = ProcessInfo.processInfo.systemUptime
        try HttpResponseCapPolicy.validate(maxResponseBytes: maxResponseBytes)
        try endpointPolicy.validateUrl(url.absoluteString)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        try applyDeadline(
            to: &request,
            timeoutInterval: timeoutInterval,
            startedAt: startedAt
        )
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        return try await executeBoundedRequest(
            request,
            maxResponseBytes: maxResponseBytes
        )
    }

    /// Arbitrary HTTP verb request (e.g. AIS3 `PUT`/`PATCH`/`DELETE`/`COPY`).
    /// Routes `GET` and `POST` through `get`/`post`; all other verbs bypass
    /// the disk cache while enforcing `endpointPolicy` and `HttpResponseCapPolicy`.
    func request(
        method: String,
        url: URL,
        body: Data? = nil,
        contentType: String? = nil,
        headers: [String: String] = [:],
        timeoutInterval: TimeInterval? = nil,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (statusCode: Int, body: Data) {
        let normalizedMethod = method.uppercased()
        if normalizedMethod == "GET" {
            return try await get(
                url: url,
                headers: headers,
                timeoutInterval: timeoutInterval,
                maxResponseBytes: maxResponseBytes
            )
        }
        if normalizedMethod == "POST" {
            return try await post(
                url: url,
                body: body ?? Data(),
                contentType: contentType ?? "application/octet-stream",
                headers: headers,
                timeoutInterval: timeoutInterval,
                maxResponseBytes: maxResponseBytes
            )
        }
        let startedAt = ProcessInfo.processInfo.systemUptime
        try HttpResponseCapPolicy.validate(maxResponseBytes: maxResponseBytes)
        try endpointPolicy.validateUrl(url.absoluteString)
        var request = URLRequest(url: url)
        request.httpMethod = normalizedMethod
        try applyDeadline(
            to: &request,
            timeoutInterval: timeoutInterval,
            startedAt: startedAt
        )
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        if let body {
            request.httpBody = body
            request.setValue(
                contentType ?? "application/octet-stream",
                forHTTPHeaderField: "Content-Type"
            )
        }
        return try await executeBoundedRequest(
            request,
            maxResponseBytes: maxResponseBytes
        )
    }

    /// Shrinks `request.timeoutInterval` by the time
    /// already spent since entry (c746), throwing
    /// `URLError.timedOut` when the budget is spent
    /// before dispatch. Cache hits return before this
    /// point and are never deadline-gated: no network
    /// queueing is being budgeted there.
    private func applyDeadline(
        to request: inout URLRequest,
        timeoutInterval: TimeInterval?,
        startedAt: TimeInterval
    ) throws {
        if let remaining = try HttpDeadlinePolicy.remainingInterval(
            timeoutInterval: timeoutInterval,
            startedAt: startedAt,
            now: ProcessInfo.processInfo.systemUptime
        ) {
            request.timeoutInterval = remaining
        }
    }

    private func executeBoundedRequest(
        _ request: URLRequest,
        maxResponseBytes: Int
    ) async throws -> (statusCode: Int, body: Data) {
        if let pinnedTransport {
            do {
                let (data, response) = try await pinnedTransport.execute(
                    request: request,
                    maxResponseBytes: maxResponseBytes
                )
                return (response.statusCode, data)
            } catch let error as HttpResponseCapError {
                if let tooLarge = error.tooLarge {
                    throw tooLarge
                }
                throw error
            }
        }
        #if !canImport(FoundationNetworking)
            do {
                let (data, response) = try await session.boundedData(
                    for: request,
                    delegate: redirectDelegate,
                    maxResponseBytes: maxResponseBytes
                )
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (status, data)
            } catch let error as HttpResponseCapError {
                if let tooLarge = error.tooLarge {
                    throw tooLarge
                }
                throw error
            }
        #else
            return try await executeBoundedRequestLinux(
                request,
                maxResponseBytes: maxResponseBytes
            )
        #endif
    }

    #if canImport(FoundationNetworking)
        private func executeBoundedRequestLinux(
            _ request: URLRequest,
            maxResponseBytes: Int
        ) async throws -> (statusCode: Int, body: Data) {
            try await withCheckedThrowingContinuation { continuation in
                let delegate = BoundedLinuxStreamDelegate(
                    maxResponseBytes: maxResponseBytes,
                    redirectDelegate: redirectDelegate,
                    continuation: continuation
                )
                let streamingSession = URLSession(
                    configuration: session.configuration,
                    delegate: delegate,
                    delegateQueue: nil
                )
                let task = streamingSession.dataTask(with: request)
                task.resume()
                streamingSession.finishTasksAndInvalidate()
            }
        }
    #endif

    fileprivate static func mapCapError<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as HttpResponseCapError {
            if let tooLarge = error.tooLarge {
                throw tooLarge
            }
            throw error
        }
    }

    /// The cacheability rule (trunk `isCacheableGet`, verbatim,
    /// plus the iOS Authorization guard — D75.4):
    /// - `Cache-Control: no-store` → never.
    /// - Non-http(s) URLs → never.
    /// - Live grid RPCs → never: eventqueue, extenvironment,
    ///   parcel environment (`parcel_id=` + `environment`),
    ///   get_grid_info, voice provision / signal / moderation.
    /// - Any Authorization header → never (iOS hardening:
    ///   credentials are never cached, in plaintext or otherwise).
    /// Everything else cacheable is a plain idempotent GET.
    static func isCacheableGet(url: URL, headers: [String: String] = [:]) -> Bool {
        if let control = headers.first(where: { $0.key.lowercased() == "cache-control" })?.value,
           control.lowercased().contains("no-store") {
            return false
        }
        if headers.keys.contains(where: { $0.lowercased() == "authorization" }) {
            return false
        }
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return false
        }
        let lower = url.absoluteString.lowercased()
        if lower.contains("eventqueue") { return false }
        if lower.contains("extenvironment") { return false }
        if lower.contains("parcel_id=") && lower.contains("environment") { return false }
        if lower.contains("get_grid_info") { return false }
        if lower.contains("voice")
            && (lower.contains("provision") || lower.contains("signal") || lower.contains("moderation")) {
            return false
        }
        return true
    }
}

#if canImport(FoundationNetworking)
    /// Linux `FoundationNetworking` streaming delegate matching the Apple
    /// `URLSession.bytes(for:)` bounded-read contract.
    private final class BoundedLinuxStreamDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let maxResponseBytes: Int
        private let redirectDelegate: CachingHttpRedirectDelegate
        private let lock = NSLock()
        private var continuation: CheckedContinuation<(statusCode: Int, body: Data), Error>?
        private var statusCode = 0
        private var effectiveLimit = 0
        private var total = 0
        private var buffer = Data()

        init(
            maxResponseBytes: Int,
            redirectDelegate: CachingHttpRedirectDelegate,
            continuation: CheckedContinuation<(statusCode: Int, body: Data), Error>
        ) {
            self.maxResponseBytes = maxResponseBytes
            self.redirectDelegate = redirectDelegate
            self.continuation = continuation
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            redirectDelegate.urlSession(
                session,
                task: task,
                willPerformHTTPRedirection: response,
                newRequest: request,
                completionHandler: completionHandler
            )
        }

        private func finish(_ result: Result<(statusCode: Int, body: Data), Error>) {
            lock.lock()
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(with: result)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            do {
                let limit = try HttpResponseCapPolicy.effectiveCap(
                    status: status,
                    maxResponseBytes: maxResponseBytes
                )
                try CachingHttp.mapCapError {
                    try HttpResponseCapPolicy.checkDeclaredLength(
                        response.expectedContentLength,
                        limit: limit
                    )
                }
                lock.lock()
                statusCode = status
                effectiveLimit = limit
                total = 0
                buffer = Data(
                    capacity: HttpResponseCapPolicy.initialCapacity(
                        declaredLength: response.expectedContentLength,
                        limit: limit
                    )
                )
                lock.unlock()
                completionHandler(.allow)
            } catch {
                completionHandler(.cancel)
                finish(.failure(error))
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            lock.lock()
            let currentTotal = total
            let limit = effectiveLimit
            lock.unlock()
            do {
                let updated = try CachingHttp.mapCapError {
                    try HttpResponseCapPolicy.accumulate(
                        total: currentTotal,
                        chunkCount: data.count,
                        limit: limit
                    )
                }
                lock.lock()
                total = updated
                buffer.append(data)
                lock.unlock()
            } catch {
                dataTask.cancel()
                finish(.failure(error))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            redirectDelegate.urlSession(session, task: task, didCompleteWithError: error)
            if let error {
                finish(.failure(error))
                return
            }
            lock.lock()
            let status = statusCode
            let data = buffer
            lock.unlock()
            finish(.success((status, data)))
        }
    }
#endif

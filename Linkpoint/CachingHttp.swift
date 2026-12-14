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
/// targets, no HTTPS-to-HTTP downgrade, no cross-origin POST, and
/// cross-host `Authorization`/`Cookie` stripping). Does not retain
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
/// else passes straight through to the delegate session.
final class CachingHttp {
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
    let redirectDelegate: CachingHttpRedirectDelegate

    init(
        session: URLSession? = nil,
        diskCache: DiskByteCache,
        maxCacheableEntryBytes: Int = defaultMaxCacheableEntryBytes,
        endpointPolicy: EndpointSecurityPolicy = .publicOnly
    ) {
        self.session = session ?? URLSession(configuration: .ephemeral)
        self.diskCache = diskCache
        self.maxCacheableEntryBytes = maxCacheableEntryBytes
        self.endpointPolicy = endpointPolicy
        self.redirectDelegate = Self.makeRedirectDelegate(endpointPolicy: endpointPolicy)
    }

    /// A cacheable GET: serve from disk when present, else fetch
    /// and store on a 2xx, non-empty response within the entry
    /// limit (trunk `get`). Returns the HTTP status code and the
    /// body. A cached hit returns status 200 with the stored
    /// bytes — the trunk returns `HttpResponse(200, cached)` and
    /// this file does the same.
    func get(
        url: URL,
        headers: [String: String] = [:],
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (statusCode: Int, body: Data) {
        try endpointPolicy.validateUrl(url.absoluteString)
        try HttpResponseCapPolicy.validate(maxResponseBytes: maxResponseBytes)
        let cacheable = CachingHttp.isCacheableGet(url: url, headers: headers)
        let cacheKey = Self.keyPrefix + url.absoluteString
        if cacheable, let cached = diskCache.get(key: cacheKey) {
            try HttpResponseCapPolicy.checkCached(
                size: cached.count,
                maxResponseBytes: maxResponseBytes
            )
            return (200, cached)
        }
        var request = URLRequest(url: url)
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let (data, response) = try await session.boundedData(
            for: request,
            delegate: redirectDelegate,
            maxResponseBytes: maxResponseBytes
        )
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if cacheable && (200 ..< 300).contains(status) && !data.isEmpty
            && data.count <= maxCacheableEntryBytes {
            diskCache.put(key: cacheKey, data: data)
        }
        return (status, data)
    }

    /// POST is never cached (trunk `post`): straight through to
    /// the delegate session, always.
    func post(
        url: URL,
        body: Data,
        contentType: String,
        headers: [String: String] = [:],
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (statusCode: Int, body: Data) {
        try endpointPolicy.validateUrl(url.absoluteString)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let (data, response) = try await session.boundedData(
            for: request,
            delegate: redirectDelegate,
            maxResponseBytes: maxResponseBytes
        )
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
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

// Linkpoint for iOS — per-request HTTP response byte caps
// (mirror cycle 455, STAGED).
//
// Swift translation of Android PR #113 merge
// 39c53bfdc4fd095ef1aaadcd881a10877b1933d0 (31 files
// +884/-115), verified in HEAD form at Android 052ce1a2 via
// PAT (Http.kt / CachingHttp.kt / SoundFetcher.kt contents at
// that ref; Android main has since moved to c92c46c3, a CI
// fix — caps unchanged in the files read). Landing BLOCKED
// on s896 execution-risk flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple, NOT re-asked. No Xcode — Apple
// proof pending, UNVERIFIED-ON-APPLE, honestly unwired.
//
// Exact Android contract mirrored:
// - Http.get/post/put/delete/request gain maxResponseBytes,
//   default DEFAULT_MAX_RESPONSE_BYTES = 16 MiB; negative
//   values rejected (require / IllegalArgumentException).
// - effectiveResponseCap: status >= 400 caps the body at
//   min(maxResponseBytes, MAX_ERROR_RESPONSE_BYTES = 64 KiB);
//   success statuses use the caller's cap unchanged.
// - readBoundedBytes: declaredLength > cap rejected upfront
//   (IOException, no body read); initial buffer
//   min(declared, 64 KiB) when declared > 0, else
//   min(cap, 8 KiB) — never pre-allocates an untrusted
//   declared length; 8 KiB chunks; streamed total > cap
//   throws IOException (early abort, at most cap + 8 KiB
//   read). Exact-cap bodies succeed; cap + 1 fails.
// - MAX_HEADER_BYTES = 64 KiB (raw-socket header lines;
//   chunked parser rejects negative/signed/overflow hex
//   sizes — URLSession owns framing on iOS, see below).
// - CachingHttp forwards the cap to its delegate and guards
//   cached hits: cached.size > maxResponseBytes throws
//   IOException instead of serving the oversized entry.
// - OkHttp + UrlConnectionHttp both replace whole-body
//   reads with the bounded stream. Test fakes updated to
//   carry maxResponseBytes through every Http override.
// - Domain caps: capability / grid-info / grid-splash
//   metadata / voice signaling / material writer = 1 MiB;
//   sound = 4 MiB (maxBytesPerSound); texture / mesh /
//   sculpt = 32 MiB.
// - Mirror cycle 503 (Android ce10de8b0f, in delta
//   bca61a0a..8707335d): the login XML-RPC reply is
//   account-scaled (inventory skeleton, buddy list,
//   gestures) and legitimately exceeds 1 MiB on large
//   accounts, so its cap rises 1 MiB -> 16 MiB (matching
//   the default cap, still bounded); /get_grid_info stays
//   1 MiB. The seed reply (full capability map + inline
//   SimulatorFeatures) and an EventQueueGet batch scale
//   with account/queued activity, so both get their own
//   8 MiB caps; small fixed-shape capability replies
//   (SetDisplayName, SimulatorFeatures, GetDisplayNames,
//   legacy material) stay 1 MiB. A domain classifier
//   below keeps call sites from re-misclassifying seed /
//   event-queue / login bodies as small capabilities.
//
// iOS PARAMETERS (translation, never a macOS copy):
// - URLSession has no OkHttp/UrlConnection; the bounded-read
//   analogue is a data-task delegate whose didReceive
//   response callback rejects an over-cap declared
//   Content-Length on headers alone (bytes(for:) does
//   not resume until body bytes arrive, so a stalled
//   oversized body hung to the request timeout), then
//   accumulates didReceive data, cancelling the task
//   the moment the streamed total exceeds the effective
//   cap. data(for:) cannot enforce a cap mid-download and
//   must not be used on capped paths (CachingHttp.swift:79
//   get / :98 post, AppUpdateChecker.swift:57,
//   Diagnostics.swift:600, SessionBridge.swift:4576 are
//   whole-body today — landing patch in LANDING-NOTE.md).
// - Touch / single-window / safe areas: no UI surface; caps
//   are a memory-safety bound under iOS strict lifecycle —
//   an unbounded body on a backgrounded/foregrounded app is
//   a jetsam risk, so rejection is a thrown error the
//   caller surfaces, never a silent truncation.
// - Mirror cycle 506 (Android PR #376, merge 3b4a2710,
//   head b90f15c1): oversized replies become a typed
//   HttpResponseTooLargeException (maxBytes +
//   declaredLength, -1 unknown) from readBoundedBytes,
//   UrlConnectionHttp fixed/chunked reads and
//   CachingHttp; LoginClient.login gains a
//   maxResponseBytes parameter (default the 16 MiB
//   cycle-503 cap, negative rejected) and maps the
//   typed error to LoginFailure reason/code
//   "response_too_large", mfaRequired false, message
//   naming the formatted limit; Caps.fetchWithFeatures
//   / fetch / EventQueue gain maxResponseBytes
//   parameters defaulting to the cycle-503 8 MiB seed /
//   event-queue caps. NOTE: the PR body claims caps
//   rose 1 MiB -> 4 MiB, but the diff does not change
//   any cap constant — 16/8/8 MiB from cycle 503 stand,
//   grid-info/small caps stay 1 MiB. New-user replies
//   (>1.5 MiB inventory-skeleton + inventory-skel-lib)
//   succeed under the default; fixed-length and
//   chunked over-cap replies both surface the
//   structured failure, never a crash.
// - The core Http seam itself is base-owned (commonMain
//   Http.kt has no maxResponseBytes; appleMain
//   HttpNSURLSession is unbounded — s1062 survey). This
//   staged policy is the iOS shell half; the base signature
//   + actuals need the coordinator's WORK-QUEUE claim
//   (U-67 in flight), not a shell-only duplicate.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Errors mirroring Android's IllegalArgumentException
/// (negative cap) and IOException (oversized body) split.
enum HttpResponseCapError: Error, Equatable {
    case negativeCap(Int)
    case invalidAccumulation(total: Int, chunkCount: Int)
    case declaredLengthExceeds(declared: Int64, limit: Int)
    case bodyExceeds(limit: Int)
    case cachedBodyExceeds(size: Int, limit: Int)
}

/// Typed oversized-reply error (Android PR #376
/// `HttpResponseTooLargeException`, an IOException
/// subclass there so generic transport catchers keep
/// working; a distinct Swift Error here, mapped from
/// `HttpResponseCapError.tooLarge`). `declaredLength`
/// is -1 when the length was not declared up front
/// (streaming / chunked), matching Android's default.
struct HttpResponseTooLarge: Error, Equatable {
    enum Kind: Equatable {
        case declaredLength
        case streaming
        case chunked
        case cached
    }

    let kind: Kind
    let maxBytes: Int
    let declaredLength: Int64

    init(kind: Kind, maxBytes: Int, declaredLength: Int64 = -1) {
        self.kind = kind
        self.maxBytes = maxBytes
        self.declaredLength = declaredLength
    }

    /// Android's exact message shapes per throw site.
    var message: String {
        switch kind {
        case .declaredLength:
            return "HTTP response body length \(declaredLength) exceeds limit of \(maxBytes) bytes"
        case .streaming:
            return "HTTP response body exceeded limit of \(maxBytes) bytes"
        case .chunked:
            return "Chunked HTTP response exceeded limit of \(maxBytes) bytes"
        case .cached:
            return "Cached HTTP response body (\(declaredLength) bytes) exceeds limit of \(maxBytes) bytes"
        }
    }
}

extension HttpResponseCapError {
    /// The PR #376 typed view of an oversized-body
    /// error; nil for cap-validation errors, which are
    /// caller bugs, not oversized replies.
    var tooLarge: HttpResponseTooLarge? {
        switch self {
        case .declaredLengthExceeds(let declared, let limit):
            return HttpResponseTooLarge(
                kind: .declaredLength, maxBytes: limit,
                declaredLength: declared
            )
        case .bodyExceeds(let limit):
            return HttpResponseTooLarge(
                kind: .streaming, maxBytes: limit
            )
        case .cachedBodyExceeds(let size, let limit):
            return HttpResponseTooLarge(
                kind: .cached, maxBytes: limit,
                declaredLength: Int64(size)
            )
        case .negativeCap, .invalidAccumulation:
            return nil
        }
    }
}

/// Structured login failure for an oversized login
/// reply (Android PR #376: `LoginFailure(reason =
/// "response_too_large", code = "response_too_large",
/// mfaRequired = false, message = ...)`). Surfaced in
/// the single login window as a normal login error —
/// never a crash, never an MFA prompt.
struct LoginResponseTooLargeFailure: Error, Equatable {
    let reason: String
    let code: String
    let mfaRequired: Bool
    let message: String
    let maxBytes: Int
    let declaredLength: Int64
}

/// Pure per-request HTTP response byte-cap policy
/// (Android `Http` companion + `effectiveResponseCap` +
/// `readBoundedBytes` bounds + domain cap constants).
enum HttpResponseCapPolicy {
    static let defaultMaxResponseBytes: Int = 16 * 1024 * 1024
    static let maxErrorResponseBytes: Int = 64 * 1024
    static let maxHeaderBytes: Int = 64 * 1024
    static let chunkBytes: Int = 8 * 1024

    // Domain caps (exact Android call-site values).
    // Small fixed-shape capability replies stay tight.
    static let maxCapabilityResponseBytes: Int = 1 * 1024 * 1024
    // Account-scaled login reply (cycle 503): 16 MiB.
    static let maxLoginResponseBytes: Int = 16 * 1024 * 1024
    // Seed + event-queue replies (cycle 503): 8 MiB each.
    static let maxSeedResponseBytes: Int = 8 * 1024 * 1024
    static let maxEventQueueResponseBytes: Int = 8 * 1024 * 1024
    // /get_grid_info is small and fixed-shape: 1 MiB.
    static let maxGridInfoResponseBytes: Int = 1 * 1024 * 1024
    static let maxGridMetadataBytes: Int = 1 * 1024 * 1024
    static let maxVoiceSignalingBytes: Int = 1 * 1024 * 1024
    static let maxMaterialWriterBytes: Int = 1 * 1024 * 1024
    static let maxSoundBytes: Int = 4 * 1024 * 1024
    static let maxTextureResponseBytes: Int = 32 * 1024 * 1024
    static let maxMeshResponseBytes: Int = 32 * 1024 * 1024
    static let maxSculptResponseBytes: Int = 32 * 1024 * 1024

    /// Response-body domain, so a call site names what it
    /// is fetching instead of picking a bare number — the
    /// cycle-503 defect was seed / event-queue / login
    /// bodies inheriting the small-capability 1 MiB cap.
    enum Domain: Equatable {
        case loginXmlRpc
        case seedCapability
        case eventQueue
        case smallCapability
        case gridInfo
        case gridMetadata
        case voiceSignaling
        case materialWriter
        case sound
        case texture
        case mesh
        case sculpt
        case defaultResponse

        var maxResponseBytes: Int {
            switch self {
            case .loginXmlRpc: return HttpResponseCapPolicy.maxLoginResponseBytes
            case .seedCapability: return HttpResponseCapPolicy.maxSeedResponseBytes
            case .eventQueue: return HttpResponseCapPolicy.maxEventQueueResponseBytes
            case .smallCapability: return HttpResponseCapPolicy.maxCapabilityResponseBytes
            case .gridInfo: return HttpResponseCapPolicy.maxGridInfoResponseBytes
            case .gridMetadata: return HttpResponseCapPolicy.maxGridMetadataBytes
            case .voiceSignaling: return HttpResponseCapPolicy.maxVoiceSignalingBytes
            case .materialWriter: return HttpResponseCapPolicy.maxMaterialWriterBytes
            case .sound: return HttpResponseCapPolicy.maxSoundBytes
            case .texture: return HttpResponseCapPolicy.maxTextureResponseBytes
            case .mesh: return HttpResponseCapPolicy.maxMeshResponseBytes
            case .sculpt: return HttpResponseCapPolicy.maxSculptResponseBytes
            case .defaultResponse: return HttpResponseCapPolicy.defaultMaxResponseBytes
            }
        }
    }

    static func cap(for domain: Domain) -> Int {
        domain.maxResponseBytes
    }

    /// Whole-body verdict for a domain: exact cap passes,
    /// cap + 1 and negative sizes fail. Never truncates.
    static func accepts(bodyBytes: Int, domain: Domain) -> Bool {
        bodyBytes >= 0 && bodyBytes <= cap(for: domain)
    }

    /// Android `require(maxResponseBytes >= 0)`.
    static func validate(maxResponseBytes: Int) throws {
        if maxResponseBytes < 0 {
            throw HttpResponseCapError.negativeCap(maxResponseBytes)
        }
    }

    /// Android `effectiveResponseCap`: error bodies
    /// (status >= 400) capped at 64 KiB or the caller's
    /// smaller cap; success uses the caller's cap.
    static func effectiveCap(status: Int, maxResponseBytes: Int) throws -> Int {
        try validate(maxResponseBytes: maxResponseBytes)
        if status >= 400 {
            return min(maxResponseBytes, maxErrorResponseBytes)
        }
        return maxResponseBytes
    }

    /// Upfront declared-length rejection: a declared length
    /// over the cap fails before any body byte is read.
    /// Unknown length (-1, URLSession's
    /// expectedContentLength sentinel) passes to streaming.
    static func checkDeclaredLength(_ declaredLength: Int64, limit: Int) throws {
        try validate(maxResponseBytes: limit)
        if declaredLength > Int64(limit) {
            throw HttpResponseCapError.declaredLengthExceeds(
                declared: declaredLength, limit: limit
            )
        }
    }

    /// Declared length for the upfront check. URLSession's
    /// expectedContentLength is -1 for URLProtocol-supplied
    /// responses even when a Content-Length header is present
    /// (the Appetize declared-length timeouts: the check saw
    /// -1, passed, and the stalled body hung), so fall back
    /// to the header for identity-encoded responses. Encoded
    /// bodies keep -1 on EVERY path (cycle 628): a compressed
    /// declared length is not the decoded length the cap
    /// governs, whether it arrives via the header or via
    /// expectedContentLength itself, which reports the
    /// Content-Length of the encoded body. Comparing it
    /// against the cap could reject a body whose decoded
    /// length is within the cap; streaming enforcement on
    /// the decoded bytes still applies to encoded bodies.
    static func declaredLength(
        expectedContentLength: Int64,
        contentLengthHeader: String?,
        contentEncodingHeader: String?
    ) -> Int64 {
        let encoding = contentEncodingHeader?
            .trimmingCharacters(in: .whitespaces).lowercased()
        guard encoding == nil || encoding == ""
            || encoding == "identity"
        else {
            return -1
        }
        if expectedContentLength >= 0 {
            return expectedContentLength
        }
        guard let header = contentLengthHeader?
            .trimmingCharacters(in: .whitespaces),
            let parsed = Int64(header), parsed >= 0
        else {
            return -1
        }
        return parsed
    }

    /// Initial buffer capacity: never pre-allocate an
    /// untrusted declared length (Android readBoundedBytes).
    static func initialCapacity(declaredLength: Int64, limit: Int) -> Int {
        if declaredLength > 0 {
            return Int(min(declaredLength, 65_536))
        }
        return min(limit, chunkBytes)
    }

    /// Streaming accumulator decision for one chunk: returns
    /// the new total, or throws the moment it exceeds the
    /// limit (caller cancels the URLSession task — early
    /// abort reads at most limit + one chunk).
    static func accumulate(total: Int, chunkCount: Int, limit: Int) throws -> Int {
        try validate(maxResponseBytes: limit)
        if total < 0 || chunkCount < 0 {
            throw HttpResponseCapError.invalidAccumulation(
                total: total, chunkCount: chunkCount
            )
        }
        // Compare before adding so a hostile chunk count
        // cannot overflow-trap instead of throwing.
        if total > limit || chunkCount > limit - total {
            throw HttpResponseCapError.bodyExceeds(limit: limit)
        }
        return total + chunkCount
    }

    /// CachingHttp cached-hit guard: an oversized cached
    /// entry is an error, never served.
    static func checkCached(size: Int, maxResponseBytes: Int) throws {
        try validate(maxResponseBytes: maxResponseBytes)
        if size > maxResponseBytes {
            throw HttpResponseCapError.cachedBodyExceeds(
                size: size, limit: maxResponseBytes
            )
        }
    }

    /// Parameterised cap (PR #376): an explicit
    /// override wins, otherwise the domain default.
    /// Android validates the login override but not
    /// the Caps/EventQueue ones — not copied: every
    /// override is validated here.
    static func resolvedCap(
        domain: Domain, override: Int? = nil
    ) throws -> Int {
        guard let override else { return cap(for: domain) }
        try validate(maxResponseBytes: override)
        return override
    }

    static func loginCap(override: Int? = nil) throws -> Int {
        try resolvedCap(domain: .loginXmlRpc, override: override)
    }

    static func seedCap(override: Int? = nil) throws -> Int {
        try resolvedCap(domain: .seedCapability, override: override)
    }

    static func eventQueueCap(override: Int? = nil) throws -> Int {
        try resolvedCap(domain: .eventQueue, override: override)
    }

    /// Chunked-framing guard (Android UrlConnectionHttp
    /// chunk parser): a chunk that would push the
    /// streamed total over the limit throws the typed
    /// chunked error before its bytes are read.
    /// URLSession owns framing on iOS; this pins the
    /// decision for any non-URLSession transport.
    static func checkChunk(
        chunkSize: Int, total: Int, limit: Int
    ) throws {
        try validate(maxResponseBytes: limit)
        if total < 0 || chunkSize < 0 {
            throw HttpResponseCapError.invalidAccumulation(
                total: total, chunkCount: chunkSize
            )
        }
        if total > limit || chunkSize > limit - total {
            throw HttpResponseTooLarge(
                kind: .chunked, maxBytes: limit
            )
        }
    }

    /// Human limit for the login message (Android
    /// `formatByteLimit`): exact MiB/KiB without a
    /// decimal, otherwise one decimal. Android falls
    /// back to raw bytes for non-exact KiB (1536 ->
    /// "1536 bytes") — not copied. Locale-independent
    /// integer arithmetic, so the login window never
    /// shows a locale decimal separator mismatch.
    static func formatByteLimit(_ bytes: Int) -> String {
        let mib = 1024 * 1024
        if bytes >= mib {
            if bytes % mib == 0 { return "\(bytes / mib) MiB" }
            let tenths = (Int64(bytes) * 10 + Int64(mib / 2)) / Int64(mib)
            return "\(tenths / 10).\(tenths % 10) MiB"
        }
        if bytes >= 1024 {
            if bytes % 1024 == 0 { return "\(bytes / 1024) KiB" }
            let tenths = (Int64(bytes) * 10 + 512) / 1024
            return "\(tenths / 10).\(tenths % 10) KiB"
        }
        return bytes == 1 ? "1 byte" : "\(bytes) bytes"
    }

    /// Map a typed oversized reply onto the structured
    /// login failure. Only the login domain maps this
    /// way; seed/event-queue callers keep the typed
    /// error itself.
    static func loginFailure(
        for error: HttpResponseTooLarge
    ) -> LoginResponseTooLargeFailure {
        LoginResponseTooLargeFailure(
            reason: "response_too_large",
            code: "response_too_large",
            mfaRequired: false,
            message: "The login server's response exceeded the maximum supported size (\(formatByteLimit(error.maxBytes))).",
            maxBytes: error.maxBytes,
            declaredLength: error.declaredLength
        )
    }
}

/// Delegate collector behind `URLSession.boundedData`.
///
/// `URLSession.bytes(for:)` does not resume until body bytes
/// arrive, so a response whose declared `Content-Length`
/// already exceeds the cap — with a body that then stalls —
/// hung until the request timeout instead of being rejected
/// upfront (the two declared-length Appetize timeouts). The
/// data-delegate `didReceive response` callback normally
/// fires on headers alone, so the declared-length check
/// runs there and cancels before any body byte is read,
/// mirroring CachingHttp's Linux stream delegate. It does
/// not always: with a headers-only stall (no body, no
/// finish) CFNetwork defers that callback until data or
/// completion arrives, so neither the delegate check nor
/// the Content-Length header fallback ever ran and the
/// declared-length tests still timed out on e59a80b4. A
/// watchdog therefore polls `task.response` (populated
/// from the headers even while the callback is deferred)
/// and runs the same declared-length check against it,
/// cancelling and finishing with the cap error if the
/// declared length already exceeds the effective cap. Redirect, challenge,
/// body-send, metrics and completion callbacks forward to the
/// caller's task delegate first and then to the session's own
/// delegate (the endpoint redirect guard lives there), so
/// taking over the task delegate drops no existing guard.
private final class BoundedDataDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let maxResponseBytes: Int
    private let taskDelegate: (any URLSessionTaskDelegate)?
    private let sessionDelegate: (any URLSessionDelegate)?
    private let lock = NSLock()
    private var continuation: CheckedContinuation<(Data, URLResponse), Error>?
    private var response: URLResponse?
    private var limit = 0
    private var total = 0
    private var buffer = Data()
    private var swiftTaskCancelled = false
    private var selfRetain: BoundedDataDelegate?
    private var watchdogTask: Task<Void, Never>?

    init(
        maxResponseBytes: Int,
        taskDelegate: (any URLSessionTaskDelegate)?,
        sessionDelegate: (any URLSessionDelegate)?
    ) {
        self.maxResponseBytes = maxResponseBytes
        self.taskDelegate = taskDelegate
        self.sessionDelegate = sessionDelegate
    }

    func start(continuation: CheckedContinuation<(Data, URLResponse), Error>) {
        lock.lock()
        self.continuation = continuation
        // Stay alive until didCompleteWithError so completion
        // forwarding (redirect-count cleanup) still runs after
        // an early cap rejection resumes the caller.
        selfRetain = self
        lock.unlock()
    }

    func markSwiftTaskCancelled() {
        lock.lock()
        swiftTaskCancelled = true
        lock.unlock()
    }

    private func finish(_ result: Result<(Data, URLResponse), Error>) {
        lock.lock()
        let cont = continuation
        continuation = nil
        let watchdog = watchdogTask
        watchdogTask = nil
        lock.unlock()
        watchdog?.cancel()
        cont?.resume(with: result)
    }

    /// Poll `task.response` until the data-delegate
    /// (Appetize at 628ebab4 showed task.response can
    /// itself stay deferred on a headers-only stall in
    /// the URLProtocol transport, so this is a belt for
    /// transports that populate it, not the sole guard)
    /// `didReceive response` callback runs (or the load
    /// finishes), rejecting a declared length over the
    /// effective cap even if CFNetwork defers that
    /// callback past a headers-only stall. A declared
    /// length within the cap keeps polling: a redirect
    /// may still replace the response, and a stalled
    /// in-cap body remains the request timeout's job.
    func startWatchdog(task: URLSessionTask) {
        let watchdog = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 25_000_000)
                } catch {
                    break
                }
                guard let self else { break }
                if self.checkStalledDeclaredLength(task: task) {
                    break
                }
            }
        }
        lock.lock()
        watchdogTask = watchdog
        lock.unlock()
    }

    /// Returns true when polling should stop: the
    /// delegate callback already ran, the load already
    /// finished, or the watchdog rejected the response.
    private func checkStalledDeclaredLength(
        task: URLSessionTask
    ) -> Bool {
        lock.lock()
        let delegateRan = response != nil
        let finished = continuation == nil
        lock.unlock()
        if delegateRan || finished {
            return true
        }
        guard let taskResponse = task.response else {
            return false
        }
        let status = (taskResponse as? HTTPURLResponse)?
            .statusCode ?? 0
        do {
            let effectiveLimit =
                try HttpResponseCapPolicy.effectiveCap(
                    status: status,
                    maxResponseBytes: maxResponseBytes
                )
            let httpResponse = taskResponse as? HTTPURLResponse
            var declaredLength = HttpResponseCapPolicy.declaredLength(
                expectedContentLength: taskResponse.expectedContentLength,
                contentLengthHeader: httpResponse?
                    .value(forHTTPHeaderField: "Content-Length"),
                contentEncodingHeader: httpResponse?
                    .value(forHTTPHeaderField: "Content-Encoding")
            )
            if declaredLength < 0 {
                // Identity-encoded only, as in the header
                // fallback: a compressed expected count is
                // not the decoded length the cap governs.
                let encoding = httpResponse?
                    .value(forHTTPHeaderField: "Content-Encoding")?
                    .trimmingCharacters(in: .whitespaces)
                    .lowercased()
                if encoding == nil || encoding == "identity",
                   task.countOfBytesExpectedToReceive >= 0 {
                    declaredLength =
                        task.countOfBytesExpectedToReceive
                }
            }
            try HttpResponseCapPolicy.checkDeclaredLength(
                declaredLength,
                limit: effectiveLimit
            )
            return false
        } catch {
            // Finish before cancelling: cancelling first
            // lets didCompleteWithError(.cancelled) race
            // this cap error for the continuation, and the
            // caller can surface the transport cancel
            // instead of the cap verdict.
            finish(.failure(error))
            task.cancel()
            return true
        }
    }

    private var sessionTaskDelegate: (any URLSessionTaskDelegate)? {
        sessionDelegate as? URLSessionTaskDelegate
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let selector = #selector(
            URLSessionTaskDelegate.urlSession(
                _:task:willPerformHTTPRedirection:newRequest:completionHandler:
            )
        )
        if let taskDelegate, taskDelegate.responds(to: selector) {
            taskDelegate.urlSession?(
                session,
                task: task,
                willPerformHTTPRedirection: response,
                newRequest: request,
                completionHandler: completionHandler
            )
        } else if let sessionTaskDelegate,
                  sessionTaskDelegate.responds(to: selector) {
            sessionTaskDelegate.urlSession?(
                session,
                task: task,
                willPerformHTTPRedirection: response,
                newRequest: request,
                completionHandler: completionHandler
            )
        } else {
            completionHandler(request)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let taskSelector = #selector(
            URLSessionTaskDelegate.urlSession(_:task:didReceive:completionHandler:)
        )
        if let taskDelegate, taskDelegate.responds(to: taskSelector) {
            taskDelegate.urlSession?(
                session,
                task: task,
                didReceive: challenge,
                completionHandler: completionHandler
            )
            return
        }
        if let sessionTaskDelegate,
           sessionTaskDelegate.responds(to: taskSelector) {
            sessionTaskDelegate.urlSession?(
                session,
                task: task,
                didReceive: challenge,
                completionHandler: completionHandler
            )
            return
        }
        let sessionSelector = #selector(
            URLSessionDelegate.urlSession(_:didReceive:completionHandler:)
        )
        if let sessionDelegate, sessionDelegate.responds(to: sessionSelector) {
            sessionDelegate.urlSession?(
                session,
                didReceive: challenge,
                completionHandler: completionHandler
            )
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        let selector = #selector(
            URLSessionTaskDelegate.urlSession(
                _:task:didSendBodyData:totalBytesSent:totalBytesExpectedToSend:
            )
        )
        if let taskDelegate, taskDelegate.responds(to: selector) {
            taskDelegate.urlSession?(
                session,
                task: task,
                didSendBodyData: bytesSent,
                totalBytesSent: totalBytesSent,
                totalBytesExpectedToSend: totalBytesExpectedToSend
            )
        } else if let sessionTaskDelegate,
                  sessionTaskDelegate.responds(to: selector) {
            sessionTaskDelegate.urlSession?(
                session,
                task: task,
                didSendBodyData: bytesSent,
                totalBytesSent: totalBytesSent,
                totalBytesExpectedToSend: totalBytesExpectedToSend
            )
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        needNewBodyStream completionHandler: @escaping (InputStream?) -> Void
    ) {
        let selector = #selector(
            URLSessionTaskDelegate.urlSession(_:task:needNewBodyStream:)
        )
        if let taskDelegate, taskDelegate.responds(to: selector) {
            taskDelegate.urlSession?(
                session,
                task: task,
                needNewBodyStream: completionHandler
            )
        } else if let sessionTaskDelegate,
                  sessionTaskDelegate.responds(to: selector) {
            sessionTaskDelegate.urlSession?(
                session,
                task: task,
                needNewBodyStream: completionHandler
            )
        } else {
            completionHandler(nil)
        }
    }

    #if !canImport(FoundationNetworking)
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            didFinishCollecting metrics: URLSessionTaskMetrics
        ) {
            let selector = #selector(
                URLSessionTaskDelegate.urlSession(_:task:didFinishCollecting:)
            )
            if let taskDelegate, taskDelegate.responds(to: selector) {
                taskDelegate.urlSession?(
                    session,
                    task: task,
                    didFinishCollecting: metrics
                )
            } else if let sessionTaskDelegate,
                      sessionTaskDelegate.responds(to: selector) {
                sessionTaskDelegate.urlSession?(
                    session,
                    task: task,
                    didFinishCollecting: metrics
                )
            }
        }
    #endif

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        do {
            let effectiveLimit = try HttpResponseCapPolicy.effectiveCap(
                status: status,
                maxResponseBytes: maxResponseBytes
            )
            let httpResponse = response as? HTTPURLResponse
            let declaredLength = HttpResponseCapPolicy.declaredLength(
                expectedContentLength: response.expectedContentLength,
                contentLengthHeader: httpResponse?
                    .value(forHTTPHeaderField: "Content-Length"),
                contentEncodingHeader: httpResponse?
                    .value(forHTTPHeaderField: "Content-Encoding")
            )
            try HttpResponseCapPolicy.checkDeclaredLength(
                declaredLength,
                limit: effectiveLimit
            )
            lock.lock()
            self.response = response
            limit = effectiveLimit
            total = 0
            buffer = Data(
                capacity: HttpResponseCapPolicy.initialCapacity(
                    declaredLength: declaredLength,
                    limit: effectiveLimit
                )
            )
            lock.unlock()
            completionHandler(.allow)
        } catch {
            // Finish before cancelling, as in the
            // watchdog rejection above.
            finish(.failure(error))
            completionHandler(.cancel)
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive data: Data
    ) {
        lock.lock()
        do {
            total = try HttpResponseCapPolicy.accumulate(
                total: total,
                chunkCount: data.count,
                limit: limit
            )
            buffer.append(data)
            lock.unlock()
        } catch {
            lock.unlock()
            // Finish before cancelling, as in the
            // watchdog rejection above.
            finish(.failure(error))
            dataTask.cancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        let selector = #selector(
            URLSessionTaskDelegate.urlSession(_:task:didCompleteWithError:)
        )
        if let taskDelegate, taskDelegate.responds(to: selector) {
            taskDelegate.urlSession?(
                session,
                task: task,
                didCompleteWithError: error
            )
        }
        if let sessionTaskDelegate,
           sessionTaskDelegate.responds(to: selector) {
            sessionTaskDelegate.urlSession?(
                session,
                task: task,
                didCompleteWithError: error
            )
        }
        lock.lock()
        let cancelled = swiftTaskCancelled
        let finalResponse = response ?? task.response
        let data = buffer
        lock.unlock()
        if let error {
            if cancelled, (error as? URLError)?.code == .cancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(error))
            }
        } else if let finalResponse {
            finish(.success((data, finalResponse)))
        } else {
            finish(.failure(URLError(.badServerResponse)))
        }
        lock.lock()
        selfRetain = nil
        lock.unlock()
    }
}

extension URLSession {
    /// Loads an HTTP response through a data-task delegate and
    /// enforces `HttpResponseCapPolicy` on both the declared
    /// `Content-Length` (rejected on headers alone, before any
    /// body byte is read) and the streamed payload, cancelling
    /// the task the moment the effective cap is exceeded.
    /// Never silently truncates.
    func boundedData(
        for request: URLRequest,
        delegate: (any URLSessionTaskDelegate)? = nil,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (Data, URLResponse) {
        try HttpResponseCapPolicy.validate(maxResponseBytes: maxResponseBytes)
        let collector = BoundedDataDelegate(
            maxResponseBytes: maxResponseBytes,
            taskDelegate: delegate,
            sessionDelegate: self.delegate
        )
        #if canImport(FoundationNetworking)
            // Linux has no per-task delegate; run on a derived
            // session sharing this session's configuration
            // (protocol classes included), as CachingHttp does.
            let streamingSession = URLSession(
                configuration: configuration,
                delegate: collector,
                delegateQueue: nil
            )
            let task = streamingSession.dataTask(with: request)
        #else
            let task = dataTask(with: request)
            task.delegate = collector
        #endif
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(Data, URLResponse), Error>) in
                collector.start(continuation: continuation)
                collector.startWatchdog(task: task)
                task.resume()
                #if canImport(FoundationNetworking)
                    streamingSession.finishTasksAndInvalidate()
                #endif
            }
        } onCancel: {
            collector.markSwiftTaskCancelled()
            task.cancel()
        }
    }

    /// Convenience overload of `boundedData(for:maxResponseBytes:)` for a plain URL.
    func boundedData(
        from url: URL,
        maxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) async throws -> (Data, URLResponse) {
        try await boundedData(
            for: URLRequest(url: url),
            maxResponseBytes: maxResponseBytes
        )
    }
}

/// Per-request HTTP deadline accounting (mirror cycle 746;
/// Android 16c53341 `UrlConnectionHttp`): the deadline
/// starts before dispatch, so time spent queueing --
/// endpoint validation, cache lookup, request building,
/// pool/session queueing -- counts against the caller's
/// budget instead of silently extending it. A request
/// whose budget is already spent at dispatch fails with
/// `URLError.timedOut` and never reaches the network.
/// A nil or non-positive interval means no deadline
/// (Android `timeoutMs <= 0` -> unbounded). Elapsed time
/// is clamped at zero so a backwards clock sample can
/// never extend the budget past the caller's interval.
///
/// iOS parameters: `URLRequest.timeoutInterval` is an
/// idle-gap timeout owned by URLSession, not a total
/// transfer deadline; shrinking it by the pre-dispatch
/// elapsed time makes queueing count toward that budget.
/// The eager half of the Android change (TLS factory
/// resolved at construction) is already the iOS shape:
/// `CachingHttp` builds its `URLSession` and redirect
/// delegate in `init`, never per request.
enum HttpDeadlinePolicy {
    static func remainingInterval(
        timeoutInterval: TimeInterval?,
        startedAt: TimeInterval,
        now: TimeInterval
    ) throws -> TimeInterval? {
        guard let timeoutInterval, timeoutInterval > 0 else {
            return nil
        }
        let elapsed = max(0, now - startedAt)
        let remaining = timeoutInterval - elapsed
        guard remaining > 0 else {
            throw URLError(.timedOut)
        }
        return remaining
    }
}

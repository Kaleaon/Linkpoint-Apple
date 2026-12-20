// Linkpoint for iOS — pure-Swift policy for in-app AVPlayer parcel video
// playback and parcel media routing into SharedMediaSheetView.
//
// Kept free of UIKit / AVFoundation / WebKit imports so `LinkpointCore`
// compiles cleanly under `swift test` on Linux and macOS.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Distinguishes direct video streams playable natively in `AVPlayer` from
/// general HTTPS web pages opened in `SharedMediaSheetView`.
public enum ParcelMediaContentKind: Equatable, Hashable, Sendable {
    case directVideo
    case webPage

    private static let directVideoExtensions: Set<String> = [
        "m3u8",
        "mp4",
        "m4v",
        "mov",
    ]

    private static let directVideoMimePrefixes: [String] = [
        "video/",
    ]

    private static let directVideoMimeTypes: Set<String> = [
        "application/vnd.apple.mpegurl",
        "application/x-mpegurl",
    ]

    /// Classifies a validated parcel media URL (and optional MIME type hint)
    /// into a native `AVPlayer` video stream vs an in-app web page.
    public static func classify(url: URL, mimeType: String? = nil) -> ParcelMediaContentKind {
        if let rawMime = mimeType?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
            !rawMime.isEmpty {
            let baseMime = rawMime.split(separator: ";").first.map(String.init) ?? rawMime
            if directVideoMimeTypes.contains(baseMime)
                || directVideoMimePrefixes.contains(where: { baseMime.hasPrefix($0) }) {
                return .directVideo
            }
        }

        let pathExtension = url.pathExtension.lowercased()
        if directVideoExtensions.contains(pathExtension) {
            return .directVideo
        }

        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let queryItems = components.queryItems {
            for item in queryItems {
                let value = (item.value ?? "").lowercased()
                if value == "m3u8" || value == "hls" || value == "mp4" || value == "m4v" || value == "mov" {
                    return .directVideo
                }
            }
        }

        return .webPage
    }
}

/// Pure-Swift target model representing an active in-app `AVPlayer` parcel video session.
public struct ParcelVideoTarget: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let url: URL
    public let verifiedHost: String

    public init(
        id: UUID = UUID(),
        title: String,
        url: URL,
        verifiedHost: String
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.verifiedHost = verifiedHost
    }
}

/// Pure-Swift volume and mute coordination for in-app parcel video playback
/// driven by `SoundAudioSettings` and `MediaAudioState`.
enum ParcelVideoAudioPolicy {
    /// Computes the effective `AVPlayer.volume` in `[0.0, 1.0]` for parcel video.
    /// Respects master mute (`SoundAudioSettings.mainMuted`), per-player mute,
    /// `mainVolume`, `parcelStreamVolume`, and `MediaAudioState.volumeScale`.
    static func effectiveVolume(
        settings: SoundAudioSettings,
        mediaState: MediaAudioState,
        isVideoMuted: Bool
    ) -> Float {
        let clamped = settings.clamped()
        if clamped.mainMuted || isVideoMuted {
            return 0.0
        }
        let raw = Float(Double(clamped.mainVolume * clamped.parcelStreamVolume) * mediaState.volumeScale)
        guard raw.isFinite else { return 0.0 }
        return min(max(raw, 0.0), 1.0)
    }

    /// True when parcel video audio should be muted (either by master mute,
    /// per-player mute, or paused audio-focus state).
    static func isEffectivelyMuted(
        settings: SoundAudioSettings,
        mediaState: MediaAudioState,
        isVideoMuted: Bool
    ) -> Bool {
        effectiveVolume(
            settings: settings,
            mediaState: mediaState,
            isVideoMuted: isVideoMuted
        ) <= 0.0
    }
}

/// Builds a single-face `ObjectMediaSnapshot` for a validated parcel web URL so
/// `ParcelInfoView` can reuse `SharedMediaSheetView` (isolated per-grid `WKWebView`).
public enum ParcelMediaSnapshotBuilder {
    public static func snapshot(
        title: String,
        url: URL,
        objectId: UUID = UUID()
    ) -> ObjectMediaSnapshot {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = trimmedTitle.isEmpty ? "Parcel Media" : trimmedTitle
        let face = ObjectMediaFace(
            faceIndex: 0,
            currentUrl: url.absoluteString,
            homeUrl: url.absoluteString,
            autoPlay: false,
            controls: .standard
        )
        return ObjectMediaSnapshot(
            objectId: objectId,
            localId: 0,
            objectName: displayTitle,
            faces: [face]
        )
    }
}

/// Errors raised when a parcel video URL, redirect hop, or HLS manifest entry
/// violates `EndpointSecurityPolicy`, user `blockedDomains`, or size limits.
public enum ParcelVideoValidationError: Error, LocalizedError, Equatable, Sendable {
    case invalidUrl(String)
    case insecureScheme(String)
    case embeddedUserinfo
    case disallowedEndpoint(String)
    case blockedDomain(host: String)
    case tooManyRedirects(max: Int)
    case redirectBlocked(String)
    case invalidPlaylist(String)
    case playlistTooLarge(maxBytes: Int)
    case networkError(String)

    public var message: String {
        switch self {
        case .invalidUrl(let detail):
            return detail
        case .insecureScheme(let scheme):
            return "Parcel video requires HTTPS; blocked '\(scheme)://' URL."
        case .embeddedUserinfo:
            return "Blocked parcel video URL containing embedded credentials (userinfo)."
        case .disallowedEndpoint(let detail):
            return detail
        case .blockedDomain(let host):
            return "Blocked media domain '\(host)' in Sound & Media settings."
        case .tooManyRedirects(let max):
            return "Blocked parcel video after exceeding \(max) HTTP redirects."
        case .redirectBlocked(let detail):
            return detail
        case .invalidPlaylist(let detail):
            return detail
        case .playlistTooLarge(let maxBytes):
            return "Blocked HLS playlist exceeding maximum size (\(HttpResponseCapPolicy.formatByteLimit(maxBytes)))."
        case .networkError(let detail):
            return detail
        }
    }

    public var errorDescription: String? {
        message
    }
}

/// Pure-Swift validator and HLS manifest rewriter enforcing `EndpointSecurityPolicy`
/// (HTTPS-only, public hosts under `.publicOnly`, max 5 redirects, no userinfo)
/// and `SharedMediaDomainMatcher` against `blockedDomains` on every redirect hop
/// and every sub-resource URI inside `.m3u8` playlists.
public enum ParcelVideoUrlGuard {
    /// Custom URL scheme used to route `AVURLAsset` fetches through
    /// `AVAssetResourceLoaderDelegate` so AVFoundation never bypasses policy.
    public static let customScheme = "linkpoint-parcel-video"

    /// Maximum allowed size for an HLS `.m3u8` playlist download (1 MiB).
    public static let maxPlaylistBytes: Int = HttpResponseCapPolicy.maxGridMetadataBytes

    private static let hlsMimeTypes: Set<String> = [
        "application/vnd.apple.mpegurl",
        "application/x-mpegurl",
        "audio/mpegurl",
        "audio/x-mpegurl",
    ]

    /// Converts a validated `https://` URL to the custom scheme intercepted by
    /// `AVAssetResourceLoaderDelegate`. Returns `nil` for non-HTTPS URLs.
    public static func customSchemeUrl(for httpsUrl: URL) -> URL? {
        guard httpsUrl.scheme?.lowercased() == "https",
              var components = URLComponents(url: httpsUrl, resolvingAgainstBaseURL: true) else {
            return nil
        }
        components.scheme = customScheme
        return components.url
    }

    /// Restores the original `https://` URL from a custom-scheme `AVURLAsset` URL.
    public static func httpsUrl(from customUrl: URL) -> URL? {
        guard customUrl.scheme?.lowercased() == customScheme,
              var components = URLComponents(url: customUrl, resolvingAgainstBaseURL: true) else {
            return nil
        }
        components.scheme = "https"
        return components.url
    }

    /// Validates a parcel video URL (initial target, redirect target, or HLS entry):
    /// enforces HTTPS-only, no userinfo, `EndpointSecurityPolicy`, and `blockedDomains`.
    @discardableResult
    public static func validateMediaUrl(
        _ rawUrl: String,
        policy: EndpointSecurityPolicy,
        blockedDomains: [String]
    ) throws -> (url: URL, host: String) {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ParcelVideoValidationError.invalidUrl("Parcel video URL is empty.")
        }

        if let components = URLComponents(string: trimmed) {
            if components.user != nil || components.password != nil {
                throw ParcelVideoValidationError.embeddedUserinfo
            }
            if let scheme = components.scheme?.lowercased(), scheme != "https" {
                throw ParcelVideoValidationError.insecureScheme(scheme)
            }
        }

        let parsed: URL
        do {
            parsed = try EndpointSecurityPolicy.parseHttpUrl(trimmed)
        } catch let error as EndpointBlockedError {
            if error.message.lowercased().contains("userinfo") {
                throw ParcelVideoValidationError.embeddedUserinfo
            }
            throw ParcelVideoValidationError.invalidUrl(error.message)
        }

        guard let scheme = parsed.scheme?.lowercased(), scheme == "https" else {
            throw ParcelVideoValidationError.insecureScheme(parsed.scheme?.lowercased() ?? "unknown")
        }

        let validated: URL
        do {
            validated = try policy.validateUrl(parsed.absoluteString)
        } catch let error as EndpointBlockedError {
            throw ParcelVideoValidationError.disallowedEndpoint(error.message)
        }

        let host = EndpointSecurityPolicy.normalizedHost(validated.host ?? "")
        guard !host.isEmpty else {
            throw ParcelVideoValidationError.invalidUrl("Parcel video URL is missing a host.")
        }

        if blockedDomains.contains(where: { SharedMediaDomainMatcher.matches(url: validated, pattern: $0) }) {
            throw ParcelVideoValidationError.blockedDomain(host: host)
        }

        return (url: validated, host: host)
    }

    /// Validates a single HTTP redirect hop against `EndpointSecurityPolicy`
    /// (max 5 redirects, no HTTPS-to-HTTP downgrade, no userinfo, public-only host rules)
    /// and `blockedDomains`.
    fileprivate static func validateRedirectHop(
        status: Int,
        method: String,
        current: URL,
        location: String,
        redirectsSoFar: Int,
        policy: EndpointSecurityPolicy,
        blockedDomains: [String]
    ) throws -> EndpointSecurityPolicy.RedirectDecision {
        guard redirectsSoFar < EndpointSecurityPolicy.maxRedirects else {
            throw ParcelVideoValidationError.tooManyRedirects(max: EndpointSecurityPolicy.maxRedirects)
        }

        let decision: EndpointSecurityPolicy.RedirectDecision
        do {
            decision = try policy.redirectDecision(
                status: status,
                method: method,
                current: current,
                location: location,
                redirectsSoFar: redirectsSoFar
            )
        } catch let error as EndpointBlockedError {
            throw ParcelVideoValidationError.redirectBlocked(error.message)
        }

        _ = try validateMediaUrl(
            decision.nextUrl.absoluteString,
            policy: policy,
            blockedDomains: blockedDomains
        )
        return decision
    }

    /// Returns `true` when the URL, response Content-Type, or payload prefix
    /// indicates an HLS `.m3u8` / `#EXTM3U` playlist.
    public static func isHlsManifest(
        url: URL,
        contentType: String? = nil,
        data: Data? = nil
    ) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "m3u8" || ext == "m3u" {
            return true
        }
        if let rawMime = contentType?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
            !rawMime.isEmpty {
            let baseMime = rawMime.split(separator: ";").first.map(String.init) ?? rawMime
            if hlsMimeTypes.contains(baseMime) {
                return true
            }
        }
        if let data, !data.isEmpty {
            let prefixBytes = data.prefix(64)
            if var prefixText = String(data: prefixBytes, encoding: .utf8) {
                if prefixText.hasPrefix("\u{FEFF}") {
                    prefixText.removeFirst()
                }
                if prefixText.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U") {
                    return true
                }
            }
        }
        return false
    }

    /// Validates every URI inside an HLS `.m3u8` playlist (including `#EXT-X-KEY`,
    /// `#EXT-X-MAP`, `#EXT-X-MEDIA`, `#EXT-X-I-FRAME-STREAM-INF`, `#EXT-X-SESSION-KEY`,
    /// `#EXT-X-PART`, `#EXT-X-PRELOAD-HINT`, `#EXT-X-RENDITION-REPORT`, variant playlists,
    /// and media segments) resolved against `baseUrl`.
    /// When `rewriteToCustomScheme` is `true`, rewrites each validated URI to
    /// `linkpoint-parcel-video://` so `AVURLAsset` routes secondary fetches back
    /// through `AVAssetResourceLoaderDelegate`.
    public static func validateAndRewriteHlsManifest(
        _ manifestText: String,
        baseUrl: URL,
        policy: EndpointSecurityPolicy,
        blockedDomains: [String],
        rewriteToCustomScheme: Bool = true
    ) throws -> String {
        guard manifestText.utf8.count <= maxPlaylistBytes else {
            throw ParcelVideoValidationError.playlistTooLarge(maxBytes: maxPlaylistBytes)
        }
        _ = try validateMediaUrl(
            baseUrl.absoluteString,
            policy: policy,
            blockedDomains: blockedDomains
        )

        let normalizedText = manifestText.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedText.split(separator: "\n", omittingEmptySubsequences: false)
        var rewrittenLines: [String] = []
        rewrittenLines.reserveCapacity(lines.count)

        for rawLine in lines {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                rewrittenLines.append(line)
                continue
            }
            if trimmed.hasPrefix("#") {
                if trimmed.hasPrefix("#EXT-X-") {
                    let updated = try validateAndRewriteTagLine(
                        line,
                        baseUrl: baseUrl,
                        policy: policy,
                        blockedDomains: blockedDomains,
                        rewriteToCustomScheme: rewriteToCustomScheme
                    )
                    rewrittenLines.append(updated)
                } else {
                    rewrittenLines.append(line)
                }
                continue
            }

            let validated = try resolveAndValidatePlaylistUri(
                trimmed,
                baseUrl: baseUrl,
                policy: policy,
                blockedDomains: blockedDomains
            )
            if rewriteToCustomScheme {
                guard let customUrl = customSchemeUrl(for: validated) else {
                    throw ParcelVideoValidationError.invalidPlaylist("Unable to rewrite HLS URI to custom scheme.")
                }
                rewrittenLines.append(customUrl.absoluteString)
            } else {
                rewrittenLines.append(validated.absoluteString)
            }
        }

        return rewrittenLines.joined(separator: "\n")
    }

    private static func resolveAndValidatePlaylistUri(
        _ rawUri: String,
        baseUrl: URL,
        policy: EndpointSecurityPolicy,
        blockedDomains: [String]
    ) throws -> URL {
        let trimmed = rawUri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ParcelVideoValidationError.invalidPlaylist("HLS playlist contains an empty URI.")
        }
        guard let resolved = URL(string: trimmed, relativeTo: baseUrl)?.absoluteURL else {
            throw ParcelVideoValidationError.invalidPlaylist("HLS playlist contains a malformed URI.")
        }
        let result = try validateMediaUrl(
            resolved.absoluteString,
            policy: policy,
            blockedDomains: blockedDomains
        )
        return result.url
    }

    private static func validateAndRewriteTagLine(
        _ line: String,
        baseUrl: URL,
        policy: EndpointSecurityPolicy,
        blockedDomains: [String],
        rewriteToCustomScheme: Bool
    ) throws -> String {
        guard let colonIndex = line.firstIndex(of: ":") else {
            return line
        }
        let prefix = line[...colonIndex]
        let attrStart = line.index(after: colonIndex)
        let attrSlice = line[attrStart...]
        guard !attrSlice.isEmpty else {
            return line
        }

        var output = String(prefix)
        var index = attrSlice.startIndex

        while index < attrSlice.endIndex {
            // Preserve leading spaces before attribute key
            while index < attrSlice.endIndex, attrSlice[index] == " " || attrSlice[index] == "\t" {
                output.append(attrSlice[index])
                index = attrSlice.index(after: index)
            }
            let keyStart = index
            while index < attrSlice.endIndex, attrSlice[index] != "=", attrSlice[index] != "," {
                index = attrSlice.index(after: index)
            }
            let key = String(attrSlice[keyStart ..< index])
            output.append(key)

            guard index < attrSlice.endIndex else {
                break
            }
            if attrSlice[index] == "," {
                output.append(",")
                index = attrSlice.index(after: index)
                continue
            }

            // Consume '='
            output.append("=")
            index = attrSlice.index(after: index)

            let normalizedKey = key.trimmingCharacters(in: .whitespaces).uppercased()
            if index < attrSlice.endIndex, attrSlice[index] == "\"" {
                // Quoted attribute value
                let quoteOpen = index
                index = attrSlice.index(after: index)
                let valueStart = index
                while index < attrSlice.endIndex, attrSlice[index] != "\"" {
                    index = attrSlice.index(after: index)
                }
                guard index < attrSlice.endIndex else {
                    if normalizedKey == "URI" {
                        throw ParcelVideoValidationError.invalidPlaylist("HLS tag has an unterminated URI attribute.")
                    }
                    output.append(String(attrSlice[quoteOpen...]))
                    break
                }
                let rawValue = String(attrSlice[valueStart ..< index])
                index = attrSlice.index(after: index) // consume closing quote

                if normalizedKey == "URI" {
                    let validated = try resolveAndValidatePlaylistUri(
                        rawValue,
                        baseUrl: baseUrl,
                        policy: policy,
                        blockedDomains: blockedDomains
                    )
                    let finalValue: String
                    if rewriteToCustomScheme {
                        guard let customUrl = customSchemeUrl(for: validated) else {
                            throw ParcelVideoValidationError.invalidPlaylist(
                                "Unable to rewrite HLS tag URI to custom scheme."
                            )
                        }
                        finalValue = customUrl.absoluteString
                    } else {
                        finalValue = validated.absoluteString
                    }
                    output.append("\"")
                    output.append(finalValue)
                    output.append("\"")
                } else {
                    output.append("\"")
                    output.append(rawValue)
                    output.append("\"")
                }
            } else {
                // Unquoted attribute value
                let valueStart = index
                while index < attrSlice.endIndex, attrSlice[index] != "," {
                    index = attrSlice.index(after: index)
                }
                let rawValue = String(attrSlice[valueStart ..< index])
                if normalizedKey == "URI" {
                    throw ParcelVideoValidationError.invalidPlaylist("HLS tag URI attribute must be a quoted string.")
                }
                output.append(rawValue)
            }

            if index < attrSlice.endIndex, attrSlice[index] == "," {
                output.append(",")
                index = attrSlice.index(after: index)
            }
        }

        return output
    }
}

/// `URLSessionTaskDelegate` enforcing `ParcelVideoUrlGuard.validateRedirectHop`
/// (both `EndpointSecurityPolicy` and user `blockedDomains`) on every redirect hop.
/// Captures the exact `ParcelVideoValidationError` when a hop is blocked so callers
/// fail closed instead of accepting an unfollowed `3xx` response.
public final class ParcelVideoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public let policy: EndpointSecurityPolicy
    public let blockedDomains: [String]

    private let lock = NSLock()
    private var redirectCounts: [Int: Int] = [:]
    private var blockedErrorValue: ParcelVideoValidationError?
    private var lastValidatedUrlValue: URL?

    private static let sensitiveHeaderNames: Set<String> = [
        "authorization",
        "cookie",
        "proxy-authorization",
    ]

    private static let bodyHeaderNames: Set<String> = [
        "content-length",
        "content-type",
        "transfer-encoding",
    ]

    public init(
        policy: EndpointSecurityPolicy = .publicOnly,
        blockedDomains: [String] = []
    ) {
        self.policy = policy
        self.blockedDomains = blockedDomains
        super.init()
    }

    public var lastBlockedError: ParcelVideoValidationError? {
        lock.lock()
        defer { lock.unlock() }
        return blockedErrorValue
    }

    public var lastValidatedUrl: URL? {
        lock.lock()
        defer { lock.unlock() }
        return lastValidatedUrlValue
    }

    /// Pure redirect-resolution helper used by `URLSessionTaskDelegate`.
    /// Returns a sanitized `URLRequest` when permitted, or `nil` when blocked.
    private func resolveRedirect(
        taskIdentifier: Int,
        response: HTTPURLResponse,
        originalRequest: URLRequest?,
        newRequest: URLRequest
    ) -> URLRequest? {
        guard let currentURL = response.url ?? originalRequest?.url else {
            recordBlocked(.redirectBlocked("Blocked redirect with missing source URL."), taskIdentifier: taskIdentifier)
            return nil
        }
        let method = originalRequest?.httpMethod ?? newRequest.httpMethod ?? "GET"
        let location = Self.extractLocationHeader(from: response) ?? newRequest.url?.absoluteString ?? ""

        lock.lock()
        let redirectsSoFar = redirectCounts[taskIdentifier, default: 0]
        lock.unlock()

        do {
            let decision = try ParcelVideoUrlGuard.validateRedirectHop(
                status: response.statusCode,
                method: method,
                current: currentURL,
                location: location,
                redirectsSoFar: redirectsSoFar,
                policy: policy,
                blockedDomains: blockedDomains
            )
            lock.lock()
            redirectCounts[taskIdentifier] = redirectsSoFar + 1
            lastValidatedUrlValue = decision.nextUrl
            lock.unlock()

            var sanitized = newRequest
            sanitized.url = decision.nextUrl
            sanitized.httpMethod = decision.nextMethod
            if decision.dropBody {
                sanitized.httpBody = nil
                sanitized.httpBodyStream = nil
                Self.stripHeaders(Self.bodyHeaderNames, from: &sanitized)
            }
            if decision.stripSensitiveHeaders {
                Self.stripHeaders(Self.sensitiveHeaderNames, from: &sanitized)
            }
            return sanitized
        } catch let error as ParcelVideoValidationError {
            recordBlocked(error, taskIdentifier: taskIdentifier)
            return nil
        } catch {
            recordBlocked(.redirectBlocked(error.localizedDescription), taskIdentifier: taskIdentifier)
            return nil
        }
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let next = resolveRedirect(
            taskIdentifier: task.taskIdentifier,
            response: response,
            originalRequest: task.currentRequest ?? task.originalRequest,
            newRequest: request
        )
        completionHandler(next)
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        lock.lock()
        redirectCounts.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
    }

    private func recordBlocked(_ error: ParcelVideoValidationError, taskIdentifier: Int) {
        lock.lock()
        blockedErrorValue = error
        redirectCounts.removeValue(forKey: taskIdentifier)
        lock.unlock()
    }

    private static func extractLocationHeader(from response: HTTPURLResponse) -> String? {
        for (rawKey, rawValue) in response.allHeaderFields {
            if let key = rawKey as? String, key.lowercased() == "location" {
                return rawValue as? String ?? String(describing: rawValue)
            }
        }
        return nil
    }

    private static func stripHeaders(_ lowercasedNames: Set<String>, from request: inout URLRequest) {
        guard let existing = request.allHTTPHeaderFields, !existing.isEmpty else { return }
        for key in existing.keys where lowercasedNames.contains(key.lowercased()) {
            request.setValue(nil, forHTTPHeaderField: key)
        }
    }
}

/// Verified final endpoint returned by `ParcelVideoPreflightResolver`.
public struct ParcelVideoPreflightResult: Equatable, Sendable {
    public let finalUrl: URL
    public let verifiedHost: String
    public let contentType: String?
    public let contentLength: Int64?

    public init(
        finalUrl: URL,
        verifiedHost: String,
        contentType: String? = nil,
        contentLength: Int64? = nil
    ) {
        self.finalUrl = finalUrl
        self.verifiedHost = verifiedHost
        self.contentType = contentType
        self.contentLength = contentLength
    }
}

/// Resolves initial HTTP redirects for a parcel video URL using an ephemeral
/// `EndpointPolicySessionFactory` session with a bounded `HEAD` (or `Range: bytes=0-0`
/// fallback) probe so `ParcelVideoPlayerSheetView` displays the true final verified host
/// and blocks disallowed redirect targets before playback begins.
public enum ParcelVideoPreflightResolver {
    private static let headFallbackStatuses: Set<Int> = [403, 405, 501]

    public static func resolve(
        url: URL,
        policy: EndpointSecurityPolicy,
        blockedDomains: [String],
        session: URLSession? = nil
    ) async throws -> ParcelVideoPreflightResult {
        let initial = try ParcelVideoUrlGuard.validateMediaUrl(
            url.absoluteString,
            policy: policy,
            blockedDomains: blockedDomains
        )

        let ownedSession: URLSession?
        let activeSession: URLSession
        if let session {
            ownedSession = nil
            activeSession = session
        } else {
            let created = EndpointPolicySessionFactory.makeSession(
                policy: policy,
                timeoutIntervalForRequest: 15,
                timeoutIntervalForResource: 30
            )
            ownedSession = created
            activeSession = created
        }
        defer {
            ownedSession?.invalidateAndCancel()
        }

        let headResult = try await executeProbe(
            url: initial.url,
            method: "HEAD",
            rangeHeader: nil,
            policy: policy,
            blockedDomains: blockedDomains,
            session: activeSession
        )

        if let status = headResult.statusCode, headFallbackStatuses.contains(status) {
            let rangeResult = try await executeProbe(
                url: initial.url,
                method: "GET",
                rangeHeader: "bytes=0-0",
                policy: policy,
                blockedDomains: blockedDomains,
                session: activeSession
            )
            return rangeResult.preflight
        }

        return headResult.preflight
    }

    private struct ProbeOutcome {
        let preflight: ParcelVideoPreflightResult
        let statusCode: Int?
    }

    private static func executeProbe(
        url: URL,
        method: String,
        rangeHeader: String?,
        policy: EndpointSecurityPolicy,
        blockedDomains: [String],
        session: URLSession
    ) async throws -> ProbeOutcome {
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let rangeHeader {
            request.setValue(rangeHeader, forHTTPHeaderField: "Range")
        }

        let redirectDelegate = ParcelVideoRedirectDelegate(
            policy: policy,
            blockedDomains: blockedDomains
        )

        do {
            let (_, response) = try await session.boundedData(
                for: request,
                delegate: redirectDelegate,
                maxResponseBytes: HttpResponseCapPolicy.maxErrorResponseBytes
            )

            if let blockedError = redirectDelegate.lastBlockedError {
                throw blockedError
            }

            let httpResponse = response as? HTTPURLResponse
            if let status = httpResponse?.statusCode,
               EndpointSecurityPolicy.redirectStatuses.contains(status) {
                throw ParcelVideoValidationError.redirectBlocked(
                    "HTTP redirect (status \(status)) was blocked by endpoint security policy."
                )
            }

            let candidateUrl = httpResponse?.url ?? redirectDelegate.lastValidatedUrl ?? url
            let verified = try ParcelVideoUrlGuard.validateMediaUrl(
                candidateUrl.absoluteString,
                policy: policy,
                blockedDomains: blockedDomains
            )
            let expectedLength = httpResponse?.expectedContentLength ?? -1
            return ProbeOutcome(
                preflight: ParcelVideoPreflightResult(
                    finalUrl: verified.url,
                    verifiedHost: verified.host,
                    contentType: httpResponse?.mimeType,
                    contentLength: expectedLength >= 0 ? expectedLength : nil
                ),
                statusCode: httpResponse?.statusCode
            )
        } catch let error as ParcelVideoValidationError {
            throw error
        } catch let capError as HttpResponseCapError {
            if let blockedError = redirectDelegate.lastBlockedError {
                throw blockedError
            }
            // If a server ignored Range: bytes=0-0 on a large video file after passing
            // all redirect checks, keep the last validated URL for guarded AVURLAsset playback.
            if method == "GET", rangeHeader != nil {
                let candidateUrl = redirectDelegate.lastValidatedUrl ?? url
                let verified = try ParcelVideoUrlGuard.validateMediaUrl(
                    candidateUrl.absoluteString,
                    policy: policy,
                    blockedDomains: blockedDomains
                )
                return ProbeOutcome(
                    preflight: ParcelVideoPreflightResult(
                        finalUrl: verified.url,
                        verifiedHost: verified.host,
                        contentType: nil,
                        contentLength: nil
                    ),
                    statusCode: nil
                )
            }
            throw ParcelVideoValidationError.networkError(
                capError.tooLarge?.message ?? capError.localizedDescription
            )
        } catch {
            if let blockedError = redirectDelegate.lastBlockedError {
                throw blockedError
            }
            throw ParcelVideoValidationError.networkError(error.localizedDescription)
        }
    }
}

/// Pure-Swift resolution outcome for launching parcel media from either
/// `ParcelInfoView` or an in-world click action in `WorldViewportHostView`.
public enum ParcelMediaLaunchDecision: Equatable, Sendable {
    case directVideo(ParcelVideoTarget)
    case webPage(ObjectMediaSnapshot)
    case blocked(reason: String)
}

/// Pure-Swift launch policy that validates a parcel media URL, classifies it as
/// direct video vs web page, applies blocked-domain and `SharedMediaUrlValidator`
/// checks, and builds the corresponding launch target or error message.
public enum ParcelMediaLaunchPolicy {
    public static func resolve(
        rawUrl: String?,
        parcelDisplayName: String?,
        endpointPolicy: EndpointSecurityPolicy,
        preferences: SharedMediaPreferences
    ) -> ParcelMediaLaunchDecision {
        let validation = ParcelMediaUrlValidation.validate(
            rawUrl,
            policy: endpointPolicy
        )
        switch validation {
        case .allowed(let url, let host):
            switch ParcelMediaContentKind.classify(url: url) {
            case .directVideo:
                let isBlockedHost = preferences.blockedDomains.contains { pattern in
                    SharedMediaDomainMatcher.matches(url: url, pattern: pattern)
                }
                if isBlockedHost {
                    return .blocked(
                        reason: "Blocked media domain '\(host)' in Sound & Media settings."
                    )
                }
                return .directVideo(
                    ParcelVideoTarget(
                        title: parcelDisplayName ?? "Parcel Video",
                        url: url,
                        verifiedHost: host
                    )
                )
            case .webPage:
                let webDecision = SharedMediaUrlValidator.validate(
                    url.absoluteString,
                    face: nil,
                    endpointPolicy: endpointPolicy,
                    preferences: preferences
                )
                switch webDecision {
                case .allowed(let validatedUrl, _):
                    return .webPage(
                        ParcelMediaSnapshotBuilder.snapshot(
                            title: parcelDisplayName ?? "Parcel Media",
                            url: validatedUrl
                        )
                    )
                case .blocked(let reason):
                    return .blocked(reason: reason)
                }
            }
        case .blocked(let reason):
            return .blocked(reason: reason)
        case .empty:
            return .blocked(reason: "No parcel media URL is set for this parcel.")
        }
    }
}

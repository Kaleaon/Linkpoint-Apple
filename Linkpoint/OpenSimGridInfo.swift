// Linkpoint for iOS — OpenSim /get_grid_info autodiscovery, XXE-hardened
// XML parsing, and external account-link resolution.
//
// Enforces:
// - `HttpResponseCapPolicy.maxGridInfoResponseBytes` (1 MiB) on every response.
// - HTTP cache bypass (matching `CachingHttp.isCacheableGet` exclusion).
// - `XmlSupportPolicy.hardenedParser(data:)` (rejects <!DOCTYPE / <!ENTITY,
//   pins shouldResolveExternalEntities = false, returns nil on XXE or HTML).
// - `EndpointSecurityPolicy.validateLoginRedirectTarget(initialUrl:candidateUrl:)`
//   on any `<login>` URI override returned by `/get_grid_info`.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(FoundationXML)
    import FoundationXML
#endif

/// Parsed direct-child fields from an OpenSim `/get_grid_info` `<gridinfo>` XML document.
public struct OpenSimGridInfo: Equatable, Sendable {
    public let gridName: String?
    public let gridNick: String?
    public let loginUrl: String?
    public let welcomeUrl: String?
    public let economyUrl: String?
    public let helpUrl: String?
    public let registerUrl: String?
    public let passwordUrl: String?

    public init(
        gridName: String? = nil,
        gridNick: String? = nil,
        loginUrl: String? = nil,
        welcomeUrl: String? = nil,
        economyUrl: String? = nil,
        helpUrl: String? = nil,
        registerUrl: String? = nil,
        passwordUrl: String? = nil
    ) {
        self.gridName = Self.normalize(gridName)
        self.gridNick = Self.normalize(gridNick)
        self.loginUrl = Self.normalize(loginUrl)
        self.welcomeUrl = Self.normalize(welcomeUrl)
        self.economyUrl = Self.normalize(economyUrl)
        self.helpUrl = Self.normalize(helpUrl)
        self.registerUrl = Self.normalize(registerUrl)
        self.passwordUrl = Self.normalize(passwordUrl)
    }

    private static func normalize(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }
}

/// Validated result of fetching and parsing `/get_grid_info` for a login URI.
public struct OpenSimGridInfoResult: Equatable, Sendable {
    public let info: OpenSimGridInfo
    public let resolvedLoginUrl: String
    public let resolvedGridName: String?

    public init(
        info: OpenSimGridInfo,
        resolvedLoginUrl: String,
        resolvedGridName: String?
    ) {
        self.info = info
        self.resolvedLoginUrl = resolvedLoginUrl
        self.resolvedGridName = resolvedGridName
    }
}

/// Errors produced while building, fetching, parsing, or validating `/get_grid_info`.
public enum OpenSimGridInfoError: Error, Equatable, LocalizedError {
    case invalidLoginURL(String)
    case insecureHTTPNotAllowed(host: String)
    case httpError(statusCode: Int)
    case responseTooLarge(maxBytes: Int)
    case invalidXML
    case unsafeLoginRedirect(String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidLoginURL(let detail):
            return detail
        case .insecureHTTPNotAllowed(let host):
            return "HTTPS is required to fetch grid info from \(host). Enable \"Allow insecure HTTP\" to use an HTTP login URI."
        case .httpError(let statusCode):
            return "The grid server returned HTTP \(statusCode) for /get_grid_info. You can still enter the grid name and login URI manually."
        case .responseTooLarge(let maxBytes):
            return "The grid info response exceeded the maximum supported size (\(HttpResponseCapPolicy.formatByteLimit(maxBytes)))."
        case .invalidXML:
            return "The server did not return valid OpenSim grid info XML. You can still enter the grid name and login URI manually."
        case .unsafeLoginRedirect(let detail):
            return "Rejected unsafe login URI from grid info: \(detail)"
        case .networkError(let detail):
            return "Could not fetch grid info: \(detail)"
        }
    }
}

/// XXE-hardened parser for OpenSim `/get_grid_info` XML responses.
public enum OpenSimGridInfoParser {
    /// Parses `<gridinfo>` direct child elements via `XmlSupportPolicy.hardenedParser(data:)`.
    /// Returns `nil` on forbidden DOCTYPE/ENTITY declarations, unresolved entities,
    /// malformed XML, non-XML HTML, or any root element other than `<gridinfo>`.
    public static func parse(_ data: Data) -> OpenSimGridInfo? {
        guard !data.isEmpty,
              let parser = XmlSupportPolicy.hardenedParser(data: data)
        else {
            return nil
        }
        let delegate = GridInfoXMLDelegate()
        parser.delegate = delegate
        guard parser.parse(),
              !delegate.failed,
              delegate.sawGridInfoRoot
        else {
            return nil
        }
        return OpenSimGridInfo(
            gridName: delegate.fields["gridname"],
            gridNick: delegate.fields["gridnick"],
            loginUrl: delegate.fields["login"],
            welcomeUrl: delegate.fields["welcome"],
            economyUrl: delegate.fields["economy"],
            helpUrl: delegate.fields["help"],
            registerUrl: delegate.fields["register"],
            passwordUrl: delegate.fields["password"]
        )
    }

    private final class GridInfoXMLDelegate: NSObject, XMLParserDelegate {
        private static let supportedFields: Set<String> = [
            "gridname", "gridnick", "login", "welcome",
            "economy", "help", "register", "password",
        ]

        var sawGridInfoRoot = false
        var failed = false
        var fields: [String: String] = [:]

        private var depth = 0
        private var currentField: String?
        private var currentBuffer = ""

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            let lower = elementName.lowercased()
            if depth == 0 {
                if lower == "gridinfo" {
                    sawGridInfoRoot = true
                } else {
                    failed = true
                    parser.abortParsing()
                    return
                }
            } else if depth == 1, sawGridInfoRoot {
                if Self.supportedFields.contains(lower) {
                    currentField = lower
                    currentBuffer = ""
                } else {
                    currentField = nil
                    currentBuffer = ""
                }
            } else {
                // Direct children only (XmlSupportPolicy contract): ignore nested elements.
                currentField = nil
                currentBuffer = ""
            }
            depth += 1
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if depth == 2, currentField != nil {
                currentBuffer.append(string)
            }
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            if depth == 2, currentField != nil {
                currentBuffer.append(String(decoding: CDATABlock, as: UTF8.self))
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if depth == 2, let field = currentField, elementName.lowercased() == field {
                if fields[field] == nil {
                    let trimmed = currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        fields[field] = trimmed
                    }
                }
                currentField = nil
                currentBuffer = ""
            }
            depth = max(0, depth - 1)
        }

        func parser(_ parser: XMLParser, foundUnresolvedEntityWithName name: String) {
            failed = true
            parser.abortParsing()
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
            failed = true
        }

        func parser(_ parser: XMLParser, validationErrorOccurred validationError: Error) {
            failed = true
        }
    }
}

/// Fetches and validates OpenSim `/get_grid_info` metadata from a login URI.
public enum OpenSimGridInfoClient {
    /// Builds the `/get_grid_info` request URL from a user-supplied login URI.
    ///
    /// Enforces `EndpointSecurityPolicy.parseHttpUrl` (no userinfo, valid host/port,
    /// `http`/`https` only) and requires HTTPS unless the host is loopback or
    /// `allowInsecureHTTP` is explicitly enabled.
    public static func gridInfoURL(
        fromLoginURL rawLoginURL: String,
        allowInsecureHTTP: Bool = false
    ) throws -> URL {
        let trimmed = rawLoginURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw OpenSimGridInfoError.invalidLoginURL("Enter a login URI before fetching grid info.")
        }
        let parsedURL: URL
        do {
            parsedURL = try EndpointSecurityPolicy.parseHttpUrl(trimmed)
        } catch {
            throw OpenSimGridInfoError.invalidLoginURL(
                "Invalid login URI. Enter a valid http:// or https:// login URL."
            )
        }
        let host = parsedURL.host ?? ""
        if parsedURL.scheme?.lowercased() == "http",
           !allowInsecureHTTP,
           !EndpointSecurityPolicy.isLoopbackHost(host) {
            throw OpenSimGridInfoError.insecureHTTPNotAllowed(host: host)
        }

        let resolved: URL
        if parsedURL.path.lowercased().hasSuffix("/get_grid_info") {
            resolved = parsedURL
        } else if let relative = URL(string: "get_grid_info", relativeTo: parsedURL)?.absoluteURL {
            resolved = relative
        } else {
            throw OpenSimGridInfoError.invalidLoginURL("Could not build /get_grid_info URL from login URI.")
        }

        guard var components = URLComponents(url: resolved, resolvingAgainstBaseURL: false) else {
            throw OpenSimGridInfoError.invalidLoginURL("Could not build /get_grid_info URL from login URI.")
        }
        components.query = nil
        components.fragment = nil
        guard let finalURL = components.url else {
            throw OpenSimGridInfoError.invalidLoginURL("Could not build /get_grid_info URL from login URI.")
        }
        return finalURL
    }

    /// Creates a cache-bypassing GET request for `/get_grid_info`.
    public static func makeRequest(
        for gridInfoURL: URL,
        timeoutInterval: TimeInterval = 15
    ) -> URLRequest {
        var request = URLRequest(
            url: gridInfoURL,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: timeoutInterval
        )
        request.httpMethod = "GET"
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/xml, text/xml;q=0.9, */*;q=0.1", forHTTPHeaderField: "Accept")
        return request
    }

    /// Validates a parsed `OpenSimGridInfo` against the initial login URI.
    ///
    /// If `<login>` is present in the grid info, validates it with
    /// `EndpointSecurityPolicy.validateLoginRedirectTarget(initialUrl:candidateUrl:)`.
    public static func validate(
        _ info: OpenSimGridInfo,
        initialLoginURL: String
    ) throws -> OpenSimGridInfoResult {
        let normalizedInitial = CustomGridRecord.normalizeLoginURL(initialLoginURL)
        let resolvedLoginUrl: String
        if let candidateLogin = info.loginUrl, !candidateLogin.isEmpty {
            do {
                let validated = try EndpointSecurityPolicy.validateLoginRedirectTarget(
                    initialUrl: normalizedInitial,
                    candidateUrl: candidateLogin
                )
                resolvedLoginUrl = CustomGridRecord.normalizeLoginURL(validated)
            } catch {
                throw OpenSimGridInfoError.unsafeLoginRedirect(error.localizedDescription)
            }
        } else {
            resolvedLoginUrl = normalizedInitial
        }

        let resolvedName = info.gridName ?? info.gridNick
        return OpenSimGridInfoResult(
            info: info,
            resolvedLoginUrl: resolvedLoginUrl,
            resolvedGridName: resolvedName
        )
    }

    /// Fetches `/get_grid_info`, enforces the 1 MiB response cap and cache bypass,
    /// parses via `XmlSupportPolicy.hardenedParser`, and validates `<login>` overrides.
    public static func fetch(
        loginURL rawLoginURL: String,
        allowInsecureHTTP: Bool = false,
        session: URLSession? = nil,
        timeoutInterval: TimeInterval = 15
    ) async throws -> OpenSimGridInfoResult {
        let infoURL = try gridInfoURL(
            fromLoginURL: rawLoginURL,
            allowInsecureHTTP: allowInsecureHTTP
        )
        let normalizedInitial = CustomGridRecord.normalizeLoginURL(rawLoginURL)
        let request = makeRequest(for: infoURL, timeoutInterval: timeoutInterval)

        let endpointPolicy = EndpointSecurityPolicy.policyForGrid(
            key: "",
            localKey: LocalRegion.gridKey,
            isCustom: true,
            loginUrl: normalizedInitial
        )
        let redirectDelegate = CachingHttp.makeRedirectDelegate(endpointPolicy: endpointPolicy)
        let activeSession: URLSession
        let ownsSession: Bool
        if let session {
            activeSession = session
            ownsSession = false
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            config.urlCache = nil
            activeSession = URLSession(configuration: config)
            ownsSession = true
        }
        defer {
            if ownsSession {
                activeSession.finishTasksAndInvalidate()
            }
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await activeSession.boundedData(
                for: request,
                delegate: redirectDelegate,
                maxResponseBytes: HttpResponseCapPolicy.maxGridInfoResponseBytes
            )
        } catch let capError as HttpResponseCapError {
            switch capError {
            case .declaredLengthExceeds(_, let limit),
                 .bodyExceeds(let limit),
                 .cachedBodyExceeds(_, let limit):
                throw OpenSimGridInfoError.responseTooLarge(maxBytes: limit)
            case .negativeCap, .invalidAccumulation:
                throw OpenSimGridInfoError.responseTooLarge(
                    maxBytes: HttpResponseCapPolicy.maxGridInfoResponseBytes
                )
            }
        } catch let tooLarge as HttpResponseTooLarge {
            throw OpenSimGridInfoError.responseTooLarge(maxBytes: tooLarge.maxBytes)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw OpenSimGridInfoError.networkError(error.localizedDescription)
        }

        if let httpResponse = response as? HTTPURLResponse,
           !(200 ... 299).contains(httpResponse.statusCode) {
            throw OpenSimGridInfoError.httpError(statusCode: httpResponse.statusCode)
        }

        guard let parsed = OpenSimGridInfoParser.parse(data) else {
            throw OpenSimGridInfoError.invalidXML
        }

        return try validate(parsed, initialLoginURL: normalizedInitial)
    }
}

/// Resolves validated external account registration and password recovery URLs
/// for OpenSim custom grids without altering `AccountCreationGate` for Linden grids.
public enum OpenSimAccountLinks {
    public struct ResolvedLinks: Equatable, Sendable {
        public let registerURL: URL?
        public let passwordURL: URL?

        public init(registerURL: URL? = nil, passwordURL: URL? = nil) {
            self.registerURL = registerURL
            self.passwordURL = passwordURL
        }

        public var hasAnyLink: Bool {
            registerURL != nil || passwordURL != nil
        }
    }

    /// Validates an optional external account URL for a custom OpenSim grid.
    /// Allows `https` URLs always; allows `http` URLs only when `allowInsecureHTTP` is `true`.
    /// Rejects non-HTTP(S) schemes, userinfo, missing hosts, and malformed URLs.
    public static func sanitizedExternalURL(
        _ raw: String?,
        allowInsecureHTTP: Bool
    ) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = try? EndpointSecurityPolicy.parseHttpUrl(trimmed),
              let scheme = url.scheme?.lowercased()
        else {
            return nil
        }
        if scheme == "https" {
            return url
        }
        if scheme == "http", allowInsecureHTTP {
            return url
        }
        return nil
    }

    /// Resolves external Create Account and Forgot Password links for a saved custom grid.
    public static func resolve(for record: CustomGridRecord?) -> ResolvedLinks {
        guard let record else {
            return ResolvedLinks()
        }
        return ResolvedLinks(
            registerURL: sanitizedExternalURL(
                record.registerUrl,
                allowInsecureHTTP: record.allowInsecureHTTP
            ),
            passwordURL: sanitizedExternalURL(
                record.passwordUrl,
                allowInsecureHTTP: record.allowInsecureHTTP
            )
        )
    }
}

// MARK: - Grid live status/error kinds (session 1705)

/// Who authored a grid live-status description
/// (Android 3983c2bf GridLiveStatusKind); viewer-
/// authored text is localized via GridSplashLabels,
/// server descriptions pass through verbatim.
public enum GridLiveStatusKind: Equatable, Sendable {
    case server
    case customLocal
    case opensimReachable
    case statusReceived
}

/// Typed viewer-authored grid live-info failure
/// (Android 3983c2bf GridLiveErrorKind); raw
/// exception/server detail passes through verbatim.
public enum GridLiveErrorKind: Equatable, Sendable {
    case infoHttp(statusCode: Int)
    case statusHttp(statusCode: Int)
    case infoUnreachable
    case statusUnreachable
}

/// Android 3983c2bf: localized grid splash live
/// status/error text. The nine shell_grid_splash_*
/// catalog keys are verbatim Android x11
/// (%1$d -> %1$lld); English defaults reproduce the
/// core strings byte-for-byte. Blank, raw-key,
/// control-character, or malformed-placeholder
/// catalog values degrade per-field to English.
/// iOS has no GridSplashPanel/GridLiveInfo surface
/// yet, so this is the typed label seam that surface
/// binds when it lands; nothing is faked as wired.
struct GridSplashLabels: Equatable {
    var checking = "Checking\u{2026}"
    var unavailable = "Unavailable"
    var statusCustomLocal =
        "Custom / local development grid"
    var statusOpensimReachable =
        "OpenSim Grid Info reachable"
    var statusReceived = "Status received"
    var errorInfoHttp = "Grid info returned HTTP %1$lld"
    var errorStatusHttp =
        "Grid status returned HTTP %1$lld"
    var errorInfoUnreachable = "Unable to reach grid info"
    var errorStatusUnreachable =
        "Unable to reach grid status"

    static let english = GridSplashLabels()

    static func localized(
        in locale: Locale
    ) -> GridSplashLabels {
        resolve { $0.localized(in: locale) }
    }

    /// Android localizedGridStatusDescription: server
    /// text verbatim (blank -> nil), viewer-authored
    /// kinds localized, nil kind -> nil.
    func statusDescription(
        kind: GridLiveStatusKind?,
        serverDescription: String
    ) -> String? {
        switch kind {
        case nil:
            return nil
        case .server:
            let trimmed = serverDescription
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            return trimmed.isEmpty ? nil : serverDescription
        case .customLocal:
            return statusCustomLocal
        case .opensimReachable:
            return statusOpensimReachable
        case .statusReceived:
            return statusReceived
        }
    }

    /// Android localizedGridError: typed kinds
    /// localized, untyped raw error verbatim.
    func errorText(
        kind: GridLiveErrorKind?, rawError: String?
    ) -> String? {
        switch kind {
        case nil:
            return rawError
        case .infoHttp(let code):
            return errorInfoHttp.replacingOccurrences(
                of: "%1$lld", with: String(code)
            )
        case .statusHttp(let code):
            return errorStatusHttp.replacingOccurrences(
                of: "%1$lld", with: String(code)
            )
        case .infoUnreachable:
            return errorInfoUnreachable
        case .statusUnreachable:
            return errorStatusUnreachable
        }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> GridSplashLabels {
        typealias K = L10n.Shell.GridSplash
        return GridSplashLabels(
            checking: plain(
                localized(K.checking), key: K.checking
            ) ?? english.checking,
            unavailable: plain(
                localized(K.unavailable),
                key: K.unavailable
            ) ?? english.unavailable,
            statusCustomLocal: plain(
                localized(K.statusCustomLocal),
                key: K.statusCustomLocal
            ) ?? english.statusCustomLocal,
            statusOpensimReachable: plain(
                localized(K.statusOpensimReachable),
                key: K.statusOpensimReachable
            ) ?? english.statusOpensimReachable,
            statusReceived: plain(
                localized(K.statusReceived),
                key: K.statusReceived
            ) ?? english.statusReceived,
            errorInfoHttp: template(
                localized(K.errorInfoHttp),
                key: K.errorInfoHttp
            ) ?? english.errorInfoHttp,
            errorStatusHttp: template(
                localized(K.errorStatusHttp),
                key: K.errorStatusHttp
            ) ?? english.errorStatusHttp,
            errorInfoUnreachable: plain(
                localized(K.errorInfoUnreachable),
                key: K.errorInfoUnreachable
            ) ?? english.errorInfoUnreachable,
            errorStatusUnreachable: plain(
                localized(K.errorStatusUnreachable),
                key: K.errorStatusUnreachable
            ) ?? english.errorStatusUnreachable
        )
    }

    private static func plain(
        _ value: String, key: L10nKey
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String, key: L10nKey
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let parts = trimmed.components(
            separatedBy: "%1$lld"
        )
        guard parts.count == 2,
              trimmed != key.rawValue,
              !parts.joined().contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

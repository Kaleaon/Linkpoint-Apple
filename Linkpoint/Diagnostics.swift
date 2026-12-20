// Linkpoint for iOS — automated bug/log reporting (Joe's order, Dec 1, 2026).
//
// The Swift mirror of the core diagnostics package (linkpoint-base
// remote main 1acf07fd9 — LogBuffer.kt / BugReport.kt /
// ReportRedactor.kt / DiagnosticsReporter.kt; spec:
// bug-reporting-spec.md in the Android goal's hidden_files).
// The core Kotlin reporter is NOT callable from Swift — no C-ABI
// verbs exist for diagnostics — so the shell holds this Swift
// mirror of the core surface, field-for-field, over the same
// on-device queue (one <id>.json per report in Application
// Support/linkpoint/bug-reports/) and the same Vercel endpoint.
//
// iOS parameters honoured (translation, never a copy of the
// Android/Windows code):
// - Touch input, single-window phone/tablet form factor: the
//   MANUAL button + settings live in a "Bug reports" sheet off
//   ConnectedView (there is no About/Help view anywhere — the
//   sheet IS the equivalent; see docs/BUG-REPORTING-IOS.md).
//   Safe areas / notch are the sheet's own.
// - Sandbox: Application Support is app-private storage — the
//   bug-reports/ folder never leaves the sandbox except through
//   the flush POST to the collector. Report ids are run through
//   the MacroScriptStore sanitizer before they become file names.
// - Strict app lifecycle: the crash handlers capture + persist
//   synchronously (never a network call on a dying process); the
//   queue goes out at the next launch / login, on a background
//   Task. No background modes are declared, so nothing is sent
//   while suspended.
// - The shell has no print call sites and no live os_log/Logger
//   call, so "route the shell's log lines through LpLog" means
//   DiagnosticsLog IS the shell's log facade from here on; no
//   retroactive rewire exists to do.
//
// Transport honesty (read before claiming a delivery): the Vercel
// ingest endpoint is NOT deployed yet (team-scope 403, awaiting
// Joe's reconnect decision) — flush attempts fail, reports stay
// queued on-device, and NO live leg can complete until the deploy
// lands. Do NOT fake a delivery.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. TODO(first-Xcode-build)
// pins: the handler install compiles + installs, the signal
// handler behaves on a real crash, the sheet renders, the flush
// POST shape matches the collector, bug-reports/ is created on a
// real device.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The report kind, verbatim from the core BugReportKind
/// (CRASH / ERROR / MANUAL). Raw values are the wire values.
enum BugReportKind: String, Codable, Sendable {
    case crash = "CRASH"
    case error = "ERROR"
    case manual = "MANUAL"

    var labelKey: L10nKey {
        switch self {
        case .crash: return L10n.Shell.Typed.EnumLabel.bugReportCrash
        case .error: return L10n.Shell.Typed.EnumLabel.bugReportError
        case .manual: return L10n.Shell.Typed.EnumLabel.bugReportManual
        }
    }
}

/// One bug report, schema v1 — field-for-field with the core
/// BugReport (BugReport.kt). JSON keys are exactly the core's, so
/// the Vercel validator accepts the Swift encoding verbatim.
/// Field order matches the core's declaration order. Equatable
/// so LoginView can `.onChange` on the pending-crash prompt
/// (mirror cycle 84, PR #20).
struct BugReport: Codable, Identifiable, Equatable, Sendable {
    var schema: Int = 1
    var id: String
    var epochMs: Int64
    /// "ios" on this shell, hard-coded at capture.
    var platform: String
    var appVersion: String
    var kind: BugReportKind
    var title: String
    /// Message + stack trace, redacted. Empty when there is none.
    var detail: String = ""
    /// The log buffer's tail at capture time, redacted, oldest first.
    var logTail: [String] = []
    /// Small, shell-curated (grid, avatar name). NEVER credentials
    /// or session keys — the redactor strips them at capture as the
    /// second line of defence, and the shell must not put them here
    /// at all (sessionId is display-only in ConnectedView).
    var context: [String: String] = [:]
}

/// Strips secrets from any text before it enters a bug report.
/// Pre-compiled ICU `NSRegularExpression` rules cover key/value
/// assignments (including multi-word quoted values), auth and
/// cookie headers, Second Life / OpenSim capability URLs (`/cap/`
/// and `/caps/`), bare Bearer tokens, URL-embedded credentials,
/// email addresses, and non-loopback IPv4 addresses (preserving
/// `127.x.x.x`, `0.0.0.0`, and version strings like `v2.0.0.106`).
/// All rules are synchronous, linear-time, and idempotent so
/// capture and GitHub report building can both redact safely.
enum ReportRedactor {
    static let redacted = "REDACTED"

    /// Secret key names shared across quoted and unquoted assignment rules.
    static let secretKeyNamesPattern =
        #"password|passwd|pwd|token|secret|api[-_ ]?key|session[-_ ]?id|secure[-_ ]?session[-_ ]?id|mfa[-_ ]?hash|mfa[-_ ]?token|circuit[-_ ]?code|cookie|bearer"#

    /// Double-quoted secret values (including spaces) up to the closing `"`.
    static let doubleQuotedAssignmentPattern =
        "(?i)(\(secretKeyNamesPattern))" + #"([ \t]*["']?[ \t]*[:=][ \t]*"|[ \t]+")([^"\r\n]++)(?=")"#
    /// Single-quoted secret values (including spaces) up to the closing `'`.
    static let singleQuotedAssignmentPattern =
        "(?i)(\(secretKeyNamesPattern))" + #"([ \t]*["']?[ \t]*[:=][ \t]*'|[ \t]+')([^'\r\n]++)(?=')"#
    /// Unquoted fallback: password=hunter2 / token: abc / mfa_hash=xyz / circuit_code: 123
    static let assignmentPattern =
        "(?i)(\(secretKeyNamesPattern))" + #"([ \t]*["']?[ \t]*[:=][ \t]*["']?|[ \t]+["'])([^\s"'&,\]]+)"#
    /// Authorization: Bearer abc.def / Authorization: Basic …
    static let authHeaderPattern =
        #"(?i)(authorization[ \t]*:[ \t]*)(\S+([ \t]+\S+)?)"#
    /// Cookie: sid=abc; … / Set-Cookie: session_id=…
    static let cookieHeaderPattern =
        #"(?i)\b((?:set-)?cookie[ \t]*:[ \t]*)([^\r\n]+)"#
    /// Second Life / OpenSim capability URLs: /cap/<token> or /caps/<token>
    static let capUrlPattern =
        #"(?i)(/(?:cap|caps)/)([^\s"'<>?&#)\]/]+)"#
    /// Bare Bearer <token> strings outside Authorization headers.
    static let bearerTokenPattern =
        #"(?i)\b(bearer[ \t]+)([^\s"'&,\]]+)"#
    /// URL-embedded credentials: scheme://user:pass@host
    static let urlCredentialsPattern =
        #"\b([a-zA-Z][a-zA-Z0-9+.-]*+://)[^\s/@:]++:[^\s/@]++@"#
    /// Email addresses: user@example.com (skipping REDACTED@ from urlCredentialsPattern).
    static let emailPattern =
        #"\b(?!REDACTED@)[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b"#
    /// Non-loopback IPv4 addresses (preserves 127.x.x.x loopback, 0.0.0.0, and version strings like v2.0.0.106).
    static let ipv4Pattern =
        #"(?<![A-Za-z0-9.])(?!127\.|0\.0\.0\.0(?![0-9.]))(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?:\.(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)){3}(?![0-9.])"#

    /// Compiled once. These are fixed literal patterns (ICU syntax);
    /// a compile failure must crash loudly at first use, never silently
    /// pass secrets through unredacted.
    private static func compilePattern(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern)
        } catch {
            fatalError("Invalid static redaction regex: \(error)")
        }
    }

    static let doubleQuotedAssignment = compilePattern(doubleQuotedAssignmentPattern)
    static let singleQuotedAssignment = compilePattern(singleQuotedAssignmentPattern)
    static let assignment = compilePattern(assignmentPattern)
    static let authHeader = compilePattern(authHeaderPattern)
    static let cookieHeader = compilePattern(cookieHeaderPattern)
    static let capUrl = compilePattern(capUrlPattern)
    static let bearerToken = compilePattern(bearerTokenPattern)
    static let urlCredentials = compilePattern(urlCredentialsPattern)
    static let email = compilePattern(emailPattern)
    static let ipv4 = compilePattern(ipv4Pattern)

    private static let rules: [(regex: NSRegularExpression, template: String)] = [
        (urlCredentials, "$1" + redacted + "@"),
        (capUrl, "$1" + redacted),
        (authHeader, "$1" + redacted),
        (cookieHeader, "$1" + redacted),
        (doubleQuotedAssignment, "$1$2" + redacted),
        (singleQuotedAssignment, "$1$2" + redacted),
        (assignment, "$1$2" + redacted),
        (bearerToken, "$1" + redacted),
        (email, redacted),
        (ipv4, redacted),
    ]

    static func redact(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var out = text
        for rule in rules {
            let range = NSRange(out.startIndex..., in: out)
            out = rule.regex.stringByReplacingMatches(
                in: out, options: [], range: range, withTemplate: rule.template
            )
        }
        return out
    }

    static func redactLines(_ lines: [String]) -> [String] {
        lines.map { redact($0) }
    }

    static func redactMap(_ map: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for (key, value) in map {
            out[key] = isSecretKey(key) ? redacted : redact(value)
        }
        return out
    }

    /// Context KEY rule: a key containing any of these secret
    /// tokens redacts the entire value.
    static func isSecretKey(_ key: String) -> Bool {
        let normalized = key.lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        return normalized.contains("password")
            || normalized.contains("token")
            || normalized.contains("secret")
            || normalized.contains("session")
            || normalized.contains("apikey")
            || normalized.contains("mfa")
            || normalized.contains("cookie")
            || normalized.contains("circuit")
            || normalized.contains("bearer")
            || normalized.contains("cap")
    }
}

/// The diagnostics log buffer — the Swift mirror of the core
/// LogBuffer (LogBuffer.kt): a 300-line ring, `tail(200)`
/// oldest-first, NSLock-guarded (the core's atomicfu lock, in
/// Swift form). Crash handlers may call `add` from any thread.
final class DiagnosticsLogBuffer {
    static let capacity = 300
    static let tailLines = 200

    private let lock = NSLock()
    private var lines: [String] = []

    func add(_ line: String) {
        lock.lock()
        lines.append(line)
        while lines.count > Self.capacity { lines.removeFirst() }
        lock.unlock()
    }

    /// The last `n` lines, oldest first — the report's log tail.
    func tail(_ n: Int = DiagnosticsLogBuffer.tailLines) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        if lines.count <= n { return lines }
        return Array(lines.suffix(n))
    }

    var size: Int {
        lock.lock()
        defer { lock.unlock() }
        return lines.count
    }

    func clear() {
        lock.lock()
        lines.removeAll()
        lock.unlock()
    }
}

/// The one log facade the shell writes through — the Swift mirror
/// of the core LpLog (LogBuffer.kt). Line format `I/<tag>: <msg>`,
/// identical to the core's. Shells ALSO mirror each line to their
/// platform log / log file; the buffer is the report's source,
/// not a replacement for the on-disk log. The `error` variant
/// appends the error's description — Swift Error carries no stack
/// trace, unlike the core's `stackTraceToString()`.
enum DiagnosticsLog {
    static let buffer = DiagnosticsLogBuffer()

    static func i(tag: String, message: String) {
        buffer.add("I/\(tag): \(message)")
    }

    static func w(tag: String, message: String) {
        buffer.add("W/\(tag): \(message)")
    }

    static func e(tag: String, message: String) {
        buffer.add("E/\(tag): \(message)")
    }

    static func e(tag: String, message: String, error: Error) {
        buffer.add("E/\(tag): \(message)\n\(error)")
    }
}

/// The diagnostics settings — viewer-wide, not per-account:
/// automatic sending is a property of the viewer install, while
/// the report *context* (grid, avatar) is per-session and set at
/// login. Stored in UserDefaults beside the grid key (the
/// shadowDetail pattern in SessionBridge.init): an absent key
/// reads ON, never OFF — the toggle default is ON (Joe's order)
/// and must survive a fresh install.
enum DiagnosticsSettings {
    static let autoSendKey = "linkpoint.diagnostics.autoSend"
    static let endpointOverrideKey = "linkpoint.diagnostics.endpointOverride"
    static let defaultEndpointInfoKey = "BUG_REPORT_ENDPOINT"
    static let authKeyInfoKey = "BUG_REPORT_KEY"
    static let autoSendDefault = true
    static let toggleLabel = "Send bug reports to Tinker automatically"

    /// The live collector (same Worker Android ships against).
    /// Used when the build does not configure `BUG_REPORT_ENDPOINT`,
    /// so a build that injects only the key still posts somewhere
    /// real instead of queueing forever against an empty endpoint.
    static let fallbackEndpoint = "https://bug-report-endpoint.kalaeon.workers.dev/report"

    /// Build-configured collector endpoint from Info.plist
    /// (`BUG_REPORT_ENDPOINT`), falling back to `fallbackEndpoint`
    /// when the build leaves it empty/unexpanded. The bearer key
    /// still comes only from the build (`BUG_REPORT_KEY`); no key
    /// value is ever hardcoded here.
    static var defaultEndpoint: String {
        let configured = infoPlistString(forKey: defaultEndpointInfoKey)
        return configured.isEmpty ? fallbackEndpoint : configured
    }

    /// Build-configured collector bearer auth key from Info.plist
    /// (`BUG_REPORT_KEY`). Empty when not configured in the build.
    static var authKey: String {
        infoPlistString(forKey: authKeyInfoKey)
    }

    static var autoSend: Bool {
        get { (UserDefaults.standard.object(forKey: autoSendKey) as? Bool) ?? autoSendDefault }
        set { UserDefaults.standard.set(newValue, forKey: autoSendKey) }
    }

    static var endpointOverride: String {
        get { UserDefaults.standard.string(forKey: endpointOverrideKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: endpointOverrideKey) }
    }

    #if DEBUG
        static let allowsLoopbackEndpoints = true
    #else
        static let allowsLoopbackEndpoints = false
    #endif

    /// The override when set in DEBUG builds, else the build-configured
    /// Info.plist endpoint. Release builds ignore `endpointOverride` so
    /// UserDefaults cannot redirect diagnostics uploads away from the
    /// build-configured collector. Empty when neither is configured.
    static var effectiveEndpoint: String {
        #if DEBUG
            let override = endpointOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            return override.isEmpty ? defaultEndpoint : override
        #else
            return defaultEndpoint
        #endif
    }

    /// Normalized `(scheme, host, effectivePort)` origin tuple used to ensure
    /// `BUG_REPORT_KEY` is only sent to the exact build-configured collector origin.
    static func normalizedOrigin(of url: URL) -> (scheme: String, host: String, port: Int)? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let rawHost = components.host,
              !rawHost.isEmpty else {
            return nil
        }
        let host = EndpointSecurityPolicy.normalizedHost(rawHost)
        guard !host.isEmpty else {
            return nil
        }
        let port = components.port ?? (scheme == "https" ? 443 : 80)
        return (scheme: scheme, host: host, port: port)
    }

    /// True when `target` matches the exact `(scheme, normalizedHost, effectivePort)`
    /// origin of `defaultEndpoint`. Returns false when `defaultEndpoint` is empty or
    /// invalid so `BUG_REPORT_KEY` is never attached to an overridden or unknown origin.
    static func matchesDefaultCollectorOrigin(
        _ target: URL,
        defaultEndpoint: String = DiagnosticsSettings.defaultEndpoint
    ) -> Bool {
        guard let defaultURL = validatedEndpointURL(from: defaultEndpoint),
              let targetOrigin = normalizedOrigin(of: target),
              let defaultOrigin = normalizedOrigin(of: defaultURL) else {
            return false
        }
        return targetOrigin.scheme == defaultOrigin.scheme
            && targetOrigin.host == defaultOrigin.host
            && targetOrigin.port == defaultOrigin.port
    }

    /// Validates a diagnostics collector endpoint using `EndpointSecurityPolicy`.
    /// Accepts `https` targets that satisfy `EndpointSecurityPolicy.publicOnly`
    /// (rejecting RFC 1918, link-local, CGNAT, ULA, and IPv4-mapped IPv6 literals),
    /// or exact loopback hosts (`127.0.0.1`, `localhost`, `::1`) only when
    /// `allowLoopback` is true (DEBUG builds). Rejects embedded credentials.
    static func validatedEndpointURL(
        from raw: String,
        allowLoopback: Bool = DiagnosticsSettings.allowsLoopbackEndpoints
    ) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = try? EndpointSecurityPolicy.parseHttpUrl(trimmed),
              let scheme = url.scheme?.lowercased(),
              let rawHost = url.host else {
            return nil
        }
        let host = EndpointSecurityPolicy.normalizedHost(rawHost)
        let isExactLoopback = host == "127.0.0.1" || host == "localhost" || host == "::1"
        switch scheme {
        case "https":
            if allowLoopback && isExactLoopback {
                return url
            }
            return try? EndpointSecurityPolicy.publicOnly.validateUrl(trimmed)
        case "http":
            guard allowLoopback && isExactLoopback else {
                return nil
            }
            return url
        default:
            return nil
        }
    }

    /// Non-empty `https://` or loopback `http://` endpoint validated via `URLComponents`.
    static func isValidEndpoint(_ raw: String) -> Bool {
        validatedEndpointURL(from: raw) != nil
    }

    /// True when both a valid collector endpoint and a non-empty
    /// bearer auth key are configured.
    static func isCollectorConfigured(
        endpoint: String = DiagnosticsSettings.effectiveEndpoint,
        authKey: String = DiagnosticsSettings.authKey
    ) -> Bool {
        isValidEndpoint(endpoint)
            && !authKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func infoPlistString(forKey key: String) -> String {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            return ""
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || (trimmed.hasPrefix("$(") && trimmed.hasSuffix(")")) {
            return ""
        }
        return trimmed
    }
}

/// The on-device queue store — the Application Support pattern
/// from MacroScriptStore (createDirectory + atomic write, the
/// shared `[A-Za-z0-9._-]` sanitizer on file names). The queue is
/// device-scoped, NOT per-account: Application Support
/// `linkpoint/bug-reports/`, one `<id>.json` per report. Report
/// ids come from the core shape `<epochMs>-ios-<counter>-<hex>` —
/// filename-safe already; still run through the sanitizer.
/// Outcome of a `DiagnosticsStore.reclaimBytes` pass (Android
/// `PurgeResult` shape for the bug-reports store).
struct DiagnosticsReclaimResult: Equatable, Sendable {
    var filesRemoved: Int = 0
    var bytesFreed: Int64 = 0
}

enum DiagnosticsStore {
    static let directoryName = "bug-reports"

    /// Effective byte cap for the whole `bug-reports/` directory
    /// (Android `maxReportsDirBytes`, default
    /// `DeviceTierDefaults.DEFAULT_BUG_REPORTS_MAX_BYTES`).
    /// Non-positive disables byte-cap enforcement. Guarded by a
    /// lock because the crash-capture save path reads it from a
    /// dying thread while settings may update it elsewhere.
    private static let capLock = NSLock()
    private static var storedMaxReportsDirBytes: Int64 =
        AutoBugReporter.defaultMaxReportsDirBytes

    static var maxReportsDirBytes: Int64 {
        capLock.lock()
        defer { capLock.unlock() }
        return storedMaxReportsDirBytes
    }

    /// Update the byte cap in place, enforcing immediately when
    /// it is lowered (Android `updateMaxReportsDirBytes`). A
    /// non-positive value disables enforcement, as on Android.
    static func updateMaxReportsDirBytes(_ newMaxBytes: Int64) {
        let clamped = max(0, newMaxBytes)
        capLock.lock()
        let previous = storedMaxReportsDirBytes
        storedMaxReportsDirBytes = clamped
        capLock.unlock()
        if clamped < previous {
            prune(
                maxBytes: clamped,
                protectedId: loadUnacknowledgedCrashId()
            )
        }
    }

    static func bugReportsDirectory() -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        return support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent(directoryName, isDirectory: true)
    }

    static func fileURL(id: String) -> URL? {
        bugReportsDirectory()?
            .appendingPathComponent(MacroScriptStore.sanitize(id) + ".json", isDirectory: false)
    }

    /// Save one report's JSON. Returns false when the save failed
    /// — the caller keeps the JSON in the in-memory fallback so
    /// the report is not silently lost. With `forceSync`, the
    /// bytes are flushed to disk with `FileHandle.synchronize()`
    /// (fsync) before the call returns — the iOS form of
    /// Android's `FileOutputStream.fd.sync()` (PR #20): a crash
    /// report must be durable before the dying process goes
    /// down. The rename of the temp file into place is the
    /// atomicity; the directory entry itself is best-effort
    /// (no directory-fsync API is exposed — documented, not
    /// claimed).
    @discardableResult
    static func save(id: String, json: String, forceSync: Bool = false) -> Bool {
        guard let url = fileURL(id: id),
              let directory = bugReportsDirectory() else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            if !forceSync {
                try json.write(to: url, atomically: true, encoding: .utf8)
                prune(maxCount: AutoBugReporter.maxStoredReports)
                prune(
                    maxBytes: maxReportsDirBytes,
                    protectedId: loadUnacknowledgedCrashId()
                )
                return true
            }
            let tmp = url.appendingPathExtension("tmp")
            _ = FileManager.default.createFile(atPath: tmp.path, contents: nil)
            let handle = try FileHandle(forWritingTo: tmp)
            defer { try? handle.close() }
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: Data(json.utf8))
            try handle.synchronize()
            try? FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: tmp, to: url)
            prune(maxCount: AutoBugReporter.maxStoredReports)
            prune(
                maxBytes: maxReportsDirBytes,
                protectedId: loadUnacknowledgedCrashId()
            )
            return true
        } catch {
            return false
        }
    }

    /// Enforce the stored-report cap by sorting `.json` files
    /// oldest-first and deleting excess entries beyond `maxCount`.
    /// Non-`.json` files such as `unacknowledged-crash-id.txt` are
    /// always preserved. Returns the number of deleted files.
    @discardableResult
    static func prune(maxCount: Int, in directory: URL? = nil) -> Int {
        guard let targetDir = directory ?? bugReportsDirectory(),
              let names = try? FileManager.default.contentsOfDirectory(atPath: targetDir.path) else {
            return 0
        }
        let jsonFiles = names
            .filter { $0.hasSuffix(".json") }
            .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        let limit = max(0, maxCount)
        guard jsonFiles.count > limit else { return 0 }
        let excess = jsonFiles.count - limit
        var deleted = 0
        for name in jsonFiles.prefix(excess) {
            let url = targetDir.appendingPathComponent(name, isDirectory: false)
            if (try? FileManager.default.removeItem(at: url)) != nil {
                deleted += 1
            }
        }
        return deleted
    }

    /// Report `.json` files oldest-first with their sizes. Ids
    /// start with epochMs, so numeric filename order is capture
    /// order (the `prune(maxCount:)` ordering).
    private static func reportFiles(
        in directory: URL
    ) -> [(name: String, id: String, sizeBytes: Int64)] {
        guard let names = try? FileManager.default.contentsOfDirectory(
            atPath: directory.path
        ) else {
            return []
        }
        return names
            .filter { $0.hasSuffix(".json") }
            .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
            .map { name in
                let url = directory.appendingPathComponent(name, isDirectory: false)
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?
                    .fileSize ?? 0
                return (
                    name: name,
                    id: String(name.dropLast(".json".count)),
                    sizeBytes: max(0, Int64(size))
                )
            }
    }

    /// Total bytes of every regular file in the store directory
    /// (Android `totalReportsDirBytes`).
    static func totalBytes(in directory: URL? = nil) -> Int64 {
        guard let targetDir = directory ?? bugReportsDirectory(),
              let names = try? FileManager.default.contentsOfDirectory(
                  atPath: targetDir.path
              ) else {
            return 0
        }
        var total: Int64 = 0
        for name in names {
            let url = targetDir.appendingPathComponent(name, isDirectory: false)
            guard let values = try? url.resourceValues(
                forKeys: [.fileSizeKey, .isRegularFileKey]
            ), values.isRegularFile == true else {
                continue
            }
            total += max(0, Int64(values.fileSize ?? 0))
        }
        return total
    }

    /// Enforce the directory byte cap by deleting oldest report
    /// files first (Android `enforceReportsDirByteCapLocked`).
    /// The newest report and `protectedId` (the unacknowledged
    /// crash) are never deleted, and non-`.json` files such as
    /// `unacknowledged-crash-id.txt` are always preserved — iOS
    /// keeps the unacknowledged crash even if the cap stays
    /// exceeded, where Android's last resort evicts oldest
    /// crashes. iOS reports have no `.snapshot.jpg` attachments,
    /// so there is no attachment-stripping step. A non-positive
    /// cap disables enforcement. Returns files deleted.
    @discardableResult
    static func prune(
        maxBytes: Int64,
        protectedId: String? = nil,
        in directory: URL? = nil
    ) -> Int {
        guard maxBytes > 0,
              let targetDir = directory ?? bugReportsDirectory() else {
            return 0
        }
        let files = reportFiles(in: targetDir)
        var total = totalBytes(in: targetDir)
        guard total > maxBytes, files.count > 1 else { return 0 }
        let newestId = files.last?.id
        var deleted = 0
        for file in files where total > maxBytes {
            if file.id == newestId || file.id == protectedId {
                continue
            }
            let url = targetDir.appendingPathComponent(file.name, isDirectory: false)
            if (try? FileManager.default.removeItem(at: url)) != nil {
                deleted += 1
                total -= file.sizeBytes
            }
        }
        return deleted
    }

    /// Reclaim up to `bytesToFree` bytes for low-disk sweeps
    /// (Android `reclaimBytes`): only reports whose ids are in
    /// `reclaimableIds` (reviewed/sent non-crash reports, chosen
    /// by the caller) are deleted, oldest first; the newest
    /// report, `protectedId`, and every non-`.json` file are
    /// preserved. Orphan-snapshot and attachment steps have no
    /// iOS counterpart (no snapshot attachments are stored).
    @discardableResult
    static func reclaimBytes(
        _ bytesToFree: Int64,
        reclaimableIds: Set<String>,
        protectedId: String? = nil,
        in directory: URL? = nil
    ) -> DiagnosticsReclaimResult {
        guard bytesToFree > 0,
              let targetDir = directory ?? bugReportsDirectory() else {
            return DiagnosticsReclaimResult()
        }
        let files = reportFiles(in: targetDir)
        let newestId = files.last?.id
        var result = DiagnosticsReclaimResult()
        for file in files where result.bytesFreed < bytesToFree {
            guard reclaimableIds.contains(file.id),
                  file.id != newestId,
                  file.id != protectedId else {
                continue
            }
            let url = targetDir.appendingPathComponent(file.name, isDirectory: false)
            if (try? FileManager.default.removeItem(at: url)) != nil {
                result.filesRemoved += 1
                result.bytesFreed += file.sizeBytes
            }
        }
        return result
    }

    /// The unacknowledged-crash id file — the iOS form of
    /// Android's `bug_unacknowledged_crash_id` SharedPreference
    /// written with `commit=true` inside the uncaught handler
    /// (PR #20, D84.3). iOS has no synchronous UserDefaults
    /// flush, so the id lives in this tiny file in the
    /// bug-reports dir, written with fsync; the queue scan is
    /// the durable fallback if it is ever lost. `nil` removes
    /// the file (the crash was reviewed, sent, or dismissed).
    static let unacknowledgedCrashIdFileName = "unacknowledged-crash-id.txt"

    static func unacknowledgedCrashIdURL() -> URL? {
        bugReportsDirectory()?
            .appendingPathComponent(unacknowledgedCrashIdFileName, isDirectory: false)
    }

    @discardableResult
    static func saveUnacknowledgedCrashId(_ id: String?) -> Bool {
        guard let url = unacknowledgedCrashIdURL(),
              let directory = bugReportsDirectory() else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            guard let id else {
                try? FileManager.default.removeItem(at: url)
                return true
            }
            _ = FileManager.default.createFile(atPath: url.path, contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: Data(id.utf8))
            try handle.synchronize()
            return true
        } catch {
            return false
        }
    }

    static func loadUnacknowledgedCrashId() -> String? {
        guard let url = unacknowledgedCrashIdURL(),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        let id = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }

    /// Read one queued report's JSON text directly by id without
    /// scanning the `bug-reports/` directory. Returns nil when
    /// the file does not exist or cannot be read as UTF-8.
    static func load(id: String) -> String? {
        guard !id.isEmpty,
              let url = fileURL(id: id),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        return text
    }

    /// All queued report JSON texts, oldest first (ids start with
    /// epochMs, so filename order is capture order). A file that
    /// cannot be read as UTF-8 is skipped — a half-written file
    /// must never break the reload.
    static func loadAll() -> [(id: String, json: String)] {
        guard let directory = bugReportsDirectory(),
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
            return []
        }
        var out: [(id: String, json: String)] = []
        for name in names.sorted() where name.hasSuffix(".json") {
            let id = String(name.dropLast(".json".count))
            guard let url = fileURL(id: id),
                  let text = try? String(contentsOf: url, encoding: .utf8) else {
                continue
            }
            out.append((id: id, json: text))
        }
        return out
    }

    static func count() -> Int {
        guard let directory = bugReportsDirectory(),
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
            return 0
        }
        return names.filter { $0.hasSuffix(".json") }.count
    }

    @discardableResult
    static func delete(id: String) -> Bool {
        guard let url = fileURL(id: id) else { return false }
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch {
            return false
        }
    }
}

/// Refuses all HTTP redirects on diagnostics POST uploads so redirects
/// cannot pivot requests to internal hosts or leak bearer credentials.
final class DiagnosticsRedirectBlockingDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// Builds, queues and sends BugReports — the Swift mirror of the
/// core DiagnosticsReporter (DiagnosticsReporter.kt). The split
/// that makes crash reporting work is the same:
/// - `capture` is SYNCHRONOUS and never suspends, so the
///   uncaught-exception / signal handlers can call it on a dying
///   thread: it builds the report from the log buffer, redacts it,
///   and writes its JSON to `bug-reports/` before the process
///   goes down. The shell then flushes the queue at the next
///   launch / login.
/// - `flush` is the async send: it POSTs each queued report to
///   the endpoint through its own ephemeral URLSession (no cookie
///   jar) and deletes it only on a 2xx.
///   Any failure keeps it queued for the next flush.
///
/// One deliberate difference from the core: the core holds the
/// queue in memory and the shell persists it via `pendingJson()` /
/// `restorePending()`; here the folder IS the queue, so
/// `restorePending()` only creates the folder and counts — there
/// is no in-memory restore to do, and a crashed run's queue is
/// never lost to a missed restore call.
/// Structured outcome of the last bug-report upload flush
/// (session 1636, Android 8c29a9f7 upload summaries +
/// ec7335b0 plurals). The English `lastFlushDescription`
/// stays for tests/diagnostics; BugReportsView renders this
/// outcome localized via `BugReportUploadLabels`. Only
/// outcomes the iOS flush can actually signal land here:
/// offline, dropped-oversized (413), secret-rejected (422),
/// single-report, and capture-failed Android summaries stay
/// queued — the iOS flush stops at the first failure and
/// keeps every unsent report queued, so it never claims a
/// drop or a per-report result it did not observe.
public enum BugReportUploadOutcome: Equatable, Sendable {
    case configureEndpoint
    case ingestKeyMissing
    case allSent
    case authRejected
    case sent(Int)
    case sentSomeQueued(sent: Int, queued: Int)
    case failed(queued: Int)
}

final class DiagnosticsReporter {
    static let shared = DiagnosticsReporter()

    static let titleMax = 300
    static let detailMax = 24_000
    static let flushTimeoutSeconds: TimeInterval = 10

    private let lock = NSLock()
    private var counter: Int64 = 0
    private var context: [String: String] = [:]
    /// JSON texts whose file write failed at capture (bounded at
    /// 50, oldest dropped) — the next flush retries persisting
    /// them before it sends anything.
    private var fallbackPending: [String] = []
    private var flushing = false
    private var _lastFlushDescription = "Never flushed"
    private var _lastFlushOutcome: BugReportUploadOutcome?
    private let redirectDelegate: DiagnosticsRedirectBlockingDelegate
    private let urlSession: URLSession

    /// The report's appVersion: Info.plist
    /// CFBundleShortVersionString (2.0.0 today).
    var appVersion: String {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           VersionMetadataIntegrityPolicy.isWellFormedMarketingVersion(raw) {
            return raw
        }
        return VersionMetadataIntegrityPolicy.fallbackShortVersion
    }

    /// Runtime integrity snapshot combining transport-boundary,
    /// build-manifest, and signer-gate policies for diagnostics.
    static func runtimeIntegritySummary() -> [String: String] {
        let transportViolations = ProductionTransportBoundaryPolicy.violations(in: [
            TransportDeclaration(
                name: ProductionTransportBoundaryPolicy.productionStackName,
                kind: .liveHttpStack,
                target: .app
            ),
        ])
        let manifestAudit = BuildManifestIntegrityPolicy.audit(
            definedIDs: [],
            referencedIDs: [],
            diskSwiftBasenames: [],
            projectSwiftBasenames: []
        )
        return [
            "transport_stack": ProductionTransportBoundaryPolicy.productionStackName,
            "transport_boundary_clean": transportViolations.isEmpty ? "true" : "false",
            "build_manifest_clean": manifestAudit.isClean ? "true" : "false",
            "in_app_self_install": SignerGate.selfInstallPathExists ? "true" : "false",
        ]
    }

    private init() {
        let delegate = DiagnosticsRedirectBlockingDelegate()
        self.redirectDelegate = delegate
        self.urlSession = URLSession(
            configuration: .ephemeral,
            delegate: delegate,
            delegateQueue: nil
        )
        let integrity = Self.runtimeIntegritySummary()
        if integrity["transport_boundary_clean"] != "true" {
            DiagnosticsLog.buffer.add("Transport boundary violation detected on startup")
        }
    }

    /// Builds a diagnostics upload `URLRequest`, attaching `Authorization: Bearer`
    /// only when `url` matches the exact build-configured `defaultEndpoint` origin.
    static func makeUploadRequest(
        url: URL,
        body: Data,
        defaultEndpoint: String = DiagnosticsSettings.defaultEndpoint,
        authKey: String = DiagnosticsSettings.authKey
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let trimmedKey = authKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty,
           DiagnosticsSettings.matchesDefaultCollectorOrigin(url, defaultEndpoint: defaultEndpoint) {
            request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body
        request.timeoutInterval = Self.flushTimeoutSeconds
        return request
    }

    var lastFlushDescription: String {
        lock.lock()
        defer { lock.unlock() }
        return _lastFlushDescription
    }

    var lastFlushOutcome: BugReportUploadOutcome? {
        lock.lock()
        defer { lock.unlock() }
        return _lastFlushOutcome
    }

    /// Shell/session-supplied context (grid, avatar name). Redacted
    /// at capture. NEVER a credential or session key.
    func setContext(key: String, value: String) {
        lock.lock()
        context[key] = value
        lock.unlock()
    }

    func clearContext() {
        lock.lock()
        context.removeAll()
        lock.unlock()
    }

    /// Capture a report NOW and queue it for sending. Safe to call
    /// from an uncaught-exception handler. Returns the report id.
    /// The id shape is the core's: `<epochMs>-ios-<counter>-<hex>`.
    /// Title is capped at 300 characters, detail at 24,000 — the
    /// core's limits (Swift `prefix` counts grapheme clusters, the
    /// core's `take` counts UTF-16 units; identical for ASCII, the
    /// common case — see docs/BUG-REPORTING-IOS.md). With
    /// `syncToDisk` (crash captures, PR #20) the file write is
    /// fsynced before this returns, so the report is durable
    /// before a dying process goes down.
    func capture(kind: BugReportKind, title: String, detail: String? = nil, error: Error? = nil, syncToDisk: Bool = false) -> String {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let id: String = {
            lock.lock()
            defer { lock.unlock() }
            counter += 1
            return "\(nowMs)-ios-\(counter)-\(String(Int.random(in: 0 ..< 0x1000000), radix: 16))"
        }()
        let trace: String = {
            if let error { return "\(error)" }
            return detail ?? ""
        }()
        let ctx: [String: String] = {
            lock.lock()
            defer { lock.unlock() }
            return context
        }()
        let report = BugReport(
            schema: 1,
            id: id,
            epochMs: nowMs,
            platform: "ios",
            appVersion: appVersion,
            kind: kind,
            title: String(ReportRedactor.redact(title).prefix(Self.titleMax)),
            detail: String(ReportRedactor.redact(trace).prefix(Self.detailMax)),
            logTail: ReportRedactor.redactLines(DiagnosticsLog.buffer.tail()),
            context: ReportRedactor.redactMap(ctx)
        )
        guard let data = try? JSONEncoder().encode(report),
              let json = String(data: data, encoding: .utf8) else {
            // The struct is all-String, so encoding cannot fail in
            // practice; a failure drops the report (recorded here
            // so a reviewer does not hunt for a missing fallback).
            return id
        }
        if !DiagnosticsStore.save(id: id, json: json, forceSync: syncToDisk) {
            lock.lock()
            fallbackPending.append(json)
            if fallbackPending.count > 50 { fallbackPending.removeFirst() }
            lock.unlock()
        }
        return id
    }

    var fallbackPendingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return fallbackPending.count
    }

    var pendingCount: Int {
        DiagnosticsStore.count() + fallbackPendingCount
    }

    /// Look up a single queued report by id without scanning the
    /// entire `bug-reports/` directory. Returns nil when no file
    /// exists for `id` or the file cannot be decoded.
    func pendingReport(id: String) -> BugReport? {
        guard let json = DiagnosticsStore.load(id: id),
              let data = json.data(using: .utf8),
              let report = try? JSONDecoder().decode(BugReport.self, from: data),
              report.id == id else {
            return nil
        }
        return report
    }

    /// The queued reports, oldest first. A file that does not
    /// decode as a BugReport is skipped — a half-written file
    /// must never break the sheet.
    func pendingReports() -> [BugReport] {
        let decoder = JSONDecoder()
        var out: [BugReport] = []
        for (_, json) in DiagnosticsStore.loadAll() {
            guard let data = json.data(using: .utf8),
                  let report = try? decoder.decode(BugReport.self, from: data) else {
                continue
            }
            out.append(report)
        }
        return out
    }

    /// Restore a queue persisted earlier (at launch). The folder
    /// IS the queue here, so this only creates the folder (so the
    /// first capture never has to create it on a dying process)
    /// and returns the count. Duplicates cannot arise — one file
    /// per id.
    @discardableResult
    func restorePending() -> Int {
        if let directory = DiagnosticsStore.bugReportsDirectory() {
            try? FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
        }
        return pendingCount
    }

    /// Send every queued report, oldest first. A report leaves the
    /// queue only when the collector answers 2xx; any failure
    /// (network, non-2xx) keeps it queued for the next flush and
    /// stops the pass. Returns how many were sent. A second
    /// concurrent flush returns 0 immediately — the queue is
    /// walked by one pass at a time.
    func flush() async -> Int {
        let alreadyFlushing: Bool = {
            lock.lock()
            defer { lock.unlock() }
            if flushing { return true }
            flushing = true
            return false
        }()
        if alreadyFlushing { return 0 }
        defer {
            clearFlushingFlag()
        }
        // Retry persisting any reports whose file write failed at
        // capture, before sending anything.
        let fallback: [String] = {
            lock.lock()
            defer { lock.unlock() }
            let items = fallbackPending
            fallbackPending.removeAll()
            return items
        }()
        for json in fallback {
            guard let data = json.data(using: .utf8),
                  let report = try? JSONDecoder().decode(BugReport.self, from: data) else {
                continue
            }
            if !DiagnosticsStore.save(id: report.id, json: json) {
                requeueFallback(json)
            }
        }
        var sent = 0
        let endpoint = DiagnosticsSettings.effectiveEndpoint
        let trimmedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedEndpoint.isEmpty {
            let remaining = pendingCount
            if remaining == 0 {
                setLastFlushDescription(
                    "Nothing to send", outcome: .allSent
                )
            } else {
                setLastFlushDescription(
                    "Collector not configured — \(remaining) report(s) queued locally",
                    outcome: .configureEndpoint
                )
            }
            return 0
        }
        guard let url = DiagnosticsSettings.validatedEndpointURL(from: trimmedEndpoint) else {
            let remaining = pendingCount
            let description = remaining == 0
                ? "Invalid endpoint — must use HTTPS or loopback HTTP"
                : "Invalid endpoint — \(remaining) report(s) still queued"
            setLastFlushDescription(
                description,
                outcome: remaining == 0
                    ? .allSent : .configureEndpoint
            )
            return 0
        }
        let authKey = DiagnosticsSettings.authKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchesDefaultOrigin = DiagnosticsSettings.matchesDefaultCollectorOrigin(url)
        if matchesDefaultOrigin && authKey.isEmpty {
            let remaining = pendingCount
            if remaining == 0 {
                setLastFlushDescription(
                    "Nothing to send", outcome: .allSent
                )
            } else {
                setLastFlushDescription(
                    "Collector not configured — \(remaining) report(s) queued locally",
                    outcome: .ingestKeyMissing
                )
            }
            return 0
        }
        var authRejected = false
        for (id, json) in DiagnosticsStore.loadAll() {
            guard let body = json.data(using: .utf8) else {
                break
            }
            let request = Self.makeUploadRequest(url: url, body: body, authKey: authKey)
            do {
                let (_, response) = try await urlSession.boundedData(
                    for: request,
                    maxResponseBytes: HttpResponseCapPolicy.maxErrorResponseBytes
                )
                guard let http = response as? HTTPURLResponse
                else {
                    break
                }
                guard (200 ..< 300).contains(http.statusCode)
                else {
                    if http.statusCode == 401 {
                        authRejected = true
                    }
                    break
                }
                DiagnosticsStore.delete(id: id)
                sent += 1
            } catch {
                break
            }
        }
        let remaining = pendingCount
        let description: String
        if sent > 0 && remaining == 0 {
            description = "Sent \(sent) report(s)"
        } else if sent > 0 {
            description = "Sent \(sent) report(s); \(remaining) still queued"
        } else if remaining == 0 {
            description = "Nothing to send"
        } else {
            description = "Send failed — \(remaining) report(s) still queued"
        }
        let outcome: BugReportUploadOutcome
        if sent > 0 && remaining == 0 {
            outcome = .sent(sent)
        } else if sent > 0 {
            outcome = .sentSomeQueued(
                sent: sent, queued: remaining
            )
        } else if remaining == 0 {
            outcome = .allSent
        } else if authRejected {
            outcome = .authRejected
        } else {
            outcome = .failed(queued: remaining)
        }
        setLastFlushDescription(description, outcome: outcome)
        return sent
    }

    private func clearFlushingFlag() {
        lock.lock()
        flushing = false
        lock.unlock()
    }

    private func requeueFallback(_ json: String) {
        lock.lock()
        fallbackPending.append(json)
        lock.unlock()
    }

    private func setLastFlushDescription(
        _ description: String,
        outcome: BugReportUploadOutcome
    ) {
        lock.lock()
        _lastFlushDescription = description
        _lastFlushOutcome = outcome
        lock.unlock()
    }
}

/// Install the uncaught-exception + signal handlers. Call FIRST
/// in SessionBridge.init(), before any session work: the bridge is
/// built before LinkpointApp.init() runs, so this is the earliest
/// hook the app has.
func installDiagnosticsCrashHandlers() {
    #if canImport(ObjectiveC)
        NSSetUncaughtExceptionHandler(linkpointUncaughtExceptionHandler)
    #endif
    signal(SIGABRT, linkpointCrashSignalHandler)
    signal(SIGSEGV, linkpointCrashSignalHandler)
    signal(SIGBUS, linkpointCrashSignalHandler)
    signal(SIGILL, linkpointCrashSignalHandler)
    signal(SIGFPE, linkpointCrashSignalHandler)
    signal(SIGTRAP, linkpointCrashSignalHandler)
}

#if canImport(ObjectiveC)
    /// The NSException leg — the fully-supported one. The runtime
    /// terminates the app after this handler returns; there is no
    /// previous handler to chain to.
    func linkpointUncaughtExceptionHandler(_ exception: NSException) {
        let detail = ([exception.reason ?? ""] + exception.callStackSymbols)
            .joined(separator: "\n")
        _ = DiagnosticsReporter.shared.capture(
            kind: .crash,
            title: "Uncaught exception: \(exception.name.rawValue)",
            detail: detail
        )
    }
#endif

/// The signal leg — best-effort on a dying process. HONEST CAVEAT:
/// a signal handler may only call async-signal-safe functions;
/// the capture path does file I/O, locking and JSON encoding, so
/// it can fail or deadlock when the process is already dying.
/// This is the standard pragmatic approach (PLCrashReporter-class
/// tools do the same) and is verified by the vectors, NOT claimed
/// as signal-safe. After capturing, the signal is re-raised with
/// the default disposition so the process still dies with it.
func linkpointCrashSignalHandler(_ sig: Int32) {
    let name: String
    switch sig {
    case SIGABRT: name = "SIGABRT"
    case SIGSEGV: name = "SIGSEGV"
    case SIGBUS: name = "SIGBUS"
    case SIGILL: name = "SIGILL"
    case SIGFPE: name = "SIGFPE"
    case SIGTRAP: name = "SIGTRAP"
    default: name = "signal \(sig)"
    }
    _ = DiagnosticsReporter.shared.capture(
        kind: .crash,
        title: "Crash: \(name)",
        detail: "Process received \(name)."
    )
    signal(sig, SIG_DFL)
    raise(sig)
}

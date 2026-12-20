// Linkpoint for iOS — automatic bug reporting surface
// (mirror cycle 73; Joe's order Dec 1, 2026).
//
// The Swift mirror of the Android trunk's automatic reporter,
// `app/.../diagnostics/AutoBugReporter.kt` (Linkpoint-Android
// remote main cb2c91d2, Studio landing Dec 2, 2026, blob
// b25450bfae63f2da9d38c3f7c41ab2659e9c5f63), and its report
// model, `core/.../diagnostics/BugReportModels.kt` (blob
// 5223db02081ccc0e410a4684e1fa1e23902dac81).
//
// This file is a SURFACE mirror built ON the existing
// `Diagnostics.swift` reporter — it does NOT invent a second
// report schema. The iOS report stays schema v1 (`BugReport`:
// kind/detail/logTail/context), which is the field-for-field
// mirror of the STAGED base diagnostics package
// (`bug-reporting-core/commonMain/diagnostics/BugReport.kt`,
// schema v1 — read-only, Dec 1, 2026). The Android app-side
// model diverges from that staged package — see D73.1 below —
// and convergence waits for the base package to land; this file
// records the divergence, it does not resolve it by inventing a
// second iOS implementation.
//
// DIVERGENCES (Android app-side vs staged base vs iOS — read
// before changing any of them):
// - D73.1 REPORT SCHEMA: Android's `BugReportModels.kt` carries
//   a DIFFERENT `BugReport` from the staged base package's:
//   severity enum (FATAL_CRASH / NATIVE_OR_ANR / RENDERER_ERROR
//   / NETWORK_ERROR / NON_FATAL_ERROR / USER_FEEDBACK),
//   fingerprint, occurrenceCount, materialStatuses (mobile
//   `.filamat` compile records), breadcrumbs, telemetryLines,
//   userNotes, status (PENDING / SENT / FAILED / DISMISSED),
//   lastUploadError, reviewed. The staged base schema v1 (and
//   the iOS mirror) has kind (CRASH / ERROR / MANUAL), detail,
//   logTail, context — no severity, no fingerprint, no status,
//   no reviewed flag. The iOS reporter keeps schema v1: it is
//   what the Vercel validator accepts, and the Android fields
//   (severity, fingerprint, occurrenceCount, reviewed) live in
//   this class as IN-MEMORY state only (dedup map + prompt),
//   never as persisted schema fields.
// - D73.2 REDACTION: `ReportRedactor` in `Diagnostics.swift`
//   covers `mfa_?hash` / `mfa_?token` / `bearer` / `cookie` /
//   `session_?id` / `circuit_?code` keys, multi-word quoted
//   secret values, Second Life / OpenSim `/cap/` and `/caps/`
//   capability URLs, bare `Bearer …` tokens, `Cookie:` /
//   `Set-Cookie:` headers, URL-embedded credentials, email
//   addresses, and non-loopback IPv4 addresses (preserving
//   `127.x.x.x` and `0.0.0.0`), matching the redaction claims
//   in `CrashDetectedDialog` and `GitHubBugReportBuilder`.
// - D73.3 PREVIOUS-RUN EXITS: Android inspects
//   `ActivityManager.getHistoricalProcessExitReasons` on startup
//   (API 30+) to capture native crashes and ANRs from the
//   previous run. iOS HAS NO public equivalent — no API reports
//   a previous run's exit reason. The iOS translation is the
//   queue scan at launch: `refreshPendingCrashPrompt()` surfaces
//   the first unreviewed CRASH-kind report already queued (the
//   NSException/signal handlers in `Diagnostics.swift` are the
//   capture path — D-BUG-3). No exit-reason API is invented.
// - D73.4 STACK TRACES: Swift `Error` carries no stack trace
//   (G-BUG-5). `captureException` records the error's
//   description; the real call stack comes only from the
//   NSException leg (`callStackSymbols`). The Android
//   fingerprint's top-5-`at `-frames filter therefore matches
//   nothing in a Swift detail. Since Android `44541f07` the
//   frame-less seed folds in a normalized native trace head
//   (`nativeTraceHead`) instead of the title alone — every
//   native crash sharing one title-only fingerprint made real
//   crashes dedup against the synthetic seed. The iOS head
//   also reads Apple `callStackSymbols` frames, so distinct
//   NSException/signal crashes no longer collapse into one
//   dedup entry; a detail with no trace head still seeds on
//   kind + exception class + title (verified by the vectors).
// - D73.5 STORE CAP: Android caps stored reports at 50
//   (oldest deleted). The iOS store (`DiagnosticsStore`) has no
//   cap and the sheet shows all queued reports — the cap is
//   recorded here as a constant but NOT enforced, so this chunk
//   never deletes a queued report the user has not dismissed.
//
// iOS parameters honoured (translation, never a copy):
// - Per-account file: settings live in UserDefaults beside the
//   grid key (the `shadowDetail` pattern) — auto-capture is a
//   NEW key, auto-upload reuses the existing `autoSend` toggle
//   (D-BUG-5: viewer-wide, default ON), the endpoint reuses the
//   existing override (D-BUG-5). Keychain holds secrets only —
//   no password or token ever enters a report (the redactor
//   strips them at capture as the second line of defence).
// - Sandbox: the queue stays Application Support
//   `linkpoint/bug-reports/` (D-BUG-1) — one `<id>.json` per
//   report, never outside the sandbox except through the flush
//   POST to the collector.
// - Strict app lifecycle: capture is synchronous (the crash
//   handlers call it on a dying thread); the flush goes out at
//   the next launch / login, on a background Task. No background
//   modes are declared, so nothing is sent while suspended.
// - Share/copy: Android shares via a FileProvider share sheet
//   and copies via the ClipboardManager. The iOS mirror builds
//   the Markdown (`markdown(for:)`, schema-v1 fields) and the
//   SHEET presents it (`UIActivityViewController` /
//   `UIPasteboard`) — presentation belongs to
//   `DiagnosticsViews`, not to this class; the wiring is a
//   follow-up, not this chunk.

#if canImport(CryptoKit)
    import CryptoKit
#endif
import Foundation

/// One breadcrumb, the Android `BugBreadcrumb` shape
/// (`timestampMs` / `category` / `message`) — named
/// `AutoBugBreadcrumb`, not `BugBreadcrumb`, so it cannot collide
/// with the core's `BugBreadcrumb` if the base diagnostics
/// package ever lands in commonMain and exports it into Swift.
struct AutoBugBreadcrumb: Codable, Equatable, Sendable {
    let timestampMs: Int64
    let category: String
    let message: String
}

/// Last session context persisted to disk as it changes, so a
/// report built on next launch for the previous run's crash
/// carries that run's breadcrumbs, screen, region and
/// connection state instead of the new run's empty ring
/// (Android `PersistedSessionContext`, `d9ea7928`). iOS has no
/// exit-reason API (D73.3): the crash report is already queued
/// by the handlers, so the persisted context is attached to
/// the unacknowledged previous-run crash at the launch queue
/// scan (`refreshPendingCrashPrompt`). A hard kill with no
/// handler run (jetsam / watchdog) leaves this file as the
/// only trace of where the user was. All fields are sanitized
/// before persist and again on load, with the Android caps.
struct PersistedSessionContext: Codable, Equatable, Sendable {
    var savedAtMs: Int64
    var currentScreen: String = "—"
    var gridName: String = "—"
    var avatarName: String = "—"
    var regionName: String = "—"
    var connectionState: String = "—"
    var layoutPack: String = "—"
    var palette: String = "—"
    var breadcrumbs: [AutoBugBreadcrumb] = []
    var telemetryLines: [String] = []

    func sanitized() -> PersistedSessionContext {
        var copy = self
        copy.currentScreen = String(ReportRedactor.redact(currentScreen).prefix(60))
        copy.gridName = String(ReportRedactor.redact(gridName).prefix(120))
        copy.avatarName = String(ReportRedactor.redact(avatarName).prefix(120))
        copy.regionName = String(ReportRedactor.redact(regionName).prefix(120))
        copy.connectionState = String(ReportRedactor.redact(connectionState).prefix(60))
        copy.layoutPack = String(ReportRedactor.redact(layoutPack).prefix(60))
        copy.palette = String(ReportRedactor.redact(palette).prefix(60))
        copy.breadcrumbs = breadcrumbs.suffix(60).map { crumb in
            AutoBugBreadcrumb(
                timestampMs: crumb.timestampMs,
                category: String(ReportRedactor.redact(crumb.category).prefix(40)),
                message: String(ReportRedactor.redact(crumb.message).prefix(240))
            )
        }
        copy.telemetryLines = telemetryLines.suffix(20).map {
            String(ReportRedactor.redact($0).prefix(240))
        }
        return copy
    }

    /// This context if it plausibly belongs to the run that
    /// exited at `exitTimestampMs`: saved no earlier than a
    /// day before the exit and not after it (60 s slack for
    /// clock granularity). A context persisted by the current
    /// run after relaunch is excluded, so stale context is
    /// never attached to an unrelated later report.
    func forExit(exitTimestampMs: Int64) -> PersistedSessionContext? {
        let dayMs: Int64 = 24 * 60 * 60 * 1000
        guard savedAtMs >= exitTimestampMs - dayMs,
              savedAtMs <= exitTimestampMs + 60_000 else {
            return nil
        }
        return self
    }
}

/// Exactly-once gate for the deferred previous-run context
/// load (mirror cycle 741, Android 0eeddf93 init-IO deferral):
/// the file read runs on the diagnostics IO queue, never in
/// `init`, but any path that could overwrite or consume the
/// context first claims the load synchronously. Once consumed
/// (attached + rotated away) a late deferred load must never
/// resurrect it.
struct PreviousRunContextLoadPolicy: Equatable {
    private(set) var loaded = false
    private(set) var consumed = false

    /// True only for the caller that must perform the load.
    mutating func claimLoad() -> Bool {
        guard !loaded, !consumed else { return false }
        loaded = true
        return true
    }

    mutating func consume() {
        consumed = true
    }
}

/// The automatic crash / error / user-report surface — the Swift
/// mirror of Android's `AutoBugReporter`, built on the existing
/// `DiagnosticsReporter` (schema v1). One instance per app
/// (`shared`); the reporter it wraps is `DiagnosticsReporter.shared`.
final class AutoBugReporter {
    static let shared = AutoBugReporter()

    /// Breadcrumb ring size — the Android `MAX_BREADCRUMBS`.
    static let maxBreadcrumbs = 60
    /// Breadcrumb message cap — the Android `.take(240)`.
    static let breadcrumbMaxLength = 240
    /// Stored-report cap — the Android `MAX_STORED_REPORTS`.
    /// Enforced by `DiagnosticsStore.prune(maxCount:)` after each
    /// report save (oldest `.json` files deleted first).
    static let maxStoredReports = 50
    /// Bug-reports directory byte cap — Android
    /// `DeviceTierDefaults.DEFAULT_BUG_REPORTS_MAX_BYTES`
    /// (20 MiB), enforced by `DiagnosticsStore.prune(maxBytes:)`
    /// after each report save. The constrained-tier value
    /// (4 MiB) is applied by DeviceTier propagation at app
    /// launch (sessions 1493-1494).
    static let defaultMaxReportsDirBytes: Int64 = 20 * 1024 * 1024
    static let constrainedMaxReportsDirBytes: Int64 = 4 * 1024 * 1024
    /// User-notes cap — the Android `.take(2000)`.
    static let userNotesMaxLength = 2000
    /// Title cap — the Android `.take(160)` on the resolved title.
    static let titleMaxLength = 160

    /// Live context providers attached once the session finishes
    /// initializing — the Android `contextProvider` shape. The
    /// snapshot's fields are pushed into the reporter's session
    /// context (grid/avatar already live there) at capture; a
    /// field still at its "—" default is not pushed.
    struct SessionContextSnapshot {
        var currentScreen: String = "—"
        var gridName: String = "—"
        var avatarName: String = "—"
        var regionName: String = "—"
        var connectionState: String = "—"
        var layoutPack: String = "—"
        var palette: String = "—"
        var telemetryLines: [String] = []
    }

    /// Set when an unreviewed CRASH-kind report from a previous
    /// run is found in the queue at launch — the iOS form of the
    /// Android `pendingCrashPrompt` (D73.3: there is no exit-
    /// reason API to find it any other way). The sheet shows it
    /// and `markReviewed` clears it.
    var pendingCrashPrompt: BugReport? {
        lock.lock()
        defer { lock.unlock() }
        return _pendingCrashPrompt
    }

    /// The reviewed / sent id lists — the iOS form of Android's
    /// per-report `reviewed` flag and `status` field (D84.2):
    /// schema v1 has neither field, so the lists persist in
    /// UserDefaults (capped at 50, oldest dropped) and a
    /// dismissed or sent crash never re-prompts, across
    /// relaunch, without touching the schema-v1 file. Written
    /// on user action (dismiss / send), never on a dying
    /// process, so UserDefaults is durable enough here.
    /// Ordered, oldest first — the cap drops from the front.
    static let reviewedReportIdsKey = "linkpoint.diagnostics.reviewedReportIds"
    static let sentReportIdsKey = "linkpoint.diagnostics.sentReportIds"
    static let persistedIdListCap = 50

    var reviewedReportIds: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _reviewedReportIds
    }

    var sentReportIds: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _sentReportIds
    }

    private var _pendingCrashPrompt: BugReport?
    private var _reviewedReportIds: [String]
    private var _sentReportIds: [String]

    private static func loadIdList(key: String) -> [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    private func persistIdList(_ ids: [String], key: String) {
        UserDefaults.standard.set(Array(ids.suffix(Self.persistedIdListCap)), forKey: key)
    }

    /// Record one id in an ordered list (newest last, capped).
    private func rememberId(_ id: String, in list: inout [String]) {
        list.removeAll { $0 == id }
        list.append(id)
        if list.count > Self.persistedIdListCap { list.removeFirst(list.count - Self.persistedIdListCap) }
    }

    /// The live context provider, if the session attached one.
    /// Attaching one persists the session context immediately
    /// (Android `contextProvider` setter), so the file carries
    /// real region/screen values from the first breadcrumb on.
    var contextProvider: (() -> SessionContextSnapshot)? {
        didSet {
            if contextProvider != nil { persistSessionContext() }
        }
    }

    /// Attach the host's live context provider exactly once
    /// (mirror cycle 739, s1498 host-wiring catch-up). The
    /// root view's `onAppear` can fire again for a new scene
    /// in the single-window iOS lifecycle; re-assigning would
    /// re-persist on every appearance and could swap in a
    /// provider capturing a torn-down scene's stores, so a
    /// second attach is refused and reported. Returns true
    /// only for the attach that took effect.
    @discardableResult
    func attachContextProviderIfNeeded(
        _ provider: @escaping () -> SessionContextSnapshot
    ) -> Bool {
        guard contextProvider == nil else { return false }
        contextProvider = provider
        return true
    }

    /// Build the host snapshot from raw store values: each
    /// field is trimmed and a blank/`nil` value becomes the
    /// "—" absent marker the persist path already treats as
    /// missing, so a signed-out login screen never persists
    /// empty strings as if they were real grid/avatar/region
    /// values. Redaction still happens in `sanitized()`.
    static func hostSnapshot(
        gridName: String?,
        avatarName: String?,
        regionName: String?,
        connectionState: String?,
        layoutPack: String?
    ) -> SessionContextSnapshot {
        func field(_ raw: String?) -> String {
            let clean = (raw ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? "—" : clean
        }
        var snapshot = SessionContextSnapshot()
        snapshot.gridName = field(gridName)
        snapshot.avatarName = field(avatarName)
        snapshot.regionName = field(regionName)
        snapshot.connectionState = field(connectionState)
        snapshot.layoutPack = field(layoutPack)
        return snapshot
    }

    /// Previous run's persisted session context. The load is
    /// deferred off `init` onto the IO queue (cycle 741);
    /// reading it before that lands claims the load here, so
    /// the value is never a not-yet-loaded false nil. Attached
    /// to the unacknowledged previous-run crash at the launch
    /// queue scan, then rotated away so it is never attached
    /// twice.
    var previousRunContext: PersistedSessionContext? {
        loadPreviousRunContextIfNeeded()
        previousContextLock.lock()
        defer { previousContextLock.unlock() }
        return _previousRunContext
    }

    /// Load the previous run's context exactly once. Called on
    /// the IO queue from `init`, and synchronously before any
    /// session-context write or consumption that could
    /// otherwise overwrite or miss it — never from `init`
    /// itself (Android `loadPreviousRunContextIfNeeded`).
    /// The dedicated lock is held across the file read so a
    /// concurrent persist waits for the load instead of
    /// overwriting the file mid-read.
    func loadPreviousRunContextIfNeeded() {
        previousContextLock.lock()
        defer { previousContextLock.unlock() }
        guard previousContextLoadPolicy.claimLoad() else { return }
        _previousRunContext = Self.loadPersistedSessionContext(
            in: sessionContextDirectory
        )
    }

    /// The visible screen/tab last noted via
    /// `noteCurrentScreen` ("—" until the host reports one).
    var currentScreen: String {
        lock.lock()
        defer { lock.unlock() }
        return _currentScreen
    }

    private var _previousRunContext: PersistedSessionContext?
    private var previousContextLoadPolicy =
        PreviousRunContextLoadPolicy()
    private let previousContextLock = NSLock()
    private var _currentScreen: String = "—"
    private var persistingSessionContext = false
    /// Serializes session-context persists across threads
    /// (session 1574): the deferred init persist on the IO
    /// queue races breadcrumb persists on caller threads, and
    /// the old drop-if-persisting guard could discard the
    /// newest screen while the remove+move write left a
    /// window where the file was absent entirely.
    private let persistCondition = NSCondition()
    private var persistingThread: Thread?
    /// When this reporter (this run) started; only crashes
    /// queued before it can be previous-run crashes.
    private let initMs: Int64
    private let sessionContextDirectory: URL?

    /// Persisted-context file name. Deliberately NOT `.json`:
    /// every `.json` file in `bug-reports/` is a queued report
    /// to the store's prune/count/load scans, and this file
    /// must survive all of them (the
    /// `unacknowledged-crash-id.txt` precedent).
    static let sessionContextFileName = "session-context.txt"

    private let reporter: DiagnosticsReporter
    private let lock = NSLock()
    /// Serial background queue for all non-crash diagnostics disk reads
    /// and writes (`bug-reports/*.json` note updates, `unacknowledged-crash-id.txt`
    /// dismiss/reopen writes, and background state refreshes) so rapid UI
    /// interactions never block `@MainActor` or reorder on disk.
    private let ioQueue = DispatchQueue(label: "app.linkpoint.diagnostics.io", qos: .utility)
    /// Breadcrumb ring, oldest first — mirrored into
    /// `DiagnosticsLog` as well, so breadcrumbs land in the
    /// report's `logTail` (schema v1 has no breadcrumbs field).
    private var breadcrumbRing: [AutoBugBreadcrumb] = []
    /// Dedup index: fingerprint → report id (in-memory only —
    /// schema v1 has no fingerprint field, D73.1).
    private var fingerprintIndex: [String: String] = [:]
    /// Occurrence counts by fingerprint (in-memory only — schema
    /// v1 has no occurrenceCount field, D73.1).
    private var occurrenceCounts: [String: Int] = [:]

    init(
        reporter: DiagnosticsReporter = .shared,
        sessionContextDirectory: URL? = nil
    ) {
        self.reporter = reporter
        self.sessionContextDirectory = sessionContextDirectory
        self.initMs = Int64(Date().timeIntervalSince1970 * 1000)
        _reviewedReportIds = Self.loadIdList(key: Self.reviewedReportIdsKey)
        _sentReportIds = Self.loadIdList(key: Self.sentReportIdsKey)
        // No disk work in init (cycle 741): the launch
        // breadcrumb is ring-only here, and the previous-run
        // load + first persist + auto-upload run in order on
        // the serial IO queue. Any earlier breadcrumb,
        // persist, read, or attach claims the load
        // synchronously first (load-before-overwrite), so the
        // previous context can neither be overwritten unread
        // nor rotated away before it loads.
        recordBreadcrumb(
            category: "lifecycle",
            message: "AutoBugReporter initialized",
            persist: false
        )
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            self.loadPreviousRunContextIfNeeded()
            self.persistSessionContext()
            if Self.shouldAutoUpload() {
                self.uploadPendingReports()
            }
        }
    }

    /// Execute non-crash diagnostics I/O on the serial background queue so
    /// refreshes observe all previously enqueued dismiss/reopen/note writes
    /// in FIFO order without blocking `@MainActor`.
    func performBackgroundIO<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            ioQueue.async {
                continuation.resume(returning: work())
            }
        }
    }

    /// Wait for all previously enqueued non-crash diagnostics disk writes
    /// on the serial background queue to finish.
    func flushBackgroundIO() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            ioQueue.async {
                continuation.resume()
            }
        }
    }

    // MARK: - Settings (UserDefaults; the D-BUG-5 pattern)

    /// Automatic capture on/off — a NEW key (the Android
    /// `bugAutoCaptureEnabled`); absent reads ON, never OFF.
    static let autoCaptureKey = "linkpoint.diagnostics.autoCapture"

    static var autoCaptureEnabled: Bool {
        get { (UserDefaults.standard.object(forKey: autoCaptureKey) as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoCaptureKey) }
    }

    /// Automatic upload on/off — the EXISTING auto-send toggle
    /// (D-BUG-5), not a second setting: on iOS, auto-upload IS
    /// auto-send.
    static var autoUploadEnabled: Bool {
        get { DiagnosticsSettings.autoSend }
        set { DiagnosticsSettings.autoSend = newValue }
    }

    /// The upload endpoint — the override or the build-configured
    /// Info.plist collector endpoint.
    static var uploadEndpoint: String {
        DiagnosticsSettings.effectiveEndpoint
    }

    /// The collector bearer auth key from Info.plist (`BUG_REPORT_KEY`).
    static var uploadAuthKey: String {
        DiagnosticsSettings.authKey
    }

    /// Whether this process is a test harness (XCTest linked).
    /// The iOS form of Android's `context != null` (cycle 176,
    /// Android 98b61e9e): a test harness has no real app context —
    /// no real user, no real session — so reports captured there
    /// are synthetic. In a real Appetize / device run XCTest is
    /// not linked and this is false.
    static var isTestHarness: Bool { NSClassFromString("XCTestCase") != nil }

    /// Mirror of Android 98b61e9e `shouldAutoUpload()`: automatic
    /// (unsolicited) uploads only ever run in a real app run, with
    /// auto-send on, against a valid endpoint, and with a non-empty
    /// collector auth key. Explicit flushes (`flushBugReports` /
    /// the sheet's Send now / manual capture) are NOT gated by
    /// this — they are user actions.
    static func shouldAutoUpload(
        isTestHarness: Bool = AutoBugReporter.isTestHarness,
        autoUploadEnabled: Bool = AutoBugReporter.autoUploadEnabled,
        endpoint: String = AutoBugReporter.uploadEndpoint,
        authKey: String = AutoBugReporter.uploadAuthKey
    ) -> Bool {
        !isTestHarness
            && autoUploadEnabled
            && isValidEndpoint(endpoint)
            && !authKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Validates the endpoint via `DiagnosticsSettings.isValidEndpoint(_:)`
    /// (`URLComponents`-backed: `https` with a non-empty host, or `http` with
    /// an exact loopback host `127.0.0.1`, `localhost`, or `::1`, and no
    /// embedded credentials).
    static func isValidEndpoint(_ raw: String) -> Bool {
        DiagnosticsSettings.isValidEndpoint(raw)
    }

    // MARK: - Breadcrumbs

    /// Record one breadcrumb: sanitized, capped at 240 chars,
    /// kept in the 60-item ring (oldest dropped) AND mirrored
    /// into `DiagnosticsLog` so it lands in the report's
    /// `logTail`. The ring itself is what the sheet displays.
    func recordBreadcrumb(
        category: String,
        message: String,
        persist: Bool = true
    ) {
        let clean = String(ReportRedactor.redact(message).prefix(Self.breadcrumbMaxLength))
        let crumb = AutoBugBreadcrumb(
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
            category: category,
            message: clean
        )
        lock.lock()
        breadcrumbRing.append(crumb)
        while breadcrumbRing.count > Self.maxBreadcrumbs { breadcrumbRing.removeFirst() }
        lock.unlock()
        DiagnosticsLog.i(tag: "crumb.\(category)", message: clean)
        if persist { persistSessionContext() }
    }

    /// Record the visible screen/tab; persisted so a
    /// previous-run crash report names where the user was
    /// (Android `noteCurrentScreen`). A blank or unchanged
    /// screen records nothing.
    func noteCurrentScreen(_ screen: String) {
        let clean = String(
            ReportRedactor.redact(screen)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(60)
        )
        lock.lock()
        let unchanged = clean.isEmpty || clean == _currentScreen
        if !unchanged { _currentScreen = clean }
        lock.unlock()
        guard !unchanged else { return }
        recordBreadcrumb(category: "nav", message: "Screen: \(clean)")
    }

    private func sessionContextURL() -> URL? {
        (sessionContextDirectory ?? DiagnosticsStore.bugReportsDirectory())?
            .appendingPathComponent(Self.sessionContextFileName, isDirectory: false)
    }

    static func loadPersistedSessionContext(
        in directory: URL? = nil
    ) -> PersistedSessionContext? {
        guard let url = (directory ?? DiagnosticsStore.bugReportsDirectory())?
                .appendingPathComponent(sessionContextFileName, isDirectory: false),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(
                  PersistedSessionContext.self, from: data
              ) else {
            return nil
        }
        return decoded.sanitized()
    }

    /// Persist breadcrumbs + last session snapshot atomically
    /// (tmp + fsync + rename), redacted before write.
    /// Synchronous and bounded (<=60 crumbs): breadcrumb call
    /// sites are sparse, and a queued async write is exactly
    /// what a hard kill loses. Best-effort — a failed write
    /// never breaks the caller. Re-entrancy (a context
    /// provider that itself records a breadcrumb) is refused
    /// rather than recursed.
    func persistSessionContext() {
        // Load-before-overwrite, serialized with the deferred
        // init load (cycle 741).
        loadPreviousRunContextIfNeeded()
        persistCondition.lock()
        while persistingSessionContext {
            // Re-entrancy (a context provider that itself
            // records a breadcrumb) is refused rather than
            // recursed; a persist on another thread is waited
            // out so the newest state is never dropped.
            if persistingThread === Thread.current {
                persistCondition.unlock()
                return
            }
            persistCondition.wait()
        }
        persistingSessionContext = true
        persistingThread = Thread.current
        persistCondition.unlock()
        defer {
            persistCondition.lock()
            persistingSessionContext = false
            persistingThread = nil
            persistCondition.broadcast()
            persistCondition.unlock()
        }
        lock.lock()
        let crumbs = breadcrumbRing
        let screen = _currentScreen
        lock.unlock()
        let snap = contextProvider?()
        let context = PersistedSessionContext(
            savedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            currentScreen: snap.flatMap {
                $0.currentScreen.isEmpty || $0.currentScreen == "—"
                    ? nil : $0.currentScreen
            } ?? screen,
            gridName: snap?.gridName ?? "—",
            avatarName: snap?.avatarName ?? "—",
            regionName: snap?.regionName ?? "—",
            connectionState: snap?.connectionState ?? "—",
            layoutPack: snap?.layoutPack ?? "—",
            palette: snap?.palette ?? "—",
            breadcrumbs: crumbs,
            telemetryLines: Array((snap?.telemetryLines ?? []).suffix(20))
        ).sanitized()
        guard let url = sessionContextURL(),
              let directory = sessionContextDirectory
                  ?? DiagnosticsStore.bugReportsDirectory(),
              let data = try? JSONEncoder().encode(context) else {
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            let tmp = url.appendingPathExtension("tmp")
            _ = FileManager.default.createFile(atPath: tmp.path, contents: nil)
            let handle = try FileHandle(forWritingTo: tmp)
            defer { try? handle.close() }
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            // Atomic replace: readers never observe the file
            // absent between a remove and a move.
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(
                    url, withItemAt: tmp
                )
            } else {
                try FileManager.default.moveItem(at: tmp, to: url)
            }
        } catch {
            // Best-effort: the in-memory ring still serves this
            // run's reports; only the previous-run attachment
            // is lost.
        }
    }

    /// The breadcrumb ring, oldest first — for the sheet.
    var breadcrumbs: [AutoBugBreadcrumb] {
        lock.lock()
        defer { lock.unlock() }
        return breadcrumbRing
    }

    /// How many times the report with this fingerprint has been
    /// captured this run (1 on first capture). In-memory only —
    /// schema v1 has no occurrenceCount field (D73.1).
    func occurrenceCount(fingerprint: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return occurrenceCounts[fingerprint] ?? 0
    }

    // MARK: - Fingerprint (dedup)

    /// The Android `BugReportSanitizer.fingerprint` shape: a
    /// stable SHA-256 over severity + exception class + the top
    /// five stack frames — first 12 bytes as 24 hex chars.
    /// Swift form: `kind` stands in for severity (schema v1 has
    /// no severity enum — D73.1), and the frame filter looks for
    /// lines starting with `"at "`; Swift details carry no such
    /// frames (D73.4). Frame-less details fold in the normalized
    /// native trace head (Android `44541f07`): seeding those on
    /// title alone made every native crash on every device share
    /// one fingerprint, identical to the synthetic seed report,
    /// so real crashes deduped against the seed instead of
    /// grouping by their own top frame. A detail with no trace
    /// head at all still seeds on the title, unchanged.
    static func fingerprint(
        kind: BugReportKind,
        exceptionClass: String?,
        title: String,
        detail: String
    ) -> String {
        let topFrames = detail
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("at ") }
            .prefix(5)
            .joined(separator: "|")
        var seed = "\(kind.rawValue)|"
        seed += exceptionClass ?? String(title.prefix(80))
        seed += "|"
        if !topFrames.isEmpty {
            seed += topFrames
        } else {
            let nativeHead = nativeTraceHead(detail: detail)
            seed += nativeHead.isEmpty ? String(title.prefix(120)) : "native:\(nativeHead)"
        }
        let digestBytes = sha256Bytes(Data(seed.utf8))
        return digestBytes.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// Normalized, device-stable head of a native / tombstone /
    /// signal / NSException trace; `""` if none found. Android
    /// `nativeTraceHead` (`44541f07`) in iOS terms: signal name,
    /// fault-address class (null / low / ptr / unknown — never
    /// the pointer itself), the top five native frames as
    /// library-or-image basename + symbol with addresses and
    /// offsets stripped, an abort/cause line, or library lines
    /// from binary-tombstone string extraction. Apple
    /// `callStackSymbols` frames (`<index> <image> <address>
    /// <symbol> + <offset>`) are read beside the Android
    /// tombstone form (`#<index> pc <address> <library>
    /// (<symbol>+<offset>)`), so the same crash groups across
    /// devices and a different top frame differs.
    static func nativeTraceHead(detail: String) -> String {
        if detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ""
        }
        var parts: [String] = []
        if let signal = firstCapture(#"\b(SIG[A-Z]+)\b"#, in: detail) {
            parts.append("signal=\(signal)")
        }
        if let raw = firstCapture(#"(?i)fault addr\s+(0x[0-9a-fA-F]+|\S+)"#, in: detail) {
            var hex = raw
            if hex.hasPrefix("0x") || hex.hasPrefix("0X") {
                hex = String(hex.dropFirst(2))
            }
            let faultClass: String
            if let addr = UInt64(hex, radix: 16) {
                faultClass = addr == 0 ? "null" : (addr < 0x10000 ? "low" : "ptr")
            } else {
                faultClass = "unknown"
            }
            parts.append("fault=\(faultClass)")
        }
        var frames = 0
        for line in detail.components(separatedBy: "\n") {
            if frames >= 5 {
                break
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let frame = nativeFrame(trimmed) else {
                continue
            }
            // Skip signal-trampoline frames: they head every
            // native crash and would make distinct crashes look
            // alike if the real frames are absent (Android skips
            // symbol-less libc/libdl frames; Apple spells the
            // trampoline `_sigtramp`).
            if frame.symbol == "_sigtramp" {
                continue
            }
            if frame.symbol.isEmpty
                && (frame.library.hasPrefix("libc") || frame.library.hasPrefix("libdl")) {
                continue
            }
            parts.append(
                frame.symbol.isEmpty ? frame.library : "\(frame.library):\(frame.symbol)"
            )
            frames += 1
        }
        for line in detail.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Abort message:") || trimmed.hasPrefix("Cause:") {
                parts.append(String(strippingHexAddresses(trimmed).prefix(120)))
                break
            }
        }
        // Binary-tombstone string extraction: no structured
        // frames, but the extracted lines still name libraries
        // or symbols. Use the first few library-bearing lines,
        // addresses stripped.
        if frames == 0 && parts.count <= 2 {
            let libraryLines = detail
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter {
                    ($0.contains(".so") || $0.contains(".dylib"))
                        && !$0.hasPrefix("ApplicationExitInfo")
                }
                .map {
                    String(
                        strippingHexAddresses($0.components(separatedBy: "/").last ?? $0)
                            .prefix(100)
                    )
                }
                .prefix(3)
            parts.append(contentsOf: libraryLines)
        }
        return parts.joined(separator: "|")
    }

    /// One native frame as (library/image basename, symbol with
    /// any `+offset` stripped), from either the Android
    /// tombstone form or the Apple `callStackSymbols` form;
    /// `nil` for any other line.
    private static func nativeFrame(_ line: String) -> (library: String, symbol: String)? {
        if let groups = captures(
            #"^#\d+\s+pc\s+[0-9a-fA-F]+\s+(\S+)(?:\s+\(([^)]*)\))?"#, in: line
        ) {
            let library = groups[0].components(separatedBy: "/").last ?? groups[0]
            var symbol = groups.count > 1
                ? groups[1].trimmingCharacters(in: .whitespaces) : ""
            if let plus = symbol.lastIndex(of: "+"),
                !symbol[symbol.index(after: plus)...].isEmpty,
                symbol[symbol.index(after: plus)...].allSatisfy(\.isNumber) {
                symbol = String(symbol[..<plus])
                    .trimmingCharacters(in: .whitespaces)
            }
            return (library, symbol)
        }
        if let groups = captures(
            #"^\d+\s+(\S+)\s+0x[0-9a-fA-F]+\s+(.+?)\s+\+\s+\d+$"#, in: line
        ) {
            return (groups[0], groups[1].trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        captures(pattern, in: text)?.first
    }

    /// Capture groups of the first match, `""` for a group that
    /// did not participate; `nil` when the pattern does not
    /// match (or does not compile — patterns here are fixed).
    private static func captures(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(
                in: text, range: NSRange(text.startIndex..., in: text)
            )
        else {
            return nil
        }
        return (1 ..< match.numberOfRanges).map { index in
            let range = match.range(at: index)
            guard range.location != NSNotFound,
                let swiftRange = Range(range, in: text)
            else {
                return ""
            }
            return String(text[swiftRange])
        }
    }

    private static func strippingHexAddresses(_ line: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"0x[0-9a-fA-F]+"#) else {
            return line
        }
        return regex.stringByReplacingMatches(
            in: line,
            range: NSRange(line.startIndex..., in: line),
            withTemplate: "0x#"
        )
    }

    static func sha256Bytes(_ data: Data) -> [UInt8] {
        #if canImport(CryptoKit)
            return Array(SHA256.hash(data: data))
        #else
            return portableSHA256(Array(data))
        #endif
    }

    #if !canImport(CryptoKit)
        private static func portableSHA256(_ message: [UInt8]) -> [UInt8] {
            let k: [UInt32] = [
                0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
                0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
                0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
                0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
                0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
                0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
                0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
                0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
            ]
            var h: [UInt32] = [
                0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
            ]
            var padded = message
            let bitLength = UInt64(message.count) * 8
            padded.append(0x80)
            while (padded.count % 64) != 56 { padded.append(0x00) }
            for shift in stride(from: 56, through: 0, by: -8) {
                padded.append(UInt8((bitLength >> shift) & 0xff))
            }
            func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
            for chunkStart in stride(from: 0, to: padded.count, by: 64) {
                var w = [UInt32](repeating: 0, count: 64)
                for i in 0 ..< 16 {
                    let b = chunkStart + i * 4
                    w[i] = (UInt32(padded[b]) << 24)
                        | (UInt32(padded[b + 1]) << 16)
                        | (UInt32(padded[b + 2]) << 8)
                        | UInt32(padded[b + 3])
                }
                for i in 16 ..< 64 {
                    let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                    let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                    w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
                }
                var a = h[0], b = h[1], c = h[2], d = h[3]
                var e = h[4], f = h[5], g = h[6], hh = h[7]
                for i in 0 ..< 64 {
                    let sigma1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                    let ch = (e & f) ^ ((~e) & g)
                    let temp1 = hh &+ sigma1 &+ ch &+ k[i] &+ w[i]
                    let sigma0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                    let maj = (a & b) ^ (a & c) ^ (b & c)
                    let temp2 = sigma0 &+ maj
                    hh = g; g = f; f = e; e = d &+ temp1
                    d = c; c = b; b = a; a = temp1 &+ temp2
                }
                h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d
                h[4] &+= e; h[5] &+= f; h[6] &+= g; h[7] &+= hh
            }
            var out: [UInt8] = []
            out.reserveCapacity(32)
            for word in h {
                out.append(UInt8((word >> 24) & 0xff))
                out.append(UInt8((word >> 16) & 0xff))
                out.append(UInt8((word >> 8) & 0xff))
                out.append(UInt8(word & 0xff))
            }
            return out
        }
    #endif

    // MARK: - Capture

    /// Capture a Swift error as a report. Returns the report id,
    /// or nil when auto-capture is off (a MANUAL capture always
    /// captures — the Android `USER_FEEDBACK` exception). Swift
    /// `Error` carries no stack trace (D73.4): the detail is the
    /// error's description, and the real call stack comes only
    /// from the NSException leg. A repeat of a fingerprint
    /// already captured this run returns the ORIGINAL id and
    /// bumps its in-memory occurrence count — the report file
    /// keeps the first capture (no update API exists on the
    /// schema-v1 reporter).
    @discardableResult
    func captureException(
        _ error: Error,
        kind: BugReportKind = .error,
        title: String? = nil,
        exceptionClass: String? = nil
    ) -> String? {
        if !Self.autoCaptureEnabled && kind != .manual { return nil }
        let message = "\(error)"
        let resolvedTitle = title ?? "\(type(of: error)): \(String(message.prefix(80)))"
        return capture(
            kind: kind,
            title: resolvedTitle,
            detail: message,
            exceptionClass: exceptionClass ?? "\(type(of: error))"
        )
    }

    /// Capture a named event as a report (the Android
    /// `captureEvent`): severity is the report kind, `details`
    /// becomes the detail, `userNotes` goes into the report
    /// context under `"userNotes"` — schema v1 has no userNotes
    /// field (D73.1), and the context map is the shell-curated
    /// place for it (never a credential — redacted at capture).
    @discardableResult
    func captureEvent(
        kind: BugReportKind,
        title: String,
        message: String,
        details: String = "",
        userNotes: String = ""
    ) -> String? {
        if !Self.autoCaptureEnabled && kind != .manual { return nil }
        let detail = details.isEmpty ? message : "\(message)\n\(details)"
        if !userNotes.isEmpty {
            reporter.setContext(
                key: "userNotes",
                value: String(ReportRedactor.redact(userNotes).prefix(Self.userNotesMaxLength))
            )
        }
        return capture(kind: kind, title: title, detail: detail, exceptionClass: nil)
    }

    private func capture(
        kind: BugReportKind,
        title: String,
        detail: String,
        exceptionClass: String?
    ) -> String {
        let cleanTitle = String(ReportRedactor.redact(title).prefix(Self.titleMaxLength))
        let fp = Self.fingerprint(
            kind: kind, exceptionClass: exceptionClass, title: cleanTitle, detail: detail
        )
        lock.lock()
        if let existing = fingerprintIndex[fp] {
            occurrenceCounts[fp, default: 1] += 1
            lock.unlock()
            recordBreadcrumb(category: "dedup", message: "Repeat occurrence of \(fp)")
            return existing
        }
        lock.unlock()
        pushSessionContext()
        let id = reporter.capture(kind: kind, title: cleanTitle, detail: detail, syncToDisk: kind == .crash)
        lock.lock()
        fingerprintIndex[fp] = id
        occurrenceCounts[fp] = 1
        lock.unlock()
        if kind == .crash {
            // The unacknowledged-crash id is written synchronously
            // (fsync) so a relaunch finds this crash even if the
            // process dies before anything else runs (D84.3).
            _ = DiagnosticsStore.saveUnacknowledgedCrashId(id)
            refreshPendingCrashPrompt()
        }
        return id
    }

    /// Push the session snapshot's non-default fields into the
    /// reporter's session context (grid/avatar already live
    /// there). Telemetry lines go to the log buffer, so they land
    /// in `logTail`.
    private func pushSessionContext() {
        guard let snap = contextProvider?() else { return }
        if snap.currentScreen != "—" { reporter.setContext(key: "screen", value: snap.currentScreen) }
        if snap.gridName != "—" { reporter.setContext(key: "grid", value: snap.gridName) }
        if snap.avatarName != "—" { reporter.setContext(key: "avatar", value: snap.avatarName) }
        if snap.regionName != "—" { reporter.setContext(key: "region", value: snap.regionName) }
        if snap.connectionState != "—" { reporter.setContext(key: "connectionState", value: snap.connectionState) }
        if snap.layoutPack != "—" { reporter.setContext(key: "layoutPack", value: snap.layoutPack) }
        if snap.palette != "—" { reporter.setContext(key: "palette", value: snap.palette) }
        for line in snap.telemetryLines {
            DiagnosticsLog.i(tag: "telemetry", message: ReportRedactor.redact(line))
        }
    }

    // MARK: - Review / delete

    /// Whether this report still awaits the user's review — the
    /// iOS form of Android's `isUnacknowledgedCrash` (PR #20):
    /// a CRASH-kind report (D84.4) that is still queued and
    /// neither reviewed nor sent. The prompt logic and the
    /// login-screen gate both read this, never the raw kind.
    func isUnacknowledgedCrash(_ report: BugReport) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return isUnacknowledgedCrashLocked(report)
    }

    /// Whether a report ID has already been marked reviewed or sent.
    func isReportReviewed(_ reportId: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return _reviewedReportIds.contains(reportId) || _sentReportIds.contains(reportId)
    }

    private func isUnacknowledgedCrashLocked(_ report: BugReport) -> Bool {
        report.kind == .crash
            && !_reviewedReportIds.contains(report.id)
            && !_sentReportIds.contains(report.id)
    }

    /// The pending crash, preferring the synchronously stored
    /// unacknowledged id (D84.3) when it still names an
    /// unacknowledged crash, else the first unacknowledged
    /// crash in the queue, oldest first — the iOS form of
    /// Android's `selectPendingCrash` (PR #20).
    private func selectPendingCrashLocked(_ reports: [BugReport], preferredId: String?) -> BugReport? {
        if let preferredId, !preferredId.isEmpty,
           let preferred = reports.first(where: { $0.id == preferredId && isUnacknowledgedCrashLocked($0) }) {
            return preferred
        }
        return reports.first { isUnacknowledgedCrashLocked($0) }
    }

    /// Recompute the pending-crash prompt from preloaded reports without
    /// performing any disk I/O.
    @discardableResult
    func refreshPendingCrashPrompt(
        from reports: [BugReport],
        preferredId: String? = nil
    ) -> BugReport? {
        lock.lock()
        let selected = selectPendingCrashLocked(reports, preferredId: preferredId)
        _pendingCrashPrompt = selected
        lock.unlock()
        return selected
    }

    /// Recompute the pending-crash prompt from the queue: the
    /// stored unacknowledged id wins when it still names an
    /// unacknowledged crash, else the first unacknowledged
    /// CRASH-kind report, oldest first. Schema v1 has no
    /// `reviewed` flag (D73.1), so "unreviewed" means "still
    /// queued and in neither the reviewed nor the sent list"
    /// (D84.2).
    func refreshPendingCrashPrompt() {
        let queued = attachPreviousRunContext(to: reporter.pendingReports())
        let preferredId = DiagnosticsStore.loadUnacknowledgedCrashId()
        refreshPendingCrashPrompt(from: queued, preferredId: preferredId)
    }

    /// Attach the previous run's persisted context to every
    /// eligible unacknowledged previous-run crash in the queue
    /// (Android attaches it to each exit-info report), save
    /// the enriched reports back, and rotate the context away
    /// so it is never attached to a later, unrelated report.
    /// Eligibility: CRASH kind, unreviewed/unsent, queued
    /// before this run started, inside the `forExit` window,
    /// and not already enriched. Returns the queue with any
    /// enriched reports replaced.
    private func attachPreviousRunContext(to reports: [BugReport]) -> [BugReport] {
        // Claim the deferred load before rotating the context
        // away; consuming first would let the late IO-queue
        // load resurrect it for a later, unrelated report.
        loadPreviousRunContextIfNeeded()
        previousContextLock.lock()
        let previous = _previousRunContext
        _previousRunContext = nil
        previousContextLoadPolicy.consume()
        previousContextLock.unlock()
        lock.lock()
        let reviewed = Set(_reviewedReportIds)
        let sent = Set(_sentReportIds)
        lock.unlock()
        guard let previous else { return reports }
        return reports.map { report in
            guard report.kind == .crash,
                  !reviewed.contains(report.id),
                  !sent.contains(report.id),
                  report.epochMs < initMs,
                  let context = previous.forExit(exitTimestampMs: report.epochMs),
                  let enriched = Self.enrichedReport(report, with: context),
                  let data = try? JSONEncoder().encode(enriched),
                  let json = String(data: data, encoding: .utf8),
                  DiagnosticsStore.save(id: report.id, json: json) else {
                return report
            }
            return enriched
        }
    }

    /// One report enriched with the previous run's context:
    /// absent context keys filled from the persisted values
    /// (never overwriting what the crash capture itself
    /// recorded), breadcrumbs + telemetry appended to
    /// `logTail` under a header, and a
    /// `previousRunContext=attached` marker so a second scan
    /// never enriches twice. Nil when already enriched.
    static func enrichedReport(
        _ report: BugReport,
        with context: PersistedSessionContext
    ) -> BugReport? {
        guard report.context["previousRunContext"] != "attached" else {
            return nil
        }
        var enriched = report
        let fills: [(String, String)] = [
            ("screen", context.currentScreen),
            ("grid", context.gridName),
            ("avatar", context.avatarName),
            ("region", context.regionName),
            ("connectionState", context.connectionState),
            ("layoutPack", context.layoutPack),
            ("palette", context.palette),
        ]
        for (key, value) in fills
            where !value.isEmpty && value != "—"
            && (enriched.context[key] ?? "").isEmpty {
            enriched.context[key] = value
        }
        let header = "Previous run breadcrumbs (persisted session context):"
        if !enriched.logTail.contains(header) {
            enriched.logTail.append(header)
            for crumb in context.breadcrumbs {
                enriched.logTail.append("[\(crumb.category)] \(crumb.message)")
            }
            for line in context.telemetryLines {
                enriched.logTail.append("telemetry: \(line)")
            }
        }
        enriched.context["previousRunContext"] = "attached"
        return enriched
    }

    /// Mark a report reviewed. With `dismiss: true` the report
    /// is ALSO deleted from the queue (the Android DISMISSED
    /// transition, in iOS form — the file is gone, so the prompt
    /// can never resurface it). Either way the id joins the
    /// persisted reviewed list, so a merely-reviewed crash does
    /// not re-prompt on the next launch (the cycle-73 gap: the
    /// old in-memory-only review re-prompted after relaunch).
    func markReviewed(reportId: String, dismiss: Bool = false) {
        lock.lock()
        rememberId(reportId, in: &_reviewedReportIds)
        let reviewedSnapshot = _reviewedReportIds
        let shouldRefreshPrompt = _pendingCrashPrompt?.id == reportId
        if dismiss {
            fingerprintIndex = fingerprintIndex.filter { $0.value != reportId }
        }
        lock.unlock()
        persistIdList(reviewedSnapshot, key: Self.reviewedReportIdsKey)
        if dismiss {
            _ = DiagnosticsStore.delete(id: reportId)
        }
        if shouldRefreshPrompt {
            refreshPendingCrashPrompt()
        }
    }

    /// Dismisses the post-crash popup on LoginView and marks every
    /// unacknowledged crash reviewed so the dialog does not reappear
    /// on subsequent launches — the iOS form of Android's
    /// `dismissCrashPrompt` (PR #20). In-memory state updates
    /// immediately; file I/O runs on the serial background queue so
    /// `@MainActor` never blocks on directory scans or disk writes.
    func dismissCrashPrompt(_ reportId: String? = nil, knownCrashIds: [String]? = nil) {
        lock.lock()
        let targetId = reportId ?? _pendingCrashPrompt?.id
        if let knownCrashIds {
            for id in knownCrashIds {
                rememberId(id, in: &_reviewedReportIds)
            }
        }
        if let targetId {
            rememberId(targetId, in: &_reviewedReportIds)
        }
        _pendingCrashPrompt = nil
        let reviewedSnapshot = _reviewedReportIds
        lock.unlock()
        persistIdList(reviewedSnapshot, key: Self.reviewedReportIdsKey)

        ioQueue.async { [weak self] in
            guard let self = self else { return }
            if knownCrashIds == nil {
                let queued = self.reporter.pendingReports()
                self.lock.lock()
                var updated = false
                for report in queued where self.isUnacknowledgedCrashLocked(report) {
                    self.rememberId(report.id, in: &self._reviewedReportIds)
                    updated = true
                }
                let updatedSnapshot = self._reviewedReportIds
                self.lock.unlock()
                if updated {
                    self.persistIdList(updatedSnapshot, key: Self.reviewedReportIdsKey)
                }
            }
            _ = DiagnosticsStore.saveUnacknowledgedCrashId(nil)
        }
    }

    /// Reopens a dismissed crash prompt — the iOS form of
    /// Android's `reopenCrashPrompt` (PR #20). The id leaves the
    /// reviewed list (a SENT id stays sent, as on Android:
    /// DISMISSED reopens to PENDING, SENT stays SENT), in-memory
    /// prompt state updates immediately when `report` is provided,
    /// and the unacknowledged id is persisted on the serial
    /// background queue.
    func reopenCrashPrompt(_ reportId: String, report: BugReport? = nil) {
        lock.lock()
        _reviewedReportIds.removeAll { $0 == reportId }
        let reviewedSnapshot = _reviewedReportIds
        if let report {
            _pendingCrashPrompt = report
        }
        lock.unlock()
        persistIdList(reviewedSnapshot, key: Self.reviewedReportIdsKey)

        ioQueue.async { [weak self] in
            guard let self = self else { return }
            if report != nil {
                _ = DiagnosticsStore.saveUnacknowledgedCrashId(reportId)
            } else if let target = self.reporter.pendingReport(id: reportId) {
                self.lock.lock()
                let stillUnreviewed = !self._reviewedReportIds.contains(reportId)
                if stillUnreviewed {
                    self._pendingCrashPrompt = target
                }
                self.lock.unlock()
                if stillUnreviewed {
                    _ = DiagnosticsStore.saveUnacknowledgedCrashId(reportId)
                }
            }
        }
    }

    /// Delete one report from the queue (and drop its dedup
    /// entry, so a later repeat captures fresh).
    func deleteReport(reportId: String) {
        _ = DiagnosticsStore.delete(id: reportId)
        lock.lock()
        fingerprintIndex = fingerprintIndex.filter { $0.value != reportId }
        _reviewedReportIds.removeAll { $0 == reportId }
        _sentReportIds.removeAll { $0 == reportId }
        let reviewedSnapshot = _reviewedReportIds
        let sentSnapshot = _sentReportIds
        let shouldRefreshPrompt = _pendingCrashPrompt?.id == reportId
        lock.unlock()
        persistIdList(reviewedSnapshot, key: Self.reviewedReportIdsKey)
        persistIdList(sentSnapshot, key: Self.sentReportIdsKey)
        if shouldRefreshPrompt {
            refreshPendingCrashPrompt()
        }
    }

    /// Delete every queued report and clear the prompt. The
    /// in-memory dedup index goes with them, as do the
    /// persisted reviewed/sent lists and the stored
    /// unacknowledged id.
    func clearAll() {
        for (id, _) in DiagnosticsStore.loadAll() {
            _ = DiagnosticsStore.delete(id: id)
        }
        lock.lock()
        fingerprintIndex.removeAll()
        occurrenceCounts.removeAll()
        _reviewedReportIds.removeAll()
        _sentReportIds.removeAll()
        _pendingCrashPrompt = nil
        let reviewedSnapshot = _reviewedReportIds
        let sentSnapshot = _sentReportIds
        lock.unlock()
        persistIdList(reviewedSnapshot, key: Self.reviewedReportIdsKey)
        persistIdList(sentSnapshot, key: Self.sentReportIdsKey)
        _ = DiagnosticsStore.saveUnacknowledgedCrashId(nil)
    }

    /// Effective bug-reports directory byte cap (Android
    /// `maxReportsDirBytes`).
    var maxReportsDirBytes: Int64 {
        DiagnosticsStore.maxReportsDirBytes
    }

    /// Update the byte cap in place; lowering it enforces
    /// immediately (Android `updateMaxReportsDirBytes`).
    func updateMaxReportsDirBytes(_ newMaxBytes: Int64) {
        DiagnosticsStore.updateMaxReportsDirBytes(newMaxBytes)
    }

    /// Total bytes stored under `bug-reports/` (Android
    /// `totalReportsDirBytes`).
    func totalReportsDirBytes() -> Int64 {
        DiagnosticsStore.totalBytes()
    }

    /// Reclaim up to `bytesToFree` bytes for low-disk sweeps
    /// (Android `reclaimBytes`): only reviewed/sent non-crash
    /// reports are eligible, oldest first; the newest report
    /// and the unacknowledged crash are preserved.
    /// Session 1495 AssetCacheManager registration
    /// (Android `CONTRIBUTOR_BUG_REPORTS`,
    /// purgePriority 4). Reclaim keeps the s1492
    /// protections: only reviewed/sent non-crash
    /// reports, newest and unacknowledged crash kept.
    func bugReportsExternalStorageContributor() -> ExternalStorageContributor {
        ExternalStorageContributor(
            id: AssetCacheManager.contributorBugReports,
            purgePriority: 4,
            bytesUsedProvider: { [weak self] in
                self?.totalReportsDirBytes() ?? 0
            },
            reclaimer: { [weak self] bytesToFree in
                guard let self else { return PurgeResult() }
                let result = reclaimStoredReportBytes(bytesToFree)
                return PurgeResult(
                    filesRemoved: result.filesRemoved,
                    bytesFreed: result.bytesFreed
                )
            }
        )
    }

    @discardableResult
    func reclaimStoredReportBytes(
        _ bytesToFree: Int64
    ) -> DiagnosticsReclaimResult {
        lock.lock()
        let reviewed = Set(_reviewedReportIds)
        let sent = Set(_sentReportIds)
        lock.unlock()
        let reclaimable = Set(
            reporter.pendingReports()
                .filter {
                    $0.kind != .crash
                        && (reviewed.contains($0.id) || sent.contains($0.id))
                }
                .map(\.id)
        )
        return DiagnosticsStore.reclaimBytes(
            bytesToFree,
            reclaimableIds: reclaimable,
            protectedId: DiagnosticsStore.loadUnacknowledgedCrashId()
        )
    }

    // MARK: - Upload

    /// Flush the queue on a background Task (the Android
    /// `uploadPendingReportsAsync` — the schema-v1 reporter
    /// flushes oldest-first and deletes only on a 2xx). A second
    /// concurrent flush returns 0 inside the reporter.
    func uploadPendingReports() {
        guard DiagnosticsSettings.isCollectorConfigured(
            endpoint: Self.uploadEndpoint, authKey: Self.uploadAuthKey
        ) else { return }
        Task {
            _ = await reporter.flush()
        }
    }

    /// Upload one report now. The schema-v1 reporter has no
    /// per-report upload (its flush sends oldest-first), so this
    /// delegates to the full flush — the report goes out in queue
    /// order, not first. Documented, not faked: there is no
    /// single-report POST on iOS.
    func uploadReportNow(reportId: String) {
        guard reporter.pendingReport(id: reportId) != nil else { return }
        uploadPendingReports()
    }

    // MARK: - GitHub Send (PR #20)

    /// The GitHub payload for a report, with no side effects —
    /// the dialog's live preview (Android `remember(report,
    /// notes) { GitHubBugReportBuilder.build(...) }`) and the
    /// sheet's status notices read this; the send below is the
    /// only path that copies, opens, or marks anything.
    func githubPayload(
        for report: BugReport,
        additionalNotes: String = "",
        deviceDescription: String? = nil
    ) -> GitHubIssuePayload {
        let latest = reporter.pendingReport(id: report.id) ?? report
        return buildGitHubPayload(
            for: latest,
            additionalNotes: additionalNotes,
            deviceDescription: deviceDescription
        )
    }

    private func buildGitHubPayload(
        for report: BugReport,
        additionalNotes: String,
        deviceDescription: String?
    ) -> GitHubIssuePayload {
        let (fingerprint, occurrences): (String?, Int) = {
            lock.lock()
            defer { lock.unlock() }
            guard let fp = fingerprintIndex.first(where: { $0.value == report.id })?.key else {
                return (nil, 1)
            }
            return (fp, occurrenceCounts[fp] ?? 1)
        }()
        return GitHubBugReportBuilder.build(
            report: report,
            fingerprint: fingerprint,
            occurrenceCount: occurrences,
            breadcrumbs: breadcrumbs,
            additionalNotes: additionalNotes,
            fullMarkdown: markdown(for: report),
            deviceDescription: deviceDescription
        )
    }

    /// Update a queued report's user notes (the Android
    /// `updateUserNotes`, PR #20): the note is redacted, capped
    /// at 2000 chars, stored in the report's context under
    /// `"userNotes"` — schema v1 has no userNotes field (D73.1),
    /// and the context map is the shell-curated place for it —
    /// and saved atomically without blocking on `fsync`. Returns
    /// false when the report is not queued.
    @discardableResult
    func updateUserNotes(reportId: String, notes: String) -> Bool {
        guard var report = reporter.pendingReport(id: reportId) else { return false }
        let clean = String(ReportRedactor.redact(notes).prefix(Self.userNotesMaxLength))
        report.context["userNotes"] = clean
        guard let encoded = try? JSONEncoder().encode(report),
              let updated = String(data: encoded, encoding: .utf8) else {
            return false
        }
        return DiagnosticsStore.save(id: reportId, json: updated, forceSync: false)
    }

    /// Builds a sanitized, URL-encoded GitHub new-issue URL for
    /// `Kaleaon/Linkpoint-Apple`, copies the full sanitized
    /// Markdown report to the pasteboard, opens the issue URL
    /// through `urlOpener`, and marks the crash acknowledged so
    /// the popup will not repeat — the iOS form of Android's
    /// `sendBugReportToGitHub` (PR #20). `urlOpener` is the
    /// view's `openURL` environment value: SwiftUI's opener
    /// reports no result, so `launched` means "the URL was
    /// handed to the system opener" — when there is no opener
    /// at all (or the URL cannot be formed) it is false and the
    /// caller offers the share sheet instead. The report is
    /// marked SENT either way, as on Android — the full report
    /// is on the pasteboard, so nothing is lost when the
    /// browser cannot open. Disk writes run on the serial
    /// background queue so `@MainActor` stays responsive.
    func sendBugReportToGitHub(
        report: BugReport,
        additionalNotes: String = "",
        knownCrashIds: [String]? = nil,
        urlOpener: ((URL) -> Void)? = nil
    ) -> (payload: GitHubIssuePayload, launched: Bool) {
        var effectiveReport = report
        if !additionalNotes.isEmpty {
            let clean = String(ReportRedactor.redact(additionalNotes).prefix(Self.userNotesMaxLength))
            effectiveReport.context["userNotes"] = clean
        }
        let payload = buildGitHubPayload(
            for: effectiveReport,
            additionalNotes: additionalNotes,
            deviceDescription: nil
        )
        PlatformBridge.copyToClipboard(payload.fullMarkdown)
        var launched = false
        if let urlOpener, let url = URL(string: payload.issueUrl) {
            urlOpener(url)
            launched = true
        }
        // Mark SENT + reviewed immediately in memory (persisted lists, D84.2),
        // and any already-known crashes reviewed too.
        lock.lock()
        rememberId(report.id, in: &_sentReportIds)
        rememberId(report.id, in: &_reviewedReportIds)
        if let knownCrashIds {
            for otherId in knownCrashIds where otherId != report.id {
                rememberId(otherId, in: &_reviewedReportIds)
            }
        }
        _pendingCrashPrompt = nil
        let sentSnapshot = _sentReportIds
        let reviewedSnapshot = _reviewedReportIds
        lock.unlock()
        persistIdList(sentSnapshot, key: Self.sentReportIdsKey)
        persistIdList(reviewedSnapshot, key: Self.reviewedReportIdsKey)

        ioQueue.async { [weak self] in
            guard let self = self else { return }
            if !additionalNotes.isEmpty {
                _ = self.updateUserNotes(reportId: report.id, notes: additionalNotes)
            }
            if knownCrashIds == nil {
                let queued = self.reporter.pendingReports()
                self.lock.lock()
                var updated = false
                for other in queued where other.id != report.id && self.isUnacknowledgedCrashLocked(other) {
                    self.rememberId(other.id, in: &self._reviewedReportIds)
                    updated = true
                }
                let updatedSnapshot = self._reviewedReportIds
                self.lock.unlock()
                if updated {
                    self.persistIdList(updatedSnapshot, key: Self.reviewedReportIdsKey)
                }
            }
            _ = DiagnosticsStore.saveUnacknowledgedCrashId(nil)
        }
        return (payload, launched)
    }

    /// Convenience helper for manual "Send bug report"
    /// submission: creates a sanitized user report with live
    /// session/device diagnostics and opens it as a pre-filled
    /// GitHub issue — the iOS form of Android's
    /// `createAndSendManualBugReportToGitHub` (PR #20). Returns
    /// nil when auto-capture is off and the manual capture
    /// itself refuses (a MANUAL capture always captures — the
    /// Android `USER_FEEDBACK` exception — so nil is
    /// unreachable in practice, kept for the signature).
    func createAndSendManualBugReportToGitHub(
        summary: String,
        notes: String,
        urlOpener: ((URL) -> Void)? = nil
    ) -> (payload: GitHubIssuePayload, launched: Bool)? {
        let cleanSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty ? "Bug report from Linkpoint \(DiagnosticsReporter.shared.appVersion)"
            : summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = captureEvent(
            kind: .manual,
            title: cleanSummary,
            message: cleanNotes.isEmpty ? cleanSummary : cleanNotes,
            userNotes: cleanNotes
        )
        else { return nil }
        guard let created = reporter.pendingReport(id: id) else { return nil }
        return sendBugReportToGitHub(
            report: created, additionalNotes: cleanNotes, urlOpener: urlOpener
        )
    }

    // MARK: - Markdown (share / copy source)

    /// The report as shareable Markdown — the Android
    /// `BugReportFormatter.toMarkdown` shape, built from the
    /// SCHEMA-V1 fields (id, kind, timestamp, title, detail,
    /// logTail, context). The Android-only sections (severity,
    /// fingerprint, occurrence count, `.filamat` materials,
    /// breadcrumbs, telemetry) have no schema-v1 home: the
    /// fingerprint + occurrence count are appended when this
    /// class knows them, breadcrumbs ride in `logTail` already
    /// (they were mirrored there at record time). The SHEET
    /// presents this text (`UIActivityViewController` /
    /// `UIPasteboard`) — presentation is not this class's job.
    func markdown(for report: BugReport) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(report.epochMs) / 1000.0)
        var out = "# Linkpoint Bug Report\n\n"
        out += "- **ID:** `\(report.id)`\n"
        out += "- **Kind:** \(report.kind.rawValue)\n"
        out += "- **Timestamp:** \(GitHubBugReportBuilder.iso8601String(from: date))\n"
        out += "- **Title:** \(report.title)\n"
        out += "- **App:** \(report.appVersion) (iOS)\n"
        if !report.detail.isEmpty {
            out += "\n## Detail\n\(report.detail.prefix(8000))\n"
        }
        if !report.logTail.isEmpty {
            out += "\n## Log Tail (last \(report.logTail.count))\n```\n"
            out += report.logTail.suffix(25).joined(separator: "\n")
            out += "\n```\n"
        }
        if !report.context.isEmpty {
            out += "\n## Context\n"
            for key in report.context.keys.sorted() {
                out += "- \(key): \(report.context[key] ?? "")\n"
            }
        }
        return out
    }
}

// MARK: - Bug-report notice labels (mirror cycle 811)

/// Localized bug-report notices mirroring Android ddcfded6
/// (shell_bug_report_* x11), adapted to the dotted catalog
/// convention as shell.bug_report.*. Only the four notices with
/// a live iOS surface land here: crash announcement
/// (CrashDetectedDialog), diagnostic-test title/message
/// (BugReportsView), and the stack-trace detail header.
/// Cleared-filamat-cache, shader-error detail, 3D-scene-report
/// title, and mesh-scan clipboard label stay queued until
/// their iOS surfaces exist; no fake callers.
public struct BugReportNoticeLabels: Equatable, Sendable {
    /// Template containing one %1$@ for the crash report title.
    public var crashAnnouncement: String
    public var diagnosticTestTitle: String
    public var diagnosticTestMessage: String
    public var detailStackTrace: String

    public static let english = BugReportNoticeLabels(
        crashAnnouncement:
            "Crash detected from previous session: %1$@",
        diagnosticTestTitle: "Diagnostic test bug report",
        diagnosticTestMessage:
            "Triggered manually from Diagnostics to verify "
            + "automatic bug capture and sanitization.",
        detailStackTrace: "Stack Trace"
    )

    /// Resolve every label in `locale` from the catalog.
    public static func localized(
        in locale: Locale
    ) -> BugReportNoticeLabels {
        BugReportNoticeLabels(
            crashAnnouncement: L10n.Shell.BugReport
                .crashAnnouncement.localized(in: locale),
            diagnosticTestTitle: L10n.Shell.BugReport
                .diagnosticTestTitle.localized(in: locale),
            diagnosticTestMessage: L10n.Shell.BugReport
                .diagnosticTestMessage.localized(in: locale),
            detailStackTrace: L10n.Shell.BugReport
                .detailStackTrace.localized(in: locale)
        )
    }

    public func crashAnnouncementText(title: String) -> String {
        let trimmed = title.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let template = Self.plain(
            crashAnnouncement,
            fallback: Self.english.crashAnnouncement
        )
        guard !trimmed.isEmpty else {
            // No dangling colon when the crash title is blank.
            return template
                .replacingOccurrences(of: ": %1$@", with: "")
                .replacingOccurrences(of: " %1$@", with: "")
        }
        return Self.interpolate(template, trimmed)
    }

    public var diagnosticTestTitleText: String {
        Self.plain(
            diagnosticTestTitle,
            fallback: Self.english.diagnosticTestTitle
        )
    }

    public var diagnosticTestMessageText: String {
        Self.plain(
            diagnosticTestMessage,
            fallback: Self.english.diagnosticTestMessage
        )
    }

    public var detailStackTraceText: String {
        Self.plain(
            detailStackTrace,
            fallback: Self.english.detailStackTrace
        )
    }

    /// Blank or raw-key catalog values degrade to English.
    private static func plain(
        _ value: String,
        fallback: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty
            || trimmed.hasPrefix("shell.bug_report.")
            || trimmed.hasPrefix("shell_bug_report_")
        {
            return fallback
        }
        return value
    }

    private static func interpolate(
        _ template: String,
        _ arg: String
    ) -> String {
        for token in ["%1$@", "%@"] {
            if let range = template.range(of: token) {
                return template.replacingCharacters(
                    in: range,
                    with: arg
                )
            }
        }
        return template
    }
}

// MARK: - Bug-report title labels (mirror cycle 812/813)

/// Localized manual/saved report titles mirroring Android
/// 9de9221b (shell_bug_report_* x11), adapted to the dotted
/// catalog convention as shell.bug_report.*. Only the four
/// titles with a live iOS surface land here: BugReportsView
/// generates a title from the notes when the user leaves the
/// title field blank (manual for GitHub send, saved for the
/// local snapshot). Grid Aditi/Agni, manual-scene, scene-
/// snapshot, mesh-scanner, and telemetry/system-info
/// clipboard labels stay queued until their iOS surfaces
/// exist; no fake callers. Android defects not copied: notes
/// truncation could split a grapheme or leave a trailing
/// space (here grapheme-safe prefix + trim).
public struct BugReportTitleLabels: Equatable, Sendable {
    public var manualGeneral: String
    /// Template containing one %1$@ for the notes excerpt.
    public var manualNotesTitle: String
    /// Template containing one %1$@ for the notes excerpt.
    public var savedNotesTitle: String
    public var savedTitleFallback: String

    public static let english = BugReportTitleLabels(
        manualGeneral: "General",
        manualNotesTitle: "Manual Bug Report (%1$@)",
        savedNotesTitle: "Bug Report (%1$@)",
        savedTitleFallback: "Saved"
    )

    /// Resolve every label in `locale` from the catalog.
    public static func localized(
        in locale: Locale
    ) -> BugReportTitleLabels {
        BugReportTitleLabels(
            manualGeneral: L10n.Shell.BugReport
                .manualGeneral.localized(in: locale),
            manualNotesTitle: L10n.Shell.BugReport
                .manualNotesTitle.localized(in: locale),
            savedNotesTitle: L10n.Shell.BugReport
                .savedNotesTitle.localized(in: locale),
            savedTitleFallback: L10n.Shell.BugReport
                .savedTitleFallback.localized(in: locale)
        )
    }

    public func manualTitle(notes: String) -> String {
        Self.interpolate(
            Self.plain(
                manualNotesTitle,
                fallback: Self.english.manualNotesTitle
            ),
            Self.excerpt(
                notes,
                limit: 48,
                fallback: Self.plain(
                    manualGeneral,
                    fallback: Self.english.manualGeneral
                )
            )
        )
    }

    public func savedTitle(notes: String) -> String {
        Self.interpolate(
            Self.plain(
                savedNotesTitle,
                fallback: Self.english.savedNotesTitle
            ),
            Self.excerpt(
                notes,
                limit: 40,
                fallback: Self.plain(
                    savedTitleFallback,
                    fallback: Self.english.savedTitleFallback
                )
            )
        )
    }

    private static func excerpt(
        _ notes: String,
        limit: Int,
        fallback: String
    ) -> String {
        let trimmed = String(notes.prefix(limit))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    /// Blank or raw-key catalog values degrade to English.
    private static func plain(
        _ value: String,
        fallback: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty
            || trimmed.hasPrefix("shell.bug_report.")
            || trimmed.hasPrefix("shell_bug_report_")
        {
            return fallback
        }
        return value
    }

    private static func interpolate(
        _ template: String,
        _ arg: String
    ) -> String {
        for token in ["%1$@", "%@"] {
            if let range = template.range(of: token) {
                return template.replacingCharacters(
                    in: range,
                    with: arg
                )
            }
        }
        return template
    }
}

// MARK: - Bug-report upload summary labels (session 1636)

/// Localized upload-flush summaries mirroring Android
/// 8c29a9f7 (shell_bug_report_upload_* x11) with the
/// ec7335b0 CLDR plural forms, adapted to the dotted catalog
/// convention as shell.bug_report.upload_*. Only the seven
/// summaries with a live iOS flush outcome land here (see
/// `BugReportUploadOutcome`); the rest stay queued, no fake
/// callers. Plural keys resolve through
/// `AppLocalization.plural` (count = sent, or queued for the
/// failed summary); the sent-some-queued template carries
/// the queued count as a `{queued}` placeholder. Blank or
/// raw-key catalog values degrade to the English templates.
public enum BugReportUploadLabels {
    public static func summary(
        for outcome: BugReportUploadOutcome,
        in locale: Locale
    ) -> String {
        switch outcome {
        case .configureEndpoint:
            return plain(
                L10n.Shell.BugReport.uploadConfigureEndpoint,
                fallback: "Configure a valid HTTPS reporting "
                    + "endpoint first.",
                locale: locale
            )
        case .ingestKeyMissing:
            return plain(
                L10n.Shell.BugReport.uploadIngestKeyMissingMany,
                fallback: "Ingest key not configured; reports "
                    + "remain safely queued on device.",
                locale: locale
            )
        case .allSent:
            return plain(
                L10n.Shell.BugReport.uploadAllSent,
                fallback: "All captured reports have already "
                    + "been sent.",
                locale: locale
            )
        case .authRejected:
            return plain(
                L10n.Shell.BugReport.uploadAuthRejectedMany,
                fallback: "Bug reporting key rejected "
                    + "(HTTP 401); reports remain queued.",
                locale: locale
            )
        case let .sent(count):
            return plural(
                L10n.Shell.BugReport.uploadSentMany,
                count: count,
                fallbackOne: "Sent %1$lld bug report to "
                    + "reporting endpoint.",
                fallbackOther: "Sent %1$lld bug reports to "
                    + "reporting endpoint.",
                locale: locale
            )
        case let .sentSomeQueued(sent, queued):
            return plural(
                L10n.Shell.BugReport.uploadSentSomeQueued,
                count: sent,
                fallbackOne: "Sent %1$lld report; {queued} "
                    + "remain queued.",
                fallbackOther: "Sent %1$lld reports; {queued} "
                    + "remain queued.",
                locale: locale,
                placeholders: ["queued": "\(queued)"]
            )
        case let .failed(queued):
            return plural(
                L10n.Shell.BugReport.uploadFailedMany,
                count: queued,
                fallbackOne: "Failed to send %1$lld bug "
                    + "report; queued to retry.",
                fallbackOther: "Failed to send %1$lld bug "
                    + "reports; queued to retry.",
                locale: locale
            )
        }
    }

    private static func plain(
        _ key: L10nKey,
        fallback: String,
        locale: Locale
    ) -> String {
        let resolved = key.localized(in: locale)
        return isUsable(resolved, key: key) ? resolved : fallback
    }

    private static func plural(
        _ key: L10nKey,
        count: Int,
        fallbackOne: String,
        fallbackOther: String,
        locale: Locale,
        placeholders: [String: String] = [:]
    ) -> String {
        let resolved = AppLocalization.plural(
            key.rawValue,
            count: count,
            locale: locale,
            placeholders: placeholders
        )
        if isUsable(resolved, key: key),
           !resolved.contains("%1$lld"),
           !resolved.contains("{queued}")
        {
            return resolved
        }
        var text = count == 1 ? fallbackOne : fallbackOther
        text = text.replacingOccurrences(
            of: "%1$lld", with: "\(count)"
        )
        for (name, value) in placeholders {
            text = text.replacingOccurrences(
                of: "{\(name)}", with: value
            )
        }
        return text
    }

    private static func isUsable(
        _ value: String,
        key: L10nKey
    ) -> Bool {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return !trimmed.isEmpty
            && trimmed != key.rawValue
            && !trimmed.hasPrefix("shell.bug_report.")
            && !trimmed.hasPrefix("shell_bug_report_")
    }
}

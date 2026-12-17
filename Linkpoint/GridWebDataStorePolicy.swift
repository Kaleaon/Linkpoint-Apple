// Linkpoint for iOS — per-grid WKWebView data-store isolation policy.
//
// Mirror cycle 596 (Android PR #848, merge 812c75c9): Android binds each
// grid's WebViews to an AndroidX WebKit multi-profile store named
// `grid_<gridCacheKey>`, defers profile deletion while a WebView is live,
// and purges the shared default store on grid switches when multi-profile
// is unavailable. This file is the iOS translation, in iOS parameters —
// not a copy:
//
// - iOS 17+ has `WKWebsiteDataStore(identifier:)`: a persistent store
//   keyed by a UUID. The identifier here is derived deterministically
//   from the sanitized grid key, so the same grid reopens the same store
//   across launches and different grids can never share cookies, DOM
//   storage, IndexedDB, or cache. The store must be set on the
//   `WKWebViewConfiguration` BEFORE the `WKWebView` is created — unlike
//   Android's `setProfile`, it cannot be rebound afterwards.
// - Pre-iOS 17 (or if identified-store creation fails) the fallback is a
//   NON-PERSISTENT store per web view. It is never the shared
//   `WKWebsiteDataStore.default()`: Android's fallback purges the default
//   store on every grid switch, which still leaves a window where one
//   grid's cookies are readable by the next grid's page if a purge races
//   a load. An ephemeral store has nothing to leak and nothing to purge.
// - Account-creation and legal-document sheets are always ephemeral:
//   credentials typed into the join page must not persist in any grid's
//   store (the existing `AccountCreationView` uses a default
//   configuration today; wiring it to this policy is catch-up G-596-1).
// - Single-window, touch-first shell: live web views are tracked by an
//   opaque view id the SwiftUI representable owns; scene backgrounding
//   flushes cookies for live grids, a memory warning drops only the
//   memory cache (never cookies/storage). All actions are planned here
//   and executed by the wiring layer on the main actor; deletion of an
//   identified store (`WKWebsiteDataStore.remove(forIdentifier:)`) is
//   deferred until the last live view for that grid detaches.
//
// Pure Foundation, no WebKit import, so the Xcode app target and SwiftPM
// `LinkpointCore` tests verify the exact same rules. UNVERIFIED-ON-APPLE
// (no Xcode in the mirror sandbox; Appetize/on-device proof owed).

import Foundation

/// Pure policy + lifecycle state machine for per-grid web data stores.
enum GridWebDataStorePolicy {
    // MARK: - Grid key sanitization (mirrors base GridCacheKey.sanitize)

    /// Namespace used before any grid is selected.
    static let defaultKey = "default"
    /// Built-in preset keys that keep their clean canonical form.
    static let presetKeys: Set<String> = ["agni", "aditi", "osgrid", "kitely", "local"]
    /// Legacy alias that normalizes to `local`.
    static let legacyMockKey = "mock"
    /// Profile-name prefix, matching Android's `grid_<key>` naming so
    /// logs/support bundles read the same across platforms.
    static let profilePrefix = "grid_"
    static let maxKeyLength = 64
    static let maxSlugLength = 32
    /// Registry bounds: a runaway caller fails closed (attach rejected)
    /// instead of growing unbounded state or falling back to the shared
    /// default store.
    static let maxTrackedViews = 32
    static let maxKnownGrids = 64

    /// Sanitize an externally supplied grid/cache key into the canonical
    /// namespace segment. Blank -> `default`, `mock` -> `local`, presets
    /// and strictly-safe segments pass through, anything else becomes
    /// `<slug>-<16 hex of SHA-256("key:<input>")>` so distinct unsafe
    /// inputs never collapse onto one store (same derivation as base
    /// `GridCacheKey.sanitize`, so keys agree across platforms).
    static func sanitize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == defaultKey { return defaultKey }
        if trimmed == legacyMockKey { return "local" }
        if presetKeys.contains(trimmed) { return trimmed }
        if isStrictlySafeSegment(trimmed) { return trimmed }
        let slug = String(sanitizeSlug(trimmed).prefix(maxSlugLength))
            .trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        let base = slug.isEmpty ? "grid" : slug
        let digestHex = AutoBugReporter.sha256Bytes(Data(("key:" + trimmed).utf8))
            .prefix(8)
            .map { String(format: "%02x", $0) }
            .joined()
        return base + "-" + digestHex
    }

    static func isStrictlySafeSegment(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= maxKeyLength,
              let first = value.first, first.isLetter || first.isNumber,
              first.isASCII else { return false }
        return value.allSatisfy { ch in
            ch.isASCII && (ch.isLowercase || ch.isNumber || ch == "-" || ch == "_")
        }
    }

    private static func sanitizeSlug(_ raw: String) -> String {
        var out = ""
        var lastWasSeparator = false
        for ch in raw.lowercased() {
            if ch.isASCII && (ch.isLowercase || ch.isNumber) {
                out.append(ch)
                lastWasSeparator = false
            } else if !lastWasSeparator && !out.isEmpty {
                out.append("_")
                lastWasSeparator = true
            }
        }
        let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return trimmed.isEmpty ? "grid" : trimmed
    }

    /// Deterministic profile name for a grid key (`grid_<sanitized>`).
    static func profileName(forGridKey raw: String) -> String {
        profilePrefix + sanitize(raw)
    }

    /// True only for names this policy minted: prefix plus a non-empty,
    /// strictly-safe remainder. (Android accepts any `grid_*` string,
    /// including `grid_` + unsafe text it never created; not copied.)
    static func isGridProfileName(_ name: String) -> Bool {
        guard name.hasPrefix(profilePrefix) else { return false }
        return isStrictlySafeSegment(String(name.dropFirst(profilePrefix.count)))
    }

    // MARK: - Identified store derivation (iOS 17+)

    /// Deterministic `WKWebsiteDataStore` identifier for a grid key:
    /// first 16 bytes of SHA-256 over a versioned namespace string, with
    /// RFC 4122 version/variant bits set. Same grid -> same store across
    /// launches; the `v1` tag lets a future scheme rotate cleanly.
    static func storeIdentifier(forGridKey raw: String) -> UUID {
        let digest = AutoBugReporter.sha256Bytes(Data("linkpoint.ios.grid-web-store.v1:\(sanitize(raw))".utf8))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3],
                           bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11],
                           bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    // MARK: - Modes, purposes, data types

    /// Which store kind the wiring layer may bind.
    enum Mode: Equatable {
        /// iOS 17+: persistent per-grid identified store.
        case identifiedPersistent
        /// Pre-iOS 17 or identified-store failure: ephemeral per view.
        case ephemeralFallback
    }

    /// Mode for an OS version. Identified stores need iOS 17; anything
    /// older is ephemeral — never the shared default store.
    static func mode(osMajorVersion: Int, identifiedStoreAvailable: Bool) -> Mode {
        (osMajorVersion >= 17 && identifiedStoreAvailable)
            ? .identifiedPersistent : .ephemeralFallback
    }

    /// What a web view is for. Only grid content may touch a grid store.
    enum Purpose: Equatable {
        case gridContent
        case accountCreation
        case legalDocument

        var mayUseGridStore: Bool { self == .gridContent }
    }

    /// Website data categories, named for the `WKWebsiteDataType*`
    /// constants the wiring layer maps them to. `all` is the purge set.
    enum DataType: String, CaseIterable, Equatable {
        case cookies
        case localStorage
        case sessionStorage
        case indexedDB
        case webSQL
        case diskCache
        case memoryCache
        case offlineWebApplicationCache
        case serviceWorkerRegistrations

        static var all: Set<DataType> { Set(allCases) }
    }

    /// One planned side effect for the wiring layer (main actor).
    enum Action: Equatable {
        /// Set `WKWebsiteDataStore(identifier:)` on the configuration
        /// before creating the web view; load only after this.
        case bindIdentifiedStore(gridKey: String, identifier: UUID)
        /// Set `WKWebsiteDataStore.nonPersistent()` before creation.
        case bindNonPersistent(gridKey: String)
        /// Remove `types` from the grid's identified store.
        case clearData(gridKey: String, types: Set<DataType>)
        /// `WKWebsiteDataStore.remove(forIdentifier:)` — only ever
        /// planned when no live view is bound to the grid.
        case deleteStore(gridKey: String, identifier: UUID)
        /// One-time purge of the legacy shared default store (data left
        /// by pre-isolation builds); never a per-switch ritual.
        case purgeLegacyDefaultStore(types: Set<DataType>)
        /// Flush cookies for a live grid (scene backgrounding).
        case flushCookies(gridKey: String)
        /// Drop only the memory cache (memory warning).
        case dropMemoryCache(gridKey: String)
        /// Deletion is deferred until the last live view detaches.
        case deferDelete(gridKey: String)
        /// Attach refused (registry bound); the caller must not load
        /// the page in any other store.
        case rejectAttach(viewID: String, reason: String)
    }
}

/// Lifecycle registry: tracks live views per grid, pending deletions, and
/// the persisted set of grid keys that own identified stores. Every
/// method returns the actions to execute; the registry itself performs
/// no I/O, so transitions are unit-testable without WebKit.
struct GridWebStoreRegistry {
    private(set) var mode: GridWebDataStorePolicy.Mode
    /// viewID -> sanitized grid key it is bound to.
    private(set) var liveViews: [String: String] = [:]
    /// Grid keys whose store deletion waits for the last detach.
    private(set) var pendingDelete: Set<String> = []
    /// Grid keys known to own an identified store (persisted by wiring).
    private(set) var knownGridKeys: Set<String>
    private var legacyDefaultPurged: Bool
    private var lastGridKey: String

    init(mode: GridWebDataStorePolicy.Mode,
         initialGridKey: String = GridWebDataStorePolicy.defaultKey,
         knownGridKeys: Set<String> = [],
         legacyDefaultPurged: Bool = false) {
        self.mode = mode
        self.knownGridKeys = Set(knownGridKeys.map(GridWebDataStorePolicy.sanitize))
        self.legacyDefaultPurged = legacyDefaultPurged
        self.lastGridKey = GridWebDataStorePolicy.sanitize(initialGridKey)
    }

    func liveViewCount(forGridKey raw: String) -> Int {
        let key = GridWebDataStorePolicy.sanitize(raw)
        return liveViews.values.filter { $0 == key }.count
    }

    func isPendingDeletion(_ raw: String) -> Bool {
        pendingDelete.contains(GridWebDataStorePolicy.sanitize(raw))
    }

    /// Plan binding a new web view. Must be applied to the configuration
    /// BEFORE the `WKWebView` exists and before any load. Re-attaching a
    /// view id to a different grid first detaches it from the old grid
    /// (Android tracks one WebView in two profiles; not copied).
    mutating func attach(viewID: String,
                         gridKey raw: String,
                         purpose: GridWebDataStorePolicy.Purpose = .gridContent)
        -> [GridWebDataStorePolicy.Action] {
        var actions: [GridWebDataStorePolicy.Action] = []
        if let oldKey = liveViews[viewID],
           oldKey != GridWebDataStorePolicy.sanitize(raw) {
            actions += detach(viewID: viewID)
        }
        let key = GridWebDataStorePolicy.sanitize(raw)
        if liveViews[viewID] == nil {
            guard liveViews.count < GridWebDataStorePolicy.maxTrackedViews else {
                return actions + [.rejectAttach(viewID: viewID, reason: "view-registry-full")]
            }
            if purpose.mayUseGridStore, mode == .identifiedPersistent,
               !knownGridKeys.contains(key),
               knownGridKeys.count >= GridWebDataStorePolicy.maxKnownGrids {
                return actions + [.rejectAttach(viewID: viewID, reason: "grid-registry-full")]
            }
            liveViews[viewID] = key
        }
        // A fresh attach cancels a deferred deletion: the store lives on.
        pendingDelete.remove(key)
        lastGridKey = key
        if !legacyDefaultPurged {
            legacyDefaultPurged = true
            actions.append(.purgeLegacyDefaultStore(types: GridWebDataStorePolicy.DataType.all))
        }
        if purpose.mayUseGridStore, mode == .identifiedPersistent {
            knownGridKeys.insert(key)
            actions.append(.bindIdentifiedStore(
                gridKey: key,
                identifier: GridWebDataStorePolicy.storeIdentifier(forGridKey: key)
            ))
        } else {
            actions.append(.bindNonPersistent(gridKey: key))
        }
        return actions
    }

    /// The identified store could not be created/bound. Fail closed to
    /// an ephemeral store for this view and downgrade the mode — never
    /// fall through to the shared default store (Android logs the
    /// `setProfile` failure and loads in the default profile; not copied).
    mutating func bindFailed(viewID: String) -> [GridWebDataStorePolicy.Action] {
        mode = .ephemeralFallback
        guard let key = liveViews[viewID] else { return [] }
        return [.bindNonPersistent(gridKey: key)]
    }

    /// Unregister a destroyed web view; completes a deferred deletion
    /// when it was the last live view for its grid.
    mutating func detach(viewID: String) -> [GridWebDataStorePolicy.Action] {
        guard let key = liveViews.removeValue(forKey: viewID) else { return [] }
        guard liveViewCount(forGridKey: key) == 0,
              pendingDelete.remove(key) != nil,
              mode == .identifiedPersistent else { return [] }
        knownGridKeys.remove(key)
        return [.deleteStore(gridKey: key,
                             identifier: GridWebDataStorePolicy.storeIdentifier(forGridKey: key))]
    }

    /// Grid switch: identified stores persist untouched per grid;
    /// ephemeral views already hold nothing shared, so no purge ritual
    /// is needed in either mode. Only the one-time legacy purge may fire.
    mutating func gridSwitched(to raw: String) -> [GridWebDataStorePolicy.Action] {
        let key = GridWebDataStorePolicy.sanitize(raw)
        let changed = key != lastGridKey
        lastGridKey = key
        guard changed, !legacyDefaultPurged else { return [] }
        legacyDefaultPurged = true
        return [.purgeLegacyDefaultStore(types: GridWebDataStorePolicy.DataType.all)]
    }

    /// Clear ONLY this grid's website data. With no live view the store
    /// itself is deleted; with live views the data is cleared now and
    /// store deletion is deferred to the last detach.
    mutating func clearGrid(_ raw: String) -> [GridWebDataStorePolicy.Action] {
        purgeOrDefer(GridWebDataStorePolicy.sanitize(raw))
    }

    /// A grid was removed from the user's grid list: same purge/defer
    /// contract as `clearGrid`.
    mutating func deleteGrid(_ raw: String) -> [GridWebDataStorePolicy.Action] {
        purgeOrDefer(GridWebDataStorePolicy.sanitize(raw))
    }

    private mutating func purgeOrDefer(_ key: String) -> [GridWebDataStorePolicy.Action] {
        guard mode == .identifiedPersistent else { return [] }
        var actions: [GridWebDataStorePolicy.Action] = [
            .clearData(gridKey: key, types: GridWebDataStorePolicy.DataType.all),
        ]
        if liveViewCount(forGridKey: key) == 0 {
            pendingDelete.remove(key)
            knownGridKeys.remove(key)
            actions.append(.deleteStore(
                gridKey: key,
                identifier: GridWebDataStorePolicy.storeIdentifier(forGridKey: key)
            ))
        } else {
            pendingDelete.insert(key)
            actions.append(.deferDelete(gridKey: key))
        }
        return actions
    }

    /// Clear every known grid store (deferring live ones) plus the
    /// legacy default store. Unknown identifiers discovered via
    /// `fetchAllDataStoreIdentifiers` are NOT deleted here — they may
    /// belong to another feature; only registry-known grids are ours.
    mutating func clearAllGrids() -> [GridWebDataStorePolicy.Action] {
        var actions: [GridWebDataStorePolicy.Action] = []
        for key in knownGridKeys.union(Set(liveViews.values)).sorted() {
            actions += purgeOrDefer(key)
        }
        if !legacyDefaultPurged {
            legacyDefaultPurged = true
        }
        actions.append(.purgeLegacyDefaultStore(types: GridWebDataStorePolicy.DataType.all))
        return actions
    }

    /// Reconcile persisted known grids against identifiers the system
    /// reports: plan deletion only for known grids with no live view
    /// whose identifier is actually present. Foreign identifiers and
    /// live grids are left alone.
    mutating func reconcileOrphans(discoveredIdentifiers: Set<UUID>)
        -> [GridWebDataStorePolicy.Action] {
        guard mode == .identifiedPersistent else { return [] }
        var actions: [GridWebDataStorePolicy.Action] = []
        for key in knownGridKeys.sorted() where liveViewCount(forGridKey: key) == 0 {
            let identifier = GridWebDataStorePolicy.storeIdentifier(forGridKey: key)
            if discoveredIdentifiers.contains(identifier) {
                pendingDelete.remove(key)
                knownGridKeys.remove(key)
                actions.append(.deleteStore(gridKey: key, identifier: identifier))
            }
        }
        return actions
    }

    /// Scene moved to background: flush cookies for each live grid so a
    /// suspension/termination does not lose session state. No data is
    /// cleared and no store is deleted on backgrounding.
    func sceneDidEnterBackground() -> [GridWebDataStorePolicy.Action] {
        Set(liveViews.values).sorted().map { .flushCookies(gridKey: $0) }
    }

    /// Memory warning: drop memory caches only; cookies and storage —
    /// the isolation-relevant state — are untouched.
    func memoryWarning() -> [GridWebDataStorePolicy.Action] {
        Set(liveViews.values).sorted().map { .dropMemoryCache(gridKey: $0) }
    }
}

// Mirror cycle 571 (iOS): shared async state & feedback policy.
// Android PR #523 (merge cdd4c49b) added AsyncUiState.kt +
// LinkpointAsyncStateView.kt and adopted them across grid search,
// profile picks/classifieds/notes, AO inventory pickers, voice
// moderation, IM voice call, inventory properties and build-studio
// copy/wear, plus a grid-search timedOut flag (8 s) in ViewerSession.
// This is the iOS translation as a contract/policy slice in iOS
// parameters: touch targets 44 pt (not Android 48 dp), single-window
// phone/tablet sheets, safe-area banner placement above the home
// indicator and keyboard, VoiceOver announcements deferred while the
// scene is not active, Reduce Motion spinner handling, sandbox-only
// state (no file access). Live SwiftUI wiring is catch-up G-571-1.
// UNVERIFIED-ON-APPLE (no Xcode here; Appetize owed, G-571-2).
//
// Defects in the origin deliberately not copied:
//  * resolveGridSearchLoadState returned Loaded for non-empty items
//    even when the snapshot belonged to a different tab, so stale
//    results from another tab could render as current. Here every
//    non-idle resolution requires snapshot.tab == tab.
//  * AsyncActionFeedback Success/Error accepted blank messages and
//    the banner rendered them verbatim (empty banner). Here blank
//    messages resolve to the localised fallback.
//  * Feedback was free-assigned, so a stale completion could post
//    Success after dismiss/cancel. Here transitions are guarded:
//    success/error only from running, dismiss only from a terminal
//    banner, cancellation returns running -> idle with no error.
//  * Inventory picker conflated "folder empty" with "filter matched
//    nothing"; the empty message key now distinguishes them.

import Foundation

/// Shared load-state contract: pre-load idle, active loading,
/// non-empty loaded, zero-match empty, timed out, and failure are
/// distinct so surfaces never conflate errors/timeouts with empty.
public enum AsyncLoadState<Value> {
    case idle
    case loading(label: String?)
    case loaded(Value)
    case empty(message: String?)
    case timedOut(message: String?)
    case error(message: String?)

    public var kind: AsyncStateKind {
        switch self {
        case .idle: return .idle
        case .loading: return .loading
        case .loaded: return .loaded
        case .empty: return .empty
        case .timedOut: return .timedOut
        case .error: return .error
        }
    }

    /// Retry is meaningful only after timeout/failure (origin parity).
    public var isRetryable: Bool { kind == .timedOut || kind == .error }

    /// Lazy-load gate (profile picks/classifieds/notes in origin):
    /// fetch on first open (idle) or after failure (error) only;
    /// never refetch while loading, loaded, empty or timed out.
    public var shouldStartLoad: Bool { kind == .idle || kind == .error }
}

extension AsyncLoadState: Equatable where Value: Equatable {}
extension AsyncLoadState: Sendable where Value: Sendable {}

public enum AsyncStateKind: String, CaseIterable, Equatable {
    case idle, loading, loaded, empty, timedOut, error
}

/// User-initiated action feedback (save properties, voice moderation,
/// voice call start, copy/wear contents in the origin).
public enum AsyncActionFeedback: Equatable {
    case idle
    case running(label: String?)
    case success(message: String)
    case error(message: String)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    public var isTerminalBanner: Bool {
        switch self {
        case .success, .error: return true
        case .idle, .running: return false
        }
    }

    /// Guarded transitions. Returns nil for an illegal transition so
    /// stale completions cannot resurrect a dismissed banner.
    public func transitioned(to next: AsyncActionFeedback) -> AsyncActionFeedback? {
        switch (self, next) {
        case (.idle, .running), (.error, .running):
            return next // start, or retry after failure
        case (.running, .success), (.running, .error):
            return next
        case (.running, .idle):
            return next // cancellation: no error banner (origin rethrows)
        case (.success, .idle), (.error, .idle):
            return next // dismiss
        case (.idle, .idle):
            return next
        default:
            return nil
        }
    }
}

public enum AsyncStateFeedbackPolicy {
    /// iOS minimum touch target (HIG), replacing Android's 48 dp.
    public static let minimumTouchTargetPoints: Double = 44
    /// Grid-search timeout pinned by the origin (ViewerSession 8 s).
    public static let gridSearchTimeoutMilliseconds: Int = 8_000
    /// Copy/wear pacing pinned by the origin ViewerHost flow.
    public static let copyEntryDelayMilliseconds: Int = 60
    public static let folderRefreshAttempts: Int = 4
    public static let folderRefreshDelayMilliseconds: Int = 400

    public static func validatedGridSearchTimeout(milliseconds: Int) -> Int? {
        (1_000 ... 60_000).contains(milliseconds) ? milliseconds : nil
    }

    /// Message resolution: trimmed primary, else trimmed override,
    /// else fallback. Blank primary/override never render blank.
    public static func resolveMessage(
        primary: String?, override: String?, fallback: String
    ) -> String {
        let p = primary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !p.isEmpty { return p }
        let o = override?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !o.isEmpty { return o }
        return fallback
    }

    /// Localisation keys added by the origin (19 strings x 9 locales
    /// there; iOS keys land with live wiring, G-571-1).
    public static let localizationKeys: [String] = [
        "async_state_empty_default", "async_state_timeout_default",
        "async_state_error_default", "grid_search_timed_out",
        "grid_search_failed", "profile_picks_load_failed",
        "profile_classifieds_load_failed", "profile_notes_load_failed",
        "voice_moderation_mute_all_failed",
        "voice_moderation_unmute_all_failed", "voice_call_start_failed",
        "inventory_attach_failed", "inventory_takeoff_failed",
        "world_build_studio_copying_contents",
        "world_build_studio_copy_folder_create_failed",
        "world_build_studio_copy_folder_refresh_failed",
        "world_build_studio_copy_wear_failed",
        "world_ao_load_animations_failed",
        "world_ao_load_notecards_failed",
    ]

    public static let englishDefaults: [String: String] = [
        "async_state_empty_default": "Nothing to display yet.",
        "async_state_timeout_default": "This request timed out. Please try again.",
        "async_state_error_default": "Something went wrong. Please try again.",
        "grid_search_timed_out": "Search timed out waiting for the grid. Try again.",
        "grid_search_failed": "Search could not be started. Please try again.",
    ]

    /// Accessibility identifiers: origin testTag prefixes, iOS form.
    /// Container suffixes are _loading/_empty/_timeout/_error/_retry.
    public static let containerIdentifierPrefixes: [String] = [
        "grid_search_places", "grid_search_land_sales",
        "grid_search_people", "grid_search_events", "grid_search_groups",
        "grid_search_classifieds", "profile_about", "profile_picks",
        "profile_classifieds", "profile_notes", "ao_anim_picker",
        "ao_notecard_picker",
    ]
    public static let bannerIdentifiers: [String] = [
        "contents_copy_wear_feedback", "contents_copying_indicator",
        "im_voice_call_feedback_banner",
        "inventory_properties_feedback_banner",
        "voice_moderation_feedback_banner",
    ]

    public static func containerIdentifier(prefix: String, kind: AsyncStateKind) -> String? {
        switch kind {
        case .loading: return prefix + "_loading"
        case .empty: return prefix + "_empty"
        case .timedOut: return prefix + "_timeout"
        case .error: return prefix + "_error"
        case .idle, .loaded: return nil
        }
    }
}

// MARK: - Grid search

public enum GridSearchTab571: String, CaseIterable, Equatable {
    case places, landSales, people, events, groups, classifieds
}

/// Snapshot of the base grid-search state the shell renders from.
/// timedOut is set only by the timeout arm, cleared on start/reply.
public struct GridSearchSnapshot571: Equatable {
    public var tab: GridSearchTab571
    public var searching: Bool
    public var hasSearched: Bool
    public var timedOut: Bool
    public var queryID: Int
    /// Stored (trimmed) query this snapshot describes; empty
    /// until a search starts. Android GridSearchState.query.
    public var query: String

    public init(tab: GridSearchTab571, searching: Bool = false,
                hasSearched: Bool = false, timedOut: Bool = false,
                queryID: Int = 0, query: String = "") {
        self.tab = tab
        self.searching = searching
        self.hasSearched = hasSearched
        self.timedOut = timedOut
        self.queryID = queryID
        self.query = query
    }

    /// Starting a search clears hasSearched/timedOut (origin
    /// parity) and stores the trimmed query it describes.
    public func startingSearch(
        queryID: Int, query: String = ""
    ) -> GridSearchSnapshot571 {
        GridSearchSnapshot571(
            tab: tab, searching: true,
            hasSearched: false, timedOut: false,
            queryID: queryID,
            query: query.trimmingCharacters(
                in: .whitespacesAndNewlines))
    }

    /// Timeout arm fires only for the still-active query (origin:
    /// activeSearchQueryId == qid && searching).
    public func applyingTimeout(queryID: Int) -> GridSearchSnapshot571 {
        guard queryID == self.queryID, searching else { return self }
        var copy = self
        copy.searching = false
        copy.hasSearched = true
        copy.timedOut = true
        return copy
    }

    /// Any reply clears timedOut and completes the search.
    public func applyingReply() -> GridSearchSnapshot571 {
        var copy = self
        copy.searching = false
        copy.hasSearched = true
        copy.timedOut = false
        return copy
    }
}

public func resolveGridSearchLoadState571<Item>(
    snapshot: GridSearchSnapshot571, tab: GridSearchTab571, items: [Item]
) -> AsyncLoadState<[Item]> {
    // Tab guard on every branch: another tab's snapshot/items are
    // not this tab's state (origin defect, not copied).
    guard snapshot.tab == tab else { return .idle }
    if snapshot.searching { return .loading(label: nil) }
    if !items.isEmpty { return .loaded(items) }
    if snapshot.timedOut { return .timedOut(message: nil) }
    if snapshot.hasSearched { return .empty(message: nil) }
    return .idle
}

/// Inventory picker: folder fetch state combined with loaded items.
/// Loading/error/timedOut propagate; idle/empty/loaded collapse to
/// empty-vs-loaded by item count, with the empty reason distinguished.
public func resolveInventoryPickerLoadState571<Item>(
    folderState: AsyncLoadState<Void>, items: [Item],
    hasActiveFilter: Bool = false
) -> AsyncLoadState<[Item]> {
    switch folderState {
    case .loading(let label):
        return .loading(label: label)
    case .error(let message):
        return .error(message: message)
    case .timedOut(let message):
        return .timedOut(message: message)
    case .idle, .empty, .loaded:
        if items.isEmpty {
            return .empty(message: hasActiveFilter
                ? "async_state_empty_filtered" : nil)
        }
        return .loaded(items)
    }
}

// MARK: - Presentation plan (iOS parameters)

public enum AsyncAnnouncementPriority: Equatable {
    case polite, assertive, deferredUntilSceneActive
}

public struct AsyncStatePresentationPlan: Equatable {
    public var kind: AsyncStateKind
    public var symbolName: String?
    public var showsRetry: Bool
    public var showsDismiss: Bool
    public var announcement: AsyncAnnouncementPriority
    public var minimumTouchTargetPoints: Double
    /// Banner sits inside the safe area, above home indicator and
    /// keyboard; content never slides under the notch/Dynamic Island.
    public var respectsSafeArea: Bool
    /// Spinner honours Reduce Motion (static label instead).
    public var animatesSpinner: Bool

    public init(kind: AsyncStateKind, symbolName: String?,
                showsRetry: Bool, showsDismiss: Bool,
                announcement: AsyncAnnouncementPriority,
                animatesSpinner: Bool) {
        self.kind = kind
        self.symbolName = symbolName
        self.showsRetry = showsRetry
        self.showsDismiss = showsDismiss
        self.announcement = announcement
        self.minimumTouchTargetPoints =
            AsyncStateFeedbackPolicy.minimumTouchTargetPoints
        self.respectsSafeArea = true
        self.animatesSpinner = animatesSpinner
    }
}

public func asyncLoadPresentationPlan571(
    kind: AsyncStateKind, hasRetryHandler: Bool,
    sceneIsActive: Bool, reduceMotion: Bool
) -> AsyncStatePresentationPlan {
    let symbol: String?
    switch kind {
    case .timedOut: symbol = "clock.badge.exclamationmark"
    case .error: symbol = "exclamationmark.triangle"
    case .empty: symbol = "tray"
    case .idle, .loading, .loaded: symbol = nil
    }
    // Errors interrupt (assertive); the rest are polite. Nothing is
    // announced while backgrounded — iOS suspends the scene, so the
    // announcement is deferred until it is active again.
    let priority: AsyncAnnouncementPriority
    if !sceneIsActive {
        priority = .deferredUntilSceneActive
    } else if kind == .error || kind == .timedOut {
        priority = .assertive
    } else {
        priority = .polite
    }
    return AsyncStatePresentationPlan(
        kind: kind, symbolName: symbol,
        showsRetry: (kind == .timedOut || kind == .error) && hasRetryHandler,
        showsDismiss: false, announcement: priority,
        animatesSpinner: kind == .loading && !reduceMotion
    )
}

public func asyncFeedbackPresentationPlan571(
    feedback: AsyncActionFeedback, hasRetryHandler: Bool,
    hasDismissHandler: Bool, sceneIsActive: Bool, reduceMotion: Bool
) -> AsyncStatePresentationPlan {
    switch feedback {
    case .idle:
        return asyncLoadPresentationPlan571(
            kind: .idle, hasRetryHandler: false,
            sceneIsActive: sceneIsActive, reduceMotion: reduceMotion
        )
    case .running:
        return asyncLoadPresentationPlan571(
            kind: .loading, hasRetryHandler: false,
            sceneIsActive: sceneIsActive, reduceMotion: reduceMotion
        )
    case .success:
        var plan = asyncLoadPresentationPlan571(
            kind: .loaded, hasRetryHandler: false,
            sceneIsActive: sceneIsActive, reduceMotion: reduceMotion
        )
        plan.symbolName = "checkmark.circle"
        plan.showsDismiss = hasDismissHandler
        return plan
    case .error:
        var plan = asyncLoadPresentationPlan571(
            kind: .error, hasRetryHandler: hasRetryHandler,
            sceneIsActive: sceneIsActive, reduceMotion: reduceMotion
        )
        plan.showsDismiss = hasDismissHandler
        return plan
    }
}

/// Resolved banner text; blank success/error messages fall back
/// instead of rendering an empty banner (origin defect).
public func resolvedFeedbackMessage571(_ feedback: AsyncActionFeedback) -> String? {
    switch feedback {
    case .idle:
        return nil
    case .running(let label):
        return AsyncStateFeedbackPolicy.resolveMessage(
            primary: label, override: nil, fallback: "Working…"
        )
    case .success(let message):
        return AsyncStateFeedbackPolicy.resolveMessage(
            primary: message, override: nil, fallback: "Done."
        )
    case .error(let message):
        return AsyncStateFeedbackPolicy.resolveMessage(
            primary: message, override: nil,
            fallback: AsyncStateFeedbackPolicy
                .englishDefaults["async_state_error_default"] ?? "Something went wrong."
        )
    }
}

// MARK: - Build-studio copy/wear workflow (origin ViewerHost flow)

public enum CopyWearStage571: Equatable {
    case createFolder, copyEntries, refreshFolder, wearOutfit, done
}

public enum CopyWearOutcome571: Equatable {
    case proceed(next: CopyWearStage571)
    case failed(messageKey: String)
    case done(summaryKey: String, wornCount: Int)
    case cancelled
}

/// Stage decisions pinned from the origin: folder-create failure
/// aborts (no silent fallback to the parent folder), refresh gets
/// 4 attempts then fails only if still empty, wear failure is an
/// error (never reported Done), cancellation posts no error.
public func copyWearDecision571(
    stage: CopyWearStage571, succeeded: Bool, cancelled: Bool,
    refreshAttempt: Int = 0, folderItemCount: Int = 0,
    alsoWear: Bool = false, wornCount: Int = 0
) -> CopyWearOutcome571 {
    if cancelled { return .cancelled }
    switch stage {
    case .createFolder:
        return succeeded
            ? .proceed(next: .copyEntries)
            : .failed(messageKey: "world_build_studio_copy_folder_create_failed")
    case .copyEntries:
        return succeeded
            ? .proceed(next: .refreshFolder)
            : .failed(messageKey: "async_state_error_default")
    case .refreshFolder:
        if folderItemCount > 0 {
            return .proceed(next: alsoWear ? .wearOutfit : .done)
        }
        if refreshAttempt + 1 < AsyncStateFeedbackPolicy.folderRefreshAttempts {
            return .proceed(next: .refreshFolder)
        }
        return .failed(
            messageKey: "world_build_studio_copy_folder_refresh_failed"
        )
    case .wearOutfit:
        return succeeded
            ? .done(summaryKey: "world_build_studio_copy_wear_done",
                    wornCount: max(0, wornCount))
            : .failed(messageKey: "world_build_studio_copy_wear_failed")
    case .done:
        return .done(summaryKey: "world_build_studio_copy_done",
                     wornCount: max(0, wornCount))
    }
}

// MARK: - IM compose resident search (Android 9d37cbb7)

// Android ImComposeSearchAsyncContent.kt: the SEARCH tab
// of the IM compose sheet, once a valid non-UUID query of
// at least two characters is active, renders through the
// async container -- skeleton card list while loading,
// timeout recovery card with retry, loaded list --
// instead of plain empty-state text. Idle maps to Empty
// so the sheet never flashes the short-query prompt
// during input debounce or offline filtering, while
// PEOPLE-scoped loading/loaded/timeout are preserved.
// Retry clears the status line, then re-runs the people
// search through the connected-session guard (offline
// retry surfaces the reconnecting message as an error).
// Touch sheet parameters only; no macOS parameters.
// UNVERIFIED-ON-APPLE.

public enum ImComposeSearchAsyncPolicy {
    public static let minimumQueryLength = 2
    public static let identifierPrefix = "im_compose_search"
    public static let loadingMessageKey =
        "chat_im_compose_searching"
    public static let emptyMessageKey =
        "chat_im_compose_empty_search_no_results"
    public static let timeoutMessageKey =
        "grid_search_timed_out"
    public static let disconnectedRetryMessageKey =
        "shell_reconnecting_action_unavailable"

    public static func trimmedQuery(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Android gate: SEARCH tab, no UUID fallback row,
    /// trimmed query at least two characters.
    public static func usesAsyncResults(
        isSearchTab: Bool, hasFallbackUUID: Bool,
        query: String
    ) -> Bool {
        isSearchTab && !hasFallbackUUID
            && trimmedQuery(query).count >= minimumQueryLength
    }

    /// Android resolveImComposeSearchLoadState: PEOPLE
    /// resolution with Idle folded to Empty.
    public static func resolve<Item>(
        snapshot: GridSearchSnapshot571, items: [Item]
    ) -> AsyncLoadState<[Item]> {
        let state = resolveGridSearchLoadState571(
            snapshot: snapshot, tab: .people, items: items)
        if case .idle = state {
            return .empty(message: nil)
        }
        return state
    }

    /// Android c38e4d25 resolveImComposeSearchLoadState:
    /// only a PEOPLE search whose stored query equals the
    /// trimmed typed query may claim loaded/empty/timed-out.
    /// An unsearched or edited query (debounce pending, or
    /// offline where no search fires) must not flash a false
    /// no-results claim, and a stale timeout/rows must not
    /// render for edited text: connected is loading while
    /// the debounced search is pending, offline is empty
    /// carrying the unavailable message key. Idle on the
    /// current query resolves the same way. Timeout retry
    /// is therefore reachable only for the timed-out query.
    public static func resolveCurrentQuery<Item>(
        snapshot: GridSearchSnapshot571, items: [Item],
        query: String, isConnected: Bool,
        unavailableMessageKey: String? = nil
    ) -> AsyncLoadState<[Item]> {
        let unsearched: AsyncLoadState<[Item]> = isConnected
            ? .loading(label: nil)
            : .empty(message: unavailableMessageKey
                ?? disconnectedRetryMessageKey)
        guard snapshot.tab == .people,
              snapshot.query == trimmedQuery(query)
        else { return unsearched }
        let state = resolveGridSearchLoadState571(
            snapshot: snapshot, tab: .people, items: items)
        if case .idle = state { return unsearched }
        return state
    }

    public enum Presentation: Equatable {
        case skeleton
        case loadedList
        case emptyNoResults
        /// Offline/unsearched: reconnecting message, never
        /// dressed as a no-results verdict (c38e4d25).
        case unavailable
        case timeoutRetry
        case errorRetry
    }

    public static func presentation<Item>(
        for state: AsyncLoadState<[Item]>
    ) -> Presentation {
        switch state {
        case .loading: return .skeleton
        case .loaded: return .loadedList
        case .timedOut: return .timeoutRetry
        case .error: return .errorRetry
        case .empty(let message):
            return message == nil
                ? .emptyNoResults : .unavailable
        case .idle: return .emptyNoResults
        }
    }

    public enum RetryVerdict: Equatable {
        /// Clear status, then searchPeople(trimmedQuery).
        case search(query: String)
        /// Clear status, then show the reconnecting
        /// message flagged as an error.
        case disconnected(messageKey: String)
    }

    public static func retryVerdict(
        isConnected: Bool, query: String
    ) -> RetryVerdict {
        isConnected
            ? .search(query: trimmedQuery(query))
            : .disconnected(
                messageKey: disconnectedRetryMessageKey)
    }

    /// Android filterResidentSuggestionsExcluding:
    /// drop excluded ids, preserve source order; an
    /// empty exclusion set returns the list untouched.
    public static func excluding<Item, ID: Hashable>(
        _ items: [Item], ids: Set<ID>,
        id: (Item) -> ID
    ) -> [Item] {
        if ids.isEmpty { return items }
        return items.filter { !ids.contains(id($0)) }
    }

    /// Android residentMonogramInitials: 1-2 character
    /// uppercase monogram, "?" for a blank name.
    public static func monogramInitials(
        name: String
    ) -> String {
        let parts = name.split(
            whereSeparator: { $0.isWhitespace })
        guard let first = parts.first?.first else {
            return "?"
        }
        if let second = parts.dropFirst().first?.first {
            return String([first, second]).uppercased()
        }
        return String(first).uppercased()
    }
}

// MARK: - IM compose search guards (mirror c1120)

// Defect-fix layer over ImComposeSearchAsyncPolicy
// (s2029, Android 9d37cbb7), fixing three defects the
// origin carries and s2029 inherited: (1) Idle folded
// to Empty renders emptyNoResults during input
// debounce -- a false "no results" before any search
// ran; (2) retry re-reads the live text field, so an
// edit after timeout silently retargets the retry to
// a query that never timed out; (3) no generation
// guard, so a late reply for a superseded query can
// present as the current query's result. The host
// captures (generation, trimmedQuery) when a search
// starts and when it times out, and asks here before
// presenting or retrying. Touch sheet only.
// UNVERIFIED-ON-APPLE.

public enum ImComposeSearchGuardPolicy {
    private typealias P = ImComposeSearchAsyncPolicy

    /// A result may present only for the generation and
    /// trimmed query still current, and only once the
    /// query is long enough to have searched at all.
    public static func acceptsResult(
        resultGeneration: Int, resultQuery: String,
        currentGeneration: Int, currentQuery: String
    ) -> Bool {
        resultGeneration == currentGeneration
            && P.trimmedQuery(resultQuery)
                == P.trimmedQuery(currentQuery)
            && P.trimmedQuery(currentQuery).count
                >= P.minimumQueryLength
    }

    /// Presentation with the debounce and stale guards:
    /// while input is still debouncing, or the settled
    /// state belongs to a superseded generation/query,
    /// show the skeleton -- never emptyNoResults (false
    /// no-results) and never a stale list or timeout
    /// card dressed as the current query's outcome.
    public static func guardedPresentation(
        base: P.Presentation, isDebouncePending: Bool,
        resultGeneration: Int, resultQuery: String,
        currentGeneration: Int, currentQuery: String
    ) -> P.Presentation {
        if isDebouncePending { return .skeleton }
        guard acceptsResult(
            resultGeneration: resultGeneration,
            resultQuery: resultQuery,
            currentGeneration: currentGeneration,
            currentQuery: currentQuery)
        else { return .skeleton }
        return base
    }

    /// Convenience: the no-results card is honest only
    /// for a settled, current-generation empty state.
    public static func shouldShowNoResults(
        base: P.Presentation, isDebouncePending: Bool,
        resultGeneration: Int, resultQuery: String,
        currentGeneration: Int, currentQuery: String
    ) -> Bool {
        guardedPresentation(
            base: base,
            isDebouncePending: isDebouncePending,
            resultGeneration: resultGeneration,
            resultQuery: resultQuery,
            currentGeneration: currentGeneration,
            currentQuery: currentQuery) == .emptyNoResults
    }

    public enum GuardedRetryVerdict: Equatable {
        /// Same query as timed out: clear status, then
        /// searchPeople(timedOutQuery).
        case search(query: String)
        /// Same query, offline: reconnecting message.
        case disconnected(messageKey: String)
        /// Text edited since the timeout: do NOT retry
        /// either query under the timeout card; the host
        /// restarts debounce for the edited query as a
        /// fresh search instead.
        case restartForEditedQuery(query: String)
        /// Captured timeout query too short to search.
        case invalidQuery
    }

    /// Retry is bound to the query captured at timeout,
    /// never re-read from the live field.
    public static func guardedRetryVerdict(
        isConnected: Bool, timedOutQuery: String,
        currentQuery: String
    ) -> GuardedRetryVerdict {
        let captured = P.trimmedQuery(timedOutQuery)
        guard captured.count >= P.minimumQueryLength
        else { return .invalidQuery }
        let current = P.trimmedQuery(currentQuery)
        guard current == captured else {
            return .restartForEditedQuery(query: current)
        }
        switch P.retryVerdict(
            isConnected: isConnected, query: captured) {
        case .search(let query):
            return .search(query: query)
        case .disconnected(let messageKey):
            return .disconnected(messageKey: messageKey)
        }
    }
}

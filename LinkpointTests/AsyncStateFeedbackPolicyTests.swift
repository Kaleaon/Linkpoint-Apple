// Mirror cycle 571 — XCTest vectors for AsyncStateFeedbackPolicy
// (Android PR #523 shared async state, iOS translation).
// UNVERIFIED-ON-APPLE until Xcode/Appetize runs them.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AsyncStateFeedbackPolicyTests: XCTestCase {
    func testLoadStateKindsAndRetryable() {
        XCTAssertEqual(AsyncLoadState<[String]>.idle.kind, .idle)
        XCTAssertEqual(AsyncLoadState<[String]>.loading(label: "x").kind, .loading)
        XCTAssertEqual(AsyncLoadState.loaded([1]).kind, .loaded)
        XCTAssertEqual(AsyncLoadState<[String]>.empty(message: nil).kind, .empty)
        XCTAssertTrue(AsyncLoadState<[String]>.timedOut(message: nil).isRetryable)
        XCTAssertTrue(AsyncLoadState<[String]>.error(message: nil).isRetryable)
        XCTAssertFalse(AsyncLoadState<[String]>.empty(message: nil).isRetryable)
    }

    func testLazyLoadGate() {
        XCTAssertTrue(AsyncLoadState<[String]>.idle.shouldStartLoad)
        XCTAssertTrue(AsyncLoadState<[String]>.error(message: nil).shouldStartLoad)
        XCTAssertFalse(AsyncLoadState<[String]>.loading(label: nil).shouldStartLoad)
        XCTAssertFalse(AsyncLoadState.loaded(["a"]).shouldStartLoad)
        XCTAssertFalse(AsyncLoadState<[String]>.empty(message: nil).shouldStartLoad)
        XCTAssertFalse(AsyncLoadState<[String]>.timedOut(message: nil).shouldStartLoad)
    }

    func testGridSearchResolutionPrecedence() {
        let searching = GridSearchSnapshot571(tab: .people, searching: true)
        XCTAssertEqual(
            resolveGridSearchLoadState571(snapshot: searching, tab: .people,
                                          items: ["stale"]).kind, .loading
        )
        let done = GridSearchSnapshot571(tab: .people, hasSearched: true)
        XCTAssertEqual(
            resolveGridSearchLoadState571(snapshot: done, tab: .people,
                                          items: ["a"]).kind, .loaded
        )
        XCTAssertEqual(
            resolveGridSearchLoadState571(snapshot: done, tab: .people,
                                          items: [String]()).kind, .empty
        )
        let timedOut = GridSearchSnapshot571(
            tab: .people, hasSearched: true, timedOut: true
        )
        XCTAssertEqual(
            resolveGridSearchLoadState571(snapshot: timedOut, tab: .people,
                                          items: [String]()).kind, .timedOut
        )
        // Results beat a timeout flag (reply raced the timer).
        XCTAssertEqual(
            resolveGridSearchLoadState571(snapshot: timedOut, tab: .people,
                                          items: ["a"]).kind, .loaded
        )
        let fresh = GridSearchSnapshot571(tab: .people)
        XCTAssertEqual(
            resolveGridSearchLoadState571(snapshot: fresh, tab: .people,
                                          items: [String]()).kind, .idle
        )
    }

    func testGridSearchTabGuard() {
        // Another tab's snapshot/items must not render as this tab.
        let other = GridSearchSnapshot571(tab: .places, hasSearched: true)
        XCTAssertEqual(
            resolveGridSearchLoadState571(snapshot: other, tab: .people,
                                          items: ["stale"]).kind, .idle
        )
        let otherSearching = GridSearchSnapshot571(tab: .places, searching: true)
        XCTAssertEqual(
            resolveGridSearchLoadState571(snapshot: otherSearching, tab: .people,
                                          items: [String]()).kind, .idle
        )
    }

    func testGridSearchTimeoutStateMachine() {
        let start = GridSearchSnapshot571(tab: .events, timedOut: true)
            .startingSearch(queryID: 7)
        XCTAssertTrue(start.searching)
        XCTAssertFalse(start.timedOut)
        XCTAssertFalse(start.hasSearched)
        // Stale query timer does nothing.
        XCTAssertEqual(start.applyingTimeout(queryID: 6), start)
        let timedOut = start.applyingTimeout(queryID: 7)
        XCTAssertFalse(timedOut.searching)
        XCTAssertTrue(timedOut.hasSearched)
        XCTAssertTrue(timedOut.timedOut)
        // Reply clears timedOut; timeout after reply does nothing.
        let replied = timedOut.applyingReply()
        XCTAssertFalse(replied.timedOut)
        XCTAssertEqual(replied.applyingTimeout(queryID: 7), replied)
        XCTAssertEqual(AsyncStateFeedbackPolicy.gridSearchTimeoutMilliseconds, 8_000)
        XCTAssertNil(AsyncStateFeedbackPolicy.validatedGridSearchTimeout(milliseconds: 0))
        XCTAssertEqual(
            AsyncStateFeedbackPolicy.validatedGridSearchTimeout(milliseconds: 8_000),
            8_000
        )
    }

    func testInventoryPickerResolution() {
        XCTAssertEqual(
            resolveInventoryPickerLoadState571(
                folderState: .loading(label: "AO"), items: ["a"]
            ).kind, .loading
        )
        XCTAssertEqual(
            resolveInventoryPickerLoadState571(
                folderState: .error(message: "no"), items: ["a"]
            ).kind, .error
        )
        XCTAssertEqual(
            resolveInventoryPickerLoadState571(
                folderState: .timedOut(message: nil), items: [String]()
            ).kind,
            .timedOut
        )
        XCTAssertEqual(
            resolveInventoryPickerLoadState571(
                folderState: .loaded(()), items: ["a"]
            ).kind, .loaded
        )
        XCTAssertEqual(
            resolveInventoryPickerLoadState571(
                folderState: .idle, items: [String]()
            ).kind, .empty
        )
        // Filtered-empty is distinguished from folder-empty.
        let filtered = resolveInventoryPickerLoadState571(
            folderState: .loaded(()), items: [String](), hasActiveFilter: true
        )
        if case .empty(let message) = filtered {
            XCTAssertEqual(message, "async_state_empty_filtered")
        } else {
            XCTFail("expected empty")
        }
    }

    func testFeedbackTransitions() {
        XCTAssertEqual(AsyncActionFeedback.idle.transitioned(
            to: .running(label: nil)
        ), .running(label: nil))
        XCTAssertEqual(AsyncActionFeedback.running(label: nil).transitioned(
            to: .success(message: "Saved")
        ), .success(message: "Saved"))
        XCTAssertEqual(AsyncActionFeedback.running(label: nil).transitioned(
            to: .idle
        ), .idle) // cancellation, no error
        XCTAssertEqual(AsyncActionFeedback.error(message: "x").transitioned(
            to: .running(label: nil)
        ), .running(label: nil)) // retry
        XCTAssertEqual(AsyncActionFeedback.success(message: "x").transitioned(
            to: .idle
        ), .idle) // dismiss
        // Stale completions are rejected.
        XCTAssertNil(AsyncActionFeedback.idle.transitioned(
            to: .success(message: "stale")
        ))
        XCTAssertNil(AsyncActionFeedback.success(message: "x").transitioned(
            to: .error(message: "stale")
        ))
        XCTAssertNil(AsyncActionFeedback.running(label: nil).transitioned(
            to: .running(label: "again")
        ))
    }

    func testMessageResolution() {
        XCTAssertEqual(AsyncStateFeedbackPolicy.resolveMessage(
            primary: "  hi ", override: "other", fallback: "fb"
        ), "hi")
        XCTAssertEqual(AsyncStateFeedbackPolicy.resolveMessage(
            primary: "   ", override: " other ", fallback: "fb"
        ), "other")
        XCTAssertEqual(AsyncStateFeedbackPolicy.resolveMessage(
            primary: nil, override: nil, fallback: "fb"
        ), "fb")
        XCTAssertEqual(resolvedFeedbackMessage571(.error(message: "  ")),
                       "Something went wrong. Please try again.")
        XCTAssertEqual(resolvedFeedbackMessage571(.success(message: "")),
                       "Done.")
        XCTAssertNil(resolvedFeedbackMessage571(.idle))
    }

    func testPresentationPlanIOSParameters() {
        let error = asyncLoadPresentationPlan571(
            kind: .error, hasRetryHandler: true,
            sceneIsActive: true, reduceMotion: false
        )
        XCTAssertEqual(error.symbolName, "exclamationmark.triangle")
        XCTAssertTrue(error.showsRetry)
        XCTAssertEqual(error.announcement, .assertive)
        XCTAssertEqual(error.minimumTouchTargetPoints, 44)
        XCTAssertTrue(error.respectsSafeArea)
        let timeout = asyncLoadPresentationPlan571(
            kind: .timedOut, hasRetryHandler: false,
            sceneIsActive: true, reduceMotion: false
        )
        XCTAssertFalse(timeout.showsRetry)
        let backgrounded = asyncLoadPresentationPlan571(
            kind: .error, hasRetryHandler: true,
            sceneIsActive: false, reduceMotion: false
        )
        XCTAssertEqual(backgrounded.announcement, .deferredUntilSceneActive)
        let loading = asyncLoadPresentationPlan571(
            kind: .loading, hasRetryHandler: false,
            sceneIsActive: true, reduceMotion: true
        )
        XCTAssertFalse(loading.animatesSpinner)
        let success = asyncFeedbackPresentationPlan571(
            feedback: .success(message: "Saved"), hasRetryHandler: true,
            hasDismissHandler: true, sceneIsActive: true, reduceMotion: false
        )
        XCTAssertEqual(success.symbolName, "checkmark.circle")
        XCTAssertTrue(success.showsDismiss)
        XCTAssertFalse(success.showsRetry)
        XCTAssertEqual(success.announcement, .polite)
    }

    func testIdentifiersAndKeys() {
        XCTAssertEqual(AsyncStateFeedbackPolicy.containerIdentifier(
            prefix: "grid_search_people", kind: .timedOut
        ),
        "grid_search_people_timeout")
        XCTAssertEqual(AsyncStateFeedbackPolicy.containerIdentifier(
            prefix: "profile_picks", kind: .loading
        ), "profile_picks_loading")
        XCTAssertNil(AsyncStateFeedbackPolicy.containerIdentifier(
            prefix: "ao_anim_picker", kind: .loaded
        ))
        XCTAssertEqual(AsyncStateFeedbackPolicy.containerIdentifierPrefixes.count, 12)
        XCTAssertEqual(AsyncStateFeedbackPolicy.bannerIdentifiers.count, 5)
        XCTAssertEqual(AsyncStateFeedbackPolicy.localizationKeys.count, 19)
        XCTAssertEqual(Set(AsyncStateFeedbackPolicy.localizationKeys).count, 19)
    }

    func testCopyWearDecisions() {
        XCTAssertEqual(copyWearDecision571(stage: .createFolder, succeeded: false,
                                           cancelled: false),
                       .failed(messageKey: "world_build_studio_copy_folder_create_failed"))
        XCTAssertEqual(copyWearDecision571(stage: .createFolder, succeeded: true,
                                           cancelled: true), .cancelled)
        XCTAssertEqual(copyWearDecision571(stage: .refreshFolder, succeeded: true,
                                           cancelled: false, refreshAttempt: 0,
                                           folderItemCount: 0),
                       .proceed(next: .refreshFolder))
        XCTAssertEqual(copyWearDecision571(stage: .refreshFolder, succeeded: false,
                                           cancelled: false, refreshAttempt: 3,
                                           folderItemCount: 0),
                       .failed(messageKey: "world_build_studio_copy_folder_refresh_failed"))
        XCTAssertEqual(copyWearDecision571(stage: .refreshFolder, succeeded: true,
                                           cancelled: false, refreshAttempt: 3,
                                           folderItemCount: 2, alsoWear: true),
                       .proceed(next: .wearOutfit))
        XCTAssertEqual(copyWearDecision571(stage: .wearOutfit, succeeded: false,
                                           cancelled: false),
                       .failed(messageKey: "world_build_studio_copy_wear_failed"))
        XCTAssertEqual(copyWearDecision571(stage: .wearOutfit, succeeded: true,
                                           cancelled: false, wornCount: 3),
                       .done(summaryKey: "world_build_studio_copy_wear_done",
                             wornCount: 3))
        XCTAssertEqual(AsyncStateFeedbackPolicy.folderRefreshAttempts, 4)
        XCTAssertEqual(AsyncStateFeedbackPolicy.copyEntryDelayMilliseconds, 60)
    }

    func testHostGridSearchAndFeedbackBannerFlow() {
        let started = GridSearchSnapshot571(tab: .places).startingSearch(queryID: 1)
        let loadingState = resolveGridSearchLoadState571(
            snapshot: started,
            tab: .places,
            items: [Int]()
        )
        XCTAssertEqual(loadingState.kind, .loading)
        XCTAssertEqual(
            AsyncStateFeedbackPolicy.containerIdentifier(
                prefix: "grid_search_places",
                kind: loadingState.kind
            ),
            "grid_search_places_loading"
        )

        let timedOut = started.applyingTimeout(queryID: 1)
        let timeoutState = resolveGridSearchLoadState571(
            snapshot: timedOut,
            tab: .places,
            items: [Int]()
        )
        XCTAssertEqual(timeoutState.kind, .timedOut)
        let plan = asyncLoadPresentationPlan571(
            kind: timeoutState.kind,
            hasRetryHandler: true,
            sceneIsActive: true,
            reduceMotion: false
        )
        XCTAssertTrue(plan.showsRetry)
        XCTAssertEqual(plan.minimumTouchTargetPoints, AsyncStateFeedbackPolicy.minimumTouchTargetPoints)

        let feedback = AsyncActionFeedback.error(message: "  ")
        let resolved = resolvedFeedbackMessage571(feedback)
        XCTAssertNotNil(resolved)
        XCTAssertFalse((resolved ?? "").isEmpty)
        let bannerPlan = asyncFeedbackPresentationPlan571(
            feedback: feedback,
            hasRetryHandler: false,
            hasDismissHandler: true,
            sceneIsActive: true,
            reduceMotion: true
        )
        XCTAssertTrue(bannerPlan.showsDismiss)
        XCTAssertEqual(bannerPlan.announcement, .assertive)
    }

    func testAsyncLoadStateEquatableConformance() {
        XCTAssertEqual(AsyncLoadState<Int>.idle, .idle)
        XCTAssertEqual(AsyncLoadState<Int>.loading(label: "Syncing"), .loading(label: "Syncing"))
        XCTAssertEqual(AsyncLoadState<Int>.loaded(42), .loaded(42))
        XCTAssertEqual(AsyncLoadState<Int>.empty(message: nil), .empty(message: nil))
        XCTAssertEqual(AsyncLoadState<Int>.timedOut(message: "Timed out"), .timedOut(message: "Timed out"))
        XCTAssertEqual(AsyncLoadState<Int>.error(message: "Failed"), .error(message: "Failed"))
        XCTAssertNotEqual(AsyncLoadState<Int>.empty(message: nil), .error(message: nil))
    }
}

final class ImComposeSearchAsyncPolicyTests: XCTestCase {
    private typealias P = ImComposeSearchAsyncPolicy

    func testGate() {
        XCTAssertTrue(P.usesAsyncResults(
            isSearchTab: true, hasFallbackUUID: false,
            query: " Cara "))
        XCTAssertFalse(P.usesAsyncResults(
            isSearchTab: false, hasFallbackUUID: false,
            query: "Cara"))
        XCTAssertFalse(P.usesAsyncResults(
            isSearchTab: true, hasFallbackUUID: true,
            query: "Cara"))
        XCTAssertFalse(P.usesAsyncResults(
            isSearchTab: true, hasFallbackUUID: false,
            query: " C "))
        XCTAssertFalse(P.usesAsyncResults(
            isSearchTab: true, hasFallbackUUID: false,
            query: "  "))
    }

    func testResolveFoldsIdleToEmpty() {
        let idle = GridSearchSnapshot571(tab: .people)
        XCTAssertEqual(
            P.resolve(snapshot: idle, items: [Int]()).kind,
            .empty)
        let searching = GridSearchSnapshot571(
            tab: .people, searching: true)
        let loading = P.resolve(
            snapshot: searching, items: [Int]())
        XCTAssertEqual(loading.kind, .loading)
        XCTAssertEqual(
            P.presentation(for: loading), .skeleton)
        let timedOut = GridSearchSnapshot571(
            tab: .people, hasSearched: true,
            timedOut: true)
        XCTAssertEqual(
            P.presentation(for: P.resolve(
                snapshot: timedOut, items: [Int]())),
            .timeoutRetry)
        let done = GridSearchSnapshot571(
            tab: .people, hasSearched: true)
        XCTAssertEqual(
            P.presentation(for: P.resolve(
                snapshot: done, items: [1, 2])),
            .loadedList)
        XCTAssertEqual(
            P.presentation(for: P.resolve(
                snapshot: done, items: [Int]())),
            .emptyNoResults)
        // Another tab's snapshot is not PEOPLE state:
        // resolver idles, policy folds to empty.
        let other = GridSearchSnapshot571(
            tab: .places, searching: true)
        XCTAssertEqual(
            P.resolve(snapshot: other, items: [Int]()).kind,
            .empty)
    }

    func testRetryVerdict() {
        XCTAssertEqual(
            P.retryVerdict(isConnected: true, query: " Cara "),
            .search(query: "Cara"))
        XCTAssertEqual(
            P.retryVerdict(isConnected: false, query: "Cara"),
            .disconnected(
                messageKey:
                    "shell_reconnecting_action_unavailable"))
    }

    func testExcludingAndMonogram() {
        XCTAssertEqual(
            P.excluding([1, 2, 3], ids: Set<Int>()) { $0 },
            [1, 2, 3])
        XCTAssertEqual(
            P.excluding([1, 2, 3], ids: [2]) { $0 },
            [1, 3])
        XCTAssertEqual(
            P.monogramInitials(name: "Elena Vance"), "EV")
        XCTAssertEqual(
            P.monogramInitials(name: "  elena "), "E")
        XCTAssertEqual(P.monogramInitials(name: "   "), "?")
        XCTAssertEqual(
            P.monogramInitials(name: "a  b c"), "AB")
    }
}

final class ImComposeSearchGuardPolicyTests: XCTestCase {
    private typealias G = ImComposeSearchGuardPolicy
    private typealias P = ImComposeSearchAsyncPolicy

    func testAcceptsOnlyCurrentGenerationAndQuery() {
        XCTAssertTrue(G.acceptsResult(
            resultGeneration: 3, resultQuery: " Cara ",
            currentGeneration: 3, currentQuery: "Cara"))
        XCTAssertFalse(G.acceptsResult(
            resultGeneration: 2, resultQuery: "Cara",
            currentGeneration: 3, currentQuery: "Cara"))
        XCTAssertFalse(G.acceptsResult(
            resultGeneration: 3, resultQuery: "Cara",
            currentGeneration: 3, currentQuery: "Carla"))
        XCTAssertFalse(G.acceptsResult(
            resultGeneration: 3, resultQuery: "C",
            currentGeneration: 3, currentQuery: "C"))
    }

    func testDebounceNeverShowsNoResults() {
        XCTAssertEqual(G.guardedPresentation(
            base: .emptyNoResults, isDebouncePending: true,
            resultGeneration: 1, resultQuery: "Cara",
            currentGeneration: 1, currentQuery: "Cara"),
            .skeleton)
        XCTAssertFalse(G.shouldShowNoResults(
            base: .emptyNoResults, isDebouncePending: true,
            resultGeneration: 1, resultQuery: "Cara",
            currentGeneration: 1, currentQuery: "Cara"))
    }

    func testStaleStatePresentsAsSkeleton() {
        for base in [P.Presentation.loadedList,
                     .emptyNoResults, .timeoutRetry] {
            XCTAssertEqual(G.guardedPresentation(
                base: base, isDebouncePending: false,
                resultGeneration: 1, resultQuery: "Cara",
                currentGeneration: 2,
                currentQuery: "Carla"), .skeleton)
        }
    }

    func testSettledCurrentStatePassesThrough() {
        XCTAssertEqual(G.guardedPresentation(
            base: .emptyNoResults, isDebouncePending: false,
            resultGeneration: 2, resultQuery: "Carla",
            currentGeneration: 2, currentQuery: " Carla "),
            .emptyNoResults)
        XCTAssertTrue(G.shouldShowNoResults(
            base: .emptyNoResults, isDebouncePending: false,
            resultGeneration: 2, resultQuery: "Carla",
            currentGeneration: 2, currentQuery: "Carla"))
        XCTAssertEqual(G.guardedPresentation(
            base: .timeoutRetry, isDebouncePending: false,
            resultGeneration: 2, resultQuery: "Carla",
            currentGeneration: 2, currentQuery: "Carla"),
            .timeoutRetry)
    }

    func testRetryBoundToTimedOutQuery() {
        XCTAssertEqual(G.guardedRetryVerdict(
            isConnected: true, timedOutQuery: " Cara ",
            currentQuery: "Cara"), .search(query: "Cara"))
        XCTAssertEqual(G.guardedRetryVerdict(
            isConnected: false, timedOutQuery: "Cara",
            currentQuery: "Cara"),
            .disconnected(messageKey:
                "shell_reconnecting_action_unavailable"))
    }

    func testEditedQueryRestartsInsteadOfRetargeting() {
        XCTAssertEqual(G.guardedRetryVerdict(
            isConnected: true, timedOutQuery: "Cara",
            currentQuery: " Carla "),
            .restartForEditedQuery(query: "Carla"))
        XCTAssertEqual(G.guardedRetryVerdict(
            isConnected: true, timedOutQuery: " C ",
            currentQuery: "C"), .invalidQuery)
    }
}

final class ImComposeSearchCurrentQuery2032Tests: XCTestCase {
    private typealias P = ImComposeSearchAsyncPolicy

    private func staleTimeout() -> GridSearchSnapshot571 {
        GridSearchSnapshot571(
            tab: .people, searching: false,
            hasSearched: true, timedOut: true, query: "Cara")
    }

    func testEditedQueryNeverClaimsStaleTimeoutOrRows() {
        // Android c38e4d25: connected, debounced search
        // pending -> loading, stale row/timeout hidden.
        XCTAssertEqual(P.resolveCurrentQuery(
            snapshot: staleTimeout(), items: ["Cara Stale"],
            query: "Carla", isConnected: true).kind, .loading)
        // Offline, no search will fire: unavailable key,
        // never a false no-results.
        XCTAssertEqual(P.resolveCurrentQuery(
            snapshot: staleTimeout(), items: ["Cara Stale"],
            query: "Carla", isConnected: false,
            unavailableMessageKey: "Reconnecting"),
            .empty(message: "Reconnecting"))
        XCTAssertEqual(P.presentation(for: P.resolveCurrentQuery(
            snapshot: staleTimeout(), items: [String](),
            query: "Carla", isConnected: false)),
            .unavailable)
    }

    func testOtherTabSaysNothingAboutThisQuery() {
        let places = GridSearchSnapshot571(
            tab: .places, searching: false,
            hasSearched: true, query: "Carla")
        XCTAssertEqual(P.resolveCurrentQuery(
            snapshot: places, items: [String](),
            query: "Carla", isConnected: true).kind, .loading)
        XCTAssertEqual(P.resolveCurrentQuery(
            snapshot: places, items: [String](),
            query: "Carla", isConnected: false),
            .empty(message:
                "shell_reconnecting_action_unavailable"))
    }

    func testMatchingQueryKeepsRealStates() {
        // Trimmed typed query matches stored query, so the
        // timeout (and its retry) is for this query.
        XCTAssertEqual(P.resolveCurrentQuery(
            snapshot: staleTimeout(), items: [String](),
            query: " Cara ", isConnected: true).kind,
            .timedOut)
        let done = GridSearchSnapshot571(
            tab: .people, searching: false,
            hasSearched: true, query: "Cara")
        XCTAssertEqual(P.resolveCurrentQuery(
            snapshot: done, items: [String](),
            query: "Cara", isConnected: true),
            .empty(message: nil))
        XCTAssertEqual(P.resolveCurrentQuery(
            snapshot: done, items: ["Cara Stale"],
            query: "Cara", isConnected: true),
            .loaded(["Cara Stale"]))
    }

    func testIdleCurrentQueryIsUnsearchedNotEmpty() {
        let idle = GridSearchSnapshot571(
            tab: .people, query: "Cara")
        XCTAssertEqual(P.resolveCurrentQuery(
            snapshot: idle, items: [String](),
            query: "Cara", isConnected: true).kind, .loading)
        XCTAssertEqual(P.resolveCurrentQuery(
            snapshot: idle, items: [String](),
            query: "Cara", isConnected: false).kind, .empty)
    }

    func testStartingSearchStoresTrimmedQuery() {
        let started = GridSearchSnapshot571(tab: .people)
            .startingSearch(queryID: 7, query: " Cara ")
        XCTAssertEqual(started.query, "Cara")
        XCTAssertTrue(started.searching)
        XCTAssertFalse(started.hasSearched)
        XCTAssertFalse(started.timedOut)
    }
}

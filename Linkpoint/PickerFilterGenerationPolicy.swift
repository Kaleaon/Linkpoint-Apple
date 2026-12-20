// Mirror cycle 824 (iOS): picker filter generation + anti-starvation.
//
// Origin: Android 5176cc1e (in b4be5978..5176cc1e) —
// MyEnvironmentsPickerSheet and ProfileInventoryTexturePicker claim a
// filter generation up front, run the off-main filter to completion
// under NonCancellable even when a fresh inventory emission restarts
// the effect, and publish only if the generation is still current.
// Cancelling and re-queueing on every emission could starve the first
// result indefinitely under a busy inventory crawl.
//
// iOS translation (touch, single-window sheet parameters — not macOS):
// InventoryAssetPickerSheetView currently filters synchronously in the
// view body, so there is no async filter to guard yet. This policy is
// the seam for moving that filter off the main actor: claim before any
// debounce, finish the work when inventory/query/locale churn restarts
// the originating task, publish only for the current generation, and
// abandon + invalidate on sheet dismissal or logout (the single
// window is gone; finishing would only publish into a dead sheet).
// Backgrounding alone does not invalidate: the result may publish when
// the app returns, matching the run-to-completion contract.

enum PickerFilterContinuation: Equatable {
    /// Finish the in-flight filter, then let the generation decide.
    case finishThenGenerationCheck
    /// Stop caring about the result and supersede its generation.
    case abandonAndInvalidate
}

enum PickerFilterRestart: Equatable {
    case inventoryEmission
    case queryChange
    case localeChange
    case sheetDismissed
    case logout
    case backgrounded

    var continuation: PickerFilterContinuation {
        switch self {
        case .inventoryEmission, .queryChange, .localeChange, .backgrounded:
            return .finishThenGenerationCheck
        case .sheetDismissed, .logout:
            return .abandonAndInvalidate
        }
    }
}

struct PickerFilterGenerationGate: Equatable {
    /// Generation 0 means "nothing claimed yet" and never publishes.
    private(set) var currentGeneration: UInt64 = 0
    /// True only after a current-generation result actually publishes;
    /// a superseded completion must not flip the loaded flag.
    private(set) var hasPublished = false

    /// Claim up front, before debounce or filtering starts, so an
    /// older in-flight filter can never publish after this claim.
    mutating func claim() -> UInt64 {
        currentGeneration &+= 1
        if currentGeneration == 0 {
            // Wrapped past UInt64.max: skip the never-publish sentinel.
            currentGeneration = 1
        }
        return currentGeneration
    }

    func shouldPublish(generation: UInt64) -> Bool {
        generation != 0 && generation == currentGeneration
    }

    /// Returns true when the caller may publish `generation`'s result.
    @discardableResult
    mutating func publish(generation: UInt64) -> Bool {
        guard shouldPublish(generation: generation) else { return false }
        hasPublished = true
        return true
    }

    /// Sheet dismissal / logout: supersede any in-flight generation so
    /// its late completion is inert, and reset the loaded flag for the
    /// next presentation.
    mutating func invalidate() {
        _ = claim()
        hasPublished = false
    }

    /// Apply a restart event; returns what the in-flight filter should
    /// do. Abandoning events also invalidate the gate.
    mutating func handle(_ restart: PickerFilterRestart) -> PickerFilterContinuation {
        let continuation = restart.continuation
        if continuation == .abandonAndInvalidate {
            invalidate()
        }
        return continuation
    }
}

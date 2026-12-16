import Foundation

// Mirror cycle 655 (iOS) - reconnect attempt token, the
// iOS translation of the Linux c654 exactly-once retry
// token and the mac c654 per-window attempt token.
// Translation, not copy: iOS is single-window touch, so
// the token guards the one disconnected banner surface
// across sheet dismissal, scene background/foreground
// and logout/login - not other windows.
//
// Reading the shell at 8c1618d7: initial connect has
// attempt identity (ConnectResultRetention653, c653)
// and the recovery banner retry is exactly-once per
// failed presentation (c646), but reconnectSession
// itself had none. Its LoginClient callback guarded
// only on the lifecycle state still being
// .disconnected, so a late or duplicate callback could
// land on a newer disconnect episode: a stale failure
// re-bannered a healthy re-login, a stale success
// minted a session from the old context, and a second
// terminal re-ran failure handling (password clearing,
// fatal-auth) for an attempt already settled.
//
// Rules (vector-pinned in the tests):
//   * begin() mints a monotonic token at dispatch and
//     supersedes any attempt still in flight; tokens
//     are never reused, including across invalidations;
//   * complete() applies exactly once, only to the
//     current in-flight token it names; a terminal for
//     a superseded, settled or invalidated token is
//     dropped and changes nothing - no state write, no
//     failure handling, no session minted;
//   * invalidate() (logout / live-state clear) advances
//     the watermark so an in-flight reconnect callback
//     can never land on the next account or episode;
//   * secret-free and never persisted: the token is a
//     bare counter, no credential, message or session
//     id rides with it. Process restart starts at zero,
//     with nothing in flight to drop.
// UNVERIFIED-ON-APPLE (no Xcode on this VM).

struct ReconnectAttemptToken655: Equatable {
    enum Verdict: Equatable {
        case applied
        case droppedStale
    }

    /// Token of the latest attempt; 0 = none yet. Only
    /// ever increases, including across invalidations.
    private(set) var attempt: Int = 0
    /// True between begin() and its one terminal.
    private(set) var inFlight: Bool = false

    /// Dispatch a reconnect attempt. Supersedes any
    /// attempt still in flight and returns the new
    /// attempt's token.
    mutating func begin() -> Int {
        attempt += 1
        inFlight = true
        return attempt
    }

    /// Apply the terminal for exactly the current
    /// in-flight attempt, exactly once.
    mutating func complete(token: Int) -> Verdict {
        guard token == attempt, token > 0, inFlight else {
            return .droppedStale
        }
        inFlight = false
        return .applied
    }

    /// Logout / live-state clear: settle nothing, drop
    /// any callback still in flight, and advance the
    /// watermark so it stays dropped.
    mutating func invalidate() {
        attempt += 1
        inFlight = false
    }
}

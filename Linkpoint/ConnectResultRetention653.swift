import Foundation

// Mirror cycle 653 (iOS) - connect-result retention,
// the iOS translation of the mac c651 / Linux c652 /
// Windows c652 contract. Translation, not copy: iOS is
// single-window touch, so retention serves the one
// login surface across sheet dismissal/re-presentation
// and scene background/foreground - not other windows.
//
// Reading the shell at fd0bf366: SessionBridge.login
// had a phase guard (canAttemptLogin) but no attempt
// identity, so a late/duplicate LoginClient callback
// could overwrite a newer attempt, an MFA resubmit, or
// a logout that happened while it was in flight. This
// policy is that identity plus the retained outcome.
//
// Rules (vector-pinned in the tests):
//   * one retained result, tagged with a monotonic
//     attempt token that is never reused;
//   * begin() supersedes at dispatch: the prior
//     failure/MFA outcome is replaced by in-flight
//     before any async work starts, so a stale reason
//     never renders beside a live attempt;
//   * complete() applies only to the exact in-flight
//     (or MFA-pending) token it names; a terminal for
//     a superseded/cancelled/logged-out token is
//     dropped and changes nothing - no state write, no
//     announcement, no session minted;
//   * MFA-pending is retained as pending, not failure,
//     and is single-owner: only the current token may
//     enter it, and the MFA resubmit is a new attempt
//     that supersedes it, so a late terminal for the
//     pre-MFA token can never resurrect;
//   * initial-connect failure is not a recovery
//     episode: it carries no recovery banner and no
//     Retry intent (those are post-connect only);
//   * success clears retention into the live session -
//     no stale "connected" result is retained; the
//     session snapshot owns live state from there;
//   * never persisted and secret-free: only a
//     sanitised machine code is retained, never the
//     message, password, MFA token/hash, session ids
//     or seed capability. Process restart starts with
//     no retained result.
// UNVERIFIED-ON-APPLE (no Xcode on this VM).

struct ConnectResultRetention653: Equatable {
    enum Outcome: Equatable {
        case none
        case inFlight
        case mfaPending
        case failed(code: String)
        case cancelled
    }

    enum Verdict: Equatable {
        case applied
        case droppedSuperseded
    }

    /// What a re-presented login surface should do with
    /// the retained result, given the last token it saw.
    enum Delivery: Equatable {
        case nothing
        case wait
        case deliver
    }

    private(set) var outcome: Outcome = .none
    /// Token of the retained attempt; 0 = none yet.
    /// Only ever increases, including across clears, so
    /// a cleared attempt's late terminal stays dropped.
    private(set) var attempt: Int = 0

    var isTerminal: Bool {
        switch outcome {
        case .failed, .cancelled:
            return true
        case .none, .inFlight, .mfaPending:
            return false
        }
    }

    /// An initial-connect failure is never a recovery
    /// episode and never earns the recovery banner or
    /// its Retry intent; those belong to a session
    /// that was connected and then dropped.
    var isRecoveryEpisode: Bool { false }
    var recoveryBannerEligible: Bool { false }

    /// Dispatch a new attempt. Supersedes whatever was
    /// retained - including an MFA-pending outcome,
    /// whose resubmit this is - and returns the new
    /// attempt's token.
    mutating func begin() -> Int {
        attempt += 1
        outcome = .inFlight
        return attempt
    }

    /// Apply a terminal (or MFA-pending) outcome for
    /// exactly the current attempt.
    mutating func complete(
        token: Int, outcome newOutcome: Outcome
    ) -> Verdict {
        guard token == attempt, token > 0 else {
            return .droppedSuperseded
        }
        switch (outcome, newOutcome) {
        case (.inFlight, .mfaPending),
             (.inFlight, .failed),
             (.inFlight, .cancelled):
            outcome = sanitised(newOutcome)
            return .applied
        case (.mfaPending, .failed),
             (.mfaPending, .cancelled):
            outcome = sanitised(newOutcome)
            return .applied
        default:
            return .droppedSuperseded
        }
    }

    /// Success for exactly the current attempt:
    /// retention clears into the live session, and the
    /// watermark stays so a duplicate success callback
    /// for the same token is dropped, not re-applied.
    mutating func completeSuccess(token: Int) -> Verdict {
        guard token == attempt, token > 0,
              outcome == .inFlight || outcome == .mfaPending
        else { return .droppedSuperseded }
        outcome = .none
        return .applied
    }

    /// Cancel the current attempt (sheet dismissed with
    /// intent, account switched). Only the owning token
    /// can cancel; a stale cancel changes nothing.
    mutating func cancel(token: Int) -> Verdict {
        complete(token: token, outcome: .cancelled)
    }

    /// Logout / live-state clear: drop the retained
    /// result and advance the watermark so any callback
    /// still in flight for the old attempt is dropped.
    mutating func clearForLogout() {
        attempt += 1
        outcome = .none
    }

    /// Exactly-once delivery to a re-presented login
    /// surface: deliver a terminal/MFA outcome newer
    /// than the surface's seen-token watermark, wait
    /// while that attempt is in flight, nothing for an
    /// already-seen or absent result. Announcement
    /// follows delivery, once, not per presentation.
    func delivery(seenAttempt: Int) -> Delivery {
        guard attempt > seenAttempt else { return .nothing }
        switch outcome {
        case .none:
            return .nothing
        case .inFlight:
            return .wait
        case .mfaPending, .failed, .cancelled:
            return .deliver
        }
    }

    /// Only a machine code is retained.
    static func sanitiseCode(_ code: String) -> String {
        let trimmed = code.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed.count <= 64 else {
            return "login_failed"
        }
        let allowed = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_.-"
        )
        guard trimmed.unicodeScalars.allSatisfy(allowed.contains) else {
            return "login_failed"
        }
        return trimmed
    }

    private func sanitised(_ value: Outcome) -> Outcome {
        if case .failed(let code) = value {
            return .failed(code: Self.sanitiseCode(code))
        }
        return value
    }
}

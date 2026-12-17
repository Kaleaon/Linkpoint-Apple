// Linkpoint for iOS — staged sound clear policy.
//
// Mirror cycle 694: Android 3bbd333c..ed7937bb (PR #1354)
// made staged-sound deletion awaitable by default, ran it
// inline when the caller already is the IO worker (awaiting
// would deadlock), cleared the pending-clear generation on
// rejection / interruption-or-cancellation before the clear
// started / execution failure, left it to the started task
// when interruption lands after start, and removed the
// duplicate clear calls from the host so one owner clears.
// iOS had no staged-clear generation tracking at all; this
// is that policy in iOS parameters — pure Foundation, the
// coordinator owns the single clear path, no thread identity
// is invented (the host reports whether it is on its IO
// worker). UNVERIFIED-ON-APPLE (no Xcode in this sandbox).

import Foundation

/// How a staged-sound clear executes.
enum StagedSoundClearExecution: Equatable {
    /// Caller already is the IO worker: run inline, never
    /// await a queue the caller itself must drain.
    case inlineOnWorker
    /// Submit to the IO worker and await completion.
    case submitAndAwait
    /// Submit to the IO worker and return immediately.
    case submitFireAndForget
}

/// How a submitted staged-sound clear ended.
enum StagedSoundClearOutcome: Equatable {
    case completed
    /// The IO worker refused the submission outright.
    case rejected
    /// Await was interrupted before the clear started; the
    /// queued task was cancelled without running.
    case interruptedBeforeStart
    /// Await was interrupted after the clear started; the
    /// started task still owns the pending generation.
    case interruptedAfterStart
    case cancelledBeforeStart
    case cancelledAfterStart
    /// The clear itself threw.
    case executionFailed
}

enum StagedSoundClearPolicy {
    /// `clearStagedSounds` awaits by default (Android
    /// `clearStagedSounds(awaitCompletion: true)`); a grid
    /// switch reset does not (`awaitClear: false`).
    static let clearStagedSoundsAwaitsByDefault = true
    static let gridSwitchResetAwaitsByDefault = false

    /// Staged decode files (`decodeViaAVAudioFile`) live in
    /// the temporary directory under one name shape, owned
    /// here so the staging host and the deletion sweep can
    /// never drift apart (session 1453, G-694-1 host).
    static let stagedFilePrefix = "linkpoint-snd-"
    static let stagedFileSuffix = ".audio"

    /// A staged file younger than this may belong to a
    /// decode still running; only older orphans (a crash
    /// or kill between staging and the defer-delete) are
    /// swept.
    static let stagedFileStaleAgeSeconds: TimeInterval = 3600

    static func stagedFileName(id: UUID) -> String {
        stagedFilePrefix + id.uuidString + stagedFileSuffix
    }

    /// Whether the staged-file sweep may delete `name`:
    /// only this app's staged shape, never a file a live
    /// decode still holds, never one whose age is unknown,
    /// future-dated, or under the stale bound.
    static func shouldDeleteStagedFile(
        name: String,
        modifiedAt: Date?,
        now: Date,
        inUseNames: Set<String>
    ) -> Bool {
        guard name.hasPrefix(stagedFilePrefix) else {
            return false
        }
        guard name.hasSuffix(stagedFileSuffix) else {
            return false
        }
        guard name.count
            > stagedFilePrefix.count + stagedFileSuffix.count
        else {
            return false
        }
        guard !inUseNames.contains(name) else {
            return false
        }
        guard let modifiedAt else {
            return false
        }
        return now.timeIntervalSince(modifiedAt)
            >= stagedFileStaleAgeSeconds
    }

    static func execution(
        awaitCompletion: Bool,
        callerIsIOWorker: Bool
    ) -> StagedSoundClearExecution {
        guard awaitCompletion else {
            return .submitFireAndForget
        }
        return callerIsIOWorker ? .inlineOnWorker : .submitAndAwait
    }

    /// Whether resolving `outcome` clears a pending-clear
    /// generation. Only an in-place clear tracks a pending
    /// generation (`preserveInUse`: the staging directory
    /// stays current, so in-use files are preserved), and
    /// only the matching generation is ever cleared — a
    /// stale resolution must not clear a newer clear.
    static func shouldClearPendingGeneration(
        outcome: StagedSoundClearOutcome,
        preserveInUse: Bool,
        pendingGeneration: UInt64?,
        expectedGeneration: UInt64
    ) -> Bool {
        guard preserveInUse, pendingGeneration == expectedGeneration else {
            return false
        }
        switch outcome {
        case .completed, .rejected, .interruptedBeforeStart,
             .cancelledBeforeStart, .executionFailed:
            return true
        case .interruptedAfterStart, .cancelledAfterStart:
            // The started task resolves its own generation
            // when it finishes; clearing here would let a
            // duplicate clear race the running one.
            return false
        }
    }

    /// Pending-clear generation tracker. One owner, one
    /// clear at a time: a duplicate clear request while a
    /// generation is pending coalesces instead of queueing
    /// a second deletion pass.
    struct Tracker: Equatable {
        private(set) var pendingGeneration: UInt64?
        private(set) var lastIssuedGeneration: UInt64 = 0

        /// Begin a clear. Returns its generation, or `nil`
        /// when a clear is already pending (duplicate call
        /// coalesced into the running one).
        mutating func beginClear(preserveInUse: Bool) -> UInt64? {
            guard pendingGeneration == nil else {
                return nil
            }
            lastIssuedGeneration &+= 1
            if preserveInUse {
                pendingGeneration = lastIssuedGeneration
            }
            return lastIssuedGeneration
        }

        /// Resolve a begun clear. Returns whether the
        /// pending generation was cleared.
        @discardableResult
        mutating func resolve(
            outcome: StagedSoundClearOutcome,
            generation: UInt64,
            preserveInUse: Bool
        ) -> Bool {
            guard StagedSoundClearPolicy.shouldClearPendingGeneration(
                outcome: outcome,
                preserveInUse: preserveInUse,
                pendingGeneration: pendingGeneration,
                expectedGeneration: generation
            ) else {
                return false
            }
            pendingGeneration = nil
            return true
        }
    }
}

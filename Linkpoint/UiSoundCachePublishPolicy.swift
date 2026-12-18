// Linkpoint for iOS — local UI-sound cache publish policy.
//
// Mirror cycle 736: Android LocalUiSounds (contract B of the
// c735 Android leg) made its WAV cache writes atomic — PCM
// synthesis stays outside the cache lock, while prune +
// temp-write + rename publish run inside one lock as a single
// unit, and a duplicate sound pool is released only when it is
// not the instance just chosen. iOS has no local UI-sound
// cache yet (InWorldSoundPcmCache is the in-memory decoded-PCM
// LRU for in-world sounds, a different store), so this is the
// decision contract in iOS parameters: pure value state for
// the single-window touch shell, no file or audio side effects
// here. Host wiring (synthesiser, cache directory under the
// app sandbox, AVAudioPlayer pool) is the follow-up; nothing
// here invents protocol behaviour.
//
// Contract (Android LocalUiSounds, post-c735 contract B):
// - Synthesis is expensive and runs OUTSIDE the publish lock,
//   so a slow render never blocks another publish. Two
//   attempts for the same effect may therefore synthesise
//   concurrently; that wasted work is accepted deliberately
//   and the last atomic rename wins.
// - Prune and publish share ONE lock and one atomic section:
//   prune (once, on the first publish) then temp-write then
//   rename-over-destination, so a concurrent prune can never
//   delete a half-written or just-renamed entry. The temp
//   name is unique per attempt so concurrent writers never
//   collide on the temp path.
// - A duplicate pool instance is released only when it exists
//   and is not identical (===) to the chosen instance;
//   releasing the chosen pool would silence the sound about
//   to play.
// - iOS lifecycle: an attempt cancelled before it enters the
//   atomic section abandons without pruning or publishing
//   (backgrounding mid-synthesis leaves the cache untouched);
//   once inside the section it completes — the section is
//   short and must not be left half-published.

import Foundation

/// One ordered step of a cache publish attempt. The host
/// executes steps in order; only `pruneOnce`, `writeTemp` and
/// `renamePublish` run inside the publish lock.
enum UiSoundCachePublishStep: Equatable {
    case synthesizeOutsideLock
    case acquirePublishLock
    case pruneOnce
    case writeTemp(uniqueName: String)
    case renamePublish
    case releasePublishLock
}

/// Why a publish attempt did not publish.
enum UiSoundCachePublishAbandonment: Equatable {
    /// Cancelled (e.g. app backgrounded) before entering the
    /// atomic section; cache left untouched.
    case cancelledBeforeLock
}

/// Decision for one publish attempt.
enum UiSoundCachePublishDecision: Equatable {
    case publish(steps: [UiSoundCachePublishStep], generation: Int)
    case abandoned(UiSoundCachePublishAbandonment)
}

/// Pure publish-ordering state for the UI-sound cache. One
/// instance per cache directory; the host serialises calls
/// the same way it serialises the publish lock itself.
struct UiSoundCachePublishPolicy: Equatable {
    /// Whether the one-time prune has been planned into a
    /// publish. Prune rides the first publish's atomic
    /// section and never runs again for this cache.
    private(set) var prunePlanned = false
    /// Monotonic attempt counter; every publish carries its
    /// generation so the host can log last-rename-wins races
    /// instead of suppressing a genuine concurrent publish.
    private(set) var generation = 0

    /// Plan one publish attempt for `effectKey`.
    ///
    /// - Parameter cancelledBeforeLock: true when the attempt
    ///   was cancelled during synthesis, before acquiring the
    ///   publish lock. The attempt abandons and neither the
    ///   prune nor the generation is consumed, so the next
    ///   attempt still prunes.
    mutating func planPublish(
        effectKey: String,
        cancelledBeforeLock: Bool,
        tempUniqueName: String
    ) -> UiSoundCachePublishDecision {
        if cancelledBeforeLock {
            return .abandoned(.cancelledBeforeLock)
        }
        generation += 1
        var steps: [UiSoundCachePublishStep] = [
            .synthesizeOutsideLock,
            .acquirePublishLock,
        ]
        if !prunePlanned {
            steps.append(.pruneOnce)
            prunePlanned = true
        }
        steps.append(.writeTemp(uniqueName: tempUniqueName))
        steps.append(.renamePublish)
        steps.append(.releasePublishLock)
        return .publish(steps: steps, generation: generation)
    }

    /// Identity guard for duplicate-pool release: release the
    /// duplicate only when it exists and is not the very
    /// instance chosen for playback.
    static func shouldReleaseDuplicate<Pool: AnyObject>(
        chosen: Pool?,
        duplicate: Pool?
    ) -> Bool {
        guard let duplicate else { return false }
        return duplicate !== chosen
    }

    /// Whether `steps` keeps the atomicity contract: synthesis
    /// precedes the lock, and prune/temp-write/rename all sit
    /// strictly between lock acquire and release, in order.
    static func stepsHonourAtomicity(
        _ steps: [UiSoundCachePublishStep]
    ) -> Bool {
        guard let synth = steps.firstIndex(of: .synthesizeOutsideLock),
              let acquire = steps.firstIndex(of: .acquirePublishLock),
              let rename = steps.firstIndex(of: .renamePublish),
              let release = steps.firstIndex(of: .releasePublishLock),
              synth < acquire, acquire < rename, rename < release
        else { return false }
        for (index, step) in steps.enumerated() {
            switch step {
            case .pruneOnce, .writeTemp, .renamePublish:
                if index <= acquire || index >= release {
                    return false
                }
            case .synthesizeOutsideLock, .acquirePublishLock,
                 .releasePublishLock:
                break
            }
        }
        if let prune = steps.firstIndex(of: .pruneOnce),
           let write = steps.firstIndex(where: {
               if case .writeTemp = $0 { return true }
               return false
           }), prune > write {
            return false
        }
        return true
    }
}

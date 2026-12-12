// Linkpoint for iOS — per-request HTTP response byte caps
// (mirror cycle 455, STAGED).
//
// Swift translation of Android PR #113 merge
// 39c53bfdc4fd095ef1aaadcd881a10877b1933d0 (31 files
// +884/-115), verified in HEAD form at Android 052ce1a2 via
// PAT (Http.kt / CachingHttp.kt / SoundFetcher.kt contents at
// that ref; Android main has since moved to c92c46c3, a CI
// fix — caps unchanged in the files read). Landing BLOCKED
// on s896 execution-risk flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple, NOT re-asked. No Xcode — Apple
// proof pending, UNVERIFIED-ON-APPLE, honestly unwired.
//
// Exact Android contract mirrored:
// - Http.get/post/put/delete/request gain maxResponseBytes,
//   default DEFAULT_MAX_RESPONSE_BYTES = 16 MiB; negative
//   values rejected (require / IllegalArgumentException).
// - effectiveResponseCap: status >= 400 caps the body at
//   min(maxResponseBytes, MAX_ERROR_RESPONSE_BYTES = 64 KiB);
//   success statuses use the caller's cap unchanged.
// - readBoundedBytes: declaredLength > cap rejected upfront
//   (IOException, no body read); initial buffer
//   min(declared, 64 KiB) when declared > 0, else
//   min(cap, 8 KiB) — never pre-allocates an untrusted
//   declared length; 8 KiB chunks; streamed total > cap
//   throws IOException (early abort, at most cap + 8 KiB
//   read). Exact-cap bodies succeed; cap + 1 fails.
// - MAX_HEADER_BYTES = 64 KiB (raw-socket header lines;
//   chunked parser rejects negative/signed/overflow hex
//   sizes — URLSession owns framing on iOS, see below).
// - CachingHttp forwards the cap to its delegate and guards
//   cached hits: cached.size > maxResponseBytes throws
//   IOException instead of serving the oversized entry.
// - OkHttp + UrlConnectionHttp both replace whole-body
//   reads with the bounded stream. Test fakes updated to
//   carry maxResponseBytes through every Http override.
// - Domain caps: capability / login XML-RPC / grid-info /
//   grid-splash metadata / voice signaling / material
//   writer = 1 MiB; sound = 4 MiB (maxBytesPerSound);
//   texture / mesh / sculpt = 32 MiB.
//
// iOS PARAMETERS (translation, never a macOS copy):
// - URLSession has no OkHttp/UrlConnection; the bounded-read
//   analogue is URLSession.bytes(for:) streaming with an
//   expectedContentLength pre-check, cancelling the task
//   the moment the streamed total exceeds the effective
//   cap. data(for:) cannot enforce a cap mid-download and
//   must not be used on capped paths (CachingHttp.swift:79
//   get / :98 post, AppUpdateChecker.swift:57,
//   Diagnostics.swift:600, SessionBridge.swift:4576 are
//   whole-body today — landing patch in LANDING-NOTE.md).
// - Touch / single-window / safe areas: no UI surface; caps
//   are a memory-safety bound under iOS strict lifecycle —
//   an unbounded body on a backgrounded/foregrounded app is
//   a jetsam risk, so rejection is a thrown error the
//   caller surfaces, never a silent truncation.
// - The core Http seam itself is base-owned (commonMain
//   Http.kt has no maxResponseBytes; appleMain
//   HttpNSURLSession is unbounded — s1062 survey). This
//   staged policy is the iOS shell half; the base signature
//   + actuals need the coordinator's WORK-QUEUE claim
//   (U-67 in flight), not a shell-only duplicate.

import Foundation

/// Errors mirroring Android's IllegalArgumentException
/// (negative cap) and IOException (oversized body) split.
enum HttpResponseCapError: Error, Equatable {
    case negativeCap(Int)
    case declaredLengthExceeds(declared: Int64, limit: Int)
    case bodyExceeds(limit: Int)
    case cachedBodyExceeds(size: Int, limit: Int)
}

/// Pure per-request HTTP response byte-cap policy
/// (Android `Http` companion + `effectiveResponseCap` +
/// `readBoundedBytes` bounds + domain cap constants).
enum HttpResponseCapPolicy {
    static let defaultMaxResponseBytes: Int = 16 * 1024 * 1024
    static let maxErrorResponseBytes: Int = 64 * 1024
    static let maxHeaderBytes: Int = 64 * 1024
    static let chunkBytes: Int = 8 * 1024

    // Domain caps (exact Android call-site values).
    static let maxCapabilityResponseBytes: Int = 1 * 1024 * 1024
    static let maxLoginResponseBytes: Int = 1 * 1024 * 1024
    static let maxGridMetadataBytes: Int = 1 * 1024 * 1024
    static let maxVoiceSignalingBytes: Int = 1 * 1024 * 1024
    static let maxMaterialWriterBytes: Int = 1 * 1024 * 1024
    static let maxSoundBytes: Int = 4 * 1024 * 1024
    static let maxTextureResponseBytes: Int = 32 * 1024 * 1024
    static let maxMeshResponseBytes: Int = 32 * 1024 * 1024
    static let maxSculptResponseBytes: Int = 32 * 1024 * 1024

    /// Android `require(maxResponseBytes >= 0)`.
    static func validate(maxResponseBytes: Int) throws {
        if maxResponseBytes < 0 {
            throw HttpResponseCapError.negativeCap(maxResponseBytes)
        }
    }

    /// Android `effectiveResponseCap`: error bodies
    /// (status >= 400) capped at 64 KiB or the caller's
    /// smaller cap; success uses the caller's cap.
    static func effectiveCap(status: Int, maxResponseBytes: Int) throws -> Int {
        try validate(maxResponseBytes: maxResponseBytes)
        if status >= 400 {
            return min(maxResponseBytes, maxErrorResponseBytes)
        }
        return maxResponseBytes
    }

    /// Upfront declared-length rejection: a declared length
    /// over the cap fails before any body byte is read.
    /// Unknown length (-1, URLSession's
    /// expectedContentLength sentinel) passes to streaming.
    static func checkDeclaredLength(_ declaredLength: Int64, limit: Int) throws {
        try validate(maxResponseBytes: limit)
        if declaredLength > Int64(limit) {
            throw HttpResponseCapError.declaredLengthExceeds(
                declared: declaredLength, limit: limit
            )
        }
    }

    /// Initial buffer capacity: never pre-allocate an
    /// untrusted declared length (Android readBoundedBytes).
    static func initialCapacity(declaredLength: Int64, limit: Int) -> Int {
        if declaredLength > 0 {
            return Int(min(declaredLength, 65_536))
        }
        return min(limit, chunkBytes)
    }

    /// Streaming accumulator decision for one chunk: returns
    /// the new total, or throws the moment it exceeds the
    /// limit (caller cancels the URLSession task — early
    /// abort reads at most limit + one chunk).
    static func accumulate(total: Int, chunkCount: Int, limit: Int) throws -> Int {
        try validate(maxResponseBytes: limit)
        let next = total + chunkCount
        if next > limit {
            throw HttpResponseCapError.bodyExceeds(limit: limit)
        }
        return next
    }

    /// CachingHttp cached-hit guard: an oversized cached
    /// entry is an error, never served.
    static func checkCached(size: Int, maxResponseBytes: Int) throws {
        try validate(maxResponseBytes: maxResponseBytes)
        if size > maxResponseBytes {
            throw HttpResponseCapError.cachedBodyExceeds(
                size: size, limit: maxResponseBytes
            )
        }
    }
}

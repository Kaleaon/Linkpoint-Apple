// Linkpoint for iOS — pure-Swift thread-safe GOP ring buffer for Instant Replay
// and trailing micro-video extraction (LinkpointCore, parity with Linkpoint-Android PR #1876 / #1973).
//
// Zero UIKit, Metal, or AVFoundation imports so `swift test` verifies keyframe
// eviction, memory bounds, and monotonic PTS rebasing directly on macOS and Linux.

import Foundation

/// A single encoded H.264 video or AAC audio sample stored in `GopReplayRingBuffer`.
struct EncodedReplaySample: Equatable, Sendable {
    let isAudio: Bool
    let bytes: Data
    let presentationTimeUs: Int64
    let durationUs: Int64
    let flags: Int32
    let isKeyFrame: Bool

    init(
        isAudio: Bool,
        bytes: Data,
        presentationTimeUs: Int64,
        durationUs: Int64 = 0,
        flags: Int32 = 0,
        isKeyFrame: Bool = false
    ) {
        self.isAudio = isAudio
        self.bytes = bytes
        self.presentationTimeUs = presentationTimeUs
        self.durationUs = durationUs
        self.flags = flags
        self.isKeyFrame = isKeyFrame
    }
}

/// Immutable snapshot of rebased video and audio samples extracted from
/// `GopReplayRingBuffer` starting at a keyframe with presentation timestamps
/// rebased monotonically from `0` microseconds.
struct ReplayBufferSnapshot: Equatable, Sendable {
    let videoSamples: [EncodedReplaySample]
    let audioSamples: [EncodedReplaySample]
    let durationMs: Int64
    let totalBytes: Int64
    let gopCount: Int

    var isEmpty: Bool {
        videoSamples.isEmpty
    }
}

/// Thread-safe, pure-Swift in-memory GOP ring buffer for Instant Replay capture.
///
/// - Drops video samples arriving before the first IDR keyframe so snapshots
///   always start cleanly on a decodable keyframe.
/// - Groups video samples into keyframe-bounded GOP buckets and evicts complete
///   oldest GOPs (plus audio older than the newly retained oldest keyframe)
///   whenever buffered duration exceeds `maxWindowUs` or total bytes exceed `maxBytes`.
/// - `snapshotRebased()` and `snapshotTrailingRebased(trailingDurationMs:)` copy
///   out rebased samples monotonically from `0` µs without stopping or mutating
///   the live ring buffer.
final class GopReplayRingBuffer: @unchecked Sendable {
    private static let microsPerSecond: Int64 = 1_000_000

    private final class GopBucket {
        let startPtsUs: Int64
        var lastPtsUs: Int64
        var samples: [EncodedReplaySample] = []
        var byteSize: Int64 = 0

        init(startPtsUs: Int64, lastPtsUs: Int64) {
            self.startPtsUs = startPtsUs
            self.lastPtsUs = lastPtsUs
        }

        func add(_ sample: EncodedReplaySample) {
            samples.append(sample)
            byteSize += Int64(sample.bytes.count)
            if sample.presentationTimeUs > lastPtsUs {
                lastPtsUs = sample.presentationTimeUs
            }
        }
    }

    let windowSeconds: Int
    let maxWindowUs: Int64
    let maxBytes: Int64

    private let lock = NSLock()
    private var gops: [GopBucket] = []
    private var audioSamples: [EncodedReplaySample] = []
    private var videoBytes: Int64 = 0
    private var audioBytes: Int64 = 0
    private var evictedGopCountInternal = 0

    init(
        windowSeconds: Int = VideoRecordingPolicy.defaultReplayWindowSeconds,
        maxBytes: Int64 = VideoRecordingPolicy.fullReplayBufferBytes
    ) {
        let clampedWindow = min(
            max(windowSeconds, VideoRecordingPolicy.minReplayWindowSeconds),
            VideoRecordingPolicy.maxReplayWindowSeconds
        )
        self.windowSeconds = clampedWindow
        self.maxWindowUs = Int64(clampedWindow) * Self.microsPerSecond
        self.maxBytes = max(maxBytes, 1)
    }

    var totalBytes: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return videoBytes + audioBytes
    }

    var gopCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return gops.count
    }

    var evictedGopCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return evictedGopCountInternal
    }

    var bufferedDurationUs: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return unlockedBufferedDurationUs()
    }

    var bufferedDurationMs: Int64 {
        bufferedDurationUs / 1_000
    }

    /// Append an encoded H.264 video sample. Non-keyframe samples arriving before
    /// the first keyframe are ignored so the buffer always begins on a decodable IDR frame.
    @discardableResult
    func appendVideo(
        bytes: Data,
        presentationTimeUs: Int64,
        durationUs: Int64 = 0,
        flags: Int32 = 0,
        isKeyFrame: Bool
    ) -> Bool {
        guard !bytes.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }

        let safePtsUs = max(presentationTimeUs, 0)
        if !isKeyFrame, gops.isEmpty {
            return false
        }

        let sample = EncodedReplaySample(
            isAudio: false,
            bytes: Data(bytes),
            presentationTimeUs: safePtsUs,
            durationUs: max(durationUs, 0),
            flags: flags,
            isKeyFrame: isKeyFrame
        )

        if isKeyFrame {
            let bucket = GopBucket(startPtsUs: safePtsUs, lastPtsUs: safePtsUs)
            bucket.add(sample)
            gops.append(bucket)
        } else if let lastBucket = gops.last {
            lastBucket.add(sample)
        }

        videoBytes += Int64(sample.bytes.count)
        evictIfNeededLocked()
        return true
    }

    /// Append an encoded AAC audio sample aligned to the oldest retained video keyframe.
    @discardableResult
    func appendAudio(
        bytes: Data,
        presentationTimeUs: Int64,
        durationUs: Int64 = 0,
        flags: Int32 = 0
    ) -> Bool {
        guard !bytes.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }

        let safePtsUs = max(presentationTimeUs, 0)
        if let oldestVideoPtsUs = gops.first?.startPtsUs, safePtsUs < oldestVideoPtsUs {
            return false
        }

        let sample = EncodedReplaySample(
            isAudio: true,
            bytes: Data(bytes),
            presentationTimeUs: safePtsUs,
            durationUs: max(durationUs, 0),
            flags: flags,
            isKeyFrame: false
        )
        audioSamples.append(sample)
        audioBytes += Int64(sample.bytes.count)
        evictIfNeededLocked()
        return true
    }

    /// Take a consistent non-destructive snapshot of all retained GOPs and aligned audio
    /// with strictly monotonic 0-based presentation timestamps.
    func snapshotRebased() -> ReplayBufferSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return snapshotFromGopIndexLocked(0)
    }

    /// Take a consistent non-destructive trailing snapshot covering approximately
    /// the most recent `trailingDurationMs` milliseconds starting from the keyframe-aligned
    /// GOP at or immediately preceding the cutoff, without mutating the live ring buffer.
    func snapshotTrailingRebased(trailingDurationMs: Int64) -> ReplayBufferSnapshot {
        lock.lock()
        defer { lock.unlock() }

        guard !gops.isEmpty, trailingDurationMs > 0 else {
            return ReplayBufferSnapshot(
                videoSamples: [],
                audioSamples: [],
                durationMs: 0,
                totalBytes: 0,
                gopCount: 0
            )
        }

        let targetSpanUs = max(trailingDurationMs, 1) * 1_000
        let newestPtsUs = gops[gops.count - 1].lastPtsUs
        let oldestPtsUs = gops[0].startPtsUs
        let cutoffPtsUs = max(newestPtsUs - targetSpanUs, oldestPtsUs)

        var startGopIndex = gops.count - 1
        while startGopIndex > 0, gops[startGopIndex].startPtsUs > cutoffPtsUs {
            startGopIndex -= 1
        }
        return snapshotFromGopIndexLocked(startGopIndex)
    }

    /// Clear all buffered video and audio samples.
    func clear() {
        lock.lock()
        defer { lock.unlock() }
        gops.removeAll(keepingCapacity: false)
        audioSamples.removeAll(keepingCapacity: false)
        videoBytes = 0
        audioBytes = 0
    }

    // MARK: - Private Locked Helpers

    private func unlockedBufferedDurationUs() -> Int64 {
        guard let first = gops.first, let last = gops.last else { return 0 }
        return max(last.lastPtsUs - first.startPtsUs, 0)
    }

    private func unlockedTotalBytes() -> Int64 {
        videoBytes + audioBytes
    }

    private func snapshotFromGopIndexLocked(_ startGopIndex: Int) -> ReplayBufferSnapshot {
        guard !gops.isEmpty, startGopIndex >= 0, startGopIndex < gops.count else {
            return ReplayBufferSnapshot(
                videoSamples: [],
                audioSamples: [],
                durationMs: 0,
                totalBytes: 0,
                gopCount: 0
            )
        }

        let originPtsUs = gops[startGopIndex].startPtsUs
        var rebasedVideo: [EncodedReplaySample] = []
        var lastVideoPtsUs: Int64?
        var snapshotBytes: Int64 = 0

        for gopIdx in startGopIndex ..< gops.count {
            let gop = gops[gopIdx]
            for sample in gop.samples {
                var rebasedPtsUs = max(sample.presentationTimeUs - originPtsUs, 0)
                if let prev = lastVideoPtsUs, rebasedPtsUs <= prev {
                    rebasedPtsUs = prev + 1
                }
                lastVideoPtsUs = rebasedPtsUs
                rebasedVideo.append(
                    EncodedReplaySample(
                        isAudio: false,
                        bytes: sample.bytes,
                        presentationTimeUs: rebasedPtsUs,
                        durationUs: sample.durationUs,
                        flags: sample.flags,
                        isKeyFrame: sample.isKeyFrame
                    )
                )
                snapshotBytes += Int64(sample.bytes.count)
            }
        }

        var rebasedAudio: [EncodedReplaySample] = []
        var lastAudioPtsUs: Int64?
        for sample in audioSamples {
            if sample.presentationTimeUs < originPtsUs { continue }
            var rebasedPtsUs = max(sample.presentationTimeUs - originPtsUs, 0)
            if let prev = lastAudioPtsUs, rebasedPtsUs <= prev {
                rebasedPtsUs = prev + 1
            }
            lastAudioPtsUs = rebasedPtsUs
            rebasedAudio.append(
                EncodedReplaySample(
                    isAudio: true,
                    bytes: sample.bytes,
                    presentationTimeUs: rebasedPtsUs,
                    durationUs: sample.durationUs,
                    flags: sample.flags,
                    isKeyFrame: false
                )
            )
            snapshotBytes += Int64(sample.bytes.count)
        }

        let videoSpanUs: Int64 = if rebasedVideo.count >= 2,
                                    let first = rebasedVideo.first,
                                    let last = rebasedVideo.last {
            max(last.presentationTimeUs - first.presentationTimeUs, 0)
        } else {
            0
        }

        let audioSpanUs: Int64 = if rebasedAudio.count >= 2,
                                    let first = rebasedAudio.first,
                                    let last = rebasedAudio.last {
            max(last.presentationTimeUs - first.presentationTimeUs, 0)
        } else {
            0
        }

        let durationMs = max(videoSpanUs, audioSpanUs) / 1_000
        return ReplayBufferSnapshot(
            videoSamples: rebasedVideo,
            audioSamples: rebasedAudio,
            durationMs: durationMs,
            totalBytes: snapshotBytes,
            gopCount: gops.count - startGopIndex
        )
    }

    private func evictIfNeededLocked() {
        while gops.count > 1, unlockedBufferedDurationUs() > maxWindowUs || unlockedTotalBytes() > maxBytes {
            let removed = gops.removeFirst()
            videoBytes = max(videoBytes - removed.byteSize, 0)
            evictedGopCountInternal += 1
            if let oldest = gops.first {
                trimAudioBeforeLocked(oldest.startPtsUs)
            }
        }

        if gops.isEmpty {
            while !audioSamples.isEmpty, audioBytes > maxBytes {
                let removed = audioSamples.removeFirst()
                audioBytes = max(audioBytes - Int64(removed.bytes.count), 0)
            }
            if audioSamples.count > 1, let newestAudioPts = audioSamples.last?.presentationTimeUs {
                while audioSamples.count > 1,
                      let oldestAudioPts = audioSamples.first?.presentationTimeUs,
                      newestAudioPts - oldestAudioPts > maxWindowUs {
                    let removed = audioSamples.removeFirst()
                    audioBytes = max(audioBytes - Int64(removed.bytes.count), 0)
                }
            }
            return
        }

        if let oldest = gops.first {
            trimAudioBeforeLocked(oldest.startPtsUs)
        }

        while unlockedTotalBytes() > maxBytes, !audioSamples.isEmpty {
            let removed = audioSamples.removeFirst()
            audioBytes = max(audioBytes - Int64(removed.bytes.count), 0)
        }

        if unlockedTotalBytes() > maxBytes, gops.count == 1 {
            let removed = gops.removeFirst()
            videoBytes = max(videoBytes - removed.byteSize, 0)
            evictedGopCountInternal += 1
        }
    }

    private func trimAudioBeforeLocked(_ cutoffPtsUs: Int64) {
        while let first = audioSamples.first, first.presentationTimeUs < cutoffPtsUs {
            audioSamples.removeFirst()
            audioBytes = max(audioBytes - Int64(first.bytes.count), 0)
        }
    }
}

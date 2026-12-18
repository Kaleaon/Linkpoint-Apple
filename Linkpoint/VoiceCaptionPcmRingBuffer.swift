// Linkpoint for iOS — non-blocking bounded ring buffer for decoded remote
// WebRTC PCM16 playout audio destined for on-device speech recognition.
//
// Pure Swift (`LinkpointCore`-safe on Linux and macOS). Writes from the
// WebRTC real-time audio render thread (`writeRawPcm16NonBlocking`) allocate
// zero heap memory and never acquire a blocking lock: if contended or full,
// frames are dropped rather than stalling real-time audio playout.

#if canImport(Darwin)
    import Darwin
#endif
import Foundation

/// Bounded, real-time-safe ring buffer for 16-bit signed integer PCM playout
/// frames tapped from WebRTC's `RTCAudioDeviceDelegate.getPlayoutData`.
final class VoiceCaptionPcmRingBuffer: @unchecked Sendable {
    /// Target sample rate fed to on-device speech recognition (16 kHz).
    static let targetSampleRateHz: Int = 16_000
    /// Target channel count fed to on-device speech recognition (mono).
    static let targetChannelCount: Int = 1
    /// Default ring capacity in bytes (192 KB ≈ 2.0 s of 48 kHz mono PCM16).
    static let defaultCapacityBytes: Int = 192 * 1024

    let capacityBytes: Int

    #if canImport(Darwin)
        private let unfairLock: os_unfair_lock_t
    #else
        private let fallbackLock = NSLock()
    #endif

    private let storage: UnsafeMutableRawPointer
    private var readPos: Int = 0
    private var writePos: Int = 0
    private var available: Int = 0
    private var closed: Bool = false
    private var dropped: Int64 = 0
    private var lastSampleRate: Int = targetSampleRateHz
    private var lastChannelCount: Int = targetChannelCount

    init(capacityBytes: Int = VoiceCaptionPcmRingBuffer.defaultCapacityBytes) {
        let alignedCapacity = max(2, capacityBytes - (capacityBytes % 2))
        self.capacityBytes = alignedCapacity
        self.storage = UnsafeMutableRawPointer.allocate(
            byteCount: alignedCapacity,
            alignment: MemoryLayout<Int16>.alignment
        )
        #if canImport(Darwin)
            let lockPtr = os_unfair_lock_t.allocate(capacity: 1)
            lockPtr.initialize(to: os_unfair_lock_s())
            self.unfairLock = lockPtr
        #endif
    }

    deinit {
        storage.deallocate()
        #if canImport(Darwin)
            unfairLock.deinitialize(count: 1)
            unfairLock.deallocate()
        #endif
    }

    var availableBytes: Int {
        withBlockingLock { available }
    }

    var droppedBytes: Int64 {
        withBlockingLock { dropped }
    }

    var isClosed: Bool {
        withBlockingLock { closed }
    }

    var currentFormat: (sampleRate: Int, channelCount: Int) {
        withBlockingLock { (lastSampleRate, lastChannelCount) }
    }

    // MARK: - Real-time audio thread write (zero allocations, non-blocking)

    /// Mirrors raw 16-bit little-endian PCM bytes from the WebRTC render thread.
    /// Never allocates heap memory and never blocks: if the lock is momentarily
    /// contended, the frame is dropped immediately so audio playout is never delayed.
    @discardableResult
    func writeRawPcm16NonBlocking(
        bytes: UnsafeRawPointer,
        byteCount: Int,
        sampleRate: Int,
        channelCount: Int
    ) -> Int {
        guard byteCount >= 2, sampleRate > 0, channelCount > 0 else {
            return 0
        }
        let alignedCount = byteCount - (byteCount % 2)
        guard alignedCount > 0 else { return 0 }

        guard tryAcquireLock() else {
            return 0
        }
        defer { releaseLock() }

        guard !closed else { return 0 }

        if sampleRate != lastSampleRate || channelCount != lastChannelCount {
            // Format changed (e.g., audio route switch); clear stale samples
            // so the consumer never mixes mismatched sample rates.
            readPos = 0
            writePos = 0
            available = 0
            lastSampleRate = sampleRate
            lastChannelCount = channelCount
        }

        let effectiveOffset: Int
        let effectiveLength: Int
        if alignedCount > capacityBytes {
            let excess = alignedCount - capacityBytes
            dropped += Int64(excess)
            effectiveOffset = excess
            effectiveLength = capacityBytes
        } else {
            effectiveOffset = 0
            effectiveLength = alignedCount
        }

        let overflow = (available + effectiveLength) - capacityBytes
        if overflow > 0 {
            readPos = (readPos + overflow) % capacityBytes
            available -= overflow
            dropped += Int64(overflow)
        }

        let srcBase = bytes.advanced(by: effectiveOffset)
        let firstChunk = min(effectiveLength, capacityBytes - writePos)
        memcpy(storage.advanced(by: writePos), srcBase, firstChunk)
        let remaining = effectiveLength - firstChunk
        if remaining > 0 {
            memcpy(storage, srcBase.advanced(by: firstChunk), remaining)
        }
        writePos = (writePos + effectiveLength) % capacityBytes
        available += effectiveLength
        return effectiveLength
    }

    /// Convenience helper for Swift callers and unit tests to push `Int16` PCM frames.
    @discardableResult
    func writePcm16Samples(
        _ samples: [Int16],
        sampleRate: Int,
        channelCount: Int
    ) -> Int {
        guard !samples.isEmpty else { return 0 }
        return samples.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return 0 }
            return writeRawPcm16NonBlocking(
                bytes: baseAddress,
                byteCount: rawBuffer.count,
                sampleRate: sampleRate,
                channelCount: channelCount
            )
        }
    }

    // MARK: - Consumer drain & framing (background thread)

    /// Drains up to `maxBytes` of raw interleaved PCM16 bytes along with the
    /// recorded source sample rate and channel count. Returns an empty array
    /// when no complete frame is available or the buffer is closed and drained.
    func drainRawBytes(maxBytes: Int) -> (data: [Int16], sampleRate: Int, channelCount: Int) {
        guard maxBytes >= 2 else {
            return ([], Self.targetSampleRateHz, Self.targetChannelCount)
        }
        return withBlockingLock {
            let frameAlignment = max(2, lastChannelCount * 2)
            let clamped = min(maxBytes, available)
            let toRead = clamped - (clamped % frameAlignment)
            guard toRead > 0 else {
                return ([], lastSampleRate, lastChannelCount)
            }

            let sampleCount = toRead / MemoryLayout<Int16>.size
            var samples = [Int16](repeating: 0, count: sampleCount)
            samples.withUnsafeMutableBytes { destBuffer in
                guard let destBase = destBuffer.baseAddress else { return }
                let firstChunk = min(toRead, capacityBytes - readPos)
                memcpy(destBase, storage.advanced(by: readPos), firstChunk)
                let remaining = toRead - firstChunk
                if remaining > 0 {
                    memcpy(destBase.advanced(by: firstChunk), storage, remaining)
                }
            }
            readPos = (readPos + toRead) % capacityBytes
            available -= toRead
            return (samples, lastSampleRate, lastChannelCount)
        }
    }

    /// Drains available audio and converts it into 16 kHz mono 16-bit PCM
    /// samples suitable for `SFSpeechAudioBufferRecognitionRequest`.
    func drainMono16kHz(maxSourceBytes: Int = 16_384) -> [Int16] {
        let drained = drainRawBytes(maxBytes: maxSourceBytes)
        guard !drained.data.isEmpty else { return [] }
        return Self.convertToMono16kHz(
            samples: drained.data,
            sampleRate: drained.sampleRate,
            channelCount: drained.channelCount,
            targetSampleRate: Self.targetSampleRateHz
        )
    }

    /// Pure-Swift downmix and linear resample from arbitrary interleaved PCM16
    /// (for example 48 kHz stereo or 48 kHz mono) to `targetSampleRate` mono PCM16.
    static func convertToMono16kHz(
        samples: [Int16],
        sampleRate: Int,
        channelCount: Int,
        targetSampleRate: Int = targetSampleRateHz
    ) -> [Int16] {
        guard !samples.isEmpty, sampleRate > 0, channelCount > 0, targetSampleRate > 0 else {
            return []
        }
        let frameCount = samples.count / channelCount
        guard frameCount > 0 else { return [] }

        // Fast path: already mono at target sample rate.
        if channelCount == 1 && sampleRate == targetSampleRate {
            return samples
        }

        // Step 1: downmix to mono Int16.
        var mono: [Int16]
        if channelCount == 1 {
            mono = samples
        } else {
            mono = [Int16](repeating: 0, count: frameCount)
            for frame in 0 ..< frameCount {
                var sum = 0
                let base = frame * channelCount
                for channel in 0 ..< channelCount {
                    sum += Int(samples[base + channel])
                }
                let averaged = sum / channelCount
                mono[frame] = Int16(clamping: averaged)
            }
        }

        // Step 2: linear resample to targetSampleRate (typically 48 kHz -> 16 kHz).
        if sampleRate == targetSampleRate {
            return mono
        }

        let outFrames = max(1, Int((Int64(frameCount) * Int64(targetSampleRate)) / Int64(sampleRate)))
        var output = [Int16](repeating: 0, count: outFrames)
        let ratio = Double(sampleRate) / Double(targetSampleRate)
        let lastIndex = frameCount - 1

        for idx in 0 ..< outFrames {
            let srcPos = Double(idx) * ratio
            let idx0 = min(max(Int(srcPos), 0), lastIndex)
            let idx1 = min(idx0 + 1, lastIndex)
            let frac = srcPos - Double(idx0)
            let s0 = Double(mono[idx0])
            let s1 = Double(mono[idx1])
            let interpolated = Int((s0 + (s1 - s0) * frac).rounded())
            output[idx] = Int16(clamping: interpolated)
        }
        return output
    }

    /// Discards any buffered audio without closing the buffer.
    func clear() {
        withBlockingLock {
            readPos = 0
            writePos = 0
            available = 0
        }
    }

    /// Marks the buffer closed so background consumers stop draining.
    func close() {
        withBlockingLock {
            closed = true
        }
    }

    /// Reopens and resets the buffer for a fresh captioning session.
    func reset() {
        withBlockingLock {
            readPos = 0
            writePos = 0
            available = 0
            closed = false
            dropped = 0
        }
    }

    // MARK: - Lock primitives

    @inline(__always)
    private func tryAcquireLock() -> Bool {
        #if canImport(Darwin)
            return os_unfair_lock_trylock(unfairLock)
        #else
            return fallbackLock.try()
        #endif
    }

    @inline(__always)
    private func releaseLock() {
        #if canImport(Darwin)
            os_unfair_lock_unlock(unfairLock)
        #else
            fallbackLock.unlock()
        #endif
    }

    @inline(__always)
    private func withBlockingLock<T>(_ body: () -> T) -> T {
        #if canImport(Darwin)
            os_unfair_lock_lock(unfairLock)
            defer { os_unfair_lock_unlock(unfairLock) }
            return body()
        #else
            fallbackLock.lock()
            defer { fallbackLock.unlock() }
            return body()
        #endif
    }
}

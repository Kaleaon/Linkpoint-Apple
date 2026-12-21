// Linkpoint for iOS — 44.1 kHz Mono 16-bit PCM Capture Buffer & Camera Capture Logic.
//
// Pure-Swift mirror of Android `MicPcmCaptureBuffer.kt` (PR #1980):
// - Enforces Second Life's 30-second sound upload duration cap (`1_323_000` samples at 44.1 kHz).
// - Computes normalized RMS microphone level in `[0, 1]` for the live level meter.
// - Encodes mono 16-bit PCM samples into a standard 44-byte RIFF WAVE (`.wav`) container
//   (PCM format 1, 1 channel, 44,100 Hz, 16 bits/sample) ready for Upload Studio.
// - Provides pure-Swift power-of-two texture dimension helpers for `CameraTextureCaptureSheetView`.

import Foundation

/// Validated metadata parsed from a RIFF WAVE PCM header.
struct WavHeaderInfo: Equatable, Sendable {
    let audioFormat: UInt16
    let channelCount: UInt16
    let sampleRateHz: UInt32
    let byteRate: UInt32
    let blockAlign: UInt16
    let bitsPerSample: UInt16
    let dataSizeBytes: UInt32
    let riffChunkSize: UInt32
}

/// Pure-Swift 44.1 kHz mono 16-bit PCM capture buffer for on-device microphone recording.
final class MicPcmCaptureBuffer {
    static let defaultSampleRateHz: Int = 44_100
    static let defaultMaxDurationSec: Float = 30.0
    static let defaultMaxSamples: Int = defaultSampleRateHz * 30
    static let wavHeaderSizeBytes: Int = 44

    let sampleRateHz: Int
    let maxDurationSec: Float
    let maxSamples: Int

    private let lock = NSLock()
    private var samples: [Int16] = []

    init(
        sampleRateHz: Int = MicPcmCaptureBuffer.defaultSampleRateHz,
        maxDurationSec: Float = MicPcmCaptureBuffer.defaultMaxDurationSec
    ) {
        let safeRate = max(sampleRateHz, 1)
        let safeDuration = (maxDurationSec.isFinite && maxDurationSec > 0) ? maxDurationSec : Self.defaultMaxDurationSec
        self.sampleRateHz = safeRate
        self.maxDurationSec = safeDuration
        self.maxSamples = max(Int(Double(safeRate) * Double(safeDuration)), 1)
        self.samples.reserveCapacity(min(self.maxSamples, safeRate * 4))
    }

    /// Number of mono 16-bit PCM samples currently buffered.
    var sampleCount: Int {
        lock.lock(); defer { lock.unlock() }
        return samples.count
    }

    /// Recorded duration in seconds.
    var durationSec: Float {
        Float(sampleCount) / Float(sampleRateHz)
    }

    /// Remaining recordable time in seconds (clamped to `>= 0`).
    var remainingSec: Float {
        Float(max(maxSamples - sampleCount, 0)) / Float(sampleRateHz)
    }

    /// True once the buffer has reached the configured duration cap (30s for Second Life).
    var isFull: Bool {
        sampleCount >= maxSamples
    }

    /// Append mono 16-bit PCM samples, clamping at `maxSamples`.
    /// Returns the number of samples actually accepted (`0` when already full).
    @discardableResult
    func append(_ chunk: [Int16]) -> Int {
        guard !chunk.isEmpty else { return 0 }
        lock.lock(); defer { lock.unlock() }
        let remaining = maxSamples - samples.count
        guard remaining > 0 else { return 0 }
        let toCopy = min(chunk.count, remaining)
        samples.append(contentsOf: chunk.prefix(toCopy))
        return toCopy
    }

    /// Append mono 16-bit PCM samples from an unsafe buffer pointer, clamping at `maxSamples`.
    @discardableResult
    func append(pointer: UnsafePointer<Int16>, count: Int) -> Int {
        guard count > 0 else { return 0 }
        lock.lock(); defer { lock.unlock() }
        let remaining = maxSamples - samples.count
        guard remaining > 0 else { return 0 }
        let toCopy = min(count, remaining)
        let buffer = UnsafeBufferPointer(start: pointer, count: toCopy)
        samples.append(contentsOf: buffer)
        return toCopy
    }

    /// Reset the buffer to empty without releasing capacity.
    func reset() {
        lock.lock()
        samples.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    /// Copy out the exact recorded mono 16-bit PCM samples.
    func toPcm16Array() -> [Int16] {
        lock.lock(); defer { lock.unlock() }
        return samples
    }

    /// Serialize the buffered mono 16-bit PCM samples into a valid RIFF WAVE (`.wav`) payload.
    func toWavData() -> Data {
        Self.encodePcm16MonoToWav(toPcm16Array(), sampleRateHz: sampleRateHz)
    }

    /// Compute normalized RMS audio level in `[0, 1]` for a live microphone level meter.
    static func computeNormalizedLevel(_ chunk: [Int16]) -> Float {
        guard !chunk.isEmpty else { return 0 }
        var sumSq = 0.0
        for sample in chunk {
            let normalized = Double(sample) / 32_768.0
            sumSq += normalized * normalized
        }
        let rms = Float((sumSq / Double(chunk.count)).squareRoot())
        return min(max(rms * 2.5, 0.0), 1.0)
    }

    /// Encode mono 16-bit PCM samples into a standard 44-byte-header RIFF WAVE (`.wav`) container.
    static func encodePcm16MonoToWav(
        _ pcm16Mono: [Int16],
        sampleRateHz: Int = defaultSampleRateHz
    ) -> Data {
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let bytesPerSample: UInt32 = UInt32(bitsPerSample / 8)
        let safeRate = UInt32(max(sampleRateHz, 1))
        let byteRate: UInt32 = safeRate * UInt32(channels) * bytesPerSample
        let blockAlign: UInt16 = channels * UInt16(bytesPerSample)
        let dataSize: UInt32 = UInt32(pcm16Mono.count) * bytesPerSample
        let riffChunkSize: UInt32 = 36 + dataSize

        var data = Data()
        data.reserveCapacity(wavHeaderSizeBytes + Int(dataSize))

        // RIFF header
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        appendLittleEndian(riffChunkSize, to: &data)
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"

        // fmt chunk
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        appendLittleEndian(UInt32(16), to: &data) // PCM fmt chunk size
        appendLittleEndian(UInt16(1), to: &data) // AudioFormat = 1 (PCM)
        appendLittleEndian(channels, to: &data)
        appendLittleEndian(safeRate, to: &data)
        appendLittleEndian(byteRate, to: &data)
        appendLittleEndian(blockAlign, to: &data)
        appendLittleEndian(bitsPerSample, to: &data)

        // data chunk
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        appendLittleEndian(dataSize, to: &data)

        for sample in pcm16Mono {
            appendLittleEndian(UInt16(bitPattern: sample), to: &data)
        }
        return data
    }

    /// Parse and validate a standard 44-byte RIFF WAVE PCM header.
    static func parseWavHeader(_ data: Data) -> WavHeaderInfo? {
        guard data.count >= wavHeaderSizeBytes else { return nil }
        let bytes = [UInt8](data.prefix(wavHeaderSizeBytes))
        guard bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46, // RIFF
              bytes[8] == 0x57, bytes[9] == 0x41, bytes[10] == 0x56, bytes[11] == 0x45, // WAVE
              bytes[12] == 0x66, bytes[13] == 0x6D, bytes[14] == 0x74, bytes[15] == 0x20, // fmt
              bytes[36] == 0x64, bytes[37] == 0x61, bytes[38] == 0x74, bytes[39] == 0x61 else { // data
            return nil
        }
        let riffChunkSize = readUInt32LE(bytes, offset: 4)
        let fmtSize = readUInt32LE(bytes, offset: 16)
        guard fmtSize == 16 else { return nil }
        let audioFormat = readUInt16LE(bytes, offset: 20)
        let channelCount = readUInt16LE(bytes, offset: 22)
        let sampleRateHz = readUInt32LE(bytes, offset: 24)
        let byteRate = readUInt32LE(bytes, offset: 28)
        let blockAlign = readUInt16LE(bytes, offset: 32)
        let bitsPerSample = readUInt16LE(bytes, offset: 34)
        let dataSizeBytes = readUInt32LE(bytes, offset: 40)
        guard riffChunkSize == 36 + dataSizeBytes,
              data.count == wavHeaderSizeBytes + Int(dataSizeBytes) else {
            return nil
        }
        return WavHeaderInfo(
            audioFormat: audioFormat,
            channelCount: channelCount,
            sampleRateHz: sampleRateHz,
            byteRate: byteRate,
            blockAlign: blockAlign,
            bitsPerSample: bitsPerSample,
            dataSizeBytes: dataSizeBytes,
            riffChunkSize: riffChunkSize
        )
    }

    private static func appendLittleEndian(_ value: UInt16, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendLittleEndian(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func readUInt16LE(_ bytes: [UInt8], offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}

/// Pure-Swift sizing helpers shared by camera capture and local texture import.
enum CameraTextureCaptureLogic {
    static let allowedPowerOfTwoDimensions: [Int] = [64, 128, 256, 512, 1024]

    /// Snap an arbitrary positive pixel dimension to the nearest power-of-two size
    /// clamped to `[64, maxDimension]`.
    static func nearestPowerOfTwoDimension(_ dimension: Int, maxDimension: Int = 1024) -> Int {
        let clampedMax = min(max(maxDimension, 64), 1024)
        let safeDim = min(max(dimension, 64), clampedMax)
        var best = 64
        var bestDelta = abs(safeDim - 64)
        for candidate in allowedPowerOfTwoDimensions where candidate <= clampedMax {
            let delta = abs(safeDim - candidate)
            if delta <= bestDelta {
                best = candidate
                bestDelta = delta
            }
        }
        return best
    }
}

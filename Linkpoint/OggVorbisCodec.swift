// Linkpoint — Ogg Vorbis codec wrapper (`libogg` + `libvorbis` + `libvorbisfile`
// + `libvorbisenc`) plus pure-Swift 16-bit PCM WAV validation & resampling.
//
// Pure-Swift compatible with `LinkpointCore` (`swift test` on Linux and macOS):
// - On Apple targets where the bundled `ogg.xcframework` + `vorbis.xcframework`
//   (or `OggVorbis.xcframework`) are linked, `NativeLibVorbisBackend` decodes
//   `.ogg` to 44.1 kHz mono Float PCM (capped at 35 seconds) and encodes
//   16-bit PCM `.wav` to 44.1 kHz Ogg Vorbis in memory.
// - Under SwiftPM (`LinkpointCore`), WAV header parsing, duration/format bounds,
//   linear resampling, sample sanitization, and pluggable backend hooks compile
//   and execute without UIKit, AVFAudio, or linkpoint_base imports.

import Foundation
#if canImport(ogg) && canImport(vorbis)
    import ogg
    import vorbis
#endif

/// Errors raised during `.ogg` decoding or `.wav` -> `.ogg` transcoding.
enum OggVorbisCodecError: Error, Equatable, LocalizedError {
    case emptyInput
    case invalidOggStream
    case invalidWavHeader(String)
    case unsupportedWavFormat(Int)
    case unsupportedWavBitDepth(Int)
    case unsupportedWavChannelCount(Int)
    case invalidSampleRate(Int)
    case clipTooLong(durationSeconds: Float, maxSeconds: Float)
    case codecUnavailable
    case encodeFailed(Int32)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Audio payload is empty."
        case .invalidOggStream:
            return "Audio stream is not a valid Ogg Vorbis file."
        case .invalidWavHeader(let detail):
            return "Invalid WAV header: \(detail)"
        case .unsupportedWavFormat(let format):
            return "WAV audio format \(format) is not uncompressed PCM (format 1)."
        case .unsupportedWavBitDepth(let bits):
            return "WAV bit depth \(bits)-bit is unsupported; Second Life requires 16-bit PCM."
        case .unsupportedWavChannelCount(let channels):
            return "WAV channel count \(channels) is unsupported; expected mono or stereo."
        case .invalidSampleRate(let rate):
            return "WAV sample rate \(rate) Hz is invalid."
        case .clipTooLong(let duration, let maxSec):
            return String(
                format: "Clip is %.1fs; Second Life limits sound uploads to %.0f seconds.",
                duration,
                maxSec
            )
        case .codecUnavailable:
            return "Ogg Vorbis native codec is unavailable on this build target."
        case .encodeFailed(let code):
            return "Ogg Vorbis encoding failed (libvorbis error \(code))."
        }
    }
}

/// Parsed 16-bit uncompressed PCM `.wav` payload.
struct ParsedWavPcm: Equatable {
    let channels: Int
    let sampleRateHz: Int
    let bitsPerSample: Int
    /// Interleaved normalized float samples in `[-1, 1]`.
    let interleavedSamples: [Float]
    let frameCount: Int
    let durationSeconds: Float
}

/// Decoded mono 44.1 kHz PCM result from `.ogg` decoding.
struct DecodedOggPcm: Equatable {
    let sampleRateHz: Int
    let samples: [Float]
    let truncated: Bool
}

/// Pluggable backend for native `libogg`/`libvorbis` operations so SwiftPM
/// unit tests can exercise all bounds, caching, and upload paths deterministically.
protocol OggVorbisCodecBackend: Sendable {
    var isNativeAvailable: Bool { get }
    func decodeOggToMono44100(
        data: Data,
        maxMonoSamples: Int
    ) throws -> DecodedOggPcm
    func encodePcmToOgg(
        interleavedSamples: [Float],
        channels: Int,
        sampleRateHz: Int,
        quality: Float
    ) throws -> Data
}

/// Swift facade over `libogg`, `libvorbis`, `libvorbisfile`, and `libvorbisenc`.
enum OggVorbisCodec {
    static let targetSampleRateHz = BinauralHrtfMixerPolicy.sampleRateHz
    static let maxDecodeMonoSamples = BinauralHrtfMixerPolicy.maxDecodedMonoSamples
    static let maxUploadDurationSeconds: Float = 30.05
    static let defaultEncodeQuality: Float = 0.4

    private static let backendLock = NSLock()
    private static var activeBackend: any OggVorbisCodecBackend = NativeLibVorbisBackend()

    static var isNativeCodecAvailable: Bool {
        backendLock.lock()
        let available = activeBackend.isNativeAvailable
        backendLock.unlock()
        return available
    }

    /// Replaces the codec backend (for unit tests). Returns the previous backend.
    @discardableResult
    static func installBackendForTesting(_ backend: any OggVorbisCodecBackend) -> any OggVorbisCodecBackend {
        backendLock.lock()
        let previous = activeBackend
        activeBackend = backend
        backendLock.unlock()
        return previous
    }

    static func resetDefaultBackendForTesting() {
        backendLock.lock()
        activeBackend = NativeLibVorbisBackend()
        backendLock.unlock()
    }

    // MARK: - Decode (.ogg -> 44.1 kHz mono PCM)

    /// Decodes an Ogg Vorbis bitstream to sanitized 44.1 kHz mono PCM, capped at
    /// `maxMonoSamples` (default 35 seconds = 1,543,500 samples).
    static func decodeToMono44100(
        _ oggData: Data,
        maxMonoSamples: Int = maxDecodeMonoSamples
    ) throws -> DecodedOggPcm {
        guard !oggData.isEmpty else {
            throw OggVorbisCodecError.emptyInput
        }
        guard oggData.count >= 4,
              oggData[oggData.startIndex] == 0x4F, // 'O'
              oggData[oggData.startIndex + 1] == 0x67, // 'g'
              oggData[oggData.startIndex + 2] == 0x67, // 'g'
              oggData[oggData.startIndex + 3] == 0x53 // 'S'
        else {
            throw OggVorbisCodecError.invalidOggStream
        }
        let cap = min(maxDecodeMonoSamples, max(1, maxMonoSamples))
        backendLock.lock()
        let backend = activeBackend
        backendLock.unlock()
        let raw = try backend.decodeOggToMono44100(data: oggData, maxMonoSamples: cap)
        let sanitized = sanitizeSamples(raw.samples, cap: cap)
        return DecodedOggPcm(
            sampleRateHz: targetSampleRateHz,
            samples: sanitized,
            truncated: raw.truncated || raw.samples.count > cap
        )
    }

    // MARK: - WAV validation, parsing & resampling

    /// Validates whether `bytes` is a valid Second Life-uploadable 16-bit PCM `.wav`
    /// (uncompressed format 1, 16-bit, 1 or 2 channels, duration <= 30.05 s).
    /// Returns `nil` when valid, or an actionable error message when invalid.
    static func validateWavForUpload(_ bytes: Data) -> String? {
        do {
            _ = try parseWavPcm(bytes, maxDurationSeconds: maxUploadDurationSeconds)
            return nil
        } catch let error as OggVorbisCodecError {
            return error.localizedDescription
        } catch {
            return error.localizedDescription
        }
    }

    /// Parses an uncompressed 16-bit PCM RIFF/WAVE file into normalized `[-1, 1]` samples.
    static func parseWavPcm(
        _ bytes: Data,
        maxDurationSeconds: Float? = maxUploadDurationSeconds
    ) throws -> ParsedWavPcm {
        guard bytes.count >= 44 else {
            throw OggVorbisCodecError.invalidWavHeader("File is too short (\(bytes.count) bytes).")
        }
        let riff = String(decoding: bytes.prefix(4), as: UTF8.self)
        let wave = String(decoding: bytes.subdata(in: 8 ..< 12), as: UTF8.self)
        guard riff == "RIFF", wave == "WAVE" else {
            throw OggVorbisCodecError.invalidWavHeader("Missing RIFF/WAVE header.")
        }

        var pos = 12
        var audioFormat: Int?
        var channels: Int?
        var sampleRate: Int?
        var bitsPerSample: Int?
        var pcmChunkRange: Range<Int>?

        while pos + 8 <= bytes.count {
            let chunkId = String(decoding: bytes.subdata(in: pos ..< (pos + 4)), as: UTF8.self)
            let chunkSize = Int(readUInt32LE(bytes, at: pos + 4))
            let dataStart = pos + 8
            let dataEnd = min(bytes.count, dataStart + chunkSize)
            if chunkId == "fmt ", dataEnd - dataStart >= 16 {
                audioFormat = Int(readUInt16LE(bytes, at: dataStart))
                channels = Int(readUInt16LE(bytes, at: dataStart + 2))
                sampleRate = Int(readUInt32LE(bytes, at: dataStart + 4))
                bitsPerSample = Int(readUInt16LE(bytes, at: dataStart + 14))
            } else if chunkId == "data" {
                pcmChunkRange = dataStart ..< dataEnd
            }
            let padded = chunkSize + (chunkSize & 1)
            if padded <= 0 && chunkSize > 0 { break }
            pos = dataStart + padded
        }

        guard let audioFormat, let channels, let sampleRate, let bitsPerSample else {
            throw OggVorbisCodecError.invalidWavHeader("Missing fmt chunk.")
        }
        guard audioFormat == 1 else {
            throw OggVorbisCodecError.unsupportedWavFormat(audioFormat)
        }
        guard bitsPerSample == 16 else {
            throw OggVorbisCodecError.unsupportedWavBitDepth(bitsPerSample)
        }
        guard channels == 1 || channels == 2 else {
            throw OggVorbisCodecError.unsupportedWavChannelCount(channels)
        }
        guard sampleRate >= 8_000, sampleRate <= 192_000 else {
            throw OggVorbisCodecError.invalidSampleRate(sampleRate)
        }
        guard let pcmRange = pcmChunkRange, pcmRange.count >= channels * 2 else {
            throw OggVorbisCodecError.invalidWavHeader("Missing or empty PCM data chunk.")
        }

        let bytesPerFrame = channels * 2
        let frameCount = pcmRange.count / bytesPerFrame
        guard frameCount > 0 else {
            throw OggVorbisCodecError.invalidWavHeader("PCM data chunk contains zero frames.")
        }

        let duration = Float(frameCount) / Float(sampleRate)
        if let maxDurationSeconds, duration > maxDurationSeconds {
            throw OggVorbisCodecError.clipTooLong(
                durationSeconds: duration,
                maxSeconds: 30.0
            )
        }

        let totalSamples = frameCount * channels
        var samples = [Float]()
        samples.reserveCapacity(totalSamples)
        let scale: Float = 1.0 / 32_768.0
        bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = pcmRange.lowerBound
            for _ in 0 ..< totalSamples {
                let lo = UInt16(base.load(fromByteOffset: offset, as: UInt8.self))
                let hi = UInt16(base.load(fromByteOffset: offset + 1, as: UInt8.self))
                let signed = Int16(bitPattern: lo | (hi << 8))
                let normalized = Float(signed) * scale
                samples.append(min(1.0, max(-1.0, normalized)))
                offset += 2
            }
        }

        return ParsedWavPcm(
            channels: channels,
            sampleRateHz: sampleRate,
            bitsPerSample: bitsPerSample,
            interleavedSamples: samples,
            frameCount: frameCount,
            durationSeconds: duration
        )
    }

    /// Transcodes a validated 16-bit PCM `.wav` payload to 44.1 kHz Ogg Vorbis in memory.
    static func encodeWavToOgg(
        _ wavData: Data,
        quality: Float = defaultEncodeQuality
    ) throws -> Data {
        let parsed = try parseWavPcm(wavData, maxDurationSeconds: maxUploadDurationSeconds)
        let resampled: [Float]
        if parsed.sampleRateHz == targetSampleRateHz {
            resampled = parsed.interleavedSamples
        } else {
            resampled = resampleInterleaved(
                parsed.interleavedSamples,
                channels: parsed.channels,
                fromRate: parsed.sampleRateHz,
                toRate: targetSampleRateHz
            )
        }
        let clampedQuality = quality.isFinite ? min(1.0, max(-0.1, quality)) : defaultEncodeQuality
        backendLock.lock()
        let backend = activeBackend
        backendLock.unlock()
        return try backend.encodePcmToOgg(
            interleavedSamples: resampled,
            channels: parsed.channels,
            sampleRateHz: targetSampleRateHz,
            quality: clampedQuality
        )
    }

    // MARK: - Resampling & Sanitization Helpers

    /// Session 1456: output frame count for a resample,
    /// saturated at `cap` before any Double -> Int conversion.
    /// The previous `Int((Double(count) / ratio).rounded())`
    /// trapped on extreme rate ratios even though the result
    /// was about to be capped (and a non-positive cap trapped
    /// in reserveCapacity / the output range); in-range counts
    /// are unchanged.
    static func resampledFrameCount(
        inputFrames: Int,
        fromRate: Int,
        toRate: Int,
        cap: Int
    ) -> Int {
        guard inputFrames > 0, fromRate > 0, toRate > 0, cap > 0 else {
            return 0
        }
        let scaled = Double(inputFrames) * Double(toRate) / Double(fromRate)
        guard scaled.isFinite, scaled.rounded() < Double(cap) else {
            return cap
        }
        return max(1, Int(scaled.rounded()))
    }

    /// Linearly resamples mono PCM from `fromRate` to `toRate`, capped at `maxOutputSamples`.
    static func resampleMono(
        _ input: [Float],
        fromRate: Int,
        toRate: Int,
        maxOutputSamples: Int = maxDecodeMonoSamples
    ) -> [Float] {
        guard !input.isEmpty, fromRate > 0, toRate > 0, maxOutputSamples > 0 else { return [] }
        if fromRate == toRate {
            return sanitizeSamples(input, cap: maxOutputSamples)
        }
        let ratio = Double(fromRate) / Double(toRate)
        let expected = resampledFrameCount(
            inputFrames: input.count, fromRate: fromRate, toRate: toRate, cap: maxOutputSamples
        )
        var output = [Float]()
        output.reserveCapacity(expected)
        let lastIdx = input.count - 1
        for i in 0 ..< expected {
            let srcPos = min(Double(lastIdx), Double(i) * ratio)
            let idx0 = Int(srcPos)
            let idx1 = min(lastIdx, idx0 + 1)
            let frac = Float(srcPos - Double(idx0))
            let s0 = sanitizeSample(input[idx0])
            let s1 = sanitizeSample(input[idx1])
            output.append(s0 + (s1 - s0) * frac)
        }
        return output
    }

    /// Linearly resamples interleaved PCM (1 or 2 channels) from `fromRate` to `toRate`.
    static func resampleInterleaved(
        _ input: [Float],
        channels: Int,
        fromRate: Int,
        toRate: Int,
        maxOutputFrames: Int = maxDecodeMonoSamples
    ) -> [Float] {
        guard !input.isEmpty, channels > 0, fromRate > 0, toRate > 0, maxOutputFrames > 0 else {
            return []
        }
        let inputFrames = input.count / channels
        guard inputFrames > 0 else { return [] }
        if fromRate == toRate {
            return input.map(sanitizeSample)
        }
        let ratio = Double(fromRate) / Double(toRate)
        let outputFrames = resampledFrameCount(
            inputFrames: inputFrames, fromRate: fromRate, toRate: toRate, cap: maxOutputFrames
        )
        var output = [Float]()
        let reserve = outputFrames.multipliedReportingOverflow(by: channels)
        output.reserveCapacity(reserve.overflow ? outputFrames : reserve.partialValue)
        let lastFrame = inputFrames - 1
        for outFrame in 0 ..< outputFrames {
            let srcPos = min(Double(lastFrame), Double(outFrame) * ratio)
            let f0 = Int(srcPos)
            let f1 = min(lastFrame, f0 + 1)
            let frac = Float(srcPos - Double(f0))
            for ch in 0 ..< channels {
                let s0 = sanitizeSample(input[f0 * channels + ch])
                let s1 = sanitizeSample(input[f1 * channels + ch])
                output.append(s0 + (s1 - s0) * frac)
            }
        }
        return output
    }

    /// Sanitizes non-finite PCM samples to `0` and clamps finite samples to `[-1, 1]`.
    static func sanitizeSample(_ sample: Float) -> Float {
        sample.isFinite ? min(1.0, max(-1.0, sample)) : 0.0
    }

    static func sanitizeSamples(_ samples: [Float], cap: Int) -> [Float] {
        let count = min(samples.count, max(0, cap))
        var out = [Float]()
        out.reserveCapacity(count)
        for i in 0 ..< count {
            out.append(sanitizeSample(samples[i]))
        }
        return out
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        guard offset + 2 <= data.count else { return 0 }
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return b0 | (b1 << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}

// MARK: - Native libogg / libvorbis Backend

struct NativeLibVorbisBackend: OggVorbisCodecBackend {
    #if canImport(ogg) && canImport(vorbis)
        var isNativeAvailable: Bool { true }

        private final class MemoryReadContext {
            let data: Data
            var offset: Int = 0
            init(data: Data) { self.data = data }
        }

        func decodeOggToMono44100(
            data: Data,
            maxMonoSamples: Int
        ) throws -> DecodedOggPcm {
            let context = MemoryReadContext(data: data)
            let unmanaged = Unmanaged.passRetained(context)
            defer { unmanaged.release() }

            var callbacks = ov_callbacks(
                read_func: { ptr, size, nmemb, datasource in
                    guard let ptr, let datasource else { return 0 }
                    let ctx = Unmanaged<MemoryReadContext>.fromOpaque(datasource).takeUnretainedValue()
                    let requested = size * nmemb
                    let remaining = ctx.data.count - ctx.offset
                    guard remaining > 0, requested > 0 else { return 0 }
                    let toCopy = min(requested, remaining)
                    ctx.data.withUnsafeBytes { raw in
                        guard let base = raw.baseAddress else { return }
                        memcpy(ptr, base.advanced(by: ctx.offset), toCopy)
                    }
                    ctx.offset += toCopy
                    return toCopy / max(1, size)
                },
                seek_func: { datasource, offset, whence in
                    guard let datasource else { return -1 }
                    let ctx = Unmanaged<MemoryReadContext>.fromOpaque(datasource).takeUnretainedValue()
                    let newOffset: Int64
                    switch whence {
                    case SEEK_SET:
                        newOffset = offset
                    case SEEK_CUR:
                        newOffset = Int64(ctx.offset) + offset
                    case SEEK_END:
                        newOffset = Int64(ctx.data.count) + offset
                    default:
                        return -1
                    }
                    guard newOffset >= 0, newOffset <= Int64(ctx.data.count) else { return -1 }
                    ctx.offset = Int(newOffset)
                    return 0
                },
                close_func: nil,
                tell_func: { datasource in
                    guard let datasource else { return -1 }
                    let ctx = Unmanaged<MemoryReadContext>.fromOpaque(datasource).takeUnretainedValue()
                    return Int(ctx.offset)
                }
            )

            var vf = OggVorbis_File()
            let openStatus = ov_open_callbacks(unmanaged.toOpaque(), &vf, nil, 0, callbacks)
            guard openStatus == 0 else {
                throw OggVorbisCodecError.invalidOggStream
            }
            defer { ov_clear(&vf) }

            guard let infoPtr = ov_info(&vf, -1) else {
                throw OggVorbisCodecError.invalidOggStream
            }
            let channels = Int(infoPtr.pointee.channels)
            let sourceRate = Int(infoPtr.pointee.rate)
            guard channels > 0, sourceRate > 0 else {
                throw OggVorbisCodecError.invalidOggStream
            }

            let sourceCap = max(
                1,
                Int((Double(maxMonoSamples) * Double(sourceRate) / Double(OggVorbisCodec.targetSampleRateHz)).rounded(.up)) + 1
            )
            var monoSource = [Float]()
            monoSource.reserveCapacity(min(sourceCap, sourceRate * 10))
            var truncated = false
            var currentSection: Int32 = 0
            let invChannels = 1.0 / Float(channels)

            while true {
                var pcmChannels: UnsafeMutablePointer<UnsafeMutablePointer<Float>?>?
                let framesRead = ov_read_float(&vf, &pcmChannels, 4096, &currentSection)
                if framesRead == 0 {
                    break
                }
                if framesRead < 0 {
                    // Corrupt hole/frame: skip and continue safely unless no samples recovered.
                    continue
                }
                guard let pcmChannels else { continue }
                let count = Int(framesRead)
                for frame in 0 ..< count {
                    if monoSource.count >= sourceCap {
                        truncated = true
                        break
                    }
                    var sum: Float = 0
                    for ch in 0 ..< channels {
                        if let chPtr = pcmChannels[ch] {
                            sum += OggVorbisCodec.sanitizeSample(chPtr[frame])
                        }
                    }
                    monoSource.append(OggVorbisCodec.sanitizeSample(sum * invChannels))
                }
                if truncated {
                    break
                }
            }

            guard !monoSource.isEmpty else {
                throw OggVorbisCodecError.invalidOggStream
            }

            let mono44100 = OggVorbisCodec.resampleMono(
                monoSource,
                fromRate: sourceRate,
                toRate: OggVorbisCodec.targetSampleRateHz,
                maxOutputSamples: maxMonoSamples
            )
            return DecodedOggPcm(
                sampleRateHz: OggVorbisCodec.targetSampleRateHz,
                samples: mono44100,
                truncated: truncated
            )
        }

        func encodePcmToOgg(
            interleavedSamples: [Float],
            channels: Int,
            sampleRateHz: Int,
            quality: Float
        ) throws -> Data {
            guard !interleavedSamples.isEmpty, channels >= 1, channels <= 2 else {
                throw OggVorbisCodecError.emptyInput
            }
            var vi = vorbis_info()
            vorbis_info_init(&vi)
            defer { vorbis_info_clear(&vi) }

            let initResult = vorbis_encode_init_vbr(&vi, Int(channels), Int(sampleRateHz), quality)
            guard initResult == 0 else {
                throw OggVorbisCodecError.encodeFailed(initResult)
            }

            var vc = vorbis_comment()
            vorbis_comment_init(&vc)
            defer { vorbis_comment_clear(&vc) }
            vorbis_comment_add_tag(&vc, "ENCODER", "Linkpoint-Apple")

            var vd = vorbis_dsp_state()
            var vb = vorbis_block()
            let analysisResult = vorbis_analysis_init(&vd, &vi)
            guard analysisResult == 0 else {
                throw OggVorbisCodecError.encodeFailed(analysisResult)
            }
            defer { vorbis_dsp_clear(&vd) }

            let blockResult = vorbis_block_init(&vd, &vb)
            guard blockResult == 0 else {
                throw OggVorbisCodecError.encodeFailed(blockResult)
            }
            defer { vorbis_block_clear(&vb) }

            var os = ogg_stream_state()
            let serial = Int32(bitPattern: UInt32.random(in: 1 ... UInt32.max))
            guard ogg_stream_init(&os, serial) == 0 else {
                throw OggVorbisCodecError.encodeFailed(-1)
            }
            defer { ogg_stream_clear(&os) }

            var header = ogg_packet()
            var headerComm = ogg_packet()
            var headerCode = ogg_packet()
            vorbis_analysis_headerout(&vd, &vc, &header, &headerComm, &headerCode)
            ogg_stream_packetin(&os, &header)
            ogg_stream_packetin(&os, &headerComm)
            ogg_stream_packetin(&os, &headerCode)

            var output = Data()
            var og = ogg_page()
            while ogg_stream_flush(&os, &og) != 0 {
                if let hdr = og.header, og.header_len > 0 {
                    output.append(hdr, count: Int(og.header_len))
                }
                if let body = og.body, og.body_len > 0 {
                    output.append(body, count: Int(og.body_len))
                }
            }

            let totalFrames = interleavedSamples.count / channels
            let chunkFrames = 1024
            var frameCursor = 0
            var eos = false

            while !eos {
                let remaining = totalFrames - frameCursor
                if remaining > 0 {
                    let count = min(chunkFrames, remaining)
                    if let buffer = vorbis_analysis_buffer(&vd, Int32(count)) {
                        for f in 0 ..< count {
                            let base = (frameCursor + f) * channels
                            for ch in 0 ..< channels {
                                buffer[ch]?[f] = OggVorbisCodec.sanitizeSample(interleavedSamples[base + ch])
                            }
                        }
                        vorbis_analysis_wrote(&vd, Int32(count))
                    }
                    frameCursor += count
                } else {
                    vorbis_analysis_wrote(&vd, 0)
                }

                var op = ogg_packet()
                while vorbis_analysis_blockout(&vd, &vb) == 1 {
                    vorbis_analysis(&vb, nil)
                    vorbis_bitrate_addblock(&vb)
                    while vorbis_bitrate_flushpacket(&vd, &op) != 0 {
                        ogg_stream_packetin(&os, &op)
                        while !eos {
                            let pageResult = ogg_stream_pageout(&os, &og)
                            if pageResult == 0 { break }
                            if let hdr = og.header, og.header_len > 0 {
                                output.append(hdr, count: Int(og.header_len))
                            }
                            if let body = og.body, og.body_len > 0 {
                                output.append(body, count: Int(og.body_len))
                            }
                            if ogg_page_eos(&og) != 0 {
                                eos = true
                            }
                        }
                    }
                }
            }

            return output
        }
    #else
        var isNativeAvailable: Bool { false }

        func decodeOggToMono44100(
            data: Data,
            maxMonoSamples: Int
        ) throws -> DecodedOggPcm {
            _ = data
            _ = maxMonoSamples
            throw OggVorbisCodecError.codecUnavailable
        }

        func encodePcmToOgg(
            interleavedSamples: [Float],
            channels: Int,
            sampleRateHz: Int,
            quality: Float
        ) throws -> Data {
            _ = interleavedSamples
            _ = channels
            _ = sampleRateHz
            _ = quality
            throw OggVorbisCodecError.codecUnavailable
        }
    #endif
}

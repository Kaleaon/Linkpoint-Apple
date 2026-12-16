// Linkpoint for iOS — Swift bridge over the bundled C11 Ogg Vorbis I decoder
// (`CLinkpointVorbis` under SwiftPM; `Linkpoint-Bridging-Header.h` in Xcode).
//
// Decodes Ogg Vorbis payloads into 44.1 kHz mono Float PCM capped at 35 seconds
// (`BinauralHrtfMixerPolicy.maxDecodedMonoSamples`). Pure Swift + C so
// `LinkpointCore` compiles and unit-tests on Linux and macOS.

#if canImport(CLinkpointVorbis)
    import CLinkpointVorbis
#endif
import Foundation

/// Immutable decoded 44.1 kHz mono Float PCM clip cached in memory and
/// referenced by the real-time sound mixer.
final class DecodedSoundClip: @unchecked Sendable {
    let soundId: UUID
    let samples: [Float]
    let sampleRateHz: Int
    let sourceSampleRateHz: Int
    let sourceChannels: Int
    let wasTruncated: Bool

    /// Approximate memory footprint in bytes for `BinauralHrtfMixerPolicy.cacheEvictions`.
    var byteCount: Int {
        samples.count * MemoryLayout<Float>.stride
    }

    var durationSeconds: Float {
        guard sampleRateHz > 0 else { return 0 }
        return Float(samples.count) / Float(sampleRateHz)
    }

    init(
        soundId: UUID,
        samples: [Float],
        sampleRateHz: Int = BinauralHrtfMixerPolicy.sampleRateHz,
        sourceSampleRateHz: Int = BinauralHrtfMixerPolicy.sampleRateHz,
        sourceChannels: Int = 1,
        wasTruncated: Bool = false
    ) {
        self.soundId = soundId
        self.samples = samples
        self.sampleRateHz = sampleRateHz > 0 ? sampleRateHz : BinauralHrtfMixerPolicy.sampleRateHz
        self.sourceSampleRateHz = sourceSampleRateHz > 0 ? sourceSampleRateHz : self.sampleRateHz
        self.sourceChannels = max(1, sourceChannels)
        self.wasTruncated = wasTruncated
    }
}

/// Errors produced while decoding an Ogg Vorbis sound asset.
enum OggVorbisDecodeError: Error, Equatable {
    case emptyData
    case notOggContainer
    case notVorbisStream
    case invalidHeader
    case unsupportedStream
    case corruptStream
    case outOfMemory
    case emptyOutput
}

/// Stateless Ogg Vorbis decoder backed by the bundled C11 `LinkpointVorbisDecoder`.
enum OggVorbisDecoder {
    /// True because the C11 Ogg Vorbis decoder is compiled directly into the app
    /// and `LinkpointCore` (satisfies `BinauralHrtfMixerPolicy.mode(decoderAvailable:)`).
    static let isAvailable = true

    /// Fast header check: returns true if `data` starts with an OggS page carrying
    /// a Vorbis identification header (`\x01vorbis`).
    static func isOggVorbisHeader(_ data: Data) -> Bool {
        guard data.count >= 35 else { return false }
        return data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else {
                return false
            }
            return lp_vorbis_probe(base, raw.count) != 0
        }
    }

    /// Decodes an Ogg Vorbis byte buffer into 44.1 kHz mono Float PCM,
    /// capped at `BinauralHrtfMixerPolicy.maxDecodedMonoSamples` (35 seconds).
    static func decode(
        soundId: UUID,
        data: Data,
        targetSampleRateHz: Int = BinauralHrtfMixerPolicy.sampleRateHz,
        maxOutputSamples: Int = BinauralHrtfMixerPolicy.maxDecodedMonoSamples
    ) -> Result<DecodedSoundClip, OggVorbisDecodeError> {
        guard !data.isEmpty else {
            return .failure(.emptyData)
        }
        let clampedRate = targetSampleRateHz > 0 ? targetSampleRateHz : BinauralHrtfMixerPolicy.sampleRateHz
        let clampedMax = min(
            BinauralHrtfMixerPolicy.maxDecodedMonoSamples,
            max(1, maxOutputSamples)
        )

        let cResult: lp_vorbis_decode_result_t = data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else {
                var empty = lp_vorbis_decode_result_t()
                empty.status = LP_VORBIS_ERR_INVALID_ARG
                return empty
            }
            return lp_vorbis_decode_mono(
                base,
                raw.count,
                Int32(clampedRate),
                clampedMax
            )
        }

        defer {
            if let ptr = cResult.samples {
                lp_vorbis_free(ptr)
            }
        }

        guard cResult.status == LP_VORBIS_OK else {
            return .failure(mapStatus(cResult.status))
        }
        guard let ptr = cResult.samples, cResult.sample_count > 0 else {
            return .failure(.emptyOutput)
        }

        let plan = BinauralHrtfMixerPolicy.decodePlan(
            durationSeconds: Float(cResult.sample_count) / Float(clampedRate),
            sourceSampleRateHz: Int(cResult.source_sample_rate_hz)
        )
        let finalCount = min(cResult.sample_count, max(1, min(clampedMax, plan.monoSamples)))
        let buffer = UnsafeBufferPointer(start: ptr, count: finalCount)
        let samples = Array(buffer)

        let clip = DecodedSoundClip(
            soundId: soundId,
            samples: samples,
            sampleRateHz: clampedRate,
            sourceSampleRateHz: Int(cResult.source_sample_rate_hz),
            sourceChannels: Int(cResult.source_channels),
            wasTruncated: cResult.was_truncated != 0 || plan.truncated || cResult.sample_count > finalCount
        )
        return .success(clip)
    }

    private static func mapStatus(_ status: lp_vorbis_status_t) -> OggVorbisDecodeError {
        switch status {
        case LP_VORBIS_ERR_NOT_OGG:
            return .notOggContainer
        case LP_VORBIS_ERR_NOT_VORBIS:
            return .notVorbisStream
        case LP_VORBIS_ERR_BAD_HEADER:
            return .invalidHeader
        case LP_VORBIS_ERR_UNSUPPORTED:
            return .unsupportedStream
        case LP_VORBIS_ERR_OUT_OF_MEMORY:
            return .outOfMemory
        case LP_VORBIS_ERR_EMPTY:
            return .emptyOutput
        default:
            return .corruptStream
        }
    }
}

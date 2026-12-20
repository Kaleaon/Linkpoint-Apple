import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InWorldAudioAndCodecTests: XCTestCase {
    // MARK: - Helpers

    /// Builds a valid uncompressed 16-bit PCM RIFF/WAVE payload.
    private func makeWav16BitPcm(
        sampleRate: UInt32 = 44_100,
        channels: UInt16 = 1,
        frameCount: Int = 441,
        audioFormat: UInt16 = 1,
        bitsPerSample: UInt16 = 16
    ) -> Data {
        let bytesPerSample = Int(bitsPerSample) / 8
        let blockAlign = UInt16(Int(channels) * bytesPerSample)
        let byteRate = sampleRate * UInt32(blockAlign)
        let dataSize = UInt32(frameCount * Int(blockAlign))
        let riffSize = UInt32(36) + dataSize

        var data = Data()
        data.append(Data("RIFF".utf8))
        appendLE32(&data, riffSize)
        data.append(Data("WAVE".utf8))

        data.append(Data("fmt ".utf8))
        appendLE32(&data, 16)
        appendLE16(&data, audioFormat)
        appendLE16(&data, channels)
        appendLE32(&data, sampleRate)
        appendLE32(&data, byteRate)
        appendLE16(&data, blockAlign)
        appendLE16(&data, bitsPerSample)

        data.append(Data("data".utf8))
        appendLE32(&data, dataSize)

        for frame in 0 ..< frameCount {
            let sampleValue = Int16(sin(Double(frame) * 0.1) * 16_000.0)
            for _ in 0 ..< Int(channels) {
                if bitsPerSample == 16 {
                    let u = UInt16(bitPattern: sampleValue)
                    appendLE16(&data, u)
                } else {
                    data.append(0x80)
                }
            }
        }
        return data
    }

    private func appendLE16(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private func appendLE32(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    private final class MockOggVorbisBackend: OggVorbisCodecBackend, @unchecked Sendable {
        let isNativeAvailable = true
        var decodedSamples: [Float]
        var decodedSampleRate: Int
        var encodedOggOutput: Data
        var encodeCallCount = 0
        var decodeCallCount = 0

        init(
            decodedSamples: [Float] = [0.25, -0.25, 0.5, -0.5],
            decodedSampleRate: Int = 44_100,
            encodedOggOutput: Data = Data("OggS\u{00}\u{02}mock-vorbis".utf8)
        ) {
            self.decodedSamples = decodedSamples
            self.decodedSampleRate = decodedSampleRate
            self.encodedOggOutput = encodedOggOutput
        }

        func decodeOggToMono44100(data: Data, maxMonoSamples: Int) throws -> DecodedOggPcm {
            decodeCallCount += 1
            let truncated = decodedSamples.count > maxMonoSamples
            let capped = Array(decodedSamples.prefix(maxMonoSamples))
            return DecodedOggPcm(
                sampleRateHz: decodedSampleRate,
                samples: capped,
                truncated: truncated
            )
        }

        func encodePcmToOgg(
            interleavedSamples: [Float],
            channels: Int,
            sampleRateHz: Int,
            quality: Float
        ) throws -> Data {
            encodeCallCount += 1
            return encodedOggOutput
        }
    }

    // MARK: - SoundAudioSettings & Store

    func testSoundAudioSettingsDefaultsClampingAndEffectiveGains() {
        let defaults = SoundAudioSettings.default
        XCTAssertEqual(defaults.sfxVolume, 1.0, accuracy: 0.0001)
        XCTAssertEqual(defaults.ambientVolume, 0.7, accuracy: 0.0001)
        XCTAssertEqual(defaults.gestureVolume, 1.0, accuracy: 0.0001)
        XCTAssertEqual(defaults.headTrackedSpatialAudio, HeadTrackedSpatialAudioPolicy.preferenceDefault)

        let raw = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.5,
            voiceVolume: 1.0,
            parcelStreamVolume: 0.7,
            earsAtCamera: true,
            sfxVolume: 1.8,
            gestureVolume: .nan,
            headTrackedSpatialAudio: false,
            ambientVolume: -0.4
        )
        let clamped = raw.clamped()
        XCTAssertEqual(clamped.sfxVolume, 1.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.ambientVolume, 0.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.gestureVolume, 1.0, accuracy: 0.0001)
        XCTAssertFalse(clamped.headTrackedSpatialAudio)
        XCTAssertEqual(clamped.effectiveSfxGain, 0.5, accuracy: 0.0001)
        XCTAssertEqual(clamped.effectiveAmbientGain, 0.0, accuracy: 0.0001)

        var muted = defaults
        muted.mainMuted = true
        XCTAssertEqual(muted.effectiveSfxGain, 0.0)
        XCTAssertEqual(muted.effectiveAmbientGain, 0.0)
        XCTAssertEqual(muted.effectiveGestureGain, 0.0)
    }

    func testSoundAudioSettingsStoreRoundTrip() {
        let suiteName = "com.linkpoint.tests.audio.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }

        let saved = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.8,
            voiceVolume: 1.0,
            parcelStreamVolume: 0.7,
            earsAtCamera: true,
            sfxVolume: 0.65,
            gestureVolume: 0.9,
            headTrackedSpatialAudio: false,
            ambientVolume: 0.35
        )
        SoundAudioSettingsStore.save(saved, defaults: ud)
        let loaded = SoundAudioSettingsStore.load(defaults: ud)
        XCTAssertEqual(loaded.sfxVolume, 0.65, accuracy: 0.0001)
        XCTAssertEqual(loaded.ambientVolume, 0.35, accuracy: 0.0001)
        XCTAssertEqual(loaded.gestureVolume, 0.9, accuracy: 0.0001)
        XCTAssertFalse(loaded.headTrackedSpatialAudio)
    }

    // MARK: - VoiceStore Spatial Status & Announcements

    @MainActor
    func testVoiceStoreSpatialControlsAndStatusAnnouncements() {
        let store = VoiceStore()
        var appliedCount = 0
        store.onApplySoundAudioSettings = { _ in appliedCount += 1 }

        store.setSfxVolume(0.4)
        store.setAmbientVolume(0.25)
        store.setGestureVolume(0.75)
        store.setHeadTrackedSpatialAudio(false)

        XCTAssertEqual(store.soundAudioSettings.sfxVolume, 0.4, accuracy: 0.0001)
        XCTAssertEqual(store.soundAudioSettings.ambientVolume, 0.25, accuracy: 0.0001)
        XCTAssertEqual(store.soundAudioSettings.gestureVolume, 0.75, accuracy: 0.0001)
        XCTAssertFalse(store.soundAudioSettings.headTrackedSpatialAudio)
        XCTAssertEqual(appliedCount, 4)

        let baseline = store.spatialAudioStatus
        // Production Status is a derived six-gate snapshot: active
        // only when every gate holds (no stored fallback path).
        let activeSpatial = HeadTrackedSpatialAudioPolicy.Status(
            osSupportsHeadTracking: true,
            headTrackerAvailable: true,
            motionAuthorized: true,
            routeIsHeadphones: true,
            userPreferenceEnabled: true,
            spatializerAvailable: true,
            systemSpatialEnabled: true
        )
        store.applySpatialAudioStatus(activeSpatial)
        XCTAssertEqual(store.spatialAudioRouteChip.label, "5.1 SPATIALIZER")
        XCTAssertEqual(
            store.latestSpatialAudioAnnouncement,
            HeadTrackedSpatialAudioPolicy.announcement(for: activeSpatial, previous: baseline)
        )

        // Non-headphone route: preference/system gates hold, but the
        // head-tracker, headphone-route, and spatializer gates do
        // not, so the derived status falls back to stereo.
        let fallbackStatus = HeadTrackedSpatialAudioPolicy.Status(
            osSupportsHeadTracking: true,
            headTrackerAvailable: false,
            motionAuthorized: true,
            routeIsHeadphones: false,
            userPreferenceEnabled: true,
            spatializerAvailable: false,
            systemSpatialEnabled: true
        )
        store.applySpatialAudioStatus(fallbackStatus)
        XCTAssertEqual(store.spatialAudioRouteChip.label, "STEREO FALLBACK")
        XCTAssertEqual(
            store.latestSpatialAudioAnnouncement,
            HeadTrackedSpatialAudioPolicy.announcement(for: fallbackStatus, previous: activeSpatial)
        )
    }

    // MARK: - OggVorbisCodec & WAV Upload Pipeline

    func testValidWavParsingValidationAndUploadAcceptance() throws {
        let wav = makeWav16BitPcm(sampleRate: 22_050, channels: 2, frameCount: 2_205)
        XCTAssertNil(OggVorbisCodec.validateWavForUpload(wav))

        let parsed = try OggVorbisCodec.parseWavPcm(wav)
        XCTAssertEqual(parsed.channels, 2)
        XCTAssertEqual(parsed.sampleRateHz, 22_050)
        XCTAssertEqual(parsed.frameCount, 2_205)
        XCTAssertEqual(parsed.durationSeconds, 0.1, accuracy: 0.001)

        let inspection = AssetInspection.sound(
            AssetUploadLogic.inspectSound(bytes: wav, fileName: "chime.wav")
        )
        XCTAssertNil(AssetUploadLogic.unsupportedRawEncodingMessage(
            kind: .sound,
            fileName: "chime.wav",
            bytes: wav,
            inspection: inspection
        ))
        XCTAssertTrue(AssetUploadLogic.isReadyForGridUpload(
            kind: .sound,
            meshStage: .noFile,
            inspection: inspection,
            rawBytes: wav,
            parseError: nil,
            fileName: "chime.wav"
        ))

        // Verify WAV -> OGG transcode path via mock backend.
        let mock = MockOggVorbisBackend()
        let previousBackend = OggVorbisCodec.installBackendForTesting(mock)
        defer { _ = OggVorbisCodec.installBackendForTesting(previousBackend) }

        let transcoded = try AssetUploadLogic.prepareSoundPayload(bytes: wav)
        XCTAssertEqual(mock.encodeCallCount, 1)
        XCTAssertEqual(transcoded, mock.encodedOggOutput)

        // Pre-encoded OGG passes through without re-encoding.
        let oggBytes = Data("OggS\u{00}\u{02}already-encoded".utf8)
        let passthrough = try AssetUploadLogic.prepareSoundPayload(bytes: oggBytes)
        XCTAssertEqual(mock.encodeCallCount, 1)
        XCTAssertEqual(passthrough, oggBytes)
    }

    func testInvalidWavVariantsAreRejected() {
        // Non-PCM IEEE float (format code 3).
        let floatWav = makeWav16BitPcm(audioFormat: 3)
        XCTAssertNotNil(OggVorbisCodec.validateWavForUpload(floatWav))

        // 8-bit PCM.
        let eightBitWav = makeWav16BitPcm(bitsPerSample: 8)
        XCTAssertNotNil(OggVorbisCodec.validateWavForUpload(eightBitWav))

        // Over 30.05 s duration (31 s at 1000 Hz = 31,000 frames).
        let tooLongWav = makeWav16BitPcm(sampleRate: 1_000, channels: 1, frameCount: 31_000)
        XCTAssertNotNil(OggVorbisCodec.validateWavForUpload(tooLongWav))
    }

    func testSanitizeSamplesAndDecode35SecondCap() throws {
        let dirty: [Float] = [0.5, .nan, .infinity, -.infinity, 2.5, -3.0]
        let clean = OggVorbisCodec.sanitizeSamples(dirty, cap: 100)
        XCTAssertEqual(clean, [0.5, 0.0, 0.0, 0.0, 1.0, -1.0])

        // 40 seconds of audio at 44.1 kHz must be truncated to 35 seconds.
        let fortySeconds = [Float](repeating: 0.25, count: 44_100 * 40)
        let mock = MockOggVorbisBackend(decodedSamples: fortySeconds, decodedSampleRate: 44_100)
        let previousBackend = OggVorbisCodec.installBackendForTesting(mock)
        defer { _ = OggVorbisCodec.installBackendForTesting(previousBackend) }

        let decoded = try OggVorbisCodec.decodeToMono44100(Data("OggS".utf8))
        XCTAssertEqual(decoded.sampleRateHz, 44_100)
        XCTAssertEqual(decoded.samples.count, BinauralHrtfMixerPolicy.maxDecodedMonoSamples)
    }

    func testResampleExtremeRateRatiosSaturateInsteadOfTrapping() {
        // Session 1456: Int(Double) trapped before the cap on
        // extreme ratios; counts now saturate at the cap.
        let mono = OggVorbisCodec.resampleMono(
            [0.25, -0.25], fromRate: 1, toRate: Int.max, maxOutputSamples: 8
        )
        XCTAssertEqual(mono.count, 8)
        XCTAssertEqual(mono.first, 0.25)
        let interleaved = OggVorbisCodec.resampleInterleaved(
            [0.5, -0.5, 0.25, -0.25], channels: 2, fromRate: 1,
            toRate: Int.max, maxOutputFrames: 4
        )
        XCTAssertEqual(interleaved.count, 8)
        let down = OggVorbisCodec.resampleMono(
            [0.1, 0.2, 0.3], fromRate: Int.max, toRate: 1, maxOutputSamples: 8
        )
        XCTAssertEqual(down, [0.1])
        XCTAssertTrue(OggVorbisCodec.resampleMono(
            [0.1], fromRate: 8_000, toRate: 44_100, maxOutputSamples: 0
        ).isEmpty)
        let halved = OggVorbisCodec.resampledFrameCount(
            inputFrames: 44_100, fromRate: 44_100, toRate: 22_050, cap: 100_000
        )
        XCTAssertEqual(halved, 22_050)
    }

    // MARK: - DecodedPcmLruCache & Disk .sounds Bucket

    func testDecodedPcmLruCacheEnforcesEntryAndByteBudgets() {
        let cache = DecodedPcmLruCache()

        // Insert 50 clips; 48-entry cap should evict the 2 oldest.
        var ids: [UUID] = []
        for _ in 0 ..< 50 {
            let id = UUID()
            ids.append(id)
            cache.insert(soundId: id, samples: [Float](repeating: 0.1, count: 100))
        }
        XCTAssertEqual(cache.count, BinauralHrtfMixerPolicy.maxPcmCacheEntries)
        XCTAssertNil(cache.get(ids[0]))
        XCTAssertNil(cache.get(ids[1]))
        XCTAssertNotNil(cache.get(ids[49]))

        // Insert clips exceeding 24 MB (each 4 MB = 1,048,576 floats).
        cache.removeAll()
        let fourMbSamples = [Float](repeating: 0.05, count: 1_048_576)
        var bigIds: [UUID] = []
        for _ in 0 ..< 8 {
            let id = UUID()
            bigIds.append(id)
            cache.insert(soundId: id, samples: fourMbSamples)
        }
        XCTAssertLessThanOrEqual(cache.cachedBytes, BinauralHrtfMixerPolicy.maxPcmCacheBytes)
        XCTAssertNil(cache.get(bigIds[0]))
        XCTAssertNil(cache.get(bigIds[1]))
        XCTAssertNotNil(cache.get(bigIds[7]))
    }

    func testSoundsDiskBucketRoundTripAndViewerAssetSoundURL() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-sounds-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = AssetCacheManager(rootDir: tempDir)
        let soundId = UUID()
        let payload = Data("OggS\u{00}\u{02}test-sound-payload".utf8)
        manager.sounds.put(key: soundId.uuidString.lowercased(), data: payload)
        XCTAssertEqual(manager.sounds.get(key: soundId.uuidString.lowercased()), payload)

        let url = ViewerAssetSoundURL.build(
            capabilityUrl: "https://sim.secondlife.com:12043/cap/abc-123",
            soundId: soundId,
            policy: .publicOnly
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://sim.secondlife.com:12043/cap/abc-123?sound_id=\(soundId.uuidString.lowercased())"
        )

        // Private loopback URL must be rejected under .publicOnly.
        let blocked = ViewerAssetSoundURL.build(
            capabilityUrl: "https://127.0.0.1/cap/abc",
            soundId: soundId,
            policy: .publicOnly
        )
        XCTAssertNil(blocked)
    }
}

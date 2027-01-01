import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldSoundEngineTests: XCTestCase {
    /// Minimal valid 562-byte Ogg Vorbis I mono 44.1 kHz fixture (10 audio
    /// packets of N=64 -> 288 finite non-zero decoded mono samples).
    private static let validMonoOggBase64 =
        "T2dnUwACAAAAAAAAAAARIjNEAAAAAAAAAAABHgF2b3JiaXMAAAAAAUSsAAAAAAAAAAAAAAAAAACG"
            + "AU9nZ1MAAAAAAAAAAAAAESIzRAEAAAAAAAAAARADdm9yYmlzAAAAAAAAAAABT2dnUwAAAAAAAAAA"
            + "AAARIjNEAgAAAAAAAAABSAV2b3JiaXMBQkNWAQACAAAAAEJDVgEAAgAAACAAANDfAADwXyAAAAAI"
            + "AAAYEAAAAAAAAgAwAAAQAAQEAAAAAAAAAAAAAAAACE9nZ1MAAAAAAAAAAAAAESIzRAMAAAAAAAAA"
            + "AQj+/1vvvffeA09nZ1MAAAAAAAAAAAAAESIzRAQAAAAAAAAAAQj+/1vvvffeA09nZ1MAAAAAAAAA"
            + "AAAAESIzRAUAAAAAAAAAAQj+/1vvvffeA09nZ1MAAAAAAAAAAAAAESIzRAYAAAAAAAAAAQj+/1vv"
            + "vffeA09nZ1MAAAAAAAAAAAAAESIzRAcAAAAAAAAAAQj+/1vvvffeA09nZ1MAAAAAAAAAAAAAESIz"
            + "RAgAAAAAAAAAAQj+/1vvvffeA09nZ1MAAAAAAAAAAAAAESIzRAkAAAAAAAAAAQj+/1vvvffeA09n"
            + "Z1MAAAAAAAAAAAAAESIzRAoAAAAAAAAAAQj+/1vvvffeA09nZ1MAAAAAAAAAAAAAESIzRAsAAAAA"
            + "AAAAAQj+/1vvvffeA09nZ1MABAAAAAAAAAAAESIzRAwAAAAAAAAAAQj+/1vvvffeAw=="

    private static var validMonoOggData: Data {
        Data(base64Encoded: validMonoOggBase64)!
    }

    private static func makeClip(
        soundId: UUID = UUID(),
        sampleCount: Int = 512,
        amplitude: Float = 0.5
    ) -> DecodedSoundClip {
        var samples = [Float](repeating: 0, count: sampleCount)
        for i in 0 ..< sampleCount {
            samples[i] = amplitude * sinf(Float(i) * 0.1)
        }
        return DecodedSoundClip(
            soundId: soundId,
            samples: samples,
            sampleRateHz: BinauralHrtfMixerPolicy.sampleRateHz,
            sourceSampleRateHz: 44_100,
            sourceChannels: 1,
            wasTruncated: false
        )
    }

    private static var activeSpatialStatus: HeadTrackedSpatialAudioPolicy.Status {
        HeadTrackedSpatialAudioPolicy.Status(
            osSupportsHeadTracking: true,
            headTrackerAvailable: true,
            motionAuthorized: true,
            routeIsHeadphones: true,
            userPreferenceEnabled: true,
            spatializerAvailable: true,
            systemSpatialEnabled: true
        )
    }

    // MARK: - 1. SoundAudioSettings & Persistence

    func testExtendedSoundAudioSettingsDefaultsClampingAndPersistence() {
        let suiteName = "linkpoint.worldsound.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let defaultsValue = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertEqual(defaultsValue.sfxVolume, 1.0, accuracy: 1e-6)
        XCTAssertEqual(defaultsValue.ambientVolume, 0.7, accuracy: 1e-6)
        XCTAssertEqual(defaultsValue.uiVolume, 0.7, accuracy: 1e-6)
        XCTAssertTrue(defaultsValue.headTrackedSpatialAudioEnabled)

        let custom = SoundAudioSettings(
            mainMuted: false,
            mainVolume: 0.8,
            voiceVolume: 0.9,
            parcelStreamVolume: 0.5,
            earsAtCamera: false,
            sfxVolume: 1.5,
            headTrackedSpatialAudio: false,
            ambientVolume: -0.25,
            uiVolume: 0.6
        )
        SoundAudioSettingsStore.save(custom, defaults: defaults)
        XCTAssertEqual(
            defaults.object(forKey: HeadTrackedSpatialAudioPolicy.preferenceKey) as? Bool,
            false
        )

        let reloaded = SoundAudioSettingsStore.load(defaults: defaults)
        XCTAssertEqual(reloaded.sfxVolume, 1.0, accuracy: 1e-6)
        XCTAssertEqual(reloaded.ambientVolume, 0.0, accuracy: 1e-6)
        XCTAssertEqual(reloaded.uiVolume, 0.6, accuracy: 1e-6)
        XCTAssertFalse(reloaded.headTrackedSpatialAudioEnabled)
        XCTAssertEqual(reloaded.effectiveSfxGain, 0.8, accuracy: 1e-5)
        XCTAssertEqual(reloaded.effectiveAmbientGain, 0.0, accuracy: 1e-5)
        XCTAssertEqual(reloaded.effectiveUiGain, 0.6, accuracy: 1e-5)

        var muted = reloaded
        muted.mainMuted = true
        XCTAssertEqual(muted.effectiveSfxGain, 0.0, accuracy: 1e-6)
        XCTAssertEqual(muted.effectiveAmbientGain, 0.0, accuracy: 1e-6)
        XCTAssertEqual(muted.effectiveUiGain, 0.6, accuracy: 1e-6)
        muted.uiSoundsOn = false
        XCTAssertEqual(muted.effectiveUiGain, 0.0, accuracy: 1e-6)
    }

    // MARK: - 2. VoiceStore Spatial Audio Status, Chip & Announcements

    @MainActor
    func testVoiceStoreSpatialAudioStatusAndVolumes() {
        let saved = SoundAudioSettingsStore.load()
        defer { SoundAudioSettingsStore.save(saved) }

        let store = VoiceStore()
        var appliedSettings: SoundAudioSettings?
        store.onApplySoundAudioSettings = { appliedSettings = $0 }

        store.setSfxVolume(0.7)
        store.setAmbientVolume(0.4)
        store.setUiVolume(0.55)
        store.setHeadTrackedSpatialAudioEnabled(false)

        XCTAssertEqual(appliedSettings?.sfxVolume ?? -1, 0.7, accuracy: 1e-5)
        XCTAssertEqual(appliedSettings?.ambientVolume ?? -1, 0.4, accuracy: 1e-5)
        XCTAssertEqual(appliedSettings?.uiVolume ?? -1, 0.55, accuracy: 1e-5)
        XCTAssertEqual(appliedSettings?.headTrackedSpatialAudioEnabled, false)

        store.applySpatialAudioStatus(Self.activeSpatialStatus)
        XCTAssertEqual(
            store.spatialAudioRouteChip,
            HeadTrackedSpatialAudioPolicy.routeChip(for: Self.activeSpatialStatus)
        )
        XCTAssertEqual(store.spatialAudioRouteChip.label, "5.1 SPATIALIZER")
        XCTAssertEqual(
            store.spatialAudioSummary,
            HeadTrackedSpatialAudioPolicy.summary(for: Self.activeSpatialStatus)
        )
        XCTAssertNotNil(store.spatialAudioAnnouncement)

        var fallbackStatus = Self.activeSpatialStatus
        fallbackStatus.routeIsHeadphones = false
        store.applySpatialAudioStatus(fallbackStatus)
        XCTAssertEqual(store.spatialAudioRouteChip.label, "STEREO FALLBACK")
        XCTAssertEqual(
            store.spatialAudioAnnouncement,
            HeadTrackedSpatialAudioPolicy.announcement(
                for: fallbackStatus,
                previous: Self.activeSpatialStatus
            )
        )
    }

    // MARK: - 3. Bundled C Ogg Vorbis Decoder

    func testOggVorbisDecoderDecodesValidMonoFixtureAndCapsLength() {
        let soundId = UUID()
        let data = Self.validMonoOggData
        XCTAssertTrue(OggVorbisDecoder.isOggVorbisHeader(data))

        switch OggVorbisDecoder.decode(soundId: soundId, data: data) {
        case .success(let clip):
            XCTAssertEqual(clip.soundId, soundId)
            XCTAssertEqual(clip.sampleRateHz, BinauralHrtfMixerPolicy.sampleRateHz)
            XCTAssertEqual(clip.sourceSampleRateHz, 44_100)
            XCTAssertEqual(clip.sourceChannels, 1)
            XCTAssertEqual(clip.samples.count, 288)
            XCTAssertFalse(clip.wasTruncated)
            let peak = clip.samples.map { abs($0) }.max() ?? 0
            XCTAssertGreaterThan(peak, 0.01)
            XCTAssertTrue(clip.samples.allSatisfy { $0.isFinite && $0 >= -1.0 && $0 <= 1.0 })
        case .failure(let error):
            XCTFail("Expected valid Ogg Vorbis fixture to decode, got \(error)")
        }

        switch OggVorbisDecoder.decode(soundId: soundId, data: data, maxOutputSamples: 100) {
        case .success(let clip):
            XCTAssertEqual(clip.samples.count, 100)
            XCTAssertTrue(clip.wasTruncated)
        case .failure(let error):
            XCTFail("Expected capped decode to succeed, got \(error)")
        }
    }

    func testOggVorbisDecoderRejectsEmptyAndInvalidContainers() {
        let soundId = UUID()
        if case .failure(.emptyData) = OggVorbisDecoder.decode(soundId: soundId, data: Data()) {
            // Expected.
        } else {
            XCTFail("Expected emptyData error")
        }

        let garbage = Data(repeating: 0xAB, count: 64)
        XCTAssertFalse(OggVorbisDecoder.isOggVorbisHeader(garbage))
        if case .failure(.notOggContainer) = OggVorbisDecoder.decode(soundId: soundId, data: garbage) {
            // Expected.
        } else {
            XCTFail("Expected notOggContainer error")
        }
    }

    func testOggVorbisDecoderRejectsOversizedSparseCodebooks() {
        var ogg = Self.makeOggVorbisIdAndCommentPages()
        var pageSeq: UInt32 = 2

        var bw = VorbisBitWriter()
        bw.appendBytes([5, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73]) // "\x05vorbis"
        bw.writeBits(3, count: 8) // 4 codebooks
        for _ in 0 ..< 4 {
            bw.writeBits(0x564342, count: 24) // sync
            bw.writeBits(256, count: 16) // dimensions = 256
            bw.writeBits(65_536, count: 24) // entries = 65536 (64 MiB per codebook if unbounded)
            bw.writeBits(0, count: 1) // ordered = 0
            bw.writeBits(1, count: 1) // sparse = 1
            bw.writeZeroBits(65_536) // all entries unused (active == 0)
            bw.writeBits(1, count: 4) // lookup_type = 1
            bw.writeBits(0, count: 32) // min
            bw.writeBits(0, count: 32) // delta
            bw.writeBits(0, count: 4) // value_bits = 1
            bw.writeBits(0, count: 1) // sequence_p = 0
            bw.writeBits(0, count: 1) // 1 quant bit (lookup1_values(65536, 256) == 1)
        }
        Self.appendOggPacket(bw.finish(), to: &ogg, headerType: 0x00, pageSeq: &pageSeq)

        let result = OggVorbisDecoder.decode(soundId: UUID(), data: ogg)
        if case .failure(.invalidHeader) = result {
            // Expected: rejected with LP_VORBIS_ERR_BAD_HEADER before allocating VQ tables.
        } else {
            XCTFail("Expected .invalidHeader for crafted oversized sparse codebooks, got \(result)")
        }
    }

    func testOggVorbisDecoderRejectsAggregateCodebookBudgetOverflow() {
        var ogg = Self.makeOggVorbisIdAndCommentPages()
        var pageSeq: UInt32 = 2

        var bw = VorbisBitWriter()
        bw.appendBytes([5, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73]) // "\x05vorbis"
        bw.writeBits(8, count: 8) // 9 codebooks (9 MiB > 8 MiB aggregate stream budget)
        for _ in 0 ..< 9 {
            bw.writeBits(0x564342, count: 24)
            bw.writeBits(256, count: 16) // dimensions = 256
            bw.writeBits(1024, count: 24) // entries = 1024 (262,144 floats = 1 MiB per codebook)
            bw.writeBits(0, count: 1) // ordered = 0
            bw.writeBits(1, count: 1) // sparse = 1
            bw.writeBits(1, count: 1) // entry 0 active
            bw.writeBits(0, count: 5) // length = 1
            bw.writeZeroBits(1023) // remaining entries unused
            bw.writeBits(1, count: 4) // lookup_type = 1
            bw.writeBits(0, count: 32) // min
            bw.writeBits(0, count: 32) // delta
            bw.writeBits(0, count: 4) // value_bits = 1
            bw.writeBits(0, count: 1) // sequence_p = 0
            bw.writeBits(0, count: 1) // 1 quant bit
        }
        Self.appendOggPacket(bw.finish(), to: &ogg, headerType: 0x00, pageSeq: &pageSeq)

        let result = OggVorbisDecoder.decode(soundId: UUID(), data: ogg)
        if case .failure(.invalidHeader) = result {
            // Expected: 9th codebook exceeds aggregate VQ budget.
        } else {
            XCTFail("Expected .invalidHeader when aggregate codebook VQ budget is exceeded, got \(result)")
        }
    }

    func testOggVorbisDecoderPreservesBitAlignmentAcrossEmptySparseCodebook() {
        var ogg = Self.makeOggVorbisIdAndCommentPages()
        var pageSeq: UInt32 = 2

        var bw = VorbisBitWriter()
        bw.appendBytes([5, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73]) // "\x05vorbis"
        bw.writeBits(2, count: 8) // 3 codebooks

        // Codebook 0: active == 0, sparse, lookup_type == 1 with 3-bit quant values.
        bw.writeBits(0x564342, count: 24)
        bw.writeBits(2, count: 16)
        bw.writeBits(4, count: 24)
        bw.writeBits(0, count: 1) // ordered = 0
        bw.writeBits(1, count: 1) // sparse = 1
        bw.writeZeroBits(4) // active == 0
        bw.writeBits(1, count: 4) // lookup_type = 1
        bw.writeBits(0, count: 32) // min
        bw.writeBits(0, count: 32) // delta
        bw.writeBits(2, count: 4) // value_bits = 3 (non-byte-aligned)
        bw.writeBits(0, count: 1) // sequence_p = 0
        bw.writeBits(5, count: 3) // quant[0]
        bw.writeBits(5, count: 3) // quant[1]

        // Codebook 1: active == 1, lookup_type == 0 (scalar book for floor + residue classbook).
        bw.writeBits(0x564342, count: 24)
        bw.writeBits(1, count: 16)
        bw.writeBits(2, count: 24)
        bw.writeBits(0, count: 1)
        bw.writeBits(1, count: 1)
        bw.writeBits(1, count: 1) // entry 0 active
        bw.writeBits(0, count: 5) // length = 1
        bw.writeBits(0, count: 1) // entry 1 unused
        bw.writeBits(0, count: 4) // lookup_type = 0

        // Codebook 2: active == 1, lookup_type == 1 (VQ book with min = 0.5).
        bw.writeBits(0x564342, count: 24)
        bw.writeBits(1, count: 16)
        bw.writeBits(2, count: 24)
        bw.writeBits(0, count: 1)
        bw.writeBits(1, count: 1)
        bw.writeBits(1, count: 1) // entry 0 active
        bw.writeBits(0, count: 5) // length = 1
        bw.writeBits(0, count: 1) // entry 1 unused
        bw.writeBits(1, count: 4) // lookup_type = 1
        bw.writeBits((787 << 21) | 1, count: 32) // min = 0.5
        bw.writeBits(0, count: 32) // delta = 0
        bw.writeBits(0, count: 4) // value_bits = 1
        bw.writeBits(0, count: 1) // sequence_p = 0
        bw.writeBits(0, count: 1) // quant[0]
        bw.writeBits(0, count: 1) // quant[1]

        // Minimal time, floor 1, residue 1, mapping, mode, and framing bit.
        bw.writeBits(0, count: 6)
        bw.writeBits(0, count: 16)
        bw.writeBits(0, count: 6) // 1 floor
        bw.writeBits(1, count: 16) // floor type 1
        bw.writeBits(1, count: 5) // partitions = 1
        bw.writeBits(0, count: 4) // class 0
        bw.writeBits(0, count: 3) // dim = 1
        bw.writeBits(0, count: 2) // subclasses = 0
        bw.writeBits(2, count: 8) // subclass_book = codebook 1 (+1)
        bw.writeBits(0, count: 2) // multiplier = 1
        bw.writeBits(5, count: 4) // rangebits = 5
        bw.writeBits(16, count: 5) // x_list[2] = 16
        bw.writeBits(0, count: 6) // 1 residue
        bw.writeBits(1, count: 16) // residue type 1
        bw.writeBits(0, count: 24) // begin = 0
        bw.writeBits(32, count: 24) // end = 32
        bw.writeBits(31, count: 24) // partition_size = 32
        bw.writeBits(0, count: 6) // classifications = 1
        bw.writeBits(1, count: 8) // classbook = codebook 1
        bw.writeBits(1, count: 3) // cascade low = 1
        bw.writeBits(0, count: 1) // cascade high = 0
        bw.writeBits(2, count: 8) // vqbook = codebook 2
        bw.writeBits(0, count: 6) // 1 mapping
        bw.writeBits(0, count: 16)
        bw.writeBits(0, count: 1)
        bw.writeBits(0, count: 1)
        bw.writeBits(0, count: 2)
        bw.writeBits(0, count: 8)
        bw.writeBits(0, count: 8)
        bw.writeBits(0, count: 8)
        bw.writeBits(0, count: 6) // 1 mode
        bw.writeBits(0, count: 1) // blockflag = 0 (N = 64)
        bw.writeBits(0, count: 16)
        bw.writeBits(0, count: 16)
        bw.writeBits(0, count: 8)
        bw.writeBits(1, count: 1) // framing bit
        Self.appendOggPacket(bw.finish(), to: &ogg, headerType: 0x00, pageSeq: &pageSeq)

        for index in 0 ..< 4 {
            var abw = VorbisBitWriter()
            abw.writeBits(0, count: 1) // audio packet
            abw.writeBits(1, count: 1) // floor nonzero
            abw.writeBits(255, count: 8) // y[0]
            abw.writeBits(255, count: 8) // y[1]
            let headerType: UInt8 = index == 3 ? 0x04 : 0x00
            Self.appendOggPacket(abw.finish(), to: &ogg, headerType: headerType, pageSeq: &pageSeq)
        }

        switch OggVorbisDecoder.decode(soundId: UUID(), data: ogg) {
        case .success(let clip):
            XCTAssertEqual(clip.samples.count, 96)
            let peak = clip.samples.map { abs($0) }.max() ?? 0
            XCTAssertGreaterThan(peak, 0.01)
            XCTAssertTrue(clip.samples.allSatisfy { $0.isFinite && $0 >= -1.0 && $0 <= 1.0 })
        case .failure(let error):
            XCTFail("Expected stream with empty sparse codebook to decode cleanly, got \(error)")
        }
    }

    private struct VorbisBitWriter {
        private var bytes: [UInt8] = []
        private var currentByte: UInt8 = 0
        private var bitPos = 0

        mutating func appendBytes(_ raw: [UInt8]) {
            bytes.append(contentsOf: raw)
        }

        mutating func writeBits(_ value: UInt32, count: Int) {
            for bitIndex in 0 ..< count {
                if ((value >> bitIndex) & 1) != 0 {
                    currentByte |= UInt8(1 << bitPos)
                }
                bitPos += 1
                if bitPos == 8 {
                    bytes.append(currentByte)
                    currentByte = 0
                    bitPos = 0
                }
            }
        }

        mutating func writeZeroBits(_ count: Int) {
            var remaining = count
            while remaining > 0 && bitPos != 0 {
                writeBits(0, count: 1)
                remaining -= 1
            }
            let fullBytes = remaining / 8
            if fullBytes > 0 {
                bytes.append(contentsOf: repeatElement(0 as UInt8, count: fullBytes))
                remaining -= fullBytes * 8
            }
            if remaining > 0 {
                writeBits(0, count: remaining)
            }
        }

        mutating func finish() -> Data {
            if bitPos > 0 {
                bytes.append(currentByte)
                currentByte = 0
                bitPos = 0
            }
            return Data(bytes)
        }
    }

    private static func makeOggVorbisIdAndCommentPages() -> Data {
        var ogg = Data()
        var pageSeq: UInt32 = 0

        var id = [UInt8](repeating: 0, count: 30)
        id[0] = 1
        let vorbisTag: [UInt8] = [0x76, 0x6F, 0x72, 0x62, 0x69, 0x73]
        for i in 0 ..< vorbisTag.count {
            id[1 + i] = vorbisTag[i]
        }
        id[11] = 1 // channels = 1
        let sampleRate: UInt32 = 44_100
        id[12] = UInt8(sampleRate & 0xFF)
        id[13] = UInt8((sampleRate >> 8) & 0xFF)
        id[14] = UInt8((sampleRate >> 16) & 0xFF)
        id[15] = UInt8((sampleRate >> 24) & 0xFF)
        id[28] = 0x86 // blocksize_0 = 64, blocksize_1 = 256
        id[29] = 1 // framing
        appendOggPacket(Data(id), to: &ogg, headerType: 0x02, pageSeq: &pageSeq)

        var comment = [UInt8](repeating: 0, count: 16)
        comment[0] = 3
        for i in 0 ..< vorbisTag.count {
            comment[1 + i] = vorbisTag[i]
        }
        comment[15] = 1 // framing
        appendOggPacket(Data(comment), to: &ogg, headerType: 0x00, pageSeq: &pageSeq)

        return ogg
    }

    private static func appendOggPacket(
        _ packet: Data,
        to ogg: inout Data,
        headerType: UInt8,
        pageSeq: inout UInt32
    ) {
        let serial: UInt32 = 0x3433_2211
        var offset = 0
        var isFirstPage = true
        while offset < packet.count || (isFirstPage && packet.isEmpty) {
            var remaining = packet.count - offset
            var segments: [UInt8] = []
            var bodyLen = 0
            while segments.count < 255 {
                if remaining >= 255 {
                    segments.append(255)
                    bodyLen += 255
                    remaining -= 255
                    if remaining == 0 && segments.count < 255 {
                        segments.append(0)
                        break
                    }
                } else {
                    segments.append(UInt8(remaining))
                    bodyLen += remaining
                    remaining = 0
                    break
                }
            }
            ogg.append(contentsOf: [0x4F, 0x67, 0x67, 0x53]) // "OggS"
            ogg.append(0) // version
            ogg.append(isFirstPage ? headerType : (headerType | 0x01))
            ogg.append(contentsOf: repeatElement(0 as UInt8, count: 8)) // granule_position
            appendLE32(serial, to: &ogg)
            appendLE32(pageSeq, to: &ogg)
            pageSeq += 1
            appendLE32(0, to: &ogg) // CRC
            ogg.append(UInt8(segments.count))
            ogg.append(contentsOf: segments)
            ogg.append(packet[offset ..< (offset + bodyLen)])
            offset += bodyLen
            isFirstPage = false
            if remaining == 0 && (segments.last ?? 0) < 255 {
                break
            }
        }
    }

    private static func appendLE32(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    // MARK: - 4. 48-Entry / 24 MB PCM LRU Cache

    func testSoundPcmCacheEnforces48EntryCapAndLruOrder() {
        let cache = SoundPcmCache()
        var ids: [UUID] = []
        for _ in 0 ..< 48 {
            let id = UUID()
            ids.append(id)
            cache.put(Self.makeClip(soundId: id, sampleCount: 64))
        }
        XCTAssertEqual(cache.count, BinauralHrtfMixerPolicy.maxPcmCacheEntries)

        // Touch the oldest entry so ids[1] becomes the least recently used.
        XCTAssertNotNil(cache.get(soundId: ids[0]))

        let extraId = UUID()
        cache.put(Self.makeClip(soundId: extraId, sampleCount: 64))
        XCTAssertEqual(cache.count, BinauralHrtfMixerPolicy.maxPcmCacheEntries)
        XCTAssertNotNil(cache.get(soundId: ids[0]))
        XCTAssertNil(cache.get(soundId: ids[1]))
        XCTAssertNotNil(cache.get(soundId: extraId))
        XCTAssertGreaterThanOrEqual(cache.evictionCount, 1)
    }

    // MARK: - 5. ViewerAsset Sound Pipeline (Cache, Security, Blacklist, No-Asset-Fetch)

    func testViewerAssetSoundURLValidationAndQueryParameter() {
        let soundId = UUID()
        let publicUrl = ViewerAssetSoundURL.build(
            capabilityUrl: "https://asset-cdn.secondlife.com/cap/1234",
            soundId: soundId,
            policy: .publicOnly
        )
        XCTAssertEqual(
            publicUrl?.absoluteString,
            "https://asset-cdn.secondlife.com/cap/1234?sound_id=\(soundId.uuidString.lowercased())"
        )

        // Private IP must be rejected under .publicOnly.
        let blockedPrivate = ViewerAssetSoundURL.build(
            capabilityUrl: "https://127.0.0.1/cap/1234",
            soundId: soundId,
            policy: .publicOnly
        )
        XCTAssertNil(blockedPrivate)
    }

    @MainActor
    func testAssetPipelineHonorsBlacklistNoAssetFetchAndDiskCache() async {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-sounds-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let diskCache = DiskByteCache(directory: tempDir, maxBytes: 4 * 1024 * 1024)

        let blacklistedId = UUID()
        let allowedId = UUID()
        var allowFetch = false
        let fetchCount = LockedCounter()
        let oggBytes = Self.validMonoOggData

        let pipeline = WorldSoundAssetPipeline(
            diskCacheProvider: { diskCache },
            capabilityUrlProvider: { "https://asset-cdn.secondlife.com/cap/sound" },
            policyProvider: { .publicOnly },
            isAssetFetchAllowed: { allowFetch },
            blacklistedSoundIdsProvider: { [blacklistedId] },
            dataLoader: { url in
                fetchCount.increment()
                XCTAssertTrue(url.absoluteString.contains("sound_id="))
                return (oggBytes, 200)
            }
        )

        // 1. Blacklisted sound is rejected immediately.
        let blacklistedResult = await pipeline.loadClip(soundId: blacklistedId)
        if case .failure(.blacklisted) = blacklistedResult {
            // Expected.
        } else {
            XCTFail("Expected .blacklisted error")
        }
        XCTAssertEqual(fetchCount.value, 0)

        // 2. No-Asset-Fetch blocks network fetch when uncached.
        let blockedResult = await pipeline.loadClip(soundId: allowedId)
        if case .failure(.assetFetchDisabled) = blockedResult {
            // Expected.
        } else {
            XCTFail("Expected .assetFetchDisabled error")
        }
        XCTAssertEqual(fetchCount.value, 0)

        // 3. Re-enable fetch: downloads once, caches to .sounds disk + PCM cache.
        allowFetch = true
        let fetchedResult = await pipeline.loadClip(soundId: allowedId)
        guard case .success(let fetchedClip) = fetchedResult else {
            return XCTFail("Expected successful fetch and decode")
        }
        XCTAssertEqual(fetchedClip.samples.count, 288)
        XCTAssertEqual(fetchCount.value, 1)

        // 4. Even with PCM cache cleared and No-Asset-Fetch re-enabled, .sounds disk cache serves it.
        pipeline.pcmCache.clear()
        allowFetch = false
        let diskHitResult = await pipeline.loadClip(soundId: allowedId)
        guard case .success(let diskClip) = diskHitResult else {
            return XCTFail("Expected disk cache hit under No-Asset-Fetch")
        }
        XCTAssertEqual(diskClip.samples.count, 288)
        XCTAssertEqual(fetchCount.value, 1)
    }

    @MainActor
    func testAssetPipelineDefaultSessionUsesEphemeralRedirectDelegateAndResetsOnCancel() async {
        let pipeline = WorldSoundAssetPipeline(
            capabilityUrlProvider: { "https://asset-cdn.secondlife.com/cap/sound" },
            policyProvider: { .publicOnly },
            isAssetFetchAllowed: { false }
        )

        XCTAssertNil(pipeline.soundSessionConfiguration?.urlCache)
        XCTAssertNil(pipeline.soundSessionConfiguration?.httpCookieStorage)
        XCTAssertEqual(pipeline.soundSessionConfiguration?.httpShouldSetCookies, false)
        XCTAssertEqual(
            pipeline.soundSessionConfiguration?.requestCachePolicy,
            .reloadIgnoringLocalCacheData
        )
        let delegate = pipeline.soundSessionDelegate as? EndpointPolicyRedirectDelegate
        XCTAssertEqual(delegate?.policy, .publicOnly)

        // Text-mode / No-Asset-Fetch short-circuits before any network I/O.
        let blocked = await pipeline.loadClip(soundId: UUID())
        if case .failure(.assetFetchDisabled) = blocked {
            // Expected.
        } else {
            XCTFail("Expected .assetFetchDisabled")
        }

        pipeline.updateEndpointSecurityPolicy(.allowLocal)
        XCTAssertEqual((pipeline.soundSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)

        pipeline.cancelInFlight()
        XCTAssertEqual((pipeline.soundSessionDelegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
    }

    // MARK: - 6. Hybrid HRTFHQ (8 Voices + Overflow) & 250 ms Crossfade

    func testHybridHrtfHqRoutesTop8AndOverflowsWithoutDropping() {
        let controller = WorldSoundSceneController()
        controller.applySpatialStatus(Self.activeSpatialStatus, binauralRoute: .headphones)
        controller.updateListenerPose(WorldSoundListenerPose(position: .zero))

        // Spawn 10 voices at increasing distances (loudest 8 go to HRTFHQ, 2 overflow to software stereo).
        for i in 0 ..< 10 {
            let clip = Self.makeClip(sampleCount: 4096, amplitude: 0.8)
            let channel = controller.playSoundTrigger(
                soundId: clip.soundId,
                position: BinauralHrtfMixerPolicy.Vec3(x: Float(i + 1) * 2.0, y: 0, z: 0),
                gain: 1.0,
                radius: 100.0,
                clip: clip
            )
            XCTAssertNotNil(channel)
        }

        XCTAssertEqual(controller.activeVoiceCount, 10)
        XCTAssertEqual(controller.lastHrtfHqDirectives.count, HeadTrackedSpatialAudioPolicy.maxSpatialVoices)
        XCTAssertEqual(controller.lastStereoOverflowChannels.count, 2)
        XCTAssertFalse(HeadTrackedSpatialAudioPolicy.voiceRerouted)
    }

    func testRouteTransition250MsCrossfadePreservesActiveLoopingVoice() {
        let controller = WorldSoundSceneController()
        controller.applySpatialStatus(Self.activeSpatialStatus, binauralRoute: .headphones)

        let objectId = UUID()
        let clip = Self.makeClip(sampleCount: 4096, amplitude: 0.7)
        let channel = controller.handleAttachedSound(
            objectId: objectId,
            soundId: clip.soundId,
            position: BinauralHrtfMixerPolicy.Vec3(x: 3, y: 0, z: 0),
            gain: 0.9,
            flags: [.loop],
            radius: 50,
            clip: clip
        )
        XCTAssertNotNil(channel)
        XCTAssertEqual(controller.activeVoiceCount, 1)

        // Detach headphones -> triggers 250 ms constant-power crossfade to stereo fallback.
        var fallback = Self.activeSpatialStatus
        fallback.routeIsHeadphones = false
        controller.applySpatialStatus(fallback, binauralRoute: .builtInSpeaker)

        XCTAssertNotNil(controller.activeCrossfade)
        XCTAssertEqual(controller.activeCrossfade?.transition.crossfadeMilliseconds, 250)
        XCTAssertEqual(controller.activeVoiceCount, 1)

        // Midpoint (125 ms): both subgraphs have non-zero constant-power gain (g_old^2 + g_new^2 ≈ 1).
        controller.advanceCrossfade(deltaMs: 125)
        let midHrtf = controller.hrtfSubgraphGain
        let midSoft = controller.softwareSubgraphGain
        XCTAssertEqual(midHrtf * midHrtf + midSoft * midSoft, 1.0, accuracy: 1e-3)
        XCTAssertEqual(controller.activeVoiceCount, 1)

        // Completion (250 ms): crossfade finishes, software subgraph is at full gain, loop still active.
        controller.advanceCrossfade(deltaMs: 125)
        XCTAssertNil(controller.activeCrossfade)
        XCTAssertEqual(controller.hrtfSubgraphGain, 0.0, accuracy: 1e-5)
        XCTAssertEqual(controller.softwareSubgraphGain, 1.0, accuracy: 1e-5)
        XCTAssertEqual(controller.activeVoiceCount, 1)

        // AttachedSoundGainChange and stop flag work cleanly.
        controller.handleAttachedSoundGainChange(objectId: objectId, gain: 0.4)
        XCTAssertEqual(controller.activeVoiceCount, 1)
        controller.handleAttachedSound(
            objectId: objectId,
            soundId: clip.soundId,
            position: .zero,
            gain: 0,
            flags: [.stop],
            radius: 0,
            clip: nil
        )
        XCTAssertEqual(controller.activeVoiceCount, 0)
    }

    // MARK: - 7. Real-Time Software Renderer: Suspension & Non-Finite Sanitization

    func testSoftwareRendererSuspendsOnBackgroundAndSanitizesNonFiniteSamples() {
        let controller = WorldSoundSceneController()
        var speakerStatus = Self.activeSpatialStatus
        speakerStatus.routeIsHeadphones = false
        controller.applySpatialStatus(speakerStatus, binauralRoute: .builtInSpeaker)

        // Build a clip containing NaN and Infinity to confirm audio-thread sanitization.
        var dirtySamples = [Float](repeating: 0.5, count: 512)
        dirtySamples[10] = .nan
        dirtySamples[20] = .infinity
        dirtySamples[30] = -.infinity
        let dirtyClip = DecodedSoundClip(
            soundId: UUID(),
            samples: dirtySamples,
            sampleRateHz: BinauralHrtfMixerPolicy.sampleRateHz,
            sourceSampleRateHz: 44_100,
            sourceChannels: 1,
            wasTruncated: false
        )

        _ = controller.playSoundTrigger(
            soundId: dirtyClip.soundId,
            position: BinauralHrtfMixerPolicy.Vec3(x: 1, y: 0, z: 0),
            gain: 1.0,
            radius: 50,
            clip: dirtyClip
        )

        var left = [Float](repeating: 0, count: 256)
        var right = [Float](repeating: 0, count: 256)
        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                controller.renderState.render(
                    leftOut: lBuf.baseAddress!,
                    rightOut: rBuf.baseAddress!,
                    frameCount: 256
                )
            }
        }
        XCTAssertTrue(left.allSatisfy { $0.isFinite })
        XCTAssertTrue(right.allSatisfy { $0.isFinite })
        XCTAssertGreaterThan(left.map { abs($0) }.max() ?? 0, 0.01)

        // Background suspension immediately zeros rendered audio output.
        controller.setLifecycle(foreground: false, interrupted: false)
        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                controller.renderState.render(
                    leftOut: lBuf.baseAddress!,
                    rightOut: rBuf.baseAddress!,
                    frameCount: 256
                )
            }
        }
        XCTAssertEqual(left.map { abs($0) }.max() ?? 1, 0, accuracy: 1e-6)
        XCTAssertEqual(right.map { abs($0) }.max() ?? 1, 0, accuracy: 1e-6)
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var value: Int {
        lock.withLock { storage }
    }

    func increment() {
        lock.withLock { storage += 1 }
    }
}

/// Session 1871 (Android 4bf5604c): sentinel texture
/// ids fail closed in the sound pipeline. Mirror
/// cycle 1029 (Android 56a3bedc): default-avatar
/// added to the sound sentinel list, mirroring
/// CapabilityAssetCacheTest; iOS inherits the
/// refusal via isSentinelMaterialId (s1904).
final class Session1871SentinelTests: XCTestCase {
    private var sentinels: [UUID] {
        [
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgInvisible,
            AvatarTextureSlots.imgTransparent,
            AvatarTextureSlots.imgDefaultAvatar,
            AvatarTextureSlots.bomHead,
            AvatarTextureSlots.bomAux3,
        ]
    }

    @MainActor
    func test1871SoundPipelineRefusesSentinelIds() async {
        let fetchCount = LockedCounter()
        let pipeline = WorldSoundAssetPipeline(
            capabilityUrlProvider: {
                "https://asset-cdn.secondlife.com/cap/sound"
            },
            dataLoader: { _ in
                fetchCount.increment()
                return (Data(), 200)
            }
        )
        for id in sentinels {
            let result = await pipeline.loadClip(soundId: id)
            if case .failure(.sentinelSoundId) = result {
                // Expected.
            } else {
                XCTFail("sentinel \(id) must fail closed")
            }
            XCTAssertNil(pipeline.peekDecoded(soundId: id))
            pipeline.preload(soundId: id)
        }
        XCTAssertEqual(fetchCount.value, 0)
        XCTAssertEqual(pipeline.pcmCache.count, 0)
    }

    func test1871PcmCacheNeverServesOrStoresSentinels() {
        let cache = SoundPcmCache()
        for id in sentinels {
            cache.put(DecodedSoundClip(
                soundId: id,
                samples: [0.25],
                sampleRateHz: 44_100,
                sourceSampleRateHz: 44_100,
                sourceChannels: 1,
                wasTruncated: false
            ))
            XCTAssertNil(cache.get(soundId: id))
        }
        XCTAssertEqual(cache.count, 0)
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-0000000004bf")!
        cache.put(DecodedSoundClip(
            soundId: ordinary,
            samples: [0.25],
            sampleRateHz: 44_100,
            sourceSampleRateHz: 44_100,
            sourceChannels: 1,
            wasTruncated: false
        ))
        XCTAssertNotNil(cache.get(soundId: ordinary))
    }
}

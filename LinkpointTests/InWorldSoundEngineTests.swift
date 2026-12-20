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

final class InWorldSoundEngineTests: XCTestCase {
    private typealias P = HeadTrackedSpatialAudioPolicy
    private typealias V = P.Vec3

    private func activeSpatialStatus() -> P.Status {
        P.Status(
            osSupportsHeadTracking: true,
            headTrackerAvailable: true,
            motionAuthorized: true,
            routeIsHeadphones: true,
            userPreferenceEnabled: true,
            spatializerAvailable: true,
            systemSpatialEnabled: true
        )
    }

    func testNormalizeExtremeSourceRatesSaturateInsteadOfTrapping() {
        // Session 1457: Int(Double) trapped before the 35 s
        // cap on an extreme source rate; counts saturate.
        let tinyRate = InWorldSoundDecoder.normalizeToTargetMono(
            interleaved: [0.25, -0.25], sourceSampleRate: 1e-9, channels: 1
        )
        XCTAssertEqual(tinyRate?.samples.count, InWorldSoundDecodedPCM.maxFrames)
        XCTAssertEqual(tinyRate?.samples.first, 0.25)
        let hugeRate = InWorldSoundDecoder.normalizeToTargetMono(
            interleaved: [0.25, -0.25], sourceSampleRate: 1e300, channels: 1
        )
        XCTAssertEqual(hugeRate?.samples, [0.25])
        let halved = InWorldSoundDecoder.normalizeToTargetMono(
            interleaved: [0.25, -0.25], sourceSampleRate: 22_050, channels: 1
        )
        XCTAssertEqual(halved?.samples.count, 4)
    }

    // MARK: - PCM Cache Bounds (48 entries, 24 MB cap, 35 s duration cap)

    func testPcmDurationCapClampsAt35Seconds() {
        let oversized = [Float](repeating: 0.25, count: InWorldSoundDecodedPCM.maxFrames + 1_000)
        let pcm = InWorldSoundDecodedPCM(samples: oversized)
        XCTAssertEqual(pcm.frameCount, InWorldSoundDecodedPCM.maxFrames)
        XCTAssertEqual(pcm.durationSeconds, 35.0, accuracy: 1e-6)
    }

    func testPcmCacheLruEvictsAtEntryAndByteCaps() {
        XCTAssertEqual(InWorldSoundPcmCache.defaultMaxEntries, 48)
        XCTAssertEqual(InWorldSoundPcmCache.defaultMaxBytes, 24 * 1024 * 1024)

        let cache = InWorldSoundPcmCache(maxEntries: 3, maxBytes: 1_024)
        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        let id4 = UUID()
        let clip = InWorldSoundDecodedPCM(samples: [Float](repeating: 0.1, count: 64)) // 256 bytes

        XCTAssertTrue(cache.insert(clip, for: id1))
        XCTAssertTrue(cache.insert(clip, for: id2))
        XCTAssertTrue(cache.insert(clip, for: id3))
        // Touch id1 so id2 becomes LRU
        XCTAssertNotNil(cache.get(id1))
        XCTAssertTrue(cache.insert(clip, for: id4))

        XCTAssertEqual(cache.count, 3)
        XCTAssertTrue(cache.contains(id1))
        XCTAssertFalse(cache.contains(id2))
        XCTAssertTrue(cache.contains(id3))
        XCTAssertTrue(cache.contains(id4))
        XCTAssertEqual(cache.totalBytes, 768)

        // Byte cap eviction
        let largeClip = InWorldSoundDecodedPCM(samples: [Float](repeating: 0.2, count: 200)) // 800 bytes
        let id5 = UUID()
        XCTAssertTrue(cache.insert(largeClip, for: id5))
        XCTAssertLessThanOrEqual(cache.totalBytes, 1_024)
        XCTAssertTrue(cache.contains(id5))
    }

    // MARK: - Ogg Vorbis Header Parser, WAV Decoder & Normalizer

    func testOggVorbisHeaderParserAndExternalBridge() {
        var ogg = Data()
        // OggS page header (27 bytes + 1 lacing byte + 30-byte Vorbis ID header)
        ogg.append(contentsOf: [0x4F, 0x67, 0x67, 0x53]) // "OggS"
        ogg.append(0x00) // version
        ogg.append(0x02) // BOS
        ogg.append(contentsOf: [UInt8](repeating: 0, count: 8)) // granule
        ogg.append(contentsOf: [0x78, 0x56, 0x34, 0x12]) // serial 0x12345678
        ogg.append(contentsOf: [UInt8](repeating: 0, count: 4)) // page seq
        ogg.append(contentsOf: [UInt8](repeating: 0, count: 4)) // crc
        ogg.append(0x01) // 1 segment
        ogg.append(30) // segment length 30 bytes

        // Vorbis identification header
        ogg.append(0x01)
        ogg.append(contentsOf: Array("vorbis".utf8))
        ogg.append(contentsOf: [0, 0, 0, 0]) // vorbis version 0
        ogg.append(2) // 2 channels
        // 48000 Hz little-endian (0x0000BB80)
        ogg.append(contentsOf: [0x80, 0xBB, 0x00, 0x00])
        ogg.append(contentsOf: [UInt8](repeating: 0, count: 14))

        let info = InWorldSoundDecoder.parseOggVorbisHeader(ogg)
        XCTAssertEqual(info?.channels, 2)
        XCTAssertEqual(info?.sampleRate, 48_000)
        XCTAssertEqual(info?.serialNumber, 0x1234_5678)
        XCTAssertEqual(info?.pageCount, 1)

        // Bridge decodes and resamples 48 kHz stereo -> 44.1 kHz mono
        let decoder = InWorldSoundDecoder { _ in
            let stereo = [Float](repeating: 0.5, count: 480 * 2)
            return (samples: stereo, sampleRate: 48_000, channels: 2)
        }
        let decoded = decoder.decode(ogg)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.sampleRate ?? 0, 44_100, accuracy: 1e-3)
        XCTAssertEqual(decoded?.frameCount, 441)
        XCTAssertEqual(decoded?.samples.first ?? 0, 0.5, accuracy: 1e-4)
    }

    func testWavPcm16DecodeAndSanitization() {
        var wav = Data()
        let pcmByteCount: UInt32 = 8 // 4 mono 16-bit samples
        wav.append(contentsOf: Array("RIFF".utf8))
        appendUInt32LE(&wav, 36 + pcmByteCount)
        wav.append(contentsOf: Array("WAVE".utf8))
        wav.append(contentsOf: Array("fmt ".utf8))
        appendUInt32LE(&wav, 16)
        appendUInt16LE(&wav, 1) // PCM
        appendUInt16LE(&wav, 1) // mono
        appendUInt32LE(&wav, 44_100)
        appendUInt32LE(&wav, 44_100 * 2)
        appendUInt16LE(&wav, 2)
        appendUInt16LE(&wav, 16)
        wav.append(contentsOf: Array("data".utf8))
        appendUInt32LE(&wav, pcmByteCount)
        for sample: Int16 in [0, 16_384, -16_384, 32_767] {
            appendUInt16LE(&wav, UInt16(bitPattern: sample))
        }

        let decoded = InWorldSoundDecoder.decodeWavPCM(wav)
        XCTAssertEqual(decoded?.frameCount, 4)
        XCTAssertEqual(decoded?.samples[1] ?? 0, 0.5, accuracy: 1e-3)
        XCTAssertEqual(decoded?.samples[2] ?? 0, -0.5, accuracy: 1e-3)

        // Non-finite samples normalize safely to 0
        let sanitized = InWorldSoundDecoder.normalizeToTargetMono(
            interleaved: [.nan, 0.5, .infinity, -0.5],
            sourceSampleRate: 44_100,
            channels: 2
        )
        XCTAssertEqual(sanitized?.samples.count, 2)
        XCTAssertEqual(sanitized?.samples[0] ?? 1, 0.25, accuracy: 1e-5)
        XCTAssertEqual(sanitized?.samples[1] ?? 1, -0.25, accuracy: 1e-5)
    }

    // MARK: - Voice Planner: Spatial Admission, Stereo Overflow, Crossfade, Lifecycle

    func testVoicePlannerAdmits8SpatialVoicesWithStereoOverflow() {
        let planner = InWorldSoundVoicePlanner()
        planner.updateSettings(.default)
        planner.updateListenerPose(.default)
        _ = planner.updateLifecycle(
            status: activeSpatialStatus(),
            isForeground: true,
            isInterrupted: false
        )

        // Enqueue 10 spatial voices at increasing distances (loudest -> quietest)
        for idx in 0 ..< 10 {
            let dist = Float(idx + 1) * 2.0
            planner.enqueue(
                .soundTrigger(
                    soundId: UUID(),
                    objectId: nil,
                    ownerId: nil,
                    position: V(x: dist, y: 0, z: 0),
                    gain: 1.0
                )
            )
        }

        let plan = planner.planTick(deltaMilliseconds: 16)
        XCTAssertTrue(plan.spatialActive)
        let spatialCount = plan.commands.filter { $0.route == .headTrackedHRTF }.count
        let stereoOverflowCount = plan.commands.filter { $0.route == .stereoFallback }.count
        XCTAssertEqual(spatialCount, P.maxSpatialVoices)
        XCTAssertEqual(stereoOverflowCount, 2)
        // First tick emits .play -> .spatial -> .sourcePose
        XCTAssertEqual(plan.commands.first?.ops.first, .play(channel: 1))
        // Second tick emits .volume -> .spatial -> .sourcePose
        let secondPlan = planner.planTick(deltaMilliseconds: 16)
        XCTAssertEqual(secondPlan.commands.first?.ops.first, .volume(channel: 1))
    }

    func testVoicePlannerRouteTransitionCrossfadesWithoutRestartingLoops() {
        let planner = InWorldSoundVoicePlanner()
        let active = activeSpatialStatus()
        _ = planner.updateLifecycle(status: active, isForeground: true, isInterrupted: false)

        let objectId = UUID()
        planner.enqueue(
            .attachedSound(
                soundId: UUID(),
                objectId: objectId,
                ownerId: nil,
                position: V(x: 2, y: 3, z: 0),
                gain: 0.9,
                flags: [.loop]
            )
        )
        _ = planner.planTick(deltaMilliseconds: 16)

        // Disconnect headphones -> triggers 250 ms crossfade, loop stays alive without .play restart
        var dropped = active
        dropped.routeIsHeadphones = false
        let transition = planner.updateLifecycle(status: dropped)
        XCTAssertEqual(transition?.from, .headTrackedHRTF)
        XCTAssertEqual(transition?.to, .stereoFallback)
        XCTAssertEqual(transition?.crossfadeMilliseconds, 250)
        XCTAssertEqual(transition?.restartsVoices, false)

        let midPlan = planner.planTick(deltaMilliseconds: 125)
        XCTAssertNotNil(midPlan.transition)
        let power = midPlan.spatialCrossfadeGain * midPlan.spatialCrossfadeGain
            + midPlan.stereoCrossfadeGain * midPlan.stereoCrossfadeGain
        XCTAssertEqual(power, 1.0, accuracy: 1e-4)
        XCTAssertEqual(midPlan.commands.count, 1)
        XCTAssertEqual(midPlan.commands.first?.looping, true)
        XCTAssertEqual(midPlan.commands.first?.ops.first, .volume(channel: 1))
    }

    func testListenerPoseRespectsEarsAtCamera() {
        let camPos = V(x: 10, y: 20, z: 30)
        let avatarPos = V(x: 1, y: 2, z: 3)
        let camPose = InWorldListenerPose.resolve(
            earsAtCamera: true,
            cameraPosition: camPos,
            cameraForward: V(x: 0, y: 1, z: 0),
            avatarPosition: avatarPos,
            avatarForward: V(x: 1, y: 0, z: 0)
        )
        XCTAssertEqual(camPose.position, camPos)

        let avatarPose = InWorldListenerPose.resolve(
            earsAtCamera: false,
            cameraPosition: camPos,
            cameraForward: V(x: 0, y: 1, z: 0),
            avatarPosition: avatarPos,
            avatarForward: V(x: 1, y: 0, z: 0)
        )
        XCTAssertEqual(avatarPose.position, avatarPos)
        XCTAssertEqual(avatarPose.forward, V(x: 1, y: 0, z: 0))
    }

    func testViewerAssetSoundUrlBuilder() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let url = ViewerAssetSoundURL.build(
            capabilityUrl: "https://sim.example.com/cap/viewer-asset",
            soundId: id
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://sim.example.com/cap/viewer-asset?sound_id=11111111-2222-3333-4444-555555555555"
        )
        let queryUrl = ViewerAssetSoundURL.build(
            capabilityUrl: "https://sim.example.com/cap/viewer-asset?region=1",
            soundId: id
        )
        XCTAssertEqual(
            queryUrl?.absoluteString,
            "https://sim.example.com/cap/viewer-asset?region=1&sound_id=11111111-2222-3333-4444-555555555555"
        )
        XCTAssertNil(ViewerAssetSoundURL.build(capabilityUrl: "", soundId: id))
    }

    func testSoundFetchSessionBlocksLoopbackAndPrivateRedirects() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        XCTAssertNil(ViewerAssetSoundURL.build(
            capabilityUrl: "http://127.0.0.1:8080/healthz",
            soundId: id,
            policy: .publicOnly
        ))
        XCTAssertNil(ViewerAssetSoundURL.build(
            capabilityUrl: "http://192.168.1.10/cap/viewer-asset",
            soundId: id,
            policy: .publicOnly
        ))

        let holder = EndpointPolicySessionHolder(
            policy: .publicOnly,
            timeoutIntervalForRequest: 15
        )
        XCTAssertNil(holder.currentConfiguration.urlCache)
        XCTAssertNil(holder.currentConfiguration.httpCookieStorage)
        XCTAssertEqual(holder.currentConfiguration.httpShouldSetCookies, false)
        let delegate = holder.currentSession.delegate as? EndpointPolicyRedirectDelegate
        XCTAssertEqual(delegate?.policy, .publicOnly)

        let initialUrl = ViewerAssetSoundURL.build(
            capabilityUrl: "https://sim.example.com/cap/viewer-asset",
            soundId: id,
            policy: .publicOnly
        )!
        let initialRequest = URLRequest(url: initialUrl)
        for (idx, location) in [
            "http://127.0.0.1:8080/healthz",
            "http://10.0.0.5/sound.ogg",
            "http://192.168.1.1/sound.ogg",
        ].enumerated() {
            let response = HTTPURLResponse(
                url: initialUrl,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": location]
            )!
            let redirectRequest = URLRequest(url: URL(string: location)!)
            XCTAssertNil(delegate?.resolveRedirect(
                taskIdentifier: 700 + idx,
                response: response,
                originalRequest: initialRequest,
                newRequest: redirectRequest
            ))
        }

        holder.updatePolicy(.allowLocal)
        XCTAssertEqual((holder.currentSession.delegate as? EndpointPolicyRedirectDelegate)?.policy, .allowLocal)
        holder.resetAndInvalidate(policy: .publicOnly)
        XCTAssertEqual((holder.currentSession.delegate as? EndpointPolicyRedirectDelegate)?.policy, .publicOnly)
    }

    // MARK: - Manifest & Architecture Guardrails

    func testInWorldAudioEngineRegisteredAndVoiceNotRerouted() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let packageManifest = try String(
            contentsOf: root.appendingPathComponent("Package.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(packageManifest.contains("\"InWorldAudioEngine.swift\""))
        XCTAssertFalse(packageManifest.contains("\"InWorldSoundCoordinator.swift\""))
        XCTAssertFalse(packageManifest.contains("\"InWorldSoundEngine.swift\""))

        let pbxproj = try String(
            contentsOf: root.appendingPathComponent("Linkpoint/Linkpoint.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )
        XCTAssertTrue(pbxproj.contains("InWorldSoundEngine.swift in Sources"))
        XCTAssertTrue(pbxproj.contains("InWorldAudioEngine.swift in Sources"))
        XCTAssertFalse(pbxproj.contains("InWorldSoundCoordinator.swift in Sources"))
        XCTAssertTrue(pbxproj.contains("InWorldSoundEngineTests.swift in Sources"))

        let engine = try String(
            contentsOf: root.appendingPathComponent("Linkpoint/InWorldAudioEngine.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(engine.contains("AVAudioEngine"))
        XCTAssertTrue(engine.contains("AVAudioEnvironmentNode"))
        XCTAssertTrue(engine.contains("CMHeadphoneMotionManager"))
        XCTAssertTrue(engine.contains(".HRTFHQ"))
        XCTAssertFalse(engine.contains("RTCAudioSession"))
        XCTAssertFalse(engine.contains("IosWebRtcVoiceEngine("))

        let soundSettings = try String(
            contentsOf: root.appendingPathComponent("Linkpoint/SoundSettingsView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(soundSettings.contains("HeadTrackedSpatialAudioPolicy.toggleIdentifier"))
        XCTAssertTrue(soundSettings.contains("sound_settings_sfx_volume"))
        XCTAssertTrue(soundSettings.contains("sound_settings_ambient_volume"))
        XCTAssertTrue(soundSettings.contains("sound_settings_ui_volume"))
        XCTAssertTrue(soundSettings.contains("linkpointPoliteStatus"))
    }

    // MARK: - Helpers

    private func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}

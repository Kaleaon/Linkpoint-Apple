// Linkpoint for iOS — voice media engine boundary (U-32, mirror cycle 70).
//
// The pure-Swift mirror of the Android trunk's
// `core/voice/VoiceEngine.kt` (Linkpoint-Android remote main
// aee881cb, sessions 272/273, Dec 2, 2026): the engine boundary —
// everything WebRTC-media lives behind these interfaces, on the
// platform side. The core contains no WebRTC native code and never
// will — it speaks SDP strings, ICE candidates and SLData text
// frames; the engine speaks media.
//
// This file is the CONTRACT the iOS adapter must honour, not the
// adapter itself: no WebRTC framework exists on this VM (no
// XCFramework in `Linkpoint/Frameworks/`, disk 50 GB — below the
// 55 GB floor, no downloads), so the adapter is NOT written yet —
// exactly as the Android adapter is not written yet (no WebRTC AAR
// on disk there either). What this file pins is the shape the
// adapter will fill at the first engine build, and the framework
// defaults it must respect. Every point the iOS SDK does not let
// this VM verify carries a TODO(first-engine-build) pin — nothing
// here is invented from the Android SDK or guessed from the web.
//
// NAME COLLISION PIN — read before the first Xcode build: the
// core's Kotlin `VoiceEngine` / `VoicePeerConnection` /
// `VoiceDataChannel` / `VoicePeerListener` / `VoiceDataChannelListener`
// interfaces WILL be exported into Swift under exactly those names
// when the base XCFramework is linked. The shell-side adapter
// protocols below are therefore deliberately named `...Adapter` —
// never `VoiceEngine` — so the adapter and the core interface it
// implements cannot collide. The adapter class (first engine build)
// conforms to the core's `VoiceEngine` and vends these adapter
// protocols inward.
//
// INSTALL POINT — the app installs the engine on
// `ViewerSession.voice.engine` at startup, after the session is
// created (`SessionBridge` creates `ViewerSession(...)` and assigns
// `self.session`; the install splice goes immediately after that
// assignment — the trunk's install point, session 272). Until one
// is installed, joins fail cleanly with "No voice engine installed"
// (the cycle-69 staged `VoiceControllerModel` pin; the live path is
// `SessionBridge.applyVoiceProcessingSettings()` → the core's
// `VoiceEngine.applyVoiceProcessing`, a default no-op until this
// engine half lands). The engine is installed once per session
// creation — never while a peer connection is alive.

import Foundation

// MARK: - The adapter protocols (trunk VoiceEngine.kt:47-109)

// MARK: Adapter surface

/// One WebRTC media engine, iOS side. The adapter the app installs
/// on `ViewerSession.voice.engine`. Mirrors the trunk's
/// `VoiceEngine` interface; the adapter class conforms to the
/// core's `VoiceEngine` and implements this protocol inward.
/// (`VoiceEngine.kt:47-75`.)
protocol VoiceEngineAdapter: AnyObject {

    /// Create one peer connection with the given ICE servers (URL
    /// strings — the core hands the adapter `IceServerConfig`
    /// values; the adapter maps their `urls` here at the splice).
    /// The connection is created with Unified Plan SDP, max-bundle
    /// and require RTCP mux — see `VoiceEngineContract`.
    func createPeerConnection(iceServerUrls: [String]) -> VoicePeerConnectionAdapter

    /// Apply the voice-processing settings (U-62): echo cancellation
    /// / AGC / noise-suppression level (the WebRTC software APM)
    /// and, on platforms that have one, the OS effect (Apple
    /// VoiceProcessingIO — U-32's half). Default no-op, exactly as
    /// the trunk's: engines that cannot apply processing leave the
    /// call unimplemented and the core never requires it. The core
    /// calls this when the peer connection is created and again
    /// whenever the app changes the settings; the engine applies
    /// the values where its platform allows and ignores the rest.
    /// No DSP lives in commonMain — or in this file.
    /// (`VoiceEngine.kt:59-75`.)
    func applyVoiceProcessing(settings: VoiceProcessingSettingsValue)

    /// Apply a resolved APM plan (U-32): the pure
    /// `VoiceApmConfig.fromSettings(settings)` values, for the
    /// engine's audio-processing hook. Default implementation
    /// routes through `applyVoiceProcessing` by re-deriving the
    /// settings — adapters with a direct APM hook override this
    /// and apply the plan itself. Default no-op in effect until
    /// the first engine build (no factory exists yet to apply to).
    func applyApmPlan(_ plan: VoiceApmConfig)
}

extension VoiceEngineAdapter {
    func applyVoiceProcessing(settings: VoiceProcessingSettingsValue) {
        // Default no-op — the trunk's contract point, Swift form.
    }

    func applyApmPlan(_ plan: VoiceApmConfig) {
        // Default no-op until the first engine build installs a
        // factory with an audio-processing hook.
        _ = plan
    }
}

/// One WebRTC peer connection, engine-side. See `VoiceEngineAdapter`
/// for the contract. (`VoiceEngine.kt:78-97`.)
protocol VoicePeerConnectionAdapter: AnyObject {

    /// Set by the core before any other call.
    var listener: VoicePeerListenerAdapter? { get set }

    /// Create the ordered data channel with `label` ("SLData").
    /// Must precede `createOffer`.
    func createDataChannel(label: String) -> VoiceDataChannelAdapter

    /// Attach the engine's microphone capture track. Must precede
    /// `createOffer`.
    func addMicrophoneTrack()

    /// Create the offer SDP (the core munges it before applying).
    func createOffer() async throws -> String

    /// Apply the (core-munged) local offer SDP.
    func setLocalDescription(_ sdp: String) async throws

    /// Apply the server's answer SDP, verbatim.
    func setRemoteDescription(_ sdp: String) async throws

    /// Enable/disable microphone capture (mute).
    func setMicrophoneEnabled(_ enabled: Bool)

    /// Release all native resources; idempotent. The core calls it
    /// exactly once per session, but a defensive engine tolerates
    /// repeats.
    func close()
}

/// Engine -> core notifications. May be called from any engine
/// thread; never block. (`VoiceEngine.kt:100-105`.)
protocol VoicePeerListenerAdapter: AnyObject {
    /// One gathered ICE candidate, as its SDP line — the adapter
    /// parses it into the core's `VoiceCandidate` at the splice.
    func onIceCandidate(sdpLine: String)
    func onIceGatheringComplete()
    func onIceConnectionFailed()
}

/// The ordered "SLData" data channel, engine-side. Text frames only.
/// (`VoiceEngine.kt:108-118`.)
protocol VoiceDataChannelAdapter: AnyObject {

    /// Set by the core before the offer is created.
    var listener: VoiceDataChannelListenerAdapter? { get set }

    var isOpen: Bool { get }

    /// Send one text frame; false when the channel is not open.
    func send(text: String) -> Bool

    func close()
}

/// Channel -> core notifications. May be called from any engine
/// thread; never block. (`VoiceEngine.kt:121-126`.)
protocol VoiceDataChannelListenerAdapter: AnyObject {
    func onOpen()
    func onMessage(text: String)
}

// MARK: - The construction contract (factory / ADM / APM)

/// The construction contract for the iOS WebRTC engine: the
/// factory/ADM/APM shape and the framework defaults the adapter
/// must respect. Every value here is either pinned from the iOS
/// WebRTC framework itself (source cited) or marked
/// TODO(first-engine-build) where the SDK is not verifiable from
/// this VM. The bundle-policy trap is JAVA-SDK-specific and does
/// NOT transfer to iOS — what transfers is the contract point
/// itself (max-bundle, require RTCP mux, Unified Plan), applied
/// through the iOS framework's own configuration.
///
/// Framework defaults, pinned from the framework itself
/// (read Dec 2, 2026 — see docs/U32-VOICE-ENGINE-IOS.md §3):
/// - `sdpSemantics` defaults to Unified Plan — the ObjC header
///   `sdk/objc/api/peerconnection/RTCConfiguration.h` says so
///   ("By default, this is RTCSdpSemanticsUnifiedPlan").
/// - `bundlePolicy` defaults to Balanced and `rtcpMuxPolicy` to
///   Require — the ObjC `RTCConfiguration.init` copies both from
///   the shared native `PeerConnectionInterface::RTCConfiguration`,
///   whose defaults are Balanced / Require (the same struct the
///   Java SDK pins at `RTCConfiguration.java:589-590`, and the W3C
///   WebRTC 1.0 defaults `"balanced"` / `"require"`). The adapter
///   MUST set max-bundle explicitly anyway — relying on the
///   default would be the wrong policy, exactly as on Android.
///   Re-pin all three against the chosen SDK version at the first
///   engine build (TODO(first-engine-build): the pins above are
///   from WebRTC main tip + the shared struct, not from a vendored
///   XCFramework on this VM).
enum VoiceEngineContract {

    /// The bundle policy the adapter MUST set on every peer
    /// connection: max-bundle (ObjC `RTCBundlePolicyMaxBundle`).
    /// The framework default is Balanced — never rely on it.
    static let requiredBundlePolicy = "maxBundle"

    /// The RTCP-mux policy: require (ObjC `RTCRtcpMuxPolicyRequire`).
    /// Already the framework default; the adapter sets it explicitly
    /// anyway, so the contract never depends on a default surviving
    /// an SDK upgrade.
    static let requiredRtcpMuxPolicy = "require"

    /// The SDP semantics: Unified Plan (ObjC
    /// `RTCSdpSemanticsUnifiedPlan`). Already the framework default;
    /// set explicitly for the same reason.
    static let requiredSdpSemantics = "unifiedPlan"

    /// The framework defaults, for the record — what an unset
    /// `RTCConfiguration` carries (see the header note above).
    static let frameworkDefaultBundlePolicy = "balanced"
    static let frameworkDefaultRtcpMuxPolicy = "require"
    static let frameworkDefaultSdpSemantics = "unifiedPlan"

    // MARK: Factory / ADM / APM — construction shape (TODO pins)

    /// Factory — TODO(first-engine-build): the exact factory-init
    /// call for the chosen iOS SDK version (the ObjC factory's
    /// initialization entry point + its options), pinned from the
    /// vendored XCFramework, not from memory. Shape pinned from
    /// the trunk (session 272): initialize once, before any
    /// factory exists and never while one is alive; one factory
    /// per app lifetime; the peer-connection factory is built from
    /// it with the ADM and the APM hook attached.
    static let factoryInitTodo = "first-engine-build"

    /// Audio device module — TODO(first-engine-build): where the
    /// ADM is chosen on iOS (the iOS SDK's audio-session route —
    /// `RTCAudioSession` — versus a custom audio device module),
    /// pinned from the vendored XCFramework. Shape pinned from
    /// the viewer + trunk: the viewer disables built-in
    /// (hardware) NS/AGC/AEC entirely and runs software APM only,
    /// with a custom capture post-processor — the iOS adapter
    /// follows that line; it never enables the hardware effects.
    /// The app owns the `AVAudioSession` category/mode around the
    /// engine (voice-chat category while joined); the ADM never
    /// sets it by itself.
    static let audioDeviceModuleTodo = "first-engine-build"

    /// APM hook — TODO(first-engine-build): how the resolved
    /// `VoiceApmConfig` plan reaches the native
    /// `webrtc::AudioProcessing::Config` on iOS. There is NO ObjC
    /// `AudioProcessingFactory` equivalent to Android's
    /// `Builder.setAudioProcessingFactory` — the adapter's hook is
    /// pinned from the vendored XCFramework at the first engine
    /// build. The plan itself is framework-neutral
    /// (`VoiceApmConfig`), so the hook is the only unknown.
    static let apmHookTodo = "first-engine-build"

    /// Per-participant volume — TODO(first-engine-build): the iOS
    /// equivalent of Java `AudioTrack.setVolume(double)` (range
    /// 0–10, per-AudioTrack) for the spatial-falloff half. The
    /// trunk's rule transfers unchanged: per-participant gain
    /// works ONLY when the engine holds one peer connection /
    /// audio track per participant (the viewer model); mixed
    /// tracks cannot be separated locally — per-participant gain
    /// stays server-side (mixer `"ug"` gain maps, U-10).
    static let perParticipantVolumeTodo = "first-engine-build"

    /// Background audio — UNDECIDED (Joe's call, first engine
    /// build): the engine must NOT assume background audio. iOS
    /// background voice needs the `audio` UIBackgroundMode plus
    /// the entitlement decision, and the strict app-lifecycle +
    /// background limits apply (a suspended app's peer connection
    /// dies with it). No entitlement is added by this chunk — no
    /// engine binary exists yet to entitle.
    static let backgroundAudioDecision = "undecided"
}

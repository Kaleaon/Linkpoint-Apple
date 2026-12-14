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

    /// Request a best-effort ICE restart before minting a restart offer.
    func restartIce()

    /// Create an offer SDP, optionally requesting fresh ICE credentials for
    /// mid-session ICE restart.
    func createOffer(iceRestart: Bool) async throws -> String

    /// Apply the (core-munged) local offer SDP.
    func setLocalDescription(_ sdp: String) async throws

    /// Apply the server's answer SDP, verbatim.
    func setRemoteDescription(_ sdp: String) async throws

    /// Enable/disable microphone capture (mute).
    func setMicrophoneEnabled(_ enabled: Bool)

    /// Apply updated ICE/TURN servers to a live peer connection before remote answer SDP.
    /// Returns false when the peer connection is closed or the server list is empty.
    func updateIceServers(_ servers: [VoiceParityPolicy.IceServer]) -> Bool

    /// Swap the live microphone capture track mid-session with updated voice-processing
    /// constraints while preserving the current mic-enabled state.
    func swapMicrophoneTrack(settings: VoiceProcessingSettingsValue) -> Bool

    /// Release all native resources; idempotent. The core calls it
    /// exactly once per session, but a defensive engine tolerates
    /// repeats.
    func close()
}

extension VoicePeerConnectionAdapter {
    func restartIce() {}

    func createOffer(iceRestart: Bool) async throws -> String {
        _ = iceRestart
        return try await createOffer()
    }

    func updateIceServers(_ servers: [VoiceParityPolicy.IceServer]) -> Bool {
        _ = servers
        return false
    }

    func swapMicrophoneTrack(settings: VoiceProcessingSettingsValue) -> Bool {
        _ = settings
        return false
    }
}

/// Engine -> core notifications. May be called from any engine
/// thread; never block. (`VoiceEngine.kt:100-105`.)
protocol VoicePeerListenerAdapter: AnyObject {
    /// One gathered ICE candidate, as its SDP line — the adapter
    /// parses it into the core's `VoiceCandidate` at the splice.
    func onIceCandidate(sdpLine: String)
    func onIceGatheringComplete()
    func onIceConnectionFailed()
    func onIceConnectionDisconnected()
    func onIceConnectionConnected()
}

extension VoicePeerListenerAdapter {
    func onIceConnectionDisconnected() {}
    func onIceConnectionConnected() {}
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

    // MARK: Factory / ADM / APM — construction shape (pinned to stasel/WebRTC 159.0.0)

    /// Factory — pinned to `stasel/WebRTC` 159.0.0: `RTCInitializeSSL()`
    /// once per process lifetime, followed by a single lazily-created
    /// `RTCPeerConnectionFactory()` shared across voice sessions and
    /// released idempotently when the engine tears down.
    static let factoryInitTodo = "stasel/WebRTC 159.0.0: RTCInitializeSSL() + RTCPeerConnectionFactory()"

    /// Audio device module — pinned to `stasel/WebRTC` 159.0.0: the
    /// framework's built-in iOS ADM (`RTCAudioSession` / CoreAudio
    /// VoiceProcessingIO) runs behind `AvAudioSessionCoordinator`,
    /// which owns saving and restoring `AVAudioSession` around the
    /// `.playAndRecord` / `.voiceChat` join/close pair.
    static let audioDeviceModuleTodo = "stasel/WebRTC 159.0.0: built-in iOS ADM + AVAudioSession (.playAndRecord/.voiceChat)"

    /// APM hook — pinned to `stasel/WebRTC` 159.0.0: prebuilt ObjC
    /// WebRTC binaries expose no C++ `webrtc::AudioProcessing::Config`
    /// factory hook, so `VoiceProcessingSettingsValue` maps to
    /// `RTCMediaConstraints` (`googEchoCancellation`,
    /// `googAutoGainControl`, `googNoiseSuppression`,
    /// `googHighpassFilter`) on `RTCAudioSource` plus iOS
    /// `VoiceProcessingIO`, with mid-session track swaps on updates.
    static let apmHookTodo = "stasel/WebRTC 159.0.0: RTCMediaConstraints on RTCAudioSource + VoiceProcessingIO"

    /// Per-participant volume — pinned to `stasel/WebRTC` 159.0.0:
    /// Second Life spatial voice uses a server-mixed audio stream, so
    /// per-participant gain stays server-side via SLData `"ug"` gain
    /// maps (U-10); local `RTCAudioSource.volume` applies only to
    /// dedicated per-participant tracks when present.
    static let perParticipantVolumeTodo = "stasel/WebRTC 159.0.0: server-side SLData ug gain maps (mixed stream)"

    /// Background audio — active-call audio only: `Info.plist` declares
    /// `UIBackgroundModes` = `["audio"]` (never `voip`/PushKit) paired with
    /// CallKit (`CXProvider` / `CXCallController`) so active spatial and
    /// group WebRTC calls continue across screen locks and app switches.
    /// Entering `.background` during an active call pauses the 10 Hz spatial
    /// tick while keeping peer connections and `AVAudioSession` live; ending
    /// the call immediately deactivates `AVAudioSession` so idle sessions
    /// comply with Apple App Store Review Guideline 2.5.4.
    static let backgroundAudioDecision = "active-call-audio"
}

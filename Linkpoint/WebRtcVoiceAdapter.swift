// Linkpoint for iOS — WebRTC adapter: implementation contract
// (U-32, mirror cycle 73; design §6).
//
// The Swift mirror of the Android trunk's adapter implementation,
// `app/.../voice/AndroidWebRtcVoiceEngine.kt` (Linkpoint-Android
// remote main cb2c91d2, Studio landing Dec 2, 2026, blob
// 55dd9ece9a1030adba25d6b537d0b03826087f42; the core contract it
// implements is `VoiceEngine.kt`, blob
// 93b54db8eaca3e67d41e7ab8b70c5f44d142e648 — same interface as
// cycle 70's pin, minus the 6-line Java-SDK bundle-policy KDoc
// note the Studio landing removed, F73.1 below).
//
// What this file IS: the adapter-implementation contract — the
// factory/ADM/APM shape, the mic track, the data-channel-before-
// offer order, and every concrete value the first engine build
// must set — in iOS form. What it is NOT: the adapter itself.
// No WebRTC framework exists on this VM (no XCFramework in
// `Linkpoint/Frameworks/`, disk 38 GB — below the 55 GB floor, no
// downloads), so no WebRTC type is referenced anywhere here and
// no engine binary exists. The adapter classes are the next chunk
// once the SDK lands; this file is what they must satisfy.
//
// DRIFT F73.1 — the Studio landing removed the Java-SDK
// bundle-policy KDoc note from `VoiceEngine.kt` (the session-272
// note cycle 70 pinned: Java `RTCConfiguration` defaults are
// already REQUIRE + UNIFIED_PLAN, but `bundlePolicy` defaults to
// BALANCED). The contract point is unchanged — peer connections
// are still created with Unified Plan, max-bundle and require
// RTCP mux — and the note's substance is preserved in
// docs/U32-VOICE-ENGINE-IOS.md §3, which pins the iOS defaults
// from the iOS framework itself, not from the trunk KDoc. No iOS
// file change follows from the removal.
//
// ANDROID SDK VERSION (the cross-check reference, Dec 2, 2026):
// the trunk's adapter is built on
// `io.getstream:stream-webrtc-android` 1.3.10
// (`libs.versions.toml`: `webrtc = "1.3.10"`,
// `stream-webrtc-android`). The iOS SDK choice is still
// TODO(first-engine-build) — no vendored iOS WebRTC framework
// exists on this VM to re-pin against, so the cycle-70 default
// pins (BALANCED / REQUIRE / UNIFIED_PLAN, from WebRTC main tip
// + the shared native struct) STAND, and every value below
// carries its re-pin at the first engine build.
//
// NAME COLLISION PIN — read before the first Xcode build: the
// adapter classes (first engine build) conform to the core's
// `VoiceEngine` and vend the `...Adapter` protocols from
// `VoiceEngine.swift` inward. Nothing in this file is named
// `VoiceEngine`, `VoicePeerConnection`, `VoiceDataChannel`,
// `VoicePeerListener` or `VoiceDataChannelListener` — those names
// belong to the core interfaces when the base XCFramework links.

import Foundation

// MARK: - The adapter-implementation contract

/// Every concrete value the Android adapter sets, in iOS form.
/// Each value cites its trunk line; each iOS form cites the ObjC
/// name the first engine build must use, or a
/// TODO(first-engine-build) where the vendored SDK is the only
/// authority. The values are the contract — the adapter sets them
/// explicitly and never relies on a framework default surviving
/// an SDK upgrade.
enum WebRtcAdapterContract {
    // MARK: Peer-connection configuration

    // (`AndroidWebRtcVoiceEngine.kt:88-94` — `RTCConfiguration`.)

    /// Bundle policy: max-bundle (ObjC `RTCBundlePolicyMaxBundle`).
    /// The framework default is Balanced — never rely on it.
    static let requiredBundlePolicy = "maxBundle"

    /// RTCP-mux policy: require (ObjC `RTCRtcpMuxPolicyRequire`).
    /// Already the framework default; set explicitly anyway.
    static let requiredRtcpMuxPolicy = "require"

    /// SDP semantics: Unified Plan (ObjC
    /// `RTCSdpSemanticsUnifiedPlan`). Already the framework
    /// default; set explicitly anyway.
    static let requiredSdpSemantics = "unifiedPlan"

    /// Continual gathering: gather-once (ObjC
    /// `RTCContinualGatheringPolicyGatherOnce`). The trunk sets
    /// `GATHER_ONCE` explicitly; the iOS adapter does the same —
    /// a second gather pass after the offer would renegotiate.
    /// TODO(first-engine-build): re-pin against the vendored SDK
    /// version — the ObjC name above is the WebRTC main-tip name.
    static let requiredContinualGatheringPolicy = "gatherOnce"

    // MARK: Data channel

    // (`AndroidWebRtcVoiceEngine.kt:151-159` — `DataChannel.Init`.)

    /// The ordered "SLData" channel label — the core's contract
    /// point 2. The channel MUST be created before `createOffer`
    /// or the voice server rejects spatial control.
    static let dataChannelLabel = "SLData"

    /// Ordered delivery: true (the trunk's `Init.ordered`).
    static let dataChannelOrdered = true

    /// Out-of-band negotiation: false (the trunk's
    /// `Init.negotiated`) — the channel is negotiated in-band, in
    /// the offer's SDP.
    static let dataChannelNegotiated = false

    // MARK: Offer constraints

    // (`AndroidWebRtcVoiceEngine.kt:180-183` — `createOffer`.)

    /// The offer asks to receive audio (the trunk's
    /// `OfferToReceiveAudio = true`).
    static let offerToReceiveAudio = true

    /// The offer does NOT ask to receive video (the trunk's
    /// `OfferToReceiveVideo = false`) — voice is audio-only.
    static let offerToReceiveVideo = false

    // MARK: Microphone track

    // (`AndroidWebRtcVoiceEngine.kt:161-178` — `addMicrophoneTrack`.)

    /// The mic track id the trunk uses (`"ARDAMSa0"`, the AppRTC
    /// sample id — it appears in the SDP `msid`, so the iOS
    /// adapter mirrors the same id for SDP-shape parity, not a
    /// new one). TODO(first-engine-build): confirm the id
    /// survives the iOS SDK's track creation (the ObjC
    /// `RTCAudioTrack` init takes the source + track id).
    static let microphoneTrackId = "ARDAMSa0"

    /// The mic stream id the trunk uses (`"ARDAMS"`).
    static let microphoneStreamId = "ARDAMS"

    /// The APM media-constraint keys the trunk passes when
    /// creating the audio source (`MediaConstraints` mandatory):
    /// echo cancellation, automatic gain control, noise
    /// suppression (on exactly when the U-62 NS level is above
    /// NONE), and the high-pass filter (always true). These are
    /// the Java-SDK constraint names — the iOS adapter translates
    /// them into the resolved `VoiceApmConfig` plan (cycle 70),
    /// NOT into constraint strings; the keys are pinned here so
    /// the translation is checked key for key at the first
    /// engine build.
    static let apmConstraintEchoCancellation = "googEchoCancellation"
    static let apmConstraintAutoGainControl = "googAutoGainControl"
    static let apmConstraintNoiseSuppression = "googNoiseSuppression"
    static let apmConstraintHighpassFilter = "googHighpassFilter"

    /// Listen-only: when the mic permission has NOT been granted,
    /// `addMicrophoneTrack` returns without capturing and the
    /// peer connection still negotiates audio receive (the
    /// trunk's `hasMicPerm` gate). The iOS adapter mirrors the
    /// gate exactly: no mic track, no permission prompt from the
    /// engine — the app asks for the microphone, the engine
    /// only reads the answer.
    static let listenOnlyWithoutMicrophone = true

    // MARK: Audio session

    // (`AndroidWebRtcVoiceEngine.kt:135-141, 224` — `AudioManager`.)

    /// The iOS translation of the trunk's
    /// `AudioManager.MODE_IN_COMMUNICATION`: `AVAudioSession`
    /// category `.playAndRecord`, mode `.voiceChat`. The adapter
    /// saves the previous category/mode before joining and
    /// restores them on `close`, exactly as the trunk saves and
    /// restores `AudioManager.mode`. The APP owns the audio
    /// session — the adapter never sets the category by itself
    /// outside the join/close pair (see
    /// `VoiceEngineContract.audioDeviceModuleTodo`).
    static let audioSessionCategory = "playAndRecord"
    static let audioSessionMode = "voiceChat"

    // MARK: Creation order (the core's contract points 2–3)

    /// The order the core calls the peer connection in, and the
    /// order the adapter must honour: the data channel first,
    /// then the mic track, then the offer. A call out of order
    /// is a programmer error — the first engine build enforces
    /// it with a `didCreateOffer` guard, the way the trunk's
    /// `createOffer` can only run after the channel exists.
    static let creationOrder = ["createDataChannel", "addMicrophoneTrack", "createOffer"]

    // MARK: SDK versions + TODO pins

    /// The Android SDK the trunk adapter is built on
    /// (`libs.versions.toml` @ cb2c91d2). The cross-check
    /// reference for the iOS SDK choice — not a value the iOS
    /// adapter consumes.
    static let androidSdkVersion = "io.getstream:stream-webrtc-android 1.3.10"

    /// The iOS SDK version — TODO(first-engine-build): pin the
    /// vendored iOS WebRTC framework version (and its ObjC
    /// factory/ADM/APM entry points) here before freezing the
    /// adapter. No value is guessed from the web.
    static let iosSdkVersionTodo = "first-engine-build"

    /// Factory — TODO(first-engine-build): the exact factory-init
    /// call for the chosen iOS SDK version. Shape pinned from
    /// the trunk (`ensureFactory`): initialize once, before any
    /// factory exists and never while one is alive; one factory
    /// per app lifetime; the peer-connection factory is built
    /// from it with the ADM and the APM hook attached; internal
    /// tracer off (`setEnableInternalTracer(false)` on Android —
    /// the iOS equivalent is the factory options' tracer flag,
    /// pinned from the vendored SDK).
    static let factoryInitTodo = "first-engine-build"

    /// Audio device module — TODO(first-engine-build): where the
    /// ADM is chosen on iOS (the iOS SDK's audio-session route —
    /// `RTCAudioSession` — versus a custom audio device module),
    /// pinned from the vendored XCFramework. Shape pinned from
    /// the viewer + trunk: the viewer disables built-in
    /// (hardware) NS/AGC/AEC entirely and runs software APM only,
    /// with a custom capture post-processor — the iOS adapter
    /// follows that line; it never enables the hardware effects.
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
}

// MARK: - Factory lifecycle

/// The factory lifecycle the engine class must honour (the
/// trunk's `AndroidWebRtcVoiceEngine.ensureFactory` + `release`):
/// one factory per app lifetime, initialized once before any
/// peer connection exists, released idempotently when the engine
/// goes away. The factory itself is opaque here — no WebRTC type
/// exists on this VM — so the protocol vends the engine the
/// factory built, never the factory.
protocol VoiceEngineFactoryAdapter: AnyObject {
    /// Create one peer connection with the given ICE servers (URL
    /// strings — the core hands the adapter `IceServerConfig`
    /// values; the adapter maps their `urls` here at the splice).
    /// The connection is created with Unified Plan SDP,
    /// max-bundle, require RTCP mux and gather-once — see
    /// `WebRtcAdapterContract`.
    func createPeerConnection(iceServerUrls: [String]) -> VoicePeerConnectionAdapter

    /// Release the factory and its audio device module.
    /// Idempotent — a second call is a no-op, exactly as the
    /// trunk's `release()` disposes a null factory safely.
    /// Never called while a peer connection is alive.
    func release()
}

// MARK: - Audio-session save/restore

/// The audio-session save/restore the peer connection must
/// honour (the trunk's `AudioManager` mode save in
/// `AndroidPeerConnection.init` + restore in `close`): the
/// session the app had before the join is saved, the voice
/// session (`playAndRecord` / `voiceChat`) runs while joined,
/// and the saved session is restored on close — even when the
/// close is the idempotent second one (the restore runs once).
/// The app owns `AVAudioSession`; this protocol is the adapter's
/// half of that ownership — the adapter never changes the
/// session outside the join/close pair.
protocol VoiceAdapterAudioSession: AnyObject {
    /// Save the current audio session and switch to the voice
    /// session (`WebRtcAdapterContract.audioSessionCategory` /
    /// `.audioSessionMode`). Called once, when the peer
    /// connection is created.
    func beginVoiceAudioSession()

    /// Restore the saved audio session. Called once, on the
    /// first `close()` — idempotent closes do not restore twice.
    func endVoiceAudioSession()
}

// MARK: - Observer mapping (Android observer → iOS listener)

/// How the Android adapter's native observers map onto the iOS
/// adapter protocols (no code — the mapping the first engine
/// build implements, pinned so it is checked, not remembered):
///
/// `PeerConnection.Observer` → `VoicePeerListenerAdapter`:
/// - `onIceCandidate` → `onIceCandidate(sdpLine:)` — the SDP
///   line, `sdpMid` and `sdpMLineIndex` are parsed into the
///   core's `VoiceCandidate` at the splice (the trunk maps all
///   three fields; the iOS listener takes the line and the
///   adapter parses it — see `VoiceEngine.swift`).
/// - `onIceGatheringChange(COMPLETE)` → `onIceGatheringComplete()`.
/// - `onIceConnectionChange(FAILED)` → `onIceConnectionFailed()`.
/// - `onSignalingChange`, `onIceConnectionReceivingChange`,
///   `onIceCandidatesRemoved`, `onAddStream`, `onRemoveStream`,
///   `onDataChannel`, `onRenegotiationNeeded`, `onAddTrack` →
///   no-ops (the trunk implements them as `Unit`).
///
/// `DataChannel.Observer` → `VoiceDataChannelListenerAdapter`:
/// - `onStateChange` to OPEN → `onOpen()`.
/// - `onMessage` → `onMessage(text:)` — text frames only, UTF-8;
///   BINARY frames are ignored (the trunk returns early on
///   `buffer.binary`).
/// - `onBufferedAmountChange` → no-op.
///
/// Listener callbacks may arrive on ANY engine thread; the
/// adapter must never block in a callback (the core's contract
/// point 5 — the core funnels them onto its signaling scope).
///
/// `close()` ordering (the trunk's `AndroidPeerConnection.close`
/// + `AndroidDataChannel.close`): listener nulled FIRST, then
/// the data channel, then the audio track (disabled + disposed),
/// then the audio source, then the peer connection, then the
/// audio session restored — each step best-effort (a failure
/// disposes nothing else). The whole close is idempotent
/// (the trunk's `AtomicBoolean` guard — the Swift form is a
/// lock-guarded `Bool`, the `DiagnosticsLogBuffer` pattern).
enum VoiceAdapterObserverMapping {
    /// The observer-mapping note above is the pin — this enum
    /// exists so the mapping has a named home in the file, the
    /// way `VoiceEngineContract` homes the construction pins.
    static let peerObserverNoOps = [
        "onSignalingChange",
        "onIceConnectionReceivingChange",
        "onIceCandidatesRemoved",
        "onAddStream",
        "onRemoveStream",
        "onDataChannel",
        "onRenegotiationNeeded",
        "onAddTrack",
    ]
    static let dataChannelObserverNoOps = ["onBufferedAmountChange"]
}

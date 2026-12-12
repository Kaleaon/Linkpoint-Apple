// Linkpoint for iOS — SPM WebRTC voice engine adapter (U-32 + Voice Parity).
//
// Implements `VoiceEngineAdapter`, `VoiceEngineFactoryAdapter`,
// `VoicePeerConnectionAdapter`, `VoiceDataChannelAdapter`, and
// `VoiceAdapterAudioSession` backed by the prebuilt `WebRTC` Swift package
// (`stasel/WebRTC`) and bridges into `linkpoint_base.VoiceEngine`.
//
// Guardrails honoured:
// - Name collision pin (`VoiceEngine.swift:L22-L31`): no type here is named
//   `VoiceEngine`, `VoicePeerConnection`, `VoiceDataChannel`,
//   `VoicePeerListener`, or `VoiceDataChannelListener`. Core protocols are
//   always qualified as `linkpoint_base.*`.
// - Foreground-only voice: no `UIBackgroundModes` `audio`; `AVAudioSession`
//   is configured only for the join/close pair and restored on close.
// - Listen-only fallback: `addMicrophoneTrack()` never prompts for permission
//   and skips capture cleanly when microphone permission is not granted.
// - No custom C++ `webrtc::AudioProcessing::Config` bindings or `CallKit`.

import AVFoundation
import Foundation

#if canImport(WebRTC)
import WebRTC
#endif

#if canImport(linkpoint_base)
import linkpoint_base
#endif

// MARK: - Errors

enum IosWebRtcVoiceError: LocalizedError {
    case webrtcUnavailable
    case peerClosed
    case invalidCreationOrder(String)
    case offerCreationFailed(String)
    case sdpApplyFailed(String)

    var errorDescription: String? {
        switch self {
        case .webrtcUnavailable:
            return "WebRTC framework is not linked in this build."
        case .peerClosed:
            return "Voice peer connection is closed."
        case .invalidCreationOrder(let detail):
            return "Invalid WebRTC creation order: \(detail)"
        case .offerCreationFailed(let detail):
            return "Failed to create WebRTC offer: \(detail)"
        case .sdpApplyFailed(let detail):
            return "Failed to apply WebRTC session description: \(detail)"
        }
    }
}

// MARK: - AVAudioSession save/restore (VoiceAdapterAudioSession)

/// Manages `AVAudioSession` around a voice call's join/close lifecycle:
/// saves the app's previous category, mode, and options before switching to
/// `.playAndRecord` / `.voiceChat`, and restores them once on `endVoiceAudioSession()`.
final class IosVoiceAudioSession: VoiceAdapterAudioSession {
    private let lock = NSLock()
    private var active = false
    private var savedCategory: AVAudioSession.Category?
    private var savedMode: AVAudioSession.Mode?
    private var savedOptions: AVAudioSession.CategoryOptions?

    func beginVoiceAudioSession() {
        lock.lock()
        if active {
            lock.unlock()
            return
        }
        let session = AVAudioSession.sharedInstance()
        savedCategory = session.category
        savedMode = session.mode
        savedOptions = session.categoryOptions
        active = true
        lock.unlock()

        do {
            try session.setCategory(
                .playAndRecord,
                mode: .voiceChat,
                options: [.allowBluetooth, .defaultToSpeaker]
            )
            try session.setActive(true)
        } catch {
            // Best-effort: keep saved state so endVoiceAudioSession restores cleanly.
        }
    }

    func endVoiceAudioSession() {
        lock.lock()
        guard active else {
            lock.unlock()
            return
        }
        active = false
        let previousCategory = savedCategory
        let previousMode = savedMode
        let previousOptions = savedOptions
        savedCategory = nil
        savedMode = nil
        savedOptions = nil
        lock.unlock()

        let session = AVAudioSession.sharedInstance()
        if let previousCategory, let previousMode, let previousOptions {
            try? session.setCategory(previousCategory, mode: previousMode, options: previousOptions)
        }
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}

// MARK: - Weak peer box

private final class WeakPeerBox {
    weak var peer: IosWebRtcPeerConnection?
    init(_ peer: IosWebRtcPeerConnection) {
        self.peer = peer
    }
}

// MARK: - Engine (IosWebRtcVoiceEngine)

/// Prebuilt-SPM WebRTC voice engine for iOS.
/// Installed on `ViewerSession.voice.engine` in `SessionBridge` immediately
/// after `self.session` is assigned.
final class IosWebRtcVoiceEngine: NSObject, VoiceEngineAdapter, VoiceEngineFactoryAdapter {
    private static let sslLock = NSLock()
    private static var sslInitialized = false

    private let lock = NSLock()
    private var activePeers: [WeakPeerBox] = []
    private var currentSettings: VoiceProcessingSettingsValue = .default
    private var currentApmPlan: VoiceApmConfig = VoiceApmConfig.fromSettings(.default)

    #if canImport(WebRTC)
    private var factory: RTCPeerConnectionFactory?
    #endif

    /// Called on an arbitrary thread when `addMicrophoneTrack()` falls back to
    /// listen-only mode because iOS microphone permission was not granted.
    var onListenOnlyFallback: (() -> Void)?

    /// Provides a fresh audio-session save/restore coordinator per peer connection.
    private let audioSessionFactory: () -> VoiceAdapterAudioSession

    init(audioSessionFactory: @escaping () -> VoiceAdapterAudioSession = { IosVoiceAudioSession() }) {
        self.audioSessionFactory = audioSessionFactory
        super.init()
    }

    convenience init(audioSession: VoiceAdapterAudioSession) {
        self.init(audioSessionFactory: { audioSession })
    }

    deinit {
        release()
    }

    /// Returns whether iOS microphone recording permission is currently granted.
    static var hasMicrophonePermission: Bool {
        if #available(iOS 17.0, *) {
            return AVAudioApplication.shared.recordPermission == .granted
        } else {
            return AVAudioSession.sharedInstance().recordPermission == .granted
        }
    }

    #if canImport(WebRTC)
    private static func ensureSslInitialized() {
        sslLock.lock()
        defer { sslLock.unlock() }
        if !sslInitialized {
            RTCInitializeSSL()
            sslInitialized = true
        }
    }

    private func ensureFactory() -> RTCPeerConnectionFactory {
        lock.lock()
        defer { lock.unlock() }
        if let existing = factory {
            return existing
        }
        Self.ensureSslInitialized()
        let created = RTCPeerConnectionFactory()
        factory = created
        return created
    }

    /// Builds an `RTCConfiguration` honouring `WebRtcAdapterContract` and
    /// `VoiceParityPolicy.RtcConfig`: Unified Plan, max-bundle, require RTCP
    /// mux, and continual ICE gathering.
    static func makeRtcConfiguration(iceServers: [VoiceParityPolicy.IceServer]) -> RTCConfiguration {
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.bundlePolicy = .maxBundle
        config.rtcpMuxPolicy = .require
        config.continualGatheringPolicy = .gatherContinually
        config.iceServers = iceServers.compactMap { server -> RTCIceServer? in
            guard !server.urls.isEmpty else { return nil }
            if let user = server.builderUsername, let cred = server.builderCredential {
                return RTCIceServer(urlStrings: server.urls, username: user, credential: cred)
            }
            return RTCIceServer(urlStrings: server.urls)
        }
        return config
    }

    /// Builds audio-source `RTCMediaConstraints` from `VoiceParityPolicy.Processing`.
    static func makeAudioSourceConstraints(for settings: VoiceProcessingSettingsValue) -> RTCMediaConstraints {
        let clamped = settings.clamped()
        let proc = VoiceParityPolicy.Processing(
            echoCancellation: clamped.echoCancellation,
            automaticGainControl: clamped.automaticGainControl,
            noiseSuppressionLevel: clamped.noiseSuppressionLevel
        )
        let mandatory: [String: String] = [
            WebRtcAdapterContract.apmConstraintEchoCancellation: proc.echoCancellation ? "true" : "false",
            WebRtcAdapterContract.apmConstraintAutoGainControl: proc.automaticGainControl ? "true" : "false",
            WebRtcAdapterContract.apmConstraintNoiseSuppression: proc.noiseSuppressionOn ? "true" : "false",
            WebRtcAdapterContract.apmConstraintHighpassFilter: proc.highpassFilter ? "true" : "false",
        ]
        return RTCMediaConstraints(mandatoryConstraints: mandatory, optionalConstraints: nil)
    }
    #endif

    // MARK: VoiceEngineAdapter & VoiceEngineFactoryAdapter

    func createPeerConnection(iceServerUrls: [String]) -> VoicePeerConnectionAdapter {
        let servers = iceServerUrls.isEmpty
            ? []
            : [VoiceParityPolicy.IceServer(urls: iceServerUrls, username: nil, credential: nil)]
        return createPeerConnection(iceServers: servers)
    }

    func createPeerConnection(iceServers: [VoiceParityPolicy.IceServer]) -> IosWebRtcPeerConnection {
        lock.lock()
        let settings = currentSettings
        lock.unlock()

        let audioSession = audioSessionFactory()
        audioSession.beginVoiceAudioSession()

        #if canImport(WebRTC)
        let rtcFactory = ensureFactory()
        let peer = IosWebRtcPeerConnection(
            factory: rtcFactory,
            iceServers: iceServers,
            initialSettings: settings,
            audioSession: audioSession,
            onListenOnlyFallback: { [weak self] in
                self?.onListenOnlyFallback?()
            }
        )
        #else
        let peer = IosWebRtcPeerConnection(
            iceServers: iceServers,
            initialSettings: settings,
            audioSession: audioSession,
            onListenOnlyFallback: { [weak self] in
                self?.onListenOnlyFallback?()
            }
        )
        #endif

        registerPeer(peer)
        return peer
    }

    func applyVoiceProcessing(settings: VoiceProcessingSettingsValue) {
        let clamped = settings.clamped()
        let plan = VoiceApmConfig.fromSettings(clamped)
        lock.lock()
        currentSettings = clamped
        currentApmPlan = plan
        let peers = livePeersLocked()
        lock.unlock()

        for peer in peers {
            peer.replaceAudioTrack(with: clamped)
        }
    }

    func applyApmPlan(_ plan: VoiceApmConfig) {
        let nsLevel: Int
        if !plan.noiseSuppressionEnabled {
            nsLevel = VoiceProcessingSettingsValue.nsNone
        } else {
            switch plan.noiseSuppressionLevel {
            case .low: nsLevel = VoiceProcessingSettingsValue.nsLow
            case .moderate: nsLevel = VoiceProcessingSettingsValue.nsModerate
            case .high: nsLevel = VoiceProcessingSettingsValue.nsHigh
            case .veryHigh: nsLevel = VoiceProcessingSettingsValue.nsVeryHigh
            case .none: nsLevel = VoiceProcessingSettingsValue.nsNone
            }
        }
        let settings = VoiceProcessingSettingsValue(
            echoCancellation: plan.echoCancellerEnabled,
            automaticGainControl: plan.gainController2Enabled,
            noiseSuppressionLevel: nsLevel
        )
        applyVoiceProcessing(settings: settings)
    }

    /// Updates ICE servers on all live peer connections (used when provisioned
    /// TURN servers arrive before remote SDP or during ICE recovery).
    func updateIceServers(_ servers: [VoiceParityPolicy.IceServer]) {
        lock.lock()
        let peers = livePeersLocked()
        lock.unlock()
        for peer in peers {
            peer.updateIceServers(servers)
        }
    }

    /// Sets microphone enabled state across all live peer connections.
    func setAllMicrophonesEnabled(_ enabled: Bool) {
        lock.lock()
        let peers = livePeersLocked()
        lock.unlock()
        for peer in peers {
            peer.setMicrophoneEnabled(enabled)
        }
    }

    /// Foreground-only guardrail: mutes and closes all live peer connections
    /// when the iOS scene transitions to the background.
    func disconnectAllForBackground() {
        lock.lock()
        let peers = livePeersLocked()
        activePeers.removeAll()
        lock.unlock()
        for peer in peers {
            peer.setMicrophoneEnabled(false)
            peer.close()
        }
    }

    func release() {
        lock.lock()
        let peers = livePeersLocked()
        activePeers.removeAll()
        #if canImport(WebRTC)
        factory = nil
        #endif
        lock.unlock()

        for peer in peers {
            peer.close()
        }
    }

    private func registerPeer(_ peer: IosWebRtcPeerConnection) {
        lock.lock()
        activePeers = activePeers.filter { $0.peer != nil }
        activePeers.append(WeakPeerBox(peer))
        lock.unlock()
    }

    private func livePeersLocked() -> [IosWebRtcPeerConnection] {
        activePeers = activePeers.filter { $0.peer != nil }
        return activePeers.compactMap { $0.peer }
    }
}

// MARK: - Peer connection (IosWebRtcPeerConnection)

/// Wraps one `RTCPeerConnection` and enforces the `VoicePeerConnectionAdapter`
/// and `WebRtcAdapterContract` lifecycle:
/// - `createDataChannel("SLData")` (ordered, negotiated = false) before `createOffer`
/// - `addMicrophoneTrack()` (`ARDAMSa0` / `ARDAMS`) permission-gated (listen-only when denied)
/// - `updateIceServers(_:)` with `gatherContinually`
/// - Mid-session `replaceAudioTrack(with:)` per `VoiceParityPolicy.trackSwapAction`
/// - Idempotent, ordered `close()` restoring `AVAudioSession` once
final class IosWebRtcPeerConnection: NSObject, VoicePeerConnectionAdapter {
    private let lock = NSLock()
    private var isClosed = false
    private var didCreateOffer = false
    private var microphoneEnabled = VoiceParityPolicy.microphoneEnabled(
        muted: VoiceParityPolicy.initialMicrophoneMuted
    )
    private var currentSettings: VoiceProcessingSettingsValue
    private let audioSession: VoiceAdapterAudioSession
    private let onListenOnlyFallback: (() -> Void)?
    private var dataChannel: IosWebRtcDataChannel?

    private var _listener: VoicePeerListenerAdapter?
    var listener: VoicePeerListenerAdapter? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _listener
        }
        set {
            lock.lock()
            _listener = newValue
            lock.unlock()
        }
    }

    #if canImport(WebRTC)
    private let factory: RTCPeerConnectionFactory
    private var peerConnection: RTCPeerConnection?
    private var audioSource: RTCAudioSource?
    private var audioTrack: RTCAudioTrack?
    private var audioSender: RTCRtpSender?

    /// Optional callback for full candidate metadata (sdpMid / sdpMLineIndex)
    /// consumed by the `linkpoint_base` bridge wrapper.
    var onDetailedIceCandidate: ((_ sdp: String, _ sdpMid: String?, _ sdpMLineIndex: Int32) -> Void)?

    init(
        factory: RTCPeerConnectionFactory,
        iceServers: [VoiceParityPolicy.IceServer],
        initialSettings: VoiceProcessingSettingsValue,
        audioSession: VoiceAdapterAudioSession,
        onListenOnlyFallback: (() -> Void)?
    ) {
        self.factory = factory
        self.currentSettings = initialSettings.clamped()
        self.audioSession = audioSession
        self.onListenOnlyFallback = onListenOnlyFallback
        super.init()

        let config = IosWebRtcVoiceEngine.makeRtcConfiguration(iceServers: iceServers)
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        self.peerConnection = factory.peerConnection(with: config, constraints: constraints, delegate: self)
    }
    #else
    init(
        iceServers: [VoiceParityPolicy.IceServer],
        initialSettings: VoiceProcessingSettingsValue,
        audioSession: VoiceAdapterAudioSession,
        onListenOnlyFallback: (() -> Void)?
    ) {
        self.currentSettings = initialSettings.clamped()
        self.audioSession = audioSession
        self.onListenOnlyFallback = onListenOnlyFallback
        super.init()
        _ = iceServers
    }
    #endif

    deinit {
        close()
    }

    func createDataChannel(label: String) -> VoiceDataChannelAdapter {
        lock.lock()
        let closed = isClosed
        let offerStarted = didCreateOffer
        lock.unlock()

        precondition(!offerStarted, "createDataChannel must precede createOffer (WebRtcAdapterContract.creationOrder)")
        guard !closed else {
            return IosWebRtcDataChannel(rtcChannel: nil)
        }

        #if canImport(WebRTC)
        let channelLabel = label.isEmpty ? WebRtcAdapterContract.dataChannelLabel : label
        let config = RTCDataChannelConfiguration()
        config.isOrdered = WebRtcAdapterContract.dataChannelOrdered
        config.isNegotiated = WebRtcAdapterContract.dataChannelNegotiated
        let rtcChannel = peerConnection?.dataChannel(forLabel: channelLabel, configuration: config)
        let adapter = IosWebRtcDataChannel(rtcChannel: rtcChannel)
        #else
        let adapter = IosWebRtcDataChannel(rtcChannel: nil)
        #endif

        lock.lock()
        dataChannel = adapter
        lock.unlock()
        return adapter
    }

    func addMicrophoneTrack() {
        lock.lock()
        let closed = isClosed
        let settings = currentSettings
        let micEnabled = microphoneEnabled
        lock.unlock()

        guard !closed else { return }

        // Listen-only gate: never prompt from inside the engine; if mic
        // permission is not granted, skip capture and negotiate receive-only.
        guard IosWebRtcVoiceEngine.hasMicrophonePermission else {
            lock.lock()
            microphoneEnabled = false
            lock.unlock()
            onListenOnlyFallback?()
            return
        }

        #if canImport(WebRTC)
        guard let pc = peerConnection else { return }
        let constraints = IosWebRtcVoiceEngine.makeAudioSourceConstraints(for: settings)
        let source = factory.audioSource(with: constraints)
        let track = factory.audioTrack(with: source, trackId: VoiceParityPolicy.audioTrackId)
        track.isEnabled = micEnabled
        let sender = pc.add(track, streamIds: [VoiceParityPolicy.audioStreamId])

        lock.lock()
        if isClosed {
            track.isEnabled = false
            lock.unlock()
            return
        }
        audioSource = source
        audioTrack = track
        audioSender = sender
        lock.unlock()
        #endif
    }

    func createOffer() async throws -> String {
        lock.lock()
        if isClosed {
            lock.unlock()
            throw IosWebRtcVoiceError.peerClosed
        }
        didCreateOffer = true
        lock.unlock()

        #if canImport(WebRTC)
        guard let pc = peerConnection else {
            throw IosWebRtcVoiceError.peerClosed
        }
        let mandatory: [String: String] = [
            "OfferToReceiveAudio": WebRtcAdapterContract.offerToReceiveAudio ? "true" : "false",
            "OfferToReceiveVideo": WebRtcAdapterContract.offerToReceiveVideo ? "true" : "false",
        ]
        let constraints = RTCMediaConstraints(mandatoryConstraints: mandatory, optionalConstraints: nil)
        return try await withCheckedThrowingContinuation { continuation in
            pc.offer(for: constraints) { sdp, error in
                if let error {
                    continuation.resume(throwing: IosWebRtcVoiceError.offerCreationFailed(error.localizedDescription))
                } else if let sdp {
                    continuation.resume(returning: sdp.sdp)
                } else {
                    continuation.resume(throwing: IosWebRtcVoiceError.offerCreationFailed("Empty SDP offer"))
                }
            }
        }
        #else
        throw IosWebRtcVoiceError.webrtcUnavailable
        #endif
    }

    func setLocalDescription(_ sdp: String) async throws {
        lock.lock()
        let closed = isClosed
        lock.unlock()
        guard !closed else { throw IosWebRtcVoiceError.peerClosed }

        #if canImport(WebRTC)
        guard let pc = peerConnection else { throw IosWebRtcVoiceError.peerClosed }
        let desc = RTCSessionDescription(type: .offer, sdp: sdp)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(desc) { error in
                if let error {
                    continuation.resume(throwing: IosWebRtcVoiceError.sdpApplyFailed(error.localizedDescription))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
        #else
        throw IosWebRtcVoiceError.webrtcUnavailable
        #endif
    }

    func setRemoteDescription(_ sdp: String) async throws {
        lock.lock()
        let closed = isClosed
        lock.unlock()
        guard !closed else { throw IosWebRtcVoiceError.peerClosed }

        #if canImport(WebRTC)
        guard let pc = peerConnection else { throw IosWebRtcVoiceError.peerClosed }
        let desc = RTCSessionDescription(type: .answer, sdp: sdp)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(desc) { error in
                if let error {
                    continuation.resume(throwing: IosWebRtcVoiceError.sdpApplyFailed(error.localizedDescription))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
        #else
        throw IosWebRtcVoiceError.webrtcUnavailable
        #endif
    }

    func setMicrophoneEnabled(_ enabled: Bool) {
        lock.lock()
        microphoneEnabled = enabled
        #if canImport(WebRTC)
        audioTrack?.isEnabled = enabled
        #endif
        lock.unlock()
    }

    /// Applies provisioned ICE/TURN servers via `RTCPeerConnection.setConfiguration`
    /// per `VoiceParityPolicy.shouldUpdateIceServers`.
    @discardableResult
    func updateIceServers(_ servers: [VoiceParityPolicy.IceServer]) -> Bool {
        lock.lock()
        let closed = isClosed
        lock.unlock()

        guard VoiceParityPolicy.shouldUpdateIceServers(peerClosed: closed, servers: servers) else {
            return false
        }

        #if canImport(WebRTC)
        guard let pc = peerConnection else { return false }
        let config = IosWebRtcVoiceEngine.makeRtcConfiguration(iceServers: servers)
        return pc.setConfiguration(config)
        #else
        return false
        #endif
    }

    /// Swaps the active microphone `RTCAudioTrack` mid-session when APM
    /// settings change, preserving `microphoneEnabled` per
    /// `VoiceParityPolicy.trackSwapAction`.
    func replaceAudioTrack(with settings: VoiceProcessingSettingsValue) {
        let clamped = settings.clamped()
        lock.lock()
        currentSettings = clamped
        let closed = isClosed
        let micEnabled = microphoneEnabled
        #if canImport(WebRTC)
        let sender = audioSender
        let oldTrack = audioTrack
        #endif
        lock.unlock()

        #if canImport(WebRTC)
        guard !closed, let sender else {
            _ = VoiceParityPolicy.trackSwapAction(peerClosed: closed, hasSender: false, swapSucceeded: false)
            return
        }

        let constraints = IosWebRtcVoiceEngine.makeAudioSourceConstraints(for: clamped)
        let newSource = factory.audioSource(with: constraints)
        let newTrack = factory.audioTrack(with: newSource, trackId: VoiceParityPolicy.audioTrackId)
        newTrack.isEnabled = micEnabled

        sender.track = newTrack
        let swapSucceeded = (sender.track === newTrack)
        let action = VoiceParityPolicy.trackSwapAction(
            peerClosed: closed,
            hasSender: true,
            swapSucceeded: swapSucceeded
        )

        switch action {
        case .swapDisposeOld:
            oldTrack?.isEnabled = false
            lock.lock()
            audioSource = newSource
            audioTrack = newTrack
            lock.unlock()
        case .keepOldDisposeNew:
            newTrack.isEnabled = false
        case .noOpClosedOrListenOnly:
            newTrack.isEnabled = false
        }
        #else
        _ = micEnabled
        _ = VoiceParityPolicy.trackSwapAction(peerClosed: closed, hasSender: false, swapSucceeded: false)
        #endif
    }

    /// Idempotent, ordered close (`WebRtcVoiceAdapter.swift:L307-L314`):
    /// 1. Null listener first
    /// 2. Close data channel
    /// 3. Disable and release audio track
    /// 4. Release audio source
    /// 5. Close peer connection
    /// 6. Restore `AVAudioSession` once
    func close() {
        lock.lock()
        if isClosed {
            lock.unlock()
            return
        }
        isClosed = true
        _listener = nil
        let channel = dataChannel
        dataChannel = nil
        #if canImport(WebRTC)
        onDetailedIceCandidate = nil
        let track = audioTrack
        audioTrack = nil
        audioSource = nil
        audioSender = nil
        let pc = peerConnection
        peerConnection = nil
        #endif
        lock.unlock()

        channel?.close()
        #if canImport(WebRTC)
        track?.isEnabled = false
        pc?.close()
        #endif
        audioSession.endVoiceAudioSession()
    }
}

#if canImport(WebRTC)
extension IosWebRtcPeerConnection: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {
        // No-op per VoiceAdapterObserverMapping.
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        // No-op per VoiceAdapterObserverMapping.
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {
        // No-op per VoiceAdapterObserverMapping.
    }

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
        // No-op per VoiceAdapterObserverMapping.
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        if newState == .failed {
            listener?.onIceConnectionFailed()
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        if newState == .complete {
            listener?.onIceGatheringComplete()
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        if let detailed = onDetailedIceCandidate {
            detailed(candidate.sdp, candidate.sdpMid, candidate.sdpMLineIndex)
        } else {
            listener?.onIceCandidate(sdpLine: candidate.sdp)
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {
        // No-op per VoiceAdapterObserverMapping.
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        // No-op per VoiceAdapterObserverMapping.
    }
}
#endif

// MARK: - Data channel (IosWebRtcDataChannel)

/// Ordered text-only `"SLData"` channel adapter.
final class IosWebRtcDataChannel: NSObject, VoiceDataChannelAdapter {
    private let lock = NSLock()
    private var isClosed = false
    private var _listener: VoiceDataChannelListenerAdapter?

    var listener: VoiceDataChannelListenerAdapter? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _listener
        }
        set {
            lock.lock()
            _listener = newValue
            lock.unlock()
        }
    }

    #if canImport(WebRTC)
    private var rtcChannel: RTCDataChannel?

    init(rtcChannel: RTCDataChannel?) {
        self.rtcChannel = rtcChannel
        super.init()
        rtcChannel?.delegate = self
    }

    var isOpen: Bool {
        lock.lock()
        let ch = rtcChannel
        lock.unlock()
        return ch?.readyState == .open
    }

    func send(text: String) -> Bool {
        lock.lock()
        let ch = rtcChannel
        let closed = isClosed
        lock.unlock()
        guard !closed, let ch, ch.readyState == .open, let data = text.data(using: .utf8) else {
            return false
        }
        let buffer = RTCDataBuffer(data: data, isBinary: false)
        return ch.sendData(buffer)
    }

    func close() {
        lock.lock()
        if isClosed {
            lock.unlock()
            return
        }
        isClosed = true
        _listener = nil
        let ch = rtcChannel
        rtcChannel = nil
        lock.unlock()

        ch?.delegate = nil
        ch?.close()
    }
    #else
    init(rtcChannel: Any?) {
        _ = rtcChannel
        super.init()
    }

    var isOpen: Bool { false }
    func send(text: String) -> Bool { false }

    func close() {
        lock.lock()
        isClosed = true
        _listener = nil
        lock.unlock()
    }
    #endif
}

#if canImport(WebRTC)
extension IosWebRtcDataChannel: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        if dataChannel.readyState == .open {
            listener?.onOpen()
        }
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        // Text frames only per WebRtcAdapterContract — binary frames are ignored.
        guard !buffer.isBinary else { return }
        if let text = String(data: buffer.data, encoding: .utf8) {
            listener?.onMessage(text: text)
        }
    }
}
#endif

// MARK: - linkpoint_base.VoiceEngine interop bridge

#if canImport(linkpoint_base)
extension IosWebRtcVoiceEngine: linkpoint_base.VoiceEngine {
    func createPeerConnection(iceServers: [IceServerConfig]) -> any linkpoint_base.VoicePeerConnection {
        let mapped = iceServers.map { cfg in
            VoiceParityPolicy.IceServer(
                urls: cfg.urls,
                username: cfg.username,
                credential: cfg.credential
            )
        }
        let inner = createPeerConnection(iceServers: mapped)
        return IosLinkpointPeerConnectionBridge(inner: inner)
    }

    func applyVoiceProcessing(settings: VoiceProcessingSettings) {
        let value = VoiceProcessingSettingsValue(
            echoCancellation: settings.echoCancellation,
            automaticGainControl: settings.automaticGainControl,
            noiseSuppressionLevel: Int(settings.noiseSuppressionLevel)
        )
        applyVoiceProcessing(settings: value)
    }
}

/// Bridges `IosWebRtcPeerConnection` (`VoicePeerConnectionAdapter`) onto
/// `linkpoint_base.VoicePeerConnection` without colliding on property/type names.
private final class IosLinkpointPeerConnectionBridge: NSObject, linkpoint_base.VoicePeerConnection {
    private let inner: IosWebRtcPeerConnection
    private var listenerProxy: IosLinkpointPeerListenerProxy?

    var listener: (any linkpoint_base.VoicePeerListener)? {
        get { listenerProxy?.coreListener }
        set {
            if let newValue {
                let proxy = IosLinkpointPeerListenerProxy(coreListener: newValue)
                listenerProxy = proxy
                inner.listener = proxy
                #if canImport(WebRTC)
                inner.onDetailedIceCandidate = { [weak newValue] sdp, mid, mLineIndex in
                    let candidate = VoiceCandidate(
                        sdp: sdp,
                        sdpMid: mid,
                        sdpMLineIndex: mLineIndex
                    )
                    newValue?.onIceCandidate(candidate: candidate)
                }
                #endif
            } else {
                listenerProxy = nil
                inner.listener = nil
                #if canImport(WebRTC)
                inner.onDetailedIceCandidate = nil
                #endif
            }
        }
    }

    init(inner: IosWebRtcPeerConnection) {
        self.inner = inner
        super.init()
    }

    func createDataChannel(label: String) -> any linkpoint_base.VoiceDataChannel {
        let channel = inner.createDataChannel(label: label)
        return IosLinkpointDataChannelBridge(inner: channel)
    }

    func addMicrophoneTrack() {
        inner.addMicrophoneTrack()
    }

    func createOffer() async throws -> String {
        try await inner.createOffer()
    }

    func setLocalDescription(sdp: String) async throws {
        try await inner.setLocalDescription(sdp)
    }

    func setRemoteDescription(sdp: String) async throws {
        try await inner.setRemoteDescription(sdp)
    }

    func setMicrophoneEnabled(enabled: Bool) {
        inner.setMicrophoneEnabled(enabled)
    }

    func updateIceServers(iceServers: [IceServerConfig]) {
        let mapped = iceServers.map { cfg in
            VoiceParityPolicy.IceServer(
                urls: cfg.urls,
                username: cfg.username,
                credential: cfg.credential
            )
        }
        _ = inner.updateIceServers(mapped)
    }

    func close() {
        inner.close()
    }
}

private final class IosLinkpointPeerListenerProxy: VoicePeerListenerAdapter {
    weak var coreListener: (any linkpoint_base.VoicePeerListener)?

    init(coreListener: any linkpoint_base.VoicePeerListener) {
        self.coreListener = coreListener
    }

    func onIceCandidate(sdpLine: String) {
        let candidate = VoiceCandidate(sdp: sdpLine, sdpMid: nil, sdpMLineIndex: 0)
        coreListener?.onIceCandidate(candidate: candidate)
    }

    func onIceGatheringComplete() {
        coreListener?.onIceGatheringComplete()
    }

    func onIceConnectionFailed() {
        coreListener?.onIceConnectionFailed()
    }
}

private final class IosLinkpointDataChannelBridge: NSObject, linkpoint_base.VoiceDataChannel {
    private let inner: VoiceDataChannelAdapter
    private var listenerProxy: IosLinkpointDataChannelListenerProxy?

    var listener: (any linkpoint_base.VoiceDataChannelListener)? {
        get { listenerProxy?.coreListener }
        set {
            if let newValue {
                let proxy = IosLinkpointDataChannelListenerProxy(coreListener: newValue)
                listenerProxy = proxy
                inner.listener = proxy
            } else {
                listenerProxy = nil
                inner.listener = nil
            }
        }
    }

    var isOpen: Bool { inner.isOpen }

    init(inner: VoiceDataChannelAdapter) {
        self.inner = inner
        super.init()
    }

    func send(text: String) -> Bool {
        inner.send(text: text)
    }

    func close() {
        inner.close()
    }
}

private final class IosLinkpointDataChannelListenerProxy: VoiceDataChannelListenerAdapter {
    weak var coreListener: (any linkpoint_base.VoiceDataChannelListener)?

    init(coreListener: any linkpoint_base.VoiceDataChannelListener) {
        self.coreListener = coreListener
    }

    func onOpen() {
        coreListener?.onOpen()
    }

    func onMessage(text: String) {
        coreListener?.onMessage(text: text)
    }
}
#endif

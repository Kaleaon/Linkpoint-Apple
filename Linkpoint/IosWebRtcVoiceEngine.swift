// Linkpoint for iOS — concrete WebRTC voice media engine adapter (U-32).
//
// Implements `linkpoint_base.VoiceEngine`, `VoiceEngineAdapter`, and
// `VoiceEngineFactoryAdapter` over the vendored `WebRTC.xcframework`
// (pinned stasel/WebRTC 159.0.0) and `AvAudioSessionCoordinator`.
//
// Name-collision rule (`VoiceEngine.swift:L22-L31`): no type in this
// file is named `VoiceEngine`, `VoicePeerConnection`, `VoiceDataChannel`,
// `VoicePeerListener`, or `VoiceDataChannelListener`.
//
// Excluded from `LinkpointCore` in `Package.swift` so `swift test`
// stays platform-independent.

import AVFAudio
import Foundation
import linkpoint_base
import WebRTC

// MARK: - Error type

enum IosWebRtcVoiceError: LocalizedError {
    case factoryUnavailable
    case peerConnectionCreationFailed
    case dataChannelCreationFailed
    case dataChannelRequiredBeforeOffer
    case closed
    case missingOfferSdp

    var errorDescription: String? {
        switch self {
        case .factoryUnavailable:
            return "WebRTC peer-connection factory is unavailable."
        case .peerConnectionCreationFailed:
            return "Failed to create RTCPeerConnection."
        case .dataChannelCreationFailed:
            return "Failed to create ordered SLData channel."
        case .dataChannelRequiredBeforeOffer:
            return "SLData channel must be created before createOffer()."
        case .closed:
            return "Peer connection is already closed."
        case .missingOfferSdp:
            return "WebRTC offer completed without an SDP."
        }
    }
}

// MARK: - Voice engine

/// Concrete iOS WebRTC media engine installed on `ViewerSession.voice.engine`.
/// Manages one `RTCPeerConnectionFactory` per engine lifetime and vends
/// peer connections configured per `WebRtcAdapterContract`.
final class IosWebRtcVoiceEngine: NSObject, linkpoint_base.VoiceEngine, VoiceEngineAdapter, VoiceEngineFactoryAdapter {
    private static let sslInitLock = NSLock()
    private static var sslInitialized = false

    private let lock = NSLock()
    private var factory: RTCPeerConnectionFactory?
    private var activeApmPlan: VoiceApmConfig = VoiceApmConfig.fromSettings(.default)
    private let audioSession: AvAudioSessionCoordinator

    init(audioSession: AvAudioSessionCoordinator = AvAudioSessionCoordinator()) {
        self.audioSession = audioSession
        super.init()
    }

    deinit {
        release()
    }

    // MARK: - Factory lifecycle (`VoiceEngineFactoryAdapter`)

    private static func initializeSSLOnce() {
        sslInitLock.lock()
        defer { sslInitLock.unlock() }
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
        Self.initializeSSLOnce()
        // App owns AVAudioSession via AvAudioSessionCoordinator; disable
        // automatic audio-session takeover in WebRTC's ADM.
        let rtcAudio = RTCAudioSession.sharedInstance()
        rtcAudio.useManualAudio = true
        rtcAudio.isAudioEnabled = false

        // Internal tracer stays off (never calls RTCSetupInternalTracer).
        let created = RTCPeerConnectionFactory()
        factory = created
        return created
    }

    /// Idempotently releases the factory reference. Safe to call multiple times.
    func release() {
        lock.lock()
        let oldFactory = factory
        factory = nil
        lock.unlock()
        _ = oldFactory
        let rtcAudio = RTCAudioSession.sharedInstance()
        rtcAudio.isAudioEnabled = false
        audioSession.endVoiceAudioSession()
    }

    private func currentApmPlan() -> VoiceApmConfig {
        lock.lock()
        defer { lock.unlock() }
        return activeApmPlan
    }

    // MARK: - linkpoint_base.VoiceEngine

    func createPeerConnection(iceServers: [IceServerConfig]) -> any linkpoint_base.VoicePeerConnection {
        let rtcServers: [RTCIceServer] = iceServers.compactMap { server in
            let urls = server.urls
            guard !urls.isEmpty else { return nil }
            let username = (server.username?.isEmpty == false) ? server.username : nil
            let credential = (server.credential?.isEmpty == false) ? server.credential : nil
            if username != nil || credential != nil {
                return RTCIceServer(urlStrings: urls, username: username, credential: credential)
            }
            return RTCIceServer(urlStrings: urls)
        }
        let adapterPeer = makePeerConnection(rtcIceServers: rtcServers)
        return CoreVoicePeerConnectionBridge(adapter: adapterPeer)
    }

    func applyVoiceProcessing(settings: VoiceProcessingSettings) {
        let mirror = VoiceProcessingSettingsValue(
            echoCancellation: settings.echoCancellation,
            automaticGainControl: settings.automaticGainControl,
            noiseSuppressionLevel: Int(settings.noiseSuppressionLevel)
        )
        applyVoiceProcessing(settings: mirror)
    }

    // MARK: - VoiceEngineAdapter / VoiceEngineFactoryAdapter

    func createPeerConnection(iceServerUrls: [String]) -> VoicePeerConnectionAdapter {
        let rtcServers = iceServerUrls.isEmpty ? [] : [RTCIceServer(urlStrings: iceServerUrls)]
        return makePeerConnection(rtcIceServers: rtcServers)
    }

    func applyVoiceProcessing(settings: VoiceProcessingSettingsValue) {
        let plan = VoiceApmConfig.fromSettings(settings)
        applyApmPlan(plan)
    }

    func applyApmPlan(_ plan: VoiceApmConfig) {
        lock.lock()
        activeApmPlan = plan
        lock.unlock()
    }

    // MARK: - Internal peer-connection builder

    private func makePeerConnection(rtcIceServers: [RTCIceServer]) -> IosWebRtcPeerConnection {
        let activeFactory = ensureFactory()
        let config = RTCConfiguration()
        config.iceServers = rtcIceServers
        // Explicitly enforce every WebRtcAdapterContract value; never rely on SDK defaults.
        config.bundlePolicy = .maxBundle
        config.rtcpMuxPolicy = .require
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherOnce

        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        let rtcPeer = activeFactory.peerConnection(with: config, constraints: constraints, delegate: nil)
        return IosWebRtcPeerConnection(
            factory: activeFactory,
            peerConnection: rtcPeer,
            audioSession: audioSession,
            apmPlanProvider: { [weak self] in self?.currentApmPlan() ?? VoiceApmConfig.fromSettings(.default) }
        )
    }
}

// MARK: - Peer connection adapter

final class IosWebRtcPeerConnection: NSObject, VoicePeerConnectionAdapter, RTCPeerConnectionDelegate {
    private let lock = NSLock()
    private let factory: RTCPeerConnectionFactory
    private let peerConnection: RTCPeerConnection?
    private let audioSession: AvAudioSessionCoordinator
    private let apmPlanProvider: () -> VoiceApmConfig

    private var dataChannel: IosWebRtcDataChannel?
    private var audioSource: RTCAudioSource?
    private var audioTrack: RTCAudioTrack?
    private var didCreateDataChannel = false
    private var didCreateOffer = false
    private var microphoneEnabled = true
    private var isClosed = false

    weak var listener: VoicePeerListenerAdapter?
    /// Raw ICE candidate hook preserving `sdpMid` and `sdpMLineIndex` for `CoreVoicePeerConnectionBridge`.
    var onRawIceCandidate: ((_ sdp: String, _ sdpMid: String?, _ sdpMLineIndex: Int32) -> Void)?

    init(
        factory: RTCPeerConnectionFactory,
        peerConnection: RTCPeerConnection?,
        audioSession: AvAudioSessionCoordinator,
        apmPlanProvider: @escaping () -> VoiceApmConfig
    ) {
        self.factory = factory
        self.peerConnection = peerConnection
        self.audioSession = audioSession
        self.apmPlanProvider = apmPlanProvider
        super.init()

        peerConnection?.delegate = self
        audioSession.beginVoiceAudioSession()
        RTCAudioSession.sharedInstance().isAudioEnabled = true
    }

    deinit {
        close()
    }

    // MARK: - VoicePeerConnectionAdapter

    func createDataChannel(label: String) -> VoiceDataChannelAdapter {
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed, !didCreateOffer, let peerConnection else {
            return IosWebRtcDataChannel(channel: nil)
        }
        let config = RTCDataChannelConfiguration()
        config.isOrdered = WebRtcAdapterContract.dataChannelOrdered
        config.isNegotiated = WebRtcAdapterContract.dataChannelNegotiated

        let rawChannel = peerConnection.dataChannel(forLabel: label, configuration: config)
        let wrapped = IosWebRtcDataChannel(channel: rawChannel)
        dataChannel = wrapped
        didCreateDataChannel = true
        return wrapped
    }

    func addMicrophoneTrack() {
        lock.lock()
        guard !isClosed, !didCreateOffer, let peerConnection else {
            lock.unlock()
            return
        }
        // Listen-only gate (`WebRtcAdapterContract.listenOnlyWithoutMicrophone`):
        // never prompt inside the voice engine; skip mic capture when permission is not granted.
        guard audioSession.hasMicrophonePermission() else {
            lock.unlock()
            return
        }
        let plan = apmPlanProvider()
        let initialEnabled = microphoneEnabled
        lock.unlock()

        let mandatory: [String: String] = [
            WebRtcAdapterContract.apmConstraintEchoCancellation: plan.echoCancellerEnabled ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse,
            WebRtcAdapterContract.apmConstraintAutoGainControl: plan.gainController2Enabled ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse,
            WebRtcAdapterContract.apmConstraintNoiseSuppression: plan.noiseSuppressionEnabled ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse,
            WebRtcAdapterContract.apmConstraintHighpassFilter: plan.highPassFilterEnabled ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse,
        ]
        let constraints = RTCMediaConstraints(mandatoryConstraints: mandatory, optionalConstraints: nil)
        let source = factory.audioSource(with: constraints)
        let track = factory.audioTrack(with: source, trackId: WebRtcAdapterContract.microphoneTrackId)
        track.isEnabled = initialEnabled
        _ = peerConnection.add(track, streamIds: [WebRtcAdapterContract.microphoneStreamId])

        lock.lock()
        if isClosed {
            lock.unlock()
            track.isEnabled = false
            return
        }
        audioSource = source
        audioTrack = track
        lock.unlock()
    }

    func createOffer() async throws -> String {
        lock.lock()
        guard !isClosed else {
            lock.unlock()
            throw IosWebRtcVoiceError.closed
        }
        guard let peerConnection else {
            lock.unlock()
            throw IosWebRtcVoiceError.peerConnectionCreationFailed
        }
        guard didCreateDataChannel else {
            lock.unlock()
            throw IosWebRtcVoiceError.dataChannelRequiredBeforeOffer
        }
        didCreateOffer = true
        lock.unlock()

        let constraints = RTCMediaConstraints(
            mandatoryConstraints: [
                kRTCMediaConstraintsOfferToReceiveAudio: WebRtcAdapterContract.offerToReceiveAudio ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse,
                kRTCMediaConstraintsOfferToReceiveVideo: WebRtcAdapterContract.offerToReceiveVideo ? kRTCMediaConstraintsValueTrue : kRTCMediaConstraintsValueFalse,
            ],
            optionalConstraints: nil
        )

        return try await withCheckedThrowingContinuation { continuation in
            peerConnection.offer(for: constraints) { sdp, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let sdpText = sdp?.sdp {
                    continuation.resume(returning: sdpText)
                } else {
                    continuation.resume(throwing: IosWebRtcVoiceError.missingOfferSdp)
                }
            }
        }
    }

    func setLocalDescription(_ sdp: String) async throws {
        lock.lock()
        guard !isClosed else {
            lock.unlock()
            throw IosWebRtcVoiceError.closed
        }
        guard let peerConnection else {
            lock.unlock()
            throw IosWebRtcVoiceError.peerConnectionCreationFailed
        }
        lock.unlock()

        let description = RTCSessionDescription(type: .offer, sdp: sdp)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            peerConnection.setLocalDescription(description) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    func setRemoteDescription(_ sdp: String) async throws {
        lock.lock()
        guard !isClosed else {
            lock.unlock()
            throw IosWebRtcVoiceError.closed
        }
        guard let peerConnection else {
            lock.unlock()
            throw IosWebRtcVoiceError.peerConnectionCreationFailed
        }
        lock.unlock()

        let description = RTCSessionDescription(type: .answer, sdp: sdp)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            peerConnection.setRemoteDescription(description) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    func setMicrophoneEnabled(_ enabled: Bool) {
        lock.lock()
        microphoneEnabled = enabled
        let track = audioTrack
        lock.unlock()
        track?.isEnabled = enabled
    }

    /// Idempotent teardown strictly following `WebRtcVoiceAdapter.swift:L307-L314`:
    /// 1. Clear listener
    /// 2. Close data channel
    /// 3. Disable & release audio track
    /// 4. Release audio source
    /// 5. Close peer connection
    /// 6. Restore AVAudioSession
    func close() {
        lock.lock()
        guard !isClosed else {
            lock.unlock()
            return
        }
        isClosed = true

        // 1. Clear listener first
        listener = nil
        onRawIceCandidate = nil

        let channelToClose = dataChannel
        dataChannel = nil
        let trackToDisable = audioTrack
        audioTrack = nil
        let sourceToRelease = audioSource
        audioSource = nil
        lock.unlock()

        // 2. Close data channel
        channelToClose?.close()

        // 3. Disable & release audio track
        trackToDisable?.isEnabled = false

        // 4. Release audio source
        _ = sourceToRelease

        // 5. Close peer connection
        peerConnection?.delegate = nil
        peerConnection?.close()

        // 6. Restore AVAudioSession
        RTCAudioSession.sharedInstance().isAudioEnabled = false
        audioSession.endVoiceAudioSession()
    }

    // MARK: - RTCPeerConnectionDelegate (non-blocking, any engine thread)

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
        guard newState == .failed else { return }
        lock.lock()
        let currentListener = isClosed ? nil : listener
        lock.unlock()
        currentListener?.onIceConnectionFailed()
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        guard newState == .complete else { return }
        lock.lock()
        let currentListener = isClosed ? nil : listener
        lock.unlock()
        currentListener?.onIceGatheringComplete()
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        lock.lock()
        let closed = isClosed
        let rawHook = closed ? nil : onRawIceCandidate
        let currentListener = closed ? nil : listener
        lock.unlock()
        if let rawHook {
            rawHook(candidate.sdp, candidate.sdpMid, candidate.sdpMLineIndex)
        } else {
            currentListener?.onIceCandidate(sdpLine: candidate.sdp)
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {
        // No-op per VoiceAdapterObserverMapping.
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        // No-op per VoiceAdapterObserverMapping.
    }
}

// MARK: - Data channel adapter

final class IosWebRtcDataChannel: NSObject, VoiceDataChannelAdapter, RTCDataChannelDelegate {
    private let lock = NSLock()
    private let channel: RTCDataChannel?
    private var isClosed = false

    weak var listener: VoiceDataChannelListenerAdapter?

    init(channel: RTCDataChannel?) {
        self.channel = channel
        super.init()
        channel?.delegate = self
    }

    deinit {
        close()
    }

    var isOpen: Bool {
        lock.lock()
        let closed = isClosed
        lock.unlock()
        guard !closed, let channel else { return false }
        return channel.readyState == .open
    }

    func send(text: String) -> Bool {
        guard isOpen, let channel, let data = text.data(using: .utf8) else {
            return false
        }
        return channel.sendData(RTCDataBuffer(data: data, isBinary: false))
    }

    func close() {
        lock.lock()
        guard !isClosed else {
            lock.unlock()
            return
        }
        isClosed = true
        listener = nil
        lock.unlock()

        channel?.delegate = nil
        channel?.close()
    }

    // MARK: - RTCDataChannelDelegate

    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        guard dataChannel.readyState == .open else { return }
        lock.lock()
        let currentListener = isClosed ? nil : listener
        lock.unlock()
        currentListener?.onOpen()
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        // Text frames only (UTF-8); binary frames are ignored per VoiceAdapterObserverMapping.
        guard !buffer.isBinary, let text = String(data: buffer.data, encoding: .utf8) else {
            return
        }
        lock.lock()
        let currentListener = isClosed ? nil : listener
        lock.unlock()
        currentListener?.onMessage(text: text)
    }
}

// MARK: - linkpoint_base protocol bridges (avoids `listener` property collision)

private final class CoreVoicePeerConnectionBridge: NSObject, linkpoint_base.VoicePeerConnection, VoicePeerListenerAdapter {
    private let adapter: IosWebRtcPeerConnection
    private let lock = NSLock()
    private var _listener: (any linkpoint_base.VoicePeerListener)?

    var listener: (any linkpoint_base.VoicePeerListener)? {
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

    init(adapter: IosWebRtcPeerConnection) {
        self.adapter = adapter
        super.init()
        adapter.listener = self
        adapter.onRawIceCandidate = { [weak self] sdp, sdpMid, sdpMLineIndex in
            guard let self else { return }
            self.listener?.onIceCandidate(
                candidate: VoiceCandidate(
                    candidate: sdp,
                    sdpMid: sdpMid,
                    sdpMLineIndex: sdpMLineIndex
                )
            )
        }
    }

    func createDataChannel(label: String) -> any linkpoint_base.VoiceDataChannel {
        let adapterChannel = adapter.createDataChannel(label: label)
        return CoreVoiceDataChannelBridge(adapter: adapterChannel)
    }

    func addMicrophoneTrack() {
        adapter.addMicrophoneTrack()
    }

    func createOffer() async throws -> String {
        try await adapter.createOffer()
    }

    func setLocalDescription(sdp: String) async throws {
        try await adapter.setLocalDescription(sdp)
    }

    func setRemoteDescription(sdp: String) async throws {
        try await adapter.setRemoteDescription(sdp)
    }

    func setMicrophoneEnabled(enabled: Bool) {
        adapter.setMicrophoneEnabled(enabled)
    }

    func close() {
        listener = nil
        adapter.close()
    }

    // MARK: - VoicePeerListenerAdapter -> linkpoint_base.VoicePeerListener

    func onIceCandidate(sdpLine: String) {
        listener?.onIceCandidate(
            candidate: VoiceCandidate(candidate: sdpLine, sdpMid: nil, sdpMLineIndex: 0)
        )
    }

    func onIceGatheringComplete() {
        listener?.onIceGatheringComplete()
    }

    func onIceConnectionFailed() {
        listener?.onIceConnectionFailed()
    }
}

private final class CoreVoiceDataChannelBridge: NSObject, linkpoint_base.VoiceDataChannel, VoiceDataChannelListenerAdapter {
    private let adapter: VoiceDataChannelAdapter
    private let lock = NSLock()
    private var _listener: (any linkpoint_base.VoiceDataChannelListener)?

    var listener: (any linkpoint_base.VoiceDataChannelListener)? {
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

    init(adapter: VoiceDataChannelAdapter) {
        self.adapter = adapter
        super.init()
        adapter.listener = self
    }

    var isOpen: Bool {
        adapter.isOpen
    }

    func send(text: String) -> Bool {
        adapter.send(text: text)
    }

    func close() {
        listener = nil
        adapter.close()
    }

    // MARK: - VoiceDataChannelListenerAdapter -> linkpoint_base.VoiceDataChannelListener

    func onOpen() {
        listener?.onOpen()
    }

    func onMessage(text: String) {
        listener?.onMessage(text: text)
    }
}

// Linkpoint for iOS — SwiftPM WebRTC voice engine implementation
// (stasel/WebRTC 159.0.0, foreground-only spatial voice).
//
// Conforms to `linkpoint_base.VoiceEngine` and vends the `...Adapter`
// protocols from `VoiceEngine.swift` / `WebRtcVoiceAdapter.swift` inward
// without colliding with Kotlin/Native exported symbols.
//
// Excluded from pure-Swift `Package.swift` `LinkpointCore` (just like
// `SessionBridge.swift`) so `swift test` on macOS requires no binary
// WebRTC artifacts; compiled in `Linkpoint.xcodeproj` for `ios-arm64`,
// `ios-arm64-simulator`, `macos-x86_64_arm64`, `xros-arm64`, and
// `xros-arm64-simulator`.

import Foundation

#if canImport(WebRTC) && canImport(AVFoundation) && canImport(linkpoint_base)
    import AVFoundation
    import linkpoint_base
    import WebRTC

    // MARK: - Errors

    enum IosWebRtcVoiceError: LocalizedError {
        case peerConnectionCreationFailed
        case dataChannelCreationFailed
        case dataChannelRequiredBeforeOffer
        case peerConnectionClosed
        case emptyOfferSdp

        var errorDescription: String? {
            switch self {
            case .peerConnectionCreationFailed:
                return "Failed to create WebRTC peer connection."
            case .dataChannelCreationFailed:
                return "Failed to create SLData WebRTC data channel."
            case .dataChannelRequiredBeforeOffer:
                return "SLData data channel must be created before createOffer."
            case .peerConnectionClosed:
                return "WebRTC peer connection is already closed."
            case .emptyOfferSdp:
                return "WebRTC produced an empty offer SDP."
            }
        }
    }

    // MARK: - Ordered "SLData" data channel adapter

    final class IosWebRtcDataChannelAdapter: NSObject, VoiceDataChannelAdapter, RTCDataChannelDelegate {
        private let channel: RTCDataChannel
        private let lock = NSLock()
        private var closed = false
        private var _listener: VoiceDataChannelListenerAdapter?
        private var _coreListener: linkpoint_base.VoiceDataChannelListener?

        var listener: VoiceDataChannelListenerAdapter? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return _listener
            }
            set {
                lock.lock()
                _listener = closed ? nil : newValue
                lock.unlock()
            }
        }

        var coreListener: linkpoint_base.VoiceDataChannelListener? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return _coreListener
            }
            set {
                lock.lock()
                _coreListener = closed ? nil : newValue
                lock.unlock()
            }
        }

        init(channel: RTCDataChannel) {
            self.channel = channel
            super.init()
            channel.delegate = self
        }

        var isOpen: Bool {
            lock.lock()
            let isClosed = closed
            lock.unlock()
            return !isClosed && channel.readyState == .open
        }

        func send(text: String) -> Bool {
            guard isOpen, let data = text.data(using: .utf8) else { return false }
            let buffer = RTCDataBuffer(data: data, isBinary: false)
            return channel.sendData(buffer)
        }

        func close() {
            lock.lock()
            if closed {
                lock.unlock()
                return
            }
            closed = true
            _listener = nil
            _coreListener = nil
            lock.unlock()

            channel.delegate = nil
            channel.close()
        }

        // MARK: RTCDataChannelDelegate (never block)

        func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
            guard dataChannel.readyState == .open else { return }
            lock.lock()
            let adapterListener = _listener
            let core = _coreListener
            lock.unlock()
            adapterListener?.onOpen()
            core?.onOpen()
        }

        func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
            guard !buffer.isBinary, let text = String(data: buffer.data, encoding: .utf8) else {
                return
            }
            lock.lock()
            let adapterListener = _listener
            let core = _coreListener
            lock.unlock()
            adapterListener?.onMessage(text: text)
            core?.onMessage(text: text)
        }

        func dataChannel(_ dataChannel: RTCDataChannel, didChangeBufferedAmount amount: UInt64) {
            // Intentional no-op (VoiceAdapterObserverMapping.dataChannelObserverNoOps).
        }
    }

    // MARK: - Core bridge wrapper for VoiceDataChannel

    final class IosWebRtcCoreDataChannel: NSObject, linkpoint_base.VoiceDataChannel {
        let adapter: IosWebRtcDataChannelAdapter

        init(adapter: IosWebRtcDataChannelAdapter) {
            self.adapter = adapter
            super.init()
        }

        var listener: linkpoint_base.VoiceDataChannelListener? {
            get { adapter.coreListener }
            set { adapter.coreListener = newValue }
        }

        var isOpen: Bool {
            adapter.isOpen
        }

        func send(text: String) -> Bool {
            adapter.send(text: text)
        }

        func close() {
            adapter.close()
        }
    }

    // MARK: - WebRTC peer connection adapter

    final class IosWebRtcPeerConnectionAdapter: NSObject, VoicePeerConnectionAdapter, RTCPeerConnectionDelegate {
        private let factory: RTCPeerConnectionFactory
        private let peerConnection: RTCPeerConnection
        private let audioSession: VoiceAdapterAudioSession
        private let cachedIceServersProvider: () -> [VoiceParityPolicy.IceServer]
        private let onListenOnlyFallback: (() -> Void)?
        private let lock = NSLock()

        private var closed = false
        private var didCreateDataChannel = false
        private var didCreateOffer = false
        private var appliedCachedIceBeforeRemote = false
        private var microphoneEnabled = true
        private var currentProcessingSettings: VoiceProcessingSettingsValue
        private var remoteOutputGain: Double = 1.0
        private var remoteOutputMuted: Bool = false

        private var _listener: VoicePeerListenerAdapter?
        private var _coreListener: linkpoint_base.VoicePeerListener?
        private var dataChannel: IosWebRtcDataChannelAdapter?
        private var audioSource: RTCAudioSource?
        private var audioTrack: RTCAudioTrack?
        private var audioSender: RTCRtpSender?
        private var remoteAudioTracks: [String: RTCAudioTrack] = [:]

        var listener: VoicePeerListenerAdapter? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return _listener
            }
            set {
                lock.lock()
                _listener = closed ? nil : newValue
                lock.unlock()
            }
        }

        var coreListener: linkpoint_base.VoicePeerListener? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return _coreListener
            }
            set {
                lock.lock()
                _coreListener = closed ? nil : newValue
                lock.unlock()
            }
        }

        init(
            factory: RTCPeerConnectionFactory,
            iceServers: [VoiceParityPolicy.IceServer],
            processingSettings: VoiceProcessingSettingsValue,
            audioSession: VoiceAdapterAudioSession,
            cachedIceServersProvider: @escaping () -> [VoiceParityPolicy.IceServer],
            onListenOnlyFallback: (() -> Void)? = nil,
            remoteOutputGain: Double = 1.0,
            remoteOutputMuted: Bool = false
        ) throws {
            self.factory = factory
            self.currentProcessingSettings = processingSettings
            self.audioSession = audioSession
            self.cachedIceServersProvider = cachedIceServersProvider
            self.onListenOnlyFallback = onListenOnlyFallback
            let clampedGain = SoundAudioSettings.clampRemoteOutputGain(remoteOutputGain)
            self.remoteOutputGain = remoteOutputMuted ? 0.0 : clampedGain
            self.remoteOutputMuted = remoteOutputMuted

            let config = Self.makeConfiguration(iceServers: iceServers)
            let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
            guard let pc = factory.peerConnection(with: config, constraints: constraints, delegate: nil) else {
                throw IosWebRtcVoiceError.peerConnectionCreationFailed
            }
            self.peerConnection = pc
            super.init()
            pc.delegate = self
            audioSession.beginVoiceAudioSession()
        }

        static func makeConfiguration(iceServers: [VoiceParityPolicy.IceServer]) -> RTCConfiguration {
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

        func createDataChannel(label: String) -> VoiceDataChannelAdapter {
            createDataChannelAdapter(label: label)
        }

        func createDataChannelAdapter(label: String) -> IosWebRtcDataChannelAdapter {
            lock.lock()
            precondition(!didCreateOffer, "createDataChannel(\(label)) must precede createOffer")
            lock.unlock()

            let dcConfig = RTCDataChannelConfiguration()
            dcConfig.isOrdered = WebRtcAdapterContract.dataChannelOrdered
            dcConfig.isNegotiated = WebRtcAdapterContract.dataChannelNegotiated

            guard let rtcChannel = peerConnection.dataChannel(forLabel: label, configuration: dcConfig) else {
                preconditionFailure("WebRTC failed to create ordered data channel '\(label)'")
            }
            let adapter = IosWebRtcDataChannelAdapter(channel: rtcChannel)
            lock.lock()
            dataChannel = adapter
            didCreateDataChannel = true
            lock.unlock()
            return adapter
        }

        func addMicrophoneTrack() {
            lock.lock()
            if closed || didCreateOffer || audioSender != nil {
                lock.unlock()
                return
            }
            let settings = currentProcessingSettings
            let micEnabled = microphoneEnabled
            lock.unlock()

            // Listen-only gate: never prompt from the engine; skip mic capture
            // when record permission has not been granted so receive-only audio
            // still negotiates cleanly.
            guard IosWebRtcVoiceEngine.hasMicrophonePermission else {
                onListenOnlyFallback?()
                return
            }

            let mandatory = VoiceProcessingConstraintMapper.audioSourceConstraints(for: settings)
            let constraints = RTCMediaConstraints(mandatoryConstraints: mandatory, optionalConstraints: nil)
            let source = factory.audioSource(with: constraints)
            let track = factory.audioTrack(with: source, trackId: WebRtcAdapterContract.microphoneTrackId)
            track.isEnabled = micEnabled

            guard let sender = peerConnection.add(track, streamIds: [WebRtcAdapterContract.microphoneStreamId]) else {
                track.isEnabled = false
                return
            }

            lock.lock()
            if closed {
                lock.unlock()
                track.isEnabled = false
                return
            }
            audioSource = source
            audioTrack = track
            audioSender = sender
            lock.unlock()
        }

        func restartIce() {
            lock.lock()
            let isClosed = closed
            lock.unlock()
            guard !isClosed else { return }
            peerConnection.restartIce()
        }

        func createOffer() async throws -> String {
            try await createOffer(iceRestart: false)
        }

        func createOffer(iceRestart: Bool) async throws -> String {
            lock.lock()
            guard !closed else {
                lock.unlock()
                throw IosWebRtcVoiceError.peerConnectionClosed
            }
            if !iceRestart {
                guard didCreateDataChannel else {
                    lock.unlock()
                    throw IosWebRtcVoiceError.dataChannelRequiredBeforeOffer
                }
                didCreateOffer = true
            }
            lock.unlock()

            if iceRestart {
                peerConnection.restartIce()
            }

            let constraints = RTCMediaConstraints(
                mandatoryConstraints: VoiceProcessingConstraintMapper.offerConstraints(iceRestart: iceRestart),
                optionalConstraints: nil
            )
            return try await withCheckedThrowingContinuation { continuation in
                peerConnection.offer(for: constraints) { sdp, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let sdpString = sdp?.sdp, !sdpString.isEmpty {
                        continuation.resume(returning: sdpString)
                    } else {
                        continuation.resume(throwing: IosWebRtcVoiceError.emptyOfferSdp)
                    }
                }
            }
        }

        func setLocalDescription(_ sdp: String) async throws {
            lock.lock()
            let isClosed = closed
            lock.unlock()
            guard !isClosed else { throw IosWebRtcVoiceError.peerConnectionClosed }

            let desc = RTCSessionDescription(type: .offer, sdp: sdp)
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                peerConnection.setLocalDescription(desc) { error in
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
            let isClosed = closed
            let shouldCheckCached = !appliedCachedIceBeforeRemote
            lock.unlock()
            guard !isClosed else { throw IosWebRtcVoiceError.peerConnectionClosed }

            // Apply cached provisioned TURN/ICE servers via updateIceServers
            // BEFORE applying the remote answer SDP (VoiceParityPolicy).
            if shouldCheckCached {
                let cached = cachedIceServersProvider()
                if !cached.isEmpty {
                    _ = updateIceServers(cached)
                }
                lock.lock()
                appliedCachedIceBeforeRemote = true
                lock.unlock()
            }

            let desc = RTCSessionDescription(type: .answer, sdp: sdp)
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                peerConnection.setRemoteDescription(desc) { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: ())
                    }
                }
            }
        }

        @discardableResult
        func updateIceServers(_ servers: [VoiceParityPolicy.IceServer]) -> Bool {
            lock.lock()
            let isClosed = closed
            lock.unlock()
            guard VoiceParityPolicy.shouldUpdateIceServers(peerClosed: isClosed, servers: servers) else {
                return false
            }
            let config = Self.makeConfiguration(iceServers: servers)
            return peerConnection.setConfiguration(config)
        }

        func setMicrophoneEnabled(_ enabled: Bool) {
            lock.lock()
            microphoneEnabled = enabled
            let track = closed ? nil : audioTrack
            lock.unlock()
            track?.isEnabled = enabled
        }

        func setRemoteOutputGain(_ gain: Double, muted: Bool) {
            let clampedGain = SoundAudioSettings.clampRemoteOutputGain(gain)
            let effectiveGain = muted ? 0.0 : clampedGain
            lock.lock()
            remoteOutputGain = effectiveGain
            remoteOutputMuted = muted
            let isClosed = closed
            let tracked = Array(remoteAudioTracks.values)
            lock.unlock()
            guard !isClosed else { return }
            applyRemoteOutputGain(effectiveGain, muted: muted, trackedTracks: tracked)
        }

        private func applyRemoteOutputGain(
            _ gain: Double,
            muted: Bool,
            trackedTracks: [RTCAudioTrack]
        ) {
            var tracksById: [String: RTCAudioTrack] = [:]
            for track in trackedTracks {
                tracksById[track.trackId] = track
            }
            for receiver in peerConnection.receivers {
                if let audioTrack = receiver.track as? RTCAudioTrack {
                    tracksById[audioTrack.trackId] = audioTrack
                }
            }
            for track in tracksById.values {
                track.source.volume = gain
                track.isEnabled = !muted
            }
        }

        private func trackRemoteAudioTracks(_ tracks: [RTCAudioTrack]) {
            guard !tracks.isEmpty else { return }
            lock.lock()
            guard !closed else {
                lock.unlock()
                return
            }
            for track in tracks {
                remoteAudioTracks[track.trackId] = track
            }
            let gain = remoteOutputGain
            let muted = remoteOutputMuted
            lock.unlock()

            for track in tracks {
                track.source.volume = gain
                track.isEnabled = !muted
            }
        }

        private func removeRemoteAudioTracks(_ tracks: [RTCAudioTrack]) {
            guard !tracks.isEmpty else { return }
            lock.lock()
            for track in tracks {
                remoteAudioTracks.removeValue(forKey: track.trackId)
            }
            lock.unlock()
        }

        @discardableResult
        func swapMicrophoneTrack(settings: VoiceProcessingSettingsValue) -> Bool {
            lock.lock()
            currentProcessingSettings = settings.clamped()
            let isClosed = closed
            let sender = audioSender
            let micEnabled = microphoneEnabled
            lock.unlock()

            let preCheck = VoiceParityPolicy.trackSwapAction(
                peerClosed: isClosed,
                hasSender: sender != nil,
                swapSucceeded: true
            )
            guard preCheck != .noOpClosedOrListenOnly, let sender else {
                return false
            }

            let mandatory = VoiceProcessingConstraintMapper.audioSourceConstraints(for: settings)
            let constraints = RTCMediaConstraints(mandatoryConstraints: mandatory, optionalConstraints: nil)
            let newSource = factory.audioSource(with: constraints)
            let newTrack = factory.audioTrack(with: newSource, trackId: WebRtcAdapterContract.microphoneTrackId)
            newTrack.isEnabled = micEnabled

            sender.track = newTrack
            let swapped = (sender.track === newTrack)
            let action = VoiceParityPolicy.trackSwapAction(
                peerClosed: isClosed,
                hasSender: true,
                swapSucceeded: swapped
            )
            switch action {
            case .swapDisposeOld:
                lock.lock()
                let oldTrack = audioTrack
                audioSource = newSource
                audioTrack = newTrack
                lock.unlock()
                oldTrack?.isEnabled = false
                return true
            case .keepOldDisposeNew, .noOpClosedOrListenOnly:
                newTrack.isEnabled = false
                return false
            }
        }

        /// Best-effort idempotent teardown order (WebRtcVoiceAdapter.swift:307-314):
        /// 1. listener nulled FIRST
        /// 2. data channel closed
        /// 3. audio track disabled & released
        /// 4. audio source released
        /// 5. peer connection closed
        /// 6. AVAudioSession restored once
        func close() {
            lock.lock()
            if closed {
                lock.unlock()
                return
            }
            closed = true
            // 1. Listener nulled FIRST.
            _listener = nil
            _coreListener = nil
            let channelToClose = dataChannel
            let trackToClose = audioTrack
            dataChannel = nil
            audioTrack = nil
            audioSource = nil
            audioSender = nil
            remoteAudioTracks.removeAll()
            lock.unlock()

            // 2. Data channel.
            channelToClose?.close()
            // 3. Audio track disabled + released.
            trackToClose?.isEnabled = false
            // 4. Audio source already released above.
            // 5. Peer connection.
            peerConnection.delegate = nil
            peerConnection.close()
            // 6. Audio session restored once.
            audioSession.endVoiceAudioSession()
        }

        // MARK: RTCPeerConnectionDelegate (never block)

        func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
            lock.lock()
            let adapterListener = _listener
            let core = _coreListener
            lock.unlock()
            adapterListener?.onIceCandidate(sdpLine: candidate.sdp)
            if let core {
                let voiceCandidate = linkpoint_base.VoiceCandidate(
                    candidate: candidate.sdp,
                    sdpMid: candidate.sdpMid,
                    sdpMLineIndex: Int32(candidate.sdpMLineIndex)
                )
                core.onIceCandidate(candidate: voiceCandidate)
            }
        }

        func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
            guard newState == .complete else { return }
            lock.lock()
            let adapterListener = _listener
            let core = _coreListener
            lock.unlock()
            adapterListener?.onIceGatheringComplete()
            core?.onIceGatheringComplete()
        }

        func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
            lock.lock()
            let adapterListener = _listener
            let core = _coreListener
            lock.unlock()
            switch newState {
            case .failed:
                adapterListener?.onIceConnectionFailed()
                core?.onIceConnectionFailed()
            case .disconnected:
                adapterListener?.onIceConnectionDisconnected()
                core?.onIceConnectionDisconnected()
            case .connected, .completed:
                adapterListener?.onIceConnectionConnected()
                core?.onIceConnectionConnected()
            default:
                break
            }
        }

        func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
            trackRemoteAudioTracks(stream.audioTracks)
        }

        func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {
            removeRemoteAudioTracks(stream.audioTracks)
        }

        func peerConnection(
            _ peerConnection: RTCPeerConnection,
            didAdd rtpReceiver: RTCRtpReceiver,
            streams mediaStreams: [RTCMediaStream]
        ) {
            var tracks: [RTCAudioTrack] = []
            if let audioTrack = rtpReceiver.track as? RTCAudioTrack {
                tracks.append(audioTrack)
            }
            for stream in mediaStreams {
                tracks.append(contentsOf: stream.audioTracks)
            }
            trackRemoteAudioTracks(tracks)
        }

        func peerConnection(_ peerConnection: RTCPeerConnection, didRemove rtpReceiver: RTCRtpReceiver) {
            if let audioTrack = rtpReceiver.track as? RTCAudioTrack {
                removeRemoteAudioTracks([audioTrack])
            }
        }

        // Intentional no-ops (VoiceAdapterObserverMapping.peerObserverNoOps).
        func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
        func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
        func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
        func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
    }

    // MARK: - Core bridge wrapper for VoicePeerConnection

    final class IosWebRtcCorePeerConnection: NSObject, linkpoint_base.VoicePeerConnection {
        let adapter: IosWebRtcPeerConnectionAdapter

        init(adapter: IosWebRtcPeerConnectionAdapter) {
            self.adapter = adapter
            super.init()
        }

        var listener: linkpoint_base.VoicePeerListener? {
            get { adapter.coreListener }
            set { adapter.coreListener = newValue }
        }

        func createDataChannel(label: String) -> any linkpoint_base.VoiceDataChannel {
            let dcAdapter = adapter.createDataChannelAdapter(label: label)
            return IosWebRtcCoreDataChannel(adapter: dcAdapter)
        }

        func addMicrophoneTrack() {
            adapter.addMicrophoneTrack()
        }

        func createOffer() async throws -> String {
            try await adapter.createOffer()
        }

        func restartIce() {
            adapter.restartIce()
        }

        func createOffer(iceRestart: Bool) async throws -> String {
            try await adapter.createOffer(iceRestart: iceRestart)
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
            adapter.close()
        }
    }

    // MARK: - One-factory-per-lifetime holder

    final class IosWebRtcEngineFactory {
        private static let initializeSslOnce: Void = {
            RTCInitializeSSL()
        }()

        private let lock = NSLock()
        private var factory: RTCPeerConnectionFactory?

        func ensureFactory() -> RTCPeerConnectionFactory {
            _ = Self.initializeSslOnce
            lock.lock()
            defer { lock.unlock() }
            if let existing = factory {
                return existing
            }
            #if os(iOS) || os(visionOS) || targetEnvironment(macCatalyst)
                // App owns AVAudioSession via AvAudioSessionCoordinator; disable
                // automatic audio-session takeover in WebRTC's ADM.
                // RTCAudioSession does not exist in the native-macOS
                // WebRTC slice.
                let rtcAudio = RTCAudioSession.sharedInstance()
                rtcAudio.useManualAudio = true
                rtcAudio.isAudioEnabled = true
            #endif
            let created = RTCPeerConnectionFactory()
            factory = created
            return created
        }

        func release() {
            lock.lock()
            factory = nil
            lock.unlock()
        }
    }

    // MARK: - Concrete iOS WebRTC Voice Engine

    /// Concrete iOS WebRTC voice engine installed on `ViewerSession.voice.engine`.
    /// Conforms to `linkpoint_base.VoiceEngine` and `VoiceEngineAdapter` /
    /// `VoiceEngineFactoryAdapter`.
    final class IosWebRtcVoiceEngine: NSObject, VoiceEngineAdapter, VoiceEngineFactoryAdapter, linkpoint_base.VoiceEngine {
        private final class WeakPeerBox {
            weak var peer: IosWebRtcPeerConnectionAdapter?
            init(_ peer: IosWebRtcPeerConnectionAdapter) {
                self.peer = peer
            }
        }

        private let factoryHolder: IosWebRtcEngineFactory
        private let audioSessionProvider: () -> VoiceAdapterAudioSession
        private let lock = NSLock()

        private var processingSettings: VoiceProcessingSettingsValue = .default
        private var remoteOutputGain: Double = 1.0
        private var remoteOutputMuted: Bool = false
        private var cachedProvisionedIceServers: [VoiceParityPolicy.IceServer] = []
        /// One-shot initial ICE override from `beginJoin` (c639): consumed
        /// by the next peer construction, then cleared.
        private var initialIceServersOverride: [VoiceParityPolicy.IceServer] = []
        private var activePeers: [WeakPeerBox] = []
        private var _onListenOnlyFallback: (() -> Void)?

        /// Whether iOS microphone capture permission has been granted.
        static var hasMicrophonePermission: Bool {
            AVAudioApplication.shared.recordPermission == .granted
        }

        /// Invoked when `addMicrophoneTrack()` falls back to listen-only mode
        /// because microphone capture permission was not granted.
        var onListenOnlyFallback: (() -> Void)? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return _onListenOnlyFallback
            }
            set {
                lock.lock()
                _onListenOnlyFallback = newValue
                lock.unlock()
            }
        }

        init(
            factoryHolder: IosWebRtcEngineFactory = IosWebRtcEngineFactory(),
            audioSessionProvider: @escaping () -> VoiceAdapterAudioSession = { AvAudioSessionCoordinator() }
        ) {
            self.factoryHolder = factoryHolder
            self.audioSessionProvider = audioSessionProvider
            super.init()
        }

        convenience init(audioSession: VoiceAdapterAudioSession) {
            self.init(audioSessionProvider: { audioSession })
        }

        // MARK: - VoiceEngineAdapter / VoiceEngineFactoryAdapter

        func createPeerConnection(iceServerUrls: [String]) -> VoicePeerConnectionAdapter {
            let defaults = iceServerUrls.map {
                VoiceParityPolicy.IceServer(urls: [$0], username: nil, credential: nil)
            }
            return makePeerAdapter(gridDefaults: defaults)
        }

        func applyVoiceProcessing(settings: VoiceProcessingSettingsValue) {
            let clamped = settings.clamped()
            lock.lock()
            processingSettings = clamped
            activePeers.removeAll { $0.peer == nil }
            let livePeers = activePeers.compactMap { $0.peer }
            lock.unlock()

            for peer in livePeers {
                _ = peer.swapMicrophoneTrack(settings: clamped)
            }
        }

        func applyApmPlan(_ plan: VoiceApmConfig) {
            let level: Int
            if !plan.noiseSuppressionEnabled {
                level = VoiceProcessingSettingsValue.nsNone
            } else {
                switch plan.noiseSuppressionLevel {
                case .low: level = VoiceProcessingSettingsValue.nsLow
                case .moderate: level = VoiceProcessingSettingsValue.nsModerate
                case .high: level = VoiceProcessingSettingsValue.nsHigh
                case .veryHigh, .none: level = VoiceProcessingSettingsValue.nsVeryHigh
                }
            }
            applyVoiceProcessing(settings: VoiceProcessingSettingsValue(
                echoCancellation: plan.echoCancellerEnabled,
                automaticGainControl: plan.gainController2Enabled,
                noiseSuppressionLevel: level
            ))
        }

        func releaseFactory() {
            closeActivePeerConnections()
            clearCachedIceServers()
            factoryHolder.release()
        }

        // MARK: - linkpoint_base.VoiceEngine

        func createPeerConnection(iceServers: [linkpoint_base.IceServerConfig]) -> any linkpoint_base.VoicePeerConnection {
            let mapped = iceServers.map {
                VoiceParityPolicy.IceServer(
                    urls: $0.urls,
                    username: $0.username,
                    credential: $0.credential
                )
            }
            let adapter = makePeerAdapter(gridDefaults: mapped)
            return IosWebRtcCorePeerConnection(adapter: adapter)
        }

        func applyVoiceProcessing(settings: linkpoint_base.VoiceProcessingSettings) {
            let value = VoiceProcessingSettingsValue(
                echoCancellation: settings.echoCancellation,
                automaticGainControl: settings.automaticGainControl,
                noiseSuppressionLevel: Int(settings.noiseSuppressionLevel)
            )
            applyVoiceProcessing(settings: value)
        }

        // MARK: - TURN/ICE cache & teardown helpers

        func cacheProvisionedIceServers(_ servers: [VoiceParityPolicy.IceServer]) {
            let action = VoiceParityPolicy.provisionedIceAction(servers: servers)
            guard action.cache else { return }
            lock.lock()
            cachedProvisionedIceServers = servers
            activePeers.removeAll { $0.peer == nil }
            let livePeers = activePeers.compactMap { $0.peer }
            lock.unlock()

            if action.updateBeforeRemote {
                for peer in livePeers {
                    _ = peer.updateIceServers(servers)
                }
            }
        }

        func clearCachedIceServers() {
            lock.lock()
            cachedProvisionedIceServers = []
            lock.unlock()
        }

        func closeActivePeerConnections() {
            lock.lock()
            let livePeers = activePeers.compactMap { $0.peer }
            activePeers.removeAll()
            lock.unlock()

            for peer in livePeers {
                peer.close()
            }
        }

        func setAllMicrophonesEnabled(_ enabled: Bool) {
            lock.lock()
            activePeers.removeAll { $0.peer == nil }
            let livePeers = activePeers.compactMap { $0.peer }
            lock.unlock()

            for peer in livePeers {
                peer.setMicrophoneEnabled(enabled)
            }
        }

        func setRemoteOutputGain(_ gain: Double, muted: Bool) {
            let clampedGain = SoundAudioSettings.clampRemoteOutputGain(gain)
            let effectiveGain = muted ? 0.0 : clampedGain
            lock.lock()
            remoteOutputGain = effectiveGain
            remoteOutputMuted = muted
            activePeers.removeAll { $0.peer == nil }
            let livePeers = activePeers.compactMap { $0.peer }
            lock.unlock()

            for peer in livePeers {
                peer.setRemoteOutputGain(effectiveGain, muted: muted)
            }
        }

        func applySoundAudioSettings(_ settings: SoundAudioSettings) {
            setRemoteOutputGain(
                settings.effectiveVoiceOutputGain,
                muted: settings.mainMuted
            )
        }

        func updateIceServers(_ servers: [VoiceParityPolicy.IceServer]) {
            cacheProvisionedIceServers(servers)
        }

        /// c639: both group-join paths hand over `beginJoin`'s resolved
        /// initial ICE list before the peer exists. Stash it as a
        /// one-shot override for the next peer construction (wins over
        /// cached/grid defaults, then cleared so a later join cannot
        /// reuse stale servers); live peers are updated in place.
        /// An empty list clears a pending override.
        func setInitialIceServersOverride(_ servers: [VoiceParityPolicy.IceServer]) {
            lock.lock()
            initialIceServersOverride = servers
            activePeers.removeAll { $0.peer == nil }
            let livePeers = activePeers.compactMap { $0.peer }
            lock.unlock()
            if !servers.isEmpty {
                for peer in livePeers {
                    _ = peer.updateIceServers(servers)
                }
            }
        }

        func disconnectAllForBackground() {
            closeActivePeerConnections()
        }

        #if os(iOS) || os(visionOS)

            // MARK: - CallKit / AVAudioSession coordination

            /// Forwards `AVAudioSession` activation (from CallKit's
            /// `CXProviderDelegate.provider(_:didActivate:)` or direct activation)
            /// into WebRTC's manual `RTCAudioSession`. Safe to call synchronously on
            /// CallKit's delegate queue.
            static func handleAudioSessionDidActivate(_ audioSession: AVAudioSession) {
                let rtcAudio = RTCAudioSession.sharedInstance()
                rtcAudio.lockForConfiguration()
                rtcAudio.audioSessionDidActivate(audioSession)
                rtcAudio.isAudioEnabled = true
                rtcAudio.unlockForConfiguration()
            }

            /// Forwards `AVAudioSession` deactivation (from CallKit's
            /// `CXProviderDelegate.provider(_:didDeactivate:)` or call teardown)
            /// into WebRTC's manual `RTCAudioSession`. Safe to call synchronously on
            /// CallKit's delegate queue.
            static func handleAudioSessionDidDeactivate(_ audioSession: AVAudioSession) {
                let rtcAudio = RTCAudioSession.sharedInstance()
                rtcAudio.lockForConfiguration()
                rtcAudio.isAudioEnabled = false
                rtcAudio.audioSessionDidDeactivate(audioSession)
                rtcAudio.unlockForConfiguration()
            }

            func handleAudioSessionDidActivate(_ audioSession: AVAudioSession) {
                Self.handleAudioSessionDidActivate(audioSession)
            }

            func handleAudioSessionDidDeactivate(_ audioSession: AVAudioSession) {
                Self.handleAudioSessionDidDeactivate(audioSession)
            }
        #endif

        // MARK: - Internal peer construction

        private func makePeerAdapter(gridDefaults: [VoiceParityPolicy.IceServer]) -> IosWebRtcPeerConnectionAdapter {
            lock.lock()
            let override = initialIceServersOverride
            initialIceServersOverride = []
            let cached = cachedProvisionedIceServers
            let settings = processingSettings
            let listenOnlyCallback = _onListenOnlyFallback
            let outputGain = remoteOutputGain
            let outputMuted = remoteOutputMuted
            lock.unlock()

            let initialServers = override.isEmpty
                ? VoiceParityPolicy.initialIceServers(
                    cached: cached,
                    gridDefaults: gridDefaults
                )
                : override
            let factory = factoryHolder.ensureFactory()
            do {
                let adapter = try IosWebRtcPeerConnectionAdapter(
                    factory: factory,
                    iceServers: initialServers,
                    processingSettings: settings,
                    audioSession: audioSessionProvider(),
                    cachedIceServersProvider: { [weak self] in
                        guard let self else { return [] }
                        self.lock.lock()
                        defer { self.lock.unlock() }
                        return self.cachedProvisionedIceServers
                    },
                    onListenOnlyFallback: listenOnlyCallback,
                    remoteOutputGain: outputGain,
                    remoteOutputMuted: outputMuted
                )
                lock.lock()
                activePeers.removeAll { $0.peer == nil }
                activePeers.append(WeakPeerBox(adapter))
                lock.unlock()
                return adapter
            } catch {
                preconditionFailure("Unable to initialize iOS WebRTC peer connection: \(error.localizedDescription)")
            }
        }
    }
#elseif canImport(AVFoundation) && canImport(linkpoint_base)
    import AVFoundation
    import linkpoint_base

    /// Error reported on platforms (such as visionOS) where `WebRTC.xcframework`
    /// does not ship a native binary slice.
    enum IosWebRtcVoiceError: LocalizedError {
        case unsupportedPlatform

        var errorDescription: String? {
            switch self {
            case .unsupportedPlatform:
                return "WebRTC spatial voice is unavailable on this platform."
            }
        }
    }

    private final class UnsupportedWebRtcDataChannelAdapter: NSObject, VoiceDataChannelAdapter {
        var listener: VoiceDataChannelListenerAdapter?
        var isOpen: Bool { false }

        func send(text: String) -> Bool {
            _ = text
            return false
        }

        func close() {}
    }

    private final class UnsupportedWebRtcCoreDataChannel: NSObject, linkpoint_base.VoiceDataChannel {
        var listener: linkpoint_base.VoiceDataChannelListener?
        var isOpen: Bool { false }

        func send(text: String) -> Bool {
            _ = text
            return false
        }

        func close() {}
    }

    private final class UnsupportedWebRtcPeerConnectionAdapter: NSObject, VoicePeerConnectionAdapter {
        var listener: VoicePeerListenerAdapter?

        func createDataChannel(label: String) -> VoiceDataChannelAdapter {
            _ = label
            return UnsupportedWebRtcDataChannelAdapter()
        }

        func addMicrophoneTrack() {}

        func createOffer() async throws -> String {
            throw IosWebRtcVoiceError.unsupportedPlatform
        }

        func createOffer(iceRestart: Bool) async throws -> String {
            _ = iceRestart
            throw IosWebRtcVoiceError.unsupportedPlatform
        }

        func setLocalDescription(_ sdp: String) async throws {
            _ = sdp
            throw IosWebRtcVoiceError.unsupportedPlatform
        }

        func setRemoteDescription(_ sdp: String) async throws {
            _ = sdp
            throw IosWebRtcVoiceError.unsupportedPlatform
        }

        func setMicrophoneEnabled(_ enabled: Bool) {
            _ = enabled
        }

        func close() {}
    }

    private final class UnsupportedWebRtcCorePeerConnection: NSObject, linkpoint_base.VoicePeerConnection {
        var listener: linkpoint_base.VoicePeerListener?

        func createDataChannel(label: String) -> any linkpoint_base.VoiceDataChannel {
            _ = label
            return UnsupportedWebRtcCoreDataChannel()
        }

        func addMicrophoneTrack() {}

        func createOffer() async throws -> String {
            throw IosWebRtcVoiceError.unsupportedPlatform
        }

        func restartIce() {}

        func createOffer(iceRestart: Bool) async throws -> String {
            _ = iceRestart
            throw IosWebRtcVoiceError.unsupportedPlatform
        }

        func setLocalDescription(sdp: String) async throws {
            _ = sdp
            throw IosWebRtcVoiceError.unsupportedPlatform
        }

        func setRemoteDescription(sdp: String) async throws {
            _ = sdp
            throw IosWebRtcVoiceError.unsupportedPlatform
        }

        func setMicrophoneEnabled(enabled: Bool) {
            _ = enabled
        }

        func close() {}
    }

    /// Graceful no-op `IosWebRtcVoiceEngine` fallback used on platforms without a
    /// bundled `WebRTC.xcframework` slice (for example, visionOS).
    final class IosWebRtcVoiceEngine: NSObject, VoiceEngineAdapter, VoiceEngineFactoryAdapter, linkpoint_base.VoiceEngine {
        static var hasMicrophonePermission: Bool { false }

        var onListenOnlyFallback: (() -> Void)?

        init(
            audioSessionProvider: @escaping () -> VoiceAdapterAudioSession = { AvAudioSessionCoordinator() }
        ) {
            _ = audioSessionProvider
            super.init()
        }

        convenience init(audioSession: VoiceAdapterAudioSession) {
            self.init(audioSessionProvider: { audioSession })
        }

        func createPeerConnection(iceServerUrls: [String]) -> VoicePeerConnectionAdapter {
            _ = iceServerUrls
            return UnsupportedWebRtcPeerConnectionAdapter()
        }

        func createPeerConnection(iceServers: [linkpoint_base.IceServerConfig]) -> any linkpoint_base.VoicePeerConnection {
            _ = iceServers
            return UnsupportedWebRtcCorePeerConnection()
        }

        func applyVoiceProcessing(settings: VoiceProcessingSettingsValue) {
            _ = settings
        }

        func applyVoiceProcessing(settings: linkpoint_base.VoiceProcessingSettings) {
            _ = settings
        }

        func applyApmPlan(_ plan: VoiceApmConfig) {
            _ = plan
        }

        func releaseFactory() {}

        func cacheProvisionedIceServers(_ servers: [VoiceParityPolicy.IceServer]) {
            _ = servers
        }

        func clearCachedIceServers() {}

        func closeActivePeerConnections() {}

        func setAllMicrophonesEnabled(_ enabled: Bool) {
            _ = enabled
        }

        func setRemoteOutputGain(_ gain: Double, muted: Bool) {
            _ = gain
            _ = muted
        }

        func applySoundAudioSettings(_ settings: SoundAudioSettings) {
            _ = settings
        }

        func updateIceServers(_ servers: [VoiceParityPolicy.IceServer]) {
            _ = servers
        }

        func setInitialIceServersOverride(_ servers: [VoiceParityPolicy.IceServer]) {
            _ = servers
        }

        func disconnectAllForBackground() {}

        #if os(iOS) || os(visionOS)
            static func handleAudioSessionDidActivate(_ audioSession: AVAudioSession) {
                _ = audioSession
            }

            static func handleAudioSessionDidDeactivate(_ audioSession: AVAudioSession) {
                _ = audioSession
            }

            func handleAudioSessionDidActivate(_ audioSession: AVAudioSession) {
                _ = audioSession
            }

            func handleAudioSessionDidDeactivate(_ audioSession: AVAudioSession) {
                _ = audioSession
            }
        #endif
    }
#endif

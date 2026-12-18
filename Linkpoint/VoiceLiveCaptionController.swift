// Linkpoint for iOS — on-device WebRTC voice live caption state, protocol
// boundaries, speaker attribution, rolling session restarts, and transcript
// management (pure Swift, LinkpointCore-safe on Linux and macOS).
//
// Isolates `Speech` and `WebRTC` imports behind `VoiceCaptionRecognizerClient`
// and an audio-tap closure so unit tests compile and run under `swift test`
// without Apple-only frameworks.

import Foundation

/// Typed error states surfaced by on-device voice live captions for localized UI rendering.
enum VoiceCaptionError: String, Equatable, CaseIterable, Sendable {
    case permissionDenied = "permission_denied"
    case languageUnavailable = "language_unavailable"
    case recognizerBusy = "recognizer_busy"
    case audioInterrupted = "audio_interrupted"
    case unavailable

    var localizationKey: L10nKey {
        switch self {
        case .permissionDenied:
            return L10n.Shell.Voice.liveCaptionsErrorPermissionDenied
        case .languageUnavailable:
            return L10n.Shell.Voice.liveCaptionsErrorLanguageUnavailable
        case .recognizerBusy:
            return L10n.Shell.Voice.liveCaptionsErrorRecognizerBusy
        case .audioInterrupted:
            return L10n.Shell.Voice.liveCaptionsErrorAudioInterrupted
        case .unavailable:
            return L10n.Shell.Voice.liveCaptionsErrorUnavailable
        }
    }
}

/// Pure-Swift mirror of `SFSpeechRecognizerAuthorizationStatus`.
enum VoiceCaptionAuthorizationStatus: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted
}

/// A single speaker-attributed live caption line (partial or finalized).
struct VoiceCaptionSegment: Identifiable, Equatable, Sendable {
    let id: Int64
    let speakerId: String?
    let speakerName: String
    let text: String
    let timestamp: Date
    let isFinal: Bool
}

/// UI-observable snapshot for incoming WebRTC voice live captions and session transcripts.
struct VoiceCaptionState: Equatable, Sendable {
    var supported: Bool = false
    var enabled: Bool = false
    var active: Bool = false
    var activeSpeakerName: String?
    var segments: [VoiceCaptionSegment] = []
    var partialSegment: VoiceCaptionSegment?
    var error: VoiceCaptionError?

    /// Returns up to `maxLines` latest lines for the compact HUD overlay,
    /// combining recent finalized segments with any live partial caption at the bottom.
    func visibleLines(maxLines: Int = 2) -> [VoiceCaptionSegment] {
        guard maxLines > 0 else { return [] }
        let partial = partialSegment.flatMap { segment in
            segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : segment
        }
        guard let partial else {
            return Array(segments.suffix(maxLines))
        }
        let finalSlots = max(0, maxLines - 1)
        return Array(segments.suffix(finalSlots)) + [partial]
    }

    /// Whether there is any finalized or partial caption content available to copy or share.
    var hasTranscript: Bool {
        if !segments.isEmpty { return true }
        if let partial = partialSegment {
            return !partial.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return false
    }

    /// Formats the session transcript as timestamped `[HH:mm:ss] Speaker: text` lines
    /// matching Android parity for clipboard copy and share/export actions.
    func formatTranscript(timeZone: TimeZone = .current) -> String {
        var all = segments
        if let partial = partialSegment,
           !partial.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            all.append(partial)
        }
        return all.map { segment in
            let stamp = Self.formatTimestamp(segment.timestamp, timeZone: timeZone)
            return "[\(stamp)] \(segment.speakerName): \(segment.text)"
        }.joined(separator: "\n")
    }

    static func formatTimestamp(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.hour, .minute, .second], from: date)
        let hh = String(format: "%02d", components.hour ?? 0)
        let mm = String(format: "%02d", components.minute ?? 0)
        let ss = String(format: "%02d", components.second ?? 0)
        return "\(hh):\(mm):\(ss)"
    }
}

/// Callback interface from a `VoiceCaptionRecognizerClient` into `VoiceLiveCaptionController`.
protocol VoiceCaptionRecognizerDelegate: AnyObject {
    func recognizerDidEmitPartial(_ text: String)
    func recognizerDidEmitFinal(_ text: String)
    func recognizerDidFail(_ error: VoiceCaptionError, recoverable: Bool)
    func recognizerDidRequestRollingRestart()
}

/// Platform abstraction over Apple's `SFSpeechRecognizer` so `LinkpointCore` stays pure Swift.
protocol VoiceCaptionRecognizerClient: AnyObject {
    func isOnDeviceSupported(for locale: Locale) -> Bool
    func authorizationStatus() -> VoiceCaptionAuthorizationStatus
    func requestAuthorization(_ completion: @escaping @Sendable (VoiceCaptionAuthorizationStatus) -> Void)
    func start(
        locale: Locale,
        ringBuffer: VoiceCaptionPcmRingBuffer,
        delegate: any VoiceCaptionRecognizerDelegate
    )
    func stop()
    func release()
}

/// Pure-Swift mapper from Apple Speech / Assistant error domains & codes to typed `VoiceCaptionError`.
enum VoiceCaptionErrorMapper {
    /// Maps an `NSError` domain/code emitted by `SFSpeechRecognizer` into a typed
    /// `(error, recoverable)` tuple.
    ///
    /// Recoverable codes (such as `1110` "No speech detected" or `203` retryable
    /// silence timeout) trigger a quiet session rollover without showing a permanent
    /// error banner.
    static func mapSpeechError(domain: String, code: Int) -> (error: VoiceCaptionError, recoverable: Bool) {
        if domain == "kAFAssistantErrorDomain" || domain == "kLSRErrorDomain" {
            switch code {
            case 1110, 203:
                // Silence / no speech detected — normal during quiet moments in voice chat.
                return (.unavailable, true)
            case 1101, 1107, 1700:
                // Offline model / local speech service unavailable for this locale.
                return (.languageUnavailable, false)
            case 209, 216:
                // Recognizer busy or canceled during handoff.
                return (.recognizerBusy, false)
            case 201, 300, 301:
                // Audio capture / stream interrupted.
                return (.audioInterrupted, false)
            default:
                return (.unavailable, false)
            }
        }
        if domain == "SFSpeechErrorDomain" {
            switch code {
            case 1:
                return (.languageUnavailable, false)
            case 2:
                return (.permissionDenied, false)
            default:
                return (.unavailable, false)
            }
        }
        return (.unavailable, false)
    }
}

/// Coordinates opt-in incoming WebRTC voice live captions:
/// - Requests speech recognition authorization once on first opt-in.
/// - Gates the WebRTC playout PCM tap and on-device `SFSpeechRecognizer` on
///   user opt-in, active voice connection, non-interrupted audio, and offline model support.
/// - Correlates incoming partial and finalized segments with the loudest speaking
///   remote participant from `VoiceStore.voiceParticipants`.
/// - Rolls recognition sessions over cleanly before Apple's 60-second task limit
///   and restarts seamlessly on mid-call locale switches or interruption recovery.
final class VoiceLiveCaptionController: VoiceCaptionRecognizerDelegate, @unchecked Sendable {
    static let defaultMaxSegments: Int = 200
    static let defaultSpeakerHoldSeconds: TimeInterval = 2.5
    static let defaultRollingRestartSeconds: TimeInterval = 50.0
    static let unknownSpeakerLabel: String = "—"

    private let lock = NSLock()
    private let recognizerClient: any VoiceCaptionRecognizerClient
    private let setAudioTap: (Bool, VoiceCaptionPcmRingBuffer?) -> Void
    private let localAgentIdProvider: () -> String?
    private let maxStoredSegments: Int
    private let speakerHoldSeconds: TimeInterval
    private let clock: () -> Date

    let ringBuffer: VoiceCaptionPcmRingBuffer
    var onStateChanged: ((VoiceCaptionState) -> Void)?

    private var state: VoiceCaptionState
    private var activeLocale: Locale
    private var voiceConnected: Bool = false
    private var audioInterrupted: Bool = false
    private var pipelineActive: Bool = false
    private var authorizationRequested: Bool = false
    private var nextSegmentId: Int64 = 1
    private var overrideLocalAgentId: String?
    private var currentParticipants: [VoiceParticipantRow] = []
    private var lastActiveSpeakerId: String?
    private var lastActiveSpeakerName: String?
    private var lastSpeakerSeenAt: Date?

    init(
        recognizerClient: any VoiceCaptionRecognizerClient,
        setAudioTap: @escaping (Bool, VoiceCaptionPcmRingBuffer?) -> Void,
        localAgentIdProvider: @escaping () -> String? = { nil },
        initialLocale: Locale = .current,
        initialEnabled: Bool = false,
        maxStoredSegments: Int = VoiceLiveCaptionController.defaultMaxSegments,
        speakerHoldSeconds: TimeInterval = VoiceLiveCaptionController.defaultSpeakerHoldSeconds,
        clock: @escaping () -> Date = { Date() },
        ringBuffer: VoiceCaptionPcmRingBuffer = VoiceCaptionPcmRingBuffer()
    ) {
        self.recognizerClient = recognizerClient
        self.setAudioTap = setAudioTap
        self.localAgentIdProvider = localAgentIdProvider
        self.activeLocale = initialLocale
        self.maxStoredSegments = max(1, maxStoredSegments)
        self.speakerHoldSeconds = max(0, speakerHoldSeconds)
        self.clock = clock
        self.ringBuffer = ringBuffer
        let supported = recognizerClient.isOnDeviceSupported(for: initialLocale)
        self.state = VoiceCaptionState(
            supported: supported,
            enabled: initialEnabled,
            active: false
        )
    }

    var currentState: VoiceCaptionState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    // MARK: - Public controls & lifecycle

    /// Enables or disables live captions. Prompts for speech recognition authorization
    /// once when first enabled if status is `.notDetermined`.
    func setEnabled(_ enable: Bool) {
        let snapshot: VoiceCaptionState
        var shouldRequestAuth = false

        lock.lock()
        if state.enabled == enable {
            if enable && voiceConnected && !pipelineActive {
                shouldRequestAuth = reconcilePipelineLocked()
            }
            snapshot = state
            lock.unlock()
            if shouldRequestAuth {
                requestAuthorizationOnce()
            }
            notifyStateChanged(snapshot)
            return
        }

        state.enabled = enable
        if !enable {
            state.error = nil
            stopPipelineLocked()
        } else {
            shouldRequestAuth = reconcilePipelineLocked()
        }
        snapshot = state
        lock.unlock()

        if shouldRequestAuth {
            requestAuthorizationOnce()
        }
        notifyStateChanged(snapshot)
    }

    /// Updates whether the WebRTC voice session is currently connected.
    func onVoiceSessionStateChanged(_ sessionState: VoiceSessionStateValue) {
        let connected = (sessionState == .connected)
        let snapshot: VoiceCaptionState
        var shouldRequestAuth = false

        lock.lock()
        let wasConnected = voiceConnected
        voiceConnected = connected
        if !wasConnected && connected {
            // Fresh voice call starts clean speaker tracking.
            lastActiveSpeakerId = nil
            lastActiveSpeakerName = nil
            lastSpeakerSeenAt = nil
        }
        shouldRequestAuth = reconcilePipelineLocked()
        snapshot = state
        lock.unlock()

        if shouldRequestAuth {
            requestAuthorizationOnce()
        }
        notifyStateChanged(snapshot)
    }

    /// Updates the local avatar's canonical agent ID so local speech is never
    /// attributed as a remote speaker. Thread-safe and callable from `@MainActor`.
    func updateLocalAgentId(_ id: String?) {
        lock.lock()
        overrideLocalAgentId = normalizedAgentId(id)
        lock.unlock()
    }

    /// Updates the current voice participants snapshot for real-time speaker attribution.
    func onParticipantsUpdated(_ participants: [VoiceParticipantRow]) {
        let snapshot: VoiceCaptionState?

        lock.lock()
        currentParticipants = participants
        let localId = overrideLocalAgentId ?? normalizedAgentId(localAgentIdProvider())
        let topSpeaker = participants
            .filter { $0.speaking && normalizedAgentId($0.id) != localId }
            .max(by: { $0.level < $1.level })

        if let topSpeaker {
            let name = sanitizedSpeakerName(topSpeaker.displayName, fallbackId: topSpeaker.id)
            lastActiveSpeakerId = topSpeaker.id
            lastActiveSpeakerName = name
            lastSpeakerSeenAt = clock()
            if state.activeSpeakerName != name {
                state.activeSpeakerName = name
                snapshot = state
            } else {
                snapshot = nil
            }
        } else {
            snapshot = nil
        }
        lock.unlock()

        if let snapshot {
            notifyStateChanged(snapshot)
        }
    }

    /// Pauses recognition during an `AVAudioSession` interruption and resumes
    /// automatically when the interruption ends.
    func onAudioInterruptionChanged(_ interrupted: Bool) {
        let snapshot: VoiceCaptionState
        var shouldRequestAuth = false

        lock.lock()
        if audioInterrupted == interrupted {
            lock.unlock()
            return
        }
        audioInterrupted = interrupted
        if interrupted {
            if pipelineActive {
                stopPipelineLocked()
                state.error = .audioInterrupted
            }
        } else {
            if state.error == .audioInterrupted {
                state.error = nil
            }
            shouldRequestAuth = reconcilePipelineLocked()
        }
        snapshot = state
        lock.unlock()

        if shouldRequestAuth {
            requestAuthorizationOnce()
        }
        notifyStateChanged(snapshot)
    }

    /// Restarts an active on-device recognition session with a newly selected in-app
    /// locale while preserving finalized transcript segments.
    func updateLocale(_ locale: Locale) {
        let snapshot: VoiceCaptionState
        var shouldRequestAuth = false

        lock.lock()
        let previousId = activeLocale.identifier
        activeLocale = locale
        state.supported = recognizerClient.isOnDeviceSupported(for: locale)
        if previousId != locale.identifier {
            if pipelineActive {
                commitPartialLocked()
                stopPipelineLocked()
            }
            shouldRequestAuth = reconcilePipelineLocked()
        }
        snapshot = state
        lock.unlock()

        if shouldRequestAuth {
            requestAuthorizationOnce()
        }
        notifyStateChanged(snapshot)
    }

    /// Re-attaches the WebRTC playout audio tap after a fresh `IosWebRtcVoiceEngine`
    /// is installed while captions are active.
    func rebindAudioTapIfActive() {
        lock.lock()
        let isActive = pipelineActive
        lock.unlock()
        if isActive {
            setAudioTap(true, ringBuffer)
        }
    }

    /// Rolls the active recognition session over cleanly before Apple's 60-second
    /// task limit, preserving the transcript and keeping the audio tap running.
    func triggerRollingRestart() {
        let snapshot: VoiceCaptionState

        lock.lock()
        guard pipelineActive, state.enabled, voiceConnected, !audioInterrupted else {
            lock.unlock()
            return
        }
        commitPartialLocked()
        recognizerClient.stop()
        let locale = activeLocale
        if recognizerClient.isOnDeviceSupported(for: locale) {
            recognizerClient.start(locale: locale, ringBuffer: ringBuffer, delegate: self)
            state.active = true
            state.error = nil
        } else {
            stopPipelineLocked()
            state.supported = false
            state.error = .languageUnavailable
        }
        snapshot = state
        lock.unlock()

        notifyStateChanged(snapshot)
    }

    /// Clears stored session transcript segments and any live partial caption.
    func clearTranscript() {
        let snapshot: VoiceCaptionState
        lock.lock()
        state.segments = []
        state.partialSegment = nil
        if state.error != .permissionDenied && state.error != .languageUnavailable {
            state.error = nil
        }
        snapshot = state
        lock.unlock()
        notifyStateChanged(snapshot)
    }

    /// Stops active captioning and clears session-scoped transcript data when
    /// leaving a voice channel or disconnecting.
    func resetForVoiceLeave() {
        let snapshot: VoiceCaptionState
        lock.lock()
        voiceConnected = false
        audioInterrupted = false
        currentParticipants = []
        lastActiveSpeakerId = nil
        lastActiveSpeakerName = nil
        lastSpeakerSeenAt = nil
        stopPipelineLocked()
        state.active = false
        state.activeSpeakerName = nil
        state.segments = []
        state.partialSegment = nil
        state.error = nil
        snapshot = state
        lock.unlock()
        notifyStateChanged(snapshot)
    }

    /// Releases recognizer resources and disables the audio tap.
    func release() {
        lock.lock()
        stopPipelineLocked()
        recognizerClient.release()
        lock.unlock()
    }

    // MARK: - VoiceCaptionRecognizerDelegate

    func recognizerDidEmitPartial(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let snapshot: VoiceCaptionState
        lock.lock()
        guard pipelineActive else {
            lock.unlock()
            return
        }
        let speaker = resolveCurrentSpeakerLocked()
        let partial = VoiceCaptionSegment(
            id: nextSegmentId,
            speakerId: speaker.id,
            speakerName: speaker.name,
            text: trimmed,
            timestamp: clock(),
            isFinal: false
        )
        state.activeSpeakerName = (speaker.name == Self.unknownSpeakerLabel) ? nil : speaker.name
        state.partialSegment = partial
        state.error = nil
        snapshot = state
        lock.unlock()

        notifyStateChanged(snapshot)
    }

    func recognizerDidEmitFinal(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let snapshot: VoiceCaptionState
        lock.lock()
        guard pipelineActive else {
            lock.unlock()
            return
        }
        let speaker = resolveCurrentSpeakerLocked()
        let finalized = VoiceCaptionSegment(
            id: nextSegmentId,
            speakerId: speaker.id,
            speakerName: speaker.name,
            text: trimmed,
            timestamp: clock(),
            isFinal: true
        )
        nextSegmentId += 1
        appendFinalizedSegmentLocked(finalized)
        state.activeSpeakerName = (speaker.name == Self.unknownSpeakerLabel) ? nil : speaker.name
        state.partialSegment = nil
        state.error = nil
        snapshot = state
        lock.unlock()

        notifyStateChanged(snapshot)
    }

    func recognizerDidFail(_ error: VoiceCaptionError, recoverable: Bool) {
        let snapshot: VoiceCaptionState
        lock.lock()
        guard pipelineActive else {
            lock.unlock()
            return
        }
        if recoverable {
            commitPartialLocked()
            state.partialSegment = nil
        } else {
            state.partialSegment = nil
            state.error = error
        }
        snapshot = state
        lock.unlock()

        notifyStateChanged(snapshot)
    }

    func recognizerDidRequestRollingRestart() {
        triggerRollingRestart()
    }

    // MARK: - Internal helpers

    /// Reconciles pipeline state under `lock`. Returns `true` if speech recognition
    /// authorization should be requested outside the lock.
    private func reconcilePipelineLocked() -> Bool {
        guard state.enabled else {
            if pipelineActive {
                stopPipelineLocked()
            }
            return false
        }

        let authStatus = recognizerClient.authorizationStatus()
        switch authStatus {
        case .denied, .restricted:
            if pipelineActive {
                stopPipelineLocked()
            }
            state.error = .permissionDenied
            return false
        case .notDetermined:
            if pipelineActive {
                stopPipelineLocked()
            }
            let shouldRequest = !authorizationRequested
            authorizationRequested = true
            return shouldRequest
        case .authorized:
            break
        }

        let localeSupported = recognizerClient.isOnDeviceSupported(for: activeLocale)
        state.supported = localeSupported
        guard localeSupported else {
            if pipelineActive {
                stopPipelineLocked()
            }
            state.error = .languageUnavailable
            return false
        }

        let shouldRun = voiceConnected && !audioInterrupted
        if shouldRun && !pipelineActive {
            pipelineActive = true
            ringBuffer.reset()
            setAudioTap(true, ringBuffer)
            recognizerClient.start(locale: activeLocale, ringBuffer: ringBuffer, delegate: self)
            state.active = true
            state.error = nil
        } else if !shouldRun && pipelineActive {
            stopPipelineLocked()
        } else if !shouldRun && state.error == .permissionDenied {
            state.error = nil
        }
        return false
    }

    private func requestAuthorizationOnce() {
        recognizerClient.requestAuthorization { [weak self] status in
            guard let self else { return }
            let snapshot: VoiceCaptionState
            self.lock.lock()
            self.authorizationRequested = false
            switch status {
            case .authorized:
                if self.state.error == .permissionDenied {
                    self.state.error = nil
                }
                _ = self.reconcilePipelineLocked()
            case .denied, .restricted:
                self.stopPipelineLocked()
                self.state.error = .permissionDenied
            case .notDetermined:
                break
            }
            snapshot = self.state
            self.lock.unlock()
            self.notifyStateChanged(snapshot)
        }
    }

    private func stopPipelineLocked() {
        pipelineActive = false
        setAudioTap(false, nil)
        ringBuffer.close()
        recognizerClient.stop()
        state.active = false
        state.partialSegment = nil
    }

    private func commitPartialLocked() {
        guard let partial = state.partialSegment else { return }
        let trimmed = partial.text.trimmingCharacters(in: .whitespacesAndNewlines)
        state.partialSegment = nil
        guard !trimmed.isEmpty else { return }
        let finalized = VoiceCaptionSegment(
            id: nextSegmentId,
            speakerId: partial.speakerId,
            speakerName: partial.speakerName,
            text: trimmed,
            timestamp: partial.timestamp,
            isFinal: true
        )
        nextSegmentId += 1
        appendFinalizedSegmentLocked(finalized)
    }

    private func appendFinalizedSegmentLocked(_ segment: VoiceCaptionSegment) {
        state.segments.append(segment)
        if state.segments.count > maxStoredSegments {
            state.segments.removeFirst(state.segments.count - maxStoredSegments)
        }
    }

    private func resolveCurrentSpeakerLocked() -> (id: String?, name: String) {
        let localId = overrideLocalAgentId ?? normalizedAgentId(localAgentIdProvider())
        let now = clock()
        if let active = currentParticipants
            .filter({ $0.speaking && normalizedAgentId($0.id) != localId })
            .max(by: { $0.level < $1.level }) {
            let name = sanitizedSpeakerName(active.displayName, fallbackId: active.id)
            lastActiveSpeakerId = active.id
            lastActiveSpeakerName = name
            lastSpeakerSeenAt = now
            return (active.id, name)
        }
        if let heldId = lastActiveSpeakerId,
           let heldName = lastActiveSpeakerName,
           let seenAt = lastSpeakerSeenAt,
           now.timeIntervalSince(seenAt) <= speakerHoldSeconds {
            return (heldId, heldName)
        }
        return (nil, Self.unknownSpeakerLabel)
    }

    private func normalizedAgentId(_ id: String?) -> String? {
        guard let id else { return nil }
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    private func sanitizedSpeakerName(_ displayName: String, fallbackId: String) -> String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed != Self.unknownSpeakerLabel {
            return trimmed
        }
        let shortId = String(fallbackId.prefix(8))
        return shortId.isEmpty ? Self.unknownSpeakerLabel : shortId
    }

    private func notifyStateChanged(_ snapshot: VoiceCaptionState) {
        onStateChanged?(snapshot)
    }
}

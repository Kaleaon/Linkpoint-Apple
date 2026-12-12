import Foundation

/// Mirror cycle 482 (iOS): incoming WebRTC voice-call lifecycle + background
/// call persistence, translated from Android PR #217 (merge 7cb87b79,
/// "microphone FGS persistence and incoming call notifications").
///
/// Android semantics mirrored: `IncomingVoiceCall` invite record, 45 s ring
/// timeout emitting a timed-out event, accept (inline channel credentials or
/// callback-resolved via ChatSessionRequest) joining the multiagent channel,
/// reject emitting a rejected event + decline callback, clear-on-logout with
/// no event, active-call label ("Spatial Voice" / caller / group / "Voice
/// Call"), mute + hang-up controls on the active-call surface, and a
/// microphone-capture guard so listen-only calls never claim the mic.
///
/// iOS translation (never a copy): there is no foreground service. The
/// equivalents are the `audio` background mode + an active AVAudioSession
/// (.playAndRecord / .voiceChat) for a connected call, CallKit-style
/// reporting for the ringing/active call, and a time-sensitive
/// UNUserNotification category with Accept/Reject actions as the fallback
/// surface. Mic permission denial degrades to listen-only instead of
/// failing promotion. All decisions here are pure policy; the shell owns
/// AVAudioSession, CallKit, and UNUserNotificationCenter calls.
///
/// Defects in the Android form NOT copied:
/// - Accept cleared the ringing invite before credential resolution, so a
///   failed/blank resolution silently lost the call. Here a failed resolve
///   restores the ringing invite (deadline unchanged).
/// - Label precedence differed between `IncomingVoiceCall.label`
///   (session before caller) and the accept path (caller before session).
///   One precedence is used everywhere: group session, caller, session.
/// - Replacing a ringing invite silently dropped the old one; here the
///   superseded invite is reported so the shell can dismiss its surface.
/// - The active-call label was set before the join succeeded; here it is
///   only published on join success.

public struct IncomingVoiceCall482: Equatable, Sendable {
    public let callId: String
    public let sessionId: UUID
    public let callerId: UUID?
    public let callerName: String
    public let sessionName: String
    public let channelUri: String
    public let channelCredentials: String
    public let isGroupCall: Bool
    /// Monotonic receipt time (seconds, mach_continuous_time domain in the
    /// shell) — never wall clock, so clock changes cannot extend ringing.
    public let receivedAtMonotonic: Double

    public init(
        callId: String,
        sessionId: UUID,
        callerId: UUID? = nil,
        callerName: String = "",
        sessionName: String = "",
        channelUri: String = "",
        channelCredentials: String = "",
        isGroupCall: Bool = false,
        receivedAtMonotonic: Double
    ) {
        self.callId = callId
        self.sessionId = sessionId
        self.callerId = callerId
        self.callerName = callerName
        self.sessionName = sessionName
        self.channelUri = channelUri
        self.channelCredentials = channelCredentials
        self.isGroupCall = isGroupCall
        self.receivedAtMonotonic = receivedAtMonotonic
    }

    /// Single label precedence for banners, notifications, and the active
    /// call: group session name, then caller, then session, then generic.
    /// The em-dash placeholder caller name never wins.
    public var label: String {
        let caller = callerName.trimmingCharacters(in: .whitespaces)
        let session = sessionName.trimmingCharacters(in: .whitespaces)
        if isGroupCall && !session.isEmpty { return session }
        if !caller.isEmpty && caller != "—" { return caller }
        if !session.isEmpty { return session }
        return "Voice Call"
    }

    public var hasInlineCredentials: Bool {
        !channelUri.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

public enum IncomingVoiceCallEvent482: Equatable, Sendable {
    case ringing(IncomingVoiceCall482)
    case superseded(IncomingVoiceCall482)
    case timedOut(IncomingVoiceCall482)
    case rejected(IncomingVoiceCall482)
    case accepted(IncomingVoiceCall482, channelUri: String, credentials: String, label: String)
    case acceptResolutionFailed(IncomingVoiceCall482)
    case cleared(IncomingVoiceCall482)
}

public enum VoiceCallSurfaceAction482: String, Equatable, Sendable {
    case accept
    case reject
    case muteToggle
    case hangUp
    case openVoiceUI
}

/// What the shell must present for a ringing call. CallKit is the primary
/// surface; the time-sensitive notification category is the fallback when
/// CallKit reporting is unavailable (e.g. restricted region / no entitlement).
public struct RingingCallSurfacePlan482: Equatable, Sendable {
    public let callId: String
    public let title: String
    public let categoryIdentifier: String
    public let actions: [VoiceCallSurfaceAction482]
    public let interruptionLevel: String
    public let dismissOnTerminalEvent: Bool

    public init(call: IncomingVoiceCall482) {
        callId = call.callId
        title = call.label
        categoryIdentifier = "LINKPOINT_VOICE_INCOMING_CALL"
        actions = [.accept, .reject, .openVoiceUI]
        interruptionLevel = "timeSensitive"
        dismissOnTerminalEvent = true
    }
}

/// Background-persistence plan for a connecting/connected call: the iOS
/// analogue of Android's microphone foreground service.
public struct ActiveVoiceCallPersistencePlan482: Equatable, Sendable {
    public enum CaptureMode: String, Equatable, Sendable {
        case microphone
        case listenOnly
    }

    public let label: String
    public let captureMode: CaptureMode
    public let audioSessionCategory: String
    public let audioSessionMode: String
    public let requiresAudioBackgroundMode: Bool
    public let actions: [VoiceCallSurfaceAction482]
    public let statusText: String

    /// Mic permission gates capture exactly as Android gated the microphone
    /// FGS type: denied/undetermined mic (or an explicit listen-only join)
    /// keeps the call alive listen-only rather than failing.
    public init(
        label: String,
        connecting: Bool,
        microphoneMuted: Bool,
        listenOnlyRequested: Bool,
        microphonePermissionGranted: Bool
    ) {
        self.label = label
        let capture: CaptureMode =
            (!listenOnlyRequested && microphonePermissionGranted) ? .microphone : .listenOnly
        captureMode = capture
        audioSessionCategory = capture == .microphone ? "playAndRecord" : "playback"
        audioSessionMode = "voiceChat"
        requiresAudioBackgroundMode = true
        actions = capture == .microphone ? [.muteToggle, .hangUp, .openVoiceUI] : [.hangUp, .openVoiceUI]
        if connecting {
            statusText = "Connecting"
        } else if capture == .listenOnly {
            statusText = "Listen only"
        } else if microphoneMuted {
            statusText = "Muted"
        } else {
            statusText = "Connected"
        }
    }
}

/// Ringing-invite state machine. Pure and clock-injected: the shell feeds
/// monotonic time and executes the returned events (join, decline
/// ChatSessionRequest, surface dismissal).
public struct IncomingVoiceCallLifecycle482: Equatable, Sendable {
    public static let defaultRingTimeoutSeconds: Double = 45

    public let ringTimeoutSeconds: Double
    public private(set) var ringing: IncomingVoiceCall482?
    public private(set) var activeCallLabel: String?

    public init(ringTimeoutSeconds: Double = IncomingVoiceCallLifecycle482.defaultRingTimeoutSeconds) {
        self.ringTimeoutSeconds = ringTimeoutSeconds
        ringing = nil
        activeCallLabel = nil
    }

    public var ringingDeadlineMonotonic: Double? {
        guard let ringing, ringTimeoutSeconds > 0 else { return nil }
        return ringing.receivedAtMonotonic + ringTimeoutSeconds
    }

    /// Record a new invite. A replaced invite is reported as superseded so
    /// its CallKit/notification surface is dismissed, never silently lost.
    public mutating func onInvite(_ call: IncomingVoiceCall482) -> [IncomingVoiceCallEvent482] {
        var events: [IncomingVoiceCallEvent482] = []
        if let old = ringing, old.callId != call.callId {
            events.append(.superseded(old))
        }
        ringing = call
        events.append(.ringing(call))
        return events
    }

    /// Advance time; emits timedOut exactly once when the deadline passes.
    public mutating func tick(nowMonotonic: Double) -> [IncomingVoiceCallEvent482] {
        guard let call = ringing, let deadline = ringingDeadlineMonotonic,
              nowMonotonic >= deadline else { return [] }
        ringing = nil
        return [.timedOut(call)]
    }

    /// Accept the ringing invite (optionally matched by callId). Inline
    /// credentials join immediately; otherwise the shell resolves them via
    /// ChatSessionRequest and calls `completeAcceptResolution`. Unlike the
    /// Android form, the invite stays ringing until resolution succeeds.
    public mutating func accept(callId: String? = nil) -> [IncomingVoiceCallEvent482] {
        guard let call = ringing else { return [] }
        if let callId, call.callId != callId { return [] }
        guard call.hasInlineCredentials else { return [] }
        ringing = nil
        return [.accepted(call, channelUri: call.channelUri,
                           credentials: call.channelCredentials, label: call.label)]
    }

    public var acceptNeedsCredentialResolution: Bool {
        guard let ringing else { return false }
        return !ringing.hasInlineCredentials
    }

    /// Finish an accept whose credentials were resolved asynchronously.
    /// Blank/failed resolution keeps the invite ringing (deadline intact)
    /// and reports the failure instead of dropping the call.
    public mutating func completeAcceptResolution(
        callId: String,
        resolved: (channelUri: String, credentials: String)?
    ) -> [IncomingVoiceCallEvent482] {
        guard let call = ringing, call.callId == callId else { return [] }
        guard let resolved,
              !resolved.channelUri.trimmingCharacters(in: .whitespaces).isEmpty else {
            return [.acceptResolutionFailed(call)]
        }
        ringing = nil
        return [.accepted(call, channelUri: resolved.channelUri,
                           credentials: resolved.credentials, label: call.label)]
    }

    public mutating func reject(callId: String? = nil) -> [IncomingVoiceCallEvent482] {
        guard let call = ringing else { return [] }
        if let callId, call.callId != callId { return [] }
        ringing = nil
        return [.rejected(call)]
    }

    /// Logout/teardown: dismiss ringing with no rejected/timed-out event.
    public mutating func clear() -> [IncomingVoiceCallEvent482] {
        activeCallLabel = nil
        guard let call = ringing else { return [] }
        ringing = nil
        return [.cleared(call)]
    }

    /// Publish the active-call label only once the join actually succeeds;
    /// spatial voice defaults to "Spatial Voice", multiagent to "Voice Call".
    public mutating func onJoinSucceeded(label: String?, isSpatial: Bool) {
        let trimmed = label?.trimmingCharacters(in: .whitespaces) ?? ""
        activeCallLabel = trimmed.isEmpty ? (isSpatial ? "Spatial Voice" : "Voice Call") : trimmed
    }

    public mutating func onCallEnded() {
        activeCallLabel = nil
    }
}

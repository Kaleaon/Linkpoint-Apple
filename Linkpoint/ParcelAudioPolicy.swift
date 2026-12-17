// Linkpoint for iOS — pure-Swift parcel audio volume scaling, URL validation,
// playback state, and AudioFocusArbiter coordinator core.
//
// Kept free of AVFoundation / UIKit / SafariServices imports so `LinkpointCore`
// compiles and tests cleanly under `swift test` on Linux and macOS.

import Foundation

extension SoundAudioSettings {
    /// Effective `AVPlayer.volume` in `[0.0, 1.0]` for parcel audio streams.
    /// Returns `0.0` when `mainMuted`, `!parcelStreamEnabled`, or `parcelMuted`
    /// is set; otherwise scales `mainVolume * parcelStreamVolume * mediaState.volumeScale`
    /// after clamping.
    func effectiveParcelStreamVolume(
        mediaState: MediaAudioState = .gained,
        parcelMuted: Bool = false
    ) -> Float {
        let safe = clamped()
        if safe.mainMuted || !safe.parcelStreamEnabled || parcelMuted {
            return 0.0
        }
        let focusScale = mediaState.volumeScale.isFinite
            ? min(max(mediaState.volumeScale, 0.0), 1.0)
            : 0.0
        let product = Double(safe.mainVolume) * Double(safe.parcelStreamVolume) * focusScale
        guard product.isFinite else { return 0.0 }
        return Float(min(max(product, 0.0), 1.0))
    }
}

/// Validation outcome for `ParcelSnapshot.musicUrl` before creating an `AVPlayerItem`.
enum ParcelStreamUrlValidation: Equatable, Sendable {
    case empty
    case allowed(URL)
    case blockedCleartextAts(host: String, message: String)
    case blocked(reason: String)

    /// Validates a parcel audio stream URL against `EndpointSecurityPolicy.validateUrl`
    /// and strict App Transport Security (`NSAllowsArbitraryLoads = false`,
    /// `NSAllowsLocalNetworking = true`).
    static func validate(
        _ rawUrl: String?,
        policy: EndpointSecurityPolicy
    ) -> ParcelStreamUrlValidation {
        guard let trimmed = rawUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return .empty
        }
        let validatedUrl: URL
        do {
            validatedUrl = try policy.validateUrl(trimmed)
        } catch let error as EndpointBlockedError {
            return .blocked(reason: error.message)
        } catch {
            return .blocked(reason: error.localizedDescription)
        }
        let scheme = validatedUrl.scheme?.lowercased() ?? ""
        let host = validatedUrl.host ?? ""
        if scheme == "http" && !EndpointSecurityPolicy.isLocalHostTarget(host) {
            return .blockedCleartextAts(
                host: host,
                message: "Blocked cleartext HTTP audio stream on '\(host)'. iOS App Transport Security requires HTTPS for remote parcel streams."
            )
        }
        return .allowed(validatedUrl)
    }
}

/// Distinguishes parcel media URLs from Shared Media prim face URLs in
/// validation error messages and policy decisions.
public enum ParcelMediaUrlSource: Equatable, Hashable, Sendable {
    case parcelMedia
    case sharedMedia

    var displayLabel: String {
        switch self {
        case .parcelMedia:
            return "Parcel media"
        case .sharedMedia:
            return "Shared Media"
        }
    }
}

/// User-configured domain allowlist/blocklist filter applied to parcel media
/// and Shared Media URLs after HTTPS and `EndpointSecurityPolicy` checks.
public struct ParcelMediaHostFilter: Equatable, Hashable, Sendable {
    public var filterEnabled: Bool
    public var allowedHosts: [String]
    public var blockedHosts: [String]
    public var sessionAllowedHosts: Set<String>

    public init(
        filterEnabled: Bool = false,
        allowedHosts: [String] = [],
        blockedHosts: [String] = [],
        sessionAllowedHosts: Set<String> = []
    ) {
        self.filterEnabled = filterEnabled
        self.allowedHosts = SharedMediaHostMatcher.normalizePatterns(allowedHosts)
        self.blockedHosts = SharedMediaHostMatcher.normalizePatterns(blockedHosts)
        self.sessionAllowedHosts = Set(
            sessionAllowedHosts.compactMap { SharedMediaHostMatcher.normalizePattern($0) }
        )
    }

    public static let unrestricted = ParcelMediaHostFilter()

    static func from(
        settings: SoundAudioSettings,
        sessionAllowedHosts: Set<String> = []
    ) -> ParcelMediaHostFilter {
        ParcelMediaHostFilter(
            filterEnabled: settings.mediaFilterEnabled,
            allowedHosts: settings.mediaAllowedHosts,
            blockedHosts: settings.mediaBlockedHosts,
            sessionAllowedHosts: sessionAllowedHosts
        )
    }
}

/// Detailed validation evaluation distinguishing hard security/blocklist
/// rejections from untrusted domains that can prompt for one-time or domain approval.
public enum ParcelMediaHostEvaluation: Equatable, Sendable {
    case empty
    case allowed(url: URL, host: String)
    case requiresUserApproval(url: URL, host: String, reason: String)
    case blocked(reason: String)
}

/// Validation outcome for `ParcelSnapshot.mediaUrl` and Shared Media face URLs
/// before loading in `AVPlayerViewController`, `WKWebView`, or `SFSafariViewController`.
enum ParcelMediaUrlValidation: Equatable, Sendable {
    case empty
    case allowed(url: URL, host: String)
    case blocked(reason: String)

    /// Enforces `EndpointSecurityPolicy.sanitizeOptionalHttpsUrl` and `policy.validateUrl`
    /// so non-HTTPS schemes, embedded userinfo, malformed URLs, and disallowed private/local
    /// hosts are rejected with actionable error messages.
    static func validate(
        _ rawUrl: String?,
        policy: EndpointSecurityPolicy
    ) -> ParcelMediaUrlValidation {
        validate(rawUrl, policy: policy, hostFilter: .unrestricted, source: .parcelMedia)
    }

    /// Validates both parcel media URLs and Shared Media face URLs against HTTPS
    /// requirements, embedded-credential bans, private-host blocks, and user
    /// allowlist/blocklist patterns.
    static func validate(
        _ rawUrl: String?,
        policy: EndpointSecurityPolicy,
        hostFilter: ParcelMediaHostFilter,
        source: ParcelMediaUrlSource = .parcelMedia
    ) -> ParcelMediaUrlValidation {
        switch evaluate(rawUrl, policy: policy, hostFilter: hostFilter, source: source) {
        case .empty:
            return .empty
        case .allowed(let url, let host):
            return .allowed(url: url, host: host)
        case .requiresUserApproval(_, _, let reason):
            return .blocked(reason: reason)
        case .blocked(let reason):
            return .blocked(reason: reason)
        }
    }

    /// Evaluates a parcel media or Shared Media URL, distinguishing hard
    /// security/blocklist errors from allowlist approval prompts.
    static func evaluate(
        _ rawUrl: String?,
        policy: EndpointSecurityPolicy,
        hostFilter: ParcelMediaHostFilter = .unrestricted,
        source: ParcelMediaUrlSource = .parcelMedia
    ) -> ParcelMediaHostEvaluation {
        let label = source.displayLabel
        guard let trimmed = rawUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return .empty
        }
        guard let sanitized = EndpointSecurityPolicy.sanitizeOptionalHttpsUrl(trimmed) else {
            if let components = URLComponents(string: trimmed) {
                if components.user != nil || components.password != nil {
                    return .blocked(
                        reason: "Blocked \(label.lowercased()) URL containing embedded credentials (userinfo)."
                    )
                }
                if let scheme = components.scheme?.lowercased(), scheme != "https" {
                    return .blocked(
                        reason: "\(label) requires HTTPS; blocked '\(scheme)://' URL."
                    )
                }
            }
            return .blocked(reason: "Blocked invalid \(label.lowercased()) URL. Only valid HTTPS URLs are allowed.")
        }
        let validated: URL
        do {
            validated = try policy.validateUrl(sanitized)
        } catch let error as EndpointBlockedError {
            return .blocked(reason: error.message)
        } catch {
            return .blocked(reason: error.localizedDescription)
        }

        let host = EndpointSecurityPolicy.normalizedHost(validated.host ?? "")
        guard !host.isEmpty else {
            return .blocked(reason: "Blocked \(label.lowercased()) URL with missing host.")
        }

        if SharedMediaHostMatcher.host(host, matchesAny: hostFilter.blockedHosts) {
            return .blocked(
                reason: "Blocked \(label.lowercased()) host '\(host)' because it is on your media blocklist."
            )
        }

        if hostFilter.filterEnabled {
            let allowedByList = SharedMediaHostMatcher.host(host, matchesAny: hostFilter.allowedHosts)
            let allowedForSession = hostFilter.sessionAllowedHosts.contains(host)
            if !allowedByList && !allowedForSession {
                return .requiresUserApproval(
                    url: validated,
                    host: host,
                    reason: "\(label) host '\(host)' is not on your allowed media domains list."
                )
            }
        }

        return .allowed(url: validated, host: host)
    }
}

/// User-visible playback state for parcel audio in `ParcelInfoView`.
enum ParcelAudioPlaybackState: Equatable, Sendable {
    case idle
    case stopped
    case loading
    case playing
    case ducked
    case pausedByFocus(AudioSuspensionReason)
    case blocked(String)
    case failed(String)

    var isPlayingOrLoading: Bool {
        switch self {
        case .loading, .playing, .ducked:
            return true
        case .idle, .stopped, .pausedByFocus, .blocked, .failed:
            return false
        }
    }

    var statusLabel: String {
        switch self {
        case .idle:
            return "No stream"
        case .stopped:
            return "Paused"
        case .loading:
            return "Buffering..."
        case .playing:
            return "Playing"
        case .ducked:
            return "Playing (Ducked for Voice)"
        case .pausedByFocus(let reason):
            switch reason {
            case .interruption:
                return "Paused (Audio Interrupted)"
            case .interruptionNeedsRecovery:
                return "Paused (Tap Play to Resume)"
            case .routeDeviceLost:
                return "Paused (Audio Output Disconnected)"
            case .activationDenied:
                return "Paused (Audio Busy)"
            case .backgrounded:
                return "Paused (Background)"
            case .none:
                return "Paused"
            }
        case .blocked:
            return "Blocked"
        case .failed:
            return "Playback Error"
        }
    }
}

/// Platform-neutral backend contract executed by `AudioFocusCoordinatorCore`
/// in response to `AudioFocusArbiter` action lists.
protocol AudioSessionFocusBackend: AnyObject {
    /// Configure and activate the voice audio session. Returns `false` if the
    /// system denies activation so the arbiter can restore parcel media instead
    /// of leaving it ducked.
    func activateVoiceSession(managedByCallKit: Bool) -> Bool

    /// Configure and activate the parcel media playback session. Returns `false`
    /// if the system denies activation.
    func activateMediaSession() -> Bool

    /// Restore any saved session configuration and deactivate with
    /// `.notifyOthersOnDeactivation`.
    func deactivateSessionNotifyOthers()
}

/// Thread-safe bridge between `AudioFocusArbiter` and `AvAudioSessionCoordinator`.
/// Executes returned `AudioFocusAction`s on an `AudioSessionFocusBackend` and
/// emits media-state and microphone-suspension callbacks without holding locks.
final class AudioFocusCoordinatorCore {
    static let defaultVoiceOwner = "webrtc-voice"

    private let lock = NSLock()
    private var arbiter = AudioFocusArbiter()
    private var voiceManagedByCallKit = false
    private weak var backend: AudioSessionFocusBackend?

    var onMediaAudioStateChanged: ((MediaAudioState, AudioSuspensionReason) -> Void)?
    var onMicrophoneSuspensionChanged: ((Bool) -> Void)?

    init(backend: AudioSessionFocusBackend? = nil) {
        self.backend = backend
    }

    func attachBackend(_ backend: AudioSessionFocusBackend) {
        lock.lock()
        self.backend = backend
        lock.unlock()
    }

    var mediaState: MediaAudioState {
        lock.lock()
        defer { lock.unlock() }
        return arbiter.mediaState
    }

    var suspension: AudioSuspensionReason {
        lock.lock()
        defer { lock.unlock() }
        return arbiter.suspension
    }

    var voiceActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return arbiter.voiceActive
    }

    var mediaWanted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return arbiter.mediaWanted
    }

    var voiceSuspended: Bool {
        lock.lock()
        defer { lock.unlock() }
        return arbiter.voiceSuspended
    }

    var hasActiveAudio: Bool {
        lock.lock()
        defer { lock.unlock() }
        return arbiter.voiceActive || arbiter.mediaWanted
    }

    @discardableResult
    func requestVoice(
        owner: String = AudioFocusCoordinatorCore.defaultVoiceOwner,
        managedByCallKit: Bool = false
    ) -> [AudioFocusAction] {
        lock.lock()
        voiceManagedByCallKit = managedByCallKit
        let actions = arbiter.requestVoice(owner: owner)
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: owner,
            managedByCallKit: managedByCallKit
        )
        return actions
    }

    @discardableResult
    func endVoice(
        owner: String = AudioFocusCoordinatorCore.defaultVoiceOwner,
        externalLoss: Bool = false
    ) -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.endVoice(owner: owner, externalLoss: externalLoss)
        if !arbiter.voiceActive {
            voiceManagedByCallKit = false
        }
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: false
        )
        return actions
    }

    @discardableResult
    func setMediaWanted(_ wanted: Bool) -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.setMediaWanted(wanted)
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let managed = voiceManagedByCallKit
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: managed
        )
        return actions
    }

    @discardableResult
    func interruptionBegan() -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.interruptionBegan()
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let managed = voiceManagedByCallKit
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: managed
        )
        return actions
    }

    @discardableResult
    func interruptionEnded(shouldResume: Bool) -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.interruptionEnded(shouldResume: shouldResume)
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let managed = voiceManagedByCallKit
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: managed
        )
        return actions
    }

    @discardableResult
    func routeOldDeviceUnavailable() -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.routeOldDeviceUnavailable()
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let managed = voiceManagedByCallKit
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: managed
        )
        return actions
    }

    @discardableResult
    func routeNewDeviceAvailable() -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.routeNewDeviceAvailable()
        lock.unlock()
        return actions
    }

    @discardableResult
    func enterBackground(hasAudioBackgroundMode: Bool) -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.enterBackground(hasAudioBackgroundMode: hasAudioBackgroundMode)
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let managed = voiceManagedByCallKit
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: managed
        )
        return actions
    }

    @discardableResult
    func returnToForeground() -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.returnToForeground()
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let managed = voiceManagedByCallKit
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: managed
        )
        return actions
    }

    @discardableResult
    func explicitRecovery() -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.explicitRecovery()
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let managed = voiceManagedByCallKit
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: managed
        )
        return actions
    }

    @discardableResult
    func release() -> [AudioFocusAction] {
        lock.lock()
        voiceManagedByCallKit = false
        let actions = arbiter.release()
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        lock.unlock()

        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: false
        )
        return actions
    }

    private func execute(
        actions: [AudioFocusAction],
        mediaState: MediaAudioState,
        suspension: AudioSuspensionReason,
        voiceOwnerForDenial: String?,
        managedByCallKit: Bool
    ) {
        guard !actions.isEmpty else { return }

        lock.lock()
        let currentBackend = backend
        let mediaHandler = onMediaAudioStateChanged
        let micHandler = onMicrophoneSuspensionChanged
        lock.unlock()

        for action in actions {
            switch action {
            case .activateVoiceSession:
                if let currentBackend, !currentBackend.activateVoiceSession(managedByCallKit: managedByCallKit),
                   let owner = voiceOwnerForDenial {
                    lock.lock()
                    voiceManagedByCallKit = false
                    let recoveryActions = arbiter.voiceActivationDenied(owner: owner)
                    let recoverySnapshot = (arbiter.mediaState, arbiter.suspension)
                    lock.unlock()
                    execute(
                        actions: recoveryActions,
                        mediaState: recoverySnapshot.0,
                        suspension: recoverySnapshot.1,
                        voiceOwnerForDenial: nil,
                        managedByCallKit: false
                    )
                    return
                }
            case .activateMediaSession:
                _ = currentBackend?.activateMediaSession()
            case .deactivateNotifyOthers:
                currentBackend?.deactivateSessionNotifyOthers()
            case .duckParcelStreams, .restoreParcelStreams, .pauseParcelStreams:
                mediaHandler?(mediaState, suspension)
            case .suspendMicrophone:
                micHandler?(true)
            case .resumeMicrophone:
                micHandler?(false)
            }
        }
    }
}

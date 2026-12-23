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
    /// and App Transport Security (`NSAllowsArbitraryLoads = false`,
    /// `NSAllowsLocalNetworking = true`, media-only
    /// `NSAllowsArbitraryLoadsForMedia = true` for AVPlayer parcel
    /// streams, scoped by `EndpointSecurityPolicy.isParcelMediaUrlAllowed`).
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
        // Cleartext scope (Android c5d75e2c): plain HTTP plays on
        // public non-grid stream hosts under the media-only ATS
        // exception; cleartext to Linden Lab grid hosts and
        // non-public targets stay blocked. Local targets reach
        // here only under `.allowLocal` (local OpenSim).
        if scheme == "http"
            && !EndpointSecurityPolicy.isLocalHostTarget(host)
            && !EndpointSecurityPolicy.isParcelMediaUrlAllowed(trimmed) {
            return .blockedCleartextAts(
                host: host,
                message: "Blocked cleartext HTTP audio stream on '\(host)'. Cleartext parcel streams are only allowed on public non-grid hosts."
            )
        }
        return .allowed(validatedUrl)
    }

    /// Validates a parcel audio HTTP redirect hop against
    /// `EndpointSecurityPolicy.redirectDecision` (status set, `maxRedirects`,
    /// no `https://` -> `http://` downgrade, no userinfo, no private/loopback
    /// targets under `.publicOnly`) and re-checks `decision.nextUrl` with
    /// `ParcelStreamUrlValidation.validate` so cleartext redirects to Linden
    /// Lab grid hosts (`lindenlab.com`, `secondlife.com`) are rejected.
    static func validateRedirectHop(
        status: Int,
        method: String = "GET",
        current: URL,
        location: String,
        redirectsSoFar: Int,
        policy: EndpointSecurityPolicy
    ) throws -> EndpointSecurityPolicy.RedirectDecision {
        let decision = try policy.redirectDecision(
            status: status,
            method: method,
            current: current,
            location: location,
            redirectsSoFar: redirectsSoFar
        )
        switch validate(decision.nextUrl.absoluteString, policy: policy) {
        case .allowed:
            return decision
        case .blockedCleartextAts(_, let message):
            throw EndpointBlockedError(message)
        case .blocked(let reason):
            throw EndpointBlockedError(reason)
        case .empty:
            throw EndpointBlockedError("Blocked redirect to empty URL")
        }
    }
}

/// Validation outcome for `ParcelSnapshot.mediaUrl` before presenting `SFSafariViewController`.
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
        guard let trimmed = rawUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return .empty
        }
        guard let sanitized = EndpointSecurityPolicy.sanitizeOptionalHttpsUrl(trimmed) else {
            if let components = URLComponents(string: trimmed) {
                if components.user != nil || components.password != nil {
                    return .blocked(
                        reason: "Blocked parcel media URL containing embedded credentials (userinfo)."
                    )
                }
                if let scheme = components.scheme?.lowercased(), scheme != "https" {
                    return .blocked(
                        reason: "Parcel media requires HTTPS; blocked '\(scheme)://' URL."
                    )
                }
            }
            return .blocked(reason: "Blocked invalid parcel media URL. Only valid HTTPS URLs are allowed.")
        }
        do {
            let validated = try policy.validateUrl(sanitized)
            return .allowed(url: validated, host: validated.host ?? "")
        } catch let error as EndpointBlockedError {
            return .blocked(reason: error.message)
        } catch {
            return .blocked(reason: error.localizedDescription)
        }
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
    case awaitingConsent(host: String)
    case blocked(String)
    case failed(String)

    var isPlayingOrLoading: Bool {
        switch self {
        case .loading, .playing, .ducked:
            return true
        case .idle, .stopped, .pausedByFocus, .awaitingConsent, .blocked, .failed:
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
        case .awaitingConsent(let host):
            return host.isEmpty ? "Awaiting Permission" : "Awaiting Permission (\(host))"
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

    /// Configure and activate the transient spoken-audio playback session.
    /// Returns `false` if the system denies activation.
    func activateSpokenAudioSession() -> Bool

    /// Restore any saved session configuration and deactivate with
    /// `.notifyOthersOnDeactivation`.
    func deactivateSessionNotifyOthers()
}

extension AudioSessionFocusBackend {
    func activateSpokenAudioSession() -> Bool {
        true
    }
}

/// Thread-safe bridge between `AudioFocusArbiter` and `AvAudioSessionCoordinator`.
/// Executes returned `AudioFocusAction`s on an `AudioSessionFocusBackend` and
/// emits media-state and microphone-suspension callbacks without holding locks.
final class AudioFocusCoordinatorCore {
    static let defaultVoiceOwner = "webrtc-voice"
    static let defaultSpokenAudioOwner = "spoken-readout"

    private let lock = NSLock()
    private var arbiter = AudioFocusArbiter()
    private var voiceManagedByCallKit = false
    private weak var backend: AudioSessionFocusBackend?

    var onMediaAudioStateChanged: ((MediaAudioState, AudioSuspensionReason) -> Void)?
    var onMicrophoneSuspensionChanged: ((Bool) -> Void)?
    var onSpokenAudioPreempted: (() -> Void)?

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

    var spokenAudioActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return arbiter.spokenAudioActive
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
        return arbiter.voiceActive || arbiter.spokenAudioActive || arbiter.mediaWanted
    }

    @discardableResult
    func requestVoice(
        owner: String = AudioFocusCoordinatorCore.defaultVoiceOwner,
        managedByCallKit: Bool = false
    ) -> [AudioFocusAction] {
        lock.lock()
        let wasSpokenAudioActive = arbiter.spokenAudioActive
        voiceManagedByCallKit = managedByCallKit
        let actions = arbiter.requestVoice(owner: owner)
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let spokenPreemptHandler = wasSpokenAudioActive ? onSpokenAudioPreempted : nil
        lock.unlock()

        spokenPreemptHandler?()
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
    func requestSpokenAudio(
        owner: String = AudioFocusCoordinatorCore.defaultSpokenAudioOwner
    ) -> Bool {
        lock.lock()
        let actions = arbiter.requestSpokenAudio(owner: owner)
        let granted = arbiter.spokenAudioActive
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        lock.unlock()

        guard granted else { return false }
        execute(
            actions: actions,
            mediaState: snapshot.0,
            suspension: snapshot.1,
            voiceOwnerForDenial: nil,
            managedByCallKit: false,
            spokenOwnerForDenial: owner
        )
        lock.lock()
        let stillActive = arbiter.spokenAudioActive
        lock.unlock()
        return stillActive
    }

    @discardableResult
    func endSpokenAudio(
        owner: String = AudioFocusCoordinatorCore.defaultSpokenAudioOwner
    ) -> [AudioFocusAction] {
        lock.lock()
        let actions = arbiter.endSpokenAudio(owner: owner)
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
        let wasSpokenAudioActive = arbiter.spokenAudioActive
        let actions = arbiter.interruptionBegan()
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let managed = voiceManagedByCallKit
        let spokenPreemptHandler = wasSpokenAudioActive ? onSpokenAudioPreempted : nil
        lock.unlock()

        spokenPreemptHandler?()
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
        let wasSpokenAudioActive = arbiter.spokenAudioActive
        let actions = arbiter.routeOldDeviceUnavailable()
        let snapshot = (arbiter.mediaState, arbiter.suspension)
        let managed = voiceManagedByCallKit
        let spokenPreemptHandler = wasSpokenAudioActive ? onSpokenAudioPreempted : nil
        lock.unlock()

        spokenPreemptHandler?()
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
        managedByCallKit: Bool,
        spokenOwnerForDenial: String? = nil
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
            case .activateSpokenAudioSession:
                if let currentBackend, !currentBackend.activateSpokenAudioSession(),
                   let owner = spokenOwnerForDenial {
                    lock.lock()
                    let recoveryActions = arbiter.endSpokenAudio(owner: owner)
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

struct ParcelStreamStatusLabels: Equatable, Sendable {
    var offMuted: String
    var couldNotPlay: String
    var connecting: String
    var playing: String
    var paused: String
    var idle: String
    var messageLabels: ParcelStreamMessageLabels = .english
}

extension ParcelAudioPlaybackState {
    func localizedStatusLabel(
        enabled: Bool,
        labels: ParcelStreamStatusLabels
    ) -> String {
        guard enabled else { return labels.offMuted }
        switch self {
        case .idle:
            return labels.idle
        case .stopped, .pausedByFocus(.none):
            return labels.paused
        case .loading:
            return labels.connecting
        case .playing:
            return labels.playing
        case .ducked, .pausedByFocus, .awaitingConsent:
            return statusLabel
        case .blocked(let message), .failed(let message):
            let trimmed = message.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if trimmed.hasPrefix("Blocked non-public endpoint") {
                return labels.messageLabels.blockedNonPublicLabel()
            }
            if trimmed.hasPrefix("Blocked unsupported")
                || trimmed.contains("unsupported scheme") {
                return labels.messageLabels.unsupportedUrlLabel()
            }
            return trimmed.isEmpty ? labels.couldNotPlay : trimmed
        }
    }
}

/// Parcel stream status/error messages — Android
/// `StreamPlayer` `world_sound_stream_*` resources
/// (eca4af8b), session 1711. Templates carry positional
/// `%1$lld` / `%1$@` specifiers; a template missing its
/// specifiers (or blank) degrades to the English
/// template, which is byte-identical to Android `en`.
struct ParcelStreamMessageLabels: Equatable, Sendable {
    var resolving: String
    var reconnecting: String
    var offlineHttp: String
    var accessDeniedHttp: String
    var unavailableHttp: String
    var blockedNonPublic: String
    var blockedPolicy: String
    var noPlayableUrl: String
    var unsupportedUrl: String
    var errorDetail: String
    var statusWrapper: String

    static let english = ParcelStreamMessageLabels(
        resolving: "Resolving stream\u{2026}",
        reconnecting: "Reconnecting (%1$lld/%2$lld)\u{2026}",
        offlineHttp: "Stream offline (HTTP %1$lld)",
        accessDeniedHttp: "Stream access denied (HTTP %1$lld)",
        unavailableHttp: "Stream unavailable (HTTP %1$lld)",
        blockedNonPublic: "Blocked non-public stream URL",
        blockedPolicy: "Stream blocked by network security policy",
        noPlayableUrl: "No playable stream URL found",
        unsupportedUrl: "Unsupported stream URL (must be http:// or https://)",
        errorDetail: "Stream error: %1$@",
        statusWrapper: "Stream status: %1$@"
    )

    func resolvingLabel() -> String {
        plain(resolving, Self.english.resolving)
    }

    func reconnectingLabel(attempt: Int, maxAttempts: Int) -> String {
        render(reconnecting, Self.english.reconnecting,
               [attempt, maxAttempts])
    }

    func offlineLabel(httpCode: Int) -> String {
        render(offlineHttp, Self.english.offlineHttp, [httpCode])
    }

    func accessDeniedLabel(httpCode: Int) -> String {
        render(accessDeniedHttp, Self.english.accessDeniedHttp,
               [httpCode])
    }

    func unavailableLabel(httpCode: Int) -> String {
        render(unavailableHttp, Self.english.unavailableHttp,
               [httpCode])
    }

    func blockedNonPublicLabel() -> String {
        plain(blockedNonPublic, Self.english.blockedNonPublic)
    }

    private func blockedPolicyLabel() -> String {
        plain(blockedPolicy, Self.english.blockedPolicy)
    }

    private func noPlayableUrlLabel() -> String {
        plain(noPlayableUrl, Self.english.noPlayableUrl)
    }

    func unsupportedUrlLabel() -> String {
        plain(unsupportedUrl, Self.english.unsupportedUrl)
    }

    func errorLabel(detail: String) -> String {
        render(errorDetail, Self.english.errorDetail, [detail])
    }

    func statusLabel(detail: String) -> String {
        render(statusWrapper, Self.english.statusWrapper, [detail])
    }

    private func plain(_ value: String, _ english: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? english : value
    }

    private func render(
        _ template: String, _ english: String, _ args: [CVarArg]
    ) -> String {
        let usable = !template.isEmpty && args.indices.allSatisfy {
            template.contains("%\($0 + 1)$")
        }
        return String(format: usable ? template : english,
                      arguments: args)
    }
}

/// Mirror cycle 876 (iOS): parcel-media feedback labels,
/// mirroring Android 75c0d54c WorldScreen toggle/open
/// feedback (world_screen_parcel_media_* x11). Seam-ready:
/// no iOS parcel-media feedback emitter verified yet, so
/// no production caller is claimed; wire toggle/open
/// actions through toggleFeedback/openFeedback/
/// noMediaFeedback with labels in the in-app locale.
/// iOS parameters: touch single-window safe-area HUD/sheet
/// feedback + VoiceOver, strict-lifecycle safe (pure
/// lookup, nothing persisted). Never copied from macOS.
struct ParcelMediaFeedbackLabels: Equatable, Sendable {
    var noMediaOnTemplate: String
    var noneAvailable: String
    var opening: String
    var playing: String
    var stopped: String
    var unableOpen: String

    static let english = ParcelMediaFeedbackLabels(
        noMediaOnTemplate: "No media available on %1$@",
        noneAvailable: "No parcel media available",
        opening: "Opening parcel media",
        playing: "Playing parcel media",
        stopped: "Stopped parcel media",
        unableOpen: "Unable to open parcel media"
    )

    init(
        noMediaOnTemplate: String,
        noneAvailable: String,
        opening: String,
        playing: String,
        stopped: String,
        unableOpen: String
    ) {
        self.noMediaOnTemplate = Self.degraded(
            noMediaOnTemplate,
            english: Self.english.noMediaOnTemplate,
            rawKey: "world_screen_parcel_media_no_media_on"
        )
        self.noneAvailable = Self.degraded(
            noneAvailable,
            english: Self.english.noneAvailable,
            rawKey: "world_screen_parcel_media_none_available"
        )
        self.opening = Self.degraded(
            opening,
            english: Self.english.opening,
            rawKey: "world_screen_parcel_media_opening"
        )
        self.playing = Self.degraded(
            playing,
            english: Self.english.playing,
            rawKey: "world_screen_parcel_media_playing"
        )
        self.stopped = Self.degraded(
            stopped,
            english: Self.english.stopped,
            rawKey: "world_screen_parcel_media_stopped"
        )
        self.unableOpen = Self.degraded(
            unableOpen,
            english: Self.english.unableOpen,
            rawKey: "world_screen_parcel_media_unable_open"
        )
    }

    init(locale: Locale) {
        self.init(
            noMediaOnTemplate: L10n.World.parcelMediaNoMediaOn
                .localized(in: locale),
            noneAvailable: L10n.World.parcelMediaNoneAvailable
                .localized(in: locale),
            opening: L10n.World.parcelMediaOpening
                .localized(in: locale),
            playing: L10n.World.parcelMediaPlaying
                .localized(in: locale),
            stopped: L10n.World.parcelMediaStopped
                .localized(in: locale),
            unableOpen: L10n.World.parcelMediaUnableOpen
                .localized(in: locale)
        )
    }

    private static func degraded(
        _ value: String,
        english: String,
        rawKey: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return (trimmed.isEmpty || trimmed == rawKey)
            ? english : value
    }

    /// Android WorldScreen toggle feedback: media present
    /// toggles playing/stopped, absent reports none.
    func toggleFeedback(
        hasMedia: Bool,
        wasPlaying: Bool
    ) -> String {
        guard hasMedia else { return noneAvailable }
        return wasPlaying ? stopped : playing
    }

    /// Android WorldScreen open feedback.
    func openFeedback(opened: Bool) -> String {
        opened ? opening : unableOpen
    }

    /// Named-parcel no-media feedback; the parcel label is
    /// substituted verbatim, never localized.
    func noMediaFeedback(parcelLabel: String) -> String {
        noMediaOnTemplate.replacingOccurrences(
            of: "%1$@",
            with: parcelLabel
        )
    }

    /// Mirror cycle 877 (iOS): empty-media host feedback.
    /// A named parcel uses the Android no-media-on
    /// template (label verbatim, never localized); a
    /// blank or missing label uses none-available, so
    /// the host never renders a dangling template.
    func emptyMediaFeedback(parcelLabel: String?) -> String {
        let label = (parcelLabel ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return label.isEmpty
            ? noneAvailable
            : noMediaFeedback(parcelLabel: label)
    }
}

/// Pure-Swift presentation model for the shared top-level parcel audio HUD control.
struct ParcelAudioHudControlPresentation: Equatable, Sendable {
    var isVisible: Bool
    var isActive: Bool
    var systemImage: String
    var isConnecting: Bool
    var isEffectivelyMuted: Bool
    var nextStreamEnabled: Bool
}

/// Visibility, icon, and toggle-intent rules for `ParcelAudioHudControl`.
enum ParcelAudioHudControlPolicy {
    static let accessibilityIdentifier = "world_parcel_audio_control"
    static let minTouchTargetPt: Double = 48.0

    static func presentation(
        playbackState: ParcelAudioPlaybackState,
        hasValidatedStream: Bool,
        isParcelMuted: Bool,
        mainMuted: Bool,
        activeStreamOnly: Bool
    ) -> ParcelAudioHudControlPresentation {
        let isPlayingOrLoading = playbackState.isPlayingOrLoading
        // Declutter slice 1 (#2444, Android 256256ab):
        // error / held streams surface for recovery in
        // the normal HUD even with no validated stream;
        // idle/stopped with no stream stay hidden (no
        // permanent no-stream control). Zen
        // (activeStreamOnly) still breaks through only
        // for playing/loading.
        let needsAttention: Bool
        switch playbackState {
        case .failed, .blocked, .awaitingConsent,
             .pausedByFocus:
            needsAttention = true
        case .idle, .stopped, .loading, .playing,
             .ducked:
            needsAttention = false
        }
        let isVisible = activeStreamOnly
            ? isPlayingOrLoading
            : (isPlayingOrLoading || hasValidatedStream
                || needsAttention)
        let isConnecting = playbackState == .loading
        let isEffectivelyMuted = isParcelMuted || mainMuted
        let systemImage: String
        if isPlayingOrLoading {
            systemImage = isEffectivelyMuted ? "speaker.slash.fill" : "stop.circle.fill"
        } else {
            systemImage = "play.circle.fill"
        }
        return ParcelAudioHudControlPresentation(
            isVisible: isVisible,
            isActive: isPlayingOrLoading,
            systemImage: systemImage,
            isConnecting: isConnecting,
            isEffectivelyMuted: isEffectivelyMuted,
            nextStreamEnabled: !isPlayingOrLoading
        )
    }
}

// Linkpoint/SessionBridge.swift — thin bootstrap coordinator bridging
// linkpoint_base.ViewerSession and Kotlin StateFlow/SharedFlow streams
// into focused @MainActor @Observable domain stores.
//
// All UI state lives in the seven @Observable domain stores:
// - SessionLifecycleStore
// - TeleportStore
// - VoiceStore
// - SocialChatStore
// - CameraDirectorStore
// - CommerceInventoryStore
// - RenderingSettingsStore
//
// Zero executable `.value_` polling calls exist here: every Kotlin
// StateFlow and SharedFlow is collected reactively via `FlowBridge` in
// structured `Task` lifecycles tied to login/logout. `VoiceController.events`
// (`replay = 0`) is subscribed BEFORE `session.connect` so moderator
// self-mute banners are delivered without loss.

import AudioToolbox
import Foundation
import linkpoint_base
import simd
import SwiftUI
import UserNotifications
#if canImport(Network)
    import Network
#endif
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif
#if canImport(Network)
    import Network
#endif

@MainActor
final class SessionBridge {
    // MARK: - Scoped @Observable Domain Stores

    let lifecycleStore: SessionLifecycleStore
    let teleportStore: TeleportStore
    let voiceStore: VoiceStore
    let socialChatStore: SocialChatStore
    let cameraDirectorStore: CameraDirectorStore
    let commerceInventoryStore: CommerceInventoryStore
    let renderingSettingsStore: RenderingSettingsStore
    let experienceStore = ExperienceCacheStore()
    let eventReminderStore = EventReminderStore()
    let eventReminderNotificationCoordinator = EventReminderNotificationCoordinator()
    let mcpBridgeCoordinator = McpBridgeCoordinator()
    let scriptDebugStore = ScriptDebugStore()
    let chatIntelligenceController: ChatIntelligenceController

    /// App Store update controller (mirror cycle 76).
    var updates: AppUpdateController { lifecycleStore.updates }
    /// Serializes root App Store update alerts and LoginView post-crash
    /// sheets so only one launch modal displays at a time.
    var launchModals: LaunchModalCoordinator { lifecycleStore.launchModals }
    var sessionDisconnectNotice: NetworkHandoverRecoveryPolicy.DisconnectNotice? {
        lifecycleStore.sessionDisconnectNotice
    }

    // MARK: - Core Session & Flow Collector Lifecycle

    private final class SessionBox {
        weak var session: ViewerSession?
    }

    private struct LiveRecordingConsentGateway: RecordingConsentGateway {
        let sessionBox: SessionBox

        var capabilityStatus: CapabilityAvailability {
            sessionBox.session != nil ? .available : .unavailable
        }

        func pushRecordingConsent(_ consent: Bool, hasSession: Bool) -> RecordingConsentPushResult {
            guard hasSession, let session = sessionBox.session else { return .noSession }
            return session.setRecordingConsent(consent: consent) ? .pushed : .noSession
        }

        func nearbyRecordingConsent(hasSession: Bool) -> [NearbyAvatarConsent] {
            guard hasSession, let session = sessionBox.session else { return [] }
            return session.nearbyRecordingConsent().map { row in
                NearbyAvatarConsent(
                    id: row.id,
                    name: row.name,
                    recordingConsent: row.recordingConsent?.boolValue
                )
            }
        }
    }

    private struct LiveMotionInterpolationGateway: MotionInterpolationGateway {
        let sessionBox: SessionBox

        var capabilityStatus: CapabilityAvailability {
            sessionBox.session != nil ? .available : .unavailable
        }

        var isAvailable: Bool {
            sessionBox.session != nil
        }

        func requestMotionTick(hasSession: Bool) -> MotionTickResult {
            guard hasSession, let session = sessionBox.session else { return .noSession }
            return session.motionTick() ? .ticked : .noSession
        }
    }

    private let sessionBox: SessionBox
    private var session: ViewerSession? {
        didSet {
            sessionBox.session = session
        }
    }

    private let flowSubscriptions = FlowSubscriptionBag()
    private let agentProfileSessionHolder = EndpointPolicySessionHolder(
        policy: .publicOnly,
        timeoutIntervalForRequest: 30
    )
    private let inventorySnapshotBridge = InventorySnapshotBridge()
    /// Mirror cycle 653: retained initial-connect result
    /// (attempt token, supersede-at-dispatch, MFA
    /// single-owner). A late/duplicate login callback for
    /// a superseded or logged-out attempt is dropped
    /// instead of overwriting the current surface state.
    private var connectRetention653 = ConnectResultRetention653()
    private lazy var loginAttemptCoordinator: LoginAttemptCoordinator = {
        let coordinator = LoginAttemptCoordinator(
            timeoutMs: NetworkHandoverRecoveryPolicy.loginOverallTimeoutMs
        )
        coordinator.onTimeout = { [weak self] _, message in
            guard let self else { return }
            self.connectRetention653.clearForLogout()
            self.lifecycleStore.updateState(.failed(message: message))
        }
        return coordinator
    }()

    /// Mirror cycle 655: reconnect attempt token. A late
    /// or duplicate reconnect callback for a superseded
    /// or logged-out attempt is dropped instead of
    /// landing on the current disconnect episode.
    private var reconnectToken655 = ReconnectAttemptToken655()
    /// Shared `AVAudioSession` coordinator owned by the app shell.
    private let audioSessionCoordinator = AvAudioSessionCoordinator()
    /// Dedicated Media Filter store for parcel audio and parcel media hosts.
    let parcelMediaFilterStore: ParcelMediaFilterStore
    /// Native `AVPlayer` parcel audio controller observing `TeleportStore.currentParcel`.
    let parcelAudioPlayer: ParcelAudioPlayerController
    /// Dual-path `AVAudioEngine` in-world 3D spatial audio engine (`.HRTFHQ` +
    /// software binaural / stereo fallback).
    private lazy var inWorldAudioEngine = InWorldAudioEngine(
        audioSessionCoordinator: audioSessionCoordinator,
        diskCacheProvider: { [weak self] in
            self?.renderingSettingsStore.soundsDiskCache
        },
        viewerAssetCapabilityProvider: { [weak self] in
            self?.lifecycleStore.sessionCapabilities["ViewerAsset"]
        },
        endpointPolicyProvider: { [weak self] in
            self?.lifecycleStore.endpointSecurityPolicy ?? .publicOnly
        },
        isAssetFetchAllowed: { [weak self] in
            !(self?.socialChatStore.textModePreferences.noAssetFetch ?? false)
        },
        blacklistedSoundIdsProvider: { [weak self] in
            self?.assetBlacklistSnapshot.soundIds ?? []
        },
        objectPositionProvider: { [weak self] objectId in
            guard let self else { return nil }
            for obj in self.sceneStore.allObjects() where obj.fullId == objectId {
                let pos = self.sceneStore.worldTransform(localId: obj.localId)?.position ?? obj.position
                return BinauralHrtfMixerPolicy.Vec3(x: pos.x, y: pos.y, z: pos.z)
            }
            return nil
        },
        soundMetadataProvider: { [weak self] objectId, ownerId in
            guard let self else { return (nil, nil, false) }
            return self.resolveCachedSoundMetadata(objectId: objectId, ownerId: ownerId)
        }
    )
    /// Adaptive Cellular & iOS Low Data Mode Saver + Apple Thermal/Power observer.
    let networkDataSaverMonitor = NetworkDataSaverMonitor()
    /// Shared app-owned embedded local region runtime (HTTP 19000 / UDP 19001).
    let localRegionRuntime: LocalRegionRuntime
    /// CallKit (`CXProvider`/`CXCallController`) + fallback notification
    /// coordinator for active-call background audio persistence and incoming calls.
    private lazy var voiceCallKitCoordinator = VoiceCallKitCoordinator(
        audioSessionCoordinator: audioSessionCoordinator
    )
    /// Tracks whether the app scene is currently in `.background`.
    private var isSceneInBackground = false
    /// Active iOS WebRTC voice engine installed on `session.voice.engine`.
    private var voiceEngine: IosWebRtcVoiceEngine?
    /// On-device WebRTC playout live captions controller (SFSpeechRecognizer).
    private lazy var voiceLiveCaptionController: VoiceLiveCaptionController = {
        let controller = VoiceLiveCaptionController(
            recognizerClient: IosSpeechVoiceCaptionRecognizer(),
            setAudioTap: { [weak self] enabled, ringBuffer in
                self?.voiceEngine?.setRemotePlayoutCaptionTap(enabled: enabled, ringBuffer: ringBuffer)
            },
            initialLocale: renderingSettingsStore.appLocale,
            initialEnabled: renderingSettingsStore.accessibilitySettings.captionsMode.isInAppEnabled
        )
        controller.onStateChanged = { [weak self] captionState in
            Task { @MainActor [weak self] in
                self?.voiceStore.applyVoiceCaptionState(captionState)
                self?.spokenReadoutCoordinator.onDictationStateChanged(listening: captionState.active)
            }
        }
        return controller
    }()

    /// Native AVSpeechSynthesizer commute spoken readout coordinator.
    private lazy var spokenReadoutCoordinator: SpokenReadoutCoordinator = SpokenReadoutCoordinator(
        audioSessionCoordinator: audioSessionCoordinator,
        settingsProvider: { [weak self] in
            self?.voiceStore.soundAudioSettings ?? .default
        },
        isVoiceOrRingingActive: { [weak self] in
            guard let self else { return false }
            return self.voiceStore.voiceConnected
                || self.voiceStore.voiceConnecting
                || self.voiceStore.ringingIncomingCall != nil
        },
        isDoNotDisturb: { [weak self] in
            guard let self else { return false }
            return self.lifecycleStore.doNotDisturb
                || self.socialChatStore.notificationDoNotDisturb
        },
        mutedIdsProvider: { [weak self] in
            self?.socialChatStore.mutedResidentIds ?? []
        },
        isPrivacyShieldActive: { false },
        canShowNames: { [weak self] in
            self?.commerceInventoryStore.rlvaRestrictions.canShowNames() ?? true
        },
        canShowLocation: { [weak self] in
            self?.commerceInventoryStore.rlvaRestrictions.canShowLocation() ?? true
        },
        appLocaleProvider: { [weak self] in
            self?.renderingSettingsStore.appLocale ?? .current
        },
        isParcelAudioOwningNowPlaying: { [weak self] in
            self?.parcelAudioPlayer.ownsNowPlayingControls ?? false
        },
        onStateChanged: { [weak self] readoutState in
            self?.voiceStore.applySpokenReadoutState(readoutState)
        }
    )

    private var seenSpokenChatIds: Set<Int64> = []
    private var hasSeededSpokenChatIds = false
    private var seenSpokenScriptDialogIds: Set<String> = []
    private var hasSeededSpokenScriptDialogIds = false

    private let voiceCoordinator = VoiceParityCoordinator()
    private var voiceSpatialTickTask: Task<Void, Never>?
    private var voiceGridKey: String?
    private var voiceLastGroupTarget: (id: String, name: String)?
    private var lastObservedRegionHandle: Int64?
    private var lastObservedRegionId: String?
    private var lastObservedParcelLocalId: Int?
    private var voiceCameraForward: VoiceParityPolicy.Vec3?
    /// Asset blacklist lives in `SocialChatStore` (mirror cycle 529;
    /// unified cycle 616, G-615-1). SessionBridge is not
    /// `@Observable`, so a stored snapshot here was read by
    /// `MuteAndBlacklistView` and other blacklist snapshot readers
    /// with no invalidation, and this second store diverged from the
    /// social store's. Forwarding to the tracked
    /// `SocialChatStore.assetBlacklistSnapshot` registers the view's
    /// read with Observation, so blacklist changes invalidate exactly
    /// the readers of the snapshot.
    var assetBlacklistStore: AssetBlacklistStore {
        socialChatStore.assetBlacklistStore
    }

    var assetBlacklistSnapshot: AssetBlacklistSnapshot {
        socialChatStore.assetBlacklistSnapshot
    }

    /// Tracked conversation cards for inline direct-reply notifications (mirror cycle 532).
    private var directReplyConversations: [String: ChatDirectReplyConversation] = [:]
    /// Serialized, coalesced ICE-restart scheduler (mirror cycle 546).
    private var iceRestartScheduler = IceRestartReconnectPolicy.Scheduler()
    private var iceRestartTask: Task<Void, Never>?
    private var iceDisconnectGraceTask: Task<Void, Never>?
    private var isIceDisconnected = false
    private var currentScenePhase: IceRestartReconnectPolicy.ScenePhase = .active
    private var preservedVoiceIntent: (
        gridKey: String,
        preservedAtMs: Int,
        spatialParcelId: Int?,
        groupTarget: (id: String, name: String)?,
        channelLabel: String
    )?
    #if canImport(Network)
        private var networkPathMonitor: NWPathMonitor?
        private var lastNetworkInterfaceType: NWInterface.InterfaceType?
    #endif
    /// Dedicated iOS scene lifecycle coordinator (background diagnostics flush
    /// with bounded UIKit background task + foreground dead-session recovery).
    private lazy var lifecycleCoordinator = AppLifecycleCoordinator(
        checkSessionStatus: { [weak self] in
            self?.currentLifecycleSessionStatus() ?? .none
        },
        onSessionDisconnected: { [weak self] message in
            guard let self else { return }
            // c810: this verdict can be delivered after a newer
            // login superseded it (connecting) or already
            // reconnected (core connected again). Either way the
            // cleanup is stale: skip notice + clear, the newer
            // attempt owns account state and its own outcome.
            let liveConnected = self.latestCoreConnectionState
                == linkpoint_base.ConnectionState.connected
            guard self.sessionCleanupGeneration.phase != .connecting,
                  !liveConnected
            else {
                return
            }
            let captured = self.sessionCleanupGeneration.generation
            self.sessionCleanupGeneration.markDisconnected(
                generation: captured
            )
            guard self.sessionCleanupGeneration
                .shouldRunDisconnectCleanup(capturedGeneration: captured)
            else {
                return
            }
            let regionName = self.lifecycleStore.activeShellSession?.regionName
            self.lifecycleStore.recordUnexpectedDisconnectNotice(
                reason: message,
                regionName: regionName
            )
            self.clearLiveSessionState(nextState: .idle)
        },
        onSessionStillConnected: { [weak self] in
            self?.refreshLiveSessionSurfaces()
        },
        onForegroundAutoUpload: { [weak self] in
            self?.lifecycleStore.flushBugReportsIfAutoSend()
        }
    )
    /// Coordinator for `scenePhaseChanged(_:)` background/foreground
    /// reconciliation.
    private var bridgeLifecycleCoordinator = BridgeLifecycleCoordinator()
    /// Wave 3: seed-capability gone supervisor and monotonic circuit ping tracker.
    private var seedGoneSupervisor = SeedGoneSupervisor()
    private var circuitPingTracker = MonotonicCircuitPingPolicy.PingScheduler(now: 0)
    /// G-533-1: monotonic sit-latch, AgentPause parity, and handover coalescing executor.
    private let sitPauseHandoverExecutor = SitLatchPauseHandoverExecutor(
        clock: MachContinuousMillisecondClock()
    )
    /// Centralized RLVa runtime enforcement coordinator (run/sit locks, camera clamp,
    /// vision sphere, and foreground deferral for SetAlwaysRun / AgentUpdate).
    private let rlvaRuntimeCoordinator = RlvaRuntimeEnforcementCoordinator()
    private var pauseDebounceTask: Task<Void, Never>?
    private var rebindProbeTask: Task<Void, Never>?
    private var previousSitPauseConnectionState: SitLatchPauseHandoverPolicy.ConnectionState = .disconnected
    /// c810: generation guard so a disconnect/grid-switch cleanup
    /// delivered late (background suspension) cannot wipe account
    /// state a newer login already reloaded.
    private var sessionCleanupGeneration = SessionCleanupGenerationPolicy()
    private var sessionCleanupToken: UInt64 = 0
    #if canImport(Network)
        private let networkPathQueue = DispatchQueue(label: "app.linkpoint.viewer.network-path")
    #endif
    #if canImport(UIKit)
        /// Single UIBackgroundTaskIdentifier owned by `backgroundController`.
        private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    #endif
    /// Background session policy controller (unified finite grace window,
    /// foreground health checks, local notifications, and memory-only deferred
    /// auto-relogin).
    private lazy var backgroundController: BackgroundSessionLifecycleController = makeBackgroundController()
    /// RAM-only reconnect parameters for the active session. Never
    /// persisted to UserDefaults, Keychain, or disk; cleared on
    /// explicit logout, fatal auth failure, or process termination.
    private var reconnectContext: BackgroundGraceReconnectPolicy.InMemoryReconnectContext?
    /// Tracks whether the latest in-place auto-relogin attempt failed transiently
    /// or hit a fatal auth error while keeping `lifecycleStore.state` mounted in `.disconnected`.
    private var lastAutoReloginAttemptFailed = false
    private var lastAutoReloginFatalAuth = false
    /// Delayed post-foreground watchdog health re-check task.
    private var foregroundWatchdogTask: Task<Void, Never>?
    /// Cached latest `session.state`, `session.voice.state`, `session.voice.failure`,
    /// `session.voice.parcelVoice`, `session.region`, and `session.cameraState`
    /// values delivered reactively via `FlowBridge` (zero `.value_` polling).
    private var latestCoreConnectionState: linkpoint_base.ConnectionState?
    private var latestCoreVoiceState: linkpoint_base.VoiceSessionState?
    private var latestVoiceFailureMessage: String?
    private var latestCoreParcelVoice: linkpoint_base.ParcelVoiceInfo?
    private var latestCoreRegionInfo: linkpoint_base.RegionInfo?
    private var latestCoreCameraState: linkpoint_base.CameraState?

    /// Cached core TeleportSessionState from `session.teleportSession` StateFlow
    /// read by `SessionBridgeNavigationDriver` on `NavigationCoordinator`'s polling ticks.
    private(set) var latestCoreTeleportSession: TeleportSessionState?
    /// Cached core OmnifilterSettings from `session.omnifilterSettings` StateFlow
    /// so `exportOmnifilterRuleSet` never polls `.value_`.
    private var latestCoreOmnifilterSettings: linkpoint_base.OmnifilterSettings?
    /// Cached core PendingOffer objects keyed by offer UUID string so
    /// accept/decline and script dialog replies never poll `.value_`.
    private var latestCoreOffersById: [String: linkpoint_base.PendingOffer] = [:]
    private var latestCoreScriptDialogsById: [String: linkpoint_base.PendingOffer.ScriptDialog] = [:]
    private var latestCoreScriptPermissionsByPromptId: [String: linkpoint_base.PendingOffer.ScriptPermissions] = [:]
    private var latestCoreLoadUrlOffersByNotificationId: [String: linkpoint_base.PendingOffer.LoadUrl] = [:]
    private var latestCoreNoticesById: [UUID: linkpoint_base.GroupNotice] = [:]
    private var latestCoreInvitesById: [UUID: linkpoint_base.GroupChatInvite] = [:]
    /// Tracks the last `session.scene.version` and local IDs ingested into
    /// `renderingSettingsStore.sceneStore` so updates and kills stay reconciled.
    private var lastIngestedSceneVersion: Int64 = -1
    private var lastIngestedSceneLocalIds: Set<Int64> = []
    /// Composite sync token for the last snapshot returned by `buildLiveSceneSnapshotResult`.
    private var lastLiveSceneSyncToken: WorldLiveSceneSyncToken?
    /// Tracks `ChatEntry.id` values already evaluated for RLVa owner-say
    /// commands and those suppressed from the local chat log.
    private var processedRlvaChatEntryIds: Set<Int64> = []
    private var suppressedRlvaChatEntryIds: Set<Int64> = []
    /// Incoming 1:1 IM entries first seen while `@recvim=n`
    /// blocked their sender (session 1475). Suppression is
    /// decided at first sight, like owner-say suppression, so
    /// a restriction that starts later never retro-hides IMs
    /// already received, and one that lifts later never
    /// resurrects IMs blocked while it stood.
    private var suppressedRecvimChatEntryIds: Set<Int64> = []
    /// Pending-offer ids already surfaced this session
    /// (session 1503): a newly surfaced offer plays the
    /// offerReceived cue once; the first offers emission
    /// seeds this silently so a login backlog stays quiet.
    private var seenOfferCueIds: Set<String> = []
    private var hasSeededOfferCueIds = false
    /// Currently active built-in presence posture animation (`awayAnimId` or
    /// `busyAnimId`) started on the live simulator session.
    private var activePresenceAnimationId: UUID?
    /// Compiled keyword-alert matcher cache (session
    /// 1512): recompiled only when the persisted
    /// config or the signed-in avatar name changes,
    /// never per chat entry.
    private var cachedKeywordMatcher: KeywordAlertMatcher?
    private var cachedKeywordAvatarName: String?
    /// Last known online state per friend (session
    /// 1504): only a known offline -> online transition
    /// plays the friendOnline cue. Unknown presence
    /// never overwrites the last known state, and a
    /// friend absent from this map has no known state
    /// yet, so first sight stays silent.
    private var lastKnownFriendOnline: [UUID: Bool] = [:]
    /// Cached resolved agent display names and usernames from `session.nameStore.names`
    /// for 3D avatar name tag projection.
    private var cachedAgentNameDetails: [UUID: (displayName: String, username: String?)] = [:]
    /// Cached friend UUIDs from `session.friends` for 3D avatar name tag friend color coding.
    private var cachedFriendIds: Set<UUID> = []
    /// Whether the previous teleport-session emission
    /// was already completed (session 1504); nil before
    /// the first emission and after a nil emission, so
    /// stale completed state never cues.
    private var previousTeleportWasCompleted: Bool?
    /// Transaction-history keys already evaluated for
    /// the payment cue (session 1505): a newly
    /// recorded successful transaction plays the
    /// payment cue once; the first history emission
    /// seeds this silently so the login ledger
    /// backlog stays quiet. Keys are content-derived
    /// (timestamp/amount/type/direction/counterpart/
    /// balance-after) because the mapped record id is
    /// positional and shifts as entries prepend.
    private var seenPaymentCueKeys: Set<String> = []
    private var hasSeededPaymentCueKeys = false
    /// Group-notice ids already evaluated for the
    /// group-notice cue (session 1506): a newly
    /// appearing notice plays the cue once, but
    /// only when its timestamp is fresh -- old
    /// notices fetched on request enter the same
    /// map and must stay silent. The first notices
    /// emission seeds this silently.
    private var seenGroupNoticeCueIds: Set<UUID> = []
    private var hasSeededGroupNoticeCueIds = false

    // MARK: - Static Grid & Preference Helpers (preserved for LoginView & baseline tests)

    typealias Prefs = SessionLifecycleStore.Prefs

    static var builtInGrids: [linkpoint_base.Grid] {
        var all = [
            linkpoint_base.Grid(key: "agni", label: "Second Life (Main Grid - Agni)", loginUrl: "https://login.agni.lindenlab.com/cgi-bin/login.cgi"),
            linkpoint_base.Grid(key: "aditi", label: "Second Life Beta (Aditi)", loginUrl: "https://login.aditi.lindenlab.com/cgi-bin/login.cgi"),
            linkpoint_base.Grid(key: "osgrid", label: "OSgrid (OpenSim)", loginUrl: "https://login.osgrid.org/"),
            linkpoint_base.Grid(key: "kitely", label: "Kitely (OpenSim)", loginUrl: "https://login.kitely.com/"),
            linkpoint_base.Grid(key: LocalRegion.gridKey, label: LocalRegion.gridLabel, loginUrl: LocalRegion.localLoginURL),
        ]
        #if DEBUG
            all.append(linkpoint_base.Grid(key: "opensim-local", label: "Local OpenSim (development)", loginUrl: "http://127.0.0.1:9000/"))
        #endif
        return all
    }

    static var builtInBuyCurrencyUrls: [String: String] {
        CustomGridStore.builtInBuyCurrencyURLs
    }

    static func buyCurrencyUrl(forGridKey gridKey: String, defaults: UserDefaults = .standard) -> String? {
        CustomGridStore.buyCurrencyURL(forGridKey: gridKey, in: defaults)
    }

    static func marketplaceUrl(forGridKey gridKey: String, defaults: UserDefaults = .standard) -> String? {
        CustomGridStore.marketplaceURL(forGridKey: gridKey, in: defaults)
    }

    static var grids: [linkpoint_base.Grid] {
        builtInGrids + CustomGridStore.load().map {
            linkpoint_base.Grid(key: $0.key, label: $0.label, loginUrl: $0.loginUrl)
        }
    }

    static func migratedGridKey(_ key: String) -> String {
        SessionLifecycleStore.migratedGridKey(key)
    }

    static func allGrids(defaults: UserDefaults = .standard) -> [linkpoint_base.Grid] {
        builtInGrids + CustomGridStore.load(from: defaults).map {
            linkpoint_base.Grid(key: $0.key, label: $0.label, loginUrl: $0.loginUrl)
        }
    }

    static func gridOrigin(forKey key: String) -> LocalSimulatorAutoStartPolicy.GridOrigin {
        GridRegistry.gridOrigin(forKey: key)
    }

    static func gridOrigin(for grid: linkpoint_base.Grid) -> LocalSimulatorAutoStartPolicy.GridOrigin {
        GridRegistry.gridOrigin(forKey: grid.key, loginUrl: grid.loginUrl)
    }

    /// Strict session lookup: returns `nil` for unknown or deleted grid keys
    /// instead of falling back to Agni.
    static func strictGrid(forKey key: String) -> linkpoint_base.Grid? {
        let migrated = migratedGridKey(key)
        return grids.first { $0.key == migrated }
    }

    /// Safe UI launch lookup: resolves built-in grids, `CustomGridStore`,
    /// optional fallback custom URL, and falls back to Agni only when no
    /// stored grid exists.
    static func grid(
        forKey key: String,
        fallbackCustomUrl: String? = nil,
        fallbackLabel: String? = nil,
        defaults: UserDefaults = .standard
    ) -> linkpoint_base.Grid {
        let resolved = GridRegistry.resolve(
            gridKey: key,
            fallbackCustomUrl: fallbackCustomUrl,
            fallbackLabel: fallbackLabel,
            in: defaults
        )
        return linkpoint_base.Grid(
            key: resolved.key,
            label: resolved.label,
            loginUrl: resolved.loginUrl
        )
    }

    /// Resolves a saved profile's grid without silently reverting custom grids
    /// to Agni when `profile.customUrl` is present.
    static func grid(forProfile profile: LoginProfile) -> linkpoint_base.Grid {
        if let resolved = strictGrid(forKey: profile.gridKey) {
            return resolved
        }
        let normalizedUrl = CustomGridRecord.normalizeLoginURL(profile.customUrl)
        if !normalizedUrl.isEmpty {
            if let matched = CustomGridStore.record(forLoginURL: normalizedUrl) {
                return linkpoint_base.Grid(key: matched.key, label: matched.label, loginUrl: matched.loginUrl)
            }
            let trimmedLabel = profile.customGridLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = trimmedLabel.isEmpty
                ? CustomGridRecord.derivedLabel(fromLoginURL: normalizedUrl)
                : trimmedLabel
            return linkpoint_base.Grid(key: profile.gridKey, label: label, loginUrl: normalizedUrl)
        }
        return builtInGrids[0]
    }

    /// Resolves the user-facing grid label for a saved profile from
    /// `CustomGridStore`, built-in grids, or `profile.customUrl`.
    static func displayLabel(forProfile profile: LoginProfile) -> String {
        CustomGridStore.displayLabel(
            forProfile: profile,
            builtInLabel: { key in
                let migrated = migratedGridKey(key)
                return builtInGrids.first { $0.key == migrated }?.label
            }
        )
    }

    static func endpointSecurityPolicy(for grid: linkpoint_base.Grid) -> EndpointSecurityPolicy {
        let builtInPublicKeys: Set<String> = ["agni", "aditi", "osgrid", "kitely"]
        let isCustom = !builtInPublicKeys.contains(grid.key) && grid.key != LocalRegion.gridKey
        // s1828 (Android 13c99ecc): the active grid's own
        // transport opt-ins reach the session policy.
        // Custom grids carry the user's cleartext consent
        // (allowInsecureHTTP) and unverified-TLS toggle;
        // OSgrid/Kitely presets ship cleartext-on like
        // Android, Agni/Aditi stay strict, and no preset
        // ever relaxes TLS verification.
        let record = isCustom
            ? CustomGridStore.record(forKey: grid.key) : nil
        let presetCleartext = grid.key == "osgrid"
            || grid.key == "kitely"
        return EndpointSecurityPolicy.policyForGrid(
            key: grid.key,
            localKey: LocalRegion.gridKey,
            isCustom: isCustom,
            loginUrl: grid.loginUrl,
            allowCleartextCaps: presetCleartext
                || (record?.allowInsecureHTTP ?? false),
            allowInsecureTls: record?.allowInsecureTls ?? false
        )
    }

    static var viewerVersion: String { SessionLifecycleStore.viewerVersion }

    // MARK: - Thin Forwarding Accessors (baseline app-host test compatibility)

    var state: LoginState { lifecycleStore.state }
    var activeShellSession: ConnectedSession? { lifecycleStore.activeShellSession }
    var worldInputController: WorldInputController { renderingSettingsStore.worldInputController }
    var hardwareInputAdapter: WorldHardwareInputAdapter { renderingSettingsStore.hardwareInputAdapter }
    /// Exposes the active ephemeral notecard URLSession configuration for unit tests.
    var notecardSessionConfiguration: URLSessionConfiguration {
        commerceInventoryStore.notecardSessionConfiguration
    }

    var worldInputFocusController: WorldInputFocusController { renderingSettingsStore.worldInputFocusController }
    var pendingLoginDestination: SlurlDestination? { lifecycleStore.pendingLoginDestination }
    var pendingLoginGridResolution: SlurlGridResolution? { lifecycleStore.pendingLoginGridResolution }
    var startLocation: String { lifecycleStore.startLocation }
    var directorySearchHandler: ((GridSearchTab, String, @escaping (Result<GridSearchResultsPage, Error>) -> Void) -> Void)? {
        get { teleportStore.directorySearchHandler }
        set { teleportStore.directorySearchHandler = newValue }
    }

    var joinGroupHandler: ((UUID, @escaping (Result<Bool, Error>) -> Void) -> Void)? {
        get { teleportStore.joinGroupHandler }
        set { teleportStore.joinGroupHandler = newValue }
    }

    @discardableResult
    func handleExternalSlurl(_ rawUri: String) -> Bool {
        lifecycleStore.handleExternalSlurl(rawUri)
    }

    func consumePendingLoginDestination() {
        lifecycleStore.consumePendingLoginDestination()
    }

    var appearanceTheme: LinkpointTheme { renderingSettingsStore.appearanceTheme }
    var appearancePaletteKey: String { renderingSettingsStore.appearancePaletteKey }
    var customTheme: CustomTheme? { renderingSettingsStore.customTheme }
    var filamentLightCount: Int { renderingSettingsStore.filamentLightCount }
    var waterUnderwater: Bool { renderingSettingsStore.waterUnderwater }
    var waterFogBinding: WaterFogBinding { renderingSettingsStore.waterFogBinding }
    var projectorMaterialBinding: ProjectorMaterialBinding { renderingSettingsStore.projectorMaterialBinding }
    var spotShadowWinners: Set<Int64> { renderingSettingsStore.spotShadowWinners }
    var waterGlintBinding: WaterGlintBinding? { renderingSettingsStore.waterGlintBinding }
    var waterUnderwaterBinding: WaterUnderwaterBinding? { renderingSettingsStore.waterUnderwaterBinding }
    var projectionTextureWidthProvider: ((UUID) -> Int?)? {
        get { renderingSettingsStore.projectionTextureWidthProvider }
        set { renderingSettingsStore.projectionTextureWidthProvider = newValue }
    }

    /// Native iOS `SceneStore` conforming to `SceneCullIndex`, populated from
    /// active region object updates and queried by the Filament Metal renderer.
    var sceneStore: SceneStore { renderingSettingsStore.sceneStore }
    /// Latest live scene diagnostics snapshot published by the Filament Metal viewport.
    var sceneDiagnostics: SceneDiagnosticsSnapshot? { renderingSettingsStore.sceneDiagnostics }
    /// Latest live `SimStats (Low 140)` simulator and network telemetry snapshot (G-567-1).
    var simTelemetrySnapshot: SharedStateSimStatsPolicy.SimTelemetrySnapshot? {
        renderingSettingsStore.simTelemetrySnapshot
    }

    /// Current C.17 freshness presentation plan for `simTelemetrySnapshot`.
    var simStatsFreshnessPlan: SharedStateSimStatsPolicy.SimStatsFreshnessPlan {
        renderingSettingsStore.simStatsFreshnessPlan
    }

    /// True while `scenePhase == .active`; observed by the Metal `CADisplayLink`
    /// render loop and background workers to pause GPU submission when backgrounded.
    var isAppActive: Bool { lifecycleStore.isAppActive }

    /// Ingest a region object into the native iOS `SceneStore`.
    func ingestSceneObject(_ object: SceneCullObject) {
        renderingSettingsStore.ingestSceneObject(object)
    }

    /// Ingest a batch of region objects into the native iOS `SceneStore`.
    func ingestSceneObjects(_ objects: [SceneCullObject]) {
        renderingSettingsStore.ingestSceneObjects(objects)
    }

    /// Remove a killed region object from the native iOS `SceneStore`.
    func removeSceneObject(localId: Int64) {
        renderingSettingsStore.removeSceneObject(localId: localId)
    }

    /// Clear all region objects on region change or logout.
    func clearSceneStore() {
        lastIngestedSceneVersion = -1
        lastIngestedSceneLocalIds.removeAll()
        lastLiveSceneSyncToken = nil
        renderingSettingsStore.clearSceneStore()
        commerceInventoryStore.resetObjectPropertiesForRegionChange()
    }

    /// Record a live `SceneDiagnosticsSnapshot` produced by the Filament Metal renderer.
    func noteSceneDiagnostics(_ snapshot: SceneDiagnosticsSnapshot) {
        renderingSettingsStore.noteSceneDiagnostics(snapshot)
    }

    /// Clear live scene diagnostics on logout.
    func clearSceneDiagnostics() {
        renderingSettingsStore.clearSceneDiagnostics()
    }

    /// Ingest a live `SimStats (Low 140)` packet into `RenderingSettingsStore`,
    /// gated by `isAppActive` and current region coordinates.
    @discardableResult
    func ingestSimStatsPacket(
        regionWords: [UInt32],
        statBlocks: [(id: UInt32, value: Double)],
        declaredStatCount: Int,
        pingRttMs: Int64? = nil,
        circuitCounters: SharedStateSimStatsPolicy.CircuitCounters? = nil,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000.0)
    ) -> Result<
        SharedStateSimStatsPolicy.SimTelemetrySnapshot,
        SharedStateSimStatsPolicy.TelemetryRejection
    >? {
        renderingSettingsStore.ingestSimStats(
            regionWords: regionWords,
            statBlocks: statBlocks,
            declaredStatCount: declaredStatCount,
            pingRttMs: pingRttMs,
            circuitCounters: circuitCounters,
            nowMs: nowMs,
            sceneActive: isAppActive
        )
    }

    /// Clear live simulator telemetry immediately on logout or region change.
    func clearSimTelemetry(resetRegion: Bool = false) {
        renderingSettingsStore.clearSimTelemetry(resetRegion: resetRegion)
    }

    func setPalette(_ key: String) {
        renderingSettingsStore.setPalette(key)
    }

    func setShadowDetail(_ level: Int) {
        renderingSettingsStore.setShadowDetail(level)
    }

    func updateWaterSettings(_ settings: WaterFogSettings) {
        renderingSettingsStore.updateWaterSettings(settings)
    }

    func updateLight(
        localId: Int64,
        position: [Double],
        params: LightParams,
        image: LightImageParams? = nil,
        scale: [Double]? = nil,
        rotation: CameraQuat = .identity,
        isMoving: Bool = false,
        isSelected: Bool = false
    ) {
        renderingSettingsStore.updateLight(
            localId: localId,
            position: position,
            params: params,
            image: image,
            scale: scale,
            rotation: rotation,
            isMoving: isMoving,
            isSelected: isSelected
        )
    }

    func clearLights() {
        renderingSettingsStore.clearLights()
    }

    @discardableResult
    func syncFilamentLights(
        cameraPosition: [Double],
        cameraAt: [Double] = [0, 0, -1],
        farClip: Double = lightFarClip,
        frameInterval: Double,
        deferred: Bool = true,
        localLightCount: Int = localLightCountDefault,
        lightDirectionZ: Double = WaterFog.defaultLightDirectionZ,
        lightDiffuse: [Double]? = nil,
        lightDirection: [Double]? = nil,
        surfaceAmbient: [Double]? = nil
    ) -> [FilamentLightSyncAction] {
        renderingSettingsStore.syncFilamentLights(
            cameraPosition: cameraPosition,
            cameraAt: cameraAt,
            farClip: farClip,
            frameInterval: frameInterval,
            deferred: deferred,
            localLightCount: localLightCount,
            lightDirectionZ: lightDirectionZ,
            lightDiffuse: lightDiffuse,
            lightDirection: lightDirection,
            surfaceAmbient: surfaceAmbient
        )
    }

    func refreshMinimap() {
        teleportStore.refreshMinimap()
    }

    func directorTick() {
        cameraDirectorStore.directorTick()
    }

    // MARK: - Wave 3: Caps Gone & Monotonic Circuit Ping

    func classifySeedCapabilityStatus(_ status: Int) -> CapsGonePolicy.FetchOutcome {
        let outcome = CapsGonePolicy.classifySeedFetch(status: status)
        if case .ok = outcome {
            seedGoneSupervisor.seedFetchSucceeded()
        }
        return outcome
    }

    func recordCircuitPacketReceived(nowMs: Int64) {
        circuitPingTracker.onPacketReceived(now: nowMs)
    }

    func checkCircuitPing(
        nowMs: Int64,
        oldestUnacked: Int
    ) -> MonotonicCircuitPingPolicy.PingAction {
        circuitPingTracker.check(now: nowMs, oldestUnacked: oldestUnacked)
    }

    // MARK: - Init & Store Wiring

    private let directoryGateway: any DirectorySearchGateway
    private let parcelAdminGateway: any ParcelAdminGateway
    private let regionEstateGateway: any RegionEstateGateway
    private let gatewayAnchor: SessionGatewayAnchor

    private final class SessionGatewayAnchor {
        weak var bridge: SessionBridge?
    }

    private struct DirectoryBridgeError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    init(
        recordingConsentGateway: (any RecordingConsentGateway)? = nil,
        motionGateway: (any MotionInterpolationGateway)? = nil,
        streamingGateway: (any AssetStreamingGateway)? = nil,
        directoryGateway: (any DirectorySearchGateway)? = nil,
        parcelAdminGateway: (any ParcelAdminGateway)? = nil,
        regionEstateGateway: (any RegionEstateGateway)? = nil,
        residentProfileGateway: (any ResidentProfileGateway)? = nil,
        objectPropertiesGateway: (any ObjectPropertiesGateway)? = nil,
        objectCommerceGateway: (any ObjectCommerceGateway)? = nil,
        taskInventoryGateway: (any TaskInventoryGateway)? = nil,
        groupChatModerationGateway: (any GroupChatModerationGateway)? = nil,
        localRegionRuntime: LocalRegionRuntime? = nil
    ) {
        self.localRegionRuntime = localRegionRuntime ?? LocalRegionRuntime()
        installDiagnosticsCrashHandlers()
        let sessionBox = SessionBox()
        self.sessionBox = sessionBox
        let anchor = SessionGatewayAnchor()
        self.gatewayAnchor = anchor

        let resolvedObjectProperties: any ObjectPropertiesGateway = objectPropertiesGateway
            ?? LiveObjectPropertiesGateway(
                hasSessionProvider: { anchor.bridge?.session != nil },
                supportsObjectPropertiesProvider: {
                    anchor.bridge?.commerceInventoryStore.baseCapabilities.objectProperties ?? false
                },
                cachedPropertiesProvider: { localId in
                    anchor.bridge?.cachedObjectPropertiesSnapshot(localId: localId)
                },
                requestPropertiesHandler: { localId in
                    anchor.bridge?.enqueueObjectPropertiesRefresh(localId: localId) ?? false
                }
            )
        let resolvedObjectCommerce: any ObjectCommerceGateway = objectCommerceGateway
            ?? LiveObjectCommerceGateway(
                hasSessionProvider: { sessionBox.session != nil },
                supportsBuyProvider: {
                    guard let session = sessionBox.session else { return false }
                    return Self.sessionSupportsBuyObject(session)
                },
                buyHandler: { localId, saleType, salePrice in
                    guard let session = sessionBox.session else { return .disconnected }
                    return await Self.invokeBuyObject(
                        on: session,
                        localId: localId,
                        saleType: saleType,
                        salePrice: salePrice,
                        categoryId: nil
                    )
                }
            )

        let resolvedTaskInventory: any TaskInventoryGateway = taskInventoryGateway
            ?? LiveTaskInventoryGateway(
                hasSessionProvider: { anchor.bridge?.session != nil },
                supportsReadProvider: {
                    guard let caps = anchor.bridge?.commerceInventoryStore.baseCapabilities else { return false }
                    return caps.taskInventoryRead || caps.taskInventory
                },
                supportsCopyProvider: {
                    guard let caps = anchor.bridge?.commerceInventoryStore.baseCapabilities else { return false }
                    return caps.taskInventoryCopy || caps.taskInventory
                },
                supportsRemoveProvider: {
                    guard let caps = anchor.bridge?.commerceInventoryStore.baseCapabilities else { return false }
                    return caps.taskInventoryRemove || caps.taskInventory
                },
                cachedContentsProvider: { localId in
                    guard let bridge = anchor.bridge else { return nil }
                    if let cached = bridge.commerceInventoryStore.taskInventoryByLocalId[localId], !cached.isEmpty {
                        return cached
                    }
                    guard let entries = bridge.commerceInventoryStore.onTaskInventoryItems?(localId) else {
                        return bridge.commerceInventoryStore.taskInventoryByLocalId[localId]
                    }
                    return entries.map { entry in
                        ShoppingTaskItem(
                            itemId: entry.id,
                            name: entry.name,
                            assetType: entry.assetType,
                            typeLabel: entry.isScript ? "Script" : InventoryActionLogic.assetTypeLabel(entry.assetType),
                            nextOwnerMask: entry.canCopy ? 0x0000_8000 : 0,
                            assetId: entry.assetId,
                            ownerMask: entry.ownerMask
                        )
                    }
                },
                requestContentsHandler: { localId in
                    anchor.bridge?.commerceInventoryStore.onRequestTaskInventory?(localId) ?? false
                },
                copyToInventoryHandler: { localId in
                    guard let bridge = anchor.bridge else { return .noSession }
                    guard let rootId = bridge.commerceInventoryStore.inventorySnapshot.rootId else {
                        return .failed("Inventory root folder is not loaded yet.")
                    }
                    let items = bridge.commerceInventoryStore.taskInventoryContents(localId: localId) ?? []
                    guard !items.isEmpty else {
                        return .failed("No task inventory items to copy.")
                    }
                    var copiedCount = 0
                    for item in items where bridge.commerceInventoryStore.onCopyTaskInventoryToFolder?(localId, item.itemId, rootId) == true {
                        copiedCount += 1
                    }
                    return copiedCount > 0
                        ? .succeeded("Copied \(copiedCount) \(copiedCount == 1 ? "item" : "items") to Inventory.")
                        : .failed("Could not copy object contents to Inventory.")
                },
                copyAndWearHandler: { localId in
                    guard let bridge = anchor.bridge else { return .noSession }
                    let items = bridge.commerceInventoryStore.taskInventoryContents(localId: localId) ?? []
                    guard !items.isEmpty else {
                        return .failed("No task inventory items to copy and wear.")
                    }
                    let objectName = bridge.commerceInventoryStore.objectProperties(localId: localId)?.name
                        ?? "Object \(localId)"
                    let ids = items.map(\.itemId)
                    Task { @MainActor in
                        _ = await bridge.commerceInventoryStore.copyAndWearTaskInventory(
                            localId: localId,
                            objectName: objectName,
                            itemIds: ids
                        )
                    }
                    return .succeeded(ContentsActionsPolicy.copyingAndWearStatus)
                },
                copyItemHandler: { localId, item in
                    guard let bridge = anchor.bridge else { return .noSession }
                    guard let rootId = bridge.commerceInventoryStore.inventorySnapshot.rootId else {
                        return .failed("Inventory root folder is not loaded yet.")
                    }
                    let ok = bridge.commerceInventoryStore.onCopyTaskInventoryToFolder?(localId, item.itemId, rootId) ?? false
                    return ok
                        ? .succeeded(ContentsActionsPolicy.copiedItemStatus(name: item.name))
                        : .failed("Could not copy \"\(item.name)\" to Inventory.")
                },
                removeItemHandler: { localId, item in
                    guard let bridge = anchor.bridge else { return .noSession }
                    Task { @MainActor in
                        _ = await bridge.commerceInventoryStore.removeTaskInventoryItem(
                            localId: localId,
                            itemId: item.itemId
                        )
                    }
                    return .succeeded(ContentsActionsPolicy.removedStatus(name: item.name))
                }
            )

        let lifecycle = SessionLifecycleStore()
        let teleport = TeleportStore()
        let commerce = CommerceInventoryStore(
            objectPropertiesGateway: resolvedObjectProperties,
            objectCommerceGateway: resolvedObjectCommerce,
            taskInventoryGateway: resolvedTaskInventory
        )
        let social = SocialChatStore()
        let camera = CameraDirectorStore()

        let resolvedRecordingConsent: any RecordingConsentGateway = recordingConsentGateway
            ?? LiveRecordingConsentGateway(sessionBox: sessionBox)
        let resolvedMotion: any MotionInterpolationGateway = motionGateway
            ?? LiveMotionInterpolationGateway(sessionBox: sessionBox)
        let resolvedStreaming: any AssetStreamingGateway = streamingGateway
            ?? LiveViewerAssetStreamingGateway(
                textureFetchSource: commerce.textureFetchSource,
                capabilityUrlProvider: { anchor.bridge?.lifecycleStore.sessionCapabilities["ViewerAsset"] },
                endpointPolicyProvider: { anchor.bridge?.lifecycleStore.endpointSecurityPolicy ?? .publicOnly },
                hasSessionProvider: { anchor.bridge?.session != nil }
            )
        let resolvedDirectory: any DirectorySearchGateway = directoryGateway
            ?? LinkpointBaseDirectorySearchGateway(
                sessionProvider: { anchor.bridge?.session },
                groupMembershipsProvider: { anchor.bridge?.socialChatStore.groupMemberships ?? [] }
            )
        let resolvedParcelAdmin: any ParcelAdminGateway = parcelAdminGateway
            ?? LinkpointBaseParcelAdminGateway(
                sessionProvider: { anchor.bridge?.session }
            )
        let resolvedRegionEstate: any RegionEstateGateway = regionEstateGateway
            ?? LinkpointBaseRegionEstateGateway(
                sessionProvider: { anchor.bridge?.session }
            )
        let httpProfileGateway = LiveAgentProfileGateway(
            capabilityUrlProvider: { anchor.bridge?.lifecycleStore.sessionCapabilities["AgentProfile"] },
            endpointPolicyProvider: { anchor.bridge?.lifecycleStore.endpointSecurityPolicy ?? .publicOnly },
            hasSessionProvider: { anchor.bridge?.session != nil },
            hasUdpFallbackProvider: { anchor.bridge?.session != nil },
            udpFallback: { avatarId in
                await anchor.bridge?.fetchCoreUdpResidentProfile(avatarId: avatarId)
            }
        )

        self.directoryGateway = resolvedDirectory
        self.parcelAdminGateway = resolvedParcelAdmin
        self.regionEstateGateway = resolvedRegionEstate
        self.lifecycleStore = lifecycle
        self.teleportStore = teleport
        self.voiceStore = VoiceStore(recordingConsentGateway: resolvedRecordingConsent)
        self.socialChatStore = social
        self.cameraDirectorStore = camera
        self.commerceInventoryStore = commerce
        self.renderingSettingsStore = RenderingSettingsStore(
            motionGateway: resolvedMotion,
            streamingGateway: resolvedStreaming
        )
        let mediaFilter = ParcelMediaFilterStore()
        self.parcelMediaFilterStore = mediaFilter
        self.parcelAudioPlayer = ParcelAudioPlayerController(
            audioSessionCoordinator: audioSessionCoordinator,
            mediaFilterStore: mediaFilter
        )
        self.chatIntelligenceController = ChatIntelligenceController(
            selfDisplayNameProvider: { [weak lifecycle] in
                lifecycle?.signedInDisplayName
            }
        )

        anchor.bridge = self
        self.socialChatStore.residentProfileGateway = residentProfileGateway
            ?? LiveResidentProfileGateway(bridge: self, agentProfileFallback: httpProfileGateway)
        self.socialChatStore.groupChatModerationGateway = groupChatModerationGateway
            ?? LiveGroupChatModerationGateway(
                capabilityUrlProvider: { anchor.bridge?.lifecycleStore.sessionCapabilities["ChatSessionRequest"] },
                endpointPolicyProvider: { anchor.bridge?.lifecycleStore.endpointSecurityPolicy ?? .publicOnly },
                hasSessionProvider: { anchor.bridge?.session != nil }
            )

        wireStoreCallbacks()
        wireMcpBridgeHostActions()
        self.parcelAudioPlayer.onParcelAudioStateChanged = { [weak self] state in
            self?.voiceStore.applyParcelAudioState(state)
        }
        self.parcelAudioPlayer.onStreamEnabledChanged = { [weak self] enabled in
            guard let self, self.voiceStore.soundAudioSettings.parcelStreamEnabled != enabled else { return }
            self.voiceStore.setParcelStreamEnabled(enabled)
        }
        self.parcelAudioPlayer.attach(
            teleportStore: teleportStore,
            endpointPolicyProvider: { [weak self] in
                self?.lifecycleStore.endpointSecurityPolicy ?? .publicOnly
            },
            soundSettings: voiceStore.soundAudioSettings
        )
        self.audioSessionCoordinator.onMediaAudioStateChanged = { [weak self] state, suspension in
            self?.parcelAudioPlayer.applyMediaAudioState(state, suspension: suspension)
        }
        self.audioSessionCoordinator.onInWorldAudioStateChanged = { [weak self] state, suspension in
            self?.inWorldAudioEngine.applyMediaAudioState(state, suspension: suspension)
        }
        self.parcelAudioPlayer.onNowPlayingOwnershipChanged = { [weak self] owns in
            self?.spokenReadoutCoordinator.onParcelNowPlayingOwnershipChanged(parcelOwnsNowPlaying: owns)
        }
        self.voiceStore.onSkipSpokenReadout = { [weak self] in
            self?.spokenReadoutCoordinator.skipCurrent()
        }
        self.voiceStore.onToggleSpokenReadoutMuted = { [weak self] in
            _ = self?.spokenReadoutCoordinator.toggleMuted()
        }
        self.voiceStore.onSetSpokenReadoutMuted = { [weak self] muted in
            self?.spokenReadoutCoordinator.setMuted(muted)
        }
        self.spokenReadoutCoordinator.onSettingsChanged(self.voiceStore.soundAudioSettings)
        self.networkDataSaverMonitor.onStateChanged = { [weak self] in
            self?.syncDataSaverPolicyToRuntime()
        }
        self.networkDataSaverMonitor.startMonitoring()
        self.syncDataSaverPolicyToRuntime()
        // Dispatch AVAudioSession route, interruption, and audio-focus suspension updates on MainActor.
        self.audioSessionCoordinator.onRouteChanged = { [weak self] _ in
            self?.inWorldAudioEngine.handleAudioRouteChanged()
        }
        self.inWorldAudioEngine.onSpatialStatusChanged = { [weak self] status in
            self?.voiceStore.applySpatialAudioStatus(status)
        }
        self.inWorldAudioEngine.onSoundHistoryChanged = { [weak self] entries in
            self?.voiceStore.applySoundExplorerEntries(entries)
        }
        self.inWorldAudioEngine.applySoundAudioSettings(self.voiceStore.soundAudioSettings)
        self.voiceStore.applySpatialAudioStatus(self.inWorldAudioEngine.currentSpatialStatus)
        self.audioSessionCoordinator.onInterruptionChanged = { [weak self] interrupted in
            guard let self else { return }
            self.voiceStore.applyVoiceAudioInterrupted(interrupted)
            self.voiceLiveCaptionController.onAudioInterruptionChanged(interrupted)
            self.inWorldAudioEngine.handleAudioInterruption(interrupted)
            if interrupted {
                _ = self.voiceCoordinator.onAudioInterruption(true)
                self.voiceStore.applyPushToTalkActive(false)
                self.reconcileVoiceMicrophoneForAudioFocus(suspended: true)
            } else {
                self.reconcileVoiceMicrophoneForAudioFocus(
                    suspended: self.audioSessionCoordinator.isVoiceAudioSuspended
                )
                self.resumeDeferredIceRestartIfNeeded(trigger: .audioInterruptionEnded)
            }
        }
        self.audioSessionCoordinator.onFocusSuspensionChanged = { [weak self] suspended in
            guard let self else { return }
            self.voiceStore.applyVoiceAudioInterrupted(suspended)
            self.reconcileVoiceMicrophoneForAudioFocus(suspended: suspended)
        }
        #if os(iOS) || os(visionOS)
            // Forward CallKit / AVAudioSession activation changes synchronously to WebRTC's RTCAudioSession.
            self.audioSessionCoordinator.onAudioSessionActivationChanged = { [weak self] active, audioSession in
                if active {
                    IosWebRtcVoiceEngine.handleAudioSessionDidActivate(audioSession)
                    Task { @MainActor [weak self] in
                        self?.spokenReadoutCoordinator.onVoiceOrCallBecameActive()
                    }
                } else {
                    IosWebRtcVoiceEngine.handleAudioSessionDidDeactivate(audioSession)
                }
            }
        #endif
        // Register the LINKPOINT_VOICE_INCOMING_CALL, ChatDirectReplyPolicy, and
        // EVENT_TELEPORT_REMINDER notification categories in a single atomic
        // batch, multiplex UNUserNotificationCenter responses, and bind CallKit
        // credential resolution, accept, decline, ringing sync, mute, and
        // end-call actions.
        self.registerAllNotificationCategories()
        self.eventReminderNotificationCoordinator.onTeleportSlurl = { [weak self] slurl in
            _ = self?.handleExternalSlurl(slurl)
        }
        self.eventReminderNotificationCoordinator.onSnoozeReminder = { [weak self] reminderId, minutes in
            guard let self,
                  let snoozed = self.eventReminderStore.snooze(
                      id: reminderId,
                      byMinutes: minutes,
                      notify: false
                  )
            else {
                return
            }
            let locale = self.renderingSettingsStore.appLocale
            _ = await self.eventReminderNotificationCoordinator.scheduleNotification(
                for: snoozed,
                locale: locale
            )
        }
        self.eventReminderStore.onReminderCancelled = { [weak self] reminderId in
            self?.eventReminderNotificationCoordinator.cancelNotification(for: reminderId)
        }
        #if canImport(UserNotifications)
            self.voiceCallKitCoordinator.onUnhandledNotificationResponse = { [weak self] response, completionHandler in
                guard let self else { return false }
                if self.handleSpokenReadoutNotificationResponse(
                    response,
                    completionHandler: completionHandler
                ) {
                    return true
                }
                if self.eventReminderNotificationCoordinator.handleNotificationResponse(
                    response,
                    completionHandler: completionHandler
                ) {
                    return true
                }
                return self.handleDirectReplyNotificationResponse(
                    response,
                    completionHandler: completionHandler
                )
            }
        #endif
        self.voiceCallKitCoordinator.credentialResolver = { [weak self] call in
            guard let self else { return nil }
            let coreSession = await MainActor.run { self.session }
            guard let coreSession, let sessionId = Uuid.companion.parse(text: call.sessionId.uuidString) else {
                return nil
            }
            do {
                guard let resolved = try await coreSession.voice.acceptVoiceCallInvite(sessionId: sessionId) else {
                    return nil
                }
                return (channelUri: resolved.channelUri, credentials: resolved.channelCredentials)
            } catch {
                return nil
            }
        }
        self.voiceCallKitCoordinator.onAcceptCall = { [weak self] call, channelUri, credentials, label in
            self?.voiceStore.clearRingingIncomingCall(matching: call.callId)
            self?.performMultiagentJoin(
                sessionId: call.sessionId.uuidString.lowercased(),
                channelUri: channelUri,
                credentials: credentials,
                label: label,
                isIceRetry: false,
                reportOutgoingToCallKit: false
            )
        }
        self.voiceCallKitCoordinator.onDeclineInvite = { [weak self] call in
            self?.declineIncomingVoiceCallInvite(call)
        }
        self.voiceCallKitCoordinator.onRingingStateChanged = { [weak self] ringing in
            self?.voiceStore.syncRingingIncomingCall(ringing)
        }
        self.voiceCallKitCoordinator.onMuteChanged = { [weak self] muted in
            self?.setMicrophoneMuted(muted, fromCallKit: true)
        }
        self.voiceCallKitCoordinator.onEndCall = { [weak self] in
            self?.leaveVoice(userInitiated: true, isDisconnect: false, fromCallKit: true)
        }
        startNetworkHandoverMonitor()
        // Clear any volatile in-memory reconnect credential and end
        // any active background task immediately when the process
        // terminates (no password ever survives process lifetime).
        #if canImport(UIKit)
            let terminateNotification = UIApplication.willTerminateNotification
        #elseif canImport(AppKit)
            let terminateNotification = NSApplication.willTerminateNotification
        #endif
        #if canImport(UIKit) || canImport(AppKit)
            NotificationCenter.default.addObserver(
                forName: terminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    self.backgroundController.clearForLogoutOrAltSwitch()
                    self.clearReconnectContextAndBackgroundTask()
                }
            }
        #endif
        renderingSettingsStore.loadRememberedPreLoginSettings(account: lifecycleStore.rememberedAccount)
        lifecycleStore.appLocaleProvider = { [weak self] in
            self?.renderingSettingsStore.appLocale ?? .current
        }
        teleportStore.localeProvider = { [weak self] in
            self?.renderingSettingsStore.appLocale ?? .current
        }
        lifecycleStore.refreshDiagnosticsState()
        lifecycleStore.flushBugReportsIfAutoSend()
        _ = backgroundController
        // Start observing GameController connect/disconnect so
        // `connectedGamepads`, `gamepadLive`, and press-to-rebind
        // capture work immediately when Settings or World opens.
        renderingSettingsStore.hardwareInputAdapter.start()
        wireSitPauseHandoverExecutor()
        startNetworkPathMonitor()
    }

    private func wireStoreCallbacks() {
        // Lifecycle callbacks
        lifecycleStore.onLoginRequested = { [weak self] grid, name, password, start, mfaToken, rememberName, savePassword, allowInsecureHTTP in
            self?.login(
                grid: grid,
                name: name,
                password: password,
                start: start,
                mfaToken: mfaToken,
                rememberName: rememberName,
                savePassword: savePassword,
                allowInsecureHTTP: allowInsecureHTTP
            )
        }
        lifecycleStore.onCancelLoginRequested = { [weak self] in
            self?.cancelLogin()
        }
        lifecycleStore.onLogoutRequested = { [weak self] in
            self?.logout()
        }
        lifecycleStore.onReconnectRequested = { [weak self] password, mfaToken in
            self?.reconnectSession(password: password, mfaToken: mfaToken)
        }
        lifecycleStore.onBaseRecoveryRetryRequested648 = { [weak self] in
            self?.retryBaseRecovery648() ?? false
        }
        lifecycleStore.onQueueInSessionTeleport = { [weak self] dest in
            self?.teleportStore.queueTeleportPrompt(dest)
        }
        lifecycleStore.onSceneBecameActive = { [weak self] in
            self?.resyncOnForeground()
        }
        lifecycleStore.onScenePhaseChanged = { [weak self] phase in
            self?.handleScenePhaseChanged(phase)
        }
        lifecycleStore.onCapabilitiesChanged = { [weak self] caps in
            guard let self else { return }
            let policy = self.lifecycleStore.endpointSecurityPolicy
            self.commerceInventoryStore.applyEndpointSecurityPolicy(policy)
            self.renderingSettingsStore.updateEndpointSecurityPolicy(policy)
            self.socialChatStore.applyEndpointSecurityPolicy(policy)
            self.commerceInventoryStore.applyCapabilities(caps)
            self.renderingSettingsStore.applyCapabilities(caps)
            self.socialChatStore.applyCapabilities(caps)
            self.experienceStore.configureGateway(
                LiveExperienceCapabilityGateway(
                    capabilitiesProvider: { [weak self] in
                        self?.lifecycleStore.sessionCapabilities ?? [:]
                    },
                    endpointPolicyProvider: { [weak self] in
                        self?.lifecycleStore.endpointSecurityPolicy ?? .publicOnly
                    },
                    onCapabilityGone: { [weak self] key, goneUrl in
                        self?.lifecycleStore.forgetGoneCapability(key, matching: goneUrl)
                    }
                )
            )
            self.experienceStore.applyCapabilities(
                caps,
                policy: policy,
                hasSession: self.lifecycleStore.activeShellSession != nil || self.session != nil
            )
        }
        lifecycleStore.onBackgroundSessionSettingsChanged = { [weak self] next in
            self?.backgroundController.updateSettings(next)
        }
        lifecycleStore.onSwitchSavedAccount = { [weak self] in
            guard let self else { return }
            // c810: never clear account-scoped reconnect state
            // while a session is connected; a stale switch
            // landing after reconnect must not wipe it. The
            // intentional connected alt-switch goes through
            // logout + login, which supersedes by generation.
            guard self.sessionCleanupGeneration
                .shouldClearAccountStateOnGridSwitch(
                    capturedGeneration: self.sessionCleanupToken
                )
            else {
                return
            }
            self.lifecycleStore.resetNotificationPresentation()
            self.backgroundController.clearForLogoutOrAltSwitch()
            self.clearReconnectContextAndBackgroundTask()
        }
        lifecycleStore.onAltSwitchAutoLoginRequested = { [weak self] gridKey, customUrl, customLabel, name, password, start, allowInsecureHTTP in
            guard let self else { return }
            let targetGrid = Self.grid(
                forKey: gridKey,
                fallbackCustomUrl: customUrl.isEmpty ? nil : customUrl,
                fallbackLabel: customLabel.isEmpty ? nil : customLabel
            )
            self.logout { [weak self] in
                self?.login(
                    grid: targetGrid,
                    name: name,
                    password: password,
                    start: start,
                    mfaToken: "",
                    rememberName: true,
                    savePassword: true,
                    allowInsecureHTTP: allowInsecureHTTP
                )
            }
        }
        lifecycleStore.onRemoveSavedAccount = { [weak self] profile in
            self?.commerceInventoryStore.outfitLookbookStore.clearAccountData(
                gridKey: profile.gridKey,
                name: profile.name
            )
            OfflineOutboxStore.shared.clearAccount(
                gridKey: profile.gridKey,
                accountName: profile.name
            )
        }
        lifecycleStore.onPlayAlertFeedback = { [weak self] in
            self?.playAlertFeedback()
        }
        lifecycleStore.onSyncNotificationRead = { [weak self] notificationId in
            self?.socialChatStore.markNotificationRead(id: notificationId)
            self?.syncNotificationReadWithSession(id: notificationId)
        }
        lifecycleStore.onSyncWebLinkOpened = { [weak self] notificationId in
            self?.socialChatStore.markWebLinkOpened(id: notificationId)
            self?.syncWebLinkOpenedWithSession(id: notificationId)
        }
        socialChatStore.onLiveWebLinkNotification = { [weak self] record in
            self?.lifecycleStore.notificationPresentation.onLiveNotification(record)
        }
        lifecycleStore.isConversationOpenProvider = { [weak self] conversation in
            self?.socialChatStore.isConversationVisible(conversation) ?? false
        }
        socialChatStore.onLiveDirectMessageToast = { [weak self] id, partnerId, partnerName, body, timestampMs, isMuted in
            guard let self, self.lifecycleStore.notifyPrivateIM else { return }
            self.lifecycleStore.notificationPresentation.onLiveDirectMessage(
                id: id,
                partnerId: partnerId,
                partnerName: partnerName,
                body: body,
                timestampMs: timestampMs,
                isMuted: isMuted
            )
        }
        socialChatStore.onLiveGroupMessageToast = { [weak self] id, groupId, groupName, senderName, body, timestampMs, isMuted, isSnoozed in
            guard let self, self.lifecycleStore.notifyGroupChat else { return }
            self.lifecycleStore.notificationPresentation.onLiveGroupMessage(
                id: id,
                groupId: groupId,
                groupName: groupName,
                senderName: senderName,
                body: body,
                timestampMs: timestampMs,
                isMuted: isMuted,
                isSnoozed: isSnoozed
            )
        }
        socialChatStore.onLiveSimulatorAlertNotification = { [weak self] record, extraParams in
            guard let self else { return }
            let currentRegion = self.teleportStore.minimapSnapshot?.regionName
                ?? self.lifecycleStore.activeShellSession?.regionName
            let result = self.lifecycleStore.handleSimulatorAlert(
                record,
                extraParams: extraParams,
                currentRegionName: currentRegion
            )
            if result.record.id != record.id
                || result.record.body != record.body
                || result.record.modal != record.modal {
                self.socialChatStore.upsertNotification(result.record, replacingId: record.id)
            }
        }
        lifecycleStore.onRegionRestartActivated = { [weak self] state in
            self?.commerceInventoryStore.ensureRegionRestartLandmarksLoaded(
                forNotificationId: state.notificationId
            )
        }

        // Minimap / Grid Search / Heading providers (teleport state & completion
        // are owned exclusively by NavigationCoordinator).
        teleportStore.onRegionNameChanged = { [weak self] regionName in
            guard let self else { return }
            self.lifecycleStore.updateConnectedRegionName(regionName)
            _ = self.lifecycleStore.handleRegionHandshake(
                regionName: regionName,
                regionId: self.lastObservedRegionId
            )
        }
        teleportStore.drawDistanceProvider = { [weak self] in
            Double(self?.renderingSettingsStore.drawDistance ?? Int(RadarAlertEngine.defaultDrawRangeMetres))
        }
        teleportStore.radarDisplayNameProvider = { [weak self] rawName in
            guard let self else {
                let trimmed = rawName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return trimmed.isEmpty ? "Unknown resident" : trimmed
            }
            return RlvaUiGateDecision.displayResidentName(
                rawName,
                store: self.commerceInventoryStore.rlvaRestrictions
            ) ?? "Unknown resident"
        }
        teleportStore.onRadarAlert = { [weak self] event in
            self?.lifecycleStore.consumeViewerNotice(
                message: event.message,
                category: .general
            )
            self?.spokenReadoutCoordinator.enqueueRadarAlert(event)
        }
        teleportStore.onNearbyResidentsForProfilePrefetch = { [weak self] residentIds in
            guard let self else { return }
            self.socialChatStore.prefetchProfilesForRadar(ids: residentIds)
            guard let snapshot = self.teleportStore.minimapSnapshot else { return }
            for marker in snapshot.markers {
                guard let uuid = UUID(uuidString: marker.id),
                      let bornOn = self.socialChatStore.cachedBornOn(for: uuid) else {
                    continue
                }
                self.teleportStore.evaluateYoungAvatarAlert(
                    residentId: uuid,
                    residentName: marker.name ?? "Unknown resident",
                    bornOn: bornOn
                )
            }
        }
        socialChatStore.onProfileBornOnCached = { [weak self] residentId, bornOn in
            guard let self,
                  let snapshot = self.teleportStore.minimapSnapshot,
                  let marker = snapshot.markers.first(where: { UUID(uuidString: $0.id) == residentId }) else {
                return
            }
            self.teleportStore.evaluateYoungAvatarAlert(
                residentId: residentId,
                residentName: marker.name ?? "Unknown resident",
                bornOn: bornOn
            )
        }
        teleportStore.groupMembershipsProvider = { [weak self] in
            self?.socialChatStore.groupMemberships ?? []
        }
        teleportStore.waterHeightProvider = { [weak self] in
            Float(self?.renderingSettingsStore.waterFogBinding.parameters.waterHeight ?? 20.0)
        }
        teleportStore.accountMaturityProvider = { [weak self] in
            self?.accountMaturityLevel ?? .adult
        }
        teleportStore.directorySearchRequestHandler = { [weak self] request, completion in
            guard let self else { return }
            guard self.session != nil else {
                if request.tab == .classifieds {
                    completion(.success(GridSearchResultsPage(
                        queryStart: request.queryStart,
                        statusNote: "Offline — connect to a grid to search classifieds."
                    )))
                    return
                }
                if request.tab == .landSales {
                    completion(.success(GridSearchResultsPage(
                        queryStart: request.queryStart,
                        statusNote: "Offline — connect to a grid to search land sales."
                    )))
                    return
                }
                let offlineFallback = self.teleportStore.localSessionSearchResults(
                    query: request.query,
                    statusNote: "Offline — showing cached session results."
                )
                completion(.success(offlineFallback))
                return
            }
            self.directoryGateway.searchDirectory(request: request, hasSession: true) { [weak self] outcome in
                Task { @MainActor in
                    guard let self else { return }
                    switch outcome {
                    case .live(let page):
                        completion(.success(page))
                    case .unsupported:
                        switch request.tab {
                        case .classifieds:
                            completion(.success(GridSearchResultsPage(
                                queryStart: request.queryStart,
                                statusNote: "Classifieds directory search is unavailable on this grid."
                            )))
                        case .landSales:
                            completion(.success(GridSearchResultsPage(
                                queryStart: request.queryStart,
                                statusNote: "Land sales directory search is unavailable on this grid."
                            )))
                        case .groups:
                            let fallback = self.teleportStore.localSessionSearchResults(
                                query: request.query,
                                statusNote: "Showing your joined groups — live group directory search is unavailable on this grid."
                            )
                            completion(.success(fallback))
                        case .places, .people, .events:
                            let fallback = self.teleportStore.localSessionSearchResults(
                                query: request.query,
                                statusNote: "Showing active session results — live directory queries are unavailable on this grid."
                            )
                            completion(.success(fallback))
                        }
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.classifiedDetailHandler = { [weak self] classifiedId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.fetchClassifiedDetail(classifiedId: classifiedId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let classified):
                        completion(.success(classified))
                    case .unsupported:
                        completion(.failure(DirectoryBridgeError(
                            message: "Classified details are unavailable on this grid."
                        )))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.directorySearchHandler = { [weak self] tab, query, completion in
            guard let self else { return }
            guard self.session != nil else {
                let offlineFallback = self.teleportStore.localSessionSearchResults(
                    query: query,
                    statusNote: "Offline — showing cached session results."
                )
                completion(.success(offlineFallback))
                return
            }
            self.directoryGateway.searchDirectory(tab: tab, query: query, hasSession: true) { [weak self] outcome in
                Task { @MainActor in
                    guard let self else { return }
                    switch outcome {
                    case .live(let page):
                        completion(.success(page))
                    case .unsupported:
                        let note = tab == .groups
                            ? "Showing your joined groups — live group directory search is unavailable on this grid."
                            : "Showing active session results — live directory queries are unavailable on this grid."
                        let fallback = self.teleportStore.localSessionSearchResults(
                            query: query,
                            statusNote: note
                        )
                        completion(.success(fallback))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.placeDetailsHandler = { [weak self] parcelId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.fetchPlaceDetails(parcelId: parcelId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let place):
                        completion(.success(place))
                    case .unsupported:
                        completion(.failure(DirectoryBridgeError(
                            message: "Parcel details are unavailable on this grid."
                        )))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.eventDetailsHandler = { [weak self] eventId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.fetchEventDetails(eventId: eventId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let event):
                        completion(.success(event))
                    case .unsupported:
                        completion(.failure(DirectoryBridgeError(
                            message: "Event details are unavailable on this grid."
                        )))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.canTeleportLocationProvider = { [weak self] in
            guard let self else { return true }
            return !self.commerceInventoryStore.rlvaRestrictions.isRestricted("tploc")
        }
        teleportStore.joinGroupHandler = { [weak self] groupId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.joinGroup(groupId: groupId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let joined):
                        completion(.success(joined))
                    case .unsupported:
                        completion(.failure(DirectoryBridgeError(
                            message: "Could not join group — JoinGroup (Low \(MapSearchTeleportPolicy.joinGroupRequestLow)/\(MapSearchTeleportPolicy.joinGroupReplyLow)) is not yet supported on this grid."
                        )))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.activateGroupTagHandler = { [weak self] groupId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.activateGroupTag(groupId: groupId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let activated):
                        if activated {
                            self.socialChatStore.noteActiveGroupTag(groupId)
                        }
                        completion(.success(activated))
                    case .unsupported:
                        completion(.failure(DirectoryBridgeError(
                            message: "Group tag activation is not yet supported on this grid."
                        )))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.placeDetailHandler = { [weak self] parcelId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.fetchPlaceDetail(parcelId: parcelId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let place):
                        completion(.success(place))
                    case .unsupported:
                        completion(.failure(DirectoryBridgeError(
                            message: "Place details (ParcelInfo Low \(MapSearchTeleportPolicy.parcelInfoRequestLow)/\(MapSearchTeleportPolicy.parcelInfoReplyLow)) are unavailable on this grid."
                        )))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.fetchParcelInfoHandler = teleportStore.placeDetailHandler
        teleportStore.eventDetailHandler = { [weak self] eventId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.fetchEventDetail(eventId: eventId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let event):
                        completion(.success(event))
                    case .unsupported:
                        completion(.failure(DirectoryBridgeError(
                            message: "Event details (EventInfo Low \(MapSearchTeleportPolicy.eventInfoRequestLow)/\(MapSearchTeleportPolicy.eventInfoReplyLow)) are unavailable on this grid."
                        )))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.fetchEventInfoHandler = teleportStore.eventDetailHandler
        teleportStore.groupProfileHandler = { [weak self] groupId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.fetchGroupProfile(groupId: groupId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let group):
                        completion(.success(group))
                    case .unsupported:
                        completion(.failure(DirectoryBridgeError(
                            message: "Group profile details are unavailable on this grid."
                        )))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        teleportStore.fetchGroupProfileHandler = teleportStore.groupProfileHandler
        teleportStore.saveParcelPropertiesHandler = { [weak self] request, authority in
            guard let self else { return .failed("Session unavailable.") }
            return self.parcelAdminGateway.updateParcelProperties(
                request,
                authority: authority,
                hasSession: self.session != nil
            )
        }
        teleportStore.updateParcelAccessListHandler = { [weak self] request, authority in
            guard let self else { return .failed("Session unavailable.") }
            return self.parcelAdminGateway.updateParcelAccessList(
                request,
                authority: authority,
                hasSession: self.session != nil
            )
        }
        teleportStore.returnParcelObjectsHandler = { [weak self] request, authority in
            guard let self else { return .failed("Session unavailable.") }
            return self.parcelAdminGateway.returnParcelObjects(
                request,
                authority: authority,
                hasSession: self.session != nil
            )
        }
        teleportStore.requestParcelObjectOwnersHandler = { [weak self] parcelLocalId in
            guard let self else { return .failed("Session unavailable.") }
            return await self.parcelAdminGateway.requestParcelObjectOwners(
                parcelLocalId: parcelLocalId,
                hasSession: self.session != nil
            )
        }
        teleportStore.resolveParcelObjectOwnerNamesHandler = { [weak self] entries in
            guard let self else { return entries }
            if let session = self.session {
                let residentIds: [UUID?] = entries.compactMap { $0.isGroupOwned ? nil : $0.ownerId }
                if !residentIds.isEmpty {
                    await self.resolveMissingAgentNames(for: residentIds, in: session)
                }
            }
            let knownAgentNames = self.commerceInventoryStore.knownAgentNames
            return entries.map { entry in
                var updated = entry
                if entry.isGroupOwned {
                    let groupName = self.socialChatStore.resolveGroupName(for: entry.ownerId)
                    if !groupName.isEmpty, groupName != "Invited group" {
                        updated.displayName = groupName
                    }
                } else if let resolved = knownAgentNames[entry.ownerId],
                          !resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    updated.displayName = resolved
                }
                return updated
            }
        }
        teleportStore.requestEstateCovenantHandler = { [weak self] parcelLocalId in
            guard let self else { return .failed("Session unavailable.") }
            return await self.parcelAdminGateway.requestEstateCovenant(
                parcelLocalId: parcelLocalId,
                hasSession: self.session != nil
            )
        }
        teleportStore.buyParcelHandler = { [weak self] request, groups in
            guard let self else { return .failed("Session unavailable.") }
            return self.parcelAdminGateway.buyParcel(
                request,
                groups: groups,
                hasSession: self.session != nil
            )
        }
        teleportStore.deedParcelHandler = { [weak self] request, authority in
            guard let self else { return .failed("Session unavailable.") }
            return self.parcelAdminGateway.deedParcel(
                request,
                authority: authority,
                hasSession: self.session != nil
            )
        }
        teleportStore.abandonParcelHandler = { [weak self] request, authority in
            guard let self else { return .failed("Session unavailable.") }
            return self.parcelAdminGateway.abandonParcel(
                request,
                authority: authority,
                hasSession: self.session != nil
            )
        }
        teleportStore.divideParcelHandler = { [weak self] request, authority in
            guard let self else { return .failed("Session unavailable.") }
            return self.parcelAdminGateway.divideParcel(
                request,
                authority: authority,
                hasSession: self.session != nil
            )
        }
        teleportStore.joinParcelHandler = { [weak self] request, authority in
            guard let self else { return .failed("Session unavailable.") }
            return self.parcelAdminGateway.joinParcel(
                request,
                authority: authority,
                hasSession: self.session != nil
            )
        }
        teleportStore.requestRegionInfoHandler = { [weak self] in
            guard let self else { return .failed("Session unavailable.") }
            return await self.regionEstateGateway.requestRegionInfo(
                hasSession: self.session != nil
            )
        }
        teleportStore.sendEstateOwnerMessageHandler = { [weak self] method, params, authority, requiredAction in
            guard let self else { return .failed("Session unavailable.") }
            return self.regionEstateGateway.sendEstateOwnerMessage(
                method: method,
                params: params,
                authority: authority,
                requiredAction: requiredAction,
                hasSession: self.session != nil
            )
        }
        teleportStore.requestTopObjectsHandler = { [weak self] kind, filter, authority in
            guard let self else { return .failed("Session unavailable.") }
            return await self.regionEstateGateway.requestTopObjects(
                kind: kind,
                filter: filter,
                authority: authority,
                hasSession: self.session != nil
            )
        }
        teleportStore.returnTopObjectsHandler = { [weak self] taskIds, ownerId, authority in
            guard let self else { return .failed("Session unavailable.") }
            return self.regionEstateGateway.returnTopObjects(
                taskIds: taskIds,
                ownerId: ownerId,
                authority: authority,
                hasSession: self.session != nil
            )
        }
        teleportStore.onRequestParcelAccessLists = { [weak self] localId in
            guard let self, let session = self.session else {
                return .failure(ParcelAccessListFetchError.notConnected)
            }
            let obj = session as NSObject
            if obj.responds(to: NSSelectorFromString(LinkpointBaseParcelAdminGateway.requestParcelAccessListSelector)) {
                do {
                    let lists = try await session.requestParcelAccessList(
                        localId: Int32(localId),
                        timeoutMs: 5_000
                    )
                    let allowed = lists.allowed.compactMap { entry -> ParcelAccessEntry? in
                        guard let uuid = UUID(uuidString: "\(entry.id)") else { return nil }
                        return ParcelAccessEntry(id: uuid, name: "", flags: Int(entry.flags))
                    }
                    let banned = lists.banned.compactMap { entry -> ParcelAccessEntry? in
                        guard let uuid = UUID(uuidString: "\(entry.id)") else { return nil }
                        return ParcelAccessEntry(id: uuid, name: "", flags: Int(entry.flags))
                    }
                    return .success(ParcelAccessListsPayload(allowed: allowed, banned: banned))
                } catch {
                    return .failure(error)
                }
            }
            let allowOutcome = self.parcelAdminGateway.requestParcelAccessList(
                parcelLocalId: localId,
                isBanList: false,
                hasSession: true
            )
            let banOutcome = self.parcelAdminGateway.requestParcelAccessList(
                parcelLocalId: localId,
                isBanList: true,
                hasSession: true
            )
            guard allowOutcome == .sent || banOutcome == .sent else {
                return .failure(ParcelAccessListFetchError.unavailable)
            }
            return .success(ParcelAccessListsPayload(
                allowed: self.teleportStore.parcelAccessList,
                banned: self.teleportStore.parcelBanList
            ))
        }
        renderingSettingsStore.onApplyEepToGrid = { [weak self] scope, parcelLocalId, draft in
            guard let self, let session = self.session else {
                return .failure(EepGridWriteError.notConnected)
            }
            let selector = NSSelectorFromString("applyEnvironmentToGridParcelLocalId:envLlsdXml:completionHandler:")
            guard (session as NSObject).responds(to: selector) else {
                return .failure(EepGridWriteError.unsupportedOnBuild(scope))
            }
            let targetParcelId: Int32 = (scope == .parcel) ? Int32(parcelLocalId ?? -1) : -1
            if scope == .parcel && targetParcelId < 0 {
                return .failure(EepGridWriteError.missingParcel)
            }
            let xml = draft.toExtEnvironmentLlsdXml(scope: scope)
            do {
                let applied = try await session.applyEnvironmentToGrid(
                    parcelLocalId: targetParcelId,
                    envLlsdXml: xml
                )
                guard applied.boolValue else {
                    let message = (scope == .parcel)
                        ? "Parcel EEP update denied by simulator."
                        : "Region EEP update denied (requires estate manager)."
                    return .failure(EepGridWriteError.rejected(message))
                }
                let updated = EepEnvironmentSnapshot(
                    sky: draft.clampedSky(),
                    water: draft.clampedWater(),
                    dayLengthSeconds: Double(draft.dayLengthHours) * 3600.0,
                    regionName: self.teleportStore.minimapSnapshot?.regionName
                        ?? self.lifecycleStore.activeShellSession?.regionName,
                    parcelLocalId: self.teleportStore.currentParcel?.localId,
                    parcelName: self.teleportStore.currentParcel?.displayName
                )
                return .success(updated)
            } catch {
                return .failure(EepGridWriteError.rejected(error.localizedDescription))
            }
        }
        renderingSettingsStore.onSaveEepInventoryAsset = { [weak self] draft in
            guard let self, let session = self.session else {
                return .failure(EepGridWriteError.notConnected)
            }
            let settingsSelector = NSSelectorFromString("uploadSettingsAssetName:description:folderId:data:nextOwnerMask:completionHandler:")
            let genericSelector = NSSelectorFromString("uploadNewFileAgentInventoryName:description:assetType:inventoryType:folderId:data:expectedUploadCost:nextOwnerMask:completionHandler:")
            let sessionObj = session as NSObject
            let hasSettingsVerb = sessionObj.responds(to: settingsSelector)
            let hasGenericVerb = sessionObj.responds(to: genericSelector)
            guard hasSettingsVerb || hasGenericVerb else {
                return .failure(EepGridWriteError.assetUploadUnavailable)
            }
            let snapshot = self.commerceInventoryStore.inventorySnapshot
            let folderId = BuildStudioAssetPickerPolicy.defaultFolderId(in: snapshot, assetType: 56)
                ?? snapshot.rootId
            guard let folderId, let coreFolderId = Uuid.companion.parse(text: folderId.uuidString) else {
                return .failure(EepGridWriteError.missingInventoryFolder)
            }
            let payload = KotlinByteArrayBridge.kotlinByteArray(
                from: Data(draft.toExtEnvironmentLlsdXml(scope: .parcel).utf8)
            )
            do {
                let createdId: Uuid
                if hasSettingsVerb {
                    createdId = try await session.uploadSettingsAsset(
                        name: draft.resolvedAssetName,
                        description: "EEP \(draft.saveTarget.label) settings",
                        folderId: coreFolderId,
                        data: payload,
                        nextOwnerMask: Int32(581_632)
                    )
                } else {
                    createdId = try await session.uploadNewFileAgentInventory(
                        name: draft.resolvedAssetName,
                        description: "EEP \(draft.saveTarget.label) settings",
                        assetType: "settings",
                        inventoryType: "settings",
                        folderId: coreFolderId,
                        data: payload,
                        expectedUploadCost: Int32(0),
                        nextOwnerMask: Int32(581_632)
                    )
                }
                guard let uuid = UUID(uuidString: createdId.description) else {
                    return .failure(EepGridWriteError.rejected("Simulator returned an invalid asset UUID."))
                }
                return .success(uuid)
            } catch {
                return .failure(EepGridWriteError.rejected(error.localizedDescription))
            }
        }
        renderingSettingsStore.onVerifiedHeadingYaw = { [weak self] bodyYaw in
            self?.teleportStore.noteVerifiedHeadingYaw(bodyYaw)
        }
        renderingSettingsStore.liveSceneSnapshotProvider = { [weak self] terrainHeights in
            self?.buildLiveSceneSnapshot(terrainHeights: terrainHeights)
        }
        renderingSettingsStore.liveSceneSnapshotResultProvider = { [weak self] terrainHeights, forceRefresh in
            self?.buildLiveSceneSnapshotResult(terrainHeights: terrainHeights, forceRefresh: forceRefresh)
                ?? .unavailable
        }

        // Voice wiring
        voiceStore.onRefreshModerationContext = { [weak self] in
            guard let session = self?.session, let context = session.moderationContext() else {
                return false
            }
            return linkpoint_base.VoiceModeration.shared.isNearbyChatModerator(ctx: context)
        }
        voiceStore.onTrustRankLabel = { [weak self] agentId in
            guard let session = self?.session, let id = Uuid.companion.parse(text: agentId) else {
                return TrustRankValue.visitor.label
            }
            let rank = session.trustRankFor(agentId: id, ageDays: nil, avatarGroupIds: [])
            return TrustRankValue.fromLabel(rank.label).label
        }
        voiceStore.onModerateMute = { [weak self] agentId, completion in
            guard let session = self?.session, let id = Uuid.companion.parse(text: agentId) else {
                completion(false)
                return
            }
            session.voice.moderateMute(agentId: id) { success, _ in
                completion(success?.boolValue == true)
            }
        }
        voiceStore.onModerateUnmute = { [weak self] agentId, completion in
            guard let session = self?.session, let id = Uuid.companion.parse(text: agentId) else {
                completion(false)
                return
            }
            session.voice.moderateUnmute(agentId: id) { success, _ in
                completion(success?.boolValue == true)
            }
        }
        voiceStore.onModerateMuteAll = { [weak self] completion in
            guard let session = self?.session else {
                completion(false)
                return
            }
            session.voice.moderateMuteAll { success, _ in
                completion(success?.boolValue == true)
            }
        }
        voiceStore.onModerateUnmuteAll = { [weak self] completion in
            guard let session = self?.session else {
                completion(false)
                return
            }
            session.voice.moderateUnmuteAll { success, _ in
                completion(success?.boolValue == true)
            }
        }
        voiceStore.onSetPeerMuted = { [weak self] agentId, muted in
            guard let session = self?.session, let id = Uuid.companion.parse(text: agentId) else { return }
            session.voice.setPeerMuted(agentId: id, muted: muted)
        }
        voiceStore.onSetPeerGain = { [weak self] agentId, gain in
            guard let session = self?.session, let id = Uuid.companion.parse(text: agentId) else { return }
            session.voice.setPeerVolume(agentId: id, volume: gain, initialJoin: false)
        }
        voiceStore.onLoadCoreVoiceProcessing = { [weak self] text in
            self?.session?.loadVoiceProcessingSettings(text: text)
        }
        voiceStore.onApplyCoreVoiceProcessing = { [weak self] settings in
            guard let self else { return }
            self.voiceEngine?.applyVoiceProcessing(settings: settings)
            self.session?.updateVoiceProcessingSettings(settings: settings.toBase())
        }
        voiceStore.onJoinSpatialVoice = { [weak self] parcelLocalId, isIceRetry in
            self?.joinSpatialVoice(parcelLocalId: parcelLocalId, isIceRetry: isIceRetry)
        }
        voiceStore.onJoinGroupVoice = { [weak self] groupId, groupName, isIceRetry in
            self?.joinGroupVoice(groupId: groupId, groupName: groupName, isIceRetry: isIceRetry)
        }
        voiceStore.onCallResident = { [weak self] agentId, residentName in
            self?.callResident(agentId: agentId, residentName: residentName)
        }
        voiceStore.onAcceptIncomingVoiceCall = { [weak self] callId in
            self?.voiceCallKitCoordinator.acceptIncomingCall(callId: callId)
        }
        voiceStore.onRejectIncomingVoiceCall = { [weak self] callId in
            self?.voiceCallKitCoordinator.rejectIncomingCall(callId: callId)
        }
        voiceStore.onLeaveVoice = { [weak self] userInitiated, isDisconnect in
            self?.leaveVoice(userInitiated: userInitiated, isDisconnect: isDisconnect)
        }
        voiceStore.onSetMicrophoneMuted = { [weak self] muted in
            self?.setMicrophoneMuted(muted)
        }
        voiceStore.onToggleMicrophoneMute = { [weak self] in
            self?.toggleMicrophoneMute()
        }
        voiceStore.onSetPushToTalk = { [weak self] active in
            self?.setPushToTalk(active)
        }
        voiceStore.onSelfModeratorMuted = { [weak self] muted in
            guard let self else { return }
            let updatedMuted = self.voiceCoordinator.applyModeratorMute(muted)
            self.voiceStore.applyVoiceMicrophoneMuted(updatedMuted)
            if muted {
                self.voiceStore.applyPushToTalkActive(false)
                self.voiceEngine?.setAllMicrophonesEnabled(false)
                self.session?.voice.setMicrophoneMuted(muted: true)
                self.voiceCallKitCoordinator.reportMuteState(updatedMuted)
            }
        }
        voiceStore.onApplySoundAudioSettings = { [weak self] settings in
            self?.voiceEngine?.applySoundAudioSettings(settings)
            self?.parcelAudioPlayer.applySoundAudioSettings(settings)
            self?.inWorldAudioEngine.applySoundAudioSettings(settings)
            self?.spokenReadoutCoordinator.onSettingsChanged(settings)
            self?.updateInWorldAudioListenerPose()
        }
        voiceStore.onPlayParcelAudio = { [weak self] in
            self?.parcelAudioPlayer.play()
        }
        voiceStore.onPauseParcelAudio = { [weak self] in
            self?.parcelAudioPlayer.pause()
        }
        voiceStore.onRecoverParcelAudio = { [weak self] in
            self?.parcelAudioPlayer.play()
        }
        voiceStore.onStopParcelAudio = { [weak self] in
            self?.parcelAudioPlayer.stopAndResetForLogout()
        }
        voiceStore.onReconnectVoice = { [weak self] in
            self?.scheduleIceRestart(trigger: .touchReconnectVoice)
        }
        voiceStore.onSetLiveCaptionsEnabled = { [weak self] enabled in
            guard let self else { return }
            var updated = self.renderingSettingsStore.accessibilitySettings
            let nextMode: AccessibilityCaptionsMode = enabled ? .onDevice : .off
            if updated.captionsMode != nextMode {
                updated.captionsMode = nextMode
                _ = self.renderingSettingsStore.applyAccessibilitySettings(updated)
            } else {
                self.voiceLiveCaptionController.setEnabled(enabled)
            }
        }
        voiceStore.onClearLiveCaptionsTranscript = { [weak self] in
            self?.voiceLiveCaptionController.clearTranscript()
        }
        voiceStore.onPreviewSoundLocally = { [weak self] soundId in
            self?.inWorldAudioEngine.previewSoundLocally(soundId)
        }
        voiceStore.onStopLocalSoundPreview = { [weak self] in
            self?.inWorldAudioEngine.stopLocalPreview()
        }
        voiceStore.onStopActiveSound = { [weak self] channelId, soundId in
            guard let self else { return }
            if let channelId {
                self.inWorldAudioEngine.stopVoice(channelId: channelId)
            } else {
                self.inWorldAudioEngine.stopSounds(matching: [soundId])
            }
        }
        voiceStore.onClearSoundExplorerHistory = { [weak self] in
            self?.inWorldAudioEngine.clearSoundHistory()
        }
        voiceStore.applyVoiceCaptionState(voiceLiveCaptionController.currentState)

        // Camera & Director wiring
        cameraDirectorStore.onApplyCameraPresetSettings = { [weak self] settings in
            self?.session?.loadCameraPresetSettings(text: settings.serialize())
        }
        cameraDirectorStore.onApplyCoreCameraPreset = { [weak self] name in
            guard let self, let session = self.session else { return false }
            guard session.applyCameraPreset(name: name) else {
                self.lifecycleStore.consumeViewerNotice(
                    key: .cameraPresetNotFound,
                    substitutions: ["name": name]
                )
                return false
            }
            return true
        }
        cameraDirectorStore.onSaveCoreCameraPreset = { [weak self] preset in
            guard let self, let session = self.session else { return false }
            if preset.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.lifecycleStore.consumeViewerNotice(key: .cameraPresetNeedsName)
                return false
            }
            let corePreset = linkpoint_base.CameraPreset(
                name: preset.name,
                cameraOffset: linkpoint_base.CameraOffset(
                    x: preset.cameraOffset.x, y: preset.cameraOffset.y, z: preset.cameraOffset.z
                ),
                focusOffset: linkpoint_base.CameraOffset(
                    x: preset.focusOffset.x, y: preset.focusOffset.y, z: preset.focusOffset.z
                ),
                fovRadians: preset.fovRadians,
                offsetScale: preset.offsetScale,
                zoomFraction: preset.zoomFraction
            )
            return session.saveCameraPreset(preset: corePreset)
        }
        cameraDirectorStore.onDeleteCoreCameraPreset = { [weak self] name in
            guard let self, let session = self.session else { return false }
            guard session.deleteCameraPreset(name: name) else {
                self.lifecycleStore.consumeViewerNotice(key: .cameraPresetBuiltinLocked)
                return false
            }
            return true
        }
        cameraDirectorStore.onResetCoreCameraPresets = { [weak self] in
            self?.session?.resetCameraPresets()
        }
        cameraDirectorStore.onDriveCoreCamera = { [weak self] state in
            guard let session = self?.session else { return }
            let coreState = linkpoint_base.CameraState(
                position: linkpoint_base.Vec3(x: state.position.x, y: state.position.y, z: state.position.z),
                rotation: linkpoint_base.Quat(x: state.rotation.x, y: state.rotation.y, z: state.rotation.z, w: state.rotation.w),
                focus: linkpoint_base.Vec3(x: state.focus.x, y: state.focus.y, z: state.focus.z),
                fovRadians: state.fovRadians,
                mode: Self.coreCameraMode(from: state.mode)
            )
            session.updateCameraState(state: coreState)
        }

        // Commerce & Inventory wiring
        commerceInventoryStore.isAssetFetchAllowedProvider = { [weak self] in
            !(self?.socialChatStore.textModePreferences.noAssetFetch ?? false)
        }
        commerceInventoryStore.onNetworkBytesTransferred = { [weak self] bytes in
            self?.networkDataSaverMonitor.recordTraffic(bytes: bytes)
        }
        renderingSettingsStore.onEffectiveMaxTextureDimensionChanged = { [weak self] maxDimension in
            self?.commerceInventoryStore.textureFetchSource.setMaxDimension(maxDimension)
        }
        commerceInventoryStore.onRequestBalanceRefresh = { [weak self] in
            self?.session?.refreshBalance()
        }
        commerceInventoryStore.onRequestObjectPayPrice = { [weak self] objectId in
            guard let session = self?.session, let id = Uuid.companion.parse(text: objectId.uuidString) else {
                return .loadFailed(reason: "Not connected to Second Life.")
            }
            if let cached = session.cachedObjectPayPrice(objectId: id) {
                let buttons = cached.buttons.map { Int($0.int32Value) }
                return .loaded(ObjectPayPrice(
                    objectId: objectId,
                    defaultPayPrice: Int(cached.defaultPayPrice),
                    rawButtons: buttons
                ))
            }
            _ = session.requestObjectPayPriceAsync(objectId: id)
            return .loadFailed(reason: "Requested pay prices from simulator — tap Retry.")
        }
        commerceInventoryStore.onRequestObjectPayPriceAsync = { [weak self] objectId in
            guard let session = self?.session,
                  let id = Uuid.companion.parse(text: objectId.uuidString) else {
                return .loadFailed(reason: "Not connected to Second Life.")
            }
            if let cached = session.cachedObjectPayPrice(objectId: id) {
                let buttons = cached.buttons.map { Int($0.int32Value) }
                return .loaded(ObjectPayPrice(
                    objectId: objectId,
                    defaultPayPrice: Int(cached.defaultPayPrice),
                    rawButtons: buttons
                ))
            }
            do {
                if let info = try await session.requestObjectPayPrice(objectId: id, timeoutMs: 5_000) {
                    let buttons = info.buttons.map { Int($0.int32Value) }
                    return .loaded(ObjectPayPrice(
                        objectId: objectId,
                        defaultPayPrice: Int(info.defaultPayPrice),
                        rawButtons: buttons
                    ))
                }
                return .loadFailed(reason: "Timed out waiting for pay prices from simulator.")
            } catch {
                return .loadFailed(reason: error.localizedDescription)
            }
        }
        commerceInventoryStore.onPayResident = { [weak self] agentId, amount, description in
            guard let session = self?.session, let id = Uuid.companion.parse(text: agentId.uuidString) else { return }
            session.payResident(residentId: id, amount: Int32(amount), description: description)
        }
        commerceInventoryStore.onPayObject = { [weak self] objectId, amount, description in
            guard let session = self?.session, let id = Uuid.companion.parse(text: objectId.uuidString) else { return }
            session.payObject(objectId: id, amount: Int32(amount), objectName: description)
        }
        commerceInventoryStore.onBuyObject = { [weak self] _, localId, saleType, salePrice, _ in
            guard let session = self?.session else { return .disconnected }
            return await Self.invokeBuyObject(
                on: session,
                localId: localId,
                saleType: saleType,
                salePrice: salePrice,
                categoryId: nil
            )
        }
        commerceInventoryStore.onBuyObjectByLocalId = { [weak self] localId, saleType, salePrice, categoryId in
            guard let session = self?.session else { return .disconnected }
            return await Self.invokeBuyObject(
                on: session,
                localId: localId,
                saleType: saleType,
                salePrice: salePrice,
                categoryId: categoryId
            )
        }
        commerceInventoryStore.onRequestObjectProperties = { [weak self] objectId in
            guard let self, let session = self.session,
                  let coreId = Uuid.companion.parse(text: objectId.uuidString) else {
                return nil
            }
            do {
                let propsMap = try await session.requestObjectProperties(ids: [coreId], requestFlags: 0)
                guard let props = propsMap[coreId] ?? session.propertiesStore.get(fullId: coreId) else {
                    return nil
                }
                let sceneObj = session.scene.snapshot().first(where: {
                    $0.fullId.flatMap { UUID(uuidString: "\($0)") } == objectId
                })
                let rawProps = Self.extractRawObjectProperties(
                    from: props,
                    fallbackFullId: objectId,
                    clickAction: sceneObj.map { Int($0.clickAction) } ?? 0
                )
                await self.resolveMissingAgentNames(
                    for: [rawProps.creatorId, rawProps.ownerId],
                    in: session
                )
                guard self.session === session else { return nil }
                if let sceneObj {
                    let worldMetadata = ObjectPropertiesMapper.worldMetadata(
                        localId: Int64(sceneObj.localId),
                        raw: rawProps,
                        isAvatar: sceneObj.isAvatar,
                        isAnimeshRoot: sceneObj.isAnimeshRoot,
                        parentId: Int64(sceneObj.parentId),
                        knownAgentNames: self.commerceInventoryStore.knownAgentNames
                    )
                    self.commerceInventoryStore.applyObjectProperties(worldMetadata)
                }
                return ObjectSaleMetadata(
                    objectId: objectId,
                    name: props.name,
                    description: props.description_,
                    ownerId: UUID(uuidString: "\(props.ownerId)"),
                    groupId: UUID(uuidString: "\(props.groupId)"),
                    saleType: Int(props.saleType),
                    salePrice: Int(props.salePrice),
                    baseMask: rawProps.baseMask,
                    ownerMask: rawProps.ownerMask,
                    groupMask: rawProps.groupMask,
                    everyoneMask: rawProps.everyoneMask,
                    nextOwnerMask: rawProps.nextOwnerMask,
                    clickAction: rawProps.clickAction
                )
            } catch {
                return nil
            }
        }
        commerceInventoryStore.onUploadNewFileAgentInventory = { [weak self] name, description, assetType, inventoryType, folderId, data, expectedUploadCost, nextOwnerMask in
            guard let session = self?.session,
                  let coreFolderId = Uuid.companion.parse(text: folderId.uuidString) else {
                throw AssetUploadBridgeError.noSession
            }
            let payload = KotlinByteArrayBridge.kotlinByteArray(from: data)
            let createdId = try await session.uploadNewFileAgentInventory(
                name: name,
                description: description,
                assetType: assetType,
                inventoryType: inventoryType,
                folderId: coreFolderId,
                data: payload,
                expectedUploadCost: Int32(expectedUploadCost),
                nextOwnerMask: Int32(nextOwnerMask)
            )
            guard let uuid = UUID(uuidString: createdId.description) else {
                throw AssetUploadBridgeError.noUploadCapability
            }
            return uuid
        }
        commerceInventoryStore.onFetchInventoryFolder = { [weak self] folderId, completion in
            guard let session = self?.session, let id = Uuid.companion.parse(text: folderId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            session.fetchInventoryFolder(folderId: id) { error in
                Task { @MainActor in completion(error) }
            }
        }
        commerceInventoryStore.onCreateInventoryFolder = { [weak self] parentId, name, completion in
            guard let session = self?.session, let id = Uuid.companion.parse(text: parentId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            session.createInventoryFolder(parentId: id, name: name, typeDefault: -1) { _, error in
                Task { @MainActor in completion(error) }
            }
        }
        commerceInventoryStore.onRenameInventoryFolder = { [weak self] folderId, newName, completion in
            guard let session = self?.session, let id = Uuid.companion.parse(text: folderId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            session.renameInventoryFolder(folderId: id, newName: newName) { error in
                Task { @MainActor in completion(error) }
            }
        }
        commerceInventoryStore.onRenameInventoryItem = { [weak self] itemId, newName, completion in
            guard let session = self?.session, let id = Uuid.companion.parse(text: itemId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            session.renameInventoryItem(itemId: id, newName: newName) { error in
                Task { @MainActor in completion(error) }
            }
        }
        commerceInventoryStore.onUpdateInventoryItemMetadata = { [weak self] itemId, name, description, completion in
            guard let self,
                  let session = self.session,
                  let id = Uuid.companion.parse(text: itemId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            if Self.invokeUpdateInventoryItem(
                on: session,
                itemId: id,
                name: name,
                description: description,
                completion: { error in
                    Task { @MainActor in completion(error) }
                }
            ) {
                return
            }
            if let existing = self.commerceInventoryStore.inventorySnapshot.findItem(id: itemId),
               existing.description == description {
                session.renameInventoryItem(itemId: id, newName: name) { error in
                    Task { @MainActor in completion(error) }
                }
                return
            }
            completion(InventoryBridgeError.unsupportedVerb)
        }
        commerceInventoryStore.onMoveInventoryFolder = { [weak self] folderId, newParentId, completion in
            guard let session = self?.session,
                  let id = Uuid.companion.parse(text: folderId.uuidString),
                  let parent = Uuid.companion.parse(text: newParentId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            session.moveInventoryFolder(folderId: id, targetParentId: parent)
            completion(nil)
        }
        commerceInventoryStore.onMoveInventoryItem = { [weak self] itemId, newFolderId, newName, completion in
            guard let session = self?.session,
                  let id = Uuid.companion.parse(text: itemId.uuidString),
                  let folder = Uuid.companion.parse(text: newFolderId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            session.moveInventoryItem(itemId: id, targetFolderId: folder, newName: newName)
            completion(nil)
        }
        commerceInventoryStore.onCopyInventoryItem = { [weak self] itemId, targetFolderId, newName, completion in
            guard let self,
                  let session = self.session,
                  let id = Uuid.companion.parse(text: itemId.uuidString),
                  let folder = Uuid.companion.parse(text: targetFolderId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            let oldAgentId = self.commerceInventoryStore.selfId
                .flatMap { Uuid.companion.parse(text: $0.uuidString) }
            if Self.invokeCopyInventoryItem(
                on: session,
                itemId: id,
                targetFolderId: folder,
                newName: newName,
                oldAgentId: oldAgentId
            ) {
                completion(nil)
            } else {
                completion(InventoryBridgeError.unsupportedVerb)
            }
        }
        commerceInventoryStore.onTrashInventoryFolder = { [weak self] folderId, completion in
            guard let self, let trashId = self.commerceInventoryStore.inventorySnapshot.trashFolderId() else {
                completion(InventoryBridgeError.noTrashFolder)
                return
            }
            self.commerceInventoryStore.moveInventoryFolder(folderId: folderId, newParentId: trashId, completion: completion)
        }
        commerceInventoryStore.onTrashInventoryItem = { [weak self] itemId, completion in
            guard let self, let trashId = self.commerceInventoryStore.inventorySnapshot.trashFolderId() else {
                completion(InventoryBridgeError.noTrashFolder)
                return
            }
            self.commerceInventoryStore.moveInventoryItem(itemId: itemId, newFolderId: trashId, completion: completion)
        }
        commerceInventoryStore.onRemoveInventoryFolder = { [weak self] folderId, completion in
            guard let session = self?.session, let id = Uuid.companion.parse(text: folderId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            session.deleteInventoryFolder(folderId: id) { error in
                Task { @MainActor in completion(error) }
            }
        }
        commerceInventoryStore.onRemoveInventoryItem = { [weak self] itemId, completion in
            guard let session = self?.session, let id = Uuid.companion.parse(text: itemId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            session.deleteInventoryItem(itemId: id) { error in
                Task { @MainActor in completion(error) }
            }
        }
        commerceInventoryStore.onPurgeInventoryFolder = { [weak self] folderId, completion in
            guard let session = self?.session, let folder = Uuid.companion.parse(text: folderId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            completion(InventoryBridgeError.unsupportedVerb)
        }
        commerceInventoryStore.onAttachInventoryItem = { [weak self] itemId, attachPoint, replace, completion in
            guard let session = self?.session, let item = Uuid.companion.parse(text: itemId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            let encoded = OutfitActionPolicy.encodeAttachmentPoint(attachPoint, add: !replace) ?? attachPoint
            _ = session.attachInventoryItem(itemId: item, attachmentPoint: Int32(encoded))
            completion(nil)
        }
        commerceInventoryStore.onRezInventoryItem = { [weak self] itemId, _, completion in
            guard let session = self?.session, let item = Uuid.companion.parse(text: itemId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            _ = session.rezInventoryItem(itemId: item, position: nil)
            completion(nil)
        }
        commerceInventoryStore.onSetGestureActive = { [weak self] itemId, active, completion in
            guard let session = self?.session, let item = Uuid.companion.parse(text: itemId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            _ = session.activateGesture(itemId: item, active: active)
            completion(nil)
        }
        commerceInventoryStore.onRefreshGestureTriggers = { [weak self] in
            self?.session?.refreshActiveGestureTriggers()
        }
        commerceInventoryStore.onHasLiveWearableCircuit = { [weak self] in
            self?.session != nil
        }
        commerceInventoryStore.onSendAgentWearablesRequest = { [weak self] in
            guard let session = self?.session else { return false }
            session.requestAgentWearables()
            return true
        }
        commerceInventoryStore.onWearInventoryItem = { [weak self] itemId in
            guard let session = self?.session, let id = Uuid.companion.parse(text: itemId.uuidString) else {
                return false
            }
            return session.wearInventoryItem(itemId: id)
        }
        commerceInventoryStore.onTakeOffWearable = { [weak self] slotCode in
            guard let session = self?.session,
                  let wearableType = linkpoint_base.WearableType.companion.fromCode(code: Int32(slotCode)) else {
                return false
            }
            return session.takeOffWearable(slot: wearableType)
        }
        commerceInventoryStore.onDetachInventoryItem = { [weak self] itemId in
            guard let session = self?.session, let id = Uuid.companion.parse(text: itemId.uuidString) else {
                return false
            }
            return session.detachInventoryItem(itemId: id)
        }
        commerceInventoryStore.onAttachInventoryItemLive = { [weak self] itemId, attachPoint in
            guard let session = self?.session, let id = Uuid.companion.parse(text: itemId.uuidString) else {
                return false
            }
            return session.attachInventoryItem(itemId: id, attachmentPoint: Int32(attachPoint))
        }
        commerceInventoryStore.onWearOutfitFolder = { [weak self] folderId, replace in
            guard let session = self?.session, let id = Uuid.companion.parse(text: folderId.uuidString) else {
                return 0
            }
            return Int(session.wearOutfitFolder(folderId: id, replace: replace))
        }
        commerceInventoryStore.onSendRlvaChatReply = { [weak self] channel, text in
            guard let session = self?.session, channel > 0 else { return }
            session.sendChatLine(
                text: text,
                chatType: Int32(LocalChatSpeechRange.say.rawValue),
                channel: Int32(channel)
            ) { _, _ in }
        }
        commerceInventoryStore.onSendAgentIsNowWearing = { [weak self] wearables in
            guard let session = self?.session else { return false }
            let entries: [linkpoint_base.WearableEntry] = wearables.compactMap { worn in
                guard let itemId = Uuid.companion.parse(text: worn.itemId.uuidString),
                      let assetId = Uuid.companion.parse(text: worn.assetId.uuidString) else {
                    return nil
                }
                return linkpoint_base.WearableEntry(
                    itemId: itemId,
                    assetId: assetId,
                    wearableType: Int32(worn.slot.code)
                )
            }
            session.ownAppearance.setWearables(items: entries)
            return true
        }
        commerceInventoryStore.onSendAgentSetAppearance = { [weak self] in
            guard let session = self?.session else { return false }
            return session.ownAppearance.sendAppearance()
        }
        commerceInventoryStore.onCreateInventoryFolderReturningId = { [weak self] parentId, name, completion in
            guard let session = self?.session, let parent = Uuid.companion.parse(text: parentId.uuidString) else {
                completion(nil, InventoryBridgeError.noSession)
                return
            }
            session.createInventoryFolder(parentId: parent, name: name, typeDefault: -1) { createdId, error in
                let createdUUID = createdId.flatMap { UUID(uuidString: "\($0)") }
                Task { @MainActor in completion(createdUUID, error) }
            }
        }
        commerceInventoryStore.onCreateUdpWearable = { [weak self] folderId, params, transactionId, callbackId in
            guard let self, let session = self.session, let agentId = self.commerceInventoryStore.selfId else {
                throw InventoryBridgeError.noSession
            }
            let beforeIds = Set(
                (self.commerceInventoryStore.inventorySnapshot.items[folderId] ?? []).map(\.id)
            )
            let packet = RadarWire.createInventoryItem(
                agentId: agentId,
                sessionId: InventoryStreaming.nullUuid,
                folderId: folderId,
                transactionId: transactionId,
                callbackId: callbackId,
                nextOwnerMask: UInt32(AssetUploadLogic.fullPermissionsMask),
                assetType: params.assetType,
                invType: params.invType,
                wearableType: params.wearableTypeCode,
                name: params.name,
                description: params.description
            )
            let sent = Self.sendRawUdpPacket(on: session, messageId: packet.id, body: packet.body)
            guard sent else {
                throw InventoryBridgeError.wearableCreateUnavailable
            }
            let timing = WearableUdpPersistencePolicy.Timing.standard
            for attempt in 0 ..< timing.fallbackPollAttempts {
                guard let delayMs = timing.fallbackDelayMs(attempt: attempt) else { break }
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard self.session != nil else {
                    throw InventoryBridgeError.noSession
                }
                await self.commerceInventoryStore.refreshFolderBestEffort(folderId)
                let folderItems = (self.commerceInventoryStore.inventorySnapshot.items[folderId] ?? []).map {
                    WearableUdpPersistencePolicy.FolderItem(itemId: $0.id, assetType: $0.assetType)
                }
                switch WearableUdpPersistencePolicy.fallbackCandidate(
                    folderItems: folderItems,
                    beforeIds: beforeIds,
                    assetType: params.assetType
                ) {
                case .accepted(let realItemId):
                    return realItemId
                case .ambiguous:
                    return nil
                case .keepPolling:
                    continue
                }
            }
            return nil
        }
        let fetchParsedNotecard: (
            UUID,
            String,
            URLSession,
            @escaping (NotecardParser.ParsedNotecard?, Error?) -> Void
        ) -> Void = { [weak self] assetId, capUrl, _, completion in
            let policy = self?.lifecycleStore.endpointSecurityPolicy ?? .publicOnly
            guard (try? policy.validateUrl(capUrl)) != nil,
                  var components = URLComponents(string: capUrl) else {
                completion(nil, InventoryBridgeError.badCapUrl)
                return
            }
            var items = components.queryItems ?? []
            items.append(URLQueryItem(name: "notecard_id", value: assetId.uuidString.lowercased()))
            components.queryItems = items
            guard let url = components.url,
                  (try? policy.validateUrl(url.absoluteString)) != nil else {
                completion(nil, InventoryBridgeError.badCapUrl)
                return
            }
            let request = NotecardFetchSession.makeRequest(url: url)
            Task {
                do {
                    let (data, response) = try await NotecardFetchSession.boundedData(
                        for: request,
                        policy: policy,
                        maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                    )
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard (200 ..< 300).contains(status) else {
                        await MainActor.run { completion(nil, InventoryBridgeError.notecardFetchFailed(status)) }
                        return
                    }
                    let parsed = NotecardParser.parse(Array(data))
                    await MainActor.run { completion(parsed, nil) }
                } catch {
                    await MainActor.run { completion(nil, error) }
                }
            }
        }
        commerceInventoryStore.onFetchNotecard = fetchParsedNotecard
        commerceInventoryStore.onFetchNotecardText = { assetId, capUrl, notecardSession, completion in
            fetchParsedNotecard(assetId, capUrl, notecardSession) { parsed, error in
                completion(parsed?.bodyText, error)
            }
        }
        commerceInventoryStore.onFetchLandmarkAsset = { [weak self] assetId, capUrl, assetSession in
            let policy = self?.lifecycleStore.endpointSecurityPolicy ?? .publicOnly
            guard (try? policy.validateUrl(capUrl)) != nil,
                  var components = URLComponents(string: capUrl)
            else {
                return nil
            }
            var items = components.queryItems ?? []
            items.append(URLQueryItem(name: "landmark_id", value: assetId.uuidString.lowercased()))
            components.queryItems = items
            guard let url = components.url,
                  (try? policy.validateUrl(url.absoluteString)) != nil
            else {
                return nil
            }
            let request = NotecardFetchSession.makeRequest(url: url)
            do {
                let (data, response) = try await assetSession.boundedData(
                    for: request,
                    maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
                )
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200 ..< 300).contains(status),
                      let text = String(data: data, encoding: .utf8)
                else {
                    return nil
                }
                return LandmarkOrganizationPolicy.parseLandmarkAsset(text)
            } catch {
                return nil
            }
        }
        commerceInventoryStore.onCopyInventoryFromNotecard = { [weak self] notecardItemId, objectId, itemId, targetFolderId, completion in
            guard let self,
                  let session = self.session,
                  let notecardUuid = Uuid.companion.parse(text: notecardItemId.uuidString),
                  let objectUuid = Uuid.companion.parse(text: objectId.uuidString),
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString),
                  let folderUuid = Uuid.companion.parse(text: targetFolderId.uuidString) else {
                completion(InventoryBridgeError.noSession)
                return
            }
            if Self.invokeCopyInventoryFromNotecard(
                on: session,
                notecardItemId: notecardUuid,
                objectId: objectUuid,
                itemId: itemUuid,
                targetFolderId: folderUuid,
                agentId: self.commerceInventoryStore.selfId,
                rawNotecardItemId: notecardItemId,
                rawObjectId: objectId,
                rawItemId: itemId,
                rawTargetFolderId: targetFolderId
            ) {
                completion(nil)
            } else {
                completion(InventoryBridgeError.unsupportedVerb)
            }
        }
        commerceInventoryStore.onPlayGesture = { [weak self] itemId in
            guard let self else { return false }
            guard let session = self.session, let id = Uuid.companion.parse(text: itemId) else {
                self.lifecycleStore.consumeViewerNotice(key: .gestureNotInInventory)
                return false
            }
            let started = session.playGesture(itemId: id)
            if !started {
                self.lifecycleStore.consumeViewerNotice(key: .gestureFetchFailed)
            } else if let soundUuid = UUID(uuidString: itemId) {
                self.inWorldAudioEngine.handleEvent(
                    .trigger(
                        soundId: soundUuid,
                        objectId: soundUuid,
                        ownerId: soundUuid,
                        position: self.currentInWorldAvatarPositionBinaural(),
                        gain: 1.0,
                        channel: .gesture
                    )
                )
            }
            return started
        }
        commerceInventoryStore.onPlayGestureAsset = { [weak self] assetId in
            guard let self, let session = self.session, let id = Uuid.companion.parse(text: assetId) else { return false }
            session.playGestureAsset(assetId: id)
            if let soundUuid = UUID(uuidString: assetId) {
                self.inWorldAudioEngine.handleEvent(
                    .trigger(
                        soundId: soundUuid,
                        objectId: soundUuid,
                        ownerId: soundUuid,
                        position: self.currentInWorldAvatarPositionBinaural(),
                        gain: 1.0,
                        channel: .gesture
                    )
                )
            }
            return true
        }
        commerceInventoryStore.onStartAnimation = { [weak self] id in
            guard let session = self?.session, let uuid = Uuid.companion.parse(text: id) else { return }
            session.startAnimation(animId: uuid)
        }
        commerceInventoryStore.onStopAnimation = { [weak self] id in
            guard let session = self?.session, let uuid = Uuid.companion.parse(text: id) else { return }
            session.stopAnimation(animId: uuid)
        }
        // Session 1895: wire the s1891 gesture step sinks
        // that were nil-dropped. Live chat resolves through
        // GestureChatStepPolicy + RLVA canSendChat before
        // the core sendChatLine (Android chat site). Sound
        // steps play locally on the gesture channel at the
        // avatar position, the same audible path
        // onPlayGesture uses; the base exposes no public
        // SoundTrigger send, so the wire half stays owed
        // to a base API - not invented here. Local-preview
        // sound shares that path; local-preview chat has
        // no system-line UI seam yet and stays unwired.
        commerceInventoryStore.onGestureChat = { [weak self] text in
            guard let self, let session = self.session else {
                return
            }
            let restrictions = self.commerceInventoryStore
                .rlvaRestrictions
            guard let resolved = GestureChatStepPolicy
                .resolveLiveChat(text, canSendChat: {
                    restrictions.canSendChat(channel: $0)
                }) else { return }
            session.sendChatLine(
                text: resolved.message,
                chatType: Int32(resolved.chatType),
                channel: Int32(resolved.channel)
            ) { _, _ in }
        }
        commerceInventoryStore.onGestureSoundTrigger = {
            [weak self] soundId in
            guard let self else { return }
            self.inWorldAudioEngine.handleEvent(
                .trigger(
                    soundId: soundId,
                    objectId: soundId,
                    ownerId: soundId,
                    position: self
                        .currentInWorldAvatarPositionBinaural(),
                    gain: 1.0,
                    channel: .gesture
                )
            )
        }
        commerceInventoryStore.onGestureLocalSound =
            commerceInventoryStore.onGestureSoundTrigger
        commerceInventoryStore.onStopAllAnimations = { [weak self] in
            self?.session?.stopAllAnimations()
        }
        commerceInventoryStore.onDispatchScriptWireMessage = { [weak self] message in
            guard let self, let session = self.session,
                  self.commerceInventoryStore.isConnected,
                  self.isCoreSessionConnected,
                  message.viewerOutbound else {
                return false
            }
            switch message.lowNumber {
            case ScriptWireIdPolicy.revokePermissions.lowNumber:
                return session.revokePermissions()
            case ScriptWireIdPolicy.forceScriptControlRelease.lowNumber:
                return session.forceScriptControlRelease()
            default:
                return false
            }
        }
        commerceInventoryStore.onRevokeObjectPermissions = { [weak self] objectId, permissionsMask in
            guard let self, let session = self.session,
                  self.commerceInventoryStore.isConnected,
                  self.isCoreSessionConnected,
                  let targetUuid = Uuid.companion.parse(text: objectId.uuidString.lowercased()) else {
                return false
            }
            return session.revokePermissions(
                objectId: targetUuid,
                objectPermissions: Int64(permissionsMask)
            )
        }
        commerceInventoryStore.onRequestAnimationSourceMetadata = { [weak self] sourceIds in
            guard let self, let session = self.session,
                  self.commerceInventoryStore.isConnected,
                  self.isCoreSessionConnected else {
                return
            }
            let baseIds = sourceIds.compactMap { Uuid.companion.parse(text: $0.uuidString.lowercased()) }
            if !baseIds.isEmpty {
                session.requestAnimationSourceMetadata(sourceIds: baseIds)
            }
        }
        commerceInventoryStore.onResolveAnimationPriorities = { [weak self] animIds in
            guard let self, let session = self.session else { return [:] }
            var resolved: [UUID: Int] = [:]
            var prefetched = 0
            for animId in animIds {
                guard let baseId = Uuid.companion.parse(text: animId.uuidString.lowercased()) else { continue }
                if let priority = session.animationBasePriority(animId: baseId) {
                    resolved[animId] = Int(priority.intValue)
                } else if prefetched < 16 {
                    _ = session.prefetchAnimationAsset(animId: baseId)
                    prefetched += 1
                }
            }
            return resolved
        }
        commerceInventoryStore.onSceneObjectsForAnimationExplorer = { [weak self] in
            guard let self, let session = self.session else { return [:] }
            var map: [UUID: AnimationExplorerSceneObjectInfo] = [:]
            for obj in session.scene.snapshot() {
                guard let rawFullId = obj.fullId,
                      let fullId = UUID(uuidString: "\(rawFullId)") else { continue }
                let cachedProps = session.propertiesStore.get(fullId: rawFullId)
                let ownerId = cachedProps.flatMap { UUID(uuidString: "\($0.ownerId)") }
                map[fullId] = AnimationExplorerSceneObjectInfo(
                    fullId: fullId,
                    localId: Int64(obj.localId),
                    parentId: Int64(obj.parentId),
                    ownerId: ownerId,
                    isAvatar: obj.isAvatar
                )
            }
            return map
        }
        commerceInventoryStore.onObjectPropertiesForAnimationExplorer = { [weak self] in
            guard let self, let session = self.session else { return [:] }
            var map: [UUID: AnimationExplorerObjectPropsInfo] = [:]
            for entry in self.commerceInventoryStore.recentSelfAnimations {
                guard let sourceId = AnimationExplorerPolicy.nonZeroUUID(entry.sourceObjectId),
                      let baseId = Uuid.companion.parse(text: sourceId.uuidString.lowercased()),
                      let props = session.propertiesStore.get(fullId: baseId) else {
                    continue
                }
                let ownerId = UUID(uuidString: "\(props.ownerId)")
                map[sourceId] = AnimationExplorerObjectPropsInfo(
                    name: props.name,
                    ownerId: ownerId
                )
            }
            for cached in self.commerceInventoryStore.objectPropertiesByLocalId.values {
                guard let fullId = cached.fullId, map[fullId] == nil else { continue }
                map[fullId] = AnimationExplorerObjectPropsInfo(
                    name: cached.name,
                    ownerId: cached.ownerId
                )
            }
            return map
        }
        commerceInventoryStore.onAvatarNamesForAnimationExplorer = { [weak self] in
            guard let self else { return [:] }
            var map: [UUID: AnimationExplorerAvatarNameInfo] = [:]
            for (rawKey, name) in self.commerceInventoryStore.knownAgentNames {
                guard let uuid = UUID(uuidString: rawKey) else { continue }
                map[uuid] = AnimationExplorerAvatarNameInfo(
                    displayName: name,
                    legacyFullName: name,
                    canonicalUsername: name
                )
            }
            if let session = self.session {
                for entry in self.commerceInventoryStore.recentSelfAnimations {
                    guard let sourceId = AnimationExplorerPolicy.nonZeroUUID(entry.sourceObjectId),
                          let baseId = Uuid.companion.parse(text: sourceId.uuidString.lowercased()) else {
                        continue
                    }
                    if let agentName = session.nameStore.agentName(id: baseId) {
                        map[sourceId] = AnimationExplorerAvatarNameInfo(
                            displayName: agentName.displayName ?? "",
                            legacyFullName: agentName.fullName,
                            canonicalUsername: agentName.username ?? ""
                        )
                    }
                    if let props = session.propertiesStore.get(fullId: baseId),
                       let ownerUuid = UUID(uuidString: "\(props.ownerId)"),
                       let ownerName = session.nameStore.agentName(id: props.ownerId) {
                        map[ownerUuid] = AnimationExplorerAvatarNameInfo(
                            displayName: ownerName.displayName ?? "",
                            legacyFullName: ownerName.fullName,
                            canonicalUsername: ownerName.username ?? ""
                        )
                    }
                }
            }
            return map
        }
        commerceInventoryStore.onBlacklistAnimationSource = { [weak self] sourceId, sourceName, isAvatar in
            guard let self else { return false }
            let entry = AssetBlacklistEntry(
                id: sourceId,
                name: sourceName.isEmpty ? sourceId.uuidString.lowercased() : sourceName,
                type: isAvatar ? .avatar : .object,
                regionName: self.teleportStore.minimapSnapshot?.regionName ?? "",
                timestampMs: Int64(Date().timeIntervalSince1970 * 1_000)
            )
            return self.socialChatStore.addAssetBlacklistEntry(entry, permanent: true)
        }
        commerceInventoryStore.onCreateLandmark = { [weak self] name, description in
            guard let self, let session = self.session else { return false }
            let created = session.createLandmark(name: name, description: description)
            if !created {
                self.lifecycleStore.consumeViewerNotice(key: .inventoryLandmarksUnknown)
            }
            return created
        }
        commerceInventoryStore.onNearbyObjects = { [weak self] in
            guard let self, let session = self.session else { return [] }
            let cachedProps = self.commerceInventoryStore.objectPropertiesByLocalId
            let knownNames = self.commerceInventoryStore.knownAgentNames
            return session.scene.snapshot().map { obj in
                let localId = Int64(obj.localId)
                let cached = cachedProps[localId]
                let fullUuid = obj.fullId.flatMap { UUID(uuidString: "\($0)") }
                let storeMeta: WorldObjectMetadata? = obj.fullId
                    .flatMap { session.propertiesStore.get(fullId: $0) }
                    .map { props in
                        ObjectPropertiesMapper.worldMetadata(
                            localId: localId,
                            raw: Self.extractRawObjectProperties(from: props, fallbackFullId: fullUuid),
                            isAvatar: obj.isAvatar,
                            isAnimeshRoot: obj.isAnimeshRoot,
                            parentId: Int64(obj.parentId),
                            knownAgentNames: knownNames
                        )
                    }
                let nsObj = obj as NSObject
                let dynamicName = Self.dynamicStringProperty(nsObj, keys: ["name"])
                let dynamicDesc = Self.dynamicStringProperty(nsObj, keys: ["description_", "desc"])
                let dynamicCreatorName = Self.dynamicStringProperty(nsObj, keys: ["creatorName"])
                let dynamicOwnerName = Self.dynamicStringProperty(nsObj, keys: ["ownerName"])
                let dynamicCreatorId = Self.dynamicUuidProperty(nsObj, keys: ["creatorId", "creatorID"])
                let dynamicOwnerId = Self.dynamicUuidProperty(nsObj, keys: ["ownerId", "ownerID"])
                let dynamicSaleType = Self.dynamicIntProperty(nsObj, keys: ["saleType"]) ?? 0
                let dynamicSalePrice = Self.dynamicIntProperty(nsObj, keys: ["salePrice"]) ?? 0
                let resolvedCreatorId = cached?.creatorId ?? storeMeta?.creatorId ?? dynamicCreatorId
                let resolvedOwnerId = cached?.ownerId ?? storeMeta?.ownerId ?? dynamicOwnerId
                let resolvedCreatorName = ObjectPropertiesMapper.normalizedText(cached?.creatorName)
                    ?? ObjectPropertiesMapper.normalizedText(storeMeta?.creatorName)
                    ?? resolvedCreatorId.flatMap { ObjectPropertiesMapper.normalizedText(knownNames[$0]) }
                    ?? dynamicCreatorName
                let resolvedOwnerName = ObjectPropertiesMapper.normalizedText(cached?.ownerName)
                    ?? ObjectPropertiesMapper.normalizedText(storeMeta?.ownerName)
                    ?? resolvedOwnerId.flatMap { ObjectPropertiesMapper.normalizedText(knownNames[$0]) }
                    ?? dynamicOwnerName
                let resolvedName = ObjectPropertiesMapper.normalizedText(cached?.name)
                    ?? ObjectPropertiesMapper.normalizedText(storeMeta?.name)
                    ?? dynamicName
                let resolvedDesc = ObjectPropertiesMapper.normalizedText(cached?.descriptionText)
                    ?? ObjectPropertiesMapper.normalizedText(storeMeta?.descriptionText)
                    ?? dynamicDesc
                let resolvedSaleType = cached?.saleType ?? storeMeta?.saleType ?? dynamicSaleType
                let resolvedSalePrice = cached?.salePrice ?? storeMeta?.salePrice ?? dynamicSalePrice
                let resolvedParentId = Int64(obj.parentId) != 0
                    ? Int64(obj.parentId)
                    : (cached?.parentId ?? 0)
                let worldPos: (x: Double, y: Double, z: Double) = {
                    if let wt = session.scene.worldTransform(o: obj), let pos = wt.first {
                        return (Double(pos.x), Double(pos.y), Double(pos.z))
                    }
                    return (Double(obj.position.x), Double(obj.position.y), Double(obj.position.z))
                }()
                return TextModeObject(
                    localId: localId,
                    fullId: obj.fullId?.description,
                    isAvatar: obj.isAvatar,
                    isAnimeshRoot: obj.isAnimeshRoot,
                    name: resolvedName,
                    descriptionText: resolvedDesc,
                    creatorId: resolvedCreatorId,
                    creatorName: resolvedCreatorName,
                    ownerId: resolvedOwnerId,
                    ownerName: resolvedOwnerName,
                    saleType: resolvedSaleType,
                    salePrice: resolvedSalePrice,
                    parentId: resolvedParentId,
                    x: worldPos.x,
                    y: worldPos.y,
                    z: worldPos.z
                )
            }
        }
        commerceInventoryStore.onInspectObjectProperties = { [weak self] localId in
            guard let self else { return nil }
            return await self.fetchLiveObjectMetadata(localId: localId)
        }
        commerceInventoryStore.onRequestObjectPropertiesBatch = { [weak self] objectIds in
            guard let self else { return [] }
            return await self.fetchLiveObjectMetadataBatch(objectIds: objectIds)
        }
        commerceInventoryStore.onFetchObjectMedia = { [weak self] objectId, localId, objectName in
            guard let self else { return nil }
            let rawCapUrl = self.lifecycleStore.sessionCapabilities[ObjectMediaLlsdCodec.capabilityName]
                ?? self.commerceInventoryStore.objectMediaCapabilityUrl
            guard let rawCapUrl, !rawCapUrl.isEmpty else { return nil }
            return await self.commerceInventoryStore.fetchObjectMediaViaCapability(
                capabilityUrl: rawCapUrl,
                objectId: objectId,
                localId: localId,
                objectName: objectName
            )
        }
        commerceInventoryStore.onUpdateObjectMedia = { [weak self] objectId, localId, objectName, faces, faceCount in
            guard let self else { return .failure(.noActiveSession) }
            let rawCapUrl = self.lifecycleStore.sessionCapabilities[ObjectMediaLlsdCodec.capabilityName]
                ?? self.commerceInventoryStore.objectMediaCapabilityUrl
            guard let rawCapUrl, !rawCapUrl.isEmpty else { return .failure(.missingCapability) }
            return await self.commerceInventoryStore.updateObjectMediaViaCapability(
                capabilityUrl: rawCapUrl,
                objectId: objectId,
                localId: localId,
                objectName: objectName,
                faces: faces,
                faceCount: faceCount
            )
        }
        socialChatStore.onLocalDerenderChanged = { [weak self] snapshot in
            guard let self else { return }
            let blacklistedSoundIds = snapshot.soundIds
            if !blacklistedSoundIds.isEmpty {
                self.inWorldAudioEngine.stopSounds(matching: blacklistedSoundIds)
            }
            guard let session = self.session else { return }
            let derenderedIds = snapshot.objectAndAvatarIds
            guard !derenderedIds.isEmpty else { return }
            for obj in session.scene.snapshot() {
                if let rawId = obj.fullId?.description,
                   let uuid = UUID(uuidString: rawId),
                   derenderedIds.contains(uuid) {
                    self.renderingSettingsStore.removeSceneObject(localId: Int64(obj.localId))
                }
            }
        }
        // Cycle 611 live wiring (#167): MuteAndBlacklistView's
        // refresh/add/remove run through these handlers, which
        // were never assigned - a capability-true build still
        // failed every mute action as "not available". The base
        // verbs are fire-and-forget (the protocol has no mute
        // confirmation); the muteStore.entries collector below
        // republishes the list and is the source of truth.
        socialChatStore.onRequestMuteList = { [weak self] in
            guard let self, let session = self.session else { return nil }
            session.requestMuteList()
            return self.socialChatStore.muteList
        }
        socialChatStore.onAddMuteEntry = { [weak self] entry in
            guard let self, let session = self.session,
                  let id = Uuid.companion.parse(text: entry.id.uuidString),
                  let type = linkpoint_base.MuteType.companion.fromCode(
                      code: Int32(entry.type.rawValue)
                  )
            else { return false }
            session.addMute(
                type: type,
                id: id,
                name: entry.name,
                flags: Int32(entry.flags)
            )
            return true
        }
        socialChatStore.onRemoveMuteEntry = { [weak self] entry in
            guard let self, let session = self.session,
                  let id = Uuid.companion.parse(text: entry.id.uuidString)
            else { return false }
            session.removeMute(id: id, name: entry.name)
            return true
        }
        socialChatStore.onSubmitAbuseReport = { [weak self] submission in
            guard let self, let session = self.session else {
                return .offline(reason: AbuseReportValidator.offlineNotice)
            }
            return await Self.invokeUserReport(on: session, submission: submission)
        }
        commerceInventoryStore.onRezzedObjectCandidates = { [weak self] in
            guard let session = self?.session else { return [] }
            return session.scene.snapshot().map { obj in
                let objectName = obj.fullId.flatMap { session.propertiesStore.get(fullId: $0)?.name }
                return RezzedObjectCandidate(
                    localId: Int64(obj.localId),
                    parentId: Int64(obj.parentId),
                    isAvatar: obj.isAvatar,
                    name: objectName
                )
            }
        }
        commerceInventoryStore.onRequestTaskInventory = { [weak self] localId in
            guard let session = self?.session else { return false }
            return session.requestTaskInventory(localId: localId)
        }
        commerceInventoryStore.onTaskInventoryItems = { [weak self] localId in
            guard let session = self?.session,
                  let fullId = session.scene.get(localId: localId)?.fullId,
                  let items = session.taskInventoryFor(taskId: fullId)
            else {
                return nil
            }
            return items.compactMap { entry in
                guard let id = UUID(uuidString: "\(entry.itemId)") else { return nil }
                let entryObj = entry as NSObject
                let parsedAssetId: UUID? = {
                    let selector = NSSelectorFromString("assetId")
                    guard entryObj.responds(to: selector),
                          let rawAsset = entryObj.value(forKey: "assetId") else {
                        return nil
                    }
                    return UUID(uuidString: String(describing: rawAsset))
                }()
                let parsedOwnerMask: Int64 = Self.dynamicUInt64Property(
                    entryObj,
                    keys: ["ownerMask", "ownerPerms"]
                ).map { Int64(bitPattern: $0) } ?? 0x7FFF_FFFF
                return TaskInventoryEntry(
                    id: id,
                    name: entry.name,
                    assetType: Int(entry.assetType),
                    canCopy: entry.canCopy,
                    isScript: entry.isScript,
                    assetId: parsedAssetId,
                    ownerMask: parsedOwnerMask
                )
            }
        }
        commerceInventoryStore.onCopyTaskInventoryToFolder = { [weak self] localId, itemId, folderId in
            guard let session = self?.session,
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString),
                  let folderUuid = Uuid.companion.parse(text: folderId.uuidString)
            else {
                return false
            }
            return session.moveTaskInventoryToFolder(localId: localId, itemId: itemUuid, folderId: folderUuid)
        }
        commerceInventoryStore.onRemoveTaskInventoryItem = { [weak self] localId, itemId in
            guard let session = self?.session,
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString)
            else {
                return false
            }
            return await Self.invokeRemoveTaskInventoryItem(
                on: session,
                localId: localId,
                itemUuid: itemUuid
            )
        }
        commerceInventoryStore.onInsertTaskInventoryItem = { [weak self] localId, itemId in
            guard let session = self?.session,
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString)
            else {
                return false
            }
            return Self.invokeInsertTaskInventoryItem(
                on: session,
                localId: localId,
                itemUuid: itemUuid
            )
        }
        commerceInventoryStore.onCreateTaskScript = { [weak self] localId, name, source, running, mono in
            guard let session = self?.session else { return false }
            return await Self.invokeCreateTaskScript(
                on: session,
                localId: localId,
                name: name,
                source: source,
                running: running,
                mono: mono
            )
        }
        commerceInventoryStore.onFetchScriptSource = { [weak self] target, notecardSession in
            guard let self else { throw InventoryBridgeError.noSession }
            return try await self.fetchScriptSourceFromBridge(
                target: target,
                notecardSession: notecardSession
            )
        }
        commerceInventoryStore.onSaveCompileScript = { [weak self] target, source, running, mono in
            guard let session = self?.session else {
                return .failed("Not connected to simulator.")
            }
            return await Self.invokeSaveCompileScript(
                on: session,
                target: target,
                source: source,
                running: running,
                mono: mono
            )
        }
        commerceInventoryStore.onSetScriptRunning = { [weak self] localId, itemId, running in
            guard let session = self?.session,
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString)
            else {
                return false
            }
            return Self.invokeSetScriptRunning(
                on: session,
                localId: localId,
                itemUuid: itemUuid,
                running: running
            )
        }
        commerceInventoryStore.onResetScript = { [weak self] localId, itemId in
            guard let session = self?.session,
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString)
            else {
                return false
            }
            return Self.invokeResetScript(
                on: session,
                localId: localId,
                itemUuid: itemUuid
            )
        }
        commerceInventoryStore.onRequestScriptRunning = { [weak self] localId, itemId in
            guard let session = self?.session,
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString)
            else {
                return nil
            }
            return Self.invokeRequestScriptRunning(
                on: session,
                localId: localId,
                itemUuid: itemUuid
            )
        }
        commerceInventoryStore.onDeleteObject = { [weak self] localId, force in
            guard let session = self?.session else { return false }
            return session.deleteObject(localId: localId, force: force)
        }
        commerceInventoryStore.onTakeObject = { [weak self] localId in
            guard let session = self?.session else { return false }
            return Self.invokeSingleLocalIdBoolSelector(
                on: session,
                selectorName: "takeObjectLocalId:",
                localId: localId
            )
        }
        commerceInventoryStore.onTakeObjectCopy = { [weak self] localId in
            guard let session = self?.session else { return false }
            return Self.invokeSingleLocalIdBoolSelector(
                on: session,
                selectorName: "takeObjectCopyLocalId:",
                localId: localId
            )
        }
        commerceInventoryStore.onCreateNotecard = { [weak self] folderId, name, body in
            guard let session = self?.session,
                  let folderUuid = Uuid.companion.parse(text: folderId.uuidString)
            else {
                throw InventoryBridgeError.noSession
            }
            let created = try await session.createNotecardAsync(
                folderId: folderUuid,
                name: name,
                bodyText: body,
                description: ""
            )
            guard let createdId = UUID(uuidString: "\(created.id)") else { return nil }
            let createdParentId = UUID(uuidString: "\(created.parentId)") ?? folderId
            return InventoryItemInfo(
                id: createdId,
                parentId: createdParentId,
                name: created.name,
                assetType: Int(created.assetType),
                description: created.description_,
                assetId: created.assetId.flatMap { UUID(uuidString: "\($0)") },
                invType: Int(created.invType),
                flags: Int(created.flags),
                creatorId: UUID(uuidString: "\(created.creatorId)") ?? InventoryStreaming.nullUuid,
                ownerId: UUID(uuidString: "\(created.ownerId)") ?? InventoryStreaming.nullUuid,
                groupId: UUID(uuidString: "\(created.groupId)") ?? InventoryStreaming.nullUuid,
                groupOwned: created.groupOwned,
                baseMask: UInt32(bitPattern: created.baseMask),
                ownerMask: UInt32(bitPattern: created.ownerMask),
                groupMask: UInt32(bitPattern: created.groupMask),
                everyoneMask: UInt32(bitPattern: created.everyoneMask),
                nextOwnerMask: UInt32(bitPattern: created.nextOwnerMask),
                saleType: Int(created.saleType),
                salePrice: Int(created.salePrice),
                creationDate: created.creationDate
            )
        }
        commerceInventoryStore.onSaveNotecardText = { [weak self] itemId, body, embeddedItemsBlock in
            guard let self else {
                throw InventoryBridgeError.noSession
            }
            if let embeddedItemsBlock, !embeddedItemsBlock.isEmpty {
                return try await self.commerceInventoryStore.uploadNotecardUpdateViaCapability(
                    itemId: itemId,
                    body: body,
                    embeddedItemsBlock: embeddedItemsBlock
                )
            }
            guard let session = self.session,
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString)
            else {
                throw InventoryBridgeError.noSession
            }
            let newAsset = try await session.saveNotecardText(itemId: itemUuid, bodyText: body)
            return UUID(uuidString: "\(newAsset)")
        }
        commerceInventoryStore.onGiveInventoryItem = { [weak self] itemId, recipientId in
            guard let session = self?.session,
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString),
                  let recipientUuid = Uuid.companion.parse(text: recipientId.uuidString)
            else {
                throw InventoryBridgeError.noSession
            }
            return session.giveInventoryItem(itemId: itemUuid, recipientId: recipientUuid)
        }
        commerceInventoryStore.onGiveInventoryFolder = { [weak self] folderId, recipientId in
            guard let session = self?.session,
                  let folderUuid = Uuid.companion.parse(text: folderId.uuidString),
                  let recipientUuid = Uuid.companion.parse(text: recipientId.uuidString)
            else {
                throw InventoryBridgeError.noSession
            }
            return session.giveInventoryFolder(folderId: folderUuid, recipientId: recipientUuid)
        }
        commerceInventoryStore.onTouchObject = { [weak self] localId in
            self?.session?.touchObject(localId: Int64(localId), surface: nil)
        }
        commerceInventoryStore.onTouchObjectFace = { [weak self] localId, face, uv, st, position in
            guard let session = self?.session else { return }
            let safeUv0 = uv.0.isFinite ? uv.0 : 0.5
            let safeUv1 = uv.1.isFinite ? uv.1 : 0.5
            let safeSt0 = st.0.isFinite ? st.0 : 0.5
            let safeSt1 = st.1.isFinite ? st.1 : 0.5
            let safePosition: [Float]
            if let position, position.0.isFinite, position.1.isFinite, position.2.isFinite {
                safePosition = [position.0, position.1, position.2]
            } else {
                safePosition = [0, 0, 0]
            }
            let surface = linkpoint_base.Messages.GrabSurfaceInfo(
                uvCoord: Self.kotlinFloatArray(from: [safeUv0, safeUv1, 0]),
                stCoord: Self.kotlinFloatArray(from: [safeSt0, safeSt1, 0]),
                faceIndex: Int32(face),
                position: Self.kotlinFloatArray(from: safePosition),
                normal: Self.kotlinFloatArray(from: [0, 0, 0]),
                binormal: Self.kotlinFloatArray(from: [0, 0, 0])
            )
            session.touchObject(localId: Int64(localId), surface: surface)
        }
        commerceInventoryStore.onGrabObject = { [weak self] localId in
            self?.session?.grabObject(localId: Int64(localId), grabOffset: nil, surface: nil)
        }
        commerceInventoryStore.onMoveGrabbedObject = { [weak self] localId, offset, position, timeSinceLastMs in
            guard let session = self?.session, localId > 0, offset.count >= 3, position.count >= 3 else {
                return false
            }
            guard let targetUuid = session.scene.get(localId: localId)?.fullId
                ?? session.scene.snapshot().first(where: { Int64($0.localId) == localId })?.fullId else {
                return false
            }
            let grabOffset = KotlinFloatArray(size: 3)
            let grabPos = KotlinFloatArray(size: 3)
            for idx in 0 ..< 3 {
                grabOffset.set(index: Int32(idx), value: offset[idx])
                grabPos.set(index: Int32(idx), value: position[idx])
            }
            session.moveGrabbedObject(
                objectId: targetUuid,
                grabOffsetInitial: grabOffset,
                grabPosition: grabPos,
                timeSinceLastMs: min(max(timeSinceLastMs, 0), 100),
                surface: nil
            )
            return true
        }
        commerceInventoryStore.onReleaseGrab = { [weak self] localId in
            self?.session?.releaseGrab(localId: Int64(localId), surface: nil)
        }
        commerceInventoryStore.onCreatePrim = { [weak self] preset, position, scaleOverride in
            guard let session = self?.session else { return false }
            let scale = scaleOverride ?? preset.defaultScale
            return session.createPrim(
                pcode: Int32(preset.pcode),
                material: Int32(preset.material),
                pathCurve: Int32(preset.pathCurve),
                profileCurve: Int32(preset.profileCurve),
                pathBegin: Int32(preset.pathBeginWire),
                pathEnd: Int32(preset.pathEndWire),
                pathScaleX: Int32(preset.pathScaleXWire),
                pathScaleY: Int32(preset.pathScaleYWire),
                profileBegin: Int32(preset.profileBeginWire),
                profileEnd: Int32(preset.profileEndWire),
                profileHollow: Int32(preset.profileHollowWire),
                rayEndX: position.x,
                rayEndY: position.y,
                rayEndZ: position.z,
                scaleX: scale.x,
                scaleY: scale.y,
                scaleZ: scale.z,
                rotationX: 0,
                rotationY: 0,
                rotationZ: 0
            )
        }
        commerceInventoryStore.onUpdateObjectTransform = { [weak self] localId, transform, typeMask in
            guard let session = self?.session,
                  localId > 0,
                  transform.hasFiniteComponents else { return false }
            let quat = transform.packedQuaternionXYZ
            return session.updateObjectTransform(
                localId: localId,
                typeMask: Int32(typeMask),
                posX: transform.position.x,
                posY: transform.position.y,
                posZ: transform.position.z,
                rotX: quat.x,
                rotY: quat.y,
                rotZ: quat.z,
                scaleX: transform.scale.x,
                scaleY: transform.scale.y,
                scaleZ: transform.scale.z
            )
        }
        commerceInventoryStore.onUpdateObjectShape = { [weak self] localId, draft in
            guard let session = self?.session, localId > 0 else { return false }
            let wire = draft.wireFields
            return session.updateObjectShape(
                localId: localId,
                pathCurve: Int32(wire.pathCurve),
                profileCurve: Int32(wire.profileCurve),
                pathBegin: Int32(wire.pathBegin),
                pathEnd: Int32(wire.pathEnd),
                pathScaleX: Int32(wire.pathScaleX),
                pathScaleY: Int32(wire.pathScaleY),
                pathShearX: Int32(wire.pathShearX),
                pathShearY: Int32(wire.pathShearY),
                pathTwist: Int32(wire.pathTwist),
                pathTwistBegin: Int32(wire.pathTwistBegin),
                pathRadiusOffset: Int32(wire.pathRadiusOffset),
                pathTaperX: Int32(wire.pathTaperX),
                pathTaperY: Int32(wire.pathTaperY),
                pathRevolutions: Int32(wire.pathRevolutions),
                pathSkew: Int32(wire.pathSkew),
                profileBegin: Int32(wire.profileBegin),
                profileEnd: Int32(wire.profileEnd),
                profileHollow: Int32(wire.profileHollow)
            )
        }
        commerceInventoryStore.onUpdateObjectFlags = { [weak self] localId, flags in
            guard let session = self?.session, localId > 0 else { return false }
            return session.updateObjectFlags(
                localId: localId,
                usePhysics: flags.physical,
                isTemporary: flags.temporary,
                isPhantom: flags.phantom,
                castsShadows: flags.castsShadows
            )
        }
        commerceInventoryStore.onLinkObjects = { [weak self] localIds in
            guard let session = self?.session, localIds.count >= 2 else { return false }
            return session.linkObjects(localIds: localIds.map { KotlinLong(value: $0) })
        }
        commerceInventoryStore.onDelinkObjects = { [weak self] localIds in
            guard let session = self?.session, !localIds.isEmpty else { return false }
            return session.delinkObjects(localIds: localIds.map { KotlinLong(value: $0) })
        }
        commerceInventoryStore.onDuplicateObjects = { [weak self] localIds, offset in
            guard let session = self?.session, !localIds.isEmpty else { return false }
            return session.duplicateObjects(
                localIds: localIds.map { KotlinLong(value: $0) },
                offsetX: offset.x,
                offsetY: offset.y,
                offsetZ: offset.z,
                duplicateFlags: 0
            )
        }
        commerceInventoryStore.onDeRezObjects = { [weak self] localIds, action, folderId in
            guard let session = self?.session, !localIds.isEmpty else { return false }
            let destinationFolder = folderId.flatMap { Uuid.companion.parse(text: $0.uuidString) }
            return session.deRezObjects(
                localIds: localIds.map { KotlinLong(value: $0) },
                destination: Int32(action.rawValue),
                destinationFolderId: destinationFolder
            )
        }
        commerceInventoryStore.onResetObjectScript = { [weak self] objectId, itemId in
            guard let session = self?.session,
                  let objUuid = Uuid.companion.parse(text: objectId.uuidString),
                  let itemUuid = Uuid.companion.parse(text: itemId.uuidString) else {
                return false
            }
            return session.resetObjectScript(objectId: objUuid, itemId: itemUuid)
        }
        commerceInventoryStore.onSetObjectName = { [weak self] localId, name in
            guard let session = self?.session, localId > 0 else { return false }
            return session.setObjectName(localId: localId, name: name)
        }
        commerceInventoryStore.onSetObjectDescription = { [weak self] localId, description in
            guard let session = self?.session, localId > 0 else { return false }
            return session.setObjectDescription(localId: localId, description: description)
        }
        commerceInventoryStore.onSetObjectPermissions = { [weak self] localId, field, set, mask, override in
            guard let session = self?.session, localId > 0, mask != 0 else { return false }
            return session.setObjectPermissions(
                localId: localId,
                field: Int32(field),
                set: set,
                mask: mask,
                override: override
            )
        }
        commerceInventoryStore.onSetObjectSaleInfo = { [weak self] localId, saleType, salePrice in
            guard let session = self?.session, localId > 0, salePrice >= 0 else { return false }
            return session.setObjectSaleInfo(
                localId: localId,
                saleType: Int32(saleType),
                salePrice: Int32(salePrice)
            )
        }
        commerceInventoryStore.onSetObjectClickAction = { [weak self] localId, clickAction in
            guard let session = self?.session, localId > 0 else { return false }
            return session.setObjectClickAction(localId: localId, clickAction: Int32(clickAction))
        }
        commerceInventoryStore.onUpdateObjectExtraParams = { [weak self] localId, paramType, inUse, bytes in
            guard let session = self?.session, localId > 0 else { return false }
            let payload = Self.kotlinByteArray(from: Data(bytes))
            return session.updateObjectExtraParams(
                localId: localId,
                paramType: Int32(paramType),
                paramInUse: inUse,
                paramData: payload
            )
        }
        commerceInventoryStore.onSetObjectMaterial = { [weak self] localId, material in
            guard let session = self?.session, localId > 0 else { return false }
            return session.setObjectMaterial(localId: localId, material: Int32(material))
        }
        commerceInventoryStore.onUpdateObjectPhysics = { [weak self] localId, flags, physics in
            guard let session = self?.session, localId > 0 else { return false }
            let clamped = physics.clamped()
            return session.updateObjectPhysics(
                localId: localId,
                usePhysics: flags.physical,
                isTemporary: flags.temporary,
                isPhantom: flags.phantom,
                castsShadows: flags.castsShadows,
                physicsShapeType: Int32(clamped.shapeType.rawValue),
                density: clamped.density,
                friction: clamped.friction,
                restitution: clamped.restitution,
                gravityMultiplier: clamped.gravityMultiplier
            )
        }
        commerceInventoryStore.onRlvaRestrictionsChanged = { [weak self] store in
            self?.rlvaRuntimeCoordinator.handleRestrictionsChanged(store)
        }
        commerceInventoryStore.onIsAvatarSeated = { [weak self] in
            guard let locomotion = self?.renderingSettingsStore.movementLocomotion else { return false }
            return locomotion.isSeated || locomotion.isGroundSitting
        }
        commerceInventoryStore.onAvatarDistanceToObject = { [weak self] (objectId: UUID?, localId: Int64) -> Double? in
            guard let self, let session = self.session,
                  let regionPos = self.latestCoreRegionInfo?.position, regionPos.size >= 3 else {
                return nil
            }
            let targetObj: linkpoint_base.SimObject? = {
                if localId > 0, let obj = session.scene.get(localId: localId) {
                    return obj
                }
                if let objectId {
                    return session.scene.snapshot().first {
                        $0.fullId?.description.caseInsensitiveCompare(objectId.uuidString) == .orderedSame
                    }
                }
                return nil
            }()
            guard let targetObj else { return nil }
            let targetPos: (x: Double, y: Double, z: Double) = {
                if let wt = session.scene.worldTransform(o: targetObj), let pos = wt.first {
                    return (Double(pos.x), Double(pos.y), Double(pos.z))
                }
                return (Double(targetObj.position.x), Double(targetObj.position.y), Double(targetObj.position.z))
            }()
            let dx = targetPos.x - Double(regionPos.get(index: 0))
            let dy = targetPos.y - Double(regionPos.get(index: 1))
            let dz = targetPos.z - Double(regionPos.get(index: 2))
            let distance = (dx * dx + dy * dy + dz * dz).squareRoot()
            return distance.isFinite ? distance : nil
        }
        rlvaRuntimeCoordinator.onApplyRunSitRestrictions = { [weak self] restrictions, connected, sceneActive in
            guard let self else {
                return RlvaRunSitLockPolicy.RestrictionTransition(
                    state: RlvaRunSitLockPolicy.RunState(),
                    setAlwaysRunToSync: nil,
                    sendAgentUpdate: false,
                    deferredUntilSceneActive: false
                )
            }
            return self.renderingSettingsStore.applyRlvaRunSitRestrictions(
                restrictions,
                connected: connected,
                sceneActive: sceneActive
            )
        }
        rlvaRuntimeCoordinator.onSyncAlwaysRun = { [weak self] enabled in
            self?.session?.setAlwaysRun(enabled: enabled)
        }
        rlvaRuntimeCoordinator.onSendAgentUpdate = { [weak self] in
            self?.session?.sendImmediateAgentUpdate()
        }
        rlvaRuntimeCoordinator.onCameraLimitsChanged = { [weak self] limits in
            self?.renderingSettingsStore.updateRlvaCameraDistanceLimits(
                minMeters: limits.minDistanceMeters,
                maxMeters: limits.maxDistanceMeters
            )
        }
        rlvaRuntimeCoordinator.onVisionSphereChanged = { [weak self] sphere in
            self?.renderingSettingsStore.updateRlvaVisionSphereState(sphere)
        }
        commerceInventoryStore.onSitOnGround = { [weak self] in
            guard let self, let session = self.session,
                  self.currentSitPauseConnectionState() == .connected else { return }
            session.sitOnGround()
            self.sitPauseHandoverExecutor.sitOnGround()
        }
        commerceInventoryStore.onSitOnObject = { [weak self] objectId, localId in
            guard let session = self?.session else { return false }
            let targetUuid: linkpoint_base.Uuid?
            if let objectId {
                targetUuid = Uuid.companion.parse(text: objectId.uuidString)
            } else {
                targetUuid = session.scene.snapshot().first { Int64($0.localId) == localId }?.fullId
            }
            guard let targetUuid else { return false }
            session.requestSitOnObject(targetId: targetUuid, offset: nil)
            return true
        }
        commerceInventoryStore.onApplyLegacyObjectTexture = { [weak self] localId, _, textureEntry in
            guard let self, let session = self.session, localId > 0 else { return false }
            let sanitized = self.commerceInventoryStore.localTextureRegistry.sanitizeForSimulator(
                localId: localId,
                textureEntry: textureEntry
            )
            guard !LocalTextureRegistry.containsSyntheticUuid(in: sanitized) else { return false }
            let encoded = sanitized.encodeData()
            guard !encoded.isEmpty else { return false }
            let payload = KotlinByteArrayBridge.kotlinByteArray(from: encoded)
            return session.sendObjectImage(localId: localId, textureEntry: payload)
        }
        // Session 1843: supply the scene's current wire
        // TextureEntry (base SimObject.textures) so Build
        // Studio seeds from the prim's real entry and
        // other-prim promotion dispatch (s1842) can run
        // live instead of skipping every other prim.
        commerceInventoryStore.onTextureEntryForObject = { [weak self] localId in
            guard let self, let session = self.session, localId > 0,
                  let textures = session.scene.get(localId: localId)?.textures
            else { return nil }
            return self.swiftTextureEntry(from: textures)
        }
        commerceInventoryStore.onCommitPbrMaterialBatch = { [weak self] objectId, localId, sides, nextState in
            guard let self, let session = self.session else { return false }
            let resolvedObjectId: UUID?
            if let objectId {
                resolvedObjectId = objectId
            } else if let localId, localId > 0,
                      let sceneFullId = session.scene.get(localId: localId)?.fullId {
                resolvedObjectId = UUID(uuidString: "\(sceneFullId)")
            } else {
                resolvedObjectId = nil
            }
            guard let resolvedObjectId,
                  resolvedObjectId != BuildStudioAssetPickerPolicy.nilUuid else {
                return false
            }
            return try await self.commerceInventoryStore.postModifyMaterialParamsBatch(
                objectId: resolvedObjectId,
                sides: sides,
                nextState: nextState
            )
        }
        commerceInventoryStore.onStandUp = { [weak self] in
            guard let self, let session = self.session,
                  self.currentSitPauseConnectionState() == .connected else { return }
            session.standUp()
            self.sitPauseHandoverExecutor.standUp()
            if self.renderingSettingsStore.autoResetSkeletonAfterStandUp {
                let trackedIds = self.renderingSettingsStore.avatarPoseCoordinator.trackedAvatarIds
                self.cameraDirectorStore.resetAllSelfPoserOverrides(trackedAvatarIds: trackedIds)
                self.renderingSettingsStore.resetSelfSkeleton()
            }
        }
        commerceInventoryStore.onQueueTeleportPrompt = { [weak self] dest in
            self?.teleportStore.queueTeleportPrompt(dest)
        }
        commerceInventoryStore.onTeleportToLandmark = { [weak self] itemId, _ in
            self?.transportTeleportLandmark(id: itemId) ?? false
        }
        commerceInventoryStore.onTeleportHome = { [weak self] in
            self?.transportTeleportHome() ?? false
        }
        commerceInventoryStore.onGroupNameResolved = { [weak self] groupId, name in
            self?.socialChatStore.noteResolvedGroupName(groupId: groupId, name: name)
        }

        // Social & Chat wiring
        socialChatStore.onOpenGroupChat = { [weak self] groupId in
            guard let session = self?.session, let id = Uuid.companion.parse(text: groupId.uuidString) else { return }
            session.openGroupChat(groupId: id)
        }
        socialChatStore.onStartConferenceIm = { [weak self] participantIds, title in
            guard let session = self?.session else { return nil }
            let baseIds = participantIds.compactMap { Uuid.companion.parse(text: $0.uuidString) }
            guard baseIds.count >= ConferenceImBounds.minParticipants,
                  let conferenceId = session.startConferenceIm(participantIds: baseIds, title: title) else {
                return nil
            }
            return UUID(uuidString: "\(conferenceId)")
        }
        socialChatStore.onSendGroupChat = { [weak self] groupId, text in
            guard let session = self?.session, let id = Uuid.companion.parse(text: groupId.uuidString) else { return false }
            session.sendGroupChat(groupId: id, text: text)
            return true
        }
        socialChatStore.onLeaveGroupChat = { [weak self] groupId in
            guard let session = self?.session, let id = Uuid.companion.parse(text: groupId.uuidString) else { return }
            session.leaveGroupChat(groupId: id)
        }
        socialChatStore.onRequestGroupNotices = { [weak self] groupId in
            guard let self,
                  self.lifecycleStore.hasLiveSession,
                  let session = self.session,
                  self.socialChatStore.muteCapabilities.requestGroupNotices,
                  let id = Uuid.companion.parse(text: groupId.uuidString)
            else {
                return false
            }
            session.requestGroupNotices(groupId: id)
            return true
        }
        socialChatStore.onRequestGroupNotice = { [weak self] noticeId in
            guard let self,
                  self.lifecycleStore.hasLiveSession,
                  let session = self.session,
                  let id = Uuid.companion.parse(text: noticeId.uuidString)
            else {
                return false
            }
            session.requestGroupNotice(noticeId: id)
            return true
        }
        socialChatStore.onActivateGroupTag = { [weak self] groupId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.activateGroupTag(groupId: groupId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let activated):
                        completion(.success(activated))
                    case .unsupported:
                        completion(.failure(DirectoryBridgeError(
                            message: "Group tag activation is not yet supported on this grid."
                        )))
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        socialChatStore.onLeaveGroup = { [weak self] groupId, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let selector = NSSelectorFromString("leaveGroupGroupId:")
            guard (session as NSObject).responds(to: selector) else {
                completion(.failure(DirectoryBridgeError(
                    message: "Leaving a group is not supported on this grid or base build."
                )))
                return
            }
            session.leaveGroup(groupId: coreGroupId)
            completion(.success(()))
        }
        socialChatStore.onSendGroupNotice = { [weak self] groupId, subject, body, attachmentItemId, completion in
            guard let self,
                  self.lifecycleStore.hasLiveSession,
                  let session = self.session
            else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let coreAttachmentId: Uuid?
            if let attachmentItemId {
                guard let parsed = Uuid.companion.parse(text: attachmentItemId.uuidString) else {
                    completion(.failure(DirectoryBridgeError(message: "Invalid attachment identifier.")))
                    return
                }
                coreAttachmentId = parsed
            } else {
                coreAttachmentId = nil
            }
            let selector = NSSelectorFromString("sendGroupNoticeGroupId:subject:body:attachmentItemId:")
            guard (session as NSObject).responds(to: selector) else {
                completion(.failure(DirectoryBridgeError(
                    message: "Sending group notices is not supported on this grid or base build."
                )))
                return
            }
            session.sendGroupNotice(
                groupId: coreGroupId,
                subject: subject,
                body: body,
                attachmentItemId: coreAttachmentId
            )
            completion(.success(()))
        }
        socialChatStore.onAnswerGroupNoticeAttachment = { [weak self] notice, accept in
            guard let self, let session = self.session, let base = self.latestCoreNoticesById[notice.id] else { return }
            session.respondToGroupNoticeAttachment(notice: base, accept: accept)
        }
        socialChatStore.onSetGroupAcceptNotices = { [weak self] groupId, acceptNotices, listInProfile in
            guard let self,
                  let session = self.session,
                  self.socialChatStore.muteCapabilities.setGroupAcceptNotices,
                  let gid = Uuid.companion.parse(text: groupId.uuidString) else {
                return false
            }
            session.setGroupAcceptNotices(
                groupId: gid,
                acceptNotices: acceptNotices,
                listInProfile: listInProfile
            )
            return true
        }
        socialChatStore.onRequestGroupProfile = { [weak self] groupId, completion in
            guard let self else { return }
            let hasSession = self.session != nil
            self.directoryGateway.fetchGroupProfile(groupId: groupId, hasSession: hasSession) { outcome in
                Task { @MainActor in
                    switch outcome {
                    case .live(let profile):
                        completion(.success(profile))
                    case .unsupported:
                        if let session = self.session,
                           let coreGroupId = Uuid.companion.parse(text: groupId.uuidString),
                           (session as NSObject).responds(to: NSSelectorFromString("requestGroupProfileGroupId:")) {
                            session.requestGroupProfile(groupId: coreGroupId)
                            if let cached = self.socialChatStore.groupProfilesByGroup[groupId] {
                                completion(.success(cached))
                            }
                        } else {
                            completion(.failure(DirectoryBridgeError(
                                message: "Group profile details are not supported on this grid or base build."
                            )))
                        }
                    case .failed(let message):
                        completion(.failure(DirectoryBridgeError(message: message)))
                    }
                }
            }
        }
        socialChatStore.onRequestGroupMembers = { [weak self] groupId, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            if (session as NSObject).responds(to: NSSelectorFromString("requestGroupMembersGroupId:completionHandler:")) {
                Task { @MainActor in
                    do {
                        try await session.requestGroupMembers(groupId: coreGroupId)
                        completion(.success([]))
                    } catch {
                        completion(.failure(error))
                    }
                }
            } else if Self.invokeGroupUuidSelector(
                on: session,
                selectors: ["requestGroupMembersGroupId:", "requestGroupMemberDataGroupId:"],
                uuid: coreGroupId
            ) {
                completion(.success([]))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Member roster loading is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onRequestGroupRoles = { [weak self] groupId, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            if Self.invokeGroupUuidSelector(
                on: session,
                selectors: ["requestGroupRolesGroupId:"],
                uuid: coreGroupId
            ) {
                completion(.success([]))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Group roles are not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onRequestGroupTitles = { [weak self] groupId, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            if Self.invokeGroupUuidSelector(
                on: session,
                selectors: ["requestGroupTitlesGroupId:"],
                uuid: coreGroupId
            ) {
                completion(.success([]))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Group role titles are not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onRequestGroupBans = { [weak self] groupId, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            if Self.invokeGroupUuidSelector(
                on: session,
                selectors: ["requestGroupBansGroupId:"],
                uuid: coreGroupId
            ) {
                completion(.success([]))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Group ban lists are not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onUpdateGroupInfo = { [weak self] groupId, draft, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let selector = NSSelectorFromString(
                "updateGroupInfoGroupId:charter:showInList:insigniaId:membershipFee:openEnrollment:allowPublish:maturePublish:"
            )
            if (session as NSObject).responds(to: selector) {
                let coreInsigniaId = draft.insigniaId
                    .flatMap { Uuid.companion.parse(text: $0.uuidString) }
                    ?? Uuid.companion.ZERO
                session.updateGroupInfo(
                    groupId: coreGroupId,
                    charter: draft.charter,
                    showInList: draft.showInList,
                    insigniaId: coreInsigniaId,
                    membershipFee: Int32(draft.membershipFee),
                    openEnrollment: draft.openEnrollment,
                    allowPublish: draft.allowPublish,
                    maturePublish: draft.maturePublish
                )
                completion(.success(()))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Updating group settings is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onSetActiveGroupTitle = { [weak self] groupId, roleId, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString),
                  let coreRoleId = Uuid.companion.parse(text: roleId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group or role identifier.")))
                return
            }
            if (session as NSObject).responds(to: NSSelectorFromString("setGroupTitleRoleGroupId:roleId:")) {
                session.setGroupTitleRole(groupId: coreGroupId, roleId: coreRoleId)
                completion(.success(()))
            } else if Self.invokeGroupTwoUuidSelector(
                on: session,
                selectors: ["setGroupTitleGroupId:roleId:", "updateGroupTitleGroupId:roleId:"],
                first: coreGroupId,
                second: coreRoleId
            ) {
                completion(.success(()))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Switching role titles is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onInviteGroupMembers = { [weak self] groupId, roleId, residentIds, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString),
                  let coreRoleId = Uuid.companion.parse(text: roleId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group or role identifier.")))
                return
            }
            let coreAgentIds = residentIds.compactMap { Uuid.companion.parse(text: $0.uuidString) }
            guard !coreAgentIds.isEmpty else {
                completion(.failure(DirectoryBridgeError(message: "No valid resident identifiers to invite.")))
                return
            }
            if Self.invokeGroupInviteSelector(
                on: session,
                groupId: coreGroupId,
                roleId: coreRoleId,
                agentIds: coreAgentIds
            ) {
                completion(.success(()))
            } else if (session as NSObject).responds(to: NSSelectorFromString("inviteToGroupGroupId:inviteeId:roleId:")) {
                for agentId in coreAgentIds {
                    session.inviteToGroup(groupId: coreGroupId, inviteeId: agentId, roleId: coreRoleId)
                }
                completion(.success(()))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Sending group invitations is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onEjectGroupMembers = { [weak self] groupId, memberIds, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let coreAgentIds = memberIds.compactMap { Uuid.companion.parse(text: $0.uuidString) }
            guard !coreAgentIds.isEmpty else {
                completion(.failure(DirectoryBridgeError(message: "No valid member identifiers to eject.")))
                return
            }
            if Self.invokeGroupUuidArraySelector(
                on: session,
                selectors: ["ejectGroupMembersGroupId:agentIds:"],
                groupId: coreGroupId,
                agentIds: coreAgentIds
            ) {
                completion(.success(()))
            } else if (session as NSObject).responds(to: NSSelectorFromString("ejectGroupMemberGroupId:memberId:")) {
                for agentId in coreAgentIds {
                    session.ejectGroupMember(groupId: coreGroupId, memberId: agentId)
                }
                completion(.success(()))
            } else if (session as NSObject).responds(to: NSSelectorFromString("ejectGroupMemberGroupId:agentId:")) {
                for agentId in coreAgentIds {
                    _ = Self.invokeGroupTwoUuidSelector(
                        on: session,
                        selectors: ["ejectGroupMemberGroupId:agentId:"],
                        first: coreGroupId,
                        second: agentId
                    )
                }
                completion(.success(()))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Ejecting group members is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onUpdateGroupMemberRoles = { [weak self] groupId, memberId, addRoleIds, removeRoleIds, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString),
                  let coreMemberId = Uuid.companion.parse(text: memberId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group or member identifier.")))
                return
            }
            let coreAdd = addRoleIds.compactMap { Uuid.companion.parse(text: $0.uuidString) }
            let coreRemove = removeRoleIds.compactMap { Uuid.companion.parse(text: $0.uuidString) }
            if Self.invokeUpdateMemberRolesSelector(
                on: session,
                groupId: coreGroupId,
                agentId: coreMemberId,
                addRoleIds: coreAdd,
                removeRoleIds: coreRemove
            ) {
                completion(.success(()))
            } else if (session as NSObject).responds(
                to: NSSelectorFromString("setGroupRoleMembershipGroupId:roleId:memberId:add:")
            ) {
                for roleId in coreAdd {
                    session.setGroupRoleMembership(
                        groupId: coreGroupId,
                        roleId: roleId,
                        memberId: coreMemberId,
                        add: true
                    )
                }
                for roleId in coreRemove {
                    session.setGroupRoleMembership(
                        groupId: coreGroupId,
                        roleId: roleId,
                        memberId: coreMemberId,
                        add: false
                    )
                }
                completion(.success(()))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Updating member roles is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onSaveGroupRole = { [weak self] groupId, draft, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            if Self.invokeSaveGroupRoleSelector(on: session, groupId: coreGroupId, draft: draft) {
                let roleId = draft.roleId ?? UUID()
                let updated = GroupRoleRow(
                    id: roleId,
                    groupId: groupId,
                    name: draft.name,
                    title: draft.title,
                    description: draft.description,
                    powers: draft.powers,
                    memberCount: 0,
                    isOwnerRole: false
                )
                completion(.success(updated))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Role editing is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onDeleteGroupRole = { [weak self] groupId, roleId, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString),
                  let coreRoleId = Uuid.companion.parse(text: roleId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group or role identifier.")))
                return
            }
            if Self.invokeGroupTwoUuidSelector(
                on: session,
                selectors: ["deleteGroupRoleGroupId:roleId:"],
                first: coreGroupId,
                second: coreRoleId
            ) {
                completion(.success(()))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Deleting roles is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onAddGroupBans = { [weak self] groupId, residentIds, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let coreAgentIds = residentIds.compactMap { Uuid.companion.parse(text: $0.uuidString) }
            guard !coreAgentIds.isEmpty else {
                completion(.failure(DirectoryBridgeError(message: "No valid resident identifiers to ban.")))
                return
            }
            if Self.invokeGroupUuidArraySelector(
                on: session,
                selectors: ["addGroupBansGroupId:agentIds:"],
                groupId: coreGroupId,
                agentIds: coreAgentIds
            ) {
                completion(.success(()))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Managing group bans is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onRemoveGroupBans = { [weak self] groupId, residentIds, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let coreAgentIds = residentIds.compactMap { Uuid.companion.parse(text: $0.uuidString) }
            guard !coreAgentIds.isEmpty else {
                completion(.failure(DirectoryBridgeError(message: "No valid resident identifiers to unban.")))
                return
            }
            if Self.invokeGroupUuidArraySelector(
                on: session,
                selectors: ["removeGroupBansGroupId:agentIds:"],
                groupId: coreGroupId,
                agentIds: coreAgentIds
            ) {
                completion(.success(()))
            } else {
                completion(.failure(DirectoryBridgeError(
                    message: "Managing group bans is not supported on this grid or base build."
                )))
            }
        }
        socialChatStore.onRequestGroupOwnedParcels = { [weak self] groupId, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let selector = NSSelectorFromString("requestGroupOwnedParcelsGroupId:timeoutMs:completionHandler:")
            guard (session as NSObject).responds(to: selector) else {
                completion(.failure(DirectoryBridgeError(
                    message: "Group land parcel queries are not supported on this grid or base build."
                )))
                return
            }
            Task { @MainActor in
                do {
                    guard let parcels = try await session.requestGroupOwnedParcels(
                        groupId: coreGroupId,
                        timeoutMs: 8_000
                    ) else {
                        completion(.failure(DirectoryBridgeError(
                            message: "Group land parcel query timed out. The grid may not support this request."
                        )))
                        return
                    }
                    let mapped: [GroupOwnedParcelRow] = parcels.map { parcel in
                        let ownerId = UUID(uuidString: "\(parcel.ownerId)") ?? groupId
                        let snapshotId = parcel.snapshotId.flatMap { UUID(uuidString: "\($0)") }
                        return GroupOwnedParcelRow(
                            ownerId: ownerId,
                            name: parcel.name,
                            description: parcel.description_,
                            actualArea: Int(parcel.actualArea),
                            billableArea: Int(parcel.billableArea),
                            flags: Int(parcel.flags),
                            globalX: Double(parcel.globalX),
                            globalY: Double(parcel.globalY),
                            globalZ: Double(parcel.globalZ),
                            simName: parcel.simName,
                            snapshotId: snapshotId,
                            dwell: parcel.dwell,
                            price: Int(parcel.price)
                        )
                    }
                    completion(.success(mapped))
                } catch {
                    completion(.failure(error))
                }
            }
        }
        socialChatStore.onSetGroupContribution = { [weak self] groupId, contribution, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let selector = NSSelectorFromString("setGroupContributionGroupId:contribution:")
            guard (session as NSObject).responds(to: selector) else {
                completion(.failure(DirectoryBridgeError(
                    message: "Updating group land contributions is not supported on this grid or base build."
                )))
                return
            }
            session.setGroupContribution(groupId: coreGroupId, contribution: Int32(contribution))
            completion(.success(()))
        }
        socialChatStore.onRequestGroupAccountSummary = { [weak self] groupId, intervalDays, currentInterval, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let selector = NSSelectorFromString("requestGroupAccountSummaryGroupId:intervalDays:currentInterval:timeoutMs:completionHandler:")
            guard (session as NSObject).responds(to: selector) else {
                completion(.failure(DirectoryBridgeError(
                    message: "Group L$ accounting is not supported on this grid or base build."
                )))
                return
            }
            Task { @MainActor in
                do {
                    guard let summary = try await session.requestGroupAccountSummary(
                        groupId: coreGroupId,
                        intervalDays: Int32(intervalDays),
                        currentInterval: Int32(currentInterval),
                        timeoutMs: 8_000
                    ) else {
                        completion(.failure(DirectoryBridgeError(
                            message: "Group L$ summary request timed out."
                        )))
                        return
                    }
                    let resolvedGroupId = UUID(uuidString: "\(summary.groupId)") ?? groupId
                    completion(.success(GroupAccountSummarySnapshot(
                        groupId: resolvedGroupId,
                        intervalDays: Int(summary.intervalDays),
                        currentInterval: Int(summary.currentInterval),
                        startDate: summary.startDate,
                        balance: Int(summary.balance),
                        totalCredits: Int(summary.totalCredits),
                        totalDebits: Int(summary.totalDebits),
                        objectTaxCurrent: Int(summary.objectTaxCurrent),
                        lightTaxCurrent: Int(summary.lightTaxCurrent),
                        landTaxCurrent: Int(summary.landTaxCurrent),
                        groupTaxCurrent: Int(summary.groupTaxCurrent),
                        parcelDirFeeCurrent: Int(summary.parcelDirFeeCurrent),
                        objectTaxEstimate: Int(summary.objectTaxEstimate),
                        lightTaxEstimate: Int(summary.lightTaxEstimate),
                        landTaxEstimate: Int(summary.landTaxEstimate),
                        groupTaxEstimate: Int(summary.groupTaxEstimate),
                        parcelDirFeeEstimate: Int(summary.parcelDirFeeEstimate),
                        nonExemptMembers: Int(summary.nonExemptMembers),
                        lastTaxDate: summary.lastTaxDate,
                        taxDate: summary.taxDate
                    )))
                } catch {
                    completion(.failure(error))
                }
            }
        }
        socialChatStore.onRequestGroupAccountDetails = { [weak self] groupId, intervalDays, currentInterval, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let selector = NSSelectorFromString("requestGroupAccountDetailsGroupId:intervalDays:currentInterval:timeoutMs:completionHandler:")
            guard (session as NSObject).responds(to: selector) else {
                completion(.failure(DirectoryBridgeError(
                    message: "Group L$ accounting details are not supported on this grid or base build."
                )))
                return
            }
            Task { @MainActor in
                do {
                    guard let details = try await session.requestGroupAccountDetails(
                        groupId: coreGroupId,
                        intervalDays: Int32(intervalDays),
                        currentInterval: Int32(currentInterval),
                        timeoutMs: 8_000
                    ) else {
                        completion(.failure(DirectoryBridgeError(
                            message: "Group L$ details request timed out."
                        )))
                        return
                    }
                    let resolvedGroupId = UUID(uuidString: "\(details.groupId)") ?? groupId
                    let rows = details.items.enumerated().map { idx, item in
                        GroupAccountDetailRow(
                            id: "\(idx)|\(item.description_)|\(item.amount)",
                            description: item.description_,
                            amount: Int(item.amount)
                        )
                    }
                    completion(.success(GroupAccountDetailsSnapshot(
                        groupId: resolvedGroupId,
                        intervalDays: Int(details.intervalDays),
                        currentInterval: Int(details.currentInterval),
                        startDate: details.startDate,
                        items: rows
                    )))
                } catch {
                    completion(.failure(error))
                }
            }
        }
        socialChatStore.onRequestGroupAccountTransactions = { [weak self] groupId, intervalDays, currentInterval, completion in
            guard let self, let session = self.session else {
                completion(.failure(DirectoryBridgeError(message: "Not connected to grid.")))
                return
            }
            guard let coreGroupId = Uuid.companion.parse(text: groupId.uuidString) else {
                completion(.failure(DirectoryBridgeError(message: "Invalid group identifier.")))
                return
            }
            let selector = NSSelectorFromString("requestGroupAccountTransactionsGroupId:intervalDays:currentInterval:timeoutMs:completionHandler:")
            guard (session as NSObject).responds(to: selector) else {
                completion(.failure(DirectoryBridgeError(
                    message: "Group L$ sales history is not supported on this grid or base build."
                )))
                return
            }
            Task { @MainActor in
                do {
                    guard let transactions = try await session.requestGroupAccountTransactions(
                        groupId: coreGroupId,
                        intervalDays: Int32(intervalDays),
                        currentInterval: Int32(currentInterval),
                        timeoutMs: 8_000
                    ) else {
                        completion(.failure(DirectoryBridgeError(
                            message: "Group L$ sales request timed out."
                        )))
                        return
                    }
                    let resolvedGroupId = UUID(uuidString: "\(transactions.groupId)") ?? groupId
                    let rows = transactions.items.enumerated().map { idx, item in
                        GroupAccountTransactionRow(
                            id: "\(idx)|\(item.time)|\(item.user)|\(item.amount)",
                            time: item.time,
                            user: item.user,
                            typeCode: Int(item.type),
                            item: item.item,
                            amount: Int(item.amount)
                        )
                    }
                    completion(.success(GroupAccountTransactionsSnapshot(
                        groupId: resolvedGroupId,
                        intervalDays: Int(transactions.intervalDays),
                        currentInterval: Int(transactions.currentInterval),
                        startDate: transactions.startDate,
                        items: rows
                    )))
                } catch {
                    completion(.failure(error))
                }
            }
        }
        socialChatStore.onAcceptPendingOffer = { [weak self] offer in
            guard let self, let session = self.session, let base = self.latestCoreOffersById[offer.id.uuidString] else { return }
            session.acceptOffer(offer: base)
        }
        socialChatStore.onDeclinePendingOffer = { [weak self] offer in
            guard let self, let session = self.session, let base = self.latestCoreOffersById[offer.id.uuidString] else { return }
            session.declineOffer(offer: base)
        }
        socialChatStore.onAcceptGroupChatInvite = { [weak self] invite in
            guard let self, let session = self.session, let base = self.latestCoreInvitesById[invite.id] else { return }
            session.acceptGroupChatInvite(invite: base)
        }
        socialChatStore.onDismissGroupChatInvite = { [weak self] invite in
            guard let self, let session = self.session, let base = self.latestCoreInvitesById[invite.id] else { return }
            session.dismissGroupChatInvite(invite: base)
        }
        socialChatStore.onSendInstantMessage = { [weak self] partnerId, text in
            guard let session = self?.session, let id = Uuid.companion.parse(text: partnerId.uuidString) else { return false }
            // `@sendim=n` host (session 1476): this seam carries
            // manual sends (MessagesView, radar, dispatcher,
            // draft reattach) and presence auto-replies alike,
            // so one gate covers both; a per-target
            // `@sendim:<uuid>=add` exception sends normally.
            guard self?.commerceInventoryStore.rlvaRestrictions
                .canSendIm(targetId: partnerId) == true else {
                return false
            }
            session.sendInstantMessage(toId: id, text: text)
            return true
        }
        socialChatStore.onSendImTyping = { [weak self] partnerId, typing in
            guard let self,
                  self.lifecycleStore.hasLiveSession,
                  let session = self.session,
                  let id = Uuid.companion.parse(text: partnerId.uuidString)
            else {
                return
            }
            guard self.commerceInventoryStore.rlvaRestrictions.canSendIm(targetId: partnerId) else {
                return
            }
            session.sendTyping(toId: id, typing: typing)
        }
        // Session 1750: local typing producer caller.
        socialChatStore.localTypingGateProvider = {
            [weak self] in
            guard let self else {
                return (connected: false,
                        canSendChat: false)
            }
            return (
                connected: self.lifecycleStore
                    .hasLiveSession && self.session != nil,
                canSendChat: !self.commerceInventoryStore
                    .rlvaRestrictions
                    .isRestricted("sendchat")
            )
        }
        socialChatStore.onSendLocalTyping = {
            [weak self] typing in
            guard let self,
                  self.lifecycleStore.hasLiveSession,
                  let session = self.session
            else { return }
            session.sendChatLine(
                text: "",
                chatType: typing
                    ? LocalTypingWire.startChatType
                    : LocalTypingWire.stopChatType,
                channel: 0
            ) { _, _ in }
        }
        socialChatStore.onTypingAnimation = {
            [weak self] id, start in
            guard let session = self?.session,
                  let uuid = Uuid.companion.parse(
                      text: id.uuidString.lowercased()
                  )
            else { return }
            if start {
                session.startAnimation(animId: uuid)
            } else {
                session.stopAnimation(animId: uuid)
            }
        }
        socialChatStore.socialActionsGateway = LiveSocialActionsGateway(sessionProvider: { [weak self] in
            self?.session
        })
        socialChatStore.onSetVoicePeerMuted = { [weak self] agentId, muted in
            guard let session = self?.session, let id = Uuid.companion.parse(text: agentId.uuidString) else { return }
            session.voice.setPeerMuted(agentId: id, muted: muted)
        }
        socialChatStore.onSetPresenceStatus = { [weak self] status in
            self?.syncPresenceToSimulator(status: status)
        }
        socialChatStore.onUpdatePresenceConfig = { [weak self] config in
            self?.syncPresenceAutoResponseConfigToCore(config)
        }
        socialChatStore.onSnoozeGroup = { [weak self] groupId, durationMs in
            guard let session = self?.session,
                  let uuid = Uuid.companion.parse(text: groupId.uuidString.lowercased())
            else { return }
            let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
            _ = session.conversationStore.snooze(
                conversationId: uuid,
                durationMs: durationMs,
                nowMs: nowMs
            )
        }
        socialChatStore.onUnsnoozeGroup = { [weak self] groupId in
            guard let session = self?.session,
                  let uuid = Uuid.companion.parse(text: groupId.uuidString.lowercased())
            else { return }
            session.conversationStore.clearSnooze(conversationId: uuid)
        }
        socialChatStore.onIsGroupSnoozed = { [weak self] groupId in
            guard let session = self?.session,
                  let uuid = Uuid.companion.parse(text: groupId.uuidString.lowercased())
            else { return false }
            let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
            return session.conversationStore.isSnoozed(
                conversationId: uuid,
                nowMs: nowMs
            )
        }
        socialChatStore.onSetNotificationDoNotDisturb = { [weak self] enabled in
            self?.lifecycleStore.setDoNotDisturb(enabled)
        }
        teleportStore.onRequestResidentProfile = { [weak self] agentId, name in
            guard let self else {
                return .disabled(reason: "Not connected to a session.")
            }
            let fallback = (name?.isEmpty == false ? name : nil) ?? agentId.uuidString
            self.socialChatStore.openProfile(id: agentId, name: fallback)
            return .requestedProfile(agentId: agentId)
        }
        teleportStore.onMuteAvatar = { [weak self] agentId, name in
            guard let self else {
                return .disabled(reason: "Not connected to a session.")
            }
            let targetName = (name?.isEmpty == false ? name : nil) ?? agentId.uuidString
            let outcome = self.socialChatStore.muteResident(agentId: agentId, name: targetName)
            switch outcome {
            case .succeeded:
                return .mutedAvatar(agentId: agentId)
            case .disconnected(let reason), .unsupported(let reason):
                return .disabled(reason: reason)
            case .rejected(let reason), .failed(let reason):
                return .failed(reason: reason)
            }
        }
        socialChatStore.onApplyOmnifilterSettings = { [weak self] prefs in
            self?.session?.updateOmnifilterSettings(settings: prefs.toBase())
        }
        socialChatStore.onApplyCmdLineSettings = { [weak self] prefs in
            self?.session?.updateCmdLineSettings(settings: prefs.toBase())
        }
        socialChatStore.onClearFilterLog = { [weak self] in
            self?.session?.clearFilterLog()
        }
        socialChatStore.onExportOmnifilterRuleSet = { [weak self] name in
            self?.session?.exportOmnifilterRuleSet(name: name)
        }
        socialChatStore.onImportOmnifilterRuleSet = { [weak self] name, body, completion in
            guard let session = self?.session else {
                completion(.rejected(reason: "Not connected"))
                return
            }
            switch session.importOmnifilterRuleSet(name: name, body: body) {
            case is linkpoint_base.OmnifilterImportResult.Imported:
                completion(.imported)
            case let rejected as linkpoint_base.OmnifilterImportResult.Rejected:
                completion(.rejected(reason: rejected.reason))
            default:
                completion(.rejected(reason: "Import returned no result"))
            }
        }
        socialChatStore.onSendChatLine = { [weak self] line, speechRange, channel, completion in
            guard let self, let session = self.session else {
                completion(.notConnected)
                return
            }
            switch ChatComposer.classify(
                line: line,
                luaPrefix: self.socialChatStore.macroPreferences.commandPrefix,
                cmdLine: self.socialChatStore.cmdLinePreferences,
                speechRange: speechRange,
                channel: channel,
                gestureTriggers: self.socialChatStore.gestureTriggers,
                gesturesEnabled: self.commerceInventoryStore
                    .gesturesEnabled,
                locale: .current
            ) {
            case .empty:
                completion(.empty)
            case .usageError(let message):
                completion(.navigationNotice(message))
            case .macro:
                let trimmedMacro = line.trimmingCharacters(in: .whitespacesAndNewlines)
                let gateDecision = RlvaMacroGatePolicy.evaluateCommand(
                    trimmedMacro,
                    store: self.commerceInventoryStore.rlvaRestrictions,
                    commandPrefix: self.socialChatStore.macroPreferences.commandPrefix
                )
                if case .blocked(_, _, let notice) = gateDecision {
                    self.socialChatStore.recordAutomationScriptResult(
                        MacroRunSummary(
                            outcomeText: "blocked_rlva",
                            stepsUsed: 0,
                            logLines: [notice],
                            errorText: notice
                        )
                    )
                    completion(.macro)
                    return
                }
                session.runMacroCommand(
                    line: trimmedMacro,
                    source: .chatLine
                ) { _, _ in
                    Task { @MainActor in
                        completion(.macro)
                    }
                }
            case .cmdLineCandidate(_, let text, let chatType, let resolvedChannel, let matchedGestureItemId),
                 .chat(let text, let chatType, let resolvedChannel, let matchedGestureItemId):
                if let matchedGestureItemId, !self.socialChatStore.textModePreferences.noAssetFetch {
                    _ = self.commerceInventoryStore.playGesture(itemId: matchedGestureItemId.uuidString)
                }
                session.sendChatLine(
                    text: text,
                    chatType: Int32(chatType),
                    channel: Int32(resolvedChannel)
                ) { consumed, error in
                    Task { @MainActor in
                        if error != nil {
                            completion(.notConnected)
                        } else if consumed?.boolValue == true {
                            completion(.consumed)
                        } else {
                            completion(.sent)
                        }
                    }
                }
            }
        }
        socialChatStore.onApplyMacroSettings = { [weak self] prefs in
            self?.session?.updateMacroSettings(settings: prefs.toBase())
        }
        socialChatStore.onApplyTextModeSettings = { [weak self] prefs in
            self?.session?.updateTextModeSettings(settings: prefs.toBase())
        }
        socialChatStore.onRunAutomationScriptText = { [weak self] text, completion in
            guard let self, let session = self.session else {
                completion(MacroRunSummary(outcomeText: "failed", stepsUsed: 0, logLines: [], errorText: "Not connected"))
                return
            }
            let gateDecision = RlvaMacroGatePolicy.evaluateScript(
                text,
                store: self.commerceInventoryStore.rlvaRestrictions
            )
            if case .blocked(_, _, let notice) = gateDecision {
                completion(MacroRunSummary(outcomeText: "blocked_rlva", stepsUsed: 0, logLines: [notice], errorText: notice))
                return
            }
            session.runMacro(text: text, source: .localFile) { result, error in
                Task { @MainActor in
                    if let error {
                        completion(MacroRunSummary(outcomeText: "failed", stepsUsed: 0, logLines: [], errorText: error.localizedDescription))
                    } else if let result {
                        completion(Self.macroRunSummary(from: result))
                    } else {
                        completion(MacroRunSummary(outcomeText: "failed", stepsUsed: 0, logLines: [], errorText: "Unknown error"))
                    }
                }
            }
        }
        socialChatStore.onRunConsoleCommand = { [weak self] line, completion in
            guard let self, let session = self.session else {
                completion(MacroRunSummary(outcomeText: "failed", stepsUsed: 0, logLines: [], errorText: "Not connected"))
                return
            }
            let gateDecision = RlvaMacroGatePolicy.evaluateCommand(
                line,
                store: self.commerceInventoryStore.rlvaRestrictions,
                commandPrefix: self.socialChatStore.macroPreferences.commandPrefix
            )
            if case .blocked(_, _, let notice) = gateDecision {
                completion(MacroRunSummary(outcomeText: "blocked_rlva", stepsUsed: 0, logLines: [notice], errorText: notice))
                return
            }
            session.runMacroCommand(line: line, source: .console) { result, error in
                Task { @MainActor in
                    if let error {
                        completion(MacroRunSummary(outcomeText: "failed", stepsUsed: 0, logLines: [], errorText: error.localizedDescription))
                    } else if let result {
                        completion(Self.macroRunSummary(from: result))
                    } else {
                        completion(MacroRunSummary(outcomeText: "failed", stepsUsed: 0, logLines: [], errorText: "Unknown error"))
                    }
                }
            }
        }
        socialChatStore.onRegisteredMacroCallbacks = { [weak self] in
            guard let session = self?.session else { return [] }
            return session.macros.registeredCallbacks.map { cb in
                MacroCallbackSummary(
                    kind: cb.kind.name.lowercased(),
                    fromText: cb.fromId.map { "from \($0.description)" } ?? "from anyone",
                    commandWord: String(describing: type(of: cb.command)).components(separatedBy: "MacroCommand").last?.lowercased() ?? "",
                    sourceText: cb.source.name.lowercased()
                )
            }
        }
        socialChatStore.onAnswerScriptDialog = { [weak self] dialog, buttonIndex in
            let outcome = ScriptDialogQueue().replyForButton(dialog: dialog, buttonIndex: buttonIndex)
            guard case .sent(let reply) = outcome else { return outcome }
            guard let self, let session = self.session,
                  let offer = self.latestCoreScriptDialogsById[dialog.id] else {
                return .refused("That dialog is no longer waiting — the session moved on.")
            }
            session.respondToScriptDialog(offer: offer, buttonIndex: Int32(buttonIndex))
            self.latestCoreScriptDialogsById.removeValue(forKey: dialog.id)
            return .sent(reply)
        }
        socialChatStore.onAnswerScriptDialogText = { [weak self] dialog, text in
            let outcome = ScriptDialogQueue().replyForText(dialog: dialog, text: text)
            guard case .sent(let reply) = outcome else { return outcome }
            guard let self, let session = self.session,
                  let offer = self.latestCoreScriptDialogsById[dialog.id] else {
                return .refused("That dialog is no longer waiting — the session moved on.")
            }
            let sent = session.respondToScriptDialogText(
                offer: offer,
                text: reply.buttonLabel,
                buttonIndex: Int32(reply.buttonIndex)
            )
            guard sent else {
                return .refused("Could not send text-box reply to simulator.")
            }
            self.latestCoreScriptDialogsById.removeValue(forKey: dialog.id)
            return .sent(reply)
        }
        socialChatStore.onDismissScriptDialog = { [weak self] dialog in
            guard let self, let session = self.session,
                  let offer = self.latestCoreScriptDialogsById[dialog.id] else { return }
            session.declineOffer(offer: offer)
        }
        socialChatStore.onAnswerScriptPermission = { [weak self] prompt, answerBits, wireId in
            guard ScriptWireIdPolicy.isValidAnswerWireId(wireId) else {
                return .failed("Refused invalid ScriptAnswerYes wire ID (expected Low 132).")
            }
            guard let self, let session = self.session, self.isCoreSessionConnected else {
                return .failed("Not connected to simulator.")
            }
            guard let offer = self.latestCoreScriptPermissionsByPromptId[prompt.id] else {
                return .failed("Script permission request expired or is no longer active.")
            }
            if answerBits != 0 {
                session.acceptOffer(offer: offer)
            } else {
                session.declineOffer(offer: offer)
            }
            self.latestCoreScriptPermissionsByPromptId.removeValue(forKey: prompt.id)
            return .sent(wireId: wireId, answerBits: answerBits)
        }

        // Camera & Director remembered account wiring
        cameraDirectorStore.onRememberedAccount = { [weak self] in
            self?.lifecycleStore.rememberedAccount
        }

        // Rendering & Settings wiring
        renderingSettingsStore.onDerenderObject = { [weak self] localId, label, isAvatar, permanent in
            self?.derenderObject(
                localId: localId,
                fallbackLabel: label,
                isAvatar: isAvatar,
                permanent: permanent
            ) ?? false
        }
        renderingSettingsStore.onRememberedAccount = { [weak self] in
            self?.lifecycleStore.rememberedAccount
        }
        renderingSettingsStore.onAccessibilitySettingsChanged = { [weak self] settings in
            self?.voiceLiveCaptionController.setEnabled(settings.captionsMode.isInAppEnabled)
        }
        renderingSettingsStore.onAppLocaleChanged = { [weak self] locale in
            self?.voiceLiveCaptionController.updateLocale(locale)
        }
        renderingSettingsStore.onApplyQuickCameraPreset = { [weak self] preset in
            self?.cameraDirectorStore.applyCameraPreset(preset.rawValue) ?? false
        }
        renderingSettingsStore.onApplyCoreAnimeshSettings = { [weak self] prefs in
            self?.session?.setAnimeshSettings(settings: prefs.toBase())
        }
        renderingSettingsStore.onResolvedCoreLanguage = { [weak self] in
            self?.session?.resolvedLanguage()
        }
        renderingSettingsStore.onApplyCoreLanguagePreference = { [weak self] pref in
            self?.session?.updateLanguagePreference(preference: pref.toBase())
        }
        renderingSettingsStore.onPushCoreAgentLanguage = { [weak self] pref, completion in
            guard let session = self?.session else {
                completion(.noSession)
                return
            }
            // Base has no pushAgentLanguage(pref:): apply the
            // preference, then POST via updateAgentLanguage().
            session.updateLanguagePreference(preference: pref.toBase())
            session.updateAgentLanguage { ok, _ in
                completion(ok?.boolValue == true ? .pushed : .noCap)
            }
        }
        renderingSettingsStore.onDispatchCoreMovement = { [weak self] state in
            guard let self, let session = self.session,
                  self.currentSitPauseConnectionState() == .connected else {
                return false
            }
            let effectiveFast = RlvaRunSitLockPolicy.effectiveRun(
                alwaysRunPreference: self.renderingSettingsStore.quickPrefsAlwaysRun,
                transientFast: state.fast,
                restrictions: self.renderingSettingsStore.rlvaRunSitRestrictions
            )
            session.setMovement(
                forward: Int32(state.forward),
                strafe: Int32(state.strafe),
                up: Int32(state.up),
                yaw: state.yaw,
                fly: state.fly,
                fast: effectiveFast,
                turn: Int32(state.turn),
                mouselook: state.mouselook,
                fromAutoPilot: state.fromAutoPilot
            )
            return true
        }
        renderingSettingsStore.onSetCoreAlwaysRun = { [weak self] enabled in
            self?.session?.setAlwaysRun(enabled: enabled)
        }
    }

    // MARK: - Live Capability Gateway Handlers

    private func fetchCoreUdpResidentProfile(avatarId: UUID) async -> ResidentProfilePayload? {
        guard let session, let coreId = Uuid.companion.parse(text: avatarId.uuidString.lowercased()) else {
            return nil
        }
        let profile: linkpoint_base.AvatarProfile? = await withTaskGroup(of: linkpoint_base.AvatarProfile?.self) { group in
            group.addTask {
                try? await session.requestProfile(avatarId: coreId)
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(MapSearchTeleportPolicy.inspectorTimeoutSeconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let profile else {
            return nil
        }
        let bio = profile.about.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : profile.about
        let flBio = profile.flAbout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : profile.flAbout
        let bornOn = profile.bornOn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : profile.bornOn
        let isOnline = (profile.flags & 0x10) != 0
        var seenGroups = Set<String>()
        let groups: [String] = profile.groups
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seenGroups.insert($0).inserted }
        return ResidentProfilePayload(
            id: avatarId,
            bio: bio,
            firstLifeBio: flBio,
            bornOn: bornOn,
            isOnline: isOnline,
            groups: groups
        )
    }

    // MARK: - Login / Logout Coordination

    func login(
        grid: linkpoint_base.Grid,
        name: String,
        password: String,
        start: String,
        mfaToken: String,
        rememberName: Bool? = nil,
        savePassword: Bool = false,
        allowInsecureHTTP: Bool = false
    ) {
        let phase = lifecycleStore.state.attemptPhase
        guard canAttemptLogin(phase: phase, hasActiveSession: session != nil) else { return }
        // c810: this attempt supersedes all earlier cleanup.
        sessionCleanupToken = sessionCleanupGeneration.beginConnect()
        // Cycle 653: supersede at dispatch - any prior
        // failure/MFA outcome is replaced by this attempt
        // before async work starts.
        let attempt653 = connectRetention653.begin()
        lifecycleStore.dismissSessionDisconnectNotice()
        let origin = Self.gridOrigin(for: grid)
        // TPV compliance + local simulator auto-start policy + transport
        // security: built-in LocalRegion allows passwordless login without
        // ToS acceptance; external and custom grids enforce password, ToS,
        // and HTTPS validation.
        if case .reject(let message) = SessionLoginGate.validateLogin(
            gridKey: grid.key,
            gridLabel: grid.label,
            loginUrl: grid.loginUrl,
            origin: origin,
            password: password,
            tosAccepted: TosAcceptance.isAccepted(gridKey: grid.key),
            allowInsecureHTTP: allowInsecureHTTP
        ) {
            _ = connectRetention653.complete(
                token: attempt653,
                outcome: .failed(code: "login_rejected")
            )
            lifecycleStore.updateState(.failed(message: message))
            return
        }
        let resolvedRememberName = rememberName ?? lifecycleStore.rememberName
        let resolvedMfaToken = effectiveLoginMfaToken(phase: phase, mfaToken: mfaToken)
        let resolvedMfaHash: String
        if resolvedRememberName {
            resolvedMfaHash = MfaHardeningPolicy.wireMfaHash(
                sanitizedToken: resolvedMfaToken,
                storedHash: mfaHash(gridKey: grid.key, name: name)
            )
        } else {
            deleteMfaHash(gridKey: grid.key, name: name)
            resolvedMfaHash = ""
        }

        let plan = LocalSimulatorAutoStartPolicy.autoStartPlan(
            gridKey: grid.key,
            origin: origin,
            status: localRegionRuntime.status,
            scene: currentLocalSceneActivity
        )

        switch plan {
        case .notLocal:
            lifecycleStore.updateState(.working)
            dispatchLoginRequest(
                grid: grid,
                name: name,
                wirePassword: password,
                enteredPassword: password,
                start: start,
                resolvedRememberName: resolvedRememberName,
                savePassword: savePassword,
                allowInsecureHTTP: allowInsecureHTTP,
                resolvedMfaToken: resolvedMfaToken,
                resolvedMfaHash: resolvedMfaHash,
                attempt653: attempt653
            )

        case .deferUntilForeground:
            _ = connectRetention653.complete(
                token: attempt653,
                outcome: .failed(code: "local_region_backgrounded")
            )
            lifecycleStore.updateState(.failed(
                message: LocalRegionStartFailureLabels
                    .localized(in: renderingSettingsStore.appLocale)
                    .backgroundStartMessage()
            ))

        case .resolveImmediately:
            lifecycleStore.updateState(.working)
            resolveLocalTargetAndDispatchLogin(
                grid: grid,
                origin: origin,
                name: name,
                enteredPassword: password,
                start: start,
                resolvedRememberName: resolvedRememberName,
                savePassword: savePassword,
                allowInsecureHTTP: allowInsecureHTTP,
                resolvedMfaToken: resolvedMfaToken,
                resolvedMfaHash: resolvedMfaHash,
                readyStatus: localRegionRuntime.status,
                attempt653: attempt653
            )

        case .startThenResolve, .awaitExistingStart:
            lifecycleStore.updateState(.working)
            var startTask: Task<Void, Never>?
            let startAttemptToken = loginAttemptCoordinator.beginAttempt {
                startTask?.cancel()
            }
            startTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let readyStatus = await self.localRegionRuntime.ensureReadyForLocalLogin(
                    labels: LocalRegionStartFailureLabels.localized(
                        in: self.renderingSettingsStore.appLocale
                    )
                )
                guard !Task.isCancelled,
                      self.loginAttemptCoordinator.completeAttempt(startAttemptToken) else {
                    return
                }
                self.resolveLocalTargetAndDispatchLogin(
                    grid: grid,
                    origin: origin,
                    name: name,
                    enteredPassword: password,
                    start: start,
                    resolvedRememberName: resolvedRememberName,
                    savePassword: savePassword,
                    allowInsecureHTTP: allowInsecureHTTP,
                    resolvedMfaToken: resolvedMfaToken,
                    resolvedMfaHash: resolvedMfaHash,
                    readyStatus: readyStatus,
                    attempt653: attempt653
                )
            }
        }
    }

    private var currentLocalSceneActivity: LocalSimulatorAutoStartPolicy.SceneActivity {
        switch currentScenePhase {
        case .active:
            return .active
        case .inactive:
            return .inactive
        case .background:
            return .background
        }
    }

    private static var keepsLocalRegionAliveInBackground: Bool {
        #if os(macOS)
            return true
        #else
            return false
        #endif
    }

    private func resolveLocalTargetAndDispatchLogin(
        grid: linkpoint_base.Grid,
        origin: LocalSimulatorAutoStartPolicy.GridOrigin,
        name: String,
        enteredPassword: String,
        start: String,
        resolvedRememberName: Bool,
        savePassword: Bool,
        allowInsecureHTTP: Bool,
        resolvedMfaToken: String,
        resolvedMfaHash: String,
        readyStatus: LocalRegionStatus,
        attempt653: Int
    ) {
        let resolution = LocalSimulatorAutoStartPolicy.resolveTarget(
            gridKey: grid.key,
            origin: origin,
            presetLoginURL: grid.loginUrl,
            enteredPassword: enteredPassword,
            readyStatus: readyStatus,
            activeSecret: localRegionRuntime.currentActiveSecret()
        )
        switch resolution {
        case .resolved(let target):
            let resolvedGrid = linkpoint_base.Grid(
                key: grid.key,
                label: grid.label,
                loginUrl: target.loginURL
            )
            dispatchLoginRequest(
                grid: resolvedGrid,
                name: name,
                wirePassword: target.password,
                enteredPassword: enteredPassword,
                start: start,
                resolvedRememberName: resolvedRememberName,
                savePassword: savePassword,
                allowInsecureHTTP: allowInsecureHTTP || LocalSimulatorAutoStartPolicy.isTrustedLocalLoginURL(target.loginURL),
                resolvedMfaToken: resolvedMfaToken,
                resolvedMfaHash: resolvedMfaHash,
                attempt653: attempt653
            )

        case .notHosting(let failedStatus):
            let message: String
            if case .failed(let detail) = failedStatus, !detail.isEmpty {
                message = detail
            } else {
                message = "Could not start On-device Local Region."
            }
            let verdict = connectRetention653.complete(
                token: attempt653,
                outcome: .failed(code: "local_region_not_hosting")
            )
            guard verdict == .applied else { return }
            lifecycleStore.updateState(.failed(message: message))

        case .untrustedLoginURL(let url):
            let verdict = connectRetention653.complete(
                token: attempt653,
                outcome: .failed(code: "local_region_untrusted_url")
            )
            guard verdict == .applied else { return }
            lifecycleStore.updateState(.failed(message: "Refusing untrusted local login URL: \(url)"))
        }
    }

    private func dispatchLoginRequest(
        grid: linkpoint_base.Grid,
        name: String,
        wirePassword: String,
        enteredPassword: String,
        start: String,
        resolvedRememberName: Bool,
        savePassword: Bool,
        allowInsecureHTTP: Bool,
        resolvedMfaToken: String,
        resolvedMfaHash: String,
        attempt653: Int
    ) {
        let request = LoginRequest(
            grid: grid,
            username: name,
            password: wirePassword,
            start: start,
            mfaToken: resolvedMfaToken,
            mfaHash: resolvedMfaHash,
            deviceId: deviceId,
            platformVersion: PlatformBridge.platformVersionString,
            platform: PlatformBridge.platformName,
            allowCleartextHttp: allowInsecureHTTP
        )
        let loginHttp = Self.makeLoginHttpClient(for: grid)
        let attemptToken = loginAttemptCoordinator.beginAttempt {
            loginHttp.cancelActiveRequests()
        }
        LoginClient.shared.login(http: loginHttp, req: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                guard self.loginAttemptCoordinator.completeAttempt(attemptToken) else { return }
                // Cycle 653: only the current attempt may
                // land its terminal. A superseded, MFA-
                // resubmitted or logged-out attempt's late
                // callback is dropped with no state write.
                let verdict653: ConnectResultRetention653.Verdict
                if result != nil {
                    verdict653 = self.connectRetention653
                        .completeSuccess(token: attempt653)
                } else if let failure = error as? LoginFailure {
                    if failure.mfaRequired {
                        verdict653 = self.connectRetention653.complete(
                            token: attempt653,
                            outcome: .mfaPending
                        )
                    } else {
                        verdict653 = self.connectRetention653.complete(
                            token: attempt653,
                            outcome: .failed(code: failure.code)
                        )
                    }
                } else {
                    verdict653 = self.connectRetention653.complete(
                        token: attempt653,
                        outcome: .failed(code: "connect_failed")
                    )
                }
                guard verdict653 == .applied else { return }
                if let result {
                    self.finishLogin(
                        grid: grid,
                        name: name,
                        start: start,
                        rememberName: resolvedRememberName,
                        savePassword: savePassword,
                        password: enteredPassword,
                        allowInsecureHTTP: allowInsecureHTTP,
                        result: result
                    )
                } else if let tooLarge = Self.extractTooLargeError(from: error, adapter: loginHttp) {
                    let failure = HttpResponseCapPolicy.loginFailure(for: tooLarge)
                    self.lifecycleStore.updateState(.failed(message: failure.message))
                } else if let failure = error as? LoginFailure {
                    if failure.code == "critical_message" {
                        self.lifecycleStore.noteCriticalMessageSeen(forGridKey: grid.key)
                    }
                    if failure.mfaRequired {
                        self.deleteMfaHash(gridKey: grid.key, name: name)
                    }
                    self.lifecycleStore.updateState(
                        failure.mfaRequired
                            ? .needsMfa(message: failure.message)
                            : .failed(message: failure.message)
                    )
                } else if let error {
                    self.lifecycleStore.updateState(.failed(message: "Could not connect: \(error.localizedDescription)"))
                } else {
                    self.lifecycleStore.updateState(.failed(message: "Login failed"))
                }
            }
        }
    }

    /// Re-establishes a dropped session from the recoverable `.disconnected`
    /// state using the RAM-only in-memory credential when available.
    func reconnectSession(password: String? = nil, mfaToken: String = "") {
        guard case .disconnected(let disconnected) = lifecycleStore.state, !disconnected.isReconnecting else { return }
        backgroundController.cancelAutoRelogin()
        lastAutoReloginAttemptFailed = false
        lastAutoReloginFatalAuth = false
        guard var context = reconnectContext else {
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: true,
                needsMfa: false,
                errorMessage: "Session details are no longer available. Please log out and sign in again."
            )))
            return
        }
        guard let target = CustomGridStore.resolveReconnectTarget(
            gridKey: context.gridKey,
            retainedLabel: context.gridLabel,
            retainedLoginUrl: context.loginUrl,
            retainedAllowInsecureHTTP: context.allowInsecureHTTP,
            builtInLookup: { key in
                let migrated = Self.migratedGridKey(key)
                return Self.builtInGrids.first { $0.key == migrated }.map { ($0.label, $0.loginUrl) }
            }
        ) else {
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: context.needsPasswordToReconnect,
                needsMfa: false,
                errorMessage: "The grid for this session is no longer available. Please log out and sign in again."
            )))
            return
        }
        let grid = linkpoint_base.Grid(key: target.key, label: target.label, loginUrl: target.loginUrl)
        let origin = context.gridOrigin
        let providedPassword = (password?.isEmpty == false) ? password : nil
        if let providedPassword,
           !LocalSimulatorAutoStartPolicy.isPasswordOptional(gridKey: grid.key, origin: origin) {
            context.updatePassword(providedPassword)
            reconnectContext = context
        }
        let effectivePassword: String
        switch SessionLoginGate.validateReconnect(
            gridKey: grid.key,
            gridLabel: grid.label,
            origin: origin,
            providedPassword: providedPassword,
            retainedPassword: context.password,
            tosAccepted: TosAcceptance.isAccepted(gridKey: grid.key)
        ) {
        case .allow(let resolvedPassword):
            effectivePassword = resolvedPassword
        case .needsPassword:
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: true,
                needsMfa: disconnected.needsMfa,
                errorMessage: disconnected.errorMessage
            )))
            return
        case .reject(let message):
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: context.needsPasswordToReconnect,
                needsMfa: false,
                errorMessage: message
            )))
            return
        }
        let transportGridKey = origin == .builtIn ? grid.key : CustomGridStore.legacyCustomKey
        if let failureMessage = LoginTransportSecurity.validateLoginURL(
            grid.loginUrl,
            gridKey: transportGridKey,
            allowInsecureHTTP: target.allowInsecureHTTP
        ).failureMessage {
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: context.needsPasswordToReconnect,
                needsMfa: false,
                errorMessage: failureMessage
            )))
            return
        }
        foregroundWatchdogTask?.cancel()
        foregroundWatchdogTask = nil
        flowSubscriptions.cancelAll()
        clearCoreCaches()
        session = nil
        lifecycleStore.updateState(.disconnected(DisconnectedSession(
            session: disconnected.session,
            reasonKey: disconnected.reasonKey,
            isReconnecting: true,
            needsPassword: false,
            needsMfa: false,
            errorMessage: nil
        )))
        let resolvedMfaToken = MfaHardeningPolicy.sanitizeMfaToken(mfaToken)
        let resolvedMfaHash: String
        if lifecycleStore.rememberName {
            resolvedMfaHash = MfaHardeningPolicy.wireMfaHash(
                sanitizedToken: resolvedMfaToken,
                storedHash: mfaHash(gridKey: grid.key, name: context.avatarName)
            )
        } else {
            deleteMfaHash(gridKey: grid.key, name: context.avatarName)
            resolvedMfaHash = ""
        }
        let attempt655 = reconnectToken655.begin()
        let reconnectPlan = LocalSimulatorAutoStartPolicy.autoStartPlan(
            gridKey: grid.key,
            origin: origin,
            status: localRegionRuntime.status,
            scene: currentLocalSceneActivity
        )
        switch reconnectPlan {
        case .notLocal:
            dispatchReconnectLoginRequest(
                grid: grid,
                context: context,
                disconnected: disconnected,
                wirePassword: effectivePassword,
                enteredPassword: effectivePassword,
                allowInsecureHTTP: target.allowInsecureHTTP,
                resolvedMfaToken: resolvedMfaToken,
                resolvedMfaHash: resolvedMfaHash,
                attempt655: attempt655
            )

        case .deferUntilForeground:
            guard reconnectToken655.complete(token: attempt655) == .applied else { return }
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: context.needsPasswordToReconnect,
                needsMfa: false,
                errorMessage: LocalRegionStartFailureLabels
                    .localized(in: renderingSettingsStore.appLocale)
                    .backgroundStartMessage()
            )))

        case .resolveImmediately:
            resolveLocalTargetAndDispatchReconnect(
                grid: grid,
                origin: origin,
                context: context,
                disconnected: disconnected,
                enteredPassword: effectivePassword,
                allowInsecureHTTP: target.allowInsecureHTTP,
                resolvedMfaToken: resolvedMfaToken,
                resolvedMfaHash: resolvedMfaHash,
                readyStatus: localRegionRuntime.status,
                attempt655: attempt655
            )

        case .startThenResolve, .awaitExistingStart:
            Task { @MainActor [weak self] in
                guard let self else { return }
                let readyStatus = await self.localRegionRuntime.ensureReadyForLocalLogin(
                    labels: LocalRegionStartFailureLabels.localized(
                        in: self.renderingSettingsStore.appLocale
                    )
                )
                guard case .disconnected = self.lifecycleStore.state else { return }
                self.resolveLocalTargetAndDispatchReconnect(
                    grid: grid,
                    origin: origin,
                    context: context,
                    disconnected: disconnected,
                    enteredPassword: effectivePassword,
                    allowInsecureHTTP: target.allowInsecureHTTP,
                    resolvedMfaToken: resolvedMfaToken,
                    resolvedMfaHash: resolvedMfaHash,
                    readyStatus: readyStatus,
                    attempt655: attempt655
                )
            }
        }
    }

    private func resolveLocalTargetAndDispatchReconnect(
        grid: linkpoint_base.Grid,
        origin: LocalSimulatorAutoStartPolicy.GridOrigin,
        context: BackgroundGraceReconnectPolicy.InMemoryReconnectContext,
        disconnected: DisconnectedSession,
        enteredPassword: String,
        allowInsecureHTTP: Bool,
        resolvedMfaToken: String,
        resolvedMfaHash: String,
        readyStatus: LocalRegionStatus,
        attempt655: Int
    ) {
        let resolution = LocalSimulatorAutoStartPolicy.resolveTarget(
            gridKey: grid.key,
            origin: origin,
            presetLoginURL: grid.loginUrl,
            enteredPassword: enteredPassword,
            readyStatus: readyStatus,
            activeSecret: localRegionRuntime.currentActiveSecret()
        )
        switch resolution {
        case .resolved(let resolvedTarget):
            let resolvedGrid = linkpoint_base.Grid(
                key: grid.key,
                label: grid.label,
                loginUrl: resolvedTarget.loginURL
            )
            dispatchReconnectLoginRequest(
                grid: resolvedGrid,
                context: context,
                disconnected: disconnected,
                wirePassword: resolvedTarget.password,
                enteredPassword: enteredPassword,
                allowInsecureHTTP: allowInsecureHTTP || LocalSimulatorAutoStartPolicy.isTrustedLocalLoginURL(resolvedTarget.loginURL),
                resolvedMfaToken: resolvedMfaToken,
                resolvedMfaHash: resolvedMfaHash,
                attempt655: attempt655
            )

        case .notHosting(let failedStatus):
            guard reconnectToken655.complete(token: attempt655) == .applied else { return }
            let message: String
            if case .failed(let detail) = failedStatus, !detail.isEmpty {
                message = detail
            } else {
                message = "Could not start On-device Local Region."
            }
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: context.needsPasswordToReconnect,
                needsMfa: false,
                errorMessage: message
            )))

        case .untrustedLoginURL(let url):
            guard reconnectToken655.complete(token: attempt655) == .applied else { return }
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: context.needsPasswordToReconnect,
                needsMfa: false,
                errorMessage: "Refusing untrusted local login URL: \(url)"
            )))
        }
    }

    private func dispatchReconnectLoginRequest(
        grid: linkpoint_base.Grid,
        context: BackgroundGraceReconnectPolicy.InMemoryReconnectContext,
        disconnected: DisconnectedSession,
        wirePassword: String,
        enteredPassword: String,
        allowInsecureHTTP: Bool,
        resolvedMfaToken: String,
        resolvedMfaHash: String,
        attempt655: Int
    ) {
        let request = LoginRequest(
            grid: grid,
            username: context.avatarName,
            password: wirePassword,
            start: context.startLocation,
            mfaToken: resolvedMfaToken,
            mfaHash: resolvedMfaHash,
            deviceId: deviceId,
            platformVersion: PlatformBridge.platformVersionString,
            platform: PlatformBridge.platformName,
            allowCleartextHttp: allowInsecureHTTP
        )
        let loginHttp = Self.makeLoginHttpClient(for: grid)
        LoginClient.shared.login(http: loginHttp, req: request) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                // Cycle 655: exactly one terminal, for
                // exactly this attempt, may write state.
                guard self.reconnectToken655.complete(
                    token: attempt655
                ) == .applied else { return }
                guard case .disconnected = self.lifecycleStore.state else { return }
                if let result {
                    let keepSavedPassword = self.lifecycleStore.savePasswordPreference(
                        gridKey: grid.key,
                        avatarName: context.avatarName
                    )
                    self.finishLogin(
                        grid: grid,
                        name: context.avatarName,
                        start: context.startLocation,
                        rememberName: self.lifecycleStore.rememberName,
                        savePassword: keepSavedPassword,
                        password: enteredPassword,
                        allowInsecureHTTP: allowInsecureHTTP,
                        result: result,
                        reconnectingFrom: disconnected
                    )
                } else if let tooLarge = Self.extractTooLargeError(from: error, adapter: loginHttp) {
                    let failure = HttpResponseCapPolicy.loginFailure(for: tooLarge)
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: failure.code,
                        mfaRequired: failure.mfaRequired,
                        message: failure.message,
                        context: &self.reconnectContext
                    )
                    self.lifecycleStore.updateState(.disconnected(DisconnectedSession(
                        session: disconnected.session,
                        reasonKey: disconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage
                    )))
                } else if let failure = error as? LoginFailure {
                    if failure.code == "critical_message" {
                        self.lifecycleStore.noteCriticalMessageSeen(forGridKey: grid.key)
                    }
                    if failure.mfaRequired {
                        self.deleteMfaHash(gridKey: grid.key, name: context.avatarName)
                    }
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: failure.code,
                        mfaRequired: failure.mfaRequired,
                        message: failure.message,
                        context: &self.reconnectContext
                    )
                    if outcome.clearedPassword {
                        self.backgroundController.handleFatalAuthFailure()
                    }
                    self.lifecycleStore.updateState(.disconnected(DisconnectedSession(
                        session: disconnected.session,
                        reasonKey: disconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage
                    )))
                } else if let error {
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: nil,
                        mfaRequired: false,
                        message: "Could not connect: \(error.localizedDescription)",
                        context: &self.reconnectContext
                    )
                    self.lifecycleStore.updateState(.disconnected(DisconnectedSession(
                        session: disconnected.session,
                        reasonKey: disconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage
                    )))
                } else {
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: nil,
                        mfaRequired: false,
                        message: "Reconnection failed",
                        context: &self.reconnectContext
                    )
                    self.lifecycleStore.updateState(.disconnected(DisconnectedSession(
                        session: disconnected.session,
                        reasonKey: disconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage
                    )))
                }
            }
        }
    }

    private func finishLogin(
        grid: linkpoint_base.Grid,
        name: String,
        start: String,
        rememberName: Bool,
        savePassword: Bool = false,
        password: String,
        allowInsecureHTTP: Bool = false,
        result: LoginResult,
        reconnectingFrom: DisconnectedSession? = nil
    ) {
        lifecycleStore.setRememberName(rememberName)
        let origin = Self.gridOrigin(for: grid)
        if !LocalSimulatorAutoStartPolicy.isPasswordOptional(gridKey: grid.key, origin: origin) {
            if savePassword, !password.isEmpty {
                _ = lifecycleStore.savePassword(password, gridKey: grid.key, avatarName: name)
            } else {
                lifecycleStore.setSavePasswordPreference(false, gridKey: grid.key, avatarName: name)
                if lifecycleStore.hasSavedPassword(gridKey: grid.key, avatarName: name) {
                    _ = lifecycleStore.clearSavedPassword(gridKey: grid.key, avatarName: name)
                }
            }
        }
        let existingMfaHash: String?
        if rememberName {
            switch KeychainStore.shared.readResult(
                service: MfaHardeningPolicy.mfaHashService,
                account: MfaHardeningPolicy.mfaHashAccount(gridKey: grid.key, name: name)
            ) {
            case .found(let value):
                existingMfaHash = value
            case .notFound, .failure:
                existingMfaHash = nil
            }
        } else {
            existingMfaHash = nil
        }
        if let targetMfaHash = MfaHardeningPolicy.storedMfaHash(
            remember: rememberName,
            candidate: result.mfaHash,
            existing: existingMfaHash
        ) {
            saveMfaHash(targetMfaHash, gridKey: grid.key, name: name)
        } else if !rememberName || existingMfaHash != nil {
            deleteMfaHash(gridKey: grid.key, name: name)
        }
        let isCustomGrid = origin == .custom || CustomGridRecord.isCustomGridKey(grid.key)
        lifecycleStore.persistLoginSuccessPrefs(
            gridKey: grid.key,
            name: name,
            start: start,
            customUrl: isCustomGrid ? grid.loginUrl : "",
            customGridLabel: isCustomGrid ? grid.label : ""
        )

        let sessionHttp = makeSessionHttpClient(grid: grid, name: name)
        // Mirror cycle 657: base pin 4fa5741c ViewerSession gained
        // complexity/network/recovery params whose Kotlin defaults do
        // not cross into Swift. Pass the base defaults explicitly
        // (250 ms debounce, 1 s max wait, Dispatchers.Default,
        // BasicNetworkMonitor, ErrorRecoveryManager(monitor, scope))
        // via ShellScope helpers, since Dispatchers/BasicNetworkMonitor
        // are not re-exported through the generated header. One monitor
        // and one scope are shared exactly as the Kotlin defaults do.
        let sessionScope = Self.makeSessionScope()
        let networkMonitor = ShellScopeKt.linkpointBasicNetworkMonitor()
        let session = ViewerSession(
            http: sessionHttp,
            scope: sessionScope,
            circuitFactory: { scope, host, port in
                Circuit.companion.to(
                    scope: scope, host: host, port: port.int32Value,
                    resendIntervalMs: 1_000, maxResends: 5, ackIntervalMs: 200
                )
            },
            clock: { KotlinLong(value: Int64(Date().timeIntervalSince1970 * 1_000)) },
            handshakeTimeoutMs: 30_000,
            silenceTimeoutMs: 60_000,
            watchdogIntervalMs: 5_000,
            complexityDebounceMs: 250,
            complexityMaxWaitMs: 1_000,
            complexityDispatcher: ShellScopeKt.linkpointDefaultDispatcher(),
            networkMonitor: networkMonitor,
            errorRecoveryManager: ShellScopeKt.linkpointErrorRecoveryManager(
                networkMonitor: networkMonitor,
                scope: sessionScope
            )
        )
        self.session = session
        session.outfitRlvaGate = SessionOutfitRlvaGateAdapter(
            gateBox: commerceInventoryStore.rlvaOutfitGateBox
        )

        // U-32: install the concrete iOS WebRTC voice engine once per session
        // creation, immediately after `self.session` is assigned.
        self.stopVoiceSpatialTick()
        self.cancelIceRestartTasks()
        self.voiceEngine?.releaseFactory()
        let engine = IosWebRtcVoiceEngine(audioSession: self.audioSessionCoordinator)
        engine.applySoundAudioSettings(self.voiceStore.soundAudioSettings)
        engine.onListenOnlyFallback = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let muted = self.voiceCoordinator.applyListenOnlyMute()
                self.voiceStore.applyVoiceListenOnly(true)
                self.voiceStore.applyVoiceMicrophonePermissionDenied(!IosWebRtcVoiceEngine.hasMicrophonePermission)
                self.voiceStore.applyVoiceMicrophoneMuted(muted)
                self.voiceStore.applyPushToTalkActive(false)
                self.voiceStore.applyVoiceStatusMessage("Microphone access denied — joined in listen-only mode.")
            }
        }
        session.voice.engine = engine
        session.voice.gridKey = grid.key
        self.voiceEngine = engine
        self.voiceLiveCaptionController.rebindAudioTapIfActive()
        self.applyGridTransitionForVoice(nextGridKey: grid.key)
        self.lastObservedRegionHandle = nil
        self.lastObservedRegionId = nil
        self.lastObservedParcelLocalId = nil
        self.voiceCameraForward = nil
        self.voiceStore.applySupportsIncomingVoiceCallSignaling(session.voice.supportsIncomingVoiceCallSignaling)
        self.voiceStore.applyVoiceMicrophoneMuted(self.voiceCoordinator.microphoneMuted)
        self.voiceStore.updateVoiceSessionState(.idle)
        self.voiceStore.applyPushToTalkActive(false)
        self.voiceStore.applyVoiceActiveSpec(nil)
        if self.preservedVoiceIntent == nil {
            self.voiceStore.applyVoiceChannelLabel("Not connected")
        }
        self.voiceStore.applyVoiceStatusMessage(nil)
        self.voiceStore.applyVoiceListenOnly(false)
        self.voiceStore.applyVoiceAudioInterrupted(false)
        self.voiceStore.applyVoiceMicrophonePermissionDenied(false)

        // Clear any residual state before subscribing.
        flowSubscriptions.cancelAll()
        clearCoreCaches()

        // Compute and propagate the active grid's EndpointSecurityPolicy BEFORE
        // subscribing to StateFlows so early capability emissions are filtered.
        let gridPolicy = Self.endpointSecurityPolicy(for: grid)
        lifecycleStore.updateEndpointSecurityPolicy(gridPolicy)
        teleportStore.updateEndpointSecurityPolicy(gridPolicy)
        commerceInventoryStore.updateEndpointSecurityPolicy(gridPolicy)
        agentProfileSessionHolder.updatePolicy(gridPolicy)
        renderingSettingsStore.updateEndpointSecurityPolicy(gridPolicy)
        inWorldAudioEngine.updateEndpointSecurityPolicy(gridPolicy)

        // CRITICAL (Requirement 4): subscribe ALL Kotlin StateFlow & SharedFlow
        // collectors — especially `session.voice.events` (replay = 0) — BEFORE
        // `session.connect(result:)` so zero early emissions can be lost.
        startFlowCollectors(for: session)

        session.connect(result: result) { [weak self] (error: Error?) in
            guard let self else { return }
            Task { @MainActor in
                guard self.session === session else { return }
                if let error {
                    self.flowSubscriptions.cancelAll()
                    self.stopVoiceSpatialTick()
                    self.voiceCallKitCoordinator.clearForLogoutOrDisconnect()
                    self.session?.voice.engine = nil
                    self.voiceEngine?.releaseFactory()
                    self.voiceEngine = nil
                    self.voiceGridKey = nil
                    self.voiceLastGroupTarget = nil
                    self.lastObservedRegionHandle = nil
                    self.lastObservedRegionId = nil
                    self.lastObservedParcelLocalId = nil
                    self.voiceCameraForward = nil
                    self.voiceCoordinator.onDisconnect()
                    self.session = nil
                    self.clearCoreCaches()
                    self.agentProfileSessionHolder.resetAndInvalidate()
                    self.voiceStore.resetForLogout()
                    if let disconnected = reconnectingFrom {
                        self.lastAutoReloginAttemptFailed = true
                        let autoActive = self.backgroundController.isAutoReconnecting
                        self.lifecycleStore.updateState(.disconnected(DisconnectedSession(
                            session: disconnected.session,
                            reasonKey: disconnected.reasonKey,
                            isReconnecting: false,
                            needsPassword: self.reconnectContext?.needsPasswordToReconnect ?? true,
                            needsMfa: false,
                            errorMessage: "Could not connect: \(error.localizedDescription)",
                            isAutoReconnecting: autoActive,
                            reconnectingStatusText: autoActive ? self.backgroundController.reconnectingStatusText : nil,
                            reconnectingAttempt: autoActive ? self.backgroundController.reconnectingAttempt : 0
                        )))
                    } else {
                        self.reconnectContext = nil
                        self.lifecycleStore.updateState(.failed(message: "Could not connect: \(error.localizedDescription)"))
                    }
                } else {
                    self.lastAutoReloginAttemptFailed = false
                    self.lastAutoReloginFatalAuth = false
                    let credentialPlan = LocalSimulatorAutoStartPolicy.credentialPlan(
                        gridKey: grid.key,
                        origin: origin,
                        enteredPassword: password,
                        savePassword: false,
                        remember: rememberName
                    )
                    self.reconnectContext = BackgroundGraceReconnectPolicy.InMemoryReconnectContext(
                        gridKey: grid.key,
                        gridLabel: grid.label,
                        loginUrl: grid.loginUrl,
                        gridOrigin: origin,
                        allowInsecureHTTP: allowInsecureHTTP,
                        avatarName: name,
                        startLocation: start,
                        password: credentialPlan.retainedSecret
                    )
                    let agentUuid = UUID(uuidString: result.agentId)
                    self.renderingSettingsStore.bindSession(
                        gridKey: grid.key,
                        name: name,
                        selfAvatarId: agentUuid,
                        endpointSecurityPolicy: gridPolicy
                    )
                    session.setAlwaysRun(enabled: self.renderingSettingsStore.quickPrefsAlwaysRun)
                    self.cameraDirectorStore.bindSession(gridKey: grid.key, name: name)
                    self.voiceStore.bindSession(gridKey: grid.key, name: name)
                    self.teleportStore.bindSession(
                        gridKey: grid.key,
                        name: name,
                        endpointSecurityPolicy: gridPolicy
                    )
                    self.socialChatStore.bindSession(
                        gridKey: grid.key,
                        name: name,
                        agentId: result.agentId,
                        displayName: result.fullName
                    )
                    self.syncPresenceAutoResponseConfigToCore(self.socialChatStore.presenceConfig)
                    self.syncPersistedGroupSnoozesToCore(session: session)
                    self.commerceInventoryStore.bindSession(
                        gridKey: grid.key,
                        name: name,
                        agentId: agentUuid,
                        sessionId: UUID(uuidString: result.sessionId),
                        endpointSecurityPolicy: gridPolicy,
                        buyCurrencyUrl: Self.buyCurrencyUrl(forGridKey: grid.key),
                        marketplaceUrl: Self.marketplaceUrl(forGridKey: grid.key)
                    )
                    self.sessionCleanupGeneration.markConnected(
                        generation: self.sessionCleanupToken
                    )
                    self.rlvaRuntimeCoordinator.handleConnectionChanged(true)
                    self.rlvaRuntimeCoordinator.handleSceneActiveChanged(self.isAppActive)
                    self.commerceInventoryStore.wireInventoryShareHandler()
                    self.syncDataSaverPolicyToRuntime()

                    self.lifecycleStore.restoreNotificationsForAgent(agentId: result.agentId)
                    self.lifecycleStore.updateState(.connected(ConnectedSession(
                        agentId: result.agentId,
                        sessionId: result.sessionId,
                        displayName: result.fullName,
                        regionName: nil
                    )))
                    self.backgroundController.recordConnectedLogin(
                        gridKey: grid.key,
                        name: name,
                        secret: credentialPlan.retainedSecret,
                        gridLabel: grid.label,
                        loginUrl: grid.loginUrl,
                        allowInsecureHTTP: allowInsecureHTTP
                    )
                    self.commerceInventoryStore.refreshLindenBalance()
                    self.socialChatStore.requestMuteList()

                    // Run saved automation script once per login.
                    if let script = self.socialChatStore.loadAutomationScriptText(),
                       !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.socialChatStore.runAutomationScriptText(script) { [weak self] summary in
                            self?.socialChatStore.recordAutomationScriptResult(summary)
                        }
                    }

                    DiagnosticsReporter.shared.setContext(key: "grid", value: grid.key)
                    DiagnosticsReporter.shared.setContext(key: "avatar", value: result.fullName)
                    self.lifecycleStore.flushBugReportsIfAutoSend()
                    self.restorePreservedVoiceIntentIfUsable(reconnectGrid: grid.key)
                }
            }
        }
    }

    /// Dismisses the session-disconnect notice on the login screen.
    func dismissSessionDisconnectNotice() {
        lifecycleStore.dismissSessionDisconnectNotice()
    }

    /// Cancels any active login HTTP request and 45-second deadline timer,
    /// returns `SessionLifecycleStore` to `.idle`, and tears down any partial
    /// connecting/logging-out session per `NetworkHandoverRecoveryPolicy`.
    func cancelLogin() {
        loginAttemptCoordinator.cancelActiveAttempt()
        connectRetention653.clearForLogout()
        let connectionState = currentHandoverConnectionState()
        if session != nil,
           NetworkHandoverRecoveryPolicy.cancelLoginTearsDownSession(state: connectionState) {
            let partialSession = session
            partialSession?.logout { _ in }
            clearLiveSessionState(nextState: .idle)
        } else if case .working = lifecycleStore.state {
            lifecycleStore.updateState(.idle)
        } else if case .needsMfa = lifecycleStore.state {
            lifecycleStore.updateState(.idle)
        }
    }

    private func currentHandoverConnectionState() -> NetworkHandoverRecoveryPolicy.ConnectionState {
        switch currentCoreBackgroundConnectionState() {
        case .disconnected:
            return .disconnected
        case .connecting:
            return .connecting
        case .connected:
            return .connected
        case .reconnecting:
            return .reconnecting
        case .loggingOut:
            return .loggingOut
        }
    }

    /// Mirrors ViewerHost.logout: session.logout() then back to idle.
    func logout(completion: (() -> Void)? = nil) {
        loginAttemptCoordinator.cancelActiveAttempt()
        connectRetention653.clearForLogout()
        reconnectToken655.invalidate()
        lifecycleStore.dismissSessionDisconnectNotice()
        lifecycleStore.resetNotificationPresentation()
        backgroundController.clearForLogoutOrAltSwitch()
        clearReconnectContextAndBackgroundTask()
        // Deterministically cancel every Kotlin flow collector task immediately.
        flowSubscriptions.cancelAll()
        parcelAudioPlayer.stopAndResetForLogout()
        inWorldAudioEngine.stopAllAndReset()
        clearCoreCaches()

        guard let session else {
            clearLiveSessionState(nextState: .idle)
            completion?()
            return
        }
        lifecycleStore.updateState(.working)
        session.logout { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.clearLiveSessionState(nextState: .idle)
                completion?()
            }
        }
    }

    /// Resets all live per-session state without touching persisted per-account
    /// preferences or queued device-scoped diagnostic reports. Shared by explicit
    /// `logout()` and foreground dead-session recovery in `AppLifecycleCoordinator`.
    func clearLiveSessionState(nextState: LoginState = .idle) {
        // Explicit logout/cancel clears are ungated; record the
        // phase so later stale-cleanup gates read the truth.
        sessionCleanupGeneration.markDisconnected(
            generation: sessionCleanupToken
        )
        loginAttemptCoordinator.cancelActiveAttempt()
        connectRetention653.clearForLogout()
        reconnectToken655.invalidate()
        flowSubscriptions.cancelAll()
        inWorldAudioEngine.stopAllAndReset()
        stopVoiceSpatialTick()
        pauseDebounceTask?.cancel()
        pauseDebounceTask = nil
        rebindProbeTask?.cancel()
        rebindProbeTask = nil
        sitPauseHandoverExecutor.teardown()
        previousSitPauseConnectionState = .disconnected
        cancelIceRestartTasks()
        applyVoiceIntentTeardown(.explicitLogout)
        voiceCallKitCoordinator.clearForLogoutOrDisconnect()
        audioSessionCoordinator.releaseAllAudioFocus()
        clearCoreCaches()
        session?.voice.engine = nil
        voiceEngine?.releaseFactory()
        voiceEngine = nil
        voiceGridKey = nil
        lastObservedRegionHandle = nil
        lastObservedRegionId = nil
        lastObservedParcelLocalId = nil
        voiceCameraForward = nil
        clearTemporaryBlacklist()
        directReplyConversations.removeAll()
        voiceCoordinator.onDisconnect()
        session = nil
        commerceInventoryStore.clearInventoryShareHandler()
        bridgeLifecycleCoordinator.reset()
        DiagnosticsReporter.shared.clearContext()
        resetAllStoresForLogout()
        networkDataSaverMonitor.resetSessionOverridesForDisconnect()
        parcelMediaFilterStore.clearSessionDecisions()
        parcelAudioPlayer.stopAndResetForLogout()
        syncDataSaverPolicyToRuntime()
        audioSessionCoordinator.releaseAllAudioFocus()
        lifecycleStore.updateState(nextState)
    }

    private func syncDataSaverPolicyToRuntime() {
        let caps = networkDataSaverMonitor.runtimeCaps(
            savedMaxTextureDimension: CellularDataSaverPolicy.defaultSavedMaxTextureDimension,
            savedPredictivePreloadingEnabled: renderingSettingsStore.graphicsRenderPreferences.predictiveTexturePreloading,
            savedParcelAudioEnabled: voiceStore.soundAudioSettings.parcelStreamEnabled
        )
        renderingSettingsStore.applyDataSaverCaps(caps)
        parcelAudioPlayer.applyDataSaverAudioPolicy(
            pausedByDataSaver: caps.pauseMeteredParcelAudio,
            reason: caps.pauseMeteredParcelAudio ? caps.triggerReason.shortTriggerLabel : nil
        )
    }

    private func resetAllStoresForLogout() {
        agentProfileSessionHolder.resetAndInvalidate()
        spokenReadoutCoordinator.shutdown()
        rlvaRuntimeCoordinator.resetForDisconnectOrLogout()
        teleportStore.resetForLogout()
        voiceStore.resetForLogout()
        socialChatStore.resetForLogout()
        cameraDirectorStore.resetForLogout()
        commerceInventoryStore.resetForLogout()
        renderingSettingsStore.resetForLogout()
        experienceStore.resetForSessionChange()
        lifecycleStore.resetForLogout()
        scriptDebugStore.resetForDisconnect()
        chatIntelligenceController.resetSessionState()
    }

    private func clearCoreCaches() {
        latestCoreConnectionState = nil
        latestCoreTeleportSession = nil
        latestCoreVoiceState = nil
        latestVoiceFailureMessage = nil
        latestCoreParcelVoice = nil
        latestCoreRegionInfo = nil
        latestCoreCameraState = nil
        latestCoreOmnifilterSettings = nil
        latestCoreOffersById = [:]
        latestCoreScriptDialogsById = [:]
        latestCoreScriptPermissionsByPromptId = [:]
        latestCoreLoadUrlOffersByNotificationId = [:]
        latestCoreNoticesById = [:]
        latestCoreInvitesById = [:]
        lastIngestedSceneVersion = -1
        lastIngestedSceneLocalIds.removeAll()
        lastLiveSceneSyncToken = nil
        processedRlvaChatEntryIds.removeAll()
        suppressedRlvaChatEntryIds.removeAll()
        suppressedRecvimChatEntryIds.removeAll()
        seenOfferCueIds.removeAll()
        hasSeededOfferCueIds = false
        seenSpokenChatIds.removeAll()
        hasSeededSpokenChatIds = false
        seenSpokenScriptDialogIds.removeAll()
        hasSeededSpokenScriptDialogIds = false
        activePresenceAnimationId = nil
        cachedKeywordMatcher = nil
        cachedKeywordAvatarName = nil
        lastKnownFriendOnline.removeAll()
        cachedAgentNameDetails.removeAll()
        cachedFriendIds.removeAll()
        previousTeleportWasCompleted = nil
        seenPaymentCueKeys.removeAll()
        hasSeededPaymentCueKeys = false
        seenGroupNoticeCueIds.removeAll()
        hasSeededGroupNoticeCueIds = false
        inventorySnapshotBridge.reset()
    }

    // MARK: - Thin Teleport & MapItem Transport (driven by SessionBridgeNavigationDriver)

    /// Callback registered by `SessionBridgeNavigationDriver` to forward incoming
    /// `MapItemReply` batches into `NavigationCoordinator`.
    var onMapItemsReceived: ((Int, [MapOverlayItem]) -> Void)?

    /// Active account maturity ceiling reported by login (`agent_access_max` / `agent_access`).
    var accountMaturityLevel: MapAccountMaturity {
        MapAccountMaturity.parse(session?.accountMaturityAccess)
    }

    func transportRequestMapItems(itemType: Int, regionHandle: UInt64) -> Bool {
        guard case .connected = lifecycleStore.state, let session else { return false }
        return session.requestMapItems(
            itemType: Int32(itemType),
            regionHandle: Int64(bitPattern: regionHandle),
            flags: 0
        )
    }

    func transportTeleportHome() -> Bool {
        guard case .connected = lifecycleStore.state, let session else { return false }
        session.teleportHome()
        return true
    }

    func transportTeleportLandmark(id: String) -> Bool {
        guard case .connected = lifecycleStore.state,
              let session,
              let landmarkId = Uuid.companion.parse(text: id) else {
            return false
        }
        session.teleportToLandmark(landmarkId: landmarkId)
        return true
    }

    func transportTeleportNamedRegion(
        regionName: String,
        x: Float,
        y: Float,
        z: Float,
        gridHost: String?,
        onAsyncFailure: @escaping (String) -> Void
    ) -> Result<Void, NavigationTeleportError> {
        guard case .connected = lifecycleStore.state, let session else {
            return .failure(NavigationTeleportError(message: "Not connected to Second Life"))
        }
        if let trimmedHost = gridHost?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedHost.isEmpty {
            let hostDecision = GridRegistry.evaluateSessionTeleportHost(
                trimmedHost,
                activeGridKey: lifecycleStore.lastGridKey,
                activeGridLoginUrl: lifecycleStore.lastCustomGridUrl
            )
            if case .crossGrid = hostDecision {
                let activeGridLabel = Self.grids.first { $0.key == lifecycleStore.lastGridKey }?.label
                    ?? lifecycleStore.lastGridKey
                let message = L10n.Shell.AppShell.crossGridTeleportBlocked.formatted(
                    in: Locale.current,
                    values: [
                        "host": trimmedHost,
                        "grid": activeGridLabel,
                    ]
                )
                return .failure(NavigationTeleportError(message: message))
            }
        }
        let trimmedRegion = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRegion.isEmpty else {
            return .failure(NavigationTeleportError(
                message: "Could not start teleport. Enter a region name and try again."
            ))
        }
        let clampedX = min(255, max(0, x))
        let clampedY = min(255, max(0, y))
        let clampedZ = min(4096, max(0, z))
        Task { @MainActor in
            do {
                try await session.teleport(
                    regionName: trimmedRegion,
                    x: clampedX,
                    y: clampedY,
                    z: clampedZ
                )
            } catch {
                let reason = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                onAsyncFailure(MapSearchTeleportPolicy.inspectorFailureMessage(
                    name: trimmedRegion,
                    reason: reason.isEmpty ? nil : reason
                ))
            }
        }
        return .success(())
    }

    func transportTeleportRegionHandle(
        handle: UInt64,
        x: Float,
        y: Float,
        z: Float,
        label: String,
        onAsyncFailure: @escaping (String) -> Void
    ) -> Result<Void, NavigationTeleportError> {
        guard case .connected = lifecycleStore.state, session != nil else {
            return .failure(NavigationTeleportError(message: "Not connected to Second Life"))
        }
        let destinationLabel = label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? SearchActionsPolicy.defaultDestinationLabel
            : label
        guard handle != 0 else {
            return .failure(NavigationTeleportError(
                message: "Could not start teleport to \(destinationLabel). Try searching for the destination again."
            ))
        }
        if let currentHandle = teleportStore.minimapSnapshot?.regionHandle,
           currentHandle != 0,
           UInt64(bitPattern: currentHandle) == handle,
           let regionName = teleportStore.minimapSnapshot?.regionName, !regionName.isEmpty {
            return transportTeleportNamedRegion(
                regionName: regionName,
                x: x,
                y: y,
                z: z,
                gridHost: nil,
                onAsyncFailure: onAsyncFailure
            )
        }
        return .failure(NavigationTeleportError(
            message: "Could not start teleport to \(destinationLabel). Try teleporting by region name or SLurl."
        ))
    }

    func transportCancelTeleport() {
        session?.cancelTeleportSession()
        latestCoreTeleportSession = nil
    }

    // MARK: - WebRTC Spatial Voice Call Actions (SwiftPM WebRTC)

    /// Join the current parcel's spatial WebRTC voice channel.
    /// Requests microphone permission if undetermined; if denied, proceeds in
    /// listen-only mode with `microphoneMuted == true`.
    private func joinSpatialVoice(parcelLocalId: Int? = nil, isIceRetry: Bool = false) {
        guard let session else {
            voiceStore.applyVoiceStatusMessage("Connect to a region before joining voice.")
            return
        }
        guard voiceStore.voiceAvailability.permitsJoin else {
            if case .unavailable(let reason) = voiceStore.voiceAvailability {
                voiceStore.applyVoiceFailure(reason)
            }
            voiceStore.applyVoiceStatusMessage(voiceStore.voiceAvailability.statusText)
            return
        }
        voiceStore.applyVoiceStatusMessage(
            isIceRetry ? "Retrying voice connection with TURN relay…" : "Joining spatial voice…"
        )
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            let micGranted = await AvAudioSessionCoordinator.requestMicrophonePermission()
            self.voiceStore.applyVoiceMicrophonePermissionDenied(!micGranted)
            self.voiceStore.applyVoiceListenOnly(!micGranted)
            if !micGranted {
                let muted = self.voiceCoordinator.applyListenOnlyMute()
                self.voiceStore.applyVoiceMicrophoneMuted(muted)
                self.voiceStore.applyPushToTalkActive(false)
                session.voice.setMicrophoneMuted(muted: true)
                self.voiceEngine?.setAllMicrophonesEnabled(false)
            } else {
                _ = self.voiceCoordinator.setListenOnly(false)
                session.voice.setMicrophoneMuted(muted: self.voiceStore.microphoneMuted)
                self.voiceEngine?.setAllMicrophonesEnabled(
                    VoiceParityPolicy.microphoneEnabled(muted: self.voiceStore.microphoneMuted)
                )
            }
            self.voiceStore.applyVoiceFailure(nil)
            self.performSpatialJoin(parcelLocalId: parcelLocalId, isIceRetry: isIceRetry)
        }
    }

    /// Join a group (multi-agent) WebRTC voice channel via `ChatSessionRequest`.
    private func joinGroupVoice(groupId: String, groupName: String, isIceRetry: Bool = false) {
        guard let session, let coreGroupId = Uuid.companion.parse(text: groupId) else {
            voiceStore.applyVoiceStatusMessage("Invalid group for voice call.")
            return
        }
        guard voiceStore.voiceAvailability.permitsJoin else {
            if case .unavailable(let reason) = voiceStore.voiceAvailability {
                voiceStore.applyVoiceFailure(reason)
            }
            voiceStore.applyVoiceStatusMessage(voiceStore.voiceAvailability.statusText)
            return
        }
        let resolvedName = groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Group Voice"
            : groupName
        stopVoiceSpatialTick()
        voiceLastGroupTarget = (id: groupId, name: resolvedName)
        voiceStore.applyVoiceStatusMessage(
            isIceRetry ? "Retrying group voice connection…" : "Joining \(resolvedName)…"
        )
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            await self.prepareMicrophonePermissionForJoin(session: session)
            let groupTarget = VoiceParityCoordinator.GroupCallTarget(groupId: groupId, groupName: resolvedName)
            let initialIce = self.voiceCoordinator.beginJoin(
                spec: .multiagent,
                gridKey: self.voiceGridKey,
                isIceRetry: isIceRetry,
                groupTarget: groupTarget
            )
            self.voiceEngine?.setInitialIceServersOverride(initialIce)
            self.voiceStore.applyVoiceActiveSpec(.multiagent)
            self.voiceStore.applyVoiceChannelLabel(
                self.voiceStore.voiceListenOnly ? "\(resolvedName) (Listen-Only)" : resolvedName
            )
            self.voiceStore.applyVoiceFailure(nil)
            self.voiceStore.updateVoiceSessionState(.connecting)
            self.voiceCallKitCoordinator.reportOutgoingCallStarted(
                label: resolvedName,
                persistencePlan: self.makeVoicePersistencePlan(label: resolvedName, connecting: true)
            )
            do {
                _ = try await session.voice.joinGroup(groupId: coreGroupId)
            } catch {
                guard self.session === session else { return }
                self.voiceCallKitCoordinator.endActiveCall(reason: .failed)
                self.voiceStore.updateVoiceSessionState(.failed, failure: error.localizedDescription)
                self.stopVoiceSpatialTick()
            }
        }
    }

    /// Place an outgoing 1-on-1 resident WebRTC voice call via `ChatSessionRequest`.
    private func callResident(agentId: String, residentName: String) {
        guard let session, let targetUuid = Uuid.companion.parse(text: agentId) else {
            voiceStore.applyVoiceStatusMessage("Invalid resident for voice call.")
            return
        }
        guard voiceStore.voiceAvailability.permitsJoin else {
            if case .unavailable(let reason) = voiceStore.voiceAvailability {
                voiceStore.applyVoiceFailure(reason)
            }
            voiceStore.applyVoiceStatusMessage(voiceStore.voiceAvailability.statusText)
            return
        }
        let label = residentName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Voice Call"
            : residentName
        voiceStore.applyVoiceFailure(nil)
        voiceStore.applyVoiceChannelLabel(label)
        voiceStore.applyVoiceStatusMessage("Calling \(label)…")
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            do {
                guard let resolved = try await session.startResidentVoiceCall(targetAgentId: targetUuid),
                      !resolved.channelUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    guard self.session === session else { return }
                    let failure = "Could not start voice call with \(label)."
                    self.voiceStore.updateVoiceSessionState(.failed, failure: failure)
                    self.voiceStore.applyVoiceFailure(failure)
                    self.voiceStore.applyVoiceStatusMessage(failure)
                    return
                }
                guard self.session === session else { return }
                self.performMultiagentJoin(
                    sessionId: resolved.sessionId.description,
                    channelUri: resolved.channelUri,
                    credentials: resolved.channelCredentials,
                    label: label,
                    isIceRetry: false,
                    reportOutgoingToCallKit: true
                )
            } catch {
                guard self.session === session else { return }
                let failure = error.localizedDescription
                self.voiceStore.updateVoiceSessionState(.failed, failure: failure)
                self.voiceStore.applyVoiceFailure(failure)
                self.voiceStore.applyVoiceStatusMessage(failure)
            }
        }
    }

    /// Join a multi-agent (P2P or group) WebRTC voice channel with already-resolved
    /// channel URI and credentials, cleanly stopping the 10 Hz spatial pose tick
    /// and honoring listen-only fallback when microphone permission is denied.
    private func performMultiagentJoin(
        sessionId: String,
        channelUri: String,
        credentials: String,
        label: String,
        isIceRetry: Bool,
        reportOutgoingToCallKit: Bool = true
    ) {
        guard let session else {
            voiceStore.applyVoiceStatusMessage("Connect to a region before joining voice.")
            return
        }
        guard voiceStore.voiceAvailability.permitsJoin else {
            if case .unavailable(let reason) = voiceStore.voiceAvailability {
                voiceStore.applyVoiceFailure(reason)
            }
            voiceStore.applyVoiceStatusMessage(voiceStore.voiceAvailability.statusText)
            return
        }
        let trimmedUri = channelUri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUri.isEmpty else {
            let failure = "Missing voice channel URI for \(label)."
            voiceStore.updateVoiceSessionState(.failed, failure: failure)
            return
        }
        let resolvedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Voice Call"
            : label
        stopVoiceSpatialTick()
        voiceLastGroupTarget = (id: sessionId, name: resolvedLabel)
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            await self.prepareMicrophonePermissionForJoin(session: session)
            let groupTarget = VoiceParityCoordinator.GroupCallTarget(groupId: sessionId, groupName: resolvedLabel)
            let initialIce = self.voiceCoordinator.beginJoin(
                spec: .multiagent,
                gridKey: self.voiceGridKey,
                isIceRetry: isIceRetry,
                groupTarget: groupTarget
            )
            self.voiceEngine?.setInitialIceServersOverride(initialIce)
            self.voiceStore.applyVoiceActiveSpec(.multiagent)
            self.voiceStore.applyVoiceChannelLabel(
                self.voiceStore.voiceListenOnly ? "\(resolvedLabel) (Listen-Only)" : resolvedLabel
            )
            self.voiceStore.applyVoiceFailure(nil)
            self.voiceStore.updateVoiceSessionState(.connecting)
            if reportOutgoingToCallKit {
                self.voiceCallKitCoordinator.reportOutgoingCallStarted(
                    label: resolvedLabel,
                    persistencePlan: self.makeVoicePersistencePlan(label: resolvedLabel, connecting: true)
                )
            }
            do {
                try await session.voice.joinMultiagent(channel: trimmedUri, credentials: credentials)
            } catch {
                guard self.session === session else { return }
                self.voiceCallKitCoordinator.endActiveCall(reason: .failed)
                self.voiceStore.updateVoiceSessionState(.failed, failure: error.localizedDescription)
                self.stopVoiceSpatialTick()
            }
        }
    }

    private func prepareMicrophonePermissionForJoin(session: ViewerSession) async {
        let micGranted = await AvAudioSessionCoordinator.requestMicrophonePermission()
        voiceStore.applyVoiceMicrophonePermissionDenied(!micGranted)
        voiceStore.applyVoiceListenOnly(!micGranted)
        if !micGranted {
            let muted = voiceCoordinator.applyListenOnlyMute()
            voiceStore.applyVoiceMicrophoneMuted(muted)
            voiceStore.applyPushToTalkActive(false)
            session.voice.setMicrophoneMuted(muted: true)
            voiceEngine?.setAllMicrophonesEnabled(false)
        } else {
            _ = voiceCoordinator.setListenOnly(false)
            session.voice.setMicrophoneMuted(muted: voiceStore.microphoneMuted)
            voiceEngine?.setAllMicrophonesEnabled(
                VoiceParityPolicy.microphoneEnabled(muted: voiceStore.microphoneMuted)
            )
        }
    }

    private func declineIncomingVoiceCallInvite(_ invite: IncomingVoiceCall482) {
        voiceStore.clearRingingIncomingCall(matching: invite.callId)
        guard let session, let sessionId = Uuid.companion.parse(text: invite.sessionId.uuidString) else {
            return
        }
        Task { @MainActor in
            do {
                _ = try await session.voice.declineVoiceCallInvite(sessionId: sessionId)
            } catch {
                // Best-effort decline verb.
            }
        }
    }

    /// Bridge entry point for live `ChatterBoxInvitation` wire invites and
    /// tests: forwards into both `VoiceStore` (in-app ringing banner) and
    /// `VoiceCallKitCoordinator` (CallKit / time-sensitive notification).
    func receiveIncomingVoiceCallInvite(_ invite: IncomingVoiceCall482) {
        _ = voiceStore.receiveIncomingVoiceCall(invite)
        voiceCallKitCoordinator.receiveIncomingCallInvite(invite)
    }

    private func makeVoicePersistencePlan(
        label: String,
        connecting: Bool
    ) -> ActiveVoiceCallPersistencePlan482 {
        ActiveVoiceCallPersistencePlan482(
            label: label,
            connecting: connecting,
            microphoneMuted: voiceCoordinator.microphoneMuted,
            listenOnlyRequested: voiceStore.voiceListenOnly,
            microphonePermissionGranted: audioSessionCoordinator.hasMicrophonePermission()
        )
    }

    /// Leave the active voice channel, applying `VoiceParityPolicy` effects
    /// and immediately ending CallKit / deactivating `AVAudioSession`.
    private func leaveVoice(
        userInitiated: Bool = true,
        isDisconnect: Bool = false,
        fromCallKit: Bool = false
    ) {
        if isDisconnect {
            voiceCoordinator.onDisconnect()
        } else if userInitiated {
            applyVoiceIntentTeardown(.manualLeaveVoice)
            voiceCoordinator.onUserLeave()
        } else {
            voiceCoordinator.onInternalLeave()
        }
        cancelIceRestartTasks()
        stopVoiceSpatialTick()
        voiceStore.applyPushToTalkActive(false)
        voiceStore.applyVoiceListenOnly(false)
        voiceStore.applyVoiceActiveSpec(nil)
        voiceStore.applyVoiceChannelLabel("Not connected")
        voiceStore.applyVoiceFailure(nil)
        if userInitiated {
            voiceStore.applyVoiceStatusMessage("Left voice channel.")
        }
        voiceEngine?.closeActivePeerConnections()
        voiceLiveCaptionController.resetForVoiceLeave()
        voiceCallKitCoordinator.endActiveCall(
            reason: .remoteEnded,
            initiatedByCallKit: fromCallKit
        )
        guard let session else {
            voiceStore.updateVoiceSessionState(.idle)
            voiceStore.applyVoiceParticipants([])
            return
        }
        voiceStore.updateVoiceSessionState(.closing)
        Task { @MainActor [weak self] in
            do {
                try await session.voice.leave()
            } catch {
                // Best-effort leave.
            }
            guard let self else { return }
            self.voiceStore.updateVoiceSessionState(.idle)
            self.voiceStore.applyVoiceParticipants([])
        }
    }

    private func setMicrophoneMuted(_ muted: Bool, fromCallKit: Bool = false) {
        if voiceStore.voiceListenOnly && !IosWebRtcVoiceEngine.hasMicrophonePermission {
            voiceStore.applyVoiceMicrophonePermissionDenied(true)
            voiceStore.applyVoiceMicrophoneMuted(voiceCoordinator.applyListenOnlyMute())
            voiceStore.applyPushToTalkActive(false)
            session?.voice.setMicrophoneMuted(muted: true)
            voiceEngine?.setAllMicrophonesEnabled(false)
            if !fromCallKit {
                voiceCallKitCoordinator.reportMuteState(true)
            }
            return
        }
        if !muted && audioSessionCoordinator.isVoiceAudioSuspended {
            _ = audioSessionCoordinator.requestExplicitVoiceRecovery()
        }
        let openMicMuted = voiceCoordinator.setMuted(muted)
        let effectiveMuted = AudioFocusPolicy.reconciledMicrophoneMuted(
            suspended: audioSessionCoordinator.isVoiceAudioSuspended,
            listenOnly: voiceStore.voiceListenOnly,
            moderatorMuted: voiceStore.selfModeratorMuted,
            hasMicrophoneCapture: IosWebRtcVoiceEngine.hasMicrophonePermission,
            connected: voiceStore.voiceSessionState == .connected,
            pttEnabled: false,
            pttActive: false,
            openMicMuted: openMicMuted
        )
        voiceStore.applyVoiceMicrophoneMuted(effectiveMuted)
        voiceStore.applyPushToTalkActive(false)
        session?.voice.setMicrophoneMuted(muted: effectiveMuted)
        voiceEngine?.setAllMicrophonesEnabled(VoiceParityPolicy.microphoneEnabled(muted: effectiveMuted))
        if !fromCallKit {
            voiceCallKitCoordinator.reportMuteState(effectiveMuted)
        }
    }

    private func toggleMicrophoneMute() {
        guard !voiceStore.voiceListenOnly else {
            voiceStore.applyVoiceMicrophoneMuted(true)
            voiceStore.applyPushToTalkActive(false)
            voiceStore.applyVoiceMicrophonePermissionDenied(!IosWebRtcVoiceEngine.hasMicrophonePermission)
            voiceStore.applyVoiceStatusMessage(
                "Microphone permission is disabled in iOS Settings (listen-only mode)."
            )
            voiceCallKitCoordinator.reportMuteState(true)
            return
        }
        if voiceCoordinator.microphoneMuted && audioSessionCoordinator.isVoiceAudioSuspended {
            _ = audioSessionCoordinator.requestExplicitVoiceRecovery()
        }
        let openMicMuted = voiceCoordinator.toggleMute()
        let effectiveMuted = AudioFocusPolicy.reconciledMicrophoneMuted(
            suspended: audioSessionCoordinator.isVoiceAudioSuspended,
            listenOnly: voiceStore.voiceListenOnly,
            moderatorMuted: voiceStore.selfModeratorMuted,
            hasMicrophoneCapture: IosWebRtcVoiceEngine.hasMicrophonePermission,
            connected: voiceStore.voiceSessionState == .connected,
            pttEnabled: false,
            pttActive: false,
            openMicMuted: openMicMuted
        )
        voiceStore.applyVoiceMicrophoneMuted(effectiveMuted)
        voiceStore.applyPushToTalkActive(false)
        session?.voice.setMicrophoneMuted(muted: effectiveMuted)
        voiceEngine?.setAllMicrophonesEnabled(VoiceParityPolicy.microphoneEnabled(muted: effectiveMuted))
        voiceCallKitCoordinator.reportMuteState(effectiveMuted)
    }

    private func setPushToTalk(_ active: Bool) {
        guard !voiceStore.voiceListenOnly && !voiceStore.selfModeratorMuted else {
            voiceStore.applyPushToTalkActive(false)
            voiceStore.applyVoiceMicrophoneMuted(true)
            session?.voice.setMicrophoneMuted(muted: true)
            voiceEngine?.setAllMicrophonesEnabled(false)
            return
        }
        if active && audioSessionCoordinator.isVoiceAudioSuspended {
            _ = audioSessionCoordinator.requestExplicitVoiceRecovery()
        }
        let coordinatorMuted = voiceCoordinator.setPushToTalk(active)
        let suspended = audioSessionCoordinator.isVoiceAudioSuspended
        let effectivePttActive = suspended ? false : voiceCoordinator.pushToTalkActive
        let effectiveMuted = AudioFocusPolicy.reconciledMicrophoneMuted(
            suspended: suspended,
            listenOnly: voiceStore.voiceListenOnly,
            moderatorMuted: voiceStore.selfModeratorMuted,
            hasMicrophoneCapture: IosWebRtcVoiceEngine.hasMicrophonePermission,
            connected: voiceStore.voiceSessionState == .connected,
            pttEnabled: true,
            pttActive: effectivePttActive,
            openMicMuted: coordinatorMuted
        )
        voiceStore.applyPushToTalkActive(effectivePttActive)
        voiceStore.applyVoiceMicrophoneMuted(effectiveMuted)
        session?.voice.setMicrophoneMuted(muted: effectiveMuted)
        voiceEngine?.setAllMicrophonesEnabled(VoiceParityPolicy.microphoneEnabled(muted: effectiveMuted))
        voiceCallKitCoordinator.reportMuteState(effectiveMuted)
    }

    private func reconcileVoiceMicrophoneForAudioFocus(suspended: Bool) {
        let effectivePttActive = suspended ? false : voiceCoordinator.pushToTalkActive
        let effectiveMuted = AudioFocusPolicy.reconciledMicrophoneMuted(
            suspended: suspended,
            listenOnly: voiceStore.voiceListenOnly,
            moderatorMuted: voiceStore.selfModeratorMuted,
            hasMicrophoneCapture: IosWebRtcVoiceEngine.hasMicrophonePermission,
            connected: voiceStore.voiceSessionState == .connected,
            pttEnabled: voiceCoordinator.pushToTalkActive,
            pttActive: effectivePttActive,
            openMicMuted: voiceCoordinator.microphoneMuted
        )
        voiceStore.applyPushToTalkActive(effectivePttActive)
        voiceStore.applyVoiceMicrophoneMuted(effectiveMuted)
        session?.voice.setMicrophoneMuted(muted: effectiveMuted)
        voiceEngine?.setAllMicrophonesEnabled(VoiceParityPolicy.microphoneEnabled(muted: effectiveMuted))
    }

    private func performSpatialJoin(parcelLocalId: Int?, isIceRetry: Bool) {
        guard let session else { return }
        let spec: VoiceParityPolicy.Spec = .local(parcelLocalId: parcelLocalId)
        _ = voiceCoordinator.beginJoin(
            spec: spec,
            gridKey: voiceGridKey,
            isIceRetry: isIceRetry
        )
        voiceStore.applyVoiceActiveSpec(spec)
        voiceStore.applyVoiceChannelLabel(
            voiceStore.voiceListenOnly ? "Spatial Voice (Listen-Only)" : "Spatial Voice"
        )
        voiceStore.updateVoiceSessionState(.connecting)
        voiceCallKitCoordinator.reportOutgoingCallStarted(
            label: "Spatial Voice",
            persistencePlan: makeVoicePersistencePlan(label: "Spatial Voice", connecting: true)
        )
        let boxedParcelId = parcelLocalId.map { KotlinInt(int: Int32($0)) }
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            do {
                try await session.voice.joinLocal(parcelLocalId: boxedParcelId, primary: true)
            } catch {
                guard self.session === session else { return }
                self.voiceCallKitCoordinator.endActiveCall(reason: .failed)
                self.voiceStore.updateVoiceSessionState(.failed, failure: error.localizedDescription)
                self.stopVoiceSpatialTick()
            }
        }
    }

    private func handleCoreVoiceEvent(_ event: linkpoint_base.VoiceEvent, session: ViewerSession) {
        guard self.session === session else { return }
        if let mod = event as? linkpoint_base.VoiceEventSelfModeratorMuted {
            voiceStore.noteSelfModeratorMuted(mod.muted)
        } else if let incoming = event as? linkpoint_base.VoiceEventIncomingVoiceCall {
            guard let sessionUuid = UUID(uuidString: incoming.sessionId.description) else { return }
            let callerUuid = incoming.callerId.flatMap { UUID(uuidString: $0.description) }
            let invite = IncomingVoiceCall482(
                callId: incoming.callId,
                sessionId: sessionUuid,
                callerId: callerUuid,
                callerName: incoming.callerName,
                sessionName: incoming.sessionName,
                channelUri: incoming.channelUri,
                channelCredentials: incoming.channelCredentials,
                isGroupCall: incoming.isGroupCall,
                receivedAtMonotonic: ProcessInfo.processInfo.systemUptime
            )
            receiveIncomingVoiceCallInvite(invite)
        } else if event is linkpoint_base.VoiceEventIceConnectionDisconnected {
            isIceDisconnected = true
            scheduleIceRestart(trigger: .iceDisconnected)
        } else if event is linkpoint_base.VoiceEventIceConnectionConnected {
            isIceDisconnected = false
            iceDisconnectGraceTask?.cancel()
            iceDisconnectGraceTask = nil
        } else if event is linkpoint_base.VoiceEventIceConnectionFailed {
            let shouldRetry = voiceCoordinator.consumeIceFailureRetryIfAllowed(
                sessionIsCurrent: self.session === session
            )
            if shouldRetry {
                if case .multiagent = voiceCoordinator.activeSpec, let group = voiceLastGroupTarget {
                    joinGroupVoice(groupId: group.id, groupName: group.name, isIceRetry: true)
                } else {
                    let parcelId: Int?
                    if case .local(let id) = voiceCoordinator.activeSpec {
                        parcelId = id
                    } else {
                        parcelId = nil
                    }
                    performSpatialJoin(parcelLocalId: parcelId, isIceRetry: true)
                }
            } else {
                if isSceneInBackground {
                    _ = voiceCoordinator.onBackgroundCallDropped()
                }
                voiceCallKitCoordinator.endActiveCall(reason: .failed)
                voiceStore.updateVoiceSessionState(.failed, failure: "Voice ICE connection failed.")
                stopVoiceSpatialTick()
            }
        } else if let trickle = event as? linkpoint_base.VoiceEventTrickleFailed {
            voiceStore.applyVoiceFailure(trickle.message)
        }
    }

    // MARK: - ICE-Restart Reconnect & Grid-Aware Intent Preservation (Cycle 546)

    private func startNetworkHandoverMonitor() {
        #if canImport(Network)
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                guard path.status == .satisfied else { return }
                let primaryType: NWInterface.InterfaceType?
                if path.usesInterfaceType(.wifi) {
                    primaryType = .wifi
                } else if path.usesInterfaceType(.cellular) {
                    primaryType = .cellular
                } else if path.usesInterfaceType(.wiredEthernet) {
                    primaryType = .wiredEthernet
                } else {
                    primaryType = nil
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let previous = self.lastNetworkInterfaceType
                    self.lastNetworkInterfaceType = primaryType
                    if let previous, let primaryType, previous != primaryType {
                        self.scheduleIceRestart(trigger: .networkHandover)
                    }
                }
            }
            monitor.start(queue: DispatchQueue(label: "app.linkpoint.viewer.voice.pathmonitor"))
            networkPathMonitor = monitor
        #endif
    }

    private func currentIceSessionState() -> IceRestartReconnectPolicy.SessionState {
        switch voiceStore.voiceSessionState {
        case .idle: return .idle
        case .connecting: return .connecting
        case .connected: return .connected
        case .closing, .closed: return .closed
        case .failed: return .failed
        }
    }

    private func scheduleIceRestart(trigger: IceRestartReconnectPolicy.Trigger) {
        _ = trigger
        let decision = iceRestartScheduler.request(
            state: currentIceSessionState(),
            scene: currentScenePhase,
            audioInterrupted: voiceStore.voiceAudioInterrupted
        )
        if case .startAttempt(let epoch) = decision {
            startIceRestartAttempt(epoch: epoch)
        }
    }

    private func resumeDeferredIceRestartIfNeeded(trigger: IceRestartReconnectPolicy.Trigger) {
        _ = trigger
        guard let decision = iceRestartScheduler.resumeDeferred(
            state: currentIceSessionState(),
            scene: currentScenePhase,
            audioInterrupted: voiceStore.voiceAudioInterrupted,
            iceReconnected: !isIceDisconnected
        ) else {
            return
        }
        if case .startAttempt(let epoch) = decision {
            startIceRestartAttempt(epoch: epoch)
        }
    }

    private func startIceRestartAttempt(epoch: Int) {
        guard let session else {
            _ = iceRestartScheduler.finish(
                epoch: epoch,
                iceReconnected: true,
                state: currentIceSessionState(),
                scene: currentScenePhase,
                audioInterrupted: voiceStore.voiceAudioInterrupted
            )
            voiceStore.applyIceRestartInFlight(false)
            return
        }
        voiceStore.applyIceRestartInFlight(true)
        let preserved = IceRestartReconnectPolicy.PreservedUserState(
            microphoneMuted: voiceStore.microphoneMuted,
            pushToTalkEnabled: voiceStore.isPushToTalkActive,
            listenOnly: voiceStore.voiceListenOnly,
            perPeerVolumes: voiceStore.voicePeerGains.mapValues { Double($0) }
        )

        iceDisconnectGraceTask?.cancel()
        iceDisconnectGraceTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(IceRestartReconnectPolicy.iceDisconnectGraceMs))
            } catch {
                return
            }
            guard let self else { return }
            guard self.iceRestartScheduler.isCurrent(
                epoch: epoch,
                peerMatches: self.session === session
            ) else { return }
            self.iceRestartTask?.cancel()
            self.handleIceRestartEscalation(
                failure: .graceExpired,
                cancelled: false,
                preserving: preserved,
                epoch: epoch
            )
        }

        iceRestartTask?.cancel()
        iceRestartTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let restarted = try await session.voice.restartIce().boolValue
                guard self.iceRestartScheduler.isCurrent(
                    epoch: epoch,
                    peerMatches: self.session === session
                ) else { return }
                if restarted {
                    self.iceDisconnectGraceTask?.cancel()
                    self.iceDisconnectGraceTask = nil
                    self.finishIceRestartAttempt(epoch: epoch)
                } else {
                    self.handleIceRestartEscalation(
                        failure: .answerRejectedOrBlank,
                        cancelled: false,
                        preserving: preserved,
                        epoch: epoch
                    )
                }
            } catch is CancellationError {
                guard self.iceRestartScheduler.isCurrent(
                    epoch: epoch,
                    peerMatches: self.session === session
                ) else { return }
                let outcome = IceRestartReconnectPolicy.escalation(
                    for: nil,
                    cancelled: true,
                    preserving: preserved
                )
                if case .propagateCancellation = outcome {
                    self.finishIceRestartAttempt(epoch: epoch)
                }
            } catch {
                guard self.iceRestartScheduler.isCurrent(
                    epoch: epoch,
                    peerMatches: self.session === session
                ) else { return }
                self.handleIceRestartEscalation(
                    failure: .renegotiationThrew(error.localizedDescription),
                    cancelled: false,
                    preserving: preserved,
                    epoch: epoch
                )
            }
        }
    }

    private func handleIceRestartEscalation(
        failure: IceRestartReconnectPolicy.Failure,
        cancelled: Bool,
        preserving state: IceRestartReconnectPolicy.PreservedUserState,
        epoch: Int
    ) {
        iceDisconnectGraceTask?.cancel()
        iceDisconnectGraceTask = nil
        let outcome = IceRestartReconnectPolicy.escalation(
            for: failure,
            cancelled: cancelled,
            preserving: state
        )
        finishIceRestartAttempt(epoch: epoch)
        guard case .reprovisionPreserving(let kept) = outcome else { return }

        if case .multiagent = voiceCoordinator.activeSpec, let group = voiceLastGroupTarget {
            joinGroupVoice(groupId: group.id, groupName: group.name, isIceRetry: true)
        } else {
            let parcelId: Int?
            if case .local(let id) = voiceCoordinator.activeSpec {
                parcelId = id
            } else {
                parcelId = nil
            }
            performSpatialJoin(parcelLocalId: parcelId, isIceRetry: true)
        }
        restorePreservedUserAudioState(kept)
    }

    private func restorePreservedUserAudioState(_ kept: IceRestartReconnectPolicy.PreservedUserState) {
        voiceStore.applyVoiceListenOnly(kept.listenOnly)
        if kept.listenOnly {
            setMicrophoneMuted(true)
        } else {
            setMicrophoneMuted(kept.microphoneMuted)
            if kept.pushToTalkEnabled {
                setPushToTalk(true)
            }
        }
        for (agentId, volume) in kept.perPeerVolumes {
            voiceStore.setPeerGain(agentId: agentId, gain: Float(volume))
        }
    }

    private func finishIceRestartAttempt(epoch: Int) {
        let next = iceRestartScheduler.finish(
            epoch: epoch,
            iceReconnected: !isIceDisconnected,
            state: currentIceSessionState(),
            scene: currentScenePhase,
            audioInterrupted: voiceStore.voiceAudioInterrupted
        )
        if case .startAttempt(let nextEpoch) = next {
            startIceRestartAttempt(epoch: nextEpoch)
        } else {
            voiceStore.applyIceRestartInFlight(false)
        }
    }

    private func cancelIceRestartTasks() {
        iceRestartTask?.cancel()
        iceRestartTask = nil
        iceDisconnectGraceTask?.cancel()
        iceDisconnectGraceTask = nil
        isIceDisconnected = false
        voiceStore.applyIceRestartInFlight(false)
    }

    private func applyGridTransitionForVoice(nextGridKey: String?) {
        switch IceRestartReconnectPolicy.gridTransition(previous: voiceGridKey, next: nextGridKey) {
        case .initialAdopt(let next):
            voiceGridKey = next
            voiceLastGroupTarget = nil
            voiceCoordinator.onDisconnect()
        case .sameGridPreserve(let key):
            voiceGridKey = key
        case .crossGridReset(_, let next):
            applyVoiceIntentTeardown(.crossGridSwitch)
            voiceCallKitCoordinator.clearForLogoutOrDisconnect()
            voiceCoordinator.onDisconnect()
            voiceGridKey = next
        case .rejectedBlankTarget:
            break
        }
    }

    private func applyVoiceIntentTeardown(_ kind: IceRestartReconnectPolicy.TeardownKind) {
        let outcome = IceRestartReconnectPolicy.intentOutcome(kind)
        if outcome.preserveRejoinIntent, let grid = voiceGridKey {
            let nowMs = Int(Date().timeIntervalSince1970 * 1_000)
            let spatialParcelId: Int?
            if case .local(let id) = voiceCoordinator.activeSpec {
                spatialParcelId = id
            } else {
                spatialParcelId = nil
            }
            let groupTarget = outcome.preserveMultiagentCall ? voiceLastGroupTarget : nil
            if voiceCoordinator.activeSpec != nil || voiceCoordinator.spatialJoinDesired || groupTarget != nil {
                preservedVoiceIntent = (
                    gridKey: grid,
                    preservedAtMs: nowMs,
                    spatialParcelId: spatialParcelId,
                    groupTarget: groupTarget,
                    channelLabel: outcome.preserveChannelLabel ? voiceStore.voiceChannelLabel : "Not connected"
                )
            }
        } else {
            preservedVoiceIntent = nil
            voiceLastGroupTarget = nil
            voiceStore.applyVoiceChannelLabel("Not connected")
        }
    }

    private func restorePreservedVoiceIntentIfUsable(reconnectGrid: String) {
        guard let preserved = preservedVoiceIntent else { return }
        preservedVoiceIntent = nil
        let nowMs = Int(Date().timeIntervalSince1970 * 1_000)
        guard IceRestartReconnectPolicy.preservedIntentUsable(
            preservedAtMs: preserved.preservedAtMs,
            nowMs: nowMs,
            preservedGrid: preserved.gridKey,
            reconnectGrid: reconnectGrid
        ) else {
            return
        }
        if let group = preserved.groupTarget {
            joinGroupVoice(groupId: group.id, groupName: group.name, isIceRetry: false)
        } else {
            joinSpatialVoice(parcelLocalId: preserved.spatialParcelId, isIceRetry: false)
        }
    }

    private func refreshParcelVoiceForAutoRejoin(session: ViewerSession) {
        let gen = voiceCoordinator.generation
        Task { @MainActor [weak self] in
            guard let self, self.session === session else { return }
            do {
                guard let info = try await session.voice.refreshParcelVoice() else { return }
                guard self.session === session else { return }
                let decision = self.voiceCoordinator.onParcelRefreshed(
                    parcelLocalId: Int(info.parcelLocalId),
                    channelUri: info.channelUri,
                    voiceServerType: info.voiceServerType,
                    availability: self.parityAvailability(from: self.voiceStore.voiceAvailability),
                    sessionConnected: self.voiceStore.voiceSessionState.isConnected,
                    expectedGeneration: gen
                )
                self.executeParcelVoiceDecision(decision, session: session)
            } catch {
                // Best-effort refresh — failures never crash the event queue.
            }
        }
    }

    private func executeParcelVoiceDecision(
        _ decision: VoiceParityPolicy.ApplyParcelAction,
        session: ViewerSession
    ) {
        switch decision {
        case .ignore, .alreadyOnChannel:
            break
        case .leaveLocalKeepIntent:
            stopVoiceSpatialTick()
            voiceEngine?.closeActivePeerConnections()
            Task { @MainActor in
                do {
                    try await session.voice.leave()
                } catch {
                    // Best-effort leave keeping spatial rejoin intent.
                }
            }
        case .joinLocal(let parcelLocalId):
            performSpatialJoin(parcelLocalId: parcelLocalId, isIceRetry: false)
        }
    }

    private func startVoiceSpatialTick() {
        stopVoiceSpatialTick()
        voiceSpatialTickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, let session = self.session, self.voiceStore.voiceSessionState.isConnected else {
                    break
                }
                self.sendSpatialPoseTick(session: session)
                do {
                    try await Task.sleep(for: .milliseconds(VoiceParityPolicy.spatialTickMs))
                } catch {
                    break
                }
            }
        }
    }

    private func stopVoiceSpatialTick() {
        voiceSpatialTickTask?.cancel()
        voiceSpatialTickTask = nil
        voiceStore.applySoundRadarBlips([])
    }

    private func sendSpatialPoseTick(session: ViewerSession) {
        let region = latestCoreRegionInfo
        let regionHandle = region?.handle ?? 0

        var regionPos: VoiceParityPolicy.Vec3?
        if let pos = region?.position, pos.size >= 3 {
            regionPos = VoiceParityPolicy.Vec3(
                x: pos.get(index: 0),
                y: pos.get(index: 1),
                z: pos.get(index: 2)
            )
        }

        var cameraEye: VoiceParityPolicy.Vec3?
        if let cam = latestCoreCameraState {
            let eye = VoiceParityPolicy.Vec3(x: cam.position.x, y: cam.position.y, z: cam.position.z)
            let lookAt = VoiceParityPolicy.Vec3(x: cam.focus.x, y: cam.focus.y, z: cam.focus.z)
            cameraEye = eye
            voiceCameraForward = VoiceParityPolicy.updatedCameraForward(
                eye: eye,
                lookAt: lookAt,
                previous: voiceCameraForward
            )
        }

        guard let frame = voiceCoordinator.nextSpatialFrame(
            regionHandle: regionHandle,
            avatarPos: regionPos,
            regionPos: regionPos,
            bodyYawRadians: 0,
            earsAtCamera: voiceStore.soundAudioSettings.earsAtCamera,
            cameraEye: cameraEye,
            cameraForward: voiceCameraForward
        ) else {
            return
        }

        let sp = linkpoint_base.SlData.GlobalPos(
            x: Int32(frame.speakerPos.x),
            y: Int32(frame.speakerPos.y),
            z: Int32(frame.speakerPos.z)
        )
        let sh = linkpoint_base.SlData.Heading(
            x: Int32(frame.speakerHeading.x),
            y: Int32(frame.speakerHeading.y),
            z: Int32(frame.speakerHeading.z),
            w: Int32(frame.speakerHeading.w)
        )
        let lp = linkpoint_base.SlData.GlobalPos(
            x: Int32(frame.listenerPos.x),
            y: Int32(frame.listenerPos.y),
            z: Int32(frame.listenerPos.z)
        )
        let lh = linkpoint_base.SlData.Heading(
            x: Int32(frame.listenerHeading.x),
            y: Int32(frame.listenerHeading.y),
            z: Int32(frame.listenerHeading.z),
            w: Int32(frame.listenerHeading.w)
        )
        session.voice.updateSpatial(sp: sp, sh: sh, lp: lp, lh: lh)
        updateInWorldAudioListenerPose()
    }

    private func updateInWorldAudioListenerPose() {
        var avatarPos: BinauralHrtfMixerPolicy.Vec3?
        if let pos = latestCoreRegionInfo?.position, pos.size >= 3 {
            avatarPos = BinauralHrtfMixerPolicy.Vec3(
                x: pos.get(index: 0),
                y: pos.get(index: 1),
                z: pos.get(index: 2)
            )
        }

        var cameraEye: BinauralHrtfMixerPolicy.Vec3?
        var forward = BinauralHrtfMixerPolicy.Vec3(x: 1, y: 0, z: 0)
        if let cam = latestCoreCameraState {
            let eye = VoiceParityPolicy.Vec3(x: cam.position.x, y: cam.position.y, z: cam.position.z)
            let lookAt = VoiceParityPolicy.Vec3(x: cam.focus.x, y: cam.focus.y, z: cam.focus.z)
            cameraEye = BinauralHrtfMixerPolicy.Vec3(x: eye.x, y: eye.y, z: eye.z)
            if let camForward = VoiceParityPolicy.updatedCameraForward(
                eye: eye,
                lookAt: lookAt,
                previous: voiceCameraForward
            ) {
                voiceCameraForward = camForward
                forward = BinauralHrtfMixerPolicy.Vec3(x: camForward.x, y: camForward.y, z: camForward.z)
            }
        } else if let prevForward = voiceCameraForward {
            forward = BinauralHrtfMixerPolicy.Vec3(x: prevForward.x, y: prevForward.y, z: prevForward.z)
        }

        let earsAtCamera = voiceStore.soundAudioSettings.earsAtCamera
        guard let listenerPos = (earsAtCamera ? (cameraEye ?? avatarPos) : (avatarPos ?? cameraEye)) else {
            return
        }
        inWorldAudioEngine.updateListenerPose(position: listenerPos, forward: forward)
        let mutedIds = Set(
            voiceStore.voiceParticipants
                .filter { $0.muted }
                .compactMap { UUID(uuidString: $0.id) }
        )
        voiceStore.applySoundRadarBlips(
            inWorldAudioEngine.soundRadarBlips(
                nowMs: Int64(Date().timeIntervalSince1970 * 1000),
                mutedIds: mutedIds,
                enabled: !voiceStore.soundAudioSettings.mainMuted,
                voiceParticipants: voiceStore.voiceParticipants,
                selfId: lifecycleStore.selfId
            )
        )
    }

    private func handleCoreSoundEvent(_ event: linkpoint_base.SoundEvent, session: ViewerSession) {
        guard self.session === session else { return }
        if let trigger = event as? linkpoint_base.SoundEvent.Trigger {
            guard let soundId = UUID(uuidString: trigger.soundId.description) else { return }
            let objectId = UUID(uuidString: trigger.objectId.description) ?? UUID()
            let ownerId = UUID(uuidString: trigger.ownerId.description) ?? UUID()
            let position = BinauralHrtfMixerPolicy.Vec3(
                x: trigger.position.x,
                y: trigger.position.y,
                z: trigger.position.z
            )
            let isOwnAvatarTrigger = (objectId == ownerId)
            inWorldAudioEngine.handleEvent(
                .trigger(
                    soundId: soundId,
                    objectId: objectId,
                    ownerId: ownerId,
                    position: position,
                    gain: trigger.gain,
                    channel: isOwnAvatarTrigger ? .gesture : .sfx
                )
            )
        } else if let attached = event as? linkpoint_base.SoundEvent.Attached {
            guard let soundId = UUID(uuidString: attached.soundId.description),
                  let objectId = UUID(uuidString: attached.objectId.description)
            else {
                return
            }
            let ownerId = Self.dynamicUuidProperty(attached as NSObject, keys: ["ownerId", "ownerID"])
                ?? resolveCachedObjectOwnerId(objectId: objectId, session: session)
            inWorldAudioEngine.handleEvent(
                .attached(
                    soundId: soundId,
                    objectId: objectId,
                    ownerId: ownerId,
                    gain: attached.gain,
                    flags: InWorldAudioSoundFlags(rawValue: Int(attached.flags)),
                    position: nil
                )
            )
        } else if let gainChange = event as? linkpoint_base.SoundEvent.GainChange {
            guard let objectId = UUID(uuidString: gainChange.objectId.description) else { return }
            inWorldAudioEngine.handleEvent(
                .gainChange(objectId: objectId, gain: gainChange.gain)
            )
        } else if let preload = event as? linkpoint_base.SoundEvent.Preload {
            let ids = preload.soundIds.compactMap { UUID(uuidString: $0.description) }
            if !ids.isEmpty {
                inWorldAudioEngine.handleEvent(.preload(soundIds: ids))
            }
        }
    }

    private func mapCoreVoiceState(_ core: linkpoint_base.VoiceSessionState) -> VoiceSessionStateValue {
        switch core {
        case .idle: return .idle
        case .connecting: return .connecting
        case .connected: return .connected
        case .closing: return .closing
        case .closed: return .closed
        case .failed: return .failed
        default: return .idle
        }
    }

    private func parityAvailability(from value: VoiceAvailability) -> VoiceParityPolicy.Availability {
        switch value {
        case .unknown: return .unknown
        case .webRTC: return .webRtc
        case .unavailable: return .unavailable
        }
    }

    // MARK: - ScenePhase Foreground Resync & Background Grace Recovery

    private func wireMcpBridgeHostActions() {
        mcpBridgeCoordinator.updateHostActions(
            McpHostActions(
                snapshotProvider: { [weak self] in
                    guard let self else { return McpHostSnapshot() }
                    let isConnected: Bool
                    let regionName: String
                    let avatarName: String
                    if case .connected(let connectedSession) = self.lifecycleStore.state {
                        isConnected = true
                        regionName = connectedSession.regionName ?? "—"
                        avatarName = connectedSession.displayName
                    } else {
                        isConnected = false
                        regionName = "—"
                        avatarName = self.lifecycleStore.signedInDisplayName ?? "—"
                    }
                    let rlva = self.commerceInventoryStore.rlvaRestrictions
                    return McpHostSnapshot(
                        sessionInitialised: true,
                        isConnected: isConnected,
                        regionName: regionName,
                        avatarName: avatarName,
                        renderBackend: self.renderingSettingsStore.renderBackend.rawValue,
                        recentTeleportCount: self.teleportStore.teleportSession == nil ? 0 : 1,
                        networkOnline: self.lifecycleStore.networkInterfaceTracker.monitor.isOnline,
                        rlvaCanFly: !rlva.enabled || !rlva.isRestricted("fly"),
                        rlvaCanTeleportLocation: !rlva.enabled || !rlva.isRestricted("tploc"),
                        rlvaCanTeleportLandmark: !rlva.enabled || !rlva.isRestricted("tplm"),
                        rlvaCanSendIm: !rlva.enabled || rlva.canSendIm(),
                        rlvaCanShowHud: !rlva.enabled || !rlva.isRestricted("showhud"),
                        worldBuildFfiAvailable: false
                    )
                },
                onStopMovement: { [weak self] in
                    self?.renderingSettingsStore.worldInputController.clearHeld()
                    self?.renderingSettingsStore.worldInputController.setTouchJoystick(.neutral)
                },
                onNavigate: { [weak self] decision in
                    if decision.zenMode != nil {
                        self?.renderingSettingsStore.worldInputController.onAction?(.toggleHud)
                    }
                },
                onTeleportHome: { [weak self] in
                    guard let self else { return false }
                    return self.teleportStore.teleportHome()
                },
                onLogout: { [weak self] in
                    self?.logout()
                },
                onTriggerHudMacro: { macroId, macroLabel in
                    HudTapMacroRuntimeRegistry.shared.trigger(
                        macroId: macroId,
                        macroLabel: macroLabel
                    )
                }
            )
        )
    }

    private func handleScenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            isSceneInBackground = true
            currentScenePhase = .background
            socialChatStore.handleIdleScenePhaseChanged(isForegroundActive: false)
            localRegionRuntime.handleScenePhaseChanged(
                .background,
                keepAliveInBackground: Self.keepsLocalRegionAliveInBackground
            )
            voiceStore.applyVoiceScenePhase(.background)
            inWorldAudioEngine.handleScenePhaseChanged(isForeground: false)
            bridgeLifecycleCoordinator.recordBackground()
            teleportStore.cancelParcelSaveWaitForBackground()
            // Always pause the 10 Hz spatial pose tick and release push-to-talk
            // when backgrounded. During an active spatial or group voice call,
            // keep WebRTC peers, CallKit, and AVAudioSession alive so voice
            // audio and the grid UDP circuit persist across screen locks and
            // app switches. When no voice call is active, release audio and
            // fall back to the finite beginSessionBackgroundTask() grace window.
            stopVoiceSpatialTick()
            if voiceCoordinator.pushToTalkActive {
                setPushToTalk(false)
            } else {
                voiceStore.applyPushToTalkActive(false)
            }
            let hasActiveVoiceCall =
                voiceStore.voiceSessionState.isActive
                    || voiceCallKitCoordinator.hasActiveOrRingingCall
                    || voiceCoordinator.activeSpec != nil
            renderingSettingsStore.backgroundCacheEngine?.pause()
            commerceInventoryStore.cancelAppearanceSyncForLifecycleBoundary()
            commerceInventoryStore.cancelInFlightInventoryOperationsForLifecycleBoundary(
                reason: "Unpacking was cancelled because the app moved to the background."
            )
            renderingSettingsStore.handleHoverSyncDisconnectOrBackground()
            foregroundWatchdogTask?.cancel()
            foregroundWatchdogTask = nil
            lifecycleCoordinator.handleScenePhase(.background)
            rlvaRuntimeCoordinator.handleSceneActiveChanged(false)
            sitPauseHandoverExecutor.handleScenePhase(
                .background,
                connectionState: currentSitPauseConnectionState()
            )
            // Always suspend in-world spatial audio and parcel media in `.background`
            // so only an active voice call uses background audio (App Store Guideline 2.5.4).
            audioSessionCoordinator.handleSceneDidEnterBackground(
                hasAudioBackgroundMode: hasActiveVoiceCall
            )
            parcelAudioPlayer.suspendForBackground()
            if !hasActiveVoiceCall {
                audioSessionCoordinator.endVoiceAudioSession()
            }
            backgroundController.handleSceneActivityChanged(
                .background,
                allowBackgroundGraceTask: !hasActiveVoiceCall
            )
            syncKeepaliveScheduleFromBridge()
            mcpBridgeCoordinator.handleScenePhaseChanged(.background)
        case .active:
            mcpBridgeCoordinator.handleScenePhaseChanged(.active)
            isSceneInBackground = false
            currentScenePhase = .active
            socialChatStore.handleIdleScenePhaseChanged(isForegroundActive: true)
            localRegionRuntime.handleScenePhaseChanged(
                .active,
                keepAliveInBackground: Self.keepsLocalRegionAliveInBackground
            )
            voiceStore.applyVoiceScenePhase(.active)
            inWorldAudioEngine.handleScenePhaseChanged(isForeground: true)
            audioSessionCoordinator.handleSceneDidBecomeActive()
            parcelAudioPlayer.resumeFromBackground()
            renderingSettingsStore.backgroundCacheEngine?.resume()
            let snapshot = backgroundController.consumeForegroundTransitionSnapshot()
            sitPauseHandoverExecutor.handleScenePhase(
                .active,
                connectionState: currentSitPauseConnectionState()
            )
            if case .connected(let connectedSession) = lifecycleStore.state {
                evaluateForegroundSessionHealth(
                    connectedSession: connectedSession,
                    elapsedBackgroundSeconds: snapshot.elapsedBackgroundSeconds,
                    didExpire: snapshot.didExpire
                )
            }
            backgroundController.handleSceneActivityChanged(.active)
            lifecycleCoordinator.handleScenePhase(.active)
            rlvaRuntimeCoordinator.handleSceneActiveChanged(true)
            if session != nil, let rejoinTarget = voiceCoordinator.consumeForegroundRejoinTarget() {
                switch rejoinTarget {
                case .spatial(let parcelLocalId):
                    performSpatialJoin(parcelLocalId: parcelLocalId, isIceRetry: false)
                case .group(let group):
                    joinGroupVoice(groupId: group.groupId, groupName: group.groupName, isIceRetry: false)
                }
            } else if session != nil, voiceStore.voiceSessionState.isConnected, voiceStore.voiceActiveSpec?.isLocal != false {
                startVoiceSpatialTick()
            }
            resumeDeferredIceRestartIfNeeded(trigger: .sceneBecameActive)
        case .inactive:
            currentScenePhase = .inactive
            socialChatStore.handleIdleScenePhaseChanged(isForegroundActive: false)
            localRegionRuntime.handleScenePhaseChanged(
                .inactive,
                keepAliveInBackground: Self.keepsLocalRegionAliveInBackground
            )
            voiceStore.applyVoiceScenePhase(.inactive)
            stopVoiceSpatialTick()
            backgroundController.handleSceneActivityChanged(.inactive)
            lifecycleCoordinator.handleScenePhase(.inactive)
            rlvaRuntimeCoordinator.handleSceneActiveChanged(false)
            sitPauseHandoverExecutor.handleScenePhase(
                .inactive,
                connectionState: currentSitPauseConnectionState()
            )
        @unknown default:
            stopVoiceSpatialTick()
            lifecycleCoordinator.handleScenePhase(AppLifecyclePhase(phase))
        }
    }

    private func makeBackgroundController() -> BackgroundSessionLifecycleController {
        BackgroundSessionLifecycleController(
            defaults: .standard,
            beginBackgroundTask: { [weak self] in
                self?.beginBackgroundGraceTask() ?? false
            },
            endBackgroundTask: { [weak self] in
                self?.endBackgroundGraceTask()
            },
            postNotification: { [weak self] payload in
                self?.postLocalNotification(payload)
            },
            requestNotificationAuth: { [weak self] in
                self?.requestNotificationAuthorizationIfNeeded()
            },
            currentConnectionState: { [weak self] in
                self?.currentCoreBackgroundConnectionState() ?? .disconnected
            },
            isNeedsMfa: { [weak self] in
                guard let self else { return false }
                switch self.lifecycleStore.state {
                case .needsMfa:
                    return true
                case .disconnected(let disconnected):
                    return disconnected.needsMfa
                default:
                    return false
                }
            },
            isLoginFailed: { [weak self] in
                guard let self else { return false }
                if case .failed = self.lifecycleStore.state { return true }
                return self.lastAutoReloginAttemptFailed
            },
            isFatalAuthFailure: { [weak self] in
                self?.lastAutoReloginFatalAuth ?? false
            },
            savePasswordPreference: { [weak self] gridKey, name in
                self?.lifecycleStore.savePasswordPreference(gridKey: gridKey, avatarName: name) ?? false
            },
            performRelogin: { [weak self] gridKey, name, secret, request in
                self?.performAutoRelogin(
                    gridKey: gridKey,
                    name: name,
                    secret: secret,
                    request: request
                )
            },
            onReloginStateChanged: { [weak self] active, statusText, attempt in
                self?.lifecycleStore.applyReloginState(
                    active: active,
                    statusText: statusText,
                    attempt: attempt
                )
            },
            onReloginGaveUp: { [weak self] in
                guard let self else { return }
                switch self.lifecycleStore.state {
                case .connected, .needsMfa:
                    return
                case .disconnected(let current):
                    self.lifecycleStore.updateState(.disconnected(DisconnectedSession(
                        session: current.session,
                        reasonKey: current.reasonKey,
                        isReconnecting: false,
                        needsPassword: current.needsPassword || !(self.reconnectContext?.hasPassword ?? false),
                        needsMfa: current.needsMfa,
                        errorMessage: current.errorMessage,
                        isAutoReconnecting: false,
                        reconnectingStatusText: nil,
                        reconnectingAttempt: 0
                    )))
                default:
                    self.lifecycleStore.updateState(.idle)
                }
            },
            quickRepliesProvider: { [weak self] threadKey, messages in
                guard let self else { return [] }
                return self.chatIntelligenceController.buildNotificationSmartReplies(
                    threadKey: threadKey,
                    recentMessages: messages
                )
            },
            catchUpLineProvider: { [weak self] threadKey, messages, totalUnreadCount in
                guard let self else { return nil }
                return self.chatIntelligenceController.buildNotificationCatchUpLine(
                    threadKey: threadKey,
                    messages: messages,
                    totalUnreadCount: totalUnreadCount
                )
            },
            heartbeatFlush: { [weak self] in
                // c957: Android idle heartbeat flush -- wake the
                // circuit with an immediate AgentUpdate.
                self?.session?.sendImmediateAgentUpdate()
            }
        )
    }

    /// Executes one automatic relogin attempt at `request.start` (`"last"`)
    /// using only the in-memory retained secret while keeping `lifecycleStore.state`
    /// in `.disconnected(...)` so the connected shell stays mounted.
    private func performAutoRelogin(
        gridKey: String,
        name: String,
        secret: String,
        request: BackgroundSessionPolicy.ReloginRequest
    ) {
        lastAutoReloginAttemptFailed = false
        lastAutoReloginFatalAuth = false

        let retained = backgroundController.retainedLogin
        guard let target = CustomGridStore.resolveReconnectTarget(
            gridKey: gridKey,
            retainedLabel: retained.gridLabel,
            retainedLoginUrl: retained.loginUrl,
            retainedAllowInsecureHTTP: retained.allowInsecureHTTP,
            builtInLookup: { key in
                let migrated = Self.migratedGridKey(key)
                return Self.builtInGrids.first { $0.key == migrated }.map { ($0.label, $0.loginUrl) }
            }
        ) else {
            lastAutoReloginAttemptFailed = true
            lastAutoReloginFatalAuth = true
            applyVoiceIntentTeardown(.explicitLogout)
            cancelIceRestartTasks()
            backgroundController.clearForLogoutOrAltSwitch()
            flowSubscriptions.cancelAll()
            stopVoiceSpatialTick()
            voiceCallKitCoordinator.clearForLogoutOrDisconnect()
            clearCoreCaches()
            agentProfileSessionHolder.resetAndInvalidate()
            session?.voice.engine = nil
            voiceEngine?.releaseFactory()
            voiceEngine = nil
            session = nil
            let regionName = lifecycleStore.activeShellSession?.regionName
            lifecycleStore.recordUnexpectedDisconnectNotice(
                reason: "The grid for this session is no longer available. Please sign in again",
                regionName: regionName
            )
            lifecycleStore.updateState(.idle)
            return
        }
        let grid = linkpoint_base.Grid(key: target.key, label: target.label, loginUrl: target.loginUrl)

        guard case .disconnected(let disconnected) = lifecycleStore.state else {
            applyVoiceIntentTeardown(.sameGridReconnect)
            cancelIceRestartTasks()
            flowSubscriptions.cancelAll()
            voiceCallKitCoordinator.clearForLogoutOrDisconnect()
            clearCoreCaches()
            session?.voice.engine = nil
            voiceEngine?.releaseFactory()
            voiceEngine = nil
            session = nil
            lifecycleStore.updateState(.idle)
            login(
                grid: grid,
                name: name,
                password: secret,
                start: request.start,
                mfaToken: request.mfaToken,
                rememberName: lifecycleStore.rememberName,
                savePassword: request.savePassword,
                allowInsecureHTTP: target.allowInsecureHTTP
            )
            return
        }

        guard TosAcceptance.isAccepted(gridKey: grid.key) else {
            lastAutoReloginAttemptFailed = true
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: !(reconnectContext?.hasPassword ?? false),
                needsMfa: false,
                errorMessage: "Please accept \(grid.label)'s Terms of Service before reconnecting.",
                isAutoReconnecting: false,
                reconnectingStatusText: nil,
                reconnectingAttempt: 0
            )))
            backgroundController.cancelAutoRelogin()
            return
        }

        if let failureMessage = LoginTransportSecurity.validateLoginURL(
            grid.loginUrl,
            gridKey: grid.key,
            allowInsecureHTTP: target.allowInsecureHTTP
        ).failureMessage {
            lastAutoReloginAttemptFailed = true
            lastAutoReloginFatalAuth = true
            lifecycleStore.updateState(.disconnected(DisconnectedSession(
                session: disconnected.session,
                reasonKey: disconnected.reasonKey,
                isReconnecting: false,
                needsPassword: !(reconnectContext?.hasPassword ?? false),
                needsMfa: false,
                errorMessage: failureMessage,
                isAutoReconnecting: false,
                reconnectingStatusText: nil,
                reconnectingAttempt: 0
            )))
            backgroundController.cancelAutoRelogin()
            return
        }

        foregroundWatchdogTask?.cancel()
        foregroundWatchdogTask = nil
        applyVoiceIntentTeardown(.sameGridReconnect)
        cancelIceRestartTasks()
        flowSubscriptions.cancelAll()
        stopVoiceSpatialTick()
        voiceCallKitCoordinator.clearForLogoutOrDisconnect()
        clearCoreCaches()
        session?.voice.engine = nil
        voiceEngine?.releaseFactory()
        voiceEngine = nil
        session = nil

        lifecycleStore.updateState(.disconnected(DisconnectedSession(
            session: disconnected.session,
            reasonKey: disconnected.reasonKey,
            isReconnecting: true,
            needsPassword: false,
            needsMfa: false,
            errorMessage: nil,
            isAutoReconnecting: true,
            reconnectingStatusText: backgroundController.reconnectingStatusText,
            reconnectingAttempt: backgroundController.reconnectingAttempt
        )))

        let resolvedMfaToken = MfaHardeningPolicy.sanitizeMfaToken(request.mfaToken)
        let resolvedMfaHash: String
        if lifecycleStore.rememberName {
            resolvedMfaHash = MfaHardeningPolicy.wireMfaHash(
                sanitizedToken: resolvedMfaToken,
                storedHash: mfaHash(gridKey: grid.key, name: name)
            )
        } else {
            deleteMfaHash(gridKey: grid.key, name: name)
            resolvedMfaHash = ""
        }
        let loginRequest = LoginRequest(
            grid: grid,
            username: name,
            password: secret,
            start: request.start,
            mfaToken: resolvedMfaToken,
            mfaHash: resolvedMfaHash,
            deviceId: deviceId,
            platformVersion: PlatformBridge.platformVersionString,
            platform: PlatformBridge.platformName,
            allowCleartextHttp: target.allowInsecureHTTP
        )
        let loginHttp = Self.makeLoginHttpClient(for: grid)
        LoginClient.shared.login(http: loginHttp, req: loginRequest) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                guard case .disconnected(let currentDisconnected) = self.lifecycleStore.state else { return }
                if let result {
                    self.finishLogin(
                        grid: grid,
                        name: name,
                        start: request.start,
                        rememberName: self.lifecycleStore.rememberName,
                        savePassword: request.savePassword,
                        password: secret,
                        allowInsecureHTTP: target.allowInsecureHTTP,
                        result: result,
                        reconnectingFrom: currentDisconnected
                    )
                } else if let failure = error as? LoginFailure {
                    if failure.code == "critical_message" {
                        self.lifecycleStore.noteCriticalMessageSeen(forGridKey: grid.key)
                    }
                    if failure.mfaRequired {
                        self.deleteMfaHash(gridKey: grid.key, name: name)
                    }
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: failure.code,
                        mfaRequired: failure.mfaRequired,
                        message: failure.message,
                        context: &self.reconnectContext
                    )
                    self.lastAutoReloginAttemptFailed = true
                    self.lastAutoReloginFatalAuth = outcome.clearedPassword
                    let shouldContinueAuto = !outcome.clearedPassword
                        && !outcome.needsMfa
                        && self.backgroundController.isAutoReconnecting
                    self.lifecycleStore.updateState(.disconnected(DisconnectedSession(
                        session: currentDisconnected.session,
                        reasonKey: currentDisconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage,
                        isAutoReconnecting: shouldContinueAuto,
                        reconnectingStatusText: shouldContinueAuto ? self.backgroundController.reconnectingStatusText : nil,
                        reconnectingAttempt: shouldContinueAuto ? self.backgroundController.reconnectingAttempt : 0
                    )))
                    if outcome.clearedPassword {
                        self.backgroundController.handleFatalAuthFailure()
                    }
                } else if let error {
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: nil,
                        mfaRequired: false,
                        message: "Could not connect: \(error.localizedDescription)",
                        context: &self.reconnectContext
                    )
                    self.lastAutoReloginAttemptFailed = true
                    let autoActive = self.backgroundController.isAutoReconnecting
                    self.lifecycleStore.updateState(.disconnected(DisconnectedSession(
                        session: currentDisconnected.session,
                        reasonKey: currentDisconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage,
                        isAutoReconnecting: autoActive,
                        reconnectingStatusText: autoActive ? self.backgroundController.reconnectingStatusText : nil,
                        reconnectingAttempt: autoActive ? self.backgroundController.reconnectingAttempt : 0
                    )))
                } else {
                    let outcome = BackgroundGraceReconnectPolicy.handleReconnectFailure(
                        code: nil,
                        mfaRequired: false,
                        message: "Reconnection failed",
                        context: &self.reconnectContext
                    )
                    self.lastAutoReloginAttemptFailed = true
                    let autoActive = self.backgroundController.isAutoReconnecting
                    self.lifecycleStore.updateState(.disconnected(DisconnectedSession(
                        session: currentDisconnected.session,
                        reasonKey: currentDisconnected.reasonKey,
                        isReconnecting: false,
                        needsPassword: outcome.needsPassword,
                        needsMfa: outcome.needsMfa,
                        errorMessage: outcome.errorMessage,
                        isAutoReconnecting: autoActive,
                        reconnectingStatusText: autoActive ? self.backgroundController.reconnectingStatusText : nil,
                        reconnectingAttempt: autoActive ? self.backgroundController.reconnectingAttempt : 0
                    )))
                }
            }
        }
    }

    private func currentCoreBackgroundConnectionState() -> BackgroundSessionPolicy.ConnectionState {
        if session != nil {
            if let raw = latestCoreConnectionState {
                switch String(describing: raw).uppercased() {
                case "CONNECTED": return .connected
                case "CONNECTING": return .connecting
                case "RECONNECTING": return .reconnecting
                case "LOGGING_OUT": return .loggingOut
                case "DISCONNECTED": return .disconnected
                default: break
                }
            }
            if case .connected = lifecycleStore.state { return .connected }
            if case .working = lifecycleStore.state { return .connecting }
            if case .disconnected(let disconnected) = lifecycleStore.state {
                return disconnected.isReconnecting ? .connecting : .disconnected
            }
            return .disconnected
        }
        switch lifecycleStore.state {
        case .working:
            return .connecting
        case .disconnected(let disconnected):
            return disconnected.isReconnecting ? .connecting : .disconnected
        case .connected, .idle, .failed, .needsMfa:
            return .disconnected
        }
    }

    private func mapSitPauseConnectionState(
        _ raw: linkpoint_base.ConnectionState?
    ) -> SitLatchPauseHandoverPolicy.ConnectionState {
        guard let raw else { return .disconnected }
        switch String(describing: raw).uppercased() {
        case "CONNECTED": return .connected
        case "RECONNECTING": return .reconnecting
        case "DISCONNECTED": return .disconnected
        case "LOGGING_OUT": return .loggingOut
        default: return .other
        }
    }

    private func currentSitPauseConnectionState() -> SitLatchPauseHandoverPolicy.ConnectionState {
        if session != nil {
            if let raw = latestCoreConnectionState {
                return mapSitPauseConnectionState(raw)
            }
            if case .connected = lifecycleStore.state { return .connected }
            if case .working = lifecycleStore.state { return .other }
            return .disconnected
        }
        return .disconnected
    }

    private func wireSitPauseHandoverExecutor() {
        sitPauseHandoverExecutor.onSendAgentUpdate = { [weak self] in
            self?.session?.sendImmediateAgentUpdate()
        }
        sitPauseHandoverExecutor.onSitStateChanged = { [weak self] isSeated, isGroundSitting in
            self?.renderingSettingsStore.applyOwnAvatarSitStatus(
                isSeated: isSeated,
                isGroundSitting: isGroundSitting
            )
        }
        sitPauseHandoverExecutor.onArmPauseTimer = { [weak self] deadlineMs in
            guard let self else { return }
            self.pauseDebounceTask?.cancel()
            let remainingMs = max(0, deadlineMs - self.sitPauseHandoverExecutor.nowMs())
            self.pauseDebounceTask = Task { @MainActor [weak self] in
                if remainingMs > 0 {
                    try? await Task.sleep(for: .milliseconds(remainingMs))
                }
                guard let self, !Task.isCancelled else { return }
                self.pauseDebounceTask = nil
                self.sitPauseHandoverExecutor.handlePauseTimerExpired(
                    connectionState: self.currentSitPauseConnectionState()
                )
                self.syncKeepaliveScheduleFromBridge()
            }
        }
        sitPauseHandoverExecutor.onCancelPauseTimer = { [weak self] in
            self?.pauseDebounceTask?.cancel()
            self?.pauseDebounceTask = nil
        }
        sitPauseHandoverExecutor.onSendAgentPause = { [weak self] serial in
            _ = self?.session?.sendAgentPause(serial: serial, onResult: nil)
            self?.syncKeepaliveScheduleFromBridge()
        }
        sitPauseHandoverExecutor.onSendAgentResume = { [weak self] serial, confirm in
            guard let self, let session = self.session else {
                confirm(false)
                return
            }
            _ = session.sendAgentResume(serial: serial) { ok in
                let confirmed = ok.boolValue
                Task { @MainActor in
                    confirm(confirmed)
                }
            }
        }
        sitPauseHandoverExecutor.onRebindTransport = { [weak self] in
            guard let self, let session = self.session else { return }
            self.rebindProbeTask?.cancel()
            let probeMs = SitLatchPauseHandoverPolicy.reconnectProbeMs
            self.rebindProbeTask = Task { @MainActor [weak self] in
                let answered: Bool
                do {
                    let result = try await session.rebindTransport(probeTimeoutMs: probeMs)
                    answered = result.boolValue
                } catch {
                    answered = false
                }
                guard let self, !Task.isCancelled, self.session === session else { return }
                let state = self.currentSitPauseConnectionState()
                if answered && state == .connected {
                    self.sitPauseHandoverExecutor.handleTransportRebound(connectionState: state)
                }
                self.sitPauseHandoverExecutor.handleProbeFinished(
                    answeredOnCurrentSocket: answered,
                    connectionState: state
                )
            }
        }
        sitPauseHandoverExecutor.onBreakProbeWait = { [weak self] in
            self?.session?.breakRebindProbeWait()
        }
        sitPauseHandoverExecutor.onEnterReconnecting = { [weak self] in
            self?.session?.enterReconnectingState()
        }
        sitPauseHandoverExecutor.onRestoredConnected = { [weak self] in
            self?.session?.restoreConnectedState()
        }
        sitPauseHandoverExecutor.onEscalateFullReconnect = { [weak self] in
            guard let self else { return }
            if case .connected(let connectedSession) = self.lifecycleStore.state {
                self.transitionToRecoverableDisconnected(
                    connectedSession: connectedSession,
                    reasonKey: BackgroundGraceReconnectPolicy.disconnectedNoResponseKey
                )
            }
        }
    }

    private func startNetworkPathMonitor() {
        #if canImport(Network)
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                let online = path.status == .satisfied
                let interfaceID: String?
                if let iface = path.availableInterfaces.first(where: { path.usesInterfaceType($0.type) })
                    ?? path.availableInterfaces.first {
                    interfaceID = "\(iface.type)-\(iface.name)"
                } else {
                    interfaceID = nil
                }
                let snapshot = NetworkHandoverRecoveryPolicy.PathSnapshot(
                    interfaceID: interfaceID,
                    online: online
                )
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.sitPauseHandoverExecutor.handleNetworkPathSnapshot(
                        snapshot,
                        connectionState: self.currentSitPauseConnectionState()
                    )
                    self.syncKeepaliveScheduleFromBridge(online: online)
                }
            }
            monitor.start(queue: networkPathQueue)
            networkPathMonitor = monitor
        #endif
    }

    /// Feeds the s1814 keepalive schedule (Android d32692ca) from
    /// live bridge state: agent-paused from the sit/pause parity
    /// executor (true only after the background pause debounce
    /// fires AgentPause, cleared on confirmed AgentResume), online
    /// from the NWPath snapshot when the caller has one, else the
    /// lifecycle tracker's last known state. The auto-reconnect
    /// phase is controller-tracked from its auto-relogin loop
    /// (s1815: scheduled during the relogin delay, attempting
    /// in flight, exhausted on give-up) and re-syncs on every
    /// transition; heartbeat activity is controller-tracked
    /// (s1817) and the armed keepalive deadline is driven by
    /// the c957 grace-window tick. Foreground, logout,
    /// and background-task expiry already cancel in the
    /// controller.
    private func syncKeepaliveScheduleFromBridge(online: Bool? = nil) {
        _ = backgroundController.syncKeepaliveSchedule(
            agentPaused: sitPauseHandoverExecutor.pauseParity.agentPaused,
            online: online
                ?? lifecycleStore.networkInterfaceTracker.monitor.isOnline
        )
    }

    private func beginBackgroundGraceTask() -> Bool {
        #if canImport(UIKit)
            guard backgroundTaskID == .invalid else { return true }
            let id = UIApplication.shared.beginBackgroundTask(
                withName: BackgroundGraceReconnectPolicy.backgroundTaskName
            ) { [weak self] in
                Task { @MainActor in
                    self?.backgroundController.handleBackgroundTaskExpired()
                }
            }
            guard id != .invalid else { return false }
            backgroundTaskID = id
            return true
        #else
            return true
        #endif
    }

    private func endBackgroundGraceTask() {
        #if canImport(UIKit)
            guard backgroundTaskID != .invalid else { return }
            let id = backgroundTaskID
            backgroundTaskID = .invalid
            UIApplication.shared.endBackgroundTask(id)
        #endif
    }

    private func evaluateBackgroundNotifications(
        chatRows: [linkpoint_base.ChatEntry],
        groupIds: Set<UUID>,
        membershipNames: [String: String]
    ) {
        var nonGroupInputs: [BackgroundSessionChatInput] = []
        var groupedInputs: [String: [BackgroundSessionGroupInput]] = [:]

        for entry in chatRows {
            if entry.chatType == 6 {
                continue
            }
            if entry.kind == linkpoint_base.ChatKind.im,
               let sessionId = entry.sessionId,
               let groupId = UUID(uuidString: "\(sessionId)"),
               groupIds.contains(groupId) {
                let gid = groupId.uuidString
                groupedInputs[gid, default: []].append(BackgroundSessionGroupInput(
                    id: entry.id,
                    groupID: gid,
                    outgoing: entry.outgoing,
                    fromName: entry.fromName,
                    text: entry.text
                ))
            } else {
                let mappedKind: BackgroundSessionPolicy.ChatKind
                if entry.kind == linkpoint_base.ChatKind.im {
                    mappedKind = .im
                } else if entry.kind == linkpoint_base.ChatKind.objectIm {
                    mappedKind = .objectIm
                } else if entry.kind == linkpoint_base.ChatKind.local {
                    mappedKind = .local
                } else {
                    mappedKind = .system
                }
                let key = entry.sessionId.map { "\($0)" }
                    ?? entry.fromId.map { "\($0)" }
                nonGroupInputs.append(BackgroundSessionChatInput(
                    id: entry.id,
                    kind: mappedKind,
                    outgoing: entry.outgoing,
                    fromName: entry.fromName,
                    text: entry.text,
                    sessionKey: key
                ))
            }
        }

        backgroundController.evaluateIncomingMessages(
            chatEntries: nonGroupInputs,
            groupEntriesByGroup: groupedInputs,
            groupNames: membershipNames,
            doNotDisturb: lifecycleStore.doNotDisturb || socialChatStore.notificationDoNotDisturb
        )
        evaluateSpokenReadoutForChat(chatRows: chatRows, groupIds: groupIds)
    }

    private func evaluateSpokenReadoutForChat(
        chatRows: [linkpoint_base.ChatEntry],
        groupIds: Set<UUID>
    ) {
        let currentIds = Set(chatRows.map(\.id))
        if !hasSeededSpokenChatIds {
            seenSpokenChatIds = currentIds
            hasSeededSpokenChatIds = true
            return
        }

        for entry in chatRows where !seenSpokenChatIds.contains(entry.id) {
            seenSpokenChatIds.insert(entry.id)
            guard !entry.outgoing else { continue }

            let senderUuid = entry.fromId.flatMap { UUID(uuidString: "\($0)") }
            let channel: SpokenReadoutChannel
            let priority: SpokenReadoutPriority
            let conversationId: String?

            if entry.kind == linkpoint_base.ChatKind.im,
               let sessionId = entry.sessionId,
               let groupId = UUID(uuidString: "\(sessionId)"),
               groupIds.contains(groupId) {
                channel = .groupChat
                priority = .normal
                conversationId = "group:\(groupId.uuidString)"
            } else if entry.kind == linkpoint_base.ChatKind.im
                || entry.kind == linkpoint_base.ChatKind.objectIm {
                channel = .privateIm
                priority = .high
                let key = entry.sessionId.map { "\($0)" } ?? entry.fromId.map { "\($0)" }
                conversationId = key.map { "im:\($0)" }
            } else if entry.kind == linkpoint_base.ChatKind.local {
                channel = .localChat
                priority = .low
                conversationId = "local"
            } else {
                continue
            }

            spokenReadoutCoordinator.enqueueChatMessage(
                channel: channel,
                priority: priority,
                text: entry.text,
                senderId: senderUuid,
                senderName: entry.fromName,
                messageId: entry.id,
                conversationId: conversationId
            )
        }
    }

    func requestNotificationAuthorizationIfNeeded() {
        let settings = lifecycleStore.backgroundSessionSettings
        guard settings.notifyImGroup || settings.notifyLocalChat else {
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            ) { _, _ in }
        }
    }

    private func postLocalNotification(_ payload: BackgroundSessionNotificationPayload) {
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.sound = .default
        content.threadIdentifier = payload.threadIdentifier
        var resolvedCategory = payload.categoryIdentifier
        if let baseCategory = payload.categoryIdentifier,
           !payload.quickReplies.isEmpty {
            let dynamicCategory = ChatDirectReplyPolicy.quickReplyCategoryIdentifier(
                baseCategory: baseCategory,
                replies: payload.quickReplies
            )
            registerQuickReplyNotificationCategory(
                identifier: dynamicCategory,
                quickReplies: payload.quickReplies
            )
            resolvedCategory = dynamicCategory
        }
        if let resolvedCategory {
            content.categoryIdentifier = resolvedCategory
        }
        if !payload.userInfo.isEmpty {
            content.userInfo = payload.userInfo
        }
        let request = UNNotificationRequest(
            identifier: payload.identifier,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    #if canImport(UserNotifications)
        private func registerQuickReplyNotificationCategory(
            identifier: String,
            quickReplies: [String]
        ) {
            let replyTitle = NSLocalizedString(
                ChatDirectReplyPolicy.replyLabelKey,
                value: "Reply",
                comment: "Inline notification reply action title"
            )
            // Options intentionally exclude `.foreground` so quick replies and inline replies
            // never launch the foreground UI shell.
            let replyAction = UNTextInputNotificationAction(
                identifier: ChatDirectReplyPolicy.actionReply,
                title: replyTitle,
                options: [],
                textInputButtonTitle: replyTitle,
                textInputPlaceholder: replyTitle
            )
            let decoded = ChatDirectReplyPolicy.decodeQuickReplies(
                ChatDirectReplyPolicy.encodeQuickReplies(quickReplies)
            )
            var actions: [UNNotificationAction] = decoded
                .prefix(ChatDirectReplyPolicy.maxQuickReplyActions)
                .enumerated()
                .map { index, title in
                    UNNotificationAction(
                        identifier: ChatDirectReplyPolicy.quickReplyActionIdentifier(index: index),
                        title: title,
                        options: []
                    )
                }
            actions.append(replyAction)
            let category = UNNotificationCategory(
                identifier: identifier,
                actions: actions,
                intentIdentifiers: [],
                options: []
            )
            let center = UNUserNotificationCenter.current()
            center.getNotificationCategories { existing in
                var updated = existing
                updated.update(with: category)
                center.setNotificationCategories(updated)
            }
        }
    #endif

    // MARK: - ChatDirectReplyPolicy (Inline Notification Reply & Reconnect)

    /// Persists `reminder` in `eventReminderStore` and awaits local
    /// notification scheduling through `eventReminderNotificationCoordinator`.
    @discardableResult
    func scheduleEventReminder(
        _ reminder: ScheduledEventReminder,
        now: Date = Date(),
        locale: Locale? = nil
    ) async -> EventReminderScheduleResult {
        await eventReminderNotificationCoordinator.scheduleReminder(
            reminder,
            in: eventReminderStore,
            now: now,
            locale: locale ?? renderingSettingsStore.appLocale
        )
    }

    private func registerAllNotificationCategories() {
        #if canImport(UserNotifications)
            var categories: [UNNotificationCategory] = []
            if let incomingCallCategory = self.voiceCallKitCoordinator.prepareIncomingCallNotificationCategory() {
                categories.append(incomingCallCategory)
            }
            categories.append(contentsOf: self.makeDirectReplyNotificationCategories())
            categories.append(self.makeSpokenReadoutNotificationCategory())
            categories.append(
                self.eventReminderNotificationCoordinator.makeNotificationCategory(
                    locale: self.renderingSettingsStore.appLocale
                )
            )
            let center = UNUserNotificationCenter.current()
            center.getNotificationCategories { existing in
                var updated = existing
                for category in categories {
                    updated.update(with: category)
                }
                center.setNotificationCategories(updated)
            }
        #endif
    }

    #if canImport(UserNotifications)
        private func makeDirectReplyNotificationCategories() -> [UNNotificationCategory] {
            let replyTitle = NSLocalizedString(
                ChatDirectReplyPolicy.replyLabelKey,
                value: "Reply",
                comment: "Inline notification reply action title"
            )
            let reconnectTitle = NSLocalizedString(
                ChatDirectReplyPolicy.disconnectedActionKey,
                value: "Reconnect",
                comment: "Reconnect action title on failed inline reply notification"
            )
            // Options intentionally exclude `.foreground` (ChatDirectReplyPolicy.replyActionOpensApp == false).
            let replyAction = UNTextInputNotificationAction(
                identifier: ChatDirectReplyPolicy.actionReply,
                title: replyTitle,
                options: [],
                textInputButtonTitle: replyTitle,
                textInputPlaceholder: replyTitle
            )
            let reconnectAction = UNNotificationAction(
                identifier: ChatDirectReplyPolicy.actionReconnect,
                title: reconnectTitle,
                options: [.foreground]
            )
            let privateImCategory = UNNotificationCategory(
                identifier: ChatDirectReplyPolicy.categoryPrivateIm,
                actions: [replyAction] + self.makeSpokenReadoutNotificationActions(),
                intentIdentifiers: [],
                options: []
            )
            let groupChatCategory = UNNotificationCategory(
                identifier: ChatDirectReplyPolicy.categoryGroupChat,
                actions: [replyAction] + self.makeSpokenReadoutNotificationActions(),
                intentIdentifiers: [],
                options: []
            )
            let disconnectedCategory = UNNotificationCategory(
                identifier: ChatDirectReplyPolicy.categoryDisconnected,
                actions: [reconnectAction],
                intentIdentifiers: [],
                options: []
            )
            return [privateImCategory, groupChatCategory, disconnectedCategory]
        }

        private func makeSpokenReadoutNotificationActions() -> [UNNotificationAction] {
            let locale = self.renderingSettingsStore.appLocale
            let skipAction = UNNotificationAction(
                identifier: SpokenReadoutNotificationPolicy.actionSkip,
                title: L10n.Shell.Sound.spokenReadoutSkip.localized(in: locale),
                options: []
            )
            let muteAction = UNNotificationAction(
                identifier: SpokenReadoutNotificationPolicy.actionMute,
                title: L10n.Shell.Sound.spokenReadoutMute.localized(in: locale),
                options: []
            )
            return [skipAction, muteAction]
        }

        private func makeSpokenReadoutNotificationCategory() -> UNNotificationCategory {
            UNNotificationCategory(
                identifier: SpokenReadoutNotificationPolicy.categoryIdentifier,
                actions: self.makeSpokenReadoutNotificationActions(),
                intentIdentifiers: [],
                options: []
            )
        }

        private func handleSpokenReadoutNotificationResponse(
            _ response: UNNotificationResponse,
            completionHandler: @escaping () -> Void
        ) -> Bool {
            switch response.actionIdentifier {
            case SpokenReadoutNotificationPolicy.actionSkip:
                Task { @MainActor [weak self] in
                    defer { completionHandler() }
                    self?.spokenReadoutCoordinator.skipCurrent()
                }
                return true
            case SpokenReadoutNotificationPolicy.actionMute:
                Task { @MainActor [weak self] in
                    defer { completionHandler() }
                    self?.spokenReadoutCoordinator.setMuted(true)
                }
                return true
            default:
                return false
            }
        }
    #endif

    #if canImport(UserNotifications)
        private func handleDirectReplyNotificationResponse(
            _ response: UNNotificationResponse,
            completionHandler: @escaping () -> Void
        ) -> Bool {
            let content = response.notification.request.content
            let category = content.categoryIdentifier
            let isPrivateImCategory = category == ChatDirectReplyPolicy.categoryPrivateIm
                || category.hasPrefix(ChatDirectReplyPolicy.categoryPrivateIm + ".qr.")
            let isGroupChatCategory = category == ChatDirectReplyPolicy.categoryGroupChat
                || category.hasPrefix(ChatDirectReplyPolicy.categoryGroupChat + ".qr.")
            guard isPrivateImCategory
                || isGroupChatCategory
                || category == ChatDirectReplyPolicy.categoryDisconnected else {
                return false
            }

            var stringUserInfo: [String: String] = [:]
            for (key, value) in content.userInfo {
                if let k = key as? String, let v = value as? String {
                    stringUserInfo[k] = v
                }
            }

            // Reconnect tap / action on a failed direct-reply notification.
            if category == ChatDirectReplyPolicy.categoryDisconnected
                || response.actionIdentifier == ChatDirectReplyPolicy.actionReconnect {
                let shouldReconnect = response.actionIdentifier == ChatDirectReplyPolicy.actionReconnect
                    || ChatDirectReplyPolicy.parseReconnectFlag(stringUserInfo["reconnect"])
                Task { @MainActor [weak self] in
                    defer { completionHandler() }
                    guard let self else { return }
                    let state: ChatDirectReplyConnectionState
                    if self.isCoreSessionConnected {
                        state = .connected
                    } else if self.backgroundController.isAutoReconnecting {
                        state = .reconnecting
                    } else if case .disconnected = self.lifecycleStore.state {
                        state = .disconnected
                    } else {
                        state = .other
                    }
                    let decision = chatDirectReplyReconnectDecision(
                        state: state,
                        reconnect: shouldReconnect
                    )
                    switch decision {
                    case .retryActiveRecovery, .resetIfExhaustedAndSchedule:
                        _ = self.backgroundController.evaluateReloginIfNeeded()
                    case .none:
                        break
                    }
                }
                return true
            }

            let parsedRequest: ChatDirectReplyRequest?
            if let textResponse = response as? UNTextInputNotificationResponse,
               response.actionIdentifier == ChatDirectReplyPolicy.actionReply {
                parsedRequest = ChatDirectReplyPolicy.parse(
                    userInfo: stringUserInfo,
                    rawReplyText: textResponse.userText
                )
            } else if response.actionIdentifier.hasPrefix(ChatDirectReplyPolicy.actionQuickReplyPrefix) {
                parsedRequest = ChatDirectReplyPolicy.parseQuickReply(
                    userInfo: stringUserInfo,
                    actionIdentifier: response.actionIdentifier
                )
            } else {
                parsedRequest = nil
            }

            guard let request = parsedRequest else {
                completionHandler()
                return true
            }

            Task { @MainActor [weak self] in
                defer { completionHandler() }
                guard let self else { return }
                let selfName: String
                if case .connected(let connected) = self.lifecycleStore.state {
                    selfName = connected.displayName
                } else {
                    selfName = ""
                }
                let selfFallback = NSLocalizedString(
                    ChatDirectReplyPolicy.selfLabelKey,
                    value: "You",
                    comment: "Fallback sender label for outgoing inline reply"
                )
                let failureBody = NSLocalizedString(
                    ChatDirectReplyPolicy.disconnectedTextKey,
                    value: "Could not send reply while disconnected. Tap to reconnect.",
                    comment: "Failure body when inline reply cannot be sent"
                )

                let dispatcher = ChatDirectReplyDispatcher(
                    isConnected: { [weak self] in self?.isCoreSessionConnected ?? false },
                    resolvePeerIdForSession: { _ in nil },
                    sendPrivateIm: { [weak self] peerId, text, _ in
                        guard let session = self?.session,
                              let id = Uuid.companion.parse(text: peerId.uuidString) else {
                            throw NSError(domain: "LinkpointDirectReply", code: 1)
                        }
                        // `@sendim=n` host (session 1476): a
                        // notification inline reply is still an
                        // IM send; throwing routes to the
                        // dispatcher's failure plan, never a
                        // fake sent record.
                        guard self?.commerceInventoryStore
                            .rlvaRestrictions
                            .canSendIm(targetId: peerId) == true else {
                            throw NSError(domain: "LinkpointDirectReply", code: 3)
                        }
                        session.sendInstantMessage(toId: id, text: text)
                    },
                    sendGroupChat: { [weak self] groupId, text in
                        guard let session = self?.session,
                              let id = Uuid.companion.parse(text: groupId.uuidString) else {
                            throw NSError(domain: "LinkpointDirectReply", code: 2)
                        }
                        session.sendGroupChat(groupId: id, text: text)
                    },
                    onReplySent: { [weak self] sentRequest in
                        guard let self else { return }
                        if let key = sentRequest.target.conversationKey {
                            var convo = self.directReplyConversations[key] ?? ChatDirectReplyConversation()
                            convo.recordOutgoingReply(
                                senderName: selfName,
                                selfFallback: selfFallback,
                                text: sentRequest.replyText,
                                timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
                            )
                            self.directReplyConversations[key] = convo
                        }
                        let plan = ChatDirectReplyPolicy.sentUpdatePlan(
                            request: sentRequest,
                            residentFallback: "Resident",
                            groupFallback: "Group"
                        )
                        self.postDirectReplyUpdatePlan(plan, originalRequest: sentRequest)
                    },
                    onReplyDisconnected: { [weak self] failedRequest in
                        guard let self else { return }
                        let plan = ChatDirectReplyPolicy.disconnectedUpdatePlan(
                            request: failedRequest,
                            residentFallback: "Resident",
                            groupFallback: "Group",
                            failureBody: failureBody
                        )
                        self.postDirectReplyUpdatePlan(plan, originalRequest: failedRequest)
                    },
                    onReplyUnresolved: { [weak self] failedRequest in
                        guard let self else { return }
                        let plan = ChatDirectReplyPolicy.disconnectedUpdatePlan(
                            request: failedRequest,
                            residentFallback: "Resident",
                            groupFallback: "Group",
                            failureBody: failureBody
                        )
                        self.postDirectReplyUpdatePlan(plan, originalRequest: failedRequest)
                    },
                    imSendBlockedNotice: { [weak self] peerId in
                        // Session 1479: a reply refused by
                        // `@sendim=n` reports the restriction,
                        // not the disconnected failure body.
                        guard let self else { return nil }
                        return RlvaUiGateDecision
                            .sendImBlockedNotice(
                                store: self.commerceInventoryStore
                                    .rlvaRestrictions,
                                targetId: peerId
                            )
                    },
                    onReplyBlocked: { [weak self] blockedRequest, notice in
                        guard let self else { return }
                        let plan = ChatDirectReplyPolicy.blockedUpdatePlan(
                            request: blockedRequest,
                            residentFallback: "Resident",
                            groupFallback: "Group",
                            notice: notice
                        )
                        self.postDirectReplyUpdatePlan(plan, originalRequest: blockedRequest)
                    }
                )
                _ = dispatcher.dispatch(request)
            }
            return true
        }

        private func postDirectReplyUpdatePlan(
            _ plan: ChatDirectReplyUpdatePlan,
            originalRequest: ChatDirectReplyRequest
        ) {
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = plan.body
            content.categoryIdentifier = plan.categoryIdentifier
            if let threadIdentifier = plan.threadIdentifier {
                content.threadIdentifier = threadIdentifier
            }
            var userInfo = ChatDirectReplyPolicy.extras(
                target: originalRequest.target,
                notificationId: plan.notificationId,
                channelId: originalRequest.channelId,
                groupKey: originalRequest.groupKey
            )
            userInfo["reconnect"] = plan.deepLink.reconnect ? "true" : "false"
            content.userInfo = userInfo
            let notificationRequest = UNNotificationRequest(
                identifier: "\(plan.notificationId)",
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(notificationRequest, withCompletionHandler: nil)
        }
    #endif

    // MARK: - AssetBlacklistPolicy (Temporary & Permanent Derender)

    @discardableResult
    func derenderObject(
        localId: Int64,
        fallbackLabel: String,
        isAvatar: Bool,
        permanent: Bool
    ) -> Bool {
        let targetObj = session?.scene.snapshot().first { Int64($0.localId) == localId }
        guard let targetId = targetObj?.fullId.flatMap({ UUID(uuidString: "\($0)") }) else {
            return false
        }
        let entry = AssetBlacklistEntry(
            id: targetId,
            name: fallbackLabel.isEmpty ? "Object \(localId)" : fallbackLabel,
            type: isAvatar ? .avatar : .object,
            regionName: teleportStore.minimapSnapshot?.regionName ?? "",
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        // Delegates to the tracked social store: publishes the
        // snapshot, persists permanent entries, and fires
        // onLocalDerenderChanged for scene removal.
        return socialChatStore.addAssetBlacklistEntry(
            entry,
            permanent: permanent
        )
    }

    @discardableResult
    func restoreBlacklistedAsset(id: UUID) -> Bool {
        socialChatStore.removeAssetBlacklistEntry(id: id)
    }

    @discardableResult
    func clearTemporaryBlacklist() -> Bool {
        socialChatStore.clearTemporaryAssetBlacklist()
    }

    private func currentLifecycleSessionStatus() -> LifecycleSessionStatus {
        guard case .connected = lifecycleStore.state else { return .none }
        guard session != nil else { return .disconnected }
        if latestCoreConnectionState == linkpoint_base.ConnectionState.disconnected {
            return .disconnected
        }
        return .connected
    }

    private var isCoreSessionConnected: Bool {
        guard session != nil else { return false }
        if let connectionState = latestCoreConnectionState {
            return connectionState == linkpoint_base.ConnectionState.connected
        }
        return true
    }

    private func clearReconnectContextAndBackgroundTask() {
        reconnectContext = nil
        lastAutoReloginAttemptFailed = false
        lastAutoReloginFatalAuth = false
        foregroundWatchdogTask?.cancel()
        foregroundWatchdogTask = nil
    }

    private func evaluateForegroundSessionHealth(
        connectedSession: ConnectedSession,
        elapsedBackgroundSeconds: TimeInterval?,
        didExpire: Bool
    ) {
        foregroundWatchdogTask?.cancel()
        foregroundWatchdogTask = nil

        let decision = BackgroundGraceReconnectPolicy.evaluateForegroundHealth(
            coreIsConnected: isCoreSessionConnected,
            elapsedBackgroundSeconds: elapsedBackgroundSeconds,
            didExpire: didExpire
        )
        switch decision {
        case .stayConnectedAndRefresh(let scheduleWatchdogRecheck):
            refreshLiveSessionSurfaces()
            if scheduleWatchdogRecheck {
                scheduleForegroundWatchdogRecheck(connectedSession: connectedSession)
            }
        case .transitionToDisconnected(let reasonKey):
            transitionToRecoverableDisconnected(
                connectedSession: connectedSession,
                reasonKey: reasonKey
            )
        }
    }

    private func scheduleForegroundWatchdogRecheck(connectedSession: ConnectedSession) {
        foregroundWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(BackgroundGraceReconnectPolicy.watchdogRecheckDelaySeconds))
            guard let self, !Task.isCancelled else { return }
            guard case .connected(let current) = self.lifecycleStore.state, current == connectedSession else { return }
            if !self.isCoreSessionConnected {
                self.transitionToRecoverableDisconnected(
                    connectedSession: current,
                    reasonKey: BackgroundGraceReconnectPolicy.disconnectedNoResponseKey
                )
            }
        }
    }

    private func transitionToRecoverableDisconnected(
        connectedSession: ConnectedSession,
        reasonKey: String
    ) {
        foregroundWatchdogTask?.cancel()
        foregroundWatchdogTask = nil
        pauseDebounceTask?.cancel()
        pauseDebounceTask = nil
        rebindProbeTask?.cancel()
        rebindProbeTask = nil
        sitPauseHandoverExecutor.teardown()
        previousSitPauseConnectionState = .disconnected
        commerceInventoryStore.cancelAppearanceSyncForLifecycleBoundary()
        commerceInventoryStore.cancelInFlightInventoryOperationsForLifecycleBoundary()
        renderingSettingsStore.handleHoverSyncDisconnectOrBackground()
        parcelAudioPlayer.stopAndResetForLogout()
        inWorldAudioEngine.stopAllAndReset()
        clearTemporaryBlacklist()
        renderingSettingsStore.handleMovementDisconnect()
        lastObservedRegionId = nil
        _ = lifecycleStore.handleRegionRestartDisconnect()
        flowSubscriptions.cancelAll()
        stopVoiceSpatialTick()
        voiceCallKitCoordinator.clearForLogoutOrDisconnect()
        clearCoreCaches()
        agentProfileSessionHolder.resetAndInvalidate()
        session?.voice.engine = nil
        voiceEngine?.releaseFactory()
        voiceEngine = nil
        voiceCoordinator.onDisconnect()
        if let liveSession = session {
            liveSession.logout { _ in }
            session = nil
        }
        lastAutoReloginAttemptFailed = false
        lastAutoReloginFatalAuth = false
        lifecycleStore.updateState(.disconnected(DisconnectedSession(
            session: connectedSession,
            reasonKey: reasonKey,
            isReconnecting: false,
            needsPassword: reconnectContext?.needsPasswordToReconnect ?? true,
            needsMfa: false,
            errorMessage: nil
        )))
        backgroundController.evaluateReloginIfNeeded()
    }

    func refreshLiveSessionSurfaces() {
        resyncOnForeground()
    }

    private func resyncOnForeground() {
        lifecycleStore.refreshDiagnosticsState()
        guard let session, lifecycleStore.hasLiveSession else { return }
        if flowSubscriptions.activeCount == 0 {
            startFlowCollectors(for: session)
        }
        voiceStore.refreshModerationContext()
        commerceInventoryStore.refreshLindenBalance()
    }

    // MARK: - Social Packet Bridge Helpers

    /// Forward a raw Low-321 `ChangeUserRights` packet body into
    /// `SocialChatStore` for `RadarFriendList.applyingChangeUserRights`
    /// reconciliation.
    @discardableResult
    func handleIncomingChangeUserRightsPacket(_ body: Data) -> Bool {
        socialChatStore.applyChangeUserRightsPacket(body, selfAgentId: lifecycleStore.selfId)
    }

    /// Forward a raw Low-300 `TerminateFriendship` packet body into
    /// `SocialChatStore` for `RadarWire.decodeTerminateFriendship`
    /// reconciliation.
    @discardableResult
    func handleIncomingTerminateFriendshipPacket(_ body: Data) -> Bool {
        socialChatStore.applyTerminateFriendshipPacket(body, selfAgentId: lifecycleStore.selfId)
    }

    /// Surface an incoming IM dialog-26 `TeleportRequestOffer` in the
    /// pending offers flow.
    func handleIncomingTeleportRequest(_ offer: TeleportRequestOffer) {
        socialChatStore.receiveTeleportRequest(offer)
    }

    // MARK: - Private Live Social Actions Gateway

    private struct LiveSocialActionsGateway: SocialActionsGateway {
        let sessionProvider: () -> ViewerSession?

        var capabilityStatus: CapabilityAvailability { .available }
        var supportsTeleportRequest: Bool { true }

        func offerTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
            guard hasSession, let session = sessionProvider() else {
                return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
            }
            guard let id = Uuid.companion.parse(text: toId.uuidString) else {
                return .failed(reason: "Invalid resident UUID.")
            }
            session.offerTeleport(toId: id, message: message)
            return .succeeded(message: "Teleport offer sent.")
        }

        func requestTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
            guard hasSession, let session = sessionProvider() else {
                return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
            }
            guard let id = Uuid.companion.parse(text: toId.uuidString) else {
                return .failed(reason: "Invalid resident UUID.")
            }
            session.requestTeleport(toId: id, message: message)
            return .succeeded(message: "Teleport request sent.")
        }

        func offerFriendship(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
            guard hasSession, let session = sessionProvider() else {
                return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
            }
            guard let id = Uuid.companion.parse(text: toId.uuidString) else {
                return .failed(reason: "Invalid resident UUID.")
            }
            session.sendFriendRequest(toId: id, message: message)
            return .succeeded(message: "Friend request sent.")
        }

        func terminateFriendship(friendId: UUID, hasSession: Bool) -> SocialActionResult {
            guard hasSession, let session = sessionProvider() else {
                return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
            }
            guard let id = Uuid.companion.parse(text: friendId.uuidString) else {
                return .failed(reason: "Invalid resident UUID.")
            }
            session.removeFriend(friendId: id)
            return .succeeded(message: "Friend removed.")
        }

        func grantUserRights(friendId: UUID, rightsMask: Int, hasSession: Bool) -> SocialActionResult {
            guard hasSession, let session = sessionProvider() else {
                return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
            }
            guard let id = Uuid.companion.parse(text: friendId.uuidString) else {
                return .failed(reason: "Invalid resident UUID.")
            }
            let clamped = RadarFriendRights.clamped(rightsMask)
            session.setFriendRights(friendId: id, rights: Int32(clamped))
            return .succeeded(message: "Friend permissions updated.")
        }

        func muteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult {
            guard hasSession, let session = sessionProvider() else {
                return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
            }
            guard let id = Uuid.companion.parse(text: agentId.uuidString) else {
                return .failed(reason: "Invalid resident UUID.")
            }
            session.addMute(
                type: linkpoint_base.MuteType.resident,
                id: id,
                name: name,
                flags: linkpoint_base.MuteFlags.shared.ALL
            )
            return .succeeded(message: "Muted \(name).")
        }

        func unmuteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult {
            guard hasSession, let session = sessionProvider() else {
                return .disconnected(reason: PendingBaseSocialActionsGateway.disconnectedReason)
            }
            guard let id = Uuid.companion.parse(text: agentId.uuidString) else {
                return .failed(reason: "Invalid resident UUID.")
            }
            session.removeMute(id: id, name: name)
            return .succeeded(message: "Unmuted \(name).")
        }

        func requestMuteList(hasSession: Bool) {
            guard hasSession, let session = sessionProvider() else { return }
            session.requestMuteList()
        }
    }

    // MARK: - Reactive Kotlin StateFlow / SharedFlow Collectors (Zero `.value_` Polls)

    private func startFlowCollectors(for session: ViewerSession) {
        inventorySnapshotBridge.reset()
        // Probe runtime linkpoint_base capabilities so older XCFrameworks
        // cleanly fall back to read-only / pending states (Requirement 7).
        let baseCaps = Self.probeBaseCapabilities(for: session)
        commerceInventoryStore.applyBaseCapabilities(baseCaps)
        teleportStore.applyParcelCapabilities(baseCaps)
        socialChatStore.applyMuteCapabilities(baseCaps)
        renderingSettingsStore.applyBaseCapabilities(baseCaps)
        scriptDebugStore.updateCapabilities(baseCaps)
        scriptDebugStore.onClearRemoteDebugLog = { [weak self, weak session] in
            guard let self, let session, self.session === session else { return }
            let obj = session as NSObject
            let sel = NSSelectorFromString("clearScriptDebugMessages")
            if obj.responds(to: sel) {
                obj.perform(sel)
            }
        }
        scriptDebugStore.onRefreshScriptInfo = { [weak self, weak session] in
            guard let self, let session, self.session === session else { return nil }
            return await self.fetchScriptResourceSummary(for: session)
        }

        // 0a. c648: base recoveryState StateFlow (linkpoint-base
        // PR #33) -> c646 banner. Probed dynamically: the
        // vendored XCFramework may predate the surface, in which
        // case nothing is collected and no state is fabricated —
        // the shell auto-relogin feed keeps driving the banner.
        startBaseRecoveryCollector648(for: session)
        startSimStatsCollectors(for: session)
        startLiveSimulatorAlertCollectors(for: session)
        startScriptDebugCollector(for: session)

        // 0. ConnectionState StateFlow (feeds foreground health checks & live disconnect-edge recovery)
        FlowBridge.collectStateFlow(
            session.state,
            as: linkpoint_base.ConnectionState.self,
            in: flowSubscriptions
        ) { [weak self] connectionState in
            guard let self, self.session === session else { return }
            self.latestCoreConnectionState = connectionState
            let mapped = self.mapSitPauseConnectionState(connectionState)
            let previous = self.previousSitPauseConnectionState
            self.previousSitPauseConnectionState = mapped
            if previous == .reconnecting && mapped == .connected {
                self.sitPauseHandoverExecutor.handleReconnectedToConnected()
            }
            if connectionState == linkpoint_base.ConnectionState.disconnected {
                self.sessionCleanupGeneration.markDisconnected(
                    generation: self.sessionCleanupToken
                )
                self.parcelAudioPlayer.stopAndResetForLogout()
                self.inWorldAudioEngine.stopAllAndReset()
                self.lastObservedRegionId = nil
                self.lifecycleStore.resetNotificationPresentation()
                self.renderingSettingsStore.resetMovementWireState()
                self.renderingSettingsStore.clearSimTelemetry(resetRegion: true)
                self.sitPauseHandoverExecutor.teardown()
                if case .connected(let connectedSession) = self.lifecycleStore.state {
                    self.transitionToRecoverableDisconnected(
                        connectedSession: connectedSession,
                        reasonKey: BackgroundGraceReconnectPolicy.disconnectedBySimulatorKey
                    )
                }
            }
        }

        // 0b. Own-avatar sit/ground-sit status StateFlow (G-533-1 sit-latch reconciliation)
        FlowBridge.collectStateFlow(
            session.ownAvatarSitStatus,
            as: linkpoint_base.OwnAvatarSitStatus.self,
            in: flowSubscriptions
        ) { [weak self] status in
            guard let self, self.session === session, let status else { return }
            self.sitPauseHandoverExecutor.reconcileOwnAvatar(
                simSeated: status.isSeated,
                simGroundSitting: status.isGroundSitting,
                parented: status.parented
            )
        }

        // 1. VoiceController.events (SharedFlow, replay = 0) — subscribed first
        FlowBridge.collectSharedFlow(
            session.voice.events,
            as: linkpoint_base.VoiceEvent.self,
            in: flowSubscriptions
        ) { [weak self] event in
            guard let self, self.session === session else { return }
            self.handleCoreVoiceEvent(event, session: session)
        }

        // 1b. In-world SoundEvent SharedFlow (SoundTrigger, AttachedSound, GainChange, PreloadSound)
        FlowBridge.collectSharedFlow(
            session.soundEvents,
            as: linkpoint_base.SoundEvent.self,
            in: flowSubscriptions
        ) { [weak self] event in
            guard let self, self.session === session else { return }
            self.handleCoreSoundEvent(event, session: session)
        }

        // 1c. World Map MapItemReply SharedFlow (People, Infohubs, Land for Sale, Rated Events)
        FlowBridge.collectSharedFlow(
            session.mapItems,
            as: linkpoint_base.MapItemBatch.self,
            in: flowSubscriptions
        ) { [weak self] batch in
            guard let self, self.session === session else { return }
            let wireType = Int(batch.itemType)
            guard let category = MapItemOverlayCategory.fromWireItemType(wireType) else { return }
            let mapped: [MapOverlayItem] = batch.items.map { item in
                let parsedUuid = UUID(uuidString: "\(item.id)")
                return MapOverlayItem(
                    category: category,
                    globalX: UInt32(truncatingIfNeeded: item.x),
                    globalY: UInt32(truncatingIfNeeded: item.y),
                    itemId: parsedUuid,
                    extra: item.extra,
                    extra2: item.extra2,
                    name: item.name,
                    wireItemType: wireType
                )
            }
            self.onMapItemsReceived?(wireType, mapped)
        }

        // 2. Voice availability, call state, failure, parcelVoice & participants (StateFlows)
        FlowBridge.collectStateFlow(
            session.voice.parcelVoice,
            as: linkpoint_base.ParcelVoiceInfo.self,
            in: flowSubscriptions
        ) { [weak self] parcelVoice in
            guard let self, self.session === session else { return }
            self.latestCoreParcelVoice = parcelVoice
        }

        FlowBridge.collectStateFlow(
            session.voice.provisionedIceServers,
            as: [linkpoint_base.IceServerConfig].self,
            in: flowSubscriptions
        ) { [weak self] coreServers in
            guard let self, self.session === session, let coreServers, !coreServers.isEmpty else { return }
            let mapped = coreServers.map {
                VoiceParityPolicy.IceServer(
                    urls: $0.urls,
                    username: $0.username,
                    credential: $0.credential
                )
            }
            _ = self.voiceCoordinator.noteProvisionedIceServers(mapped)
            self.voiceEngine?.cacheProvisionedIceServers(mapped)
        }

        FlowBridge.collectStateFlow(
            session.voice.availability,
            as: linkpoint_base.VoiceAvailability.self,
            in: flowSubscriptions
        ) { [weak self] core in
            guard let self, self.session === session else { return }
            let mapped = Self.mapVoiceAvailability(core)
            self.voiceStore.applyVoiceAvailability(mapped)
            let decision = self.voiceCoordinator.onAvailabilityUpdated(
                self.parityAvailability(from: mapped),
                sessionConnected: self.voiceStore.voiceSessionState.isConnected
            )
            self.executeParcelVoiceDecision(decision, session: session)
        }

        FlowBridge.collectStateFlow(
            session.voice.failure,
            as: String.self,
            in: flowSubscriptions
        ) { [weak self] failure in
            guard let self, self.session === session else { return }
            self.latestVoiceFailureMessage = failure
            self.voiceStore.applyVoiceFailure(failure)
        }

        FlowBridge.collectStateFlow(
            session.voice.state,
            as: linkpoint_base.VoiceSessionState.self,
            in: flowSubscriptions
        ) { [weak self] coreState in
            guard let self, self.session === session else { return }
            self.latestCoreVoiceState = coreState
            let mapped = coreState.map { self.mapCoreVoiceState($0) } ?? .idle
            self.voiceStore.updateVoiceSessionState(mapped)
            self.voiceLiveCaptionController.updateLocalAgentId(self.lifecycleStore.selfId?.uuidString)
            self.voiceLiveCaptionController.onVoiceSessionStateChanged(mapped)
            if mapped == .connected {
                self.voiceCoordinator.noteConnected(channelUri: self.latestCoreParcelVoice?.channelUri)
                self.voiceStore.applyVoiceActiveSpec(self.voiceCoordinator.activeSpec)
                let isSpatial = self.voiceStore.voiceActiveSpec?.isLocal != false
                let activeLabel: String
                if isSpatial {
                    activeLabel = "Spatial Voice"
                    self.voiceStore.applyVoiceChannelLabel(
                        self.voiceStore.voiceListenOnly ? "Spatial Voice (Listen-Only)" : "Spatial Voice"
                    )
                    self.voiceStore.applyVoiceStatusMessage(
                        self.voiceStore.voiceListenOnly
                            ? "Joined spatial voice in listen-only mode."
                            : "Connected to spatial voice."
                    )
                    if !self.isSceneInBackground {
                        self.startVoiceSpatialTick()
                    }
                } else {
                    activeLabel = self.voiceCoordinator.activeGroupTarget?.groupName ?? self.voiceStore.voiceChannelLabel
                    self.stopVoiceSpatialTick()
                }
                self.voiceCallKitCoordinator.reportCallConnected(
                    label: activeLabel,
                    isSpatial: isSpatial,
                    persistencePlan: self.makeVoicePersistencePlan(label: activeLabel, connecting: false)
                )
                self.voiceStore.refreshModerationContext()
            } else {
                self.stopVoiceSpatialTick()
                if mapped == .closed || mapped == .failed {
                    if self.isSceneInBackground {
                        _ = self.voiceCoordinator.onBackgroundCallDropped()
                    }
                    self.voiceCallKitCoordinator.endActiveCall(
                        reason: mapped == .failed ? .failed : .remoteEnded
                    )
                }
            }
        }

        FlowBridge.collectStateFlow(
            session.voice.participants,
            as: [linkpoint_base.Uuid: linkpoint_base.VoiceParticipant].self,
            in: flowSubscriptions
        ) { [weak self] participants in
            let rows = (participants ?? [:]).map { id, participant in
                VoiceParticipantRow(
                    id: id.description,
                    displayName: String(id.description.prefix(8)),
                    level: participant.level,
                    speaking: participant.speaking,
                    muted: participant.muted
                )
            }
            self?.voiceStore.applyVoiceParticipants(rows)
            self?.voiceLiveCaptionController.onParticipantsUpdated(rows)
        }

        // 3. TeleportSession StateFlow (cached for NavigationCoordinator's single foreground observer)
        FlowBridge.collectStateFlow(
            session.teleportSession,
            as: linkpoint_base.TeleportSessionState.self,
            in: flowSubscriptions
        ) { [weak self] core in
            guard let self, self.session === session else { return }
            let mapped = core.map { Self.mapTeleportSessionState($0) }
            self.latestCoreTeleportSession = mapped
            // Event cue (session 1504): entering the
            // completed phase from a known non-completed
            // phase is the arrival; stale or repeated
            // completed state stays silent.
            if let mapped {
                if UiSoundEventCuePolicy
                    .effectForTeleportCompletion(
                        previousWasCompleted: self.previousTeleportWasCompleted,
                        isCompleted: mapped.phase == .completed
                    ) != nil {
                    UiInteractionCuePlayer.shared.playEffect(
                        .teleport,
                        settings: self.voiceStore.soundAudioSettings
                    )
                }
                self.previousTeleportWasCompleted =
                    mapped.phase == .completed
            } else {
                self.previousTeleportWasCompleted = nil
            }
        }

        // 4. Region, Parcel, Nearby, Friends StateFlows (Minimap + Voice auto-rejoin + Mention candidates)
        FlowBridge.collectStateFlow(
            session.region,
            as: linkpoint_base.RegionInfo.self,
            in: flowSubscriptions
        ) { [weak self, weak teleportStore] region in
            guard let self, self.session === session else { return }
            self.latestCoreRegionInfo = region
            self.updateInWorldAudioListenerPose()
            if let region {
                let handle = region.handle
                if let previous = self.lastObservedRegionHandle, previous != handle {
                    self.inWorldAudioEngine.stopAllAndReset()
                    self.sitPauseHandoverExecutor.handleNewRegionCircuit(
                        connectionState: self.currentSitPauseConnectionState()
                    )
                    self.clearSceneStore()
                    self.clearTemporaryBlacklist()
                    teleportStore?.applyParcelOverlay(nil)
                    self.commerceInventoryStore.clearLocalTexturesForSessionReset()
                    let action = self.voiceCoordinator.onRegionEntered()
                    if action == .leaveSpatialKeepIntent {
                        self.stopVoiceSpatialTick()
                        self.voiceEngine?.closeActivePeerConnections()
                    }
                    self.socialChatStore.handleRegionChangedForBlacklist()
                }
                self.lastObservedRegionHandle = handle
                let regionObj = region as NSObject
                self.lastObservedRegionId = Self.dynamicUuidStringProperty(
                    regionObj,
                    keys: ["regionId", "regionID", "id"]
                ) ?? (handle != 0 ? String(handle) : nil)
                self.renderingSettingsStore.setSimTelemetryRegion(handle: handle)
                let sessionObj = session as NSObject
                let estateOwner = Self.dynamicUuidProperty(regionObj, keys: ["estateOwnerId", "estateOwnerID"])
                    ?? Self.dynamicUuidProperty(sessionObj, keys: ["estateOwnerId", "estateOwnerID"])
                let godlike = Self.dynamicBoolProperty(sessionObj, keys: ["isGodlike", "godlike"])
                    || Self.dynamicBoolProperty(regionObj, keys: ["isGodlike", "godlike"])
                teleportStore?.applyParcelAuthorityMeta(
                    estateOwnerId: estateOwner,
                    isGodlike: godlike
                )
                if let rawRegionFlags = Self.dynamicUInt64Property(regionObj, keys: ["regionFlags", "flags"]) {
                    teleportStore?.applyRegionFlags(rawRegionFlags)
                }
            }
            let mapped = region.map { Self.mapRegionInput($0) }
            teleportStore?.applyRegionInfo(mapped)
            let estateOwnerId = region?.simOwner.flatMap { UUID(uuidString: "\($0)") }
            let isEstateManager = region?.isEstateManager ?? false
            let isGodlike = session.moderationContext()?.isGodlike ?? false
            teleportStore?.applyRegionAuthority(
                estateOwnerId: estateOwnerId,
                isEstateManager: isEstateManager,
                isGodlike: isGodlike
            )
        }

        FlowBridge.collectStateFlow(
            session.parcel,
            as: linkpoint_base.ParcelInfo.self,
            in: flowSubscriptions
        ) { [weak self, weak teleportStore] parcel in
            guard let self, self.session === session else { return }
            guard let parcel else {
                teleportStore?.applyParcelInfo(nil)
                return
            }
            let snapshot = Self.mapParcelSnapshot(parcel)
            teleportStore?.applyParcelInfo(snapshot)
            let localId = Int(parcel.localId)
            guard VoiceParityPolicy.parcelPropertiesTriggersVoiceRefresh(localId: localId) else {
                return
            }
            if self.lastObservedParcelLocalId == localId {
                return
            }
            self.lastObservedParcelLocalId = localId
            self.refreshParcelVoiceForAutoRejoin(session: session)
        }

        FlowBridge.collectStateFlow(
            session.parcelOverlay,
            as: linkpoint_base.ParcelOverlayGrid.self,
            in: flowSubscriptions
        ) { [weak self, weak teleportStore] grid in
            guard let self, self.session === session else { return }
            guard let grid else {
                teleportStore?.applyParcelOverlay(nil)
                return
            }
            let rawBytes = Array(Self.data(from: grid.cells))
            let mapped = MinimapParcelOverlay(
                regionHandle: grid.regionHandle,
                gridWidth: Int(grid.gridWidth),
                gridHeight: Int(grid.gridHeight),
                cellSizeMetres: Double(grid.cellSizeMeters),
                cells: rawBytes,
                revision: grid.revision
            )
            teleportStore?.applyParcelOverlay(mapped)
        }

        FlowBridge.collectStateFlow(
            session.nearby,
            as: [linkpoint_base.NearbyAvatar].self,
            in: flowSubscriptions
        ) { [weak teleportStore, weak socialChatStore] avatars in
            let list = avatars ?? []
            let minimapInputs = list.map { avatar in
                MinimapNearbyAvatarInput(
                    id: avatar.id.description,
                    name: avatar.name,
                    x: Double(avatar.x),
                    y: Double(avatar.y),
                    z: Double(avatar.z),
                    distanceMetres: avatar.distance?.doubleValue
                )
            }
            teleportStore?.applyNearbyAvatars(minimapInputs)
            let selfPosition = teleportStore?.minimapSnapshot?.selfPosition
            let nearbyRows: [NearbyResidentRow] = list.compactMap { avatar in
                guard let id = UUID(uuidString: "\(avatar.id)") else { return nil }
                let resolvedName = (avatar.name?.isEmpty == false) ? (avatar.name ?? id.uuidString) : id.uuidString
                let computedDistance: Double?
                if let reported = avatar.distance?.doubleValue {
                    computedDistance = reported
                } else if let selfPosition {
                    let dx = Double(avatar.x) - selfPosition.x
                    let dy = Double(avatar.y) - selfPosition.y
                    computedDistance = MinimapGeometry.distanceMetres(dx: dx, dy: dy)
                } else {
                    computedDistance = nil
                }
                return NearbyResidentRow(
                    id: id,
                    name: resolvedName,
                    distanceMetres: computedDistance,
                    isFriend: false
                )
            }
            socialChatStore?.applyNearbyResidents(nearbyRows)
        }

        FlowBridge.collectStateFlow(
            session.friends,
            as: [linkpoint_base.Friend].self,
            in: flowSubscriptions
        ) { [weak self, weak teleportStore, weak socialChatStore] friends in
            let list = friends ?? []
            // Event cue (session 1504): a known offline
            // -> online transition plays friendOnline
            // once per emission; first sight and unknown
            // presence stay silent, and unknown never
            // overwrites the last known state.
            if let self {
                var friendUuidSet: Set<UUID> = []
                friendUuidSet.reserveCapacity(list.count)
                var cued = false
                var friendUuidSet: Set<UUID> = []
                friendUuidSet.reserveCapacity(list.count)
                for friend in list {
                    guard let id = UUID(uuidString: "\(friend.id)") else { continue }
                    friendUuidSet.insert(id)
                    guard let online = friend.online?.boolValue else { continue }
                    if !cued,
                       UiSoundEventCuePolicy
                           .effectForFriendOnline(
                               previousOnline: self.lastKnownFriendOnline[id],
                               currentOnline: online
                           ) != nil {
                        UiInteractionCuePlayer.shared.playEffect(
                            .friendOnline,
                            settings: self.voiceStore.soundAudioSettings
                        )
                        cued = true
                    }
                    self.lastKnownFriendOnline[id] = online
                }
                self.cachedFriendIds = friendUuidSet
            }
            teleportStore?.applyFriendIds(Set(list.map { $0.id.description }))
            let friendRows: [FriendRow] = list.compactMap { friend -> FriendRow? in
                guard let id = UUID(uuidString: "\(friend.id)") else { return nil }
                let resolvedName = (friend.name?.isEmpty == false) ? (friend.name ?? id.uuidString) : id.uuidString
                return FriendRow(
                    id: id,
                    name: resolvedName,
                    online: friend.online?.boolValue ?? false,
                    rightsGiven: friend.rightsGiven,
                    rightsHas: friend.rightsHas
                )
            }
            socialChatStore?.applyFriends(friendRows)
        }

        FlowBridge.collectStateFlow(
            session.muteStore.entries,
            as: [linkpoint_base.MuteEntry].self,
            in: flowSubscriptions
        ) { [weak socialChatStore] entries in
            let list = entries ?? []
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let residentMutes: [MutedResidentRecord] = list.compactMap { entry in
                guard entry.type == linkpoint_base.MuteType.resident,
                      let id = UUID(uuidString: "\(entry.id)") else {
                    return nil
                }
                return MutedResidentRecord(id: id, name: entry.name, mutedAtMs: nowMs)
            }
            socialChatStore?.applyGridMuteEntries(residentMutes)
            // Cycle 611 (#167 live wiring): publish every entry
            // type to the mute-list surface. Previously only
            // resident mutes reached mutedResidents and
            // MuteAndBlacklistView's muteList stayed empty.
            // Shell raw values are the base MuteType wire codes
            // (byName 0, resident 1, object 2, group 3,
            // external 4), so the mapping is exact.
            let allEntries: [MuteEntry] = list.compactMap { entry in
                guard let id = UUID(uuidString: "\(entry.id)") else {
                    return nil
                }
                return MuteEntry(
                    id: id,
                    name: entry.name,
                    type: MuteEntryType(wireValue: Int(entry.type.code)),
                    flags: Int(entry.flags)
                )
            }
            socialChatStore?.applyMuteList(allEntries)
        }

        // 5. Chat, Groups, GroupStore (chats / notices / invites), Offers, FilterLog, Omnifilter
        FlowBridge.collectStateFlow(
            session.groups,
            as: [linkpoint_base.GroupInfo].self,
            in: flowSubscriptions
        ) { [weak socialChatStore, weak commerceInventoryStore] groups in
            let groupList: [linkpoint_base.GroupInfo] = groups ?? []
            let rows = groupList.compactMap { info -> GroupMembership? in
                guard let id = UUID(uuidString: "\(info.id)") else { return nil }
                let powers = Self.dynamicUInt64Property(info as NSObject, keys: ["powers", "groupPowers"])
                    ?? UInt64(bitPattern: info.powers)
                return GroupMembership(
                    id: id,
                    name: info.name,
                    acceptNotices: info.acceptNotices,
                    powers: powers,
                    listInProfile: info.listInProfile?.boolValue ?? false,
                    contribution: Int(info.contribution)
                )
            }
            socialChatStore?.applyGroupMemberships(rows)
            commerceInventoryStore?.applyGroupMemberships(rows)
        }

        FlowBridge.collectStateFlow(
            session.groupStore.chats,
            as: [linkpoint_base.Uuid: linkpoint_base.GroupChatSession].self,
            in: flowSubscriptions
        ) { [weak socialChatStore] chats in
            let chatMap: [linkpoint_base.Uuid: linkpoint_base.GroupChatSession] = chats ?? [:]
            let rows = chatMap.compactMap { key, val -> GroupChatSessionRow? in
                guard let id = UUID(uuidString: "\(key)") else { return nil }
                return GroupChatSessionRow(
                    id: id,
                    name: val.name,
                    joined: val.joined
                )
            }
            socialChatStore?.applyGroupChatSessions(rows)
        }

        FlowBridge.collectStateFlow(
            session.groupStore.notices,
            as: [linkpoint_base.Uuid: linkpoint_base.GroupNotice].self,
            in: flowSubscriptions
        ) { [weak self, weak socialChatStore] notices in
            var map: [UUID: linkpoint_base.GroupNotice] = [:]
            let membershipNames = Dictionary(
                uniqueKeysWithValues: (socialChatStore?.groupMemberships ?? []).map { ($0.id, $0.name) }
            )
            let noticeMap: [linkpoint_base.Uuid: linkpoint_base.GroupNotice] = notices ?? [:]
            let rows = noticeMap.compactMap { key, val -> GroupNoticeRow? in
                guard let id = UUID(uuidString: "\(key)") else { return nil }
                map[id] = val
                let groupId = UUID(uuidString: "\(val.groupId)") ?? UUID()
                return GroupNoticeRow(
                    id: id,
                    groupId: groupId,
                    groupName: membershipNames[groupId] ?? "—",
                    fromName: val.fromName,
                    subject: val.subject,
                    body: val.body,
                    timestampMs: val.timestampSec * 1000,
                    hasAttachment: val.attachment != nil,
                    attachmentAssetType: val.attachment.map { Int($0.assetType) },
                    attachmentName: val.attachment?.name,
                    attachmentState: .available
                )
            }
            self?.latestCoreNoticesById = map
            // Event cue (session 1506): a notice id
            // not in the seen set whose timestamp is
            // fresh just arrived; fetched backlog
            // notices are old and stay silent. First
            // emission seeds silently; one cue per
            // emission, gate/cooldown in player.
            if let self {
                let isFirstEmission =
                    !self.hasSeededGroupNoticeCueIds
                let nowSec =
                    Int64(Date().timeIntervalSince1970)
                var cued = false
                for row in rows {
                    if !cued,
                       UiSoundEventCuePolicy
                           .effectForNewGroupNotice(
                               isFirstEmission: isFirstEmission,
                               alreadySeen: self.seenGroupNoticeCueIds
                                   .contains(row.id),
                               noticeTimestampSec: row.timestampMs / 1000,
                               nowSec: nowSec
                           ) != nil {
                        UiInteractionCuePlayer.shared
                            .playEffect(
                                .groupNotice,
                                settings: self.voiceStore
                                    .soundAudioSettings
                            )
                        cued = true
                    }
                }
                self.seenGroupNoticeCueIds
                    .formUnion(rows.map(\.id))
                // Bound the seen set: once it outgrows
                // any plausible notice window, keep
                // only ids still in the map. The
                // freshness rule still silences any
                // old notice that reappears after.
                if self.seenGroupNoticeCueIds.count > 1024 {
                    self.seenGroupNoticeCueIds
                        .formIntersection(
                            Set(rows.map(\.id))
                        )
                }
                self.hasSeededGroupNoticeCueIds = true
            }
            socialChatStore?.applyGroupNotices(rows)
        }

        FlowBridge.collectStateFlow(
            session.groupStore.noticeLists,
            as: [linkpoint_base.Uuid: [linkpoint_base.GroupNoticeSummary]].self,
            in: flowSubscriptions
        ) { [weak socialChatStore] noticeLists in
            let membershipNames = Dictionary(
                uniqueKeysWithValues: (socialChatStore?.groupMemberships ?? []).map { ($0.id, $0.name) }
            )
            let rawMap: [linkpoint_base.Uuid: [linkpoint_base.GroupNoticeSummary]] = noticeLists ?? [:]
            var mapped: [UUID: [GroupNoticeSummaryRow]] = [:]
            for (rawGroupId, summaries) in rawMap {
                guard let groupId = UUID(uuidString: "\(rawGroupId)") else { continue }
                let groupName = membershipNames[groupId] ?? "—"
                mapped[groupId] = summaries.compactMap { summary -> GroupNoticeSummaryRow? in
                    guard let noticeId = UUID(uuidString: "\(summary.id)") else { return nil }
                    return GroupNoticeSummaryRow(
                        id: noticeId,
                        groupId: groupId,
                        groupName: groupName,
                        fromName: summary.fromName,
                        subject: summary.subject,
                        timestampMs: summary.timestampSec * 1000,
                        hasAttachment: summary.hasAttachment,
                        attachmentAssetType: summary.hasAttachment ? Int(summary.assetType) : nil
                    )
                }
            }
            socialChatStore?.applyGroupNoticeSummaries(mapped)
        }

        FlowBridge.collectStateFlow(
            session.groupStore.invites,
            as: [linkpoint_base.GroupChatInvite].self,
            in: flowSubscriptions
        ) { [weak self, weak socialChatStore] invites in
            var map: [UUID: linkpoint_base.GroupChatInvite] = [:]
            let inviteList: [linkpoint_base.GroupChatInvite] = invites ?? []
            let rows = inviteList.compactMap { val -> GroupChatInviteRow? in
                guard let id = UUID(uuidString: "\(val.sessionId)"),
                      let fromId = UUID(uuidString: "\(val.fromId)") else { return nil }
                map[id] = val
                return GroupChatInviteRow(
                    id: id,
                    sessionId: id,
                    fromId: fromId,
                    fromName: val.fromName,
                    text: val.text,
                    voice: val.voice
                )
            }
            self?.latestCoreInvitesById = map
            socialChatStore?.applyGroupChatInvites(rows)
        }

        subscribeToGroupAdminFlows(session: session, socialChatStore: socialChatStore)

        FlowBridge.collectStateFlow(
            session.chat,
            as: [linkpoint_base.ChatEntry].self,
            in: flowSubscriptions
        ) { [weak self, weak socialChatStore] entries in
            let list = entries ?? []
            if let self {
                let recvimGroupIds = Set(
                    (socialChatStore?.groupMemberships ?? []).map(\.id)
                ).union(
                    (socialChatStore?.groupChatSessions ?? []).map(\.id)
                )
                for entry in list {
                    guard self.processedRlvaChatEntryIds.insert(entry.id).inserted else {
                        continue
                    }
                    // `@recvim=n` host (session 1475): incoming
                    // non-history 1:1 IMs only -- group sessions
                    // and outgoing/history entries are untouched,
                    // and a per-sender `@recvim:<uuid>=add`
                    // exception receives normally.
                    if !entry.outgoing, !entry.history,
                       entry.kind == linkpoint_base.ChatKind.im,
                       let sessionId = entry.sessionId,
                       let partnerId = UUID(uuidString: "\(sessionId)"),
                       !recvimGroupIds.contains(partnerId) {
                        let senderId = entry.fromId.flatMap {
                            UUID(uuidString: "\($0)")
                        } ?? partnerId
                        if !self.commerceInventoryStore.rlvaRestrictions
                            .canReceiveIm(senderId: senderId) {
                            self.suppressedRecvimChatEntryIds.insert(entry.id)
                        }
                    }
                    if !entry.outgoing, !entry.history,
                       entry.kind == linkpoint_base.ChatKind.local
                       || entry.kind == linkpoint_base.ChatKind.objectIm,
                       let rawFromId = entry.fromId,
                       let objectId = UUID(uuidString: "\(rawFromId)"),
                       self.commerceInventoryStore.handleIncomingRlvaOwnerSay(
                           objectId: objectId,
                           text: entry.text
                       ) {
                        self.suppressedRlvaChatEntryIds.insert(entry.id)
                    }
                    // Event cue (session 1503): first sight
                    // only (this loop), after both RLVa
                    // suppressions are decided, so a blocked
                    // sender or owner-say command never
                    // sounds. Gate/cooldown live in the
                    // player; a burst collapses there.
                    let cueEvent: UiSoundChatEvent
                    if entry.kind == linkpoint_base.ChatKind.local {
                        cueEvent = .local
                    } else if entry.kind == linkpoint_base.ChatKind.objectIm {
                        cueEvent = .objectIm
                    } else if entry.kind == linkpoint_base.ChatKind.im {
                        cueEvent = .im
                    } else {
                        cueEvent = .system
                    }
                    let cueSuppressed =
                        self.suppressedRlvaChatEntryIds
                            .contains(entry.id)
                            || self.suppressedRecvimChatEntryIds
                            .contains(entry.id)
                    // Keyword alert (session 1512): a
                    // matched incoming entry cues
                    // `.keywordAlert` instead of the
                    // plain chat/IM cue. The matcher is
                    // compiled once per config/avatar
                    // change; disabled config matches
                    // nothing, so this is inert until
                    // the settings UI enables it.
                    var keywordEffect: UiSoundEffect?
                    let isGroupSession = entry.sessionId
                        .flatMap { UUID(uuidString: "\($0)") }
                        .map { recvimGroupIds.contains($0) }
                        ?? false
                    if let scope = UiSoundEventCuePolicy
                        .keywordAlertScope(
                            forChat: cueEvent,
                            isGroupSession: isGroupSession
                        ) {
                        let config =
                            self.voiceStore.keywordAlertConfig
                        let avatarName =
                            self.lifecycleStore
                                .signedInDisplayName
                        if self.cachedKeywordMatcher?.config
                            != config
                            || self.cachedKeywordAvatarName
                            != avatarName {
                            self.cachedKeywordMatcher =
                                KeywordAlertMatcher.compile(
                                    config: config,
                                    avatarName: avatarName
                                )
                            self.cachedKeywordAvatarName =
                                avatarName
                        }
                        if let matcher =
                            self.cachedKeywordMatcher {
                            keywordEffect = UiSoundEventCuePolicy
                                .effectForKeywordChatEntry(
                                    matched: matcher.matches(
                                        entry.text,
                                        scope: scope
                                    ),
                                    outgoing: entry.outgoing,
                                    history: entry.history,
                                    suppressed: cueSuppressed
                                )
                        }
                    }
                    if let effect = keywordEffect
                        ?? UiSoundEventCuePolicy.effect(
                            forChat: cueEvent,
                            outgoing: entry.outgoing,
                            history: entry.history,
                            suppressed: cueSuppressed
                        ) {
                        UiInteractionCuePlayer.shared.playEffect(
                            effect,
                            settings: self.voiceStore.soundAudioSettings
                        )
                    }
                }
            }
            let suppressedIds = self?.suppressedRlvaChatEntryIds ?? []
            let suppressedRecvimIds = self?.suppressedRecvimChatEntryIds ?? []
            let mentionName = self?.lifecycleStore.signedInDisplayName
            let localEntries = list.compactMap { entry -> LocalChatEntry? in
                if suppressedIds.contains(entry.id) || entry.chatType == 6 {
                    return nil
                }
                let localKind: LocalChatKind
                if entry.kind == linkpoint_base.ChatKind.local {
                    localKind = .local
                } else if entry.kind == linkpoint_base.ChatKind.objectIm {
                    localKind = .objectIm
                } else if entry.kind == linkpoint_base.ChatKind.system {
                    localKind = .system
                } else {
                    return nil
                }
                let isMention = LocalChatMentionFilter.isMention(
                    kind: localKind,
                    text: entry.text,
                    fromName: entry.fromName,
                    outgoing: entry.outgoing,
                    history: entry.history,
                    fullName: mentionName
                )
                return LocalChatEntry(
                    id: entry.id,
                    kind: localKind,
                    fromId: entry.fromId.map { UUID(uuidString: "\($0)") } ?? nil,
                    fromName: entry.fromName,
                    text: entry.text,
                    outgoing: entry.outgoing,
                    timestampMs: entry.timestampMs,
                    history: entry.history,
                    isMention: isMention,
                    // Mirror cycle 939: carry the wire
                    // chat type (whisper/say/shout);
                    // omitting it defaulted every row
                    // to say, flattening bubble ranges.
                    chatType: Int(entry.chatType),
                    // s1797: base ChatEntry.ownerId
                    // (linkpoint-base 4ff6978b, pin
                    // bumped this session) -- wire
                    // OwnerID provenance for the
                    // object-owner mute purge; nil
                    // when the feed carries none.
                    ownerId: entry.ownerId.flatMap {
                        UUID(uuidString: "\($0)")
                    }
                )
            }
            let groupEntries = list.compactMap { entry -> GroupChatEntry? in
                guard entry.kind == linkpoint_base.ChatKind.im,
                      let sessionId = entry.sessionId,
                      let groupId = UUID(uuidString: "\(sessionId)") else { return nil }
                return GroupChatEntry(
                    id: entry.id,
                    groupId: groupId,
                    fromId: entry.fromId.map { UUID(uuidString: "\($0)") } ?? nil,
                    fromName: entry.fromName,
                    text: entry.text,
                    outgoing: entry.outgoing,
                    timestampMs: entry.timestampMs,
                    offline: entry.offline,
                    history: entry.history,
                    isMention: mentionName.map {
                        MentionDetector.isMention(
                            text: entry.text,
                            fromName: entry.fromName,
                            outgoing: entry.outgoing,
                            history: entry.history,
                            fullName: $0
                        )
                    } ?? false
                )
            }
            let groupIds = Set((socialChatStore?.groupMemberships ?? []).map(\.id))
                .union((socialChatStore?.groupChatSessions ?? []).map(\.id))
            let membershipNames = Dictionary(
                uniqueKeysWithValues: (socialChatStore?.groupMemberships ?? []).map { ($0.id, $0.name) }
            )
            let imEntries = list.compactMap { entry -> ImChatEntry? in
                guard entry.kind == linkpoint_base.ChatKind.im,
                      !suppressedRecvimIds.contains(entry.id),
                      let sessionId = entry.sessionId,
                      let partnerId = UUID(uuidString: "\(sessionId)"),
                      !groupIds.contains(partnerId) else { return nil }
                return ImChatEntry(
                    id: entry.id,
                    partnerId: partnerId,
                    fromId: entry.fromId.map { UUID(uuidString: "\($0)") } ?? nil,
                    fromName: entry.fromName,
                    text: entry.text,
                    outgoing: entry.outgoing,
                    timestampMs: entry.timestampMs,
                    offline: entry.offline,
                    history: entry.history,
                    isMention: mentionName.map {
                        MentionDetector.isMention(
                            text: entry.text,
                            fromName: entry.fromName,
                            outgoing: entry.outgoing,
                            history: entry.history,
                            fullName: $0
                        )
                    } ?? false
                )
            }
            let logRecords = list.compactMap { entry -> ChatLogRecord? in
                if suppressedIds.contains(entry.id)
                    || suppressedRecvimIds.contains(entry.id) {
                    return nil
                }
                let sessionUuid = entry.sessionId.flatMap { UUID(uuidString: "\($0)") }
                let channelKey: String
                let channelLabel: String
                if entry.kind == linkpoint_base.ChatKind.im, let sid = sessionUuid {
                    if groupIds.contains(sid) {
                        channelKey = "group_\(sid.uuidString.lowercased())"
                        channelLabel = "Group · \(membershipNames[sid] ?? sid.uuidString)"
                    } else {
                        channelKey = "im_\(sid.uuidString.lowercased())"
                        channelLabel = "IM · \(entry.fromName)"
                    }
                } else {
                    channelKey = "local"
                    channelLabel = "Local Chat"
                }
                return ChatLogRecord(
                    timestampMs: entry.timestampMs,
                    channelKey: channelKey,
                    channelLabel: channelLabel,
                    senderName: entry.fromName,
                    message: entry.text,
                    outgoing: entry.outgoing
                )
            }
            socialChatStore?.applyLocalChatEntries(localEntries)
            socialChatStore?.applyGroupChatEntries(groupEntries, logRecords: logRecords)
            socialChatStore?.applyImChatEntries(imEntries)
            self?.evaluateBackgroundNotifications(
                chatRows: list.filter {
                    !suppressedIds.contains($0.id)
                        && !suppressedRecvimIds.contains($0.id)
                },
                groupIds: groupIds,
                membershipNames: Dictionary(uniqueKeysWithValues: membershipNames.map { ($0.key.uuidString, $0.value) })
            )
        }

        FlowBridge.collectStateFlow(
            session.offers,
            as: [linkpoint_base.PendingOffer].self,
            in: flowSubscriptions
        ) { [weak self, weak socialChatStore] offers in
            var allById: [String: linkpoint_base.PendingOffer] = [:]
            var dialogById: [String: linkpoint_base.PendingOffer.ScriptDialog] = [:]
            var scriptPermissionsByPromptId: [String: linkpoint_base.PendingOffer.ScriptPermissions] = [:]
            var loadUrlsByOfferId: [String: linkpoint_base.PendingOffer.LoadUrl] = [:]
            var scriptPermissionSnapshots: [LiveScriptPermissionOffer] = []
            var loadUrlSnapshots: [LiveLoadUrlOffer] = []
            var offerRows: [PendingOfferRow] = []
            var dialogs: [ScriptDialog] = []
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

            for offer in offers ?? [] {
                let idString = "\(offer.id)"
                if let script = offer as? linkpoint_base.PendingOffer.ScriptDialog {
                    if let dialog = ScriptDialog(base: script) {
                        dialogById[dialog.id] = script
                        dialogs.append(dialog)
                    }
                    continue
                }
                if let permission = offer as? linkpoint_base.PendingOffer.ScriptPermissions {
                    let snapshot = LiveScriptPermissionOffer(
                        offerId: idString,
                        taskId: "\(permission.taskId)",
                        itemId: "\(permission.itemId)",
                        objectName: permission.fromName,
                        objectOwner: permission.text,
                        questions: Int(permission.questions)
                    )
                    scriptPermissionsByPromptId[snapshot.promptId] = permission
                    scriptPermissionSnapshots.append(snapshot)
                    continue
                }
                if let loadUrl = offer as? linkpoint_base.PendingOffer.LoadUrl {
                    let objectId = loadUrl.objectId.map { "\($0)" } ?? NotificationCenterPolicy.nullUUIDString
                    loadUrlsByOfferId[idString] = loadUrl
                    loadUrlSnapshots.append(
                        LiveLoadUrlOffer(
                            offerId: idString,
                            objectName: loadUrl.fromName,
                            objectId: objectId,
                            message: loadUrl.text,
                            url: loadUrl.url
                        )
                    )
                    continue
                }
                guard let uuid = UUID(uuidString: idString) else { continue }
                let fromId = UUID(uuidString: "\(offer.fromId)") ?? UUID()
                if offer is linkpoint_base.PendingOffer.Lure {
                    if let store = socialChatStore,
                       PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(
                           kind: .lure,
                           config: store.presenceConfig
                       ) {
                        self?.session?.declineOffer(offer: offer)
                        store.recordBusyAutoDeclinedLure(
                            offerId: idString,
                            fromId: fromId.uuidString,
                            fromName: offer.fromName,
                            text: offer.text,
                            nowMs: nowMs
                        )
                        continue
                    }
                    offerRows.append(.lure(id: uuid, fromId: fromId, fromName: offer.fromName, text: offer.text))
                } else if offer is linkpoint_base.PendingOffer.TeleportRequest {
                    if let store = socialChatStore,
                       PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(
                           kind: .teleportRequest,
                           config: store.presenceConfig
                       ) {
                        self?.session?.declineOffer(offer: offer)
                        store.recordBusyAutoDeclinedTeleportRequest(
                            offerId: idString,
                            fromId: fromId.uuidString,
                            fromName: offer.fromName,
                            text: offer.text,
                            nowMs: nowMs
                        )
                        continue
                    }
                    offerRows.append(.teleportRequest(id: uuid, fromId: fromId, fromName: offer.fromName, text: offer.text))
                } else if offer is linkpoint_base.PendingOffer.Friend {
                    if let store = socialChatStore,
                       PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(
                           kind: .friend,
                           config: store.presenceConfig
                       ) {
                        self?.session?.declineOffer(offer: offer)
                        store.recordBusyAutoDeclinedFriend(
                            offerId: idString,
                            fromId: fromId.uuidString,
                            fromName: offer.fromName,
                            text: offer.text,
                            nowMs: nowMs
                        )
                        continue
                    }
                    offerRows.append(.friend(id: uuid, fromId: fromId, fromName: offer.fromName, text: offer.text))
                } else if let inventory = offer as? linkpoint_base.PendingOffer.Inventory {
                    if let store = socialChatStore,
                       PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(
                           kind: .inventory,
                           config: store.presenceConfig
                       ) {
                        self?.session?.declineOffer(offer: offer)
                        store.recordBusyAutoDeclinedInventory(
                            offerId: idString,
                            fromId: fromId.uuidString,
                            fromName: offer.fromName,
                            text: offer.text,
                            assetType: Int(inventory.assetType),
                            fromTask: inventory.fromTask,
                            nowMs: nowMs
                        )
                        continue
                    }
                    offerRows.append(.inventory(
                        id: uuid,
                        fromId: fromId,
                        fromName: offer.fromName,
                        text: offer.text,
                        assetType: Int(inventory.assetType),
                        objectId: inventory.objectId.map { UUID(uuidString: "\($0)") } ?? nil,
                        fromTask: inventory.fromTask
                    ))
                } else if let invite = offer as? linkpoint_base.PendingOffer.GroupInvite {
                    if let store = socialChatStore,
                       PresenceOfferAutoDeclinePolicy.shouldAutoDeclineOffer(
                           kind: .groupInvite,
                           config: store.presenceConfig,
                           isHistoricalOffline: invite.offline
                       ) {
                        self?.session?.declineOffer(offer: offer)
                        store.recordBusyAutoDeclinedGroupInvite(
                            offerId: idString,
                            groupId: fromId,
                            fromName: offer.fromName,
                            text: offer.text,
                            fee: Int(invite.fee),
                            nowMs: nowMs
                        )
                        continue
                    }
                    offerRows.append(.groupInvite(
                        id: uuid,
                        fromId: fromId,
                        fromName: offer.fromName,
                        text: offer.text,
                        fee: Int(invite.fee),
                        roleId: UUID(uuidString: "\(invite.roleId)") ?? UUID(),
                        transactionId: invite.transactionId.map { UUID(uuidString: "\($0)") } ?? nil,
                        offline: invite.offline
                    ))
                } else {
                    continue
                }
                allById[idString] = offer
            }
            // Event cue (session 1503): allById holds
            // exactly the surfaced non-dialog offers
            // (busy-auto-declined lures/requests and
            // unknown kinds continued past it), so a new
            // key is a newly surfaced offer. First
            // emission seeds silently.
            if let self {
                let isFirstEmission = !self.hasSeededOfferCueIds
                for offerId in allById.keys
                    where UiSoundEventCuePolicy.effectForNewOffer(
                        isFirstEmission: isFirstEmission,
                        alreadySeen: self.seenOfferCueIds.contains(offerId)
                    ) != nil {
                    UiInteractionCuePlayer.shared.playEffect(
                        .offerReceived,
                        settings: self.voiceStore.soundAudioSettings
                    )
                    break
                }
                self.seenOfferCueIds.formUnion(allById.keys)
                self.hasSeededOfferCueIds = true
            }
            self?.latestCoreOffersById = allById
            self?.latestCoreScriptDialogsById = dialogById
            self?.latestCoreScriptPermissionsByPromptId = scriptPermissionsByPromptId
            if let self {
                let activeLoadUrlOfferIds = Set(loadUrlsByOfferId.keys)
                self.latestCoreLoadUrlOffersByNotificationId = self.latestCoreLoadUrlOffersByNotificationId.filter {
                    activeLoadUrlOfferIds.contains("\($0.value.id)")
                }
            }
            if let newLoadUrlNotifications = socialChatStore?.applyLiveScriptAndUrlOffers(
                scriptPermissions: scriptPermissionSnapshots,
                loadUrls: loadUrlSnapshots,
                nowMs: nowMs
            ) {
                for (notificationId, offerId) in newLoadUrlNotifications {
                    if let coreOffer = loadUrlsByOfferId[offerId] {
                        self?.latestCoreLoadUrlOffersByNotificationId[notificationId] = coreOffer
                    }
                }
            }
            socialChatStore?.applyPendingOffers(offerRows)
            socialChatStore?.applyScriptDialogs(dialogs)
            if let self {
                if !self.hasSeededSpokenScriptDialogIds {
                    self.seenSpokenScriptDialogIds = Set(dialogs.map(\.id))
                    self.hasSeededSpokenScriptDialogIds = true
                } else {
                    for dialog in dialogs where !self.seenSpokenScriptDialogIds.contains(dialog.id) {
                        self.seenSpokenScriptDialogIds.insert(dialog.id)
                        self.spokenReadoutCoordinator.enqueueScriptDialog(dialog)
                    }
                }
            }
            socialChatStore?.syncLiveOffersAndDialogsToNotifications(nowMs: nowMs)
        }

        FlowBridge.collectStateFlow(
            session.filterLog,
            as: [linkpoint_base.FilterLogEntry].self,
            in: flowSubscriptions
        ) { [weak socialChatStore] entries in
            let logEntries: [linkpoint_base.FilterLogEntry] = entries ?? []
            let rows = logEntries.map { entry in
                FilterLogEntryRow(
                    timestampMs: entry.timestampMs,
                    ruleName: entry.ruleName,
                    action: entry.action
                )
            }
            socialChatStore?.applyFilterLog(rows)
        }

        FlowBridge.collectStateFlow(
            session.omnifilterSettings,
            as: linkpoint_base.OmnifilterSettings.self,
            in: flowSubscriptions
        ) { [weak self] settings in
            self?.latestCoreOmnifilterSettings = settings
        }

        // 6. Balance, Transaction History, Agent Names, Inventory, Capabilities StateFlows
        FlowBridge.collectStateFlow(
            session.balance,
            as: NSNumber.self,
            in: flowSubscriptions
        ) { [weak commerceInventoryStore] value in
            commerceInventoryStore?.applyLindenBalance(value?.intValue)
        }

        FlowBridge.collectStateFlow(
            session.transactionHistory.entries,
            as: [linkpoint_base.TransactionHistoryEntry].self,
            in: flowSubscriptions
        ) { [weak self, weak commerceInventoryStore] entries in
            let list: [linkpoint_base.TransactionHistoryEntry] = entries ?? []
            let records = list.enumerated().map { index, entry in
                PaymentTransactionRecord(
                    id: Int64(list.count - index),
                    incoming: entry.incoming,
                    success: entry.success,
                    amount: Int(entry.transaction.amount),
                    transactionType: Int(entry.transaction.transactionType),
                    counterpartId: UUID(uuidString: "\(entry.counterpartId)"),
                    counterpartIsGroup: entry.counterpartIsGroup,
                    itemDescription: entry.transaction.itemDescription,
                    balanceAfter: entry.balanceAfter?.intValue,
                    timestampMs: entry.atEpochMs
                )
            }
            // Event cue (session 1505): a successful
            // non-zero transaction whose content key
            // was not in the seen set is newly
            // recorded money movement. First emission
            // seeds silently (login backlog); one cue
            // per emission, gate/cooldown in player.
            if let self {
                let isFirstEmission =
                    !self.hasSeededPaymentCueKeys
                var cued = false
                var currentKeys: Set<String> = []
                for record in records {
                    let key = "\(record.timestampMs)|"
                        + "\(record.amount)|"
                        + "\(record.transactionType)|"
                        + "\(record.incoming)|"
                        + "\(record.counterpartId?.uuidString ?? "-")|"
                        + "\(record.balanceAfter.map(String.init) ?? "-")"
                    currentKeys.insert(key)
                    if !cued,
                       UiSoundEventCuePolicy
                           .effectForNewPayment(
                               isFirstEmission: isFirstEmission,
                               alreadySeen: self.seenPaymentCueKeys
                                   .contains(key),
                               success: record.success,
                               amount: record.amount
                           ) != nil {
                        UiInteractionCuePlayer.shared
                            .playEffect(
                                .payment,
                                settings: self.voiceStore
                                    .soundAudioSettings
                            )
                        cued = true
                    }
                }
                self.seenPaymentCueKeys
                    .formUnion(currentKeys)
                // Bound the seen set: once it outgrows
                // any plausible history window, keep
                // only keys still in the ledger.
                if self.seenPaymentCueKeys.count > 1024 {
                    self.seenPaymentCueKeys
                        .formIntersection(currentKeys)
                }
                self.hasSeededPaymentCueKeys = true
            }
            commerceInventoryStore?.applyTransactionHistoryRecords(records)
        }

        FlowBridge.collectStateFlow(
            session.nameStore.names,
            as: [linkpoint_base.Uuid: linkpoint_base.AgentName].self,
            in: flowSubscriptions
        ) { [weak self, weak commerceInventoryStore] names in
            let rawMap: [linkpoint_base.Uuid: linkpoint_base.AgentName] = names ?? [:]
            var resolved: [UUID: String] = [:]
            var detailed: [UUID: (displayName: String, username: String?)] = [:]
            resolved.reserveCapacity(rawMap.count)
            detailed.reserveCapacity(rawMap.count)
            for (key, agentName) in rawMap {
                guard let uuid = UUID(uuidString: "\(key)") else { continue }
                let display = agentName.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
                let full = agentName.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
                let dynamicUsername = Self.dynamicStringProperty(
                    agentName as NSObject,
                    keys: ["username", "userName"]
                )?.trimmingCharacters(in: .whitespacesAndNewlines)
                let preferred = (display?.isEmpty == false ? display : nil) ?? full
                let resolvedUsername: String?
                if let dynamicUsername, !dynamicUsername.isEmpty {
                    resolvedUsername = dynamicUsername
                } else if !full.isEmpty {
                    resolvedUsername = full
                } else {
                    resolvedUsername = nil
                }
                if !preferred.isEmpty {
                    resolved[uuid] = preferred
                    detailed[uuid] = (displayName: preferred, username: resolvedUsername)
                }
            }
            self?.cachedAgentNameDetails = detailed
            commerceInventoryStore?.applyKnownAgentNames(resolved)
        }

        FlowBridge.collectStateFlow(
            session.inventory,
            as: linkpoint_base.InventoryState.self,
            in: flowSubscriptions
        ) { [weak self, weak commerceInventoryStore, weak socialChatStore, weak session] inv in
            if let inv, let self {
                commerceInventoryStore?.applyInventorySnapshot(self.inventorySnapshotBridge.convert(inv))
                if socialChatStore?.textModePreferences.noAssetFetch == false {
                    session?.refreshActiveGestureTriggers()
                }
            }
        }

        FlowBridge.collectStateFlow(
            session.wornWearables,
            as: [AnyHashable: Any].self,
            in: flowSubscriptions
        ) { [weak commerceInventoryStore, weak session] rawWorn in
            guard let rawWorn else { return }
            var entries: [InboundWearableEntry] = []
            entries.reserveCapacity(rawWorn.count)
            for (_, value) in rawWorn {
                guard let worn = value as? linkpoint_base.WornWearable,
                      let itemId = UUID(uuidString: "\(worn.itemId)") else {
                    continue
                }
                let assetId = UUID(uuidString: "\(worn.assetId)") ?? WearablesController.nullUUID
                entries.append(InboundWearableEntry(
                    slotCode: Int(worn.slot.id),
                    itemId: itemId,
                    assetId: assetId,
                    name: worn.name
                ))
            }
            commerceInventoryStore?.applyWornWearables(
                entries,
                serial: session?.currentWearableSerial ?? 1
            )
        }

        FlowBridge.collectStateFlow(
            session.activeGestureIds,
            as: Set<linkpoint_base.Uuid>.self,
            in: flowSubscriptions
        ) { [weak commerceInventoryStore] rawIds in
            let ids = Set((rawIds ?? []).compactMap { UUID(uuidString: "\($0)") })
            commerceInventoryStore?.applyActiveGestureIds(ids)
        }

        FlowBridge.collectStateFlow(
            session.activeGestureTriggers,
            as: [linkpoint_base.ActiveGestureTrigger].self,
            in: flowSubscriptions
        ) { [weak socialChatStore] rawTriggers in
            let mapped = (rawTriggers ?? []).compactMap { entry -> LocalChatGestureTrigger? in
                guard let itemId = UUID(uuidString: "\(entry.itemId)") else { return nil }
                return LocalChatGestureTrigger(
                    itemId: itemId,
                    trigger: entry.trigger,
                    replaceWith: entry.replaceWith
                )
            }
            socialChatStore?.applyGestureTriggers(mapped)
        }

        FlowBridge.collectStateFlow(
            session.recentSelfAnimations,
            as: [linkpoint_base.SelfAnimationHistoryEntry].self,
            in: flowSubscriptions
        ) { [weak self, weak commerceInventoryStore] rawEntries in
            let mapped = (rawEntries ?? []).compactMap { entry -> AnimationExplorerHistoryEntry? in
                guard let animId = UUID(uuidString: "\(entry.animationId)") else { return nil }
                let sourceId = entry.sourceObjectId.flatMap { UUID(uuidString: "\($0)") }
                return AnimationExplorerHistoryEntry(
                    animationId: animId,
                    sequenceId: Int(entry.sequenceId),
                    sourceObjectId: AnimationExplorerPolicy.nonZeroUUID(sourceId),
                    startedAtMs: entry.startedAtMs,
                    active: entry.active
                )
            }
            commerceInventoryStore?.applyRecentSelfAnimations(mapped)
            // s1798: airborne posture from the active
            // (currently signaled) self animations --
            // the bridge caller for the s1795 seam.
            // Inactive history rows never count; an
            // empty active set clears both flags.
            let airborne = OwnAvatarAirborneInference.infer(
                activeAnimationIds: mapped
                    .filter(\.active)
                    .map(\.animationId)
            )
            self?.renderingSettingsStore
                .applyOwnAvatarAirborneStatus(
                    isFalling: airborne.isFalling,
                    isJumping: airborne.isJumping
                )
        }

        FlowBridge.collectStateFlow(
            session.capabilities,
            as: [String: String].self,
            in: flowSubscriptions
        ) { [weak lifecycleStore] caps in
            lifecycleStore?.applyCapabilities(caps ?? [:])
        }

        // 7. Camera StateFlows
        FlowBridge.collectStateFlow(
            session.cameraPresetSettings,
            as: linkpoint_base.CameraPresetSettings.self,
            in: flowSubscriptions
        ) { [weak cameraDirectorStore] settings in
            if let settings {
                cameraDirectorStore?.applyCoreCameraPresetSettings(Self.mapCameraPresetSettings(settings))
            }
        }

        FlowBridge.collectStateFlow(
            session.cameraState,
            as: linkpoint_base.CameraState.self,
            in: flowSubscriptions
        ) { [weak self, weak cameraDirectorStore, weak teleportStore] state in
            self?.latestCoreCameraState = state
            self?.updateInWorldAudioListenerPose()
            let mapped = state.map { Self.mapCameraState($0) }
            cameraDirectorStore?.applyCoreCameraState(mapped)
            teleportStore?.applyCameraState(mapped)
        }
    }

    // MARK: - In-World 3D Sound Event Bridging

    /// Bridges Second Life `SoundTrigger` messages into `InWorldAudioEngine`.
    func handleSoundTrigger(
        soundId: UUID,
        objectId: UUID? = nil,
        ownerId: UUID? = nil,
        position: HeadTrackedSpatialAudioPolicy.Vec3,
        gain: Float,
        isAmbient: Bool = false
    ) {
        inWorldAudioEngine.handleEvent(
            .trigger(
                soundId: soundId,
                objectId: objectId ?? UUID(),
                ownerId: ownerId ?? UUID(),
                position: BinauralHrtfMixerPolicy.Vec3(x: position.x, y: position.y, z: position.z),
                gain: gain,
                channel: isAmbient ? .ambient : .sfx
            )
        )
    }

    /// Bridges Second Life `AttachedSound` messages into `InWorldAudioEngine`.
    func handleAttachedSound(
        soundId: UUID,
        objectId: UUID,
        ownerId: UUID? = nil,
        position: HeadTrackedSpatialAudioPolicy.Vec3,
        gain: Float,
        flags: InWorldSoundFlags
    ) {
        let resolvedOwnerId = ownerId ?? session.flatMap {
            resolveCachedObjectOwnerId(objectId: objectId, session: $0)
        }
        inWorldAudioEngine.handleEvent(
            .attached(
                soundId: soundId,
                objectId: objectId,
                ownerId: resolvedOwnerId,
                gain: gain,
                flags: InWorldAudioSoundFlags(rawValue: Int(flags.rawValue)),
                position: BinauralHrtfMixerPolicy.Vec3(x: position.x, y: position.y, z: position.z)
            )
        )
    }

    private func resolveCachedObjectOwnerId(
        objectId: UUID,
        session: ViewerSession
    ) -> UUID? {
        for obj in sceneStore.allObjects() where obj.fullId == objectId {
            if let cachedOwner = commerceInventoryStore.objectPropertiesByLocalId[obj.localId]?.ownerId {
                return cachedOwner
            }
            if obj.isAvatar {
                return objectId
            }
            break
        }
        if let coreId = Uuid.companion.parse(text: objectId.uuidString),
           let props = session.propertiesStore.get(fullId: coreId) {
            return UUID(uuidString: "\(props.ownerId)")
        }
        return nil
    }

    private func resolveCachedSoundMetadata(
        objectId: UUID,
        ownerId: UUID?
    ) -> (ownerName: String?, objectName: String?, isAvatar: Bool) {
        var resolvedIsAvatar = false
        var resolvedObjectName: String?
        var resolvedOwnerId = ownerId
        var resolvedOwnerName: String?

        let knownNames = commerceInventoryStore.knownAgentNames
        for obj in sceneStore.allObjects() where obj.fullId == objectId {
            resolvedIsAvatar = obj.isAvatar
            if let cached = commerceInventoryStore.objectPropertiesByLocalId[obj.localId] {
                resolvedObjectName = ObjectPropertiesMapper.normalizedText(cached.name)
                resolvedOwnerName = ObjectPropertiesMapper.normalizedText(cached.ownerName)
                if resolvedOwnerId == nil {
                    resolvedOwnerId = cached.ownerId
                }
            }
            break
        }

        if let session,
           let coreId = Uuid.companion.parse(text: objectId.uuidString),
           let props = session.propertiesStore.get(fullId: coreId) {
            if resolvedObjectName == nil {
                resolvedObjectName = ObjectPropertiesMapper.normalizedText(props.name)
            }
            if resolvedOwnerId == nil {
                resolvedOwnerId = UUID(uuidString: "\(props.ownerId)")
            }
        }

        if resolvedOwnerName == nil, let resolvedOwnerId {
            resolvedOwnerName = ObjectPropertiesMapper.normalizedText(knownNames[resolvedOwnerId])
        }
        if resolvedOwnerName == nil, let resolvedOwnerId {
            let ownerKey = resolvedOwnerId.uuidString.lowercased()
            if let participant = voiceStore.voiceParticipants.first(where: { $0.id.lowercased() == ownerKey }) {
                resolvedOwnerName = ObjectPropertiesMapper.normalizedText(participant.displayName)
            }
        }
        if resolvedIsAvatar, resolvedObjectName == nil {
            resolvedObjectName = resolvedOwnerName
                ?? ObjectPropertiesMapper.normalizedText(knownNames[objectId])
        }

        return (
            ownerName: resolvedOwnerName,
            objectName: resolvedObjectName,
            isAvatar: resolvedIsAvatar
        )
    }

    /// Bridges Second Life `PreloadSound` messages into `InWorldAudioEngine`.
    func handlePreloadSound(soundId: UUID, objectId: UUID? = nil) {
        _ = objectId
        inWorldAudioEngine.handleEvent(.preload(soundIds: [soundId]))
    }

    /// Plays a non-spatial UI cue through `InWorldAudioEngine`.
    func playInWorldUiCue(soundId: UUID, gain: Float = 1.0) {
        inWorldAudioEngine.handleEvent(.uiCue(soundId: soundId, gain: gain))
    }

    private func currentInWorldAvatarPositionBinaural() -> BinauralHrtfMixerPolicy.Vec3 {
        guard let regionPos = latestCoreRegionInfo?.position, regionPos.size >= 3 else {
            return inWorldAudioEngine.currentListenerPosition
        }
        return BinauralHrtfMixerPolicy.Vec3(
            x: Float(regionPos.get(index: 0)),
            y: Float(regionPos.get(index: 1)),
            z: Float(regionPos.get(index: 2))
        )
    }

    // MARK: - Core-to-Swift Mapping Helpers

    private static func mapVoiceAvailability(_ core: linkpoint_base.VoiceAvailability?) -> VoiceAvailability {
        guard let core else { return .unknown }
        if core is linkpoint_base.VoiceAvailabilityUnknown { return .unknown }
        if core is linkpoint_base.VoiceAvailabilityWebRtc { return .webRTC }
        if let unavailable = core as? linkpoint_base.VoiceAvailabilityUnavailable {
            return .unavailable(reason: unavailable.reason)
        }
        return .unknown
    }

    private static func mapTeleportSessionState(_ core: linkpoint_base.TeleportSessionState) -> TeleportSessionState {
        let phase: TeleportPhase
        switch core.phase {
        case .initiating: phase = .initiating
        case .contacting: phase = .contacting
        case .preparing: phase = .preparing
        case .arriving: phase = .arriving
        case .completed: phase = .completed
        case .failed: phase = .failed
        case .cancelled: phase = .cancelled
        default: phase = .failed
        }
        return TeleportSessionState(
            active: core.active,
            destination: core.destination,
            regionName: core.regionName,
            phase: phase,
            stepPercent: Int(core.stepPercent),
            statusText: core.statusText,
            error: core.error,
            startedAt: Date(timeIntervalSince1970: TimeInterval(core.startedAt) / 1000),
            completedAt: core.completedAt.map { Date(timeIntervalSince1970: TimeInterval(truncating: $0) / 1000) },
            attemptId: 0
        )
    }

    private static func mapRegionInput(_ region: linkpoint_base.RegionInfo) -> MinimapRegionInput {
        var selfPosition: (x: Double, y: Double, z: Double)?
        if let position = region.position, position.size >= 3 {
            selfPosition = (
                x: Double(position.get(index: 0)),
                y: Double(position.get(index: 1)),
                z: Double(position.get(index: 2))
            )
        }
        return MinimapRegionInput(
            regionName: region.name,
            regionHandle: region.handle,
            selfPosition: selfPosition
        )
    }

    private static func mapParcelSnapshot(_ parcel: linkpoint_base.ParcelInfo) -> ParcelSnapshot {
        let obj = parcel as NSObject

        func stringProperty(_ keys: [String]) -> String? {
            for key in keys where obj.responds(to: NSSelectorFromString(key)) {
                if let value = obj.value(forKey: key) as? String {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            return nil
        }

        func intProperty(_ keys: [String]) -> Int? {
            for key in keys where obj.responds(to: NSSelectorFromString(key)) {
                if let number = obj.value(forKey: key) as? NSNumber {
                    return number.intValue
                }
            }
            return nil
        }

        func boolProperty(_ keys: [String]) -> Bool {
            for key in keys where obj.responds(to: NSSelectorFromString(key)) {
                if let number = obj.value(forKey: key) as? NSNumber {
                    return number.boolValue
                }
            }
            return false
        }

        func optionalBoolProperty(_ keys: [String]) -> Bool? {
            for key in keys where obj.responds(to: NSSelectorFromString(key)) {
                if let number = obj.value(forKey: key) as? NSNumber {
                    return number.boolValue
                }
            }
            return nil
        }

        func uuidProperty(_ keys: [String]) -> UUID? {
            for key in keys where obj.responds(to: NSSelectorFromString(key)) {
                guard let raw = obj.value(forKey: key) else { continue }
                let text = String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines)
                if let parsed = UUID(uuidString: text) {
                    return parsed
                }
            }
            return nil
        }

        func uint32Property(_ keys: [String]) -> UInt32? {
            for key in keys where obj.responds(to: NSSelectorFromString(key)) {
                if let number = obj.value(forKey: key) as? NSNumber {
                    return ParcelFlags.fromRawInt64(number.int64Value)
                }
            }
            return nil
        }

        let parcelFlags = uint32Property(["flags", "parcelFlags"])
        return ParcelSnapshot(
            localId: Int(parcel.localId),
            name: stringProperty(["name"]) ?? "",
            descriptionText: stringProperty(["description_", "desc"]) ?? "",
            ownerId: uuidProperty(["ownerId", "ownerID"]),
            groupId: uuidProperty(["groupId", "groupID"]),
            isGroupOwned: boolProperty(["isGroupOwned", "groupOwned"]),
            area: intProperty(["areaSqm", "area"]),
            flags: parcelFlags,
            musicUrl: stringProperty(["musicUrl", "musicURL"]),
            mediaUrl: stringProperty(["mediaUrl", "mediaURL"]),
            obscureMusic: boolProperty(["obscureMusic"]),
            obscureMedia: boolProperty(["obscureMedia"]),
            maxPrims: intProperty(["maxPrims", "simWideMaxPrims"]),
            totalPrims: intProperty(["totalPrims", "simWideTotalPrims"]),
            salePrice: intProperty(["salePrice"]),
            revision: Int64(intProperty(["revision", "parcelPropertiesRevision"]) ?? 0),
            estateOwnerId: uuidProperty(["estateOwnerId", "estateOwnerID"]),
            covenantId: uuidProperty(["covenantId", "covenantID", "estateCovenantId"]),
            covenantText: stringProperty(["covenantText", "estateCovenantText", "covenant"]),
            estateName: stringProperty(["estateName", "estate"]),
            authorizedBuyerId: uuidProperty(["authorizedBuyerId", "authBuyerId", "saleBuyerId", "authorizedBuyerID"]),
            saleIncludesObjects: boolProperty(["saleIncludesObjects", "forSaleObjects", "sellWithObjects"])
                || (((parcelFlags ?? 0) & ParcelFlags.forSaleObjects) != 0),
            seeAvatars: optionalBoolProperty(["seeAvatars", "seeAVs", "allowSeeAvatars", "isSeeAvatars"])
        )
    }

    // MARK: - Runtime Capability Probing (`linkpoint_base` Objective-C interop)

    /// c648: collect `session.recoveryState` if this base build
    /// exposes it, extracting plain snapshots for the shell
    /// mapper. Field access is dynamic for the same reason.
    /// Dynamically probes `ViewerSession.scriptDebugMessages` `StateFlow` so older
    /// XCFramework builds compile cleanly while newer builds stream `CHAT_TYPE_DEBUG_MSG`
    /// and `llOwnerSay` entries into `scriptDebugStore` filtered by `muteStore`.
    private func startScriptDebugCollector(for session: ViewerSession) {
        let sessionObj = session as NSObject
        for key in LinkpointBaseCapabilities.scriptDebugStreamSelectors {
            guard sessionObj.responds(to: NSSelectorFromString(key)) else { continue }
            guard let stateFlow = sessionObj.value(forKey: key) as? Kotlinx_coroutines_coreStateFlow else {
                continue
            }
            FlowBridge.collectStateFlow(
                stateFlow,
                as: NSArray.self,
                in: flowSubscriptions
            ) { [weak self] list in
                guard let self, self.session === session, let list else { return }
                let mapped = list.compactMap { element -> ScriptDebugEntry? in
                    guard let obj = element as? NSObject else { return nil }
                    return Self.projectScriptDebugEntry(obj)
                }
                self.scriptDebugStore.ingest(mapped, muteStore: self.socialChatStore.muteStore)
            }
            break
        }
    }

    private static func projectScriptDebugEntry(_ obj: NSObject) -> ScriptDebugEntry? {
        func field(_ key: String) -> Any? {
            obj.responds(to: NSSelectorFromString(key)) ? obj.value(forKey: key) : nil
        }
        guard let idNum = field("id") as? NSNumber else { return nil }
        let objectIdStr = field("objectId").map { "\($0)" } ?? ""
        let objectId = UUID(uuidString: objectIdStr) ?? UUID()
        let ownerId = field("ownerId").flatMap { UUID(uuidString: "\($0)") }
        let objectName = (field("objectName") as? String) ?? ""
        let message = (field("message") as? String) ?? ""
        let timestampMs = (field("timestampMs") as? NSNumber)?.int64Value
            ?? Int64(Date().timeIntervalSince1970 * 1000)
        let posX = (field("positionX") as? NSNumber)?.floatValue ?? 0
        let posY = (field("positionY") as? NSNumber)?.floatValue ?? 0
        let posZ = (field("positionZ") as? NSNumber)?.floatValue ?? 0
        let coordinates: ScriptDebugCoordinates?
        if posX != 0 || posY != 0 || posZ != 0 {
            coordinates = ScriptDebugCoordinates(positionX: posX, positionY: posY, positionZ: posZ)
        } else {
            coordinates = nil
        }
        let isOwnerSay = (field("isOwnerSay") as? NSNumber)?.boolValue ?? false
        return ScriptDebugEntry(
            id: idNum.int64Value,
            objectId: objectId,
            ownerId: ownerId,
            objectName: objectName,
            message: message,
            timestampMs: timestampMs,
            coordinates: coordinates,
            isOwnerSay: isOwnerSay
        )
    }

    private func fetchScriptResourceSummary(for session: ViewerSession) async -> ScriptInfoSnapshot? {
        let obj = session as NSObject
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        let withParcelSel = NSSelectorFromString("requestScriptResourceSummaryParcelId:completionHandler:")
        if obj.responds(to: withParcelSel) {
            let imp = obj.method(for: withParcelSel)
            typealias SummaryWithParcelIMP = @convention(c) (
                AnyObject,
                Selector,
                AnyObject?,
                @escaping @convention(block) (AnyObject?, Error?) -> Void
            ) -> Void
            let function = unsafeBitCast(imp, to: SummaryWithParcelIMP.self)
            let raw: AnyObject? = await withCheckedContinuation { continuation in
                function(obj, withParcelSel, nil) { result, _ in
                    continuation.resume(returning: result)
                }
            }
            if let summaryObj = raw as? NSObject {
                return Self.projectScriptInfoSnapshot(summaryObj, updatedAtMs: nowMs)
            }
            return nil
        }

        let noArgSel = NSSelectorFromString("requestScriptResourceSummaryWithCompletionHandler:")
        if obj.responds(to: noArgSel) {
            let imp = obj.method(for: noArgSel)
            typealias SummaryNoArgIMP = @convention(c) (
                AnyObject,
                Selector,
                @escaping @convention(block) (AnyObject?, Error?) -> Void
            ) -> Void
            let function = unsafeBitCast(imp, to: SummaryNoArgIMP.self)
            let raw: AnyObject? = await withCheckedContinuation { continuation in
                function(obj, noArgSel) { result, _ in
                    continuation.resume(returning: result)
                }
            }
            if let summaryObj = raw as? NSObject {
                return Self.projectScriptInfoSnapshot(summaryObj, updatedAtMs: nowMs)
            }
            return nil
        }

        return nil
    }

    private static func projectScriptInfoSnapshot(
        _ obj: NSObject,
        updatedAtMs: Int64
    ) -> ScriptInfoSnapshot {
        func field(_ key: String) -> Any? {
            obj.responds(to: NSSelectorFromString(key)) ? obj.value(forKey: key) : nil
        }
        func projectObjects(_ raw: Any?) -> [ScriptResourceObjectItem] {
            guard let array = raw as? NSArray else { return [] }
            return array.compactMap { element -> ScriptResourceObjectItem? in
                guard let item = element as? NSObject else { return nil }
                func itemField(_ key: String) -> Any? {
                    item.responds(to: NSSelectorFromString(key)) ? item.value(forKey: key) : nil
                }
                let id = itemField("id").flatMap { UUID(uuidString: "\($0)") } ?? UUID()
                let name = (itemField("name") as? String) ?? "Object"
                let memoryBytes = (itemField("memoryBytes") as? NSNumber)?.intValue ?? 0
                let urlCount = (itemField("urlCount") as? NSNumber)?.intValue ?? 0
                let location = itemField("location") as? String
                return ScriptResourceObjectItem(
                    id: id,
                    name: name,
                    memoryBytes: memoryBytes,
                    urlCount: urlCount,
                    location: location
                )
            }
        }

        let parcelName = field("parcelName") as? String
        let landAvailable = (field("landResourcesAvailable") as? NSNumber)?.boolValue ?? false
        let parcelBudget = ScriptResourceBudget(
            available: landAvailable,
            usedMemoryBytes: (field("parcelMemoryUsedBytes") as? NSNumber)?.intValue ?? 0,
            availableMemoryBytes: (field("parcelMemoryAvailableBytes") as? NSNumber)?.intValue ?? 0,
            usedUrls: (field("parcelUrlsUsed") as? NSNumber)?.intValue ?? 0,
            availableUrls: (field("parcelUrlsAvailable") as? NSNumber)?.intValue ?? 0,
            objects: projectObjects(field("parcelObjects"))
        )
        let attachmentAvailable = (field("attachmentResourcesAvailable") as? NSNumber)?.boolValue ?? false
        let attachmentBudget = ScriptResourceBudget(
            available: attachmentAvailable,
            usedMemoryBytes: (field("attachmentMemoryUsedBytes") as? NSNumber)?.intValue ?? 0,
            availableMemoryBytes: (field("attachmentMemoryAvailableBytes") as? NSNumber)?.intValue ?? 0,
            usedUrls: (field("attachmentUrlsUsed") as? NSNumber)?.intValue ?? 0,
            availableUrls: (field("attachmentUrlsAvailable") as? NSNumber)?.intValue ?? 0,
            objects: projectObjects(field("attachmentObjects"))
        )
        let errorMessage = field("errorMessage") as? String
        return ScriptInfoSnapshot(
            parcelName: parcelName,
            parcel: parcelBudget,
            attachments: attachmentBudget,
            updatedAtMs: updatedAtMs,
            errorMessage: errorMessage
        )
    }

    private func startBaseRecoveryCollector648(for session: ViewerSession) {
        let obj = session as NSObject
        guard obj.responds(to: NSSelectorFromString("recoveryState")) else { return }
        guard let flow = obj.value(forKey: "recoveryState") as? Kotlinx_coroutines_coreStateFlow else { return }
        FlowBridge.collectStateFlow(
            flow, as: NSObject.self, in: flowSubscriptions
        ) { [weak self] state in
            guard let self, self.session === session, let state,
                  let snapshot = Self.baseRecoverySnapshot648(from: state)
            else { return }
            self.lifecycleStore.applyBaseRecoverySnapshot648(snapshot)
        }
    }

    private static func baseRecoverySnapshot648(
        from state: NSObject
    ) -> SessionRecoveryBaseBridge648.Snapshot? {
        func field(_ key: String) -> Any? {
            state.responds(to: NSSelectorFromString(key))
                ? state.value(forKey: key) : nil
        }
        let phaseName: String
        if let phase = field("phase") as? NSObject,
           let name = phase.value(forKey: "name") as? String {
            phaseName = name
        } else if let phase = field("phase") {
            phaseName = String(describing: phase)
        } else {
            return nil
        }
        return SessionRecoveryBaseBridge648.Snapshot(
            phaseName: phaseName,
            attempts: (field("attempts") as? NSNumber)?.intValue ?? 0,
            maxRetries: (field("maxRetries") as? NSNumber)?.intValue ?? 0,
            isOnline: (field("isOnline") as? NSNumber)?.boolValue ?? true,
            canRetry: (field("canRetry") as? NSNumber)?.boolValue ?? false
        )
    }

    // MARK: - Live SimStats (Low 140) & Circuit Telemetry Collectors (G-567-1)

    /// Dynamically probes `ViewerSession` for reactive `SimStats (Low 140)` and
    /// circuit telemetry flows via `FlowBridge` so older pinned `linkpoint_base`
    /// XCFrameworks continue to compile cleanly while newer builds stream live
    /// simulator FPS, time dilation, ping RTT, and windowed packet loss.
    private func startSimStatsCollectors(for session: ViewerSession) {
        let sessionObj = session as NSObject

        for key in ["simStats", "simStatsPackets", "simStatsFlow", "telemetry"] {
            guard sessionObj.responds(to: NSSelectorFromString(key)) else { continue }
            if let stateFlow = sessionObj.value(forKey: key) as? Kotlinx_coroutines_coreStateFlow {
                FlowBridge.collectStateFlow(
                    stateFlow,
                    as: NSObject.self,
                    in: flowSubscriptions
                ) { [weak self] payload in
                    guard let self, self.session === session, let payload else { return }
                    self.handleCoreSimStatsPayload(payload)
                }
                break
            } else if let sharedFlow = sessionObj.value(forKey: key) as? Kotlinx_coroutines_coreSharedFlow {
                FlowBridge.collectSharedFlow(
                    sharedFlow,
                    as: NSObject.self,
                    in: flowSubscriptions
                ) { [weak self] payload in
                    guard let self, self.session === session else { return }
                    self.handleCoreSimStatsPayload(payload)
                }
                break
            }
        }

        for key in ["circuitStats", "circuitTelemetry", "circuitMetrics"] {
            guard sessionObj.responds(to: NSSelectorFromString(key)) else { continue }
            if let stateFlow = sessionObj.value(forKey: key) as? Kotlinx_coroutines_coreStateFlow {
                FlowBridge.collectStateFlow(
                    stateFlow,
                    as: NSObject.self,
                    in: flowSubscriptions
                ) { [weak self] payload in
                    guard let self, self.session === session, let payload else { return }
                    self.handleCoreCircuitTelemetryPayload(payload)
                }
                break
            } else if let sharedFlow = sessionObj.value(forKey: key) as? Kotlinx_coroutines_coreSharedFlow {
                FlowBridge.collectSharedFlow(
                    sharedFlow,
                    as: NSObject.self,
                    in: flowSubscriptions
                ) { [weak self] payload in
                    guard let self, self.session === session else { return }
                    self.handleCoreCircuitTelemetryPayload(payload)
                }
                break
            }
        }
    }

    private func handleCoreCircuitTelemetryPayload(_ payload: NSObject) {
        let pingRttMs = Self.dynamicInt64Property(payload, keys: ["pingRttMs", "rttMs", "pingMs"])
        let counters = Self.extractCircuitCounters(from: payload)
        renderingSettingsStore.updateCircuitTelemetryMetrics(
            pingRttMs: pingRttMs,
            counters: counters
        )
    }

    private func handleCoreSimStatsPayload(_ payload: NSObject) {
        let regionX = Self.dynamicUInt32Property(payload, keys: ["regionX", "regionOriginX"])
        let regionY = Self.dynamicUInt32Property(payload, keys: ["regionY", "regionOriginY"])
        let regionFlags = Self.dynamicUInt32Property(payload, keys: ["regionFlags"]) ?? 0
        if regionFlags != 0 {
            teleportStore.applyRegionFlags(UInt64(regionFlags))
        }
        let objectCapacity = Self.dynamicUInt32Property(payload, keys: ["objectCapacity"]) ?? 0

        let fallbackCoords = lastObservedRegionHandle.map {
            SimStatsTelemetryCoordinator.regionCoordinates(fromHandle: $0)
        }
        guard let resolvedX = regionX ?? fallbackCoords?.regionX,
              let resolvedY = regionY ?? fallbackCoords?.regionY
        else {
            return
        }

        var statBlocks: [(id: UInt32, value: Double)] = []
        if payload.responds(to: NSSelectorFromString("stats")),
           let rawStats = payload.value(forKey: "stats") as? NSDictionary {
            for (rawKey, rawValue) in rawStats {
                guard let keyNum = rawKey as? NSNumber,
                      let valNum = rawValue as? NSNumber
                else { continue }
                statBlocks.append((id: keyNum.uint32Value, value: valNum.doubleValue))
            }
        } else {
            let directFields: [(UInt32, [String])] = [
                (UInt32(SharedStateSimStatsPolicy.SimStatId.timeDilation), ["timeDilation"]),
                (UInt32(SharedStateSimStatsPolicy.SimStatId.simFps), ["simFps", "fps"]),
                (UInt32(SharedStateSimStatsPolicy.SimStatId.physicsFps), ["physicsFps"]),
                (UInt32(SharedStateSimStatsPolicy.SimStatId.agents), ["activeAgents", "agents"]),
                (UInt32(SharedStateSimStatsPolicy.SimStatId.activeScripts), ["activeScripts"]),
            ]
            for (statId, keys) in directFields {
                if let value = Self.dynamicDoubleProperty(payload, keys: keys) {
                    statBlocks.append((id: statId, value: value))
                }
            }
        }

        let pingRttMs = Self.dynamicInt64Property(payload, keys: ["pingRttMs", "rttMs", "pingMs"])
        let counters = Self.extractCircuitCounters(from: payload)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000.0)
        _ = ingestSimStatsPacket(
            regionWords: [resolvedX, resolvedY, regionFlags, objectCapacity],
            statBlocks: statBlocks,
            declaredStatCount: statBlocks.count,
            pingRttMs: pingRttMs,
            circuitCounters: counters,
            nowMs: nowMs
        )
    }

    private static func extractCircuitCounters(
        from payload: NSObject
    ) -> SharedStateSimStatsPolicy.CircuitCounters? {
        guard let sent = dynamicInt64Property(payload, keys: ["packetsSent", "sent"]),
              let resent = dynamicInt64Property(payload, keys: ["packetsResent", "resent"]),
              let lost = dynamicInt64Property(payload, keys: ["packetsLost", "lost"])
        else {
            return nil
        }
        return SharedStateSimStatsPolicy.CircuitCounters(
            sent: sent,
            resent: resent,
            lost: lost
        )
    }

    private static func dynamicUInt32Property(_ object: NSObject, keys: [String]) -> UInt32? {
        for key in keys where object.responds(to: NSSelectorFromString(key)) {
            if let number = object.value(forKey: key) as? NSNumber {
                return number.uint32Value
            }
        }
        return nil
    }

    private static func dynamicInt64Property(_ object: NSObject, keys: [String]) -> Int64? {
        for key in keys where object.responds(to: NSSelectorFromString(key)) {
            if let number = object.value(forKey: key) as? NSNumber {
                return number.int64Value
            }
        }
        return nil
    }

    private static func dynamicDoubleProperty(_ object: NSObject, keys: [String]) -> Double? {
        for key in keys where object.responds(to: NSSelectorFromString(key)) {
            if let number = object.value(forKey: key) as? NSNumber {
                return number.doubleValue
            }
        }
        return nil
    }

    /// c648: invoke base `retryRecovery()` (Kotlin suspend ->
    /// completion-handler selector) when this base build has
    /// it; false lets the shell fall back to reconnectSession.
    private func retryBaseRecovery648() -> Bool {
        guard let session else { return false }
        let obj = session as NSObject
        let selector = NSSelectorFromString(
            "retryRecoveryWithCompletionHandler:"
        )
        guard obj.responds(to: selector) else { return false }
        let completion: @convention(block) (NSNumber?, Error?) -> Void = { _, _ in }
        obj.perform(selector, with: completion)
        return true
    }

    private nonisolated static let buyObjectAsyncSelectorName =
        "buyObjectAsyncLocalId:saleType:salePrice:categoryId:completionHandler:"
    private nonisolated static let buyObjectSyncSelectorName =
        "buyObjectLocalId:saleType:salePrice:"

    private nonisolated static func sessionSupportsBuyObject(_ session: ViewerSession) -> Bool {
        let obj = session as NSObject
        return obj.responds(to: NSSelectorFromString(buyObjectAsyncSelectorName))
            || obj.responds(to: NSSelectorFromString(buyObjectSyncSelectorName))
    }

    private nonisolated static func invokeBuyObject(
        on session: ViewerSession,
        localId: Int64,
        saleType: Int,
        salePrice: Int,
        categoryId: UUID?
    ) async -> BuyObjectResult {
        let obj = session as NSObject
        let asyncSelector = NSSelectorFromString(buyObjectAsyncSelectorName)
        if obj.responds(to: asyncSelector) {
            let coreCategoryId: AnyObject? = categoryId.flatMap { Uuid.companion.parse(text: $0.uuidString) }
            let imp = obj.method(for: asyncSelector)
            typealias BuyObjectAsyncIMP = @convention(c) (
                AnyObject,
                Selector,
                Int64,
                Int32,
                Int32,
                AnyObject?,
                @escaping @convention(block) (AnyObject?, Error?) -> Void
            ) -> Void
            let function = unsafeBitCast(imp, to: BuyObjectAsyncIMP.self)
            let fallbackFolderId = categoryId ?? UUID()
            return await withCheckedContinuation { continuation in
                let lock = NSLock()
                var resumed = false
                let finish: (BuyObjectResult) -> Void = { outcome in
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume(returning: outcome)
                }
                let completion: @convention(block) (AnyObject?, Error?) -> Void = { rawResult, error in
                    if let error {
                        finish(.invalidSale(reason: error.localizedDescription))
                        return
                    }
                    if let boolNumber = rawResult as? NSNumber, !boolNumber.boolValue {
                        finish(.invalidSale(reason: "Object purchase could not be completed."))
                        return
                    }
                    if let resultObj = rawResult as? NSObject {
                        if resultObj.responds(to: NSSelectorFromString("reason")),
                           let reason = resultObj.value(forKey: "reason") as? String,
                           !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            finish(.invalidSale(reason: reason))
                            return
                        }
                        if resultObj.responds(to: NSSelectorFromString("balance")),
                           resultObj.responds(to: NSSelectorFromString("price")),
                           let balanceNum = resultObj.value(forKey: "balance") as? NSNumber,
                           let priceNum = resultObj.value(forKey: "price") as? NSNumber {
                            finish(.insufficientBalance(balance: balanceNum.intValue, price: priceNum.intValue))
                            return
                        }
                        if resultObj.responds(to: NSSelectorFromString("destinationFolderId")),
                           let rawFolder = resultObj.value(forKey: "destinationFolderId"),
                           let parsedFolder = UUID(uuidString: String(describing: rawFolder)) {
                            finish(.sent(destinationFolderId: parsedFolder, notice: nil))
                            return
                        }
                    }
                    finish(.sent(destinationFolderId: fallbackFolderId, notice: nil))
                }
                function(obj, asyncSelector, localId, Int32(saleType), Int32(salePrice), coreCategoryId, completion)
            }
        }

        let syncSelector = NSSelectorFromString(buyObjectSyncSelectorName)
        if obj.responds(to: syncSelector) {
            let imp = obj.method(for: syncSelector)
            var returnsBool = false
            if let method = class_getInstanceMethod(type(of: obj), syncSelector) {
                var returnTypeBuffer = [CChar](repeating: 0, count: 16)
                method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
                let encoding = String(cString: returnTypeBuffer)
                returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
            }
            if returnsBool {
                typealias BuyObjectSyncBoolIMP = @convention(c) (AnyObject, Selector, Int64, Int32, Int32) -> ObjCBool
                let function = unsafeBitCast(imp, to: BuyObjectSyncBoolIMP.self)
                let ok = function(obj, syncSelector, localId, Int32(saleType), Int32(salePrice)).boolValue
                guard ok else {
                    return .invalidSale(reason: "Object purchase could not be sent.")
                }
            } else {
                typealias BuyObjectSyncVoidIMP = @convention(c) (AnyObject, Selector, Int64, Int32, Int32) -> Void
                let function = unsafeBitCast(imp, to: BuyObjectSyncVoidIMP.self)
                function(obj, syncSelector, localId, Int32(saleType), Int32(salePrice))
            }
            return .sent(destinationFolderId: categoryId ?? UUID(), notice: nil)
        }

        return .invalidSale(reason: PendingBaseObjectCommerceGateway.pendingBaseNotice)
    }

    private nonisolated static func invokeSingleLocalIdBoolSelector(
        on session: ViewerSession,
        selectorName: String,
        localId: Int64
    ) -> Bool {
        let obj = session as NSObject
        let selector = NSSelectorFromString(selectorName)
        guard obj.responds(to: selector) else { return false }
        let imp = obj.method(for: selector)
        typealias SingleLocalIdBoolIMP = @convention(c) (AnyObject, Selector, Int64) -> ObjCBool
        let function = unsafeBitCast(imp, to: SingleLocalIdBoolIMP.self)
        return function(obj, selector, localId).boolValue
    }

    private nonisolated static func invokeUserReport(
        on session: ViewerSession,
        submission: AbuseReportSubmission
    ) async -> AbuseReportSubmissionResult {
        let obj = session as NSObject
        let categoryCode = Int32(submission.category.protocolCode)
        let abuserUuid: AnyObject? = submission.abuserId.flatMap { Uuid.companion.parse(text: $0.uuidString) }
        let objectUuid: AnyObject? = submission.objectId.flatMap { Uuid.companion.parse(text: $0.uuidString) }
        let screenshotUuid: AnyObject? = submission.screenshotAssetId.flatMap { Uuid.companion.parse(text: $0.uuidString) }
        let posX = Float(submission.coordinates.x)
        let posY = Float(submission.coordinates.y)
        let posZ = Float(submission.coordinates.z)
        let regionNS = submission.regionName as NSString
        let summaryNS = submission.summary as NSString
        let detailsNS = submission.details as NSString

        let fullPositionAsyncSelector = NSSelectorFromString(
            "sendUserReportCategory:abuserId:objectId:positionX:positionY:positionZ:summary:details:screenshotId:completionHandler:"
        )
        if obj.responds(to: fullPositionAsyncSelector) {
            let imp = obj.method(for: fullPositionAsyncSelector)
            typealias UserReportPosAsyncIMP = @convention(c) (
                AnyObject,
                Selector,
                Int32,
                AnyObject?,
                AnyObject?,
                Float,
                Float,
                Float,
                NSString,
                NSString,
                AnyObject?,
                @escaping @convention(block) (AnyObject?, Error?) -> Void
            ) -> Void
            let function = unsafeBitCast(imp, to: UserReportPosAsyncIMP.self)
            return await awaitUserReportAsyncResult { completion in
                function(
                    obj,
                    fullPositionAsyncSelector,
                    categoryCode,
                    abuserUuid,
                    objectUuid,
                    posX,
                    posY,
                    posZ,
                    summaryNS,
                    detailsNS,
                    screenshotUuid,
                    completion
                )
            }
        }

        let regionPositionAsyncSelector = NSSelectorFromString(
            "sendUserReportCategory:abuserId:objectId:regionName:positionX:positionY:positionZ:summary:details:screenshotId:completionHandler:"
        )
        if obj.responds(to: regionPositionAsyncSelector) {
            let imp = obj.method(for: regionPositionAsyncSelector)
            typealias UserReportRegionAsyncIMP = @convention(c) (
                AnyObject,
                Selector,
                Int32,
                AnyObject?,
                AnyObject?,
                NSString,
                Float,
                Float,
                Float,
                NSString,
                NSString,
                AnyObject?,
                @escaping @convention(block) (AnyObject?, Error?) -> Void
            ) -> Void
            let function = unsafeBitCast(imp, to: UserReportRegionAsyncIMP.self)
            return await awaitUserReportAsyncResult { completion in
                function(
                    obj,
                    regionPositionAsyncSelector,
                    categoryCode,
                    abuserUuid,
                    objectUuid,
                    regionNS,
                    posX,
                    posY,
                    posZ,
                    summaryNS,
                    detailsNS,
                    screenshotUuid,
                    completion
                )
            }
        }

        let compactAsyncSelector = NSSelectorFromString(
            "submitUserReportCategory:abuserId:objectId:summary:details:screenshotId:completionHandler:"
        )
        if obj.responds(to: compactAsyncSelector) {
            let imp = obj.method(for: compactAsyncSelector)
            typealias UserReportCompactAsyncIMP = @convention(c) (
                AnyObject,
                Selector,
                Int32,
                AnyObject?,
                AnyObject?,
                NSString,
                NSString,
                AnyObject?,
                @escaping @convention(block) (AnyObject?, Error?) -> Void
            ) -> Void
            let function = unsafeBitCast(imp, to: UserReportCompactAsyncIMP.self)
            return await awaitUserReportAsyncResult { completion in
                function(
                    obj,
                    compactAsyncSelector,
                    categoryCode,
                    abuserUuid,
                    objectUuid,
                    summaryNS,
                    detailsNS,
                    screenshotUuid,
                    completion
                )
            }
        }

        for syncSelectorName in [
            "sendUserReportCategory:abuserId:objectId:summary:details:screenshotId:",
            "userReportCategory:abuserId:objectId:summary:details:screenshotId:",
        ] {
            let syncSelector = NSSelectorFromString(syncSelectorName)
            guard obj.responds(to: syncSelector) else { continue }
            let imp = obj.method(for: syncSelector)
            var returnsBool = false
            if let method = class_getInstanceMethod(type(of: obj), syncSelector) {
                var returnTypeBuffer = [CChar](repeating: 0, count: 16)
                method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
                let encoding = String(cString: returnTypeBuffer)
                returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
            }
            if returnsBool {
                typealias UserReportSyncBoolIMP = @convention(c) (
                    AnyObject,
                    Selector,
                    Int32,
                    AnyObject?,
                    AnyObject?,
                    NSString,
                    NSString,
                    AnyObject?
                ) -> ObjCBool
                let function = unsafeBitCast(imp, to: UserReportSyncBoolIMP.self)
                let ok = function(
                    obj,
                    syncSelector,
                    categoryCode,
                    abuserUuid,
                    objectUuid,
                    summaryNS,
                    detailsNS,
                    screenshotUuid
                ).boolValue
                return ok
                    ? .submitted(message: AbuseReportValidator.submittedConfirmation)
                    : .failed(reason: "The simulator rejected or failed to dispatch the abuse report.")
            } else {
                typealias UserReportSyncVoidIMP = @convention(c) (
                    AnyObject,
                    Selector,
                    Int32,
                    AnyObject?,
                    AnyObject?,
                    NSString,
                    NSString,
                    AnyObject?
                ) -> Void
                let function = unsafeBitCast(imp, to: UserReportSyncVoidIMP.self)
                function(
                    obj,
                    syncSelector,
                    categoryCode,
                    abuserUuid,
                    objectUuid,
                    summaryNS,
                    detailsNS,
                    screenshotUuid
                )
                return .submitted(message: AbuseReportValidator.submittedConfirmation)
            }
        }

        return .unsupported(reason: AbuseReportValidator.unsupportedNotice)
    }

    private nonisolated static func awaitUserReportAsyncResult(
        invoke: (@escaping @convention(block) (AnyObject?, Error?) -> Void) -> Void
    ) async -> AbuseReportSubmissionResult {
        await withCheckedContinuation { continuation in
            let lock = NSLock()
            var resumed = false
            let finish: (AbuseReportSubmissionResult) -> Void = { outcome in
                lock.lock()
                defer { lock.unlock() }
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: outcome)
            }
            let completion: @convention(block) (AnyObject?, Error?) -> Void = { rawResult, error in
                if let error {
                    finish(.failed(reason: error.localizedDescription))
                    return
                }
                if let boolNumber = rawResult as? NSNumber, !boolNumber.boolValue {
                    finish(.failed(reason: "The simulator rejected or failed to dispatch the abuse report."))
                    return
                }
                if let resultObj = rawResult as? NSObject,
                   resultObj.responds(to: NSSelectorFromString("reason")),
                   let reason = resultObj.value(forKey: "reason") as? String,
                   !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    finish(.failed(reason: reason))
                    return
                }
                finish(.submitted(message: AbuseReportValidator.submittedConfirmation))
            }
            invoke(completion)
        }
    }

    // MARK: - Dynamic Task Inventory & LSL Script Bridge Dispatch

    private static func invokeRemoveTaskInventoryItem(
        on session: ViewerSession,
        localId: Int64,
        itemUuid: AnyObject
    ) async -> Bool {
        let obj = session as NSObject
        let asyncSelector = NSSelectorFromString("removeTaskInventoryItemAsyncLocalId:itemId:completionHandler:")
        if obj.responds(to: asyncSelector) {
            let imp = obj.method(for: asyncSelector)
            typealias RemoveAsyncIMP = @convention(c) (
                AnyObject,
                Selector,
                Int64,
                AnyObject,
                @escaping @convention(block) (AnyObject?, Error?) -> Void
            ) -> Void
            let function = unsafeBitCast(imp, to: RemoveAsyncIMP.self)
            return await withCheckedContinuation { continuation in
                let lock = NSLock()
                var resumed = false
                let finish: (Bool) -> Void = { ok in
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume(returning: ok)
                }
                let completion: @convention(block) (AnyObject?, Error?) -> Void = { rawResult, error in
                    if error != nil {
                        finish(false)
                        return
                    }
                    if let boolNumber = rawResult as? NSNumber {
                        finish(boolNumber.boolValue)
                        return
                    }
                    finish(true)
                }
                function(obj, asyncSelector, localId, itemUuid, completion)
            }
        }

        for selectorName in [
            "removeTaskInventoryItemLocalId:itemId:",
            "removeTaskInventoryLocalId:itemId:",
        ] {
            let selector = NSSelectorFromString(selectorName)
            guard obj.responds(to: selector) else { continue }
            let imp = obj.method(for: selector)
            var returnsBool = false
            if let method = class_getInstanceMethod(type(of: obj), selector) {
                var returnTypeBuffer = [CChar](repeating: 0, count: 16)
                method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
                let encoding = String(cString: returnTypeBuffer)
                returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
            }
            if returnsBool {
                typealias RemoveSyncBoolIMP = @convention(c) (AnyObject, Selector, Int64, AnyObject) -> ObjCBool
                let function = unsafeBitCast(imp, to: RemoveSyncBoolIMP.self)
                return function(obj, selector, localId, itemUuid).boolValue
            } else {
                typealias RemoveSyncVoidIMP = @convention(c) (AnyObject, Selector, Int64, AnyObject) -> Void
                let function = unsafeBitCast(imp, to: RemoveSyncVoidIMP.self)
                function(obj, selector, localId, itemUuid)
                return true
            }
        }
        return false
    }

    private static func invokeInsertTaskInventoryItem(
        on session: ViewerSession,
        localId: Int64,
        itemUuid: AnyObject
    ) -> Bool {
        let obj = session as NSObject
        for selectorName in [
            "insertTaskInventoryItemLocalId:itemId:",
            "copyInventoryToTaskLocalId:itemId:",
            "updateTaskInventoryLocalId:itemId:",
        ] {
            let selector = NSSelectorFromString(selectorName)
            guard obj.responds(to: selector) else { continue }
            let imp = obj.method(for: selector)
            var returnsBool = false
            if let method = class_getInstanceMethod(type(of: obj), selector) {
                var returnTypeBuffer = [CChar](repeating: 0, count: 16)
                method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
                let encoding = String(cString: returnTypeBuffer)
                returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
            }
            if returnsBool {
                typealias InsertBoolIMP = @convention(c) (AnyObject, Selector, Int64, AnyObject) -> ObjCBool
                let function = unsafeBitCast(imp, to: InsertBoolIMP.self)
                return function(obj, selector, localId, itemUuid).boolValue
            } else {
                typealias InsertVoidIMP = @convention(c) (AnyObject, Selector, Int64, AnyObject) -> Void
                let function = unsafeBitCast(imp, to: InsertVoidIMP.self)
                function(obj, selector, localId, itemUuid)
                return true
            }
        }
        return false
    }

    private static func invokeUpdateInventoryItem(
        on session: ViewerSession,
        itemId: AnyObject,
        name: String,
        description: String,
        completion: @escaping (Error?) -> Void
    ) -> Bool {
        let obj = session as NSObject
        let nsName = name as NSString
        let nsDescription = description as NSString

        let asyncSelector = NSSelectorFromString(
            "updateInventoryItemItemId:name:description:completionHandler:"
        )
        if obj.responds(to: asyncSelector) {
            let imp = obj.method(for: asyncSelector)
            typealias AsyncBlock = @convention(block) (NSError?) -> Void
            typealias UpdateAsyncIMP = @convention(c) (
                AnyObject,
                Selector,
                AnyObject,
                NSString,
                NSString,
                @escaping AsyncBlock
            ) -> Void
            let function = unsafeBitCast(imp, to: UpdateAsyncIMP.self)
            function(obj, asyncSelector, itemId, nsName, nsDescription) { error in
                completion(error)
            }
            return true
        }

        let syncSelector = NSSelectorFromString("updateInventoryItemItemId:name:description:")
        if obj.responds(to: syncSelector) {
            let imp = obj.method(for: syncSelector)
            typealias UpdateSyncIMP = @convention(c) (
                AnyObject,
                Selector,
                AnyObject,
                NSString,
                NSString
            ) -> Void
            let function = unsafeBitCast(imp, to: UpdateSyncIMP.self)
            function(obj, syncSelector, itemId, nsName, nsDescription)
            completion(nil)
            return true
        }

        return false
    }

    private static func invokeCopyInventoryItem(
        on session: ViewerSession,
        itemId: AnyObject,
        targetFolderId: AnyObject,
        newName: String,
        oldAgentId: AnyObject?
    ) -> Bool {
        let obj = session as NSObject
        let nsName = newName as NSString

        for selectorName in [
            "copyInventoryItemItemId:targetFolderId:newName:",
            "copyInventoryItemItemId:newFolderId:newName:",
        ] {
            let selector = NSSelectorFromString(selectorName)
            guard obj.responds(to: selector) else { continue }
            let imp = obj.method(for: selector)
            var returnsBool = false
            if let method = class_getInstanceMethod(type(of: obj), selector) {
                var returnTypeBuffer = [CChar](repeating: 0, count: 16)
                method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
                let encoding = String(cString: returnTypeBuffer)
                returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
            }
            if returnsBool {
                typealias Copy3BoolIMP = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, NSString) -> ObjCBool
                let function = unsafeBitCast(imp, to: Copy3BoolIMP.self)
                return function(obj, selector, itemId, targetFolderId, nsName).boolValue
            } else {
                typealias Copy3VoidIMP = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, NSString) -> Void
                let function = unsafeBitCast(imp, to: Copy3VoidIMP.self)
                function(obj, selector, itemId, targetFolderId, nsName)
                return true
            }
        }

        if let oldAgentId {
            let fourArgCandidates: [(String, AnyObject, AnyObject)] = [
                ("copyInventoryItemItemId:oldAgentId:targetFolderId:newName:", itemId, oldAgentId),
                ("copyInventoryItemItemId:oldAgentId:newFolderId:newName:", itemId, oldAgentId),
                ("copyInventoryItemOldAgentId:itemId:targetFolderId:newName:", oldAgentId, itemId),
                ("copyInventoryItemOldAgentId:itemId:newFolderId:newName:", oldAgentId, itemId),
            ]
            for (selectorName, firstArg, secondArg) in fourArgCandidates {
                let selector = NSSelectorFromString(selectorName)
                guard obj.responds(to: selector) else { continue }
                let imp = obj.method(for: selector)
                var returnsBool = false
                if let method = class_getInstanceMethod(type(of: obj), selector) {
                    var returnTypeBuffer = [CChar](repeating: 0, count: 16)
                    method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
                    let encoding = String(cString: returnTypeBuffer)
                    returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
                }
                if returnsBool {
                    typealias Copy4BoolIMP = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, AnyObject, NSString) -> ObjCBool
                    let function = unsafeBitCast(imp, to: Copy4BoolIMP.self)
                    return function(obj, selector, firstArg, secondArg, targetFolderId, nsName).boolValue
                } else {
                    typealias Copy4VoidIMP = @convention(c) (AnyObject, Selector, AnyObject, AnyObject, AnyObject, NSString) -> Void
                    let function = unsafeBitCast(imp, to: Copy4VoidIMP.self)
                    function(obj, selector, firstArg, secondArg, targetFolderId, nsName)
                    return true
                }
            }
        }
        return false
    }

    private static func invokeCopyInventoryFromNotecard(
        on session: ViewerSession,
        notecardItemId: AnyObject,
        objectId: AnyObject,
        itemId: AnyObject,
        targetFolderId: AnyObject,
        agentId: UUID?,
        rawNotecardItemId: UUID,
        rawObjectId: UUID,
        rawItemId: UUID,
        rawTargetFolderId: UUID
    ) -> Bool {
        let obj = session as NSObject

        let fourArgCandidates: [(String, AnyObject, AnyObject, AnyObject, AnyObject)] = [
            (
                "copyInventoryFromNotecardNotecardItemId:objectId:itemId:folderId:",
                notecardItemId, objectId, itemId, targetFolderId
            ),
            (
                "copyInventoryFromNotecardNotecardItemId:objectId:itemId:targetFolderId:",
                notecardItemId, objectId, itemId, targetFolderId
            ),
            (
                "copyInventoryFromNotecardObjectId:notecardItemId:itemId:folderId:",
                objectId, notecardItemId, itemId, targetFolderId
            ),
            (
                "copyInventoryFromNotecardObjectId:notecardItemId:itemId:targetFolderId:",
                objectId, notecardItemId, itemId, targetFolderId
            ),
            (
                "copyInventoryFromNotecardItemId:notecardItemId:objectId:folderId:",
                itemId, notecardItemId, objectId, targetFolderId
            ),
        ]

        for (selectorName, arg1, arg2, arg3, arg4) in fourArgCandidates {
            let selector = NSSelectorFromString(selectorName)
            guard obj.responds(to: selector) else { continue }
            let imp = obj.method(for: selector)
            var returnsBool = false
            if let method = class_getInstanceMethod(type(of: obj), selector) {
                var returnTypeBuffer = [CChar](repeating: 0, count: 16)
                method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
                let encoding = String(cString: returnTypeBuffer)
                returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
            }
            if returnsBool {
                typealias CopyNotecardBoolIMP = @convention(c) (
                    AnyObject, Selector, AnyObject, AnyObject, AnyObject, AnyObject
                ) -> ObjCBool
                let function = unsafeBitCast(imp, to: CopyNotecardBoolIMP.self)
                return function(obj, selector, arg1, arg2, arg3, arg4).boolValue
            } else {
                typealias CopyNotecardVoidIMP = @convention(c) (
                    AnyObject, Selector, AnyObject, AnyObject, AnyObject, AnyObject
                ) -> Void
                let function = unsafeBitCast(imp, to: CopyNotecardVoidIMP.self)
                function(obj, selector, arg1, arg2, arg3, arg4)
                return true
            }
        }

        // Fallback: probe raw UDP dispatch selector if exposed by linkpoint_base.
        let rawUdpSelector = NSSelectorFromString("sendRawUdpMessageId:body:reliable:zerocoded:")
        if obj.responds(to: rawUdpSelector), let agentId {
            let packet = InventoryStreaming.copyInventoryFromNotecardMessage(
                agentId: agentId,
                sessionId: InventoryStreaming.nullUuid,
                notecardItemId: rawNotecardItemId,
                objectId: rawObjectId,
                items: [(itemId: rawItemId, folderId: rawTargetFolderId)]
            )
            guard packet.id == InventoryStreaming.copyInventoryFromNotecardId else {
                return false
            }
            let imp = obj.method(for: rawUdpSelector)
            typealias SendRawUdpIMP = @convention(c) (
                AnyObject, Selector, UInt32, NSData, ObjCBool, ObjCBool
            ) -> ObjCBool
            let function = unsafeBitCast(imp, to: SendRawUdpIMP.self)
            assert(packet.id == InventoryStreaming.copyInventoryFromNotecardId)
            return function(
                obj,
                rawUdpSelector,
                InventoryStreaming.copyInventoryFromNotecardId,
                packet.body as NSData,
                ObjCBool(true), // reliable (template)
                ObjCBool(true) // zerocoded (template)
            ).boolValue
        }

        return false
    }

    private static func sendRawUdpPacket(
        on session: ViewerSession,
        messageId: UInt32,
        body: Data
    ) -> Bool {
        let obj = session as NSObject
        let rawUdpSelector = NSSelectorFromString("sendRawUdpMessageId:body:reliable:zerocoded:")
        guard obj.responds(to: rawUdpSelector) else {
            return false
        }
        let imp = obj.method(for: rawUdpSelector)
        typealias SendRawUdpIMP = @convention(c) (
            AnyObject, Selector, UInt32, NSData, ObjCBool, ObjCBool
        ) -> ObjCBool
        let function = unsafeBitCast(imp, to: SendRawUdpIMP.self)
        return function(
            obj,
            rawUdpSelector,
            messageId,
            body as NSData,
            ObjCBool(true),
            ObjCBool(true)
        ).boolValue
    }

    private static func invokeCreateTaskScript(
        on session: ViewerSession,
        localId: Int64,
        name: String,
        source: String,
        running: Bool,
        mono: Bool
    ) async -> Bool {
        let obj = session as NSObject
        let asyncSelector = NSSelectorFromString("rezScriptAsyncLocalId:name:source:running:mono:completionHandler:")
        if obj.responds(to: asyncSelector) {
            let imp = obj.method(for: asyncSelector)
            typealias RezScriptAsyncIMP = @convention(c) (
                AnyObject,
                Selector,
                Int64,
                NSString,
                NSString,
                ObjCBool,
                ObjCBool,
                @escaping @convention(block) (AnyObject?, Error?) -> Void
            ) -> Void
            let function = unsafeBitCast(imp, to: RezScriptAsyncIMP.self)
            return await withCheckedContinuation { continuation in
                let lock = NSLock()
                var resumed = false
                let finish: (Bool) -> Void = { ok in
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume(returning: ok)
                }
                let completion: @convention(block) (AnyObject?, Error?) -> Void = { rawResult, error in
                    if error != nil {
                        finish(false)
                        return
                    }
                    if let boolNumber = rawResult as? NSNumber {
                        finish(boolNumber.boolValue)
                        return
                    }
                    finish(true)
                }
                function(
                    obj,
                    asyncSelector,
                    localId,
                    name as NSString,
                    source as NSString,
                    ObjCBool(running),
                    ObjCBool(mono),
                    completion
                )
            }
        }

        let syncSelector = NSSelectorFromString("rezScriptLocalId:name:source:running:mono:")
        if obj.responds(to: syncSelector) {
            let imp = obj.method(for: syncSelector)
            typealias RezScriptSyncIMP = @convention(c) (
                AnyObject,
                Selector,
                Int64,
                NSString,
                NSString,
                ObjCBool,
                ObjCBool
            ) -> ObjCBool
            let function = unsafeBitCast(imp, to: RezScriptSyncIMP.self)
            return function(
                obj,
                syncSelector,
                localId,
                name as NSString,
                source as NSString,
                ObjCBool(running),
                ObjCBool(mono)
            ).boolValue
        }
        return false
    }

    private func fetchScriptSourceFromBridge(
        target: LSLEditorTarget,
        notecardSession: URLSession
    ) async throws -> String {
        guard session != nil else {
            throw InventoryBridgeError.noSession
        }
        guard let assetId = target.assetId else {
            return LSLEditorRules.defaultNewScriptSource
        }
        guard let capUrl = commerceInventoryStore.viewerAssetCapUrl else {
            throw InventoryBridgeError.noViewerAssetCap
        }
        let policy = lifecycleStore.endpointSecurityPolicy
        _ = notecardSession
        return try await NotecardFetchSession.fetchScriptSource(
            assetId: assetId,
            viewerAssetCapUrl: capUrl,
            policy: policy
        )
    }

    private static func invokeSaveCompileScript(
        on session: ViewerSession,
        target: LSLEditorTarget,
        source: String,
        running: Bool,
        mono: Bool
    ) async -> LSLCompileResult {
        guard let itemUuid = Uuid.companion.parse(text: target.itemId.uuidString) else {
            return .failed("Invalid script identifier.")
        }
        let obj = session as NSObject
        switch target {
        case .objectScript(let localId, _, _, _):
            for selectorName in [
                "updateScriptTaskLocalId:itemId:source:running:mono:completionHandler:",
                "saveScriptTaskLocalId:itemId:source:running:mono:completionHandler:",
            ] {
                let selector = NSSelectorFromString(selectorName)
                guard obj.responds(to: selector) else { continue }
                let imp = obj.method(for: selector)
                typealias SaveTaskScriptIMP = @convention(c) (
                    AnyObject,
                    Selector,
                    Int64,
                    AnyObject,
                    NSString,
                    ObjCBool,
                    ObjCBool,
                    @escaping @convention(block) (AnyObject?, Error?) -> Void
                ) -> Void
                let function = unsafeBitCast(imp, to: SaveTaskScriptIMP.self)
                return await withCheckedContinuation { continuation in
                    let lock = NSLock()
                    var resumed = false
                    let finish: (LSLCompileResult) -> Void = { result in
                        lock.lock()
                        defer { lock.unlock() }
                        guard !resumed else { return }
                        resumed = true
                        continuation.resume(returning: result)
                    }
                    let completion: @convention(block) (AnyObject?, Error?) -> Void = { rawResult, error in
                        finish(Self.decodeCompileResult(rawResult: rawResult, error: error, running: running, mono: mono))
                    }
                    function(obj, selector, localId, itemUuid, source as NSString, ObjCBool(running), ObjCBool(mono), completion)
                }
            }
        case .inventoryScript:
            for selectorName in [
                "updateScriptAgentItemId:source:mono:completionHandler:",
                "saveScriptAgentItemId:source:mono:completionHandler:",
            ] {
                let selector = NSSelectorFromString(selectorName)
                guard obj.responds(to: selector) else { continue }
                let imp = obj.method(for: selector)
                typealias SaveAgentScriptIMP = @convention(c) (
                    AnyObject,
                    Selector,
                    AnyObject,
                    NSString,
                    ObjCBool,
                    @escaping @convention(block) (AnyObject?, Error?) -> Void
                ) -> Void
                let function = unsafeBitCast(imp, to: SaveAgentScriptIMP.self)
                return await withCheckedContinuation { continuation in
                    let lock = NSLock()
                    var resumed = false
                    let finish: (LSLCompileResult) -> Void = { result in
                        lock.lock()
                        defer { lock.unlock() }
                        guard !resumed else { return }
                        resumed = true
                        continuation.resume(returning: result)
                    }
                    let completion: @convention(block) (AnyObject?, Error?) -> Void = { rawResult, error in
                        finish(Self.decodeCompileResult(rawResult: rawResult, error: error, running: running, mono: mono))
                    }
                    function(obj, selector, itemUuid, source as NSString, ObjCBool(mono), completion)
                }
            }
        }
        return .unavailable("Save & Compile is not available in this build yet.")
    }

    private static func decodeCompileResult(
        rawResult: AnyObject?,
        error: Error?,
        running: Bool,
        mono: Bool
    ) -> LSLCompileResult {
        if let error {
            return .failed(error.localizedDescription)
        }
        if let resultObj = rawResult as? NSObject {
            let compiled = Self.dynamicBoolProperty(resultObj, keys: ["compiled", "success", "ok"]) ?? true
            var lines: [String] = []
            for key in ["errors", "compileErrors", "messages"] {
                if resultObj.responds(to: NSSelectorFromString(key)),
                   let array = resultObj.value(forKey: key) as? [Any] {
                    lines.append(contentsOf: array.map { String(describing: $0) })
                }
            }
            if lines.isEmpty, let msg = Self.dynamicStringProperty(resultObj, keys: ["message", "error", "reason"]) {
                lines.append(msg)
            }
            if !compiled {
                return .compileErrors(logLines: lines.isEmpty ? ["Script compilation failed."] : lines)
            }
            let effectiveRunning = Self.dynamicBoolProperty(resultObj, keys: ["running"]) ?? running
            let effectiveMono = Self.dynamicBoolProperty(resultObj, keys: ["mono"]) ?? mono
            return .succeeded(
                logLines: lines.isEmpty ? ["Compile successful."] : lines,
                running: effectiveRunning,
                mono: effectiveMono
            )
        }
        if let boolNum = rawResult as? NSNumber, !boolNum.boolValue {
            return .compileErrors(logLines: ["Script compilation failed."])
        }
        return .succeeded(logLines: ["Compile successful."], running: running, mono: mono)
    }

    private static func invokeSetScriptRunning(
        on session: ViewerSession,
        localId: Int64,
        itemUuid: AnyObject,
        running: Bool
    ) -> Bool {
        let obj = session as NSObject
        let selector = NSSelectorFromString("setScriptRunningLocalId:itemId:running:")
        guard obj.responds(to: selector) else { return false }
        let imp = obj.method(for: selector)
        var returnsBool = false
        if let method = class_getInstanceMethod(type(of: obj), selector) {
            var returnTypeBuffer = [CChar](repeating: 0, count: 16)
            method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
            let encoding = String(cString: returnTypeBuffer)
            returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
        }
        if returnsBool {
            typealias SetRunningBoolIMP = @convention(c) (AnyObject, Selector, Int64, AnyObject, ObjCBool) -> ObjCBool
            let function = unsafeBitCast(imp, to: SetRunningBoolIMP.self)
            return function(obj, selector, localId, itemUuid, ObjCBool(running)).boolValue
        } else {
            typealias SetRunningVoidIMP = @convention(c) (AnyObject, Selector, Int64, AnyObject, ObjCBool) -> Void
            let function = unsafeBitCast(imp, to: SetRunningVoidIMP.self)
            function(obj, selector, localId, itemUuid, ObjCBool(running))
            return true
        }
    }

    private static func invokeResetScript(
        on session: ViewerSession,
        localId: Int64,
        itemUuid: AnyObject
    ) -> Bool {
        let obj = session as NSObject
        let selector = NSSelectorFromString("resetScriptLocalId:itemId:")
        guard obj.responds(to: selector) else { return false }
        let imp = obj.method(for: selector)
        var returnsBool = false
        if let method = class_getInstanceMethod(type(of: obj), selector) {
            var returnTypeBuffer = [CChar](repeating: 0, count: 16)
            method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
            let encoding = String(cString: returnTypeBuffer)
            returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
        }
        if returnsBool {
            typealias ResetBoolIMP = @convention(c) (AnyObject, Selector, Int64, AnyObject) -> ObjCBool
            let function = unsafeBitCast(imp, to: ResetBoolIMP.self)
            return function(obj, selector, localId, itemUuid).boolValue
        } else {
            typealias ResetVoidIMP = @convention(c) (AnyObject, Selector, Int64, AnyObject) -> Void
            let function = unsafeBitCast(imp, to: ResetVoidIMP.self)
            function(obj, selector, localId, itemUuid)
            return true
        }
    }

    private static func invokeRequestScriptRunning(
        on session: ViewerSession,
        localId: Int64,
        itemUuid: AnyObject
    ) -> Bool? {
        let obj = session as NSObject
        let selector = NSSelectorFromString("requestScriptRunningLocalId:itemId:")
        guard obj.responds(to: selector) else { return nil }
        let imp = obj.method(for: selector)
        var returnsBool = false
        if let method = class_getInstanceMethod(type(of: obj), selector) {
            var returnTypeBuffer = [CChar](repeating: 0, count: 16)
            method_getReturnType(method, &returnTypeBuffer, returnTypeBuffer.count)
            let encoding = String(cString: returnTypeBuffer)
            returnsBool = encoding.hasPrefix("B") || encoding.hasPrefix("c")
        }
        if returnsBool {
            typealias QueryBoolIMP = @convention(c) (AnyObject, Selector, Int64, AnyObject) -> ObjCBool
            let function = unsafeBitCast(imp, to: QueryBoolIMP.self)
            return function(obj, selector, localId, itemUuid).boolValue
        }
        return nil
    }

    // MARK: - Live Simulator Alerts (IM_MESSAGE_BOX, IM_FROM_TASK_AS_ALERT, AlertMessage / AgentAlertMessage)

    /// Dynamically subscribes to inbound simulator alert flows (`IM_MESSAGE_BOX`,
    /// `IM_FROM_TASK_AS_ALERT`, `AlertMessage`, `AgentAlertMessage`) when exposed by
    /// the active `linkpoint_base` XCFramework. Older builds without these selectors
    /// fall back cleanly.
    private func startLiveSimulatorAlertCollectors(for session: ViewerSession) {
        let obj = session as NSObject

        // 1. Inbound IM_MESSAGE_BOX (1) and IM_FROM_TASK_AS_ALERT (31)
        // delivered over generic IM event streams
        for selectorName in ["imEvents", "instantMessageEvents"] {
            guard obj.responds(to: NSSelectorFromString(selectorName)),
                  let sharedFlow = obj.value(forKey: selectorName) as? Kotlinx_coroutines_coreSharedFlow
            else {
                continue
            }
            FlowBridge.collectSharedFlow(
                sharedFlow,
                as: NSObject.self,
                in: flowSubscriptions
            ) { [weak self] payload in
                guard let self, self.session === session else { return }
                let dialog = Self.dynamicIntProperty(payload, keys: ["dialog", "imDialog"])
                if dialog == NotificationCenterPolicy.imGotoURL {
                    self.routeInboundGotoUrlObject(payload)
                } else if dialog == NotificationCenterPolicy.imMessageBox {
                    self.routeInboundSimulatorAlertObject(
                        payload,
                        forceModal: true,
                        forceSenderIsObject: false
                    )
                } else if dialog == NotificationCenterPolicy.imFromTaskAsAlert {
                    self.routeInboundSimulatorAlertObject(
                        payload,
                        forceModal: false,
                        forceSenderIsObject: true
                    )
                }
            }
        }

        // 2. Inbound UDP & EventQueue Simulator Alert flows (AlertMessage / AgentAlertMessage)
        for selectorName in LinkpointBaseCapabilities.simulatorAlertEventSelectors {
            guard obj.responds(to: NSSelectorFromString(selectorName)),
                  let rawFlow = obj.value(forKey: selectorName)
            else {
                continue
            }
            if let stateFlow = rawFlow as? Kotlinx_coroutines_coreStateFlow {
                FlowBridge.collectStateFlow(
                    stateFlow,
                    as: AnyObject.self,
                    in: flowSubscriptions
                ) { [weak self] payload in
                    guard let self, self.session === session, let payload else { return }
                    self.ingestSimulatorAlertPayload(payload)
                }
            } else if let sharedFlow = rawFlow as? Kotlinx_coroutines_coreSharedFlow {
                FlowBridge.collectSharedFlow(
                    sharedFlow,
                    as: AnyObject.self,
                    in: flowSubscriptions
                ) { [weak self] payload in
                    guard let self, self.session === session else { return }
                    self.ingestSimulatorAlertPayload(payload)
                }
            }
        }
    }

    private func ingestSimulatorAlertPayload(_ payload: AnyObject) {
        if let list = payload as? [NSObject] {
            for item in list {
                routeInboundSimulatorAlertObject(item, forceModal: nil, forceSenderIsObject: nil)
            }
        } else if let item = payload as? NSObject {
            routeInboundSimulatorAlertObject(item, forceModal: nil, forceSenderIsObject: nil)
        }
    }

    private func routeInboundSimulatorAlertObject(
        _ item: NSObject,
        forceModal: Bool?,
        forceSenderIsObject: Bool?
    ) {
        let message = Self.dynamicStringProperty(
            item,
            keys: ["message", "body", "text", "alertMessage"]
        ) ?? ""
        guard !message.isEmpty else { return }
        let modal = forceModal ?? Self.dynamicBoolProperty(item, keys: ["modal", "isModal"])
        let senderName = Self.dynamicStringProperty(
            item,
            keys: ["senderName", "fromName", "objectName"]
        ) ?? ""
        let senderId = Self.dynamicUuidStringProperty(
            item,
            keys: ["senderId", "fromId", "agentId", "objectId"]
        )
        let senderIsObject = forceSenderIsObject ?? Self.dynamicBoolProperty(
            item,
            keys: ["senderIsObject", "isObject", "fromTask", "fromObject", "isTaskAlert"]
        )
        let extraParams = Self.extractAlertExtraParams(from: item)
        _ = socialChatStore.recordSimulatorAlert(
            message: message,
            modal: modal,
            senderName: senderName,
            senderId: senderId,
            senderIsObject: senderIsObject,
            extraParams: extraParams
        )
    }

    private static func extractAlertExtraParams(from obj: NSObject) -> [String: String] {
        var flattened: [String: String] = [:]
        for key in ["extraParams", "alertInfo", "params", "metadata"] where obj.responds(to: NSSelectorFromString(key)) {
            guard let raw = obj.value(forKey: key) else { continue }
            if let dict = raw as? [String: Any] {
                for (paramKey, paramValue) in dict {
                    let cleanKey = paramKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanValue = String(describing: paramValue).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanKey.isEmpty, flattened[cleanKey] == nil {
                        flattened[cleanKey] = cleanValue
                    }
                }
            } else if let nsDict = raw as? NSDictionary {
                for (rawKey, rawValue) in nsDict {
                    let cleanKey = String(describing: rawKey).trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanValue = String(describing: rawValue).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanKey.isEmpty, flattened[cleanKey] == nil {
                        flattened[cleanKey] = cleanValue
                    }
                }
            } else if let entries = raw as? [NSObject] {
                for entry in entries {
                    let entryKey = Self.dynamicStringProperty(entry, keys: ["key", "name", "message"]) ?? ""
                    let entryValue = Self.dynamicStringProperty(entry, keys: ["value", "extraParams", "param"]) ?? ""
                    if !entryKey.isEmpty, flattened[entryKey] == nil {
                        flattened[entryKey] = entryValue
                    }
                }
            }
        }
        return flattened
    }

    private func routeInboundGotoUrlObject(_ item: NSObject) {
        let objectName = Self.dynamicStringProperty(
            item,
            keys: ["objectName", "fromName", "senderName"]
        ) ?? ""
        let objectId = Self.dynamicUuidStringProperty(
            item,
            keys: ["objectId", "taskId", "fromId", "senderId"]
        ) ?? NotificationCenterPolicy.nullUUIDString
        let message = Self.dynamicStringProperty(
            item,
            keys: ["message", "prompt", "text"]
        ) ?? ""
        let binaryBucket = Self.dynamicByteArrayProperty(
            item,
            keys: ["binaryBucket", "bucket", "payloadBytes"]
        )
        socialChatStore.recordGotoUrlInstantMessage(
            objectName: objectName,
            objectId: objectId,
            message: message,
            binaryBucket: binaryBucket
        )
    }

    private static func dynamicByteArrayProperty(_ obj: NSObject, keys: [String]) -> [UInt8] {
        for key in keys where obj.responds(to: NSSelectorFromString(key)) {
            guard let raw = obj.value(forKey: key) else { continue }
            if let data = raw as? Data {
                return Array(data)
            }
            if let kotlinBytes = raw as? KotlinByteArray {
                return Array(KotlinByteArrayBridge.data(from: kotlinBytes))
            }
            if let numbers = raw as? [NSNumber] {
                return numbers.map(\.uint8Value)
            }
        }
        return []
    }

    private static func dynamicUuidStringProperty(_ obj: NSObject, keys: [String]) -> String? {
        for key in keys where obj.responds(to: NSSelectorFromString(key)) {
            guard let raw = obj.value(forKey: key) else { continue }
            if let uuid = raw as? UUID {
                return uuid.uuidString
            }
            if let str = raw as? String {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            let text = String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return nil
    }

    private static func probeBaseCapabilities(for session: ViewerSession) -> LinkpointBaseCapabilities {
        let obj = session as NSObject
        return LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { obj.responds(to: NSSelectorFromString($0)) },
            groupInfoRespondsTo: { linkpoint_base.GroupInfo.instancesRespond(to: NSSelectorFromString($0)) },
            localAssetDerender: true
        )
    }

    private static func dynamicStringProperty(_ obj: NSObject, keys: [String]) -> String? {
        for key in keys where obj.responds(to: NSSelectorFromString(key)) {
            if let value = obj.value(forKey: key) as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func dynamicIntProperty(_ obj: NSObject, keys: [String]) -> Int? {
        for key in keys where obj.responds(to: NSSelectorFromString(key)) {
            if let number = obj.value(forKey: key) as? NSNumber {
                return number.intValue
            }
        }
        return nil
    }

    private static func dynamicUInt64Property(_ obj: NSObject, keys: [String]) -> UInt64? {
        for key in keys where obj.responds(to: NSSelectorFromString(key)) {
            if let number = obj.value(forKey: key) as? NSNumber {
                return number.uint64Value
            }
        }
        return nil
    }

    private static func dynamicBoolProperty(_ obj: NSObject, keys: [String]) -> Bool {
        for key in keys where obj.responds(to: NSSelectorFromString(key)) {
            if let number = obj.value(forKey: key) as? NSNumber {
                return number.boolValue
            }
        }
        return false
    }

    // MARK: - Dynamic Group Info Administration Helpers

    private static func invokeGroupUuidSelector(
        on session: ViewerSession,
        selectors: [String],
        uuid: linkpoint_base.Uuid
    ) -> Bool {
        typealias UuidVoidIMP = @convention(c) (AnyObject, Selector, linkpoint_base.Uuid) -> Void
        let obj = session as NSObject
        for name in selectors {
            let selector = NSSelectorFromString(name)
            guard obj.responds(to: selector) else { continue }
            let imp = obj.method(for: selector)
            let function = unsafeBitCast(imp, to: UuidVoidIMP.self)
            function(obj, selector, uuid)
            return true
        }
        return false
    }

    private static func invokeGroupTwoUuidSelector(
        on session: ViewerSession,
        selectors: [String],
        first: linkpoint_base.Uuid,
        second: linkpoint_base.Uuid
    ) -> Bool {
        typealias TwoUuidVoidIMP = @convention(c) (AnyObject, Selector, linkpoint_base.Uuid, linkpoint_base.Uuid) -> Void
        let obj = session as NSObject
        for name in selectors {
            let selector = NSSelectorFromString(name)
            guard obj.responds(to: selector) else { continue }
            let imp = obj.method(for: selector)
            let function = unsafeBitCast(imp, to: TwoUuidVoidIMP.self)
            function(obj, selector, first, second)
            return true
        }
        return false
    }

    private static func invokeGroupUuidArraySelector(
        on session: ViewerSession,
        selectors: [String],
        groupId: linkpoint_base.Uuid,
        agentIds: [linkpoint_base.Uuid]
    ) -> Bool {
        typealias UuidArrayVoidIMP = @convention(c) (AnyObject, Selector, linkpoint_base.Uuid, NSArray) -> Void
        let obj = session as NSObject
        for name in selectors {
            let selector = NSSelectorFromString(name)
            guard obj.responds(to: selector) else { continue }
            let imp = obj.method(for: selector)
            let function = unsafeBitCast(imp, to: UuidArrayVoidIMP.self)
            function(obj, selector, groupId, agentIds as NSArray)
            return true
        }
        return false
    }

    private static func invokeGroupInviteSelector(
        on session: ViewerSession,
        groupId: linkpoint_base.Uuid,
        roleId: linkpoint_base.Uuid,
        agentIds: [linkpoint_base.Uuid]
    ) -> Bool {
        typealias InviteIMP = @convention(c) (AnyObject, Selector, linkpoint_base.Uuid, linkpoint_base.Uuid, NSArray) -> Void
        let selectors = [
            "inviteGroupMembersGroupId:roleId:agentIds:",
            "sendGroupInvitesGroupId:roleId:agentIds:",
            "inviteToGroupGroupId:roleId:agentIds:",
        ]
        let obj = session as NSObject
        for name in selectors {
            let selector = NSSelectorFromString(name)
            guard obj.responds(to: selector) else { continue }
            let imp = obj.method(for: selector)
            let function = unsafeBitCast(imp, to: InviteIMP.self)
            function(obj, selector, groupId, roleId, agentIds as NSArray)
            return true
        }
        return false
    }

    private static func invokeUpdateMemberRolesSelector(
        on session: ViewerSession,
        groupId: linkpoint_base.Uuid,
        agentId: linkpoint_base.Uuid,
        addRoleIds: [linkpoint_base.Uuid],
        removeRoleIds: [linkpoint_base.Uuid]
    ) -> Bool {
        typealias UpdateMemberRolesIMP = @convention(c) (
            AnyObject,
            Selector,
            linkpoint_base.Uuid,
            linkpoint_base.Uuid,
            NSArray,
            NSArray
        ) -> Void
        let selector = NSSelectorFromString("updateGroupMemberRolesGroupId:agentId:addRoleIds:removeRoleIds:")
        let obj = session as NSObject
        guard obj.responds(to: selector) else { return false }
        let imp = obj.method(for: selector)
        let function = unsafeBitCast(imp, to: UpdateMemberRolesIMP.self)
        function(obj, selector, groupId, agentId, addRoleIds as NSArray, removeRoleIds as NSArray)
        return true
    }

    private static func invokeSaveGroupRoleSelector(
        on session: ViewerSession,
        groupId: linkpoint_base.Uuid,
        draft: GroupRoleDraft
    ) -> Bool {
        let obj = session as NSObject
        let signedPowers = Int64(bitPattern: draft.powers)
        if draft.isCreate {
            typealias CreateRoleIMP = @convention(c) (
                AnyObject,
                Selector,
                linkpoint_base.Uuid,
                NSString,
                NSString,
                NSString,
                Int64
            ) -> Void
            let selector = NSSelectorFromString("createGroupRoleGroupId:name:title:description:powers:")
            guard obj.responds(to: selector) else { return false }
            let imp = obj.method(for: selector)
            let function = unsafeBitCast(imp, to: CreateRoleIMP.self)
            function(
                obj,
                selector,
                groupId,
                draft.name as NSString,
                draft.title as NSString,
                draft.description as NSString,
                signedPowers
            )
            return true
        }
        guard let roleUuid = draft.roleId,
              let coreRoleId = Uuid.companion.parse(text: roleUuid.uuidString) else {
            return false
        }
        typealias UpdateRoleIMP = @convention(c) (
            AnyObject,
            Selector,
            linkpoint_base.Uuid,
            linkpoint_base.Uuid,
            NSString,
            NSString,
            NSString,
            Int64
        ) -> Void
        let selector = NSSelectorFromString("updateGroupRoleGroupId:roleId:name:title:description:powers:")
        guard obj.responds(to: selector) else { return false }
        let imp = obj.method(for: selector)
        let function = unsafeBitCast(imp, to: UpdateRoleIMP.self)
        function(
            obj,
            selector,
            groupId,
            coreRoleId,
            draft.name as NSString,
            draft.title as NSString,
            draft.description as NSString,
            signedPowers
        )
        return true
    }

    private func subscribeToGroupAdminFlows(
        session: ViewerSession,
        socialChatStore: SocialChatStore?
    ) {
        let groupStoreObj = session.groupStore as NSObject
        if groupStoreObj.responds(to: NSSelectorFromString("profiles")),
           let flow = groupStoreObj.value(forKey: "profiles") as? Kotlinx_coroutines_coreStateFlow {
            FlowBridge.collectStateFlow(
                flow,
                as: NSDictionary.self,
                in: flowSubscriptions
            ) { [weak socialChatStore, weak session] rawMap in
                guard let dict = rawMap as? [AnyHashable: Any] else { return }
                let memberIds = Set((socialChatStore?.groupMemberships ?? []).map(\.id))
                for (key, value) in dict {
                    guard let obj = value as? NSObject,
                          let groupId = Self.dynamicUuidProperty(obj, keys: ["id"]) ?? UUID(uuidString: "\(key)") else {
                        continue
                    }
                    let name = Self.dynamicStringProperty(obj, keys: ["name"]) ?? ""
                    let charter = Self.dynamicStringProperty(obj, keys: ["charter"]) ?? ""
                    let memberCount = Self.dynamicIntProperty(obj, keys: ["memberCount"]) ?? 0
                    let roleCount = Self.dynamicIntProperty(obj, keys: ["roleCount"]) ?? 0
                    let openEnrollment = Self.dynamicBoolProperty(obj, keys: ["openEnrollment"])
                    let membershipFee = Self.dynamicIntProperty(obj, keys: ["membershipFee"]) ?? 0
                    let memberTitle = Self.dynamicStringProperty(obj, keys: ["memberTitle"]) ?? ""
                    let showInList = obj.responds(to: NSSelectorFromString("showInList"))
                        ? Self.dynamicBoolProperty(obj, keys: ["showInList"])
                        : true
                    let allowPublish = Self.dynamicBoolProperty(obj, keys: ["allowPublish"])
                    let maturePublish = Self.dynamicBoolProperty(obj, keys: ["maturePublish"])
                    let rawInsigniaId = Self.dynamicUuidProperty(obj, keys: ["insigniaId"])
                    let insigniaId = rawInsigniaId == GroupAdminPowers.everyoneRoleId ? nil : rawInsigniaId
                    let rawFounderId = Self.dynamicUuidProperty(obj, keys: ["founderId"])
                    let founderId = rawFounderId == GroupAdminPowers.everyoneRoleId ? nil : rawFounderId
                    let founderName: String? = founderId.flatMap { fid in
                        guard let coreFounderId = Uuid.companion.parse(text: fid.uuidString) else { return nil }
                        return session?.nameOf(id: coreFounderId)
                    }
                    let profile = GridSearchGroupResult(
                        id: groupId,
                        name: name,
                        charter: charter,
                        memberCount: memberCount,
                        roleCount: roleCount,
                        openEnrollment: openEnrollment,
                        membershipFee: membershipFee,
                        isMember: memberIds.contains(groupId),
                        memberTitle: memberTitle,
                        insigniaId: insigniaId,
                        founderId: founderId,
                        founderName: founderName,
                        showInList: showInList,
                        allowPublish: allowPublish,
                        maturePublish: maturePublish
                    )
                    socialChatStore?.applyGroupProfile(profile)
                }
            }
        }
        if groupStoreObj.responds(to: NSSelectorFromString("members")),
           let flow = groupStoreObj.value(forKey: "members") as? Kotlinx_coroutines_coreStateFlow {
            FlowBridge.collectStateFlow(
                flow,
                as: NSDictionary.self,
                in: flowSubscriptions
            ) { [weak socialChatStore, weak session] rawMap in
                guard let dict = rawMap as? [AnyHashable: Any] else { return }
                for (key, value) in dict {
                    guard let groupId = UUID(uuidString: "\(key)"),
                          let items = value as? [Any] else { continue }
                    let rows: [GroupMemberRow] = items.compactMap { element in
                        guard let obj = element as? NSObject,
                              let memberId = Self.dynamicUuidProperty(obj, keys: ["agentId", "id"]) else {
                            return nil
                        }
                        var name = Self.dynamicStringProperty(obj, keys: ["name", "displayName"]) ?? ""
                        if name.isEmpty, let coreMemberId = Uuid.companion.parse(text: memberId.uuidString) {
                            name = session?.nameOf(id: coreMemberId) ?? ""
                        }
                        let title = Self.dynamicStringProperty(obj, keys: ["title", "roleTitle"]) ?? ""
                        let onlineStatus = Self.dynamicStringProperty(obj, keys: ["onlineStatus", "status"]) ?? ""
                        let isOnline = Self.dynamicBoolProperty(obj, keys: ["isOnline", "online"])
                            || onlineStatus.caseInsensitiveCompare("Online") == .orderedSame
                        let contribution = Self.dynamicIntProperty(obj, keys: ["contribution"]) ?? 0
                        let powers = Self.dynamicUInt64Property(obj, keys: ["agentPowers", "powers"]) ?? 0
                        let isOwner = Self.dynamicBoolProperty(obj, keys: ["isOwner"])
                        return GroupMemberRow(
                            id: memberId,
                            groupId: groupId,
                            name: name,
                            title: title,
                            onlineStatus: onlineStatus,
                            isOnline: isOnline,
                            contribution: contribution,
                            agentPowers: powers,
                            isOwner: isOwner
                        )
                    }
                    socialChatStore?.applyGroupMembers(rows, for: groupId, append: false)
                }
            }
        }
        if groupStoreObj.responds(to: NSSelectorFromString("roles")),
           let flow = groupStoreObj.value(forKey: "roles") as? Kotlinx_coroutines_coreStateFlow {
            FlowBridge.collectStateFlow(
                flow,
                as: NSDictionary.self,
                in: flowSubscriptions
            ) { [weak socialChatStore] rawMap in
                guard let dict = rawMap as? [AnyHashable: Any] else { return }
                for (key, value) in dict {
                    guard let groupId = UUID(uuidString: "\(key)"),
                          let items = value as? [Any] else { continue }
                    let roles: [GroupRoleRow] = items.compactMap { element in
                        guard let obj = element as? NSObject,
                              let roleId = Self.dynamicUuidProperty(obj, keys: ["roleId", "id"]) else {
                            return nil
                        }
                        let name = Self.dynamicStringProperty(obj, keys: ["name"]) ?? ""
                        let title = Self.dynamicStringProperty(obj, keys: ["title"]) ?? ""
                        let description = Self.dynamicStringProperty(obj, keys: ["description_", "description"]) ?? ""
                        let powers = Self.dynamicUInt64Property(obj, keys: ["powers"]) ?? 0
                        let memberCount = Self.dynamicIntProperty(obj, keys: ["memberCount", "members"]) ?? 0
                        let isOwnerRole = Self.dynamicBoolProperty(obj, keys: ["isOwnerRole", "isOwner"])
                            || name.caseInsensitiveCompare("Owners") == .orderedSame
                        return GroupRoleRow(
                            id: roleId,
                            groupId: groupId,
                            name: name,
                            title: title,
                            description: description,
                            powers: powers,
                            memberCount: memberCount,
                            isOwnerRole: isOwnerRole
                        )
                    }
                    socialChatStore?.applyGroupRoles(roles, for: groupId)
                }
            }
        }
        let titleChoicesKey: String? = ["titleChoices", "titles"].first {
            groupStoreObj.responds(to: NSSelectorFromString($0))
        }
        if let titleChoicesKey,
           let flow = groupStoreObj.value(forKey: titleChoicesKey) as? Kotlinx_coroutines_coreStateFlow {
            FlowBridge.collectStateFlow(
                flow,
                as: NSDictionary.self,
                in: flowSubscriptions
            ) { [weak socialChatStore] rawMap in
                guard let dict = rawMap as? [AnyHashable: Any] else { return }
                for (key, value) in dict {
                    guard let groupId = UUID(uuidString: "\(key)"),
                          let items = value as? [Any] else { continue }
                    let titles: [GroupTitleChoiceRow] = items.compactMap { element in
                        guard let obj = element as? NSObject,
                              let roleId = Self.dynamicUuidProperty(obj, keys: ["roleId", "id"]) else {
                            return nil
                        }
                        let title = Self.dynamicStringProperty(obj, keys: ["title"]) ?? ""
                        let isSelected = Self.dynamicBoolProperty(obj, keys: ["selected", "isSelected"])
                        return GroupTitleChoiceRow(
                            groupId: groupId,
                            roleId: roleId,
                            title: title,
                            isSelected: isSelected
                        )
                    }
                    socialChatStore?.applyGroupTitles(titles, for: groupId)
                }
            }
        }
        if groupStoreObj.responds(to: NSSelectorFromString("ownTitles")),
           let flow = groupStoreObj.value(forKey: "ownTitles") as? Kotlinx_coroutines_coreStateFlow {
            FlowBridge.collectStateFlow(
                flow,
                as: NSDictionary.self,
                in: flowSubscriptions
            ) { [weak socialChatStore] rawMap in
                guard let dict = rawMap as? [AnyHashable: Any] else { return }
                var resolved: [UUID: String] = [:]
                for (key, value) in dict {
                    guard let groupId = UUID(uuidString: "\(key)"),
                          let title = value as? String else { continue }
                    resolved[groupId] = title
                }
                if !resolved.isEmpty {
                    socialChatStore?.applyGroupOwnTitles(resolved)
                }
            }
        }
        if groupStoreObj.responds(to: NSSelectorFromString("bans")),
           let flow = groupStoreObj.value(forKey: "bans") as? Kotlinx_coroutines_coreStateFlow {
            FlowBridge.collectStateFlow(
                flow,
                as: NSDictionary.self,
                in: flowSubscriptions
            ) { [weak socialChatStore] rawMap in
                guard let dict = rawMap as? [AnyHashable: Any] else { return }
                for (key, value) in dict {
                    guard let groupId = UUID(uuidString: "\(key)"),
                          let items = value as? [Any] else { continue }
                    let bans: [GroupBanRow] = items.compactMap { element in
                        guard let obj = element as? NSObject,
                              let residentId = Self.dynamicUuidProperty(obj, keys: ["agentId", "residentId", "id"]) else {
                            return nil
                        }
                        let name = Self.dynamicStringProperty(obj, keys: ["name", "residentName"]) ?? ""
                        let bannedAtSec = Self.dynamicUInt64Property(obj, keys: ["banDateSec", "bannedAtSec", "banDate"]) ?? 0
                        return GroupBanRow(
                            groupId: groupId,
                            residentId: residentId,
                            residentName: name,
                            bannedAtMs: Int64(bannedAtSec) * 1000
                        )
                    }
                    socialChatStore?.applyGroupBans(bans, for: groupId)
                }
            }
        }
        let participantsFlowKey: String? = [
            "sessionParticipants",
            "chatParticipants",
            "participants",
            "agentListUpdates",
        ].first {
            groupStoreObj.responds(to: NSSelectorFromString($0))
        }
        if let participantsFlowKey,
           let flow = groupStoreObj.value(forKey: participantsFlowKey) as? Kotlinx_coroutines_coreStateFlow {
            FlowBridge.collectStateFlow(
                flow,
                as: NSDictionary.self,
                in: flowSubscriptions
            ) { [weak socialChatStore, weak session] rawMap in
                guard let dict = rawMap as? [AnyHashable: Any] else { return }
                for (key, value) in dict {
                    guard let sessionId = UUID(uuidString: "\(key)"),
                          let items = value as? [Any] else { continue }
                    let rows: [GroupSessionParticipantRow] = items.compactMap { element in
                        guard let obj = element as? NSObject,
                              let agentId = Self.dynamicUuidProperty(obj, keys: ["agentId", "id"]) else {
                            return nil
                        }
                        var name = Self.dynamicStringProperty(obj, keys: ["displayName", "name"]) ?? ""
                        if name.isEmpty, let coreAgentId = Uuid.companion.parse(text: agentId.uuidString) {
                            name = session?.nameOf(id: coreAgentId) ?? ""
                        }
                        let isModerator = Self.dynamicBoolProperty(obj, keys: ["isModerator", "moderator"])
                        let isTextMuted = Self.dynamicBoolProperty(obj, keys: ["isTextMuted", "textMuted", "muteText"])
                        let isVoiceMuted = Self.dynamicBoolProperty(obj, keys: ["isVoiceMuted", "voiceMuted", "muteVoice"])
                        let isSpeaking = Self.dynamicBoolProperty(obj, keys: ["isSpeaking", "speaking"])
                        return GroupSessionParticipantRow(
                            id: agentId,
                            displayName: name,
                            isModerator: isModerator,
                            isTextMuted: isTextMuted,
                            isVoiceMuted: isVoiceMuted,
                            isSpeaking: isSpeaking
                        )
                    }
                    socialChatStore?.applySessionParticipants(rows, for: sessionId, isLive: true)
                }
            }
        }
    }

    // MARK: - Live Object Properties Helpers

    private static func extractRawObjectProperties(
        from props: linkpoint_base.ObjectProperties,
        fallbackFullId: UUID?,
        clickAction: Int = 0
    ) -> RawObjectProperties {
        let nsProps = props as NSObject
        let fullId = dynamicUuidProperty(nsProps, keys: ["fullId", "objectId", "id"]) ?? fallbackFullId
        let creatorId = dynamicUuidProperty(nsProps, keys: ["creatorId", "creatorID"])
        let ownerId = UUID(uuidString: "\(props.ownerId)")
        let groupId = UUID(uuidString: "\(props.groupId)")
        let baseMask = dynamicUInt64Property(nsProps, keys: ["baseMask"]).map(Int64.init(bitPattern:)) ?? 0
        let ownerMask = dynamicUInt64Property(nsProps, keys: ["ownerMask"]).map(Int64.init(bitPattern:)) ?? 0
        let groupMask = dynamicUInt64Property(nsProps, keys: ["groupMask"]).map(Int64.init(bitPattern:)) ?? 0
        let everyoneMask = dynamicUInt64Property(nsProps, keys: ["everyoneMask"]).map(Int64.init(bitPattern:)) ?? 0
        let nextOwnerMask = dynamicUInt64Property(nsProps, keys: ["nextOwnerMask"]).map(Int64.init(bitPattern:)) ?? 0
        return RawObjectProperties(
            fullId: fullId,
            name: props.name,
            descriptionText: props.description_,
            creatorId: creatorId,
            ownerId: ownerId,
            groupId: groupId,
            saleType: Int(props.saleType),
            salePrice: Int(props.salePrice),
            baseMask: baseMask,
            ownerMask: ownerMask,
            groupMask: groupMask,
            everyoneMask: everyoneMask,
            nextOwnerMask: nextOwnerMask,
            clickAction: clickAction
        )
    }

    private func resolveMissingAgentNames(
        for ids: [UUID?],
        in session: ViewerSession
    ) async {
        let knownNames = commerceInventoryStore.knownAgentNames
        var coreIds: [linkpoint_base.Uuid] = []
        var seen: Set<UUID> = []
        for rawId in ids {
            guard let uuid = ObjectPropertiesMapper.normalizedUUID(rawId),
                  knownNames[uuid] == nil,
                  seen.insert(uuid).inserted,
                  let coreId = Uuid.companion.parse(text: uuid.uuidString) else {
                continue
            }
            coreIds.append(coreId)
        }
        guard !coreIds.isEmpty else { return }
        _ = try? await session.resolveNames(ids: coreIds)
    }

    private func cachedObjectPropertiesSnapshot(localId: Int64) -> ObjectPropertiesSnapshot? {
        if let cached = commerceInventoryStore.objectPropertiesByLocalId[localId] {
            return ObjectPropertiesMapper.snapshot(from: cached)
        }
        guard let session,
              let sceneObj = session.scene.snapshot().first(where: { Int64($0.localId) == localId }),
              let coreId = sceneObj.fullId,
              let props = session.propertiesStore.get(fullId: coreId) else {
            return nil
        }
        let raw = Self.extractRawObjectProperties(
            from: props,
            fallbackFullId: UUID(uuidString: "\(coreId)"),
            clickAction: Int(sceneObj.clickAction)
        )
        let metadata = ObjectPropertiesMapper.worldMetadata(
            localId: localId,
            raw: raw,
            isAvatar: sceneObj.isAvatar,
            isAnimeshRoot: sceneObj.isAnimeshRoot,
            parentId: Int64(sceneObj.parentId),
            knownAgentNames: commerceInventoryStore.knownAgentNames
        )
        return ObjectPropertiesMapper.snapshot(from: metadata)
    }

    private func enqueueObjectPropertiesRefresh(localId: Int64) -> Bool {
        guard session != nil else { return false }
        Task { @MainActor [weak self] in
            _ = await self?.fetchLiveObjectMetadata(localId: localId)
        }
        return true
    }

    private func fetchLiveObjectMetadata(localId: Int64) async -> WorldObjectMetadata? {
        guard let session else { return nil }
        guard let sceneObj = session.scene.snapshot().first(where: { Int64($0.localId) == localId }),
              let coreId = sceneObj.fullId else {
            return commerceInventoryStore.objectPropertiesByLocalId[localId]
        }
        let propsMap = await (try? session.requestObjectProperties(ids: [coreId], requestFlags: 0)) ?? [:]
        guard self.session === session else { return nil }
        guard let props = propsMap[coreId] ?? session.propertiesStore.get(fullId: coreId) else {
            return commerceInventoryStore.objectPropertiesByLocalId[localId]
        }
        let raw = Self.extractRawObjectProperties(
            from: props,
            fallbackFullId: UUID(uuidString: "\(coreId)"),
            clickAction: Int(sceneObj.clickAction)
        )
        await resolveMissingAgentNames(for: [raw.creatorId, raw.ownerId], in: session)
        guard self.session === session else { return nil }
        let metadata = ObjectPropertiesMapper.worldMetadata(
            localId: localId,
            raw: raw,
            isAvatar: sceneObj.isAvatar,
            isAnimeshRoot: sceneObj.isAnimeshRoot,
            parentId: Int64(sceneObj.parentId),
            knownAgentNames: commerceInventoryStore.knownAgentNames
        )
        commerceInventoryStore.applyObjectProperties(metadata)
        return metadata
    }

    private func fetchLiveObjectMetadataBatch(objectIds: [UUID]) async -> [WorldObjectMetadata] {
        guard let session, !objectIds.isEmpty else { return [] }
        var sceneMetaByUuid: [UUID: (localId: Int64, isAvatar: Bool, isAnimeshRoot: Bool, parentId: Int64, clickAction: Int)] = [:]
        for obj in session.scene.snapshot() {
            if let coreId = obj.fullId, let uuid = UUID(uuidString: "\(coreId)") {
                sceneMetaByUuid[uuid] = (
                    localId: Int64(obj.localId),
                    isAvatar: obj.isAvatar,
                    isAnimeshRoot: obj.isAnimeshRoot,
                    parentId: Int64(obj.parentId),
                    clickAction: Int(obj.clickAction)
                )
            }
        }
        var coreIds: [linkpoint_base.Uuid] = []
        var coreIdByUuid: [UUID: linkpoint_base.Uuid] = [:]
        coreIds.reserveCapacity(objectIds.count)
        for uuid in objectIds {
            if let coreId = Uuid.companion.parse(text: uuid.uuidString) {
                coreIds.append(coreId)
                coreIdByUuid[uuid] = coreId
            }
        }
        guard !coreIds.isEmpty else { return [] }

        let propsMap = await (try? session.requestObjectProperties(ids: coreIds, requestFlags: 0)) ?? [:]
        guard self.session === session, !Task.isCancelled else { return [] }

        var rawEntries: [(localId: Int64, isAvatar: Bool, isAnimeshRoot: Bool, parentId: Int64, raw: RawObjectProperties)] = []
        var agentIdsToResolve: [UUID?] = []
        for uuid in objectIds {
            guard let sceneMeta = sceneMetaByUuid[uuid], let coreId = coreIdByUuid[uuid] else { continue }
            guard let props = propsMap[coreId] ?? session.propertiesStore.get(fullId: coreId) else { continue }
            let raw = Self.extractRawObjectProperties(
                from: props,
                fallbackFullId: uuid,
                clickAction: sceneMeta.clickAction
            )
            rawEntries.append((
                localId: sceneMeta.localId,
                isAvatar: sceneMeta.isAvatar,
                isAnimeshRoot: sceneMeta.isAnimeshRoot,
                parentId: sceneMeta.parentId,
                raw: raw
            ))
            agentIdsToResolve.append(raw.creatorId)
            agentIdsToResolve.append(raw.ownerId)
        }
        guard !rawEntries.isEmpty else { return [] }

        await resolveMissingAgentNames(for: agentIdsToResolve, in: session)
        guard self.session === session, !Task.isCancelled else { return [] }

        let knownNames = commerceInventoryStore.knownAgentNames
        return rawEntries.map { entry in
            ObjectPropertiesMapper.worldMetadata(
                localId: entry.localId,
                raw: entry.raw,
                isAvatar: entry.isAvatar,
                isAnimeshRoot: entry.isAnimeshRoot,
                parentId: entry.parentId,
                knownAgentNames: knownNames
            )
        }
    }

    private static func dynamicUuidProperty(_ obj: NSObject, keys: [String]) -> UUID? {
        for key in keys where obj.responds(to: NSSelectorFromString(key)) {
            guard let raw = obj.value(forKey: key) else { continue }
            let text = String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = UUID(uuidString: text) {
                return parsed
            }
        }
        return nil
    }

    private static func mapCameraState(_ core: linkpoint_base.CameraState) -> CameraStateValue {
        let mode: CameraModeValue
        switch core.mode {
        case .thirdperson: mode = .thirdPerson
        case .mouselook: mode = .mouselook
        case .flycam: mode = .flycam
        case .orbit: mode = .orbit
        default: mode = .thirdPerson
        }
        return CameraStateValue(
            position: CameraVec3(x: core.position.x, y: core.position.y, z: core.position.z),
            rotation: CameraQuat(x: core.rotation.x, y: core.rotation.y, z: core.rotation.z, w: core.rotation.w),
            focus: CameraVec3(x: core.focus.x, y: core.focus.y, z: core.focus.z),
            fovRadians: core.fovRadians,
            mode: mode
        )
    }

    private static func mapCameraPresetSettings(_ core: linkpoint_base.CameraPresetSettings) -> CameraPresetSettingsValue {
        CameraPresetSettingsValue.parse(core.serialize())
    }

    private static func coreCameraMode(from mode: CameraModeValue) -> linkpoint_base.CameraMode {
        switch mode {
        case .thirdPerson: return .thirdperson
        case .mouselook: return .mouselook
        case .flycam: return .flycam
        case .orbit: return .orbit
        }
    }

    private static func macroErrorText(_ error: linkpoint_base.MacroError) -> String {
        switch error {
        case let e as linkpoint_base.MacroErrorParseError:
            return "Line \(e.line): \(e.message)"
        case let e as linkpoint_base.MacroErrorUnknownCommand:
            return "Line \(e.line): unknown command \(e.command)"
        case is linkpoint_base.MacroErrorBudgetExceeded:
            return "Step budget exceeded"
        case let e as linkpoint_base.MacroErrorDenied:
            return "\(e.action) denied: \(e.reason)"
        case let e as linkpoint_base.MacroErrorActionFailed:
            return "\(e.action) failed: \(e.cause)"
        default:
            return String(describing: error)
        }
    }

    private static func macroRunSummary(from result: linkpoint_base.MacroRunResult) -> MacroRunSummary {
        MacroRunSummary(
            outcomeText: result.outcome.name.lowercased(),
            stepsUsed: Int(result.stepsUsed),
            logLines: result.log,
            errorText: result.error.map { macroErrorText($0) }
        )
    }

    // MARK: - Alert Feedback & Connection-Guarded Notification Sync

    /// Plays the alert event cue + haptic feedback when an alert toast,
    /// modal alert, or automatic `LoadURL` popup surfaces while Do Not Disturb
    /// is off. Respects master mute (policy decision), the UI sounds
    /// toggle/gain/cooldown (player gate) and haptic preference settings.
    /// Session 1509: the cue replaces the native system sound this used
    /// to play, so an alert sounds like the Android `.alert` cue instead
    /// of layering two sounds; a gated-off cue stays silent, no fallback.
    private func playAlertFeedback() {
        if let effect = UiSoundEventCuePolicy
            .effectForAlertFeedback(
                mainMuted: voiceStore
                    .soundAudioSettings.mainMuted
            ) {
            UiInteractionCuePlayer.shared.playEffect(
                effect,
                settings: voiceStore.soundAudioSettings
            )
        }
        #if os(iOS)
            if renderingSettingsStore.graphicsRenderPreferences.hapticFeedbackEnabled {
                let generator = UINotificationFeedbackGenerator()
                generator.prepare()
                generator.notificationOccurred(.warning)
            }
        #endif
    }

    /// Syncs Away/Busy posture animations (`PresenceStatus.awayAnimId` and
    /// `PresenceStatus.busyAnimId`) and simulator `AgentControl.AWAY` presence
    /// state to the active `linkpoint_base.ViewerSession`.
    private func syncPresenceToSimulator(status: PresenceStatus) {
        guard let session else { return }
        let step = PresenceAnimationTransition.transition(
            activeAnimId: activePresenceAnimationId,
            to: status
        )
        if let stopId = step.stopAnimId,
           let stopUuid = Uuid.companion.parse(text: stopId.uuidString) {
            session.stopAnimation(animId: stopUuid)
        }
        if let startId = step.startAnimId,
           let startUuid = Uuid.companion.parse(text: startId.uuidString) {
            session.startAnimation(animId: startUuid)
        }
        activePresenceAnimationId = step.nextActiveAnimId
        session.setPresenceStatus(status: Self.basePresenceStatus(for: status))
    }

    private func syncPresenceAutoResponseConfigToCore(_ config: PresenceConfig) {
        guard let session else { return }
        session.updatePresenceAutoResponseConfig(
            config: linkpoint_base.PresenceAutoResponseConfig(
                awayMessage: config.awayMessage,
                busyMessage: config.busyMessage,
                onlineAutoResponseEnabled: config.onlineAutoResponseEnabled,
                onlineAutoResponseMessage: config.onlineAutoResponseMessage,
                nonFriendAutoResponseEnabled: config.nonFriendAutoResponseEnabled,
                nonFriendAutoResponseMessage: config.nonFriendAutoResponseMessage,
                mutedAutoResponseEnabled: config.mutedAutoResponseEnabled,
                mutedAutoResponseMessage: config.mutedAutoResponseMessage
            )
        )
    }

    private func syncPersistedGroupSnoozesToCore(session: ViewerSession) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
        for (groupId, expiresAtMs) in socialChatStore.groupSnoozes {
            guard expiresAtMs == GroupSnooze.indefinite || expiresAtMs > nowMs,
                  let uuid = Uuid.companion.parse(text: groupId.uuidString.lowercased())
            else { continue }
            let durationMs = expiresAtMs == GroupSnooze.indefinite
                ? GroupSnooze.indefinite
                : (expiresAtMs - nowMs)
            _ = session.conversationStore.snooze(
                conversationId: uuid,
                durationMs: durationMs,
                nowMs: nowMs
            )
        }
    }

    private static func basePresenceStatus(for status: PresenceStatus) -> linkpoint_base.PresenceStatus {
        switch status {
        case .online:
            return .online
        case .away:
            return .away
        case .busy:
            return .busy
        }
    }

    /// Guards `ViewerSession` notification-read synchronization by live
    /// connection state so disconnected sessions never invoke core verbs.
    private func syncNotificationReadWithSession(id: String) {
        guard lifecycleStore.hasLiveSession, let session, isCoreSessionConnected else {
            return
        }
        if let loadUrlOffer = latestCoreLoadUrlOffersByNotificationId.removeValue(forKey: id) {
            session.declineOffer(offer: loadUrlOffer)
        }
    }

    /// Guards `ViewerSession` web-link-opened synchronization by live
    /// connection state so disconnected sessions never invoke core verbs.
    private func syncWebLinkOpenedWithSession(id: String) {
        guard lifecycleStore.hasLiveSession, let session, isCoreSessionConnected else {
            return
        }
        if let loadUrlOffer = latestCoreLoadUrlOffersByNotificationId.removeValue(forKey: id) {
            session.acceptOffer(offer: loadUrlOffer)
        }
    }

    // MARK: - Live 3D Scene Snapshot (MetalKit Viewport Feed)

    /// Builds a pure-Swift `WorldLiveSceneSnapshot` from the live `ViewerSession`
    /// (`session.scene.snapshot()`, `session.animesh.snapshot()`, `session.appearances`,
    /// `WaterPrimRenderer`, and `terrainHeights`) for `MetalWorldRenderEngine`.
    private func buildLiveSceneSnapshot(terrainHeights: [Float]) -> WorldLiveSceneSnapshot? {
        switch buildLiveSceneSnapshotResult(terrainHeights: terrainHeights, forceRefresh: false) {
        case .updated(let snapshot):
            return snapshot
        case .unchanged:
            return renderingSettingsStore.latestLiveSceneSnapshot
        case .unavailable:
            return nil
        }
    }

    private func buildLiveSceneSnapshotResult(
        terrainHeights: [Float],
        forceRefresh: Bool
    ) -> WorldLiveSceneSnapshotFetchResult {
        guard let session, case .connected(let connected) = lifecycleStore.state else {
            lastLiveSceneSyncToken = nil
            return .unavailable
        }

        let sceneVersion = session.scene.version
        let rawAnimesh = session.animesh.snapshot()
        var animeshHasher = Hasher()
        animeshHasher.combine(rawAnimesh.count)
        for record in rawAnimesh {
            animeshHasher.combine(Int64(record.rootLocalId))
            animeshHasher.combine(record.rigResolved)
            animeshHasher.combine(record.objectId.description)
        }
        let waterSettings = renderingSettingsStore.currentWaterFogSettings
        let syncToken = WorldLiveSceneSyncToken(
            sessionIdentifier: UInt(bitPattern: ObjectIdentifier(session)),
            sceneVersion: sceneVersion,
            animeshCount: rawAnimesh.count,
            animeshDigest: animeshHasher.finalize(),
            waterFogSettings: waterSettings,
            waterPrimDrawCount: renderingSettingsStore.waterPrimDrawCount,
            terrainHeights: terrainHeights,
            lifecycleState: lifecycleStore.state,
            localTextureRevision: commerceInventoryStore.localTextureRevision
        )
        if !forceRefresh && syncToken == lastLiveSceneSyncToken {
            return .unchanged
        }

        let selfAgentUuid = UUID(uuidString: connected.agentId)
        let rawObjects = session.scene.snapshot()
        let waterState = WorldWaterSurfaceState(settings: waterSettings)

        var rawObjectsByLocalId: [Int64: linkpoint_base.SimObject] = [:]
        rawObjectsByLocalId.reserveCapacity(rawObjects.count)
        for obj in rawObjects {
            rawObjectsByLocalId[Int64(obj.localId)] = obj
        }

        var selfAvatarLocalId: Int64?
        var selfAvatarPosition: SIMD3<Float>?
        if let regionPos = latestCoreRegionInfo?.position, regionPos.size >= 3 {
            selfAvatarPosition = SIMD3<Float>(
                Float(regionPos.get(index: 0)),
                Float(regionPos.get(index: 1)),
                Float(regionPos.get(index: 2))
            )
        }

        // First pass: identify self avatar localId & position.
        for obj in rawObjects where obj.isAvatar {
            if let fullId = obj.fullId.flatMap({ UUID(uuidString: "\($0)") }),
               fullId == selfAgentUuid {
                let lid = Int64(obj.localId)
                selfAvatarLocalId = lid
                if let wt = session.scene.worldTransform(o: obj), let pos = wt.first {
                    selfAvatarPosition = SIMD3<Float>(pos.x, pos.y, pos.z)
                } else {
                    selfAvatarPosition = SIMD3<Float>(obj.position.x, obj.position.y, obj.position.z)
                }
                break
            }
        }

        // Collect animesh records from `rawAnimesh` using the O(1) `rawObjectsByLocalId` lookup.
        let animeshRecords: [WorldAnimeshRecord] = rawAnimesh.map { record in
            let rootId = Int64(record.rootLocalId)
            let rootObj = rawObjectsByLocalId[rootId]
            let kind: PoseRiggedUnifyPolicy.SculptKind
            if let sculpt = rootObj?.sculpt {
                kind = sculpt.kind == .mesh ? .mesh : .other
            } else {
                kind = .none
            }
            return WorldAnimeshRecord(
                objectId: record.objectId.description,
                rootLocalId: rootId,
                rigResolved: record.rigResolved,
                sculptKind: kind
            )
        }
        let animeshRootIds = Set(animeshRecords.map(\.rootLocalId))

        var prims: [WorldRenderPrim] = []
        prims.reserveCapacity(rawObjects.count)
        let shouldIngestScene = sceneVersion != lastIngestedSceneVersion
        var cullObjects: [SceneCullObject] = []
        var incomingSceneLocalIds: Set<Int64> = []
        if shouldIngestScene {
            cullObjects.reserveCapacity(rawObjects.count)
            incomingSceneLocalIds.reserveCapacity(rawObjects.count)
        }
        var wornHuds: [WorldHudRef] = []
        var hudTextureIds: [Int64: UUID] = [:]
        var waterPrimSurfaces: [WorldWaterPrimSurface] = []
        var selfAttachments: [SelfWornAttachmentRecord] = []
        var particleEmitters: [WorldParticleEmitterSpec] = []
        let waterPrimIdsByFullId: [UUID: WaterPrimDrawCommand] = Dictionary(
            uniqueKeysWithValues: renderingSettingsStore.waterPrimRenderer.drawCommands().map { ($0.objectId, $0) }
        )
        let waterWallByFullId: [UUID: WaterPrimWallDrawCommand] = Dictionary(
            uniqueKeysWithValues: renderingSettingsStore.waterPrimRenderer.wallDrawCommands().map { ($0.objectId, $0) }
        )

        let hasBlacklistedObjects = !assetBlacklistStore.snapshot.objectAndAvatarIds.isEmpty
        var blacklistNodesByLocalId: [UInt64: AssetBlacklistNode] = [:]
        if hasBlacklistedObjects {
            blacklistNodesByLocalId.reserveCapacity(rawObjects.count)
            for obj in rawObjects {
                let lid = UInt64(bitPattern: Int64(obj.localId))
                blacklistNodesByLocalId[lid] = AssetBlacklistNode(
                    localId: lid,
                    fullId: obj.fullId.flatMap { UUID(uuidString: "\($0)") },
                    parentId: UInt64(bitPattern: Int64(obj.parentId)),
                    isAvatar: obj.isAvatar
                )
            }
        }

        for obj in rawObjects {
            let localId = Int64(obj.localId)
            let parentId = Int64(obj.parentId)
            let fullId = obj.fullId.flatMap { UUID(uuidString: "\($0)") }
            if hasBlacklistedObjects,
               let node = blacklistNodesByLocalId[UInt64(bitPattern: localId)],
               assetBlacklistStore.isObjectDerendered(
                   node,
                   parentLookup: { blacklistNodesByLocalId[$0] },
                   selfAvatarId: selfAgentUuid
               ) {
                continue
            }
            let attachmentPoint = Int(obj.state)
            let hoverText: String? = obj.text
            let isSelfAvatar = obj.isAvatar && (selfAvatarLocalId == localId || (fullId != nil && fullId == selfAgentUuid))

            // Resolve world transform via `session.scene.worldTransform(o:)`.
            let worldPos: SIMD3<Float>
            let worldRot: simd_quatf
            if let wt = session.scene.worldTransform(o: obj) {
                if let p = wt.first {
                    worldPos = SIMD3<Float>(p.x, p.y, p.z)
                } else {
                    worldPos = SIMD3<Float>(obj.position.x, obj.position.y, obj.position.z)
                }
                if let q = wt.second {
                    worldRot = simd_quatf(ix: q.x, iy: q.y, iz: q.z, r: q.w)
                } else {
                    worldRot = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
                }
            } else {
                worldPos = SIMD3<Float>(obj.position.x, obj.position.y, obj.position.z)
                worldRot = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            }
            let scale = SIMD3<Float>(obj.scale.x, obj.scale.y, obj.scale.z)
            let hudRootChain = resolveHudRootChain(
                for: obj,
                objectsByLocalId: rawObjectsByLocalId,
                session: session
            )
            let isHud = hudRootChain != nil
            let effectiveAttachmentPoint = hudRootChain.map { Int($0.root.state) } ?? attachmentPoint
            if shouldIngestScene {
                let cullSculptKind: SceneSculptKind
                if let sculpt = obj.sculpt {
                    cullSculptKind = sculpt.kind == .mesh ? .mesh : .sculpt
                } else {
                    cullSculptKind = .prim
                }
                incomingSceneLocalIds.insert(localId)
                cullObjects.append(SceneCullObject(
                    localId: localId,
                    fullId: fullId ?? UUID(),
                    isAvatar: obj.isAvatar,
                    parentId: parentId > 0 ? parentId : nil,
                    attachmentPoint: effectiveAttachmentPoint > 0 ? effectiveAttachmentPoint : nil,
                    isHud: isHud,
                    position: worldPos,
                    rotation: worldRot,
                    scale: scale,
                    sculptKind: cullSculptKind
                ))
            }

            // Resolve default & explicit face texture UUIDs (including self-avatar client-only BoM overrides and server baked texture lookup).
            let (defaultTextureId, faceAppearances) = resolveFaceAppearances(
                for: obj,
                session: session,
                selfAgentUuid: selfAgentUuid
            )

            // Collect self-worn HUD root refs into `wornHuds` + `hudTextureIds` while falling
            // through to emit full `WorldRenderPrim` records for both root and child prims so
            // `MetalHudOverlayRenderer` renders them in the shared transparent Metal overlay.
            // Non-self HUD linksets are excluded from both the 3D world and HUD passes.
            let resolvedPos: SIMD3<Float>
            let resolvedRot: simd_quatf
            if let hudRootChain {
                guard isAttachedToSelf(obj: hudRootChain.root, selfLocalId: selfAvatarLocalId, session: session) else {
                    continue
                }
                if Int64(hudRootChain.root.localId) == localId {
                    let hudLabel: String
                    if let text = hoverText, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        hudLabel = text
                    } else {
                        hudLabel = "HUD \(localId)"
                    }
                    wornHuds.append(WorldHudRef(
                        localId: localId,
                        label: hudLabel,
                        attachmentPoint: effectiveAttachmentPoint
                    ))
                    if let face0Tex = faceAppearances[0]?.textureId ?? defaultTextureId {
                        hudTextureIds[localId] = face0Tex
                    }
                }
                let (hudLocalPos, hudLocalRot) = composeHudLocalTransform(chain: hudRootChain.chain)
                resolvedPos = hudLocalPos
                resolvedRot = hudLocalRot
            } else {
                resolvedPos = worldPos
                resolvedRot = worldRot
            }

            let sculptAssetId = obj.sculpt.flatMap { UUID(uuidString: "\($0.assetId)") }
            let sculptKind: PoseRiggedUnifyPolicy.SculptKind
            if let sculpt = obj.sculpt {
                sculptKind = sculpt.kind == .mesh ? .mesh : .other
            } else {
                sculptKind = .none
            }

            let isWaterMarker = !obj.isAvatar && attachmentPoint == 0 && WaterPrim.isWaterMarker(hoverText)
            var isWaterPrim = false
            if isWaterMarker, let fullId {
                isWaterPrim = true
                if let cmd = waterPrimIdsByFullId[fullId] {
                    let wall = waterWallByFullId[fullId]
                    let fog = cmd.uniforms.fogColor
                    let tint = SIMD4<Float>(
                        fog.count > 0 ? fog[0] : 0.14,
                        fog.count > 1 ? fog[1] : 0.42,
                        fog.count > 2 ? fog[2] : 0.56,
                        0.78
                    )
                    waterPrimSurfaces.append(WorldWaterPrimSurface(
                        localId: localId,
                        fullId: fullId,
                        waterHeight: cmd.uniforms.waterHeight,
                        positions: cmd.geometry.positions,
                        indices: (0 ..< Int(cmd.geometry.indexCount)).map { UInt32($0) },
                        wallPositions: wall?.walls.positions ?? [],
                        wallIndices: wall.map { (0 ..< Int($0.walls.indexCount)).map { UInt32($0) } } ?? [],
                        tintColor: tint,
                        fresnelScale: cmd.uniforms.fresnelScale,
                        fresnelOffset: cmd.uniforms.fresnelOffset
                    ))
                } else {
                    // Fallback surface footprint for a marked water prim before description fetch lands.
                    let hx = max(scale.x * 0.5, 0.25)
                    let hy = max(scale.y * 0.5, 0.25)
                    let topZ = worldPos.z + scale.z * 0.5
                    let corners: [SIMD3<Float>] = [
                        worldPos + worldRot.act(SIMD3<Float>(-hx, -hy, 0)),
                        worldPos + worldRot.act(SIMD3<Float>(hx, -hy, 0)),
                        worldPos + worldRot.act(SIMD3<Float>(hx, hy, 0)),
                        worldPos + worldRot.act(SIMD3<Float>(-hx, hy, 0)),
                    ]
                    var flatPos: [Float] = []
                    flatPos.reserveCapacity(12)
                    for c in corners {
                        flatPos.append(c.x)
                        flatPos.append(c.y)
                        flatPos.append(topZ)
                    }
                    waterPrimSurfaces.append(WorldWaterPrimSurface(
                        localId: localId,
                        fullId: fullId,
                        waterHeight: topZ,
                        positions: flatPos,
                        indices: [0, 1, 2, 0, 2, 3]
                    ))
                }
            }

            let resolvedAvatarDetails: (displayName: String, username: String?)? = obj.isAvatar
                ? fullId.flatMap { cachedAgentNameDetails[$0] }
                : nil
            let resolvedAvatarDisplayName: String?
            let resolvedAvatarUsername: String?
            let avatarIsFriend: Bool
            if obj.isAvatar {
                if isSelfAvatar {
                    resolvedAvatarDisplayName = resolvedAvatarDetails?.displayName ?? connected.displayName
                    resolvedAvatarUsername = resolvedAvatarDetails?.username
                    avatarIsFriend = false
                } else {
                    resolvedAvatarDisplayName = resolvedAvatarDetails?.displayName
                        ?? fullId.flatMap { commerceInventoryStore.knownAgentNames[$0] }
                    resolvedAvatarUsername = resolvedAvatarDetails?.username
                    avatarIsFriend = fullId.map { cachedFriendIds.contains($0) } ?? false
                }
            } else {
                resolvedAvatarDisplayName = nil
                resolvedAvatarUsername = nil
                avatarIsFriend = false
            }

            let displayName: String
            if let text = hoverText, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isWaterMarker {
                displayName = text
            } else if obj.isAvatar {
                displayName = resolvedAvatarDisplayName
                    ?? (isSelfAvatar ? connected.displayName : "Avatar \(localId)")
            } else if obj.isAnimeshRoot || animeshRootIds.contains(localId) {
                displayName = "Animesh \(localId)"
            } else {
                displayName = "Object \(localId)"
            }

            let isAnimeshRoot = obj.isAnimeshRoot || animeshRootIds.contains(localId)
            let isRiggedAttachment = !obj.isAvatar
                && attachmentPoint > 0
                && !isHud
                && sculptKind == .mesh
                && (sculptAssetId.map { renderingSettingsStore.waterPrimMeshSupply.hasSkin(assetId: $0) } ?? false)
            let primHasSkin = isAnimeshRoot || isRiggedAttachment

            let primVelocity = resolveObjectVelocity(obj)
            let primIsFlying: Bool
            if obj.isAvatar {
                if isSelfAvatar {
                    primIsFlying = renderingSettingsStore.quickPrefsIsFlying || inferAvatarFlying(
                        obj: obj,
                        worldPos: worldPos,
                        scaleZ: scale.z,
                        parentId: parentId,
                        terrainHeights: terrainHeights
                    )
                } else {
                    primIsFlying = inferAvatarFlying(
                        obj: obj,
                        worldPos: worldPos,
                        scaleZ: scale.z,
                        parentId: parentId,
                        terrainHeights: terrainHeights
                    )
                }
            } else {
                primIsFlying = false
            }

            var baseColor: SIMD4<Float>
            if obj.isAvatar {
                let hasResolvedTextures = defaultTextureId != nil || !faceAppearances.isEmpty
                if hasResolvedTextures {
                    baseColor = SIMD4<Float>(1.0, 1.0, 1.0, 1.0)
                } else {
                    baseColor = isSelfAvatar
                        ? SIMD4<Float>(0.24, 0.58, 0.88, 1.0)
                        : SIMD4<Float>(0.36, 0.64, 0.52, 1.0)
                }
            } else if defaultTextureId != nil || !faceAppearances.isEmpty {
                baseColor = SIMD4<Float>(1.0, 1.0, 1.0, 1.0)
            } else {
                baseColor = SIMD4<Float>(0.80, 0.78, 0.74, 1.0)
            }
            if !obj.isAvatar,
               let defaultFace = obj.textures?.default_ as AnyObject as? NSObject,
               defaultFace.responds(to: NSSelectorFromString("colorA")),
               let alpha = (defaultFace.value(forKey: "colorA") as? NSNumber)?.floatValue,
               alpha < 0.99 {
                baseColor.w = max(alpha, 0)
            }

            let hoverTextRgba = resolveHoverTextColor(obj)
            let hoverTextColor = SIMD3<Float>(hoverTextRgba.x, hoverTextRgba.y, hoverTextRgba.z)
            let hoverTextAlpha = hoverTextRgba.w
            let primTextureAnim = resolveTextureAnim(obj)
            let primClickAction = resolveClickAction(obj)
            let rawLocalPos = SIMD3<Float>(obj.position.x, obj.position.y, obj.position.z)
            let rawLocalRot = simd_quatf(
                ix: obj.rotation.x,
                iy: obj.rotation.y,
                iz: obj.rotation.z,
                r: obj.rotation.w
            )
            let attachmentInventoryItemId = resolveAttachmentInventoryItemId(for: obj)
            let selfAttachmentPoint = resolveSelfAttachmentPoint(
                for: obj,
                effectiveAttachmentPoint: effectiveAttachmentPoint,
                selfLocalId: selfAvatarLocalId,
                objectsByLocalId: rawObjectsByLocalId,
                session: session
            )
            if let selfAttachmentPoint {
                let resolvedName = commerceInventoryStore.objectPropertiesByLocalId[localId]?.name
                    ?? fullId.flatMap { commerceInventoryStore.objectPropertiesById[$0]?.name }
                    ?? displayName
                selfAttachments.append(SelfWornAttachmentRecord(
                    localId: localId,
                    fullId: fullId,
                    parentId: parentId > 0 ? parentId : nil,
                    attachmentPoint: selfAttachmentPoint,
                    name: resolvedName,
                    localPosition: rawLocalPos,
                    localRotation: rawLocalRot,
                    scale: scale,
                    inventoryItemId: attachmentInventoryItemId,
                    isHud: isHud
                ))
            }

            let rigidLocalOffset: SIMD3<Float>? = (!obj.isAvatar && effectiveAttachmentPoint > 0 && !isHud)
                ? rawLocalPos
                : nil

            var primHasParticles = false
            if !isHud, let emitter = resolveParticleEmitter(
                for: obj,
                localId: localId,
                origin: resolvedPos,
                rotation: resolvedRot
            ) {
                particleEmitters.append(emitter)
                primHasParticles = true
            } else if !obj.isAvatar {
                primHasParticles = resolveHasParticles(for: obj)
            }

            let primFlexibleParams: FlexibleParams? = obj.flexibleData.flatMap { raw in
                FlexibleParams.parse(bytes: Array(Self.data(from: raw)))
            } ?? (obj.isAvatar ? nil : resolveFlexibleParams(for: obj))
            let primLightParams: LightParams? = obj.lightData.flatMap { raw in
                LightParams.parse(data: Self.data(from: raw))
            }
            let primIsLight = !obj.isAvatar && (primLightParams != nil || resolveIsLight(for: obj))
            let primLightImageParams: LightImageParams? = obj.lightImageData.flatMap { raw in
                LightImageParams.parse(data: Self.data(from: raw))
            }
            let primReflectionProbeParams: ReflectionProbeParams? = obj.reflectionProbeData.flatMap { raw in
                ReflectionProbeParams.parse(bytes: Array(Self.data(from: raw)))
            }
            if !isHud, let primLightParams {
                renderingSettingsStore.updateLight(
                    localId: localId,
                    position: [Double(resolvedPos.x), Double(resolvedPos.y), Double(resolvedPos.z)],
                    params: primLightParams,
                    image: primLightImageParams,
                    scale: [Double(scale.x), Double(scale.y), Double(scale.z)],
                    rotation: CameraQuat(
                        x: resolvedRot.imag.x,
                        y: resolvedRot.imag.y,
                        z: resolvedRot.imag.z,
                        w: resolvedRot.real
                    )
                )
            }

            let beaconFlags = resolveBeaconFlags(for: obj, clickAction: primClickAction)
            let activeSoundIds = inWorldAudioEngine.activeSoundObjectIds
            let primHasSound = beaconFlags.hasSound
                || (fullId.map { activeSoundIds.contains($0) } ?? false)

            let rawObjForFoliage = obj as NSObject
            let primPCode: Int = {
                if rawObjForFoliage.responds(to: NSSelectorFromString("pcode")),
                   let value = rawObjForFoliage.value(forKey: "pcode") as? NSNumber {
                    return value.intValue
                }
                if rawObjForFoliage.responds(to: NSSelectorFromString("pCode")),
                   let value = rawObjForFoliage.value(forKey: "pCode") as? NSNumber {
                    return value.intValue
                }
                return obj.isAvatar ? PCode.avatar.rawValue : PCode.prim.rawValue
            }()
            let primTreeSpecies: Int = {
                if rawObjForFoliage.responds(to: NSSelectorFromString("treeSpecies")),
                   let value = rawObjForFoliage.value(forKey: "treeSpecies") as? NSNumber {
                    return value.intValue
                }
                if rawObjForFoliage.responds(to: NSSelectorFromString("state")),
                   let value = rawObjForFoliage.value(forKey: "state") as? NSNumber,
                   primPCode == PCode.tree.rawValue || primPCode == PCode.newTree.rawValue || primPCode == PCode.grass.rawValue {
                    return value.intValue
                }
                return 0
            }()

            prims.append(WorldRenderPrim(
                localId: localId,
                name: displayName,
                hoverText: isWaterMarker ? nil : hoverText,
                hoverTextColor: hoverTextColor,
                hoverTextAlpha: hoverTextAlpha,
                position: resolvedPos,
                rotation: resolvedRot,
                scale: scale,
                color: baseColor,
                isAvatar: obj.isAvatar,
                avatarDisplayName: resolvedAvatarDisplayName,
                avatarUsername: resolvedAvatarUsername,
                isFriend: avatarIsFriend,
                isScripted: beaconFlags.isScripted,
                fullId: fullId,
                parentId: parentId,
                primParams: isHud ? resolvePrimParams(for: obj) : PrimParams(),
                sculptAssetId: sculptAssetId,
                sculptKind: sculptKind,
                defaultTextureId: defaultTextureId,
                faceAppearances: faceAppearances,
                textureAnim: primTextureAnim,
                isAnimesh: isAnimeshRoot,
                isSelfAvatar: isSelfAvatar,
                isWaterPrim: isWaterPrim,
                attachmentPoint: effectiveAttachmentPoint,
                attachItemId: attachmentInventoryItemId,
                attachmentLocalOffset: rigidLocalOffset,
                hasSkin: primHasSkin,
                isFlying: primIsFlying,
                velocity: primVelocity,
                flexibleParams: primFlexibleParams,
                isLight: primIsLight,
                lightParams: primLightParams,
                lightImageParams: primLightImageParams,
                reflectionProbeParams: primReflectionProbeParams,
                physicalMaterial: Int(obj.material),
                clickAction: primClickAction,
                isPhysical: beaconFlags.isPhysical,
                isTouchScripted: beaconFlags.isTouchScripted,
                hasSound: primHasSound,
                hasMedia: beaconFlags.hasMedia,
                hasParticles: primHasParticles,
                pcode: primPCode,
                treeSpecies: primTreeSpecies
            ))
        }

        if shouldIngestScene {
            if cullObjects.count == 1, let only = cullObjects.first {
                renderingSettingsStore.ingestSceneObject(only)
            } else if !cullObjects.isEmpty {
                renderingSettingsStore.ingestSceneObjects(cullObjects)
            }
            renderingSettingsStore.replaceSelfAttachments(selfAttachments)
            let killedIds = lastIngestedSceneLocalIds.subtracting(incomingSceneLocalIds)
            for killedId in killedIds {
                renderingSettingsStore.removeSceneObject(localId: killedId)
            }
            lastIngestedSceneLocalIds = incomingSceneLocalIds
            lastIngestedSceneVersion = sceneVersion
        }

        let terrainMetadata = resolveTerrainMetadata(session: session)

        lastLiveSceneSyncToken = syncToken

        return .updated(WorldLiveSceneSnapshot(
            sceneVersion: sceneVersion,
            isConnected: true,
            prims: prims,
            wornHuds: wornHuds,
            hudPrims: [],
            hudTextureIds: hudTextureIds,
            terrainHeights: terrainHeights,
            terrainMetadata: terrainMetadata,
            waterState: waterState,
            waterPrims: waterPrimSurfaces,
            animeshRecords: animeshRecords,
            particleEmitters: particleEmitters,
            activeSoundObjectIds: inWorldAudioEngine.activeSoundObjectIds,
            selfAvatarPosition: selfAvatarPosition,
            selfAvatarLocalId: selfAvatarLocalId
        ))
    }

    /// Walk `parentId` chains to detect whether `obj` is a HUD root (attachment point 31...38)
    /// or a descendant child prim of a HUD root. Returns `(root, chainFromRootToObj)`.
    private func resolveHudRootChain(
        for obj: linkpoint_base.SimObject,
        objectsByLocalId: [Int64: linkpoint_base.SimObject],
        session: ViewerSession
    ) -> (root: linkpoint_base.SimObject, chain: [linkpoint_base.SimObject])? {
        guard !obj.isAvatar else { return nil }
        if isHudAttachmentPoint(Int(obj.state)) {
            return (obj, [obj])
        }
        var reverseChain: [linkpoint_base.SimObject] = [obj]
        var visited: Set<Int64> = [Int64(obj.localId)]
        var currentParentId = Int64(obj.parentId)
        var hops = 0
        while currentParentId > 0 && hops < 16 {
            guard !visited.contains(currentParentId) else { return nil }
            visited.insert(currentParentId)
            guard let parent = objectsByLocalId[currentParentId]
                ?? session.scene.get(localId: currentParentId) else {
                return nil
            }
            if parent.isAvatar {
                return nil
            }
            reverseChain.append(parent)
            if isHudAttachmentPoint(Int(parent.state)) {
                return (parent, reverseChain.reversed())
            }
            currentParentId = Int64(parent.parentId)
            hops += 1
        }
        return nil
    }

    /// Compose HUD-local position and rotation from the HUD root down through child prims.
    private func composeHudLocalTransform(
        chain: [linkpoint_base.SimObject]
    ) -> (SIMD3<Float>, simd_quatf) {
        var pos = SIMD3<Float>(0, 0, 0)
        var rot = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        for (idx, node) in chain.enumerated() {
            let localPos = SIMD3<Float>(node.position.x, node.position.y, node.position.z)
            let localRot = simd_quatf(
                ix: node.rotation.x,
                iy: node.rotation.y,
                iz: node.rotation.z,
                r: node.rotation.w
            )
            if idx == 0 {
                pos = localPos
                rot = localRot
            } else {
                pos += rot.act(localPos)
                rot *= localRot
            }
        }
        return (pos, rot)
    }

    private func resolvePrimParams(for obj: linkpoint_base.SimObject) -> PrimParams {
        var params = PrimParams()
        if obj.responds(to: NSSelectorFromString("pathCurve")),
           let v = obj.value(forKey: "pathCurve") as? NSNumber {
            params.pathCurve = v.intValue
        }
        if obj.responds(to: NSSelectorFromString("profileCurve")),
           let v = obj.value(forKey: "profileCurve") as? NSNumber {
            params.profileCurve = v.intValue
        }
        return params
    }

    private static func kotlinFloatArray(from values: [Float]) -> KotlinFloatArray {
        let array = KotlinFloatArray(size: Int32(values.count))
        for (index, value) in values.enumerated() {
            array.set(index: Int32(index), value: value)
        }
        return array
    }

    private func resolveSelfAttachmentPoint(
        for obj: linkpoint_base.SimObject,
        effectiveAttachmentPoint: Int,
        selfLocalId: Int64?,
        objectsByLocalId: [Int64: linkpoint_base.SimObject],
        session: ViewerSession
    ) -> Int? {
        guard !obj.isAvatar else { return nil }
        guard isAttachedToSelf(obj: obj, selfLocalId: selfLocalId, session: session) else {
            return nil
        }
        if effectiveAttachmentPoint > 0 {
            return effectiveAttachmentPoint
        }
        var visited: Set<Int64> = [Int64(obj.localId)]
        var currentParentId = Int64(obj.parentId)
        var hops = 0
        while currentParentId > 0 && hops < 16 {
            guard !visited.contains(currentParentId) else { break }
            visited.insert(currentParentId)
            guard let parent = objectsByLocalId[currentParentId]
                ?? session.scene.get(localId: currentParentId) else {
                break
            }
            if parent.isAvatar {
                break
            }
            let parentPoint = Int(parent.state)
            if parentPoint > 0 {
                return parentPoint
            }
            currentParentId = Int64(parent.parentId)
            hops += 1
        }
        return nil
    }

    private func resolveAttachmentInventoryItemId(for obj: linkpoint_base.SimObject) -> UUID? {
        for key in ["attachItemId", "attachmentItemId", "inventoryItemId"] {
            if obj.responds(to: NSSelectorFromString(key)),
               let raw = obj.value(forKey: key) {
                let text = "\(raw)".trimmingCharacters(in: .whitespacesAndNewlines)
                if let uuid = UUID(uuidString: text), uuid != AssetBlacklistPolicy.zeroUUID {
                    return uuid
                }
            }
        }
        if obj.responds(to: NSSelectorFromString("nameValues")),
           let raw = obj.value(forKey: "nameValues") as? String {
            for line in raw.components(separatedBy: .newlines) {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 5,
                   parts[0].caseInsensitiveCompare("AttachItemID") == .orderedSame,
                   let uuid = UUID(uuidString: String(parts[4])),
                   uuid != AssetBlacklistPolicy.zeroUUID {
                    return uuid
                }
            }
        }
        return nil
    }

    private func isAttachedToSelf(
        obj: linkpoint_base.SimObject,
        selfLocalId: Int64?,
        session: ViewerSession
    ) -> Bool {
        guard let selfLocalId else { return obj.parentId != 0 }
        if Int64(obj.parentId) == selfLocalId { return true }
        var currentParent = obj.parentId
        var hops = 0
        while currentParent != 0 && hops < 16 {
            if Int64(currentParent) == selfLocalId { return true }
            guard let parent = session.scene.get(localId: currentParent) else { return false }
            currentParent = parent.parentId
            hops += 1
        }
        return false
    }

    private func resolveHasParticles(for obj: linkpoint_base.SimObject) -> Bool {
        let rawObj = obj as NSObject
        for key in ["particles", "particleSystem"] where rawObj.responds(to: NSSelectorFromString(key)) {
            if rawObj.value(forKey: key) != nil {
                return true
            }
        }
        return false
    }

    private func resolveIsLight(for obj: linkpoint_base.SimObject) -> Bool {
        let rawObj = obj as NSObject
        for key in ["isLight", "hasLight"] where rawObj.responds(to: NSSelectorFromString(key)) {
            if let flag = rawObj.value(forKey: key) as? NSNumber {
                return flag.boolValue
            }
        }
        if rawObj.responds(to: NSSelectorFromString("lightParams")),
           rawObj.value(forKey: "lightParams") != nil {
            return true
        }
        return false
    }

    private func resolveFlexibleParams(for obj: linkpoint_base.SimObject) -> FlexibleParams? {
        let rawObj = obj as NSObject
        if rawObj.responds(to: NSSelectorFromString("flexibleParams")),
           let flexObj = rawObj.value(forKey: "flexibleParams") as? NSObject {
            let softness = (flexObj.responds(to: NSSelectorFromString("softness"))
                ? (flexObj.value(forKey: "softness") as? NSNumber)?.intValue : nil) ?? 2
            let gravity = (flexObj.responds(to: NSSelectorFromString("gravity"))
                ? (flexObj.value(forKey: "gravity") as? NSNumber)?.floatValue : nil) ?? 0.3
            let drag = (flexObj.responds(to: NSSelectorFromString("drag"))
                ? (flexObj.value(forKey: "drag") as? NSNumber)?.floatValue : nil) ?? 2.0
            let wind = (flexObj.responds(to: NSSelectorFromString("wind"))
                ? (flexObj.value(forKey: "wind") as? NSNumber)?.floatValue : nil) ?? 0
            let tension = (flexObj.responds(to: NSSelectorFromString("tension"))
                ? (flexObj.value(forKey: "tension") as? NSNumber)?.floatValue : nil) ?? 1.0
            return FlexibleParams(
                softness: softness,
                gravity: gravity,
                drag: drag,
                wind: wind,
                tension: tension
            )
        }
        for key in ["hasFlexible", "isFlexible"] where rawObj.responds(to: NSSelectorFromString(key)) {
            if let flag = rawObj.value(forKey: key) as? NSNumber, flag.boolValue {
                return FlexibleParams()
            }
        }
        return nil
    }

    private func resolveClickAction(_ obj: linkpoint_base.SimObject) -> Int {
        guard !obj.isAvatar else { return 0 }
        return Self.dynamicIntProperty(
            obj as NSObject,
            keys: ["clickAction", "getClickAction"]
        ) ?? 0
    }

    private struct ResolvedBeaconFlags {
        let isPhysical: Bool
        let isScripted: Bool
        let isTouchScripted: Bool
        let hasSound: Bool
        let hasMedia: Bool
    }

    /// Extracts Second Life prim update flags (`USE_PHYSICS`, `SCRIPTED`, `HANDLE_TOUCH`),
    /// attached sound presence, and Media-on-a-Prim (MOAP) URLs for the six-category Beacons pass.
    private func resolveBeaconFlags(
        for obj: linkpoint_base.SimObject,
        clickAction: Int
    ) -> ResolvedBeaconFlags {
        guard !obj.isAvatar else {
            return ResolvedBeaconFlags(
                isPhysical: false,
                isScripted: false,
                isTouchScripted: false,
                hasSound: false,
                hasMedia: false
            )
        }
        let nsObj = obj as NSObject
        let updateFlags = Self.dynamicIntProperty(
            nsObj,
            keys: ["updateFlags", "flags", "objectFlags", "primFlags"]
        ) ?? 0
        // Second Life PrimFlags bitmask constants (LL_FLAGS):
        // USE_PHYSICS = 0x00000001, SCRIPTED = 0x00000008, HANDLE_TOUCH = 0x00000080.
        let isPhysical = Self.dynamicBoolProperty(nsObj, keys: ["isPhysical", "usePhysics"])
            || (updateFlags & 0x00000001) != 0
        let isScripted = Self.dynamicBoolProperty(nsObj, keys: ["isScripted", "scripted"])
            || (updateFlags & 0x00000008) != 0
        let handleTouch = Self.dynamicBoolProperty(nsObj, keys: ["hasTouchHandler", "handleTouch", "isTouchable"])
            || (updateFlags & 0x00000080) != 0
        let isTouchScripted = handleTouch || clickAction == 1
        let soundUrlOrId = Self.dynamicStringProperty(nsObj, keys: ["soundId", "attachedSoundId"])
        let hasSound = Self.dynamicBoolProperty(nsObj, keys: ["hasSound", "hasAttachedSound"])
            || (soundUrlOrId.map { !$0.isEmpty && $0 != "00000000-0000-0000-0000-000000000000" } ?? false)
        let mediaUrl = Self.dynamicStringProperty(nsObj, keys: ["mediaUrl", "mediaURL"])
        let hasMedia = Self.dynamicBoolProperty(nsObj, keys: ["hasMedia", "hasPrimMedia"])
            || (mediaUrl.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false)
        return ResolvedBeaconFlags(
            isPhysical: isPhysical,
            isScripted: isScripted,
            isTouchScripted: isTouchScripted,
            hasSound: hasSound,
            hasMedia: hasMedia
        )
    }

    private func resolveHoverTextColor(_ obj: linkpoint_base.SimObject) -> SIMD4<Float> {
        guard obj.responds(to: NSSelectorFromString("textColor")),
              let raw = obj.value(forKey: "textColor") as? NSObject else {
            return SIMD4<Float>(1.0, 1.0, 1.0, 1.0)
        }
        func normalizedChannel(_ key: String, fallback: Float) -> Float {
            guard raw.responds(to: NSSelectorFromString(key)),
                  let value = (raw.value(forKey: key) as? NSNumber)?.floatValue,
                  value.isFinite else {
                return fallback
            }
            return value > 1.0 ? min(max(value / 255.0, 0), 1) : min(max(value, 0), 1)
        }
        return SIMD4<Float>(
            normalizedChannel("r", fallback: 1.0),
            normalizedChannel("g", fallback: 1.0),
            normalizedChannel("b", fallback: 1.0),
            normalizedChannel("a", fallback: 1.0)
        )
    }

    private func resolveTextureAnim(_ obj: linkpoint_base.SimObject) -> WorldPrimTextureAnim? {
        guard obj.responds(to: NSSelectorFromString("textureAnim")),
              let raw = obj.value(forKey: "textureAnim") as? NSObject else {
            return nil
        }
        let mode = UInt8(truncatingIfNeeded: (raw.value(forKey: "mode") as? NSNumber)?.intValue ?? 0)
        guard (mode & WorldPrimTextureAnim.modeAnimOn) != 0 else { return nil }
        let face = (raw.value(forKey: "face") as? NSNumber)?.intValue ?? WorldPrimTextureAnim.allSidesFace
        let sizeX = UInt8(truncatingIfNeeded: max((raw.value(forKey: "sizeX") as? NSNumber)?.intValue ?? 1, 1))
        let sizeY = UInt8(truncatingIfNeeded: max((raw.value(forKey: "sizeY") as? NSNumber)?.intValue ?? 1, 1))
        let start = (raw.value(forKey: "start") as? NSNumber)?.floatValue ?? 0
        let length = (raw.value(forKey: "length") as? NSNumber)?.floatValue ?? 0
        let rate = (raw.value(forKey: "rate") as? NSNumber)?.floatValue ?? 0
        return WorldPrimTextureAnim(
            mode: mode,
            face: face,
            sizeX: sizeX,
            sizeY: sizeY,
            start: start,
            length: length,
            rate: rate
        )
    }

    private func resolveObjectVelocity(_ obj: linkpoint_base.SimObject) -> SIMD3<Float> {
        guard obj.responds(to: NSSelectorFromString("velocity")),
              let raw = obj.value(forKey: "velocity") as? NSObject else {
            return SIMD3<Float>(0, 0, 0)
        }
        let vx = (raw.responds(to: NSSelectorFromString("x")) ? (raw.value(forKey: "x") as? NSNumber)?.floatValue : nil) ?? 0
        let vy = (raw.responds(to: NSSelectorFromString("y")) ? (raw.value(forKey: "y") as? NSNumber)?.floatValue : nil) ?? 0
        let vz = (raw.responds(to: NSSelectorFromString("z")) ? (raw.value(forKey: "z") as? NSNumber)?.floatValue : nil) ?? 0
        return SIMD3<Float>(vx, vy, vz)
    }

    private func inferAvatarFlying(
        obj: linkpoint_base.SimObject,
        worldPos: SIMD3<Float>,
        scaleZ: Float,
        parentId: Int64,
        terrainHeights: [Float]
    ) -> Bool {
        // Seated avatars (attached to a seat prim) are not flying.
        if parentId != 0 { return false }
        for key in ["isFlying", "flying"] where obj.responds(to: NSSelectorFromString(key)) {
            if let flag = obj.value(forKey: key) as? NSNumber {
                return flag.boolValue
            }
        }
        let feetZ = worldPos.z - (max(scaleZ, 0.5) * 0.5)
        let groundZ: Float
        if terrainHeights.count >= 256 * 256 {
            let ix = min(max(Int(worldPos.x.rounded()), 0), 255)
            let iy = min(max(Int(worldPos.y.rounded()), 0), 255)
            groundZ = terrainHeights[iy * 256 + ix]
        } else {
            groundZ = WorldProceduralGeometry.terrainHeight(x: worldPos.x, y: worldPos.y)
        }
        return feetZ - groundZ > 1.25
    }

    /// Session 1843: base `TextureEntry` -> Swift
    /// `TextureEntry`, field for field (default face +
    /// every explicit face, media/texgen/bump/shiny/glow
    /// included) so re-encoding for `ObjectImage`
    /// preserves the prim's untouched faces. A texture
    /// id that does not parse becomes the null id; a
    /// short colour array pads white, matching the wire
    /// reader's defaults.
    private func swiftTextureEntry(
        from base: linkpoint_base.TextureEntry
    ) -> TextureEntry {
        func face(
            _ raw: linkpoint_base.FaceAppearance
        ) -> FaceAppearance {
            let color: [Float] = (0 ..< 4).map { index in
                index < raw.color.size
                    ? raw.color.get(index: Int32(index)) : 1
            }
            return FaceAppearance(
                textureId: UUID(
                    uuidString: "\(raw.textureId)"
                ) ?? FaceAppearance.nullId,
                color: color,
                repeatU: raw.repeatU, repeatV: raw.repeatV,
                glow: raw.glow,
                offsetU: raw.offsetU, offsetV: raw.offsetV,
                rotation: raw.rotation,
                fullbright: raw.fullbright,
                bump: Int(raw.bump), shiny: Int(raw.shiny),
                hasMedia: raw.hasMedia,
                texGen: Int(raw.texGen)
            )
        }
        var faces: [Int: FaceAppearance] = [:]
        for rawIndex in base.explicitFaces {
            let index = Int(truncating: rawIndex)
            faces[index] = face(base.face(i: Int32(index)))
        }
        return TextureEntry(
            defaultFace: face(base.default_), faces: faces
        )
    }

    private func resolveFaceAppearances(
        for obj: linkpoint_base.SimObject,
        session: ViewerSession,
        selfAgentUuid: UUID? = nil
    ) -> (defaultTextureId: UUID?, faces: [Int: WorldPrimFaceAppearance]) {
        guard let textures = obj.textures else {
            return (nil, [:])
        }

        var resolver: linkpoint_base.AppearanceTextures?
        var ownerAgentUuid: UUID?
        if obj.isAvatar, let fullId = obj.fullId {
            resolver = session.appearances.appearance(agentId: fullId)?.textures
            ownerAgentUuid = UUID(uuidString: "\(fullId)")
        } else if obj.parentId != 0,
                  let parent = session.scene.get(localId: obj.parentId),
                  parent.isAvatar,
                  let parentId = parent.fullId {
            resolver = session.appearances.appearance(agentId: parentId)?.textures
            ownerAgentUuid = UUID(uuidString: "\(parentId)")
        }

        let effectiveSelfUuid = selfAgentUuid ?? commerceInventoryStore.selfId
        let isSelfOwned = effectiveSelfUuid != nil && ownerAgentUuid == effectiveSelfUuid
        let localRegistry = commerceInventoryStore.localTextureRegistry

        func validTextureUuid(_ raw: linkpoint_base.Uuid, faceIndex: Int? = nil) -> UUID? {
            if isSelfOwned {
                if let rawUuid = UUID(uuidString: "\(raw)"),
                   let bomSlot = AvatarTextureSlots.bomUUIDToSlot[rawUuid],
                   let localOverride = localRegistry.resolveBomOverride(bakedSlot: bomSlot) {
                    return localOverride
                }
                if obj.isAvatar,
                   let faceIndex,
                   let localOverride = localRegistry.resolveBomOverride(bakedSlot: faceIndex) {
                    return localOverride
                }
            }
            let resolved = resolver?.resolveBakedTextureId(id: raw) ?? raw
            guard let uuid = UUID(uuidString: "\(resolved)"),
                  !AvatarTextureSlots.isUnsetTexture(uuid),
                  uuid != FaceAppearance.blankId else {
                return nil
            }
            return uuid
        }

        let defaultTex = validTextureUuid(textures.default_.textureId)
        let objectMaterialIds = extractMaterialIds(from: obj)
        var faces: [Int: WorldPrimFaceAppearance] = [:]
        let explicitIndices = Set(textures.explicitFaces.map { Int(truncating: $0) })
        var allFaceIndices = explicitIndices.union(Set(objectMaterialIds.keys))
        if obj.isAvatar && isSelfOwned {
            for binding in localRegistry.activeBomBindings {
                allFaceIndices.insert(binding.bakedSlot)
            }
        }

        for idx in allFaceIndices {
            let rawFace = textures.face(i: Int32(idx))
            let texId = validTextureUuid(rawFace.textureId, faceIndex: idx) ?? defaultTex
            var faceColor = SIMD4<Float>(1, 1, 1, 1)
            var repU: Float = 1
            var repV: Float = 1
            var offU: Float = 0
            var offV: Float = 0
            var rot: Float = 0
            var fullbright = false
            var glow: Float = 0
            var bump: Int = 0
            var shiny: Int = 0
            var texGen: Int = 0
            if let rawObj = rawFace as AnyObject as? NSObject {
                let r = (rawObj.responds(to: NSSelectorFromString("colorR"))
                    ? (rawObj.value(forKey: "colorR") as? NSNumber)?.floatValue : nil) ?? 1
                let g = (rawObj.responds(to: NSSelectorFromString("colorG"))
                    ? (rawObj.value(forKey: "colorG") as? NSNumber)?.floatValue : nil) ?? 1
                let b = (rawObj.responds(to: NSSelectorFromString("colorB"))
                    ? (rawObj.value(forKey: "colorB") as? NSNumber)?.floatValue : nil) ?? 1
                let a = (rawObj.responds(to: NSSelectorFromString("colorA"))
                    ? (rawObj.value(forKey: "colorA") as? NSNumber)?.floatValue : nil) ?? 1
                faceColor = SIMD4<Float>(r, g, b, a)
                repU = (rawObj.responds(to: NSSelectorFromString("repeatU"))
                    ? (rawObj.value(forKey: "repeatU") as? NSNumber)?.floatValue : nil) ?? 1
                repV = (rawObj.responds(to: NSSelectorFromString("repeatV"))
                    ? (rawObj.value(forKey: "repeatV") as? NSNumber)?.floatValue : nil) ?? 1
                offU = (rawObj.responds(to: NSSelectorFromString("offsetU"))
                    ? (rawObj.value(forKey: "offsetU") as? NSNumber)?.floatValue : nil) ?? 0
                offV = (rawObj.responds(to: NSSelectorFromString("offsetV"))
                    ? (rawObj.value(forKey: "offsetV") as? NSNumber)?.floatValue : nil) ?? 0
                rot = (rawObj.responds(to: NSSelectorFromString("rotation"))
                    ? (rawObj.value(forKey: "rotation") as? NSNumber)?.floatValue : nil) ?? 0
                fullbright = (rawObj.responds(to: NSSelectorFromString("fullbright"))
                    ? (rawObj.value(forKey: "fullbright") as? NSNumber)?.boolValue : nil) ?? false
                glow = (rawObj.responds(to: NSSelectorFromString("glow"))
                    ? (rawObj.value(forKey: "glow") as? NSNumber)?.floatValue : nil) ?? 0
                if rawObj.responds(to: NSSelectorFromString("bump")) {
                    bump = (rawObj.value(forKey: "bump") as? NSNumber)?.intValue ?? 0
                } else if rawObj.responds(to: NSSelectorFromString("bumpiness")) {
                    bump = (rawObj.value(forKey: "bumpiness") as? NSNumber)?.intValue ?? 0
                }
                if rawObj.responds(to: NSSelectorFromString("shiny")) {
                    shiny = (rawObj.value(forKey: "shiny") as? NSNumber)?.intValue ?? 0
                } else if rawObj.responds(to: NSSelectorFromString("shininess")) {
                    shiny = (rawObj.value(forKey: "shininess") as? NSNumber)?.intValue ?? 0
                }
                if rawObj.responds(to: NSSelectorFromString("texGen")) {
                    texGen = (rawObj.value(forKey: "texGen") as? NSNumber)?.intValue ?? 0
                }
            }
            let pbrMaterialId = objectMaterialIds[idx]
            let pbrMaterial = pbrMaterialId.flatMap { resolveCachedPbrMaterial(id: $0, session: session) }
            faces[idx] = WorldPbrAppearanceResolver.resolve(
                faceIndex: idx,
                diffuseTextureId: texId,
                color: faceColor,
                repeatU: repU,
                repeatV: repV,
                offsetU: offU,
                offsetV: offV,
                rotation: rot,
                fullbright: fullbright,
                glow: glow,
                bump: bump,
                shiny: shiny,
                texGen: texGen,
                pbrMaterialId: pbrMaterialId,
                pbrMaterial: pbrMaterial
            )
        }
        return (defaultTex, faces)
    }

    private func extractMaterialIds(from obj: linkpoint_base.SimObject) -> [Int: UUID] {
        let rawObj = obj as NSObject
        guard rawObj.responds(to: NSSelectorFromString("materialIds")),
              let rawList = rawObj.value(forKey: "materialIds") as? [Any] else {
            return [:]
        }
        var result: [Int: UUID] = [:]
        for (idx, item) in rawList.enumerated() {
            if let uuid = UUID(uuidString: "\(item)"),
               uuid != FaceAppearance.nullId,
               uuid != FaceAppearance.blankId {
                result[idx] = uuid
            }
        }
        return result
    }

    private func resolveCachedPbrMaterial(
        id: UUID,
        session: ViewerSession
    ) -> WorldPbrMaterialInput? {
        let sessionObj = session as NSObject
        let fetcherObj: NSObject?
        if sessionObj.responds(to: NSSelectorFromString("materials")) {
            fetcherObj = sessionObj.value(forKey: "materials") as? NSObject
        } else if sessionObj.responds(to: NSSelectorFromString("materialFetcher")) {
            fetcherObj = sessionObj.value(forKey: "materialFetcher") as? NSObject
        } else {
            fetcherObj = nil
        }
        guard let fetcher = fetcherObj else { return nil }
        let peekSel = NSSelectorFromString("peekId:")
        let coreUuid = linkpoint_base.Uuid.companion.parse(text: id.uuidString)
        guard fetcher.responds(to: peekSel),
              let rawMat = fetcher.perform(peekSel, with: coreUuid)?.takeUnretainedValue() as? NSObject else {
            return nil
        }
        return decodeDynamicGltfMaterial(rawMat, materialId: id)
    }

    private func decodeDynamicGltfMaterial(_ matObj: NSObject, materialId: UUID) -> WorldPbrMaterialInput {
        func floatVal(_ key: String, fallback: Float) -> Float {
            guard matObj.responds(to: NSSelectorFromString(key)),
                  let num = matObj.value(forKey: key) as? NSNumber else {
                return fallback
            }
            return num.floatValue
        }
        func boolVal(_ key: String, fallback: Bool) -> Bool {
            guard matObj.responds(to: NSSelectorFromString(key)),
                  let num = matObj.value(forKey: key) as? NSNumber else {
                return fallback
            }
            return num.boolValue
        }
        func floatArray(_ key: String, count: Int, fallback: [Float]) -> [Float] {
            guard matObj.responds(to: NSSelectorFromString(key)),
                  let raw = matObj.value(forKey: key) else {
                return fallback
            }
            if let arr = raw as? [NSNumber], arr.count >= count {
                return arr.prefix(count).map(\.floatValue)
            }
            if let ka = raw as? KotlinFloatArray, ka.size >= count {
                return (0 ..< count).map { ka.get(index: Int32($0)) }
            }
            return fallback
        }
        func extractTransform(_ infoObj: NSObject) -> WorldPbrTextureTransform {
            let txObj: NSObject?
            if infoObj.responds(to: NSSelectorFromString("transform")) {
                txObj = infoObj.value(forKey: "transform") as? NSObject
            } else {
                txObj = infoObj
            }
            guard let t = txObj else { return .identity }
            let offU = (t.responds(to: NSSelectorFromString("offsetU"))
                ? (t.value(forKey: "offsetU") as? NSNumber)?.floatValue : nil) ?? 0
            let offV = (t.responds(to: NSSelectorFromString("offsetV"))
                ? (t.value(forKey: "offsetV") as? NSNumber)?.floatValue : nil) ?? 0
            let scU = (t.responds(to: NSSelectorFromString("scaleU"))
                ? (t.value(forKey: "scaleU") as? NSNumber)?.floatValue : nil) ?? 1
            let scV = (t.responds(to: NSSelectorFromString("scaleV"))
                ? (t.value(forKey: "scaleV") as? NSNumber)?.floatValue : nil) ?? 1
            let rot = (t.responds(to: NSSelectorFromString("rotation"))
                ? (t.value(forKey: "rotation") as? NSNumber)?.floatValue : nil) ?? 0
            return WorldPbrTextureTransform(offsetU: offU, offsetV: offV, scaleU: scU, scaleV: scV, rotation: rot)
        }
        func extractSlot(_ keys: [String]) -> (UUID?, WorldPbrTextureTransform) {
            for key in keys where matObj.responds(to: NSSelectorFromString(key)) {
                guard let val = matObj.value(forKey: key) else { continue }
                if let infoObj = val as? NSObject,
                   infoObj.responds(to: NSSelectorFromString("textureId")),
                   let rawId = infoObj.value(forKey: "textureId"),
                   let uuid = UUID(uuidString: "\(rawId)"),
                   uuid != FaceAppearance.nullId,
                   uuid != FaceAppearance.blankId {
                    return (uuid, extractTransform(infoObj))
                }
                if let uuid = UUID(uuidString: "\(val)"),
                   uuid != FaceAppearance.nullId,
                   uuid != FaceAppearance.blankId {
                    return (uuid, .identity)
                }
            }
            return (nil, .identity)
        }

        let baseColorArr = floatArray("baseColorFactor", count: 4, fallback: [1, 1, 1, 1])
        let emissiveArr = floatArray("emissiveFactor", count: 3, fallback: [0, 0, 0])
        let alphaModeStr: String? = matObj.responds(to: NSSelectorFromString("alphaMode"))
            ? (matObj.value(forKey: "alphaMode").map { "\($0)" }) : nil
        let (baseTex, baseTx) = extractSlot(["baseColorTexture", "baseColor"])
        let (normTex, normTx) = extractSlot(["normalTexture", "normal"])
        let (mrTex, mrTx) = extractSlot(["metallicRoughnessTexture", "metallicRoughness"])
        let (emissiveTex, emissiveTx) = extractSlot(["emissiveTexture", "emissive"])

        return WorldPbrMaterialInput(
            materialId: materialId,
            baseColorTextureId: baseTex,
            normalTextureId: normTex,
            metallicRoughnessTextureId: mrTex,
            emissiveTextureId: emissiveTex,
            baseColorFactor: SIMD4<Float>(baseColorArr[0], baseColorArr[1], baseColorArr[2], baseColorArr[3]),
            roughnessFactor: floatVal("roughnessFactor", fallback: 1.0),
            metallicFactor: floatVal("metallicFactor", fallback: 1.0),
            emissiveFactor: SIMD3<Float>(emissiveArr[0], emissiveArr[1], emissiveArr[2]),
            alphaMode: WorldPbrAppearanceResolver.parseAlphaMode(alphaModeStr),
            alphaCutoff: floatVal("alphaCutoff", fallback: 0.5),
            doubleSided: boolVal("doubleSided", fallback: false),
            baseColorTransform: baseTx,
            normalTransform: normTx,
            metallicRoughnessTransform: mrTx,
            emissiveTransform: emissiveTx
        )
    }

    private func resolveTerrainMetadata(session: ViewerSession) -> WorldTerrainMetadata {
        let regionObj = latestCoreRegionInfo as NSObject?
        let sessionObj = session as NSObject
        let terrainInfoObj: NSObject?
        if let regionObj, regionObj.responds(to: NSSelectorFromString("terrainInfo")) {
            terrainInfoObj = regionObj.value(forKey: "terrainInfo") as? NSObject
        } else if sessionObj.responds(to: NSSelectorFromString("terrainInfo")) {
            terrainInfoObj = sessionObj.value(forKey: "terrainInfo") as? NSObject
        } else {
            terrainInfoObj = nil
        }
        guard let info = terrainInfoObj else {
            return .default
        }

        func readFloatList(_ key: String, fallback: [Float]) -> [Float] {
            guard info.responds(to: NSSelectorFromString(key)),
                  let raw = info.value(forKey: key) else {
                return fallback
            }
            if let arr = raw as? [NSNumber], !arr.isEmpty {
                return arr.map(\.floatValue)
            }
            if let ka = raw as? KotlinFloatArray, ka.size > 0 {
                return (0 ..< Int(ka.size)).map { ka.get(index: Int32($0)) }
            }
            return fallback
        }
        func readUuidList(_ key: String) -> [UUID?] {
            guard info.responds(to: NSSelectorFromString(key)),
                  let raw = info.value(forKey: key) as? [Any] else {
                return []
            }
            return raw.map { item in
                guard let uuid = UUID(uuidString: "\(item)"),
                      uuid != FaceAppearance.nullId,
                      uuid != FaceAppearance.blankId else {
                    return nil
                }
                return uuid
            }
        }

        let startHeights = readFloatList("startHeights", fallback: WorldTerrainMetadata.defaultStartHeights)
        let heightRanges = readFloatList("heightRanges", fallback: WorldTerrainMetadata.defaultHeightRanges)
        let detailIds = readUuidList("detailIds")
        let materialIds = readUuidList("materialIds")

        var layers: [WorldTerrainLayerPbrMetadata] = []
        layers.reserveCapacity(4)
        for i in 0 ..< 4 {
            let diffuseId = i < detailIds.count ? detailIds[i] : nil
            let pbrMat = (i < materialIds.count ? materialIds[i] : nil)
                .flatMap { resolveCachedPbrMaterial(id: $0, session: session) }
            layers.append(WorldTerrainLayerPbrMetadata(
                diffuseTextureId: pbrMat?.baseColorTextureId ?? diffuseId,
                normalTextureId: pbrMat?.normalTextureId,
                metallicRoughnessTextureId: pbrMat?.metallicRoughnessTextureId,
                roughnessFactor: pbrMat?.roughnessFactor ?? 0.9,
                metallicFactor: pbrMat?.metallicFactor ?? 0.0,
                baseTransform: pbrMat?.baseColorTransform ?? .identity,
                normalTransform: pbrMat?.normalTransform ?? .identity,
                mrTransform: pbrMat?.metallicRoughnessTransform ?? .identity
            ))
        }

        return WorldTerrainMetadata(
            startHeights: startHeights,
            heightRanges: heightRanges,
            layers: layers
        )
    }

    private func resolveParticleEmitter(
        for obj: linkpoint_base.SimObject,
        localId: Int64,
        origin: SIMD3<Float>,
        rotation: simd_quatf
    ) -> WorldParticleEmitterSpec? {
        let rawObj = obj as NSObject
        if rawObj.responds(to: NSSelectorFromString("particleSystem")),
           let psObj = rawObj.value(forKey: "particleSystem") as? NSObject {
            let burstCount = (psObj.responds(to: NSSelectorFromString("burstPartCount"))
                ? (psObj.value(forKey: "burstPartCount") as? NSNumber)?.intValue : nil) ?? 0
            guard burstCount > 0 else { return nil }
            func num(_ key: String, fallback: Float) -> Float {
                guard psObj.responds(to: NSSelectorFromString(key)),
                      let v = psObj.value(forKey: key) as? NSNumber else { return fallback }
                return v.floatValue
            }
            func u32(_ key: String) -> UInt32 {
                guard psObj.responds(to: NSSelectorFromString(key)),
                      let v = psObj.value(forKey: key) as? NSNumber else { return 0 }
                return v.uint32Value
            }
            func vec3(_ key: String) -> SIMD3<Float> {
                guard psObj.responds(to: NSSelectorFromString(key)),
                      let v = psObj.value(forKey: key) as? NSObject else { return .zero }
                let x = (v.responds(to: NSSelectorFromString("x")) ? (v.value(forKey: "x") as? NSNumber)?.floatValue : nil) ?? 0
                let y = (v.responds(to: NSSelectorFromString("y")) ? (v.value(forKey: "y") as? NSNumber)?.floatValue : nil) ?? 0
                let z = (v.responds(to: NSSelectorFromString("z")) ? (v.value(forKey: "z") as? NSNumber)?.floatValue : nil) ?? 0
                return SIMD3<Float>(x, y, z)
            }
            func rgba(_ key: String, fallback: SIMD4<Float>) -> SIMD4<Float> {
                guard psObj.responds(to: NSSelectorFromString(key)),
                      let raw = psObj.value(forKey: key) else { return fallback }
                if let arr = raw as? [NSNumber], arr.count >= 4 {
                    return SIMD4<Float>(arr[0].floatValue, arr[1].floatValue, arr[2].floatValue, arr[3].floatValue)
                }
                if let ka = raw as? KotlinFloatArray, ka.size >= 4 {
                    return SIMD4<Float>(ka.get(index: 0), ka.get(index: 1), ka.get(index: 2), ka.get(index: 3))
                }
                return fallback
            }
            let texUuid: UUID? = {
                guard psObj.responds(to: NSSelectorFromString("textureId")),
                      let raw = psObj.value(forKey: "textureId"),
                      let uuid = UUID(uuidString: "\(raw)"),
                      uuid != FaceAppearance.nullId,
                      uuid != FaceAppearance.blankId else { return nil }
                return uuid
            }()
            return WorldParticleEmitterSpec(
                localId: localId,
                origin: origin,
                rotation: rotation,
                partFlags: u32("partFlags"),
                pattern: Int(u32("pattern")),
                maxAge: num("maxAge", fallback: 0),
                startAge: num("startAge", fallback: 0),
                innerAngle: num("innerAngle", fallback: 0),
                outerAngle: num("outerAngle", fallback: 0.5),
                burstRate: num("burstRate", fallback: 0.1),
                burstRadius: num("burstRadius", fallback: 0),
                burstSpeedMin: num("burstSpeedMin", fallback: 0.5),
                burstSpeedMax: num("burstSpeedMax", fallback: 1.5),
                burstPartCount: burstCount,
                angularVelocity: vec3("angularVelocity"),
                partAcceleration: vec3("partAcceleration"),
                textureId: texUuid,
                dataFlags: u32("dataFlags"),
                partMaxAge: num("partMaxAge", fallback: 2.0),
                startColor: rgba("startColor", fallback: SIMD4<Float>(1, 1, 1, 1)),
                endColor: rgba("endColor", fallback: SIMD4<Float>(1, 1, 1, 0)),
                startScaleX: num("startScaleX", fallback: 0.25),
                startScaleY: num("startScaleY", fallback: 0.25),
                endScaleX: num("endScaleX", fallback: 0.25),
                endScaleY: num("endScaleY", fallback: 0.25)
            )
        }
        if rawObj.responds(to: NSSelectorFromString("psBlock")),
           let rawBytes = rawObj.value(forKey: "psBlock") as? KotlinByteArray,
           rawBytes.size >= WorldParticleEmitterSpec.legacyBlockSize {
            return WorldParticleEmitterSpec.parse(
                psBlock: KotlinByteArrayBridge.data(from: rawBytes),
                localId: localId,
                origin: origin,
                rotation: rotation
            )
        }
        return nil
    }

    // MARK: - Device ID & MFA Hash (Keychain)

    private var deviceId: String {
        KeychainStore.shared.readOrCreate(
            service: "linkpoint.device-id",
            account: "device"
        ) {
            UUID().uuidString
        }
    }

    private func mfaHash(gridKey: String, name: String) -> String {
        KeychainStore.shared.read(
            service: MfaHardeningPolicy.mfaHashService,
            account: MfaHardeningPolicy.mfaHashAccount(gridKey: gridKey, name: name)
        ) ?? ""
    }

    private func saveMfaHash(_ hash: String, gridKey: String, name: String) {
        KeychainStore.shared.write(
            hash,
            service: MfaHardeningPolicy.mfaHashService,
            account: MfaHardeningPolicy.mfaHashAccount(gridKey: gridKey, name: name)
        )
    }

    private func deleteMfaHash(gridKey: String, name: String) {
        KeychainStore.shared.delete(
            service: MfaHardeningPolicy.mfaHashService,
            account: MfaHardeningPolicy.mfaHashAccount(gridKey: gridKey, name: name)
        )
    }

    // MARK: - Session Scope & CachingHttp Factories

    /// Prefers `ShellScopeKt.linkpointSessionScope()` (`CoroutineScope(SupervisorJob() + Dispatchers.Default)`)
    /// once `linkpoint-base` exports it, falling back to `ShellScopeKt.linkpointMainScope()`
    /// against older pinned `linkpoint-base.rev` builds.
    private static func makeSessionScope() -> Kotlinx_coroutines_coreCoroutineScope {
        let selector = NSSelectorFromString("linkpointSessionScope")
        if let scopeClass = ShellScopeKt.self as AnyClass as? NSObject.Type,
           scopeClass.responds(to: selector),
           let scope = scopeClass.perform(selector)?.takeUnretainedValue() as? Kotlinx_coroutines_coreCoroutineScope {
            return scope
        }
        return ShellScopeKt.linkpointMainScope()
    }

    private static let builtInGridKeys: Set<String> = [
        "agni",
        "aditi",
        "osgrid",
        "kitely",
        LocalRegion.gridKey,
        "opensim-local",
    ]

    private static func endpointPolicy(for grid: linkpoint_base.Grid) -> EndpointSecurityPolicy {
        let localKey = grid.key == LocalRegion.gridKey ? LocalRegion.gridKey : "opensim-local"
        let isCustom = !builtInGridKeys.contains(grid.key)
        return EndpointSecurityPolicy.policyForGrid(
            key: grid.key,
            localKey: localKey,
            isCustom: isCustom,
            loginUrl: grid.loginUrl
        )
    }

    private static func makeLoginHttpClient(for grid: linkpoint_base.Grid) -> CachingHttpBridgeAdapter {
        let disabledCache = DiskByteCache(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("linkpoint-login-nocache", isDirectory: true),
            maxBytes: 0,
            enabled: false
        )
        let client = CachingHttp(
            diskCache: disabledCache,
            endpointPolicy: endpointPolicy(for: grid)
        )
        return CachingHttpBridgeAdapter(
            client: client,
            defaultMaxResponseBytes: HttpResponseCapPolicy.maxLoginResponseBytes
        )
    }

    private func makeSessionHttpClient(
        grid: linkpoint_base.Grid,
        name: String
    ) -> CachingHttpBridgeAdapter {
        let downloadsCache = renderingSettingsStore.ensureDownloadsCache(
            gridKey: grid.key,
            name: name
        )
        let client = CachingHttp(
            diskCache: downloadsCache,
            endpointPolicy: Self.endpointPolicy(for: grid)
        )
        return CachingHttpBridgeAdapter(
            client: client,
            defaultMaxResponseBytes: HttpResponseCapPolicy.defaultMaxResponseBytes
        )
    }

    private static func extractTooLargeError(
        from error: Error?,
        adapter: CachingHttpBridgeAdapter
    ) -> HttpResponseTooLarge? {
        if let direct = error as? HttpResponseTooLarge {
            return direct
        }
        if let nsError = error as NSError?,
           let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? HttpResponseTooLarge {
            return underlying
        }
        return adapter.takeLastTooLargeError()
    }
}

/// Bridges `CachingHttp` (with `EndpointSecurityPolicy` and `HttpResponseCapPolicy`
/// streaming bounds) into `linkpoint_base.Http`.
private final class CachingHttpBridgeAdapter: NSObject, linkpoint_base.Http, @unchecked Sendable {
    private let client: CachingHttp
    private let defaultMaxResponseBytes: Int
    private let errorLock = NSLock()
    private let taskTracker = AbortableHttpTaskTracker()
    private var lastTooLargeError: HttpResponseTooLarge?

    init(
        client: CachingHttp,
        defaultMaxResponseBytes: Int = HttpResponseCapPolicy.defaultMaxResponseBytes
    ) {
        self.client = client
        self.defaultMaxResponseBytes = defaultMaxResponseBytes
    }

    /// Immediately cancels every in-flight HTTP request task owned by this
    /// adapter and suppresses late completions.
    func cancelActiveRequests() {
        taskTracker.cancelAll()
    }

    func takeLastTooLargeError() -> HttpResponseTooLarge? {
        errorLock.lock()
        let captured = lastTooLargeError
        lastTooLargeError = nil
        errorLock.unlock()
        return captured
    }

    private func recordIfTooLarge(_ error: Error) {
        guard let tooLarge = error as? HttpResponseTooLarge else { return }
        errorLock.lock()
        lastTooLargeError = tooLarge
        errorLock.unlock()
    }

    private func timeoutInterval(for timeoutMs: Int32) -> TimeInterval? {
        timeoutMs > 0 ? TimeInterval(timeoutMs) / 1_000.0 : nil
    }

    func get(
        url: String,
        headers: [String: String],
        timeoutMs: Int32,
        completionHandler: @escaping (linkpoint_base.HttpResponse?, Error?) -> Void
    ) {
        let timeout = timeoutInterval(for: timeoutMs)
        taskTracker.run { [client, defaultMaxResponseBytes] shouldDeliver in
            do {
                let parsedUrl = try EndpointSecurityPolicy.parseHttpUrl(url)
                let (status, data) = try await client.get(
                    url: parsedUrl,
                    headers: headers,
                    timeoutInterval: timeout,
                    maxResponseBytes: defaultMaxResponseBytes
                )
                guard shouldDeliver() else { return }
                completionHandler(
                    linkpoint_base.HttpResponse(
                        status: Int32(status),
                        body: Self.kotlinByteArray(from: data)
                    ),
                    nil
                )
            } catch {
                self.recordIfTooLarge(error)
                guard shouldDeliver() else { return }
                completionHandler(nil, error)
            }
        }
    }

    func post(
        url: String,
        body: KotlinByteArray,
        contentType: String,
        headers: [String: String],
        timeoutMs: Int32,
        completionHandler: @escaping (linkpoint_base.HttpResponse?, Error?) -> Void
    ) {
        let bodyData = Self.data(from: body)
        let timeout = timeoutInterval(for: timeoutMs)
        taskTracker.run { [client, defaultMaxResponseBytes] shouldDeliver in
            do {
                let parsedUrl = try EndpointSecurityPolicy.parseHttpUrl(url)
                let (status, data) = try await client.post(
                    url: parsedUrl,
                    body: bodyData,
                    contentType: contentType,
                    headers: headers,
                    timeoutInterval: timeout,
                    maxResponseBytes: defaultMaxResponseBytes
                )
                guard shouldDeliver() else { return }
                completionHandler(
                    linkpoint_base.HttpResponse(
                        status: Int32(status),
                        body: Self.kotlinByteArray(from: data)
                    ),
                    nil
                )
            } catch {
                self.recordIfTooLarge(error)
                guard shouldDeliver() else { return }
                completionHandler(nil, error)
            }
        }
    }

    func request(
        method: String,
        url: String,
        body: KotlinByteArray?,
        contentType: String?,
        headers: [String: String],
        timeoutMs: Int32,
        completionHandler: @escaping (linkpoint_base.HttpResponse?, Error?) -> Void
    ) {
        let bodyData = body.map(Self.data(from:))
        let timeout = timeoutInterval(for: timeoutMs)
        taskTracker.run { [client, defaultMaxResponseBytes] shouldDeliver in
            do {
                let parsedUrl = try EndpointSecurityPolicy.parseHttpUrl(url)
                let (status, data) = try await client.request(
                    method: method,
                    url: parsedUrl,
                    body: bodyData,
                    contentType: contentType,
                    headers: headers,
                    timeoutInterval: timeout,
                    maxResponseBytes: defaultMaxResponseBytes
                )
                guard shouldDeliver() else { return }
                completionHandler(
                    linkpoint_base.HttpResponse(
                        status: Int32(status),
                        body: Self.kotlinByteArray(from: data)
                    ),
                    nil
                )
            } catch {
                self.recordIfTooLarge(error)
                guard shouldDeliver() else { return }
                completionHandler(nil, error)
            }
        }
    }

    // Base pin 4fa5741c added explicit-cap overloads to
    // linkpoint_base.Http; Kotlin default implementations do not
    // satisfy the Swift protocol, so the adapter implements them
    // with the caller's cap enforced by CachingHttp streaming.
    // A non-positive cap is rejected before sending, matching
    // the base contract.
    private func explicitCap(_ maxResponseBytes: Int32) -> Int? {
        maxResponseBytes > 0 ? Int(maxResponseBytes) : nil
    }

    private func rejectNonPositiveCap(
        completionHandler: @escaping (linkpoint_base.HttpResponse?, Error?) -> Void
    ) {
        completionHandler(
            nil,
            NSError(
                domain: "LinkpointHttp",
                code: -1,
                userInfo: [
                    NSLocalizedDescriptionKey: "maxResponseBytes must be positive",
                ]
            )
        )
    }

    func get(
        url: String,
        headers: [String: String],
        timeoutMs: Int32,
        maxResponseBytes: Int32,
        completionHandler: @escaping (linkpoint_base.HttpResponse?, Error?) -> Void
    ) {
        guard let cap = explicitCap(maxResponseBytes) else {
            rejectNonPositiveCap(completionHandler: completionHandler)
            return
        }
        let timeout = timeoutInterval(for: timeoutMs)
        taskTracker.run { [client] shouldDeliver in
            do {
                let parsedUrl = try EndpointSecurityPolicy.parseHttpUrl(url)
                let (status, data) = try await client.get(
                    url: parsedUrl,
                    headers: headers,
                    timeoutInterval: timeout,
                    maxResponseBytes: cap
                )
                guard shouldDeliver() else { return }
                completionHandler(
                    linkpoint_base.HttpResponse(
                        status: Int32(status),
                        body: Self.kotlinByteArray(from: data)
                    ),
                    nil
                )
            } catch {
                self.recordIfTooLarge(error)
                guard shouldDeliver() else { return }
                completionHandler(nil, error)
            }
        }
    }

    func post(
        url: String,
        body: KotlinByteArray,
        contentType: String,
        headers: [String: String],
        timeoutMs: Int32,
        maxResponseBytes: Int32,
        completionHandler: @escaping (linkpoint_base.HttpResponse?, Error?) -> Void
    ) {
        guard let cap = explicitCap(maxResponseBytes) else {
            rejectNonPositiveCap(completionHandler: completionHandler)
            return
        }
        let bodyData = Self.data(from: body)
        let timeout = timeoutInterval(for: timeoutMs)
        taskTracker.run { [client] shouldDeliver in
            do {
                let parsedUrl = try EndpointSecurityPolicy.parseHttpUrl(url)
                let (status, data) = try await client.post(
                    url: parsedUrl,
                    body: bodyData,
                    contentType: contentType,
                    headers: headers,
                    timeoutInterval: timeout,
                    maxResponseBytes: cap
                )
                guard shouldDeliver() else { return }
                completionHandler(
                    linkpoint_base.HttpResponse(
                        status: Int32(status),
                        body: Self.kotlinByteArray(from: data)
                    ),
                    nil
                )
            } catch {
                self.recordIfTooLarge(error)
                guard shouldDeliver() else { return }
                completionHandler(nil, error)
            }
        }
    }

    func request(
        method: String,
        url: String,
        body: KotlinByteArray?,
        contentType: String?,
        headers: [String: String],
        timeoutMs: Int32,
        maxResponseBytes: Int32,
        completionHandler: @escaping (linkpoint_base.HttpResponse?, Error?) -> Void
    ) {
        guard let cap = explicitCap(maxResponseBytes) else {
            rejectNonPositiveCap(completionHandler: completionHandler)
            return
        }
        let bodyData = body.map(Self.data(from:))
        let timeout = timeoutInterval(for: timeoutMs)
        taskTracker.run { [client] shouldDeliver in
            do {
                let parsedUrl = try EndpointSecurityPolicy.parseHttpUrl(url)
                let (status, data) = try await client.request(
                    method: method,
                    url: parsedUrl,
                    body: bodyData,
                    contentType: contentType,
                    headers: headers,
                    timeoutInterval: timeout,
                    maxResponseBytes: cap
                )
                guard shouldDeliver() else { return }
                completionHandler(
                    linkpoint_base.HttpResponse(
                        status: Int32(status),
                        body: Self.kotlinByteArray(from: data)
                    ),
                    nil
                )
            } catch {
                self.recordIfTooLarge(error)
                guard shouldDeliver() else { return }
                completionHandler(nil, error)
            }
        }
    }

    private static func data(from bytes: KotlinByteArray) -> Data {
        KotlinByteArrayBridge.data(from: bytes)
    }

    private static func kotlinByteArray(from data: Data) -> KotlinByteArray {
        KotlinByteArrayBridge.kotlinByteArray(from: data)
    }
}

/// Shared bulk `Data` <-> `KotlinByteArray` conversion helper backed by
/// `linkpoint-base`'s `appleMain` `AppleByteArrayBridgeKt` (`NSData.create` /
/// `memcpy`), avoiding per-byte Objective-C interop loops.
enum KotlinByteArrayBridge {
    static func data(from bytes: KotlinByteArray) -> Data {
        guard bytes.size > 0 else { return Data() }
        return AppleByteArrayBridgeKt.byteArrayToNSData(bytes: bytes)
    }

    static func kotlinByteArray(from data: Data) -> KotlinByteArray {
        guard !data.isEmpty else { return KotlinByteArray(size: 0) }
        precondition(
            data.count <= Int(Int32.max),
            "Data length (\(data.count)) exceeds Int32.max (\(Int32.max))"
        )
        return AppleByteArrayBridgeKt.nsDataToByteArray(data: data)
    }
}

private enum ParcelAccessListFetchError: Error {
    case notConnected
    case unavailable
}

// MARK: - Live Resident Profile & Social Actions Bridge Helpers

private enum LiveProfileDetailWorkItem {
    case pick(linkpoint_base.ProfilePick)
    case classified(linkpoint_base.ClassifiedSummary)
}

private enum LiveProfileDetailResult: Sendable {
    case pick(ResidentProfilePick, failed: Bool)
    case classified(ResidentProfileClassified, failed: Bool)
    case cancelled
}

extension SessionBridge {
    fileprivate func fetchLiveResidentProfileSummary(
        id: UUID,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        guard let session,
              let coreId = Uuid.companion.parse(text: id.uuidString) else {
            completion(.failed("Not connected to Second Life."))
            return
        }
        Task { @MainActor in
            do {
                let properties = try await session.requestProfile(avatarId: coreId)
                let stored = session.profileStore.profileOf(id: coreId)
                guard let props = properties ?? stored?.properties else {
                    completion(.failed("No profile data was returned by this region."))
                    return
                }

                let partnerUuid = props.partnerId.flatMap { UUID(uuidString: "\($0)") }
                let imageUuid = UUID(uuidString: "\(props.imageId)")
                let flImageUuid = UUID(uuidString: "\(props.flImageId)")
                let details = ResidentProfileDetails(
                    bio: props.about.isEmpty ? nil : props.about,
                    firstLifeBio: props.flAbout.isEmpty ? nil : props.flAbout,
                    bornOn: props.bornOn.isEmpty ? nil : props.bornOn,
                    partnerId: partnerUuid == ResidentProfile.nilUUID ? nil : partnerUuid,
                    profileUrl: props.profileUrl.isEmpty ? nil : props.profileUrl,
                    imageId: imageUuid == ResidentProfile.nilUUID ? nil : imageUuid,
                    firstLifeImageId: flImageUuid == ResidentProfile.nilUUID ? nil : flImageUuid,
                    picks: [],
                    classifieds: [],
                    groups: [],
                    allowPublish: (props.flags & 0x01) != 0
                )
                completion(.live(details))
            } catch is CancellationError {
                return
            } catch {
                completion(.failed("Could not load profile: \(error.localizedDescription)"))
            }
        }
    }

    fileprivate func fetchLiveResidentProfile(
        id: UUID,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        guard let session,
              let coreId = Uuid.companion.parse(text: id.uuidString) else {
            completion(.failed("Not connected to Second Life."))
            return
        }
        Task { @MainActor in
            do {
                let storedBefore = session.profileStore.profileOf(id: coreId)
                let cachedPicks: [linkpoint_base.ProfilePick] = storedBefore?.picks ?? []
                let cachedClassifieds: [linkpoint_base.ClassifiedSummary] = storedBefore?.classifieds ?? []

                async let propertiesTask = session.requestProfile(avatarId: coreId)
                async let picksTask: (items: [linkpoint_base.ProfilePick], error: String?, cancelled: Bool) = {
                    if !cachedPicks.isEmpty {
                        return (cachedPicks, nil, false)
                    }
                    do {
                        return await (try session.requestPicks(avatarId: coreId), nil, false)
                    } catch is CancellationError {
                        return ([], nil, true)
                    } catch {
                        return ([], "Could not load picks. Check your connection and try again.", false)
                    }
                }()
                async let classifiedsTask: (items: [linkpoint_base.ClassifiedSummary], error: String?, cancelled: Bool) = {
                    if !cachedClassifieds.isEmpty {
                        return (cachedClassifieds, nil, false)
                    }
                    do {
                        return await (try session.requestClassifieds(avatarId: coreId), nil, false)
                    } catch is CancellationError {
                        return ([], nil, true)
                    } catch {
                        return ([], "Could not load classifieds. Check your connection and try again.", false)
                    }
                }()

                let properties = try await propertiesTask
                let picksFetch = await picksTask
                let classifiedsFetch = await classifiedsTask
                if picksFetch.cancelled || classifiedsFetch.cancelled {
                    throw CancellationError()
                }
                let corePicks = picksFetch.items
                let picksError = picksFetch.error
                let coreClassifieds = classifiedsFetch.items
                let classifiedsError = classifiedsFetch.error

                let stored = session.profileStore.profileOf(id: coreId)
                guard let props = properties ?? stored?.properties else {
                    completion(.failed("No profile data was returned by this region."))
                    return
                }

                let detailWork: [LiveProfileDetailWorkItem] =
                    corePicks.prefix(ResidentProfileDetailBatcher.maxDetailItems).map { .pick($0) }
                        + coreClassifieds.prefix(ResidentProfileDetailBatcher.maxDetailItems).map { .classified($0) }

                let detailResults = await ResidentProfileDetailBatcher.mapOrdered(
                    detailWork,
                    maxConcurrency: ResidentProfileDetailBatcher.maxDetailConcurrency
                ) { workItem -> LiveProfileDetailResult? in
                    switch workItem {
                    case .pick(let pick):
                        guard let pickUuid = UUID(uuidString: "\(pick.id)") else { return nil }
                        let detail: linkpoint_base.ProfilePickDetail?
                        var failed = false
                        do {
                            detail = try await session.requestPickDetail(creatorId: coreId, pickId: pick.id)
                        } catch is CancellationError {
                            return .cancelled
                        } catch {
                            detail = nil
                            failed = true
                        }
                        let snapshotUuid = detail.flatMap { UUID(uuidString: "\($0.snapshotId)") }
                        let parcelUuid = detail.flatMap { UUID(uuidString: "\($0.parcelId)") }
                        let posGlobal = detail.map {
                            ResidentGlobalPosition(
                                x: $0.posGlobal.x,
                                y: $0.posGlobal.y,
                                z: $0.posGlobal.z
                            )
                        }
                        return .pick(ResidentProfilePick(
                            id: pickUuid,
                            name: detail?.name.isEmpty == false ? (detail?.name ?? pick.name) : pick.name,
                            description: detail?.desc ?? "",
                            simName: detail?.simName ?? "",
                            snapshotId: snapshotUuid == ResidentProfile.nilUUID ? nil : snapshotUuid,
                            parcelId: parcelUuid == ResidentProfile.nilUUID ? nil : parcelUuid,
                            posGlobal: posGlobal
                        ), failed: failed)
                    case .classified(let summary):
                        guard let classifiedUuid = UUID(uuidString: "\(summary.id)") else { return nil }
                        let detail: linkpoint_base.ClassifiedDetail?
                        var failed = false
                        do {
                            detail = try await session.requestClassifiedDetail(classifiedId: summary.id)
                        } catch is CancellationError {
                            return .cancelled
                        } catch {
                            detail = nil
                            failed = true
                        }
                        let snapshotUuid = detail.flatMap { UUID(uuidString: "\($0.snapshotId)") }
                        let parcelUuid = detail.flatMap { UUID(uuidString: "\($0.parcelId)") }
                        let posGlobal = detail.map {
                            ResidentGlobalPosition(
                                x: $0.posGlobal.x,
                                y: $0.posGlobal.y,
                                z: $0.posGlobal.z
                            )
                        }
                        return .classified(ResidentProfileClassified(
                            id: classifiedUuid,
                            name: detail?.name.isEmpty == false ? (detail?.name ?? summary.name) : summary.name,
                            description: detail?.desc ?? "",
                            simName: detail?.simName ?? "",
                            parcelName: detail?.parcelName ?? "",
                            parcelId: parcelUuid == ResidentProfile.nilUUID ? nil : parcelUuid,
                            snapshotId: snapshotUuid == ResidentProfile.nilUUID ? nil : snapshotUuid,
                            posGlobal: posGlobal,
                            category: Int(detail?.category ?? 0),
                            classifiedFlags: Int(detail?.classifiedFlags ?? 0),
                            priceForListing: Int(detail?.priceForListing ?? 0),
                            creationDate: detail?.creationDate,
                            expirationDate: detail?.expirationDate
                        ), failed: failed)
                    }
                }

                var picks: [ResidentProfilePick] = []
                var pickDetailFailed = false
                var classifieds: [ResidentProfileClassified] = []
                var classifiedDetailFailed = false
                for result in detailResults {
                    switch result {
                    case .pick(let pick, let failed):
                        picks.append(pick)
                        if failed { pickDetailFailed = true }
                    case .classified(let classified, let failed):
                        classifieds.append(classified)
                        if failed { classifiedDetailFailed = true }
                    case .cancelled:
                        throw CancellationError()
                    }
                }

                let picksLoadState: AsyncLoadState<[ResidentProfilePick]>
                if let picksError {
                    picksLoadState = .error(message: picksError)
                } else if pickDetailFailed {
                    picksLoadState = .error(
                        message: "Some pick details could not be loaded. Try again."
                    )
                } else if picks.isEmpty {
                    picksLoadState = .empty(message: nil)
                } else {
                    picksLoadState = .loaded(picks)
                }

                let classifiedsLoadState: AsyncLoadState<[ResidentProfileClassified]>
                if let classifiedsError {
                    classifiedsLoadState = .error(message: classifiedsError)
                } else if classifiedDetailFailed {
                    classifiedsLoadState = .error(
                        message: "Some classified details could not be loaded. Try again."
                    )
                } else if classifieds.isEmpty {
                    classifiedsLoadState = .empty(message: nil)
                } else {
                    classifiedsLoadState = .loaded(classifieds)
                }

                let groups: [ResidentProfileGroup] = (stored?.groups ?? []).compactMap { group in
                    guard let groupUuid = UUID(uuidString: "\(group.groupId)") else { return nil }
                    let insigniaUuid = UUID(uuidString: "\(group.groupInsigniaId)")
                    return ResidentProfileGroup(
                        id: groupUuid,
                        name: group.groupName,
                        title: group.groupTitle,
                        insigniaId: insigniaUuid == ResidentProfile.nilUUID ? nil : insigniaUuid
                    )
                }

                let partnerUuid = props.partnerId.flatMap { UUID(uuidString: "\($0)") }
                let imageUuid = UUID(uuidString: "\(props.imageId)")
                let flImageUuid = UUID(uuidString: "\(props.flImageId)")
                let notes: String?
                if let cachedNotes = stored?.notes {
                    notes = cachedNotes
                } else {
                    notes = try? await session.requestNotes(avatarId: coreId)
                }
                let details = ResidentProfileDetails(
                    bio: props.about.isEmpty ? nil : props.about,
                    firstLifeBio: props.flAbout.isEmpty ? nil : props.flAbout,
                    bornOn: props.bornOn.isEmpty ? nil : props.bornOn,
                    partnerId: partnerUuid == ResidentProfile.nilUUID ? nil : partnerUuid,
                    profileUrl: props.profileUrl.isEmpty ? nil : props.profileUrl,
                    imageId: imageUuid == ResidentProfile.nilUUID ? nil : imageUuid,
                    firstLifeImageId: flImageUuid == ResidentProfile.nilUUID ? nil : flImageUuid,
                    picks: picks,
                    classifieds: classifieds,
                    picksLoadState: picksLoadState,
                    classifiedsLoadState: classifiedsLoadState,
                    groups: groups,
                    allowPublish: (props.flags & 0x01) != 0,
                    notes: notes
                )
                completion(.live(details))
            } catch is CancellationError {
                return
            } catch {
                completion(.failed("Could not load profile. Check your connection and try again."))
            }
        }
    }

    fileprivate func updateLiveOwnProfile(
        agentId: UUID,
        draft: ResidentProfileEditDraft,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails?>) -> Void
    ) {
        guard session != nil else {
            completion(.failed("Not connected to Second Life."))
            return
        }
        guard let capBase = lifecycleStore.sessionCapabilities["AgentProfile"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !capBase.isEmpty else {
            completion(.unsupported("This region does not offer the AgentProfile capability for profile editing."))
            return
        }
        if let urlError = AgentProfileUpdateCodec.validateProfileUrl(draft.profileUrl) {
            completion(.failed(urlError))
            return
        }
        let endpointPolicy = lifecycleStore.endpointSecurityPolicy
        do {
            _ = try AgentProfileUpdateCodec.resolveCapabilityEndpointUrl(
                capBase: capBase,
                agentId: agentId,
                policy: endpointPolicy
            )
        } catch {
            completion(.failed(AgentProfileUpdateCodec.formatErrorMessage(error)))
            return
        }

        Task { @MainActor in
            do {
                try await AgentProfileUpdateCodec.performUpdate(
                    capBase: capBase,
                    agentId: agentId,
                    draft: draft,
                    policy: endpointPolicy,
                    sessionHolder: self.agentProfileSessionHolder
                )
                self.fetchLiveResidentProfile(id: agentId) { refreshOutcome in
                    switch refreshOutcome {
                    case .live(let refreshed):
                        completion(.live(refreshed))
                    case .unsupported, .failed:
                        completion(.live(nil))
                    }
                }
            } catch {
                completion(.failed(AgentProfileUpdateCodec.formatErrorMessage(error)))
            }
        }
    }

    fileprivate func sendLiveFriendRequest(toId: UUID, message: String) -> SocialProfileGatewayOutcome<Void> {
        guard let session, let coreId = Uuid.companion.parse(text: toId.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        session.sendFriendRequest(toId: coreId, message: message)
        return .live(())
    }

    fileprivate func removeLiveFriend(friendId: UUID) -> SocialProfileGatewayOutcome<Void> {
        guard let session, let coreId = Uuid.companion.parse(text: friendId.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        session.removeFriend(friendId: coreId)
        return .live(())
    }

    fileprivate func offerLiveTeleport(toId: UUID, message: String) -> SocialProfileGatewayOutcome<Void> {
        guard let session, let coreId = Uuid.companion.parse(text: toId.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        session.offerTeleport(toId: coreId, message: message)
        return .live(())
    }

    fileprivate func requestLiveMuteList() -> SocialProfileGatewayOutcome<Void> {
        guard let session else {
            return .failed("Not connected to Second Life.")
        }
        session.requestMuteList()
        return .live(())
    }

    fileprivate func muteLiveResident(id: UUID, name: String) -> SocialProfileGatewayOutcome<Void> {
        guard let session, let coreId = Uuid.companion.parse(text: id.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        session.addMute(type: .resident, id: coreId, name: name, flags: Int32(0xF))
        return .live(())
    }

    fileprivate func unmuteLiveResident(id: UUID, name: String) -> SocialProfileGatewayOutcome<Void> {
        guard let session, let coreId = Uuid.companion.parse(text: id.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        session.removeMute(id: coreId, name: name)
        return .live(())
    }

    fileprivate func saveLivePick(
        agentId: UUID,
        draft: ResidentProfilePickDraft
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard let session,
              let pickCoreId = Uuid.companion.parse(text: draft.pickId.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        if let error = ResidentProfileWriteValidator.validatePick(draft) {
            return .failed(error)
        }
        guard let normalized = ResidentProfileWriteValidator.normalizedPick(draft) else {
            return .failed("Pick details are invalid.")
        }
        let parcelCoreId = normalized.parcelId
            .flatMap { Uuid.companion.parse(text: $0.uuidString) }
            ?? Uuid.companion.ZERO
        let snapshotCoreId = normalized.snapshotId
            .flatMap { Uuid.companion.parse(text: $0.uuidString) }
            ?? Uuid.companion.ZERO
        session.updatePick(
            pickId: pickCoreId,
            topPick: normalized.topPick,
            parcelId: parcelCoreId,
            name: normalized.name,
            desc: normalized.description,
            snapshotId: snapshotCoreId,
            posGlobalX: normalized.posGlobal.x,
            posGlobalY: normalized.posGlobal.y,
            posGlobalZ: normalized.posGlobal.z,
            sortOrder: Int32(normalized.sortOrder),
            enabled: normalized.enabled
        )
        let refreshed = await refreshLiveProfileDetails(id: agentId)
        return .live(refreshed)
    }

    fileprivate func deleteLivePick(
        agentId: UUID,
        pickId: UUID
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard let session,
              let pickCoreId = Uuid.companion.parse(text: pickId.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        session.deletePick(pickId: pickCoreId)
        let refreshed = await refreshLiveProfileDetails(id: agentId)
        return .live(refreshed)
    }

    fileprivate func saveLiveClassified(
        agentId: UUID,
        draft: ResidentProfileClassifiedDraft
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard let session,
              let classifiedCoreId = Uuid.companion.parse(text: draft.classifiedId.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        if let error = ResidentProfileWriteValidator.validateClassified(draft) {
            return .failed(error)
        }
        guard let normalized = ResidentProfileWriteValidator.normalizedClassified(draft) else {
            return .failed("Classified details are invalid.")
        }
        let parcelCoreId = normalized.parcelId
            .flatMap { Uuid.companion.parse(text: $0.uuidString) }
            ?? Uuid.companion.ZERO
        let snapshotCoreId = normalized.snapshotId
            .flatMap { Uuid.companion.parse(text: $0.uuidString) }
            ?? Uuid.companion.ZERO
        session.updateClassified(
            classifiedId: classifiedCoreId,
            category: Int64(normalized.category),
            name: normalized.name,
            desc: normalized.description,
            parcelId: parcelCoreId,
            parentEstate: Int64(normalized.parentEstate),
            snapshotId: snapshotCoreId,
            posGlobalX: normalized.posGlobal.x,
            posGlobalY: normalized.posGlobal.y,
            posGlobalZ: normalized.posGlobal.z,
            classifiedFlags: Int32(normalized.classifiedFlags),
            priceForListing: Int32(normalized.priceForListing)
        )
        let refreshed = await refreshLiveProfileDetails(id: agentId)
        return .live(refreshed)
    }

    fileprivate func deleteLiveClassified(
        agentId: UUID,
        classifiedId: UUID
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard let session,
              let classifiedCoreId = Uuid.companion.parse(text: classifiedId.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        session.deleteClassified(classifiedId: classifiedCoreId)
        let refreshed = await refreshLiveProfileDetails(id: agentId)
        return .live(refreshed)
    }

    fileprivate func fetchLiveNotes(avatarId: UUID) async -> SocialProfileGatewayOutcome<String> {
        guard let session,
              let coreId = Uuid.companion.parse(text: avatarId.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        do {
            let notes = try await session.requestNotes(avatarId: coreId)
            return .live(notes ?? "")
        } catch {
            return .failed("Could not load notes: \(error.localizedDescription)")
        }
    }

    fileprivate func updateLiveNotes(
        avatarId: UUID,
        notes: String
    ) async -> SocialProfileGatewayOutcome<String> {
        guard let session,
              let coreId = Uuid.companion.parse(text: avatarId.uuidString) else {
            return .failed("Not connected to Second Life.")
        }
        if let error = ResidentProfileWriteValidator.validateNotes(notes) {
            return .failed(error)
        }
        guard let normalized = ResidentProfileWriteValidator.normalizedNotes(notes) else {
            return .failed("Notes are invalid.")
        }
        session.updateNotes(avatarId: coreId, notes: normalized)
        return .live(normalized)
    }

    private func refreshLiveProfileDetails(id: UUID) async -> ResidentProfileDetails? {
        await withCheckedContinuation { continuation in
            fetchLiveResidentProfile(id: id) { outcome in
                switch outcome {
                case .live(let details):
                    continuation.resume(returning: details)
                case .unsupported, .failed:
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

/// Live `ResidentProfileGateway` backed by `SessionBridge` and `linkpoint_base`,
/// with `LiveAgentProfileGateway` HTTP/LLSD fallback.
private final class LiveResidentProfileGateway: ResidentProfileGateway {
    private weak var bridge: SessionBridge?
    private let agentProfileFallback: LiveAgentProfileGateway

    init(bridge: SessionBridge, agentProfileFallback: LiveAgentProfileGateway) {
        self.bridge = bridge
        self.agentProfileFallback = agentProfileFallback
    }

    var capabilityStatus: CapabilityAvailability { .available }

    func fetchProfile(avatarId: UUID, hasSession: Bool) async -> ResidentProfileFetchOutcome {
        await agentProfileFallback.fetchProfile(avatarId: avatarId, hasSession: hasSession)
    }

    func fetchProfile(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to Second Life."))
            return
        }
        Task { @MainActor [weak bridge, agentProfileFallback] in
            guard let bridge else {
                completion(.failed("Not connected to Second Life."))
                return
            }
            bridge.fetchLiveResidentProfile(id: id) { outcome in
                switch outcome {
                case .live:
                    completion(outcome)
                case .unsupported, .failed:
                    agentProfileFallback.fetchProfile(id: id, hasSession: hasSession, completion: completion)
                }
            }
        }
    }

    func fetchProfileSummary(
        id: UUID,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to Second Life."))
            return
        }
        Task { @MainActor [weak bridge, agentProfileFallback] in
            guard let bridge else {
                completion(.failed("Not connected to Second Life."))
                return
            }
            bridge.fetchLiveResidentProfileSummary(id: id) { outcome in
                switch outcome {
                case .live:
                    completion(outcome)
                case .unsupported, .failed:
                    agentProfileFallback.fetchProfileSummary(
                        id: id,
                        hasSession: hasSession,
                        completion: completion
                    )
                }
            }
        }
    }

    func updateOwnProfile(
        agentId: UUID,
        draft: ResidentProfileEditDraft,
        hasSession: Bool,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails?>) -> Void
    ) {
        guard hasSession else {
            completion(.failed("Not connected to Second Life."))
            return
        }
        Task { @MainActor [weak bridge] in
            guard let bridge else {
                completion(.failed("Not connected to Second Life."))
                return
            }
            bridge.updateLiveOwnProfile(agentId: agentId, draft: draft, completion: completion)
        }
    }

    func sendFriendRequest(
        toId: UUID,
        message: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected to Second Life.") }
        return MainActor.assumeIsolated {
            guard let bridge else { return .failed("Not connected to Second Life.") }
            return bridge.sendLiveFriendRequest(toId: toId, message: message)
        }
    }

    func removeFriend(
        friendId: UUID,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected to Second Life.") }
        return MainActor.assumeIsolated {
            guard let bridge else { return .failed("Not connected to Second Life.") }
            return bridge.removeLiveFriend(friendId: friendId)
        }
    }

    func offerTeleport(
        toId: UUID,
        message: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected to Second Life.") }
        return MainActor.assumeIsolated {
            guard let bridge else { return .failed("Not connected to Second Life.") }
            return bridge.offerLiveTeleport(toId: toId, message: message)
        }
    }

    func requestMuteList(hasSession: Bool) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected to Second Life.") }
        return MainActor.assumeIsolated {
            guard let bridge else { return .failed("Not connected to Second Life.") }
            return bridge.requestLiveMuteList()
        }
    }

    func muteResident(
        id: UUID,
        name: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected to Second Life.") }
        return MainActor.assumeIsolated {
            guard let bridge else { return .failed("Not connected to Second Life.") }
            return bridge.muteLiveResident(id: id, name: name)
        }
    }

    func unmuteResident(
        id: UUID,
        name: String,
        hasSession: Bool
    ) -> SocialProfileGatewayOutcome<Void> {
        guard hasSession else { return .failed("Not connected to Second Life.") }
        return MainActor.assumeIsolated {
            guard let bridge else { return .failed("Not connected to Second Life.") }
            return bridge.unmuteLiveResident(id: id, name: name)
        }
    }

    func savePick(
        agentId: UUID,
        draft: ResidentProfilePickDraft,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard hasSession, let bridge else { return .failed("Not connected to Second Life.") }
        return await bridge.saveLivePick(agentId: agentId, draft: draft)
    }

    func deletePick(
        agentId: UUID,
        pickId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard hasSession, let bridge else { return .failed("Not connected to Second Life.") }
        return await bridge.deleteLivePick(agentId: agentId, pickId: pickId)
    }

    func saveClassified(
        agentId: UUID,
        draft: ResidentProfileClassifiedDraft,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard hasSession, let bridge else { return .failed("Not connected to Second Life.") }
        return await bridge.saveLiveClassified(agentId: agentId, draft: draft)
    }

    func deleteClassified(
        agentId: UUID,
        classifiedId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard hasSession, let bridge else { return .failed("Not connected to Second Life.") }
        return await bridge.deleteLiveClassified(agentId: agentId, classifiedId: classifiedId)
    }

    func fetchNotes(
        avatarId: UUID,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<String> {
        guard hasSession, let bridge else { return .failed("Not connected to Second Life.") }
        return await bridge.fetchLiveNotes(avatarId: avatarId)
    }

    func updateNotes(
        avatarId: UUID,
        notes: String,
        hasSession: Bool
    ) async -> SocialProfileGatewayOutcome<String> {
        guard hasSession, let bridge else { return .failed("Not connected to Second Life.") }
        return await bridge.updateLiveNotes(avatarId: avatarId, notes: notes)
    }
}

/// Thread-safe adapter bridging `RlvaOutfitGateBox` (backed by
/// `RlvaSharedFolderPolicy` / `RlvaRestrictionStore`) into
/// `linkpoint_base.ViewerSession.outfitRlvaGate`.
private final class SessionOutfitRlvaGateAdapter: NSObject, ViewerSessionOutfitRlvaGate {
    private let gateBox: RlvaOutfitGateBox

    init(gateBox: RlvaOutfitGateBox) {
        self.gateBox = gateBox
    }

    func canAddOutfit(layer: String?) -> Bool {
        gateBox.canAddOutfit(layer: layer)
    }

    func canRemoveOutfit(layer: String?) -> Bool {
        gateBox.canRemoveOutfit(layer: layer)
    }

    func canDetach() -> Bool {
        gateBox.canDetach()
    }

    func canModifyOutfit() -> Bool {
        gateBox.canModifyOutfit()
    }
}

#if canImport(Network)
    extension SessionBridge {
        /// Plan a DNS-pinned HTTP/HTTPS hop via `DnsRebindingPinPolicy` (cycle 505).
        /// Always connects through `Network.framework` `NWConnection` rather than
        /// `URLSession` (`DnsRebindingPinPolicy.urlSessionCanPin == false`).
        static func planDnsPinnedHop(
            url: String,
            method: String,
            headers: [(name: String, value: String)] = [],
            hasBody: Bool = false,
            contentType: String? = nil,
            policy: DnsRebindingPinPolicy
        ) throws -> PinnedHopPlan {
            try policy.plan(
                url: url,
                method: method,
                headers: headers,
                hasBody: hasBody,
                contentType: contentType
            )
        }

        /// Build a `Network.framework` `NWConnection` pinned directly to a
        /// validated `PinnedAddress` with SNI set to `plan.tlsServerName`.
        static func makeDnsPinnedConnection(
            for plan: PinnedHopPlan,
            address: PinnedAddress
        ) -> NWConnection? {
            guard !DnsRebindingPinPolicy.urlSessionCanPin,
                  let portValue = UInt16(exactly: plan.port),
                  let port = NWEndpoint.Port(rawValue: portValue) else {
                return nil
            }
            let host: NWEndpoint.Host
            if address.isIpv6 {
                guard let ipv6 = IPv6Address(Data(address.bytes)) else { return nil }
                host = .ipv6(ipv6)
            } else {
                guard let ipv4 = IPv4Address(Data(address.bytes)) else { return nil }
                host = .ipv4(ipv4)
            }
            let parameters: NWParameters
            if plan.isHttps {
                let tlsOptions = NWProtocolTLS.Options()
                if let sni = plan.tlsServerName {
                    sni.withCString { cString in
                        sec_protocol_options_set_tls_server_name(
                            tlsOptions.securityProtocolOptions,
                            cString
                        )
                    }
                }
                parameters = NWParameters(tls: tlsOptions)
            } else {
                parameters = .tcp
            }
            return NWConnection(host: host, port: port, using: parameters)
        }
    }
#endif

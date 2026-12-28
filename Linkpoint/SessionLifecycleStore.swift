// SessionLifecycleStore.swift — @MainActor @Observable domain store for
// login/logout lifecycle, saved accounts, SLurl login destinations,
// session capabilities, diagnostics/bug reports, and scenePhase resync.

import Foundation
import Observation
import SwiftUI

#if canImport(linkpoint_base)
    import linkpoint_base
#endif

// MARK: - Shared Pure-Swift Session Value Types

/// The login state machine, mirroring Android's LoginUi
/// (Idle / Working / NeedsMfa / Failed) plus the connected and
/// recoverable disconnected states.
enum LoginState: Equatable {
    case idle
    case working
    case needsMfa(message: String)
    case failed(message: String)
    case connected(ConnectedSession)
    case disconnected(DisconnectedSession)

    var attemptPhase: LoginAttemptPhase {
        switch self {
        case .idle:
            return .idle
        case .working:
            return .working
        case .needsMfa:
            return .needsMfa
        case .failed:
            return .failed
        case .connected, .disconnected:
            return .connected
        }
    }
}

/// Recoverable disconnected session state shown when iOS suspends
/// the app and the UDP circuit expires. Keeps the connected shell
/// mounted while presenting a localized reconnect banner.
struct DisconnectedSession: Equatable {
    let session: ConnectedSession
    let reasonKey: String?
    let isReconnecting: Bool
    let needsPassword: Bool
    let needsMfa: Bool
    let errorMessage: String?
    let isAutoReconnecting: Bool
    let reconnectingStatusText: String?
    let reconnectingAttempt: Int

    init(
        session: ConnectedSession,
        reasonKey: String?,
        isReconnecting: Bool,
        needsPassword: Bool,
        needsMfa: Bool,
        errorMessage: String?,
        isAutoReconnecting: Bool = false,
        reconnectingStatusText: String? = nil,
        reconnectingAttempt: Int = 0
    ) {
        self.session = session
        self.reasonKey = reasonKey
        self.isReconnecting = isReconnecting
        self.needsPassword = needsPassword
        self.needsMfa = needsMfa
        self.errorMessage = errorMessage
        self.isAutoReconnecting = isAutoReconnecting
        self.reconnectingStatusText = reconnectingStatusText
        self.reconnectingAttempt = reconnectingAttempt
    }
}

/// What the connected screen needs from a LoginResult.
struct ConnectedSession: Equatable {
    let agentId: String
    let sessionId: String
    let displayName: String
    let regionName: String?
}

/// One known animesh root as the SwiftUI layer sees it (U-58).
struct AnimeshControlAvatar: Identifiable {
    let id: String
    let rootLocalId: Int64
    let rigResolved: Bool
}

/// One scene object as the text-mode and world-tools views see it (U-60 / Slice 1).
struct TextModeObject: Identifiable, Equatable {
    let localId: Int64
    let fullId: String?
    let isAvatar: Bool
    let isAnimeshRoot: Bool
    let name: String?
    let descriptionText: String?
    let creatorId: UUID?
    let creatorName: String?
    let ownerId: UUID?
    let ownerName: String?
    let saleType: Int
    let salePrice: Int
    let parentId: Int64
    let x: Double?
    let y: Double?
    let z: Double?

    var id: Int64 { localId }

    init(
        localId: Int64,
        fullId: String?,
        isAvatar: Bool,
        isAnimeshRoot: Bool,
        name: String? = nil,
        descriptionText: String? = nil,
        creatorId: UUID? = nil,
        creatorName: String? = nil,
        ownerId: UUID? = nil,
        ownerName: String? = nil,
        saleType: Int = 0,
        salePrice: Int = 0,
        parentId: Int64 = 0,
        x: Double? = nil,
        y: Double? = nil,
        z: Double? = nil
    ) {
        self.localId = localId
        self.fullId = fullId
        self.isAvatar = isAvatar
        self.isAnimeshRoot = isAnimeshRoot
        self.name = name
        self.descriptionText = descriptionText
        self.creatorId = creatorId
        self.creatorName = creatorName
        self.ownerId = ownerId
        self.ownerName = ownerName
        self.saleType = saleType
        self.salePrice = max(0, salePrice)
        self.parentId = parentId
        self.x = x
        self.y = y
        self.z = z
    }

    var displayName: String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Object \(localId)" : trimmed
    }

    var worldMetadata: WorldObjectMetadata {
        WorldObjectMetadata(
            localId: localId,
            fullId: fullId.flatMap { UUID(uuidString: $0) },
            name: name ?? "",
            descriptionText: descriptionText ?? "",
            creatorId: creatorId,
            creatorName: creatorName,
            ownerId: ownerId,
            ownerName: ownerName,
            saleType: saleType,
            salePrice: salePrice,
            isAvatar: isAvatar,
            isAnimeshRoot: isAnimeshRoot,
            parentId: parentId
        )
    }
}

/// One landmark as the text-mode view sees it (U-60).
struct TextModeLandmark: Identifiable {
    let id: String
    let name: String
}

/// One gesture as the Gestures sheet and text-mode view see it.
struct TextModeGesture: Identifiable, Equatable, Sendable {
    let id: String
    let itemId: UUID?
    let assetId: UUID?
    let name: String
    let description: String
    let isActive: Bool
    let trigger: String?
    let replaceWith: String?
    let shortcutLabel: String?
    let canModify: Bool

    init(
        id: String,
        itemId: UUID? = nil,
        assetId: UUID? = nil,
        name: String,
        description: String = "",
        isActive: Bool = false,
        trigger: String? = nil,
        replaceWith: String? = nil,
        shortcutLabel: String? = nil,
        canModify: Bool = true
    ) {
        self.id = id
        self.itemId = itemId ?? UUID(uuidString: id)
        self.assetId = assetId
        self.name = name
        self.description = description
        self.isActive = isActive
        self.trigger = trigger
        self.replaceWith = replaceWith
        self.shortcutLabel = shortcutLabel
        self.canModify = canModify
    }
}

/// One animation as the text-mode view sees it (U-60).
struct TextModeAnimation: Identifiable {
    let id: String
    let name: String
}

/// One macro run's result as the SwiftUI layer sees it (U-59).
struct MacroRunSummary {
    let outcomeText: String
    let stepsUsed: Int
    let logLines: [String]
    let errorText: String?
}

/// One registered `on chat` / `on im` callback as the console shows it (U-59).
struct MacroCallbackSummary: Identifiable {
    let kind: String
    let fromText: String
    let commandWord: String
    let sourceText: String
    var id: String { "\(kind)|\(fromText)|\(commandWord)" }
}

/// Failures the inventory store can report before the base is involved.
enum InventoryBridgeError: LocalizedError, Equatable {
    case noSession
    case noTrashFolder
    case noViewerAssetCap
    case noNewFileAgentInventoryCap
    case noUpdateNotecardCap
    case noUpdateGestureCap
    case badCapUrl
    case notecardFetchFailed(Int)
    case notecardUploadFailed(String)
    case notecardModifyPermissionDenied
    case notecardPayloadTooLarge(limit: Int, overBy: Int)
    case gestureFetchFailed(Int)
    case gestureUploadFailed(String)
    case gestureParseFailed
    case gestureModifyPermissionDenied
    case gestureCreateUnavailable
    case invalidCreatedFolderId
    case notecardSaveUnavailable
    case folderNotWritable
    case scriptCreateUnavailable
    case materialCreateUnavailable
    case settingsCreateUnavailable
    case wearableCreateUnavailable
    case wearableCreationTimedOut
    case creationFailed(String)
    case unsupportedVerb

    var errorDescription: String? {
        switch self {
        case .noSession:
            return "Not connected to Second Life"
        case .noTrashFolder:
            return "This grid has no Trash folder."
        case .noViewerAssetCap:
            return "This region does not offer the ViewerAsset capability."
        case .noNewFileAgentInventoryCap:
            return "This region does not advertise the NewFileAgentInventory capability required to create notecards."
        case .noUpdateNotecardCap:
            return "This region does not advertise the UpdateNotecardAgentInventory capability required to save notecard edits."
        case .noUpdateGestureCap:
            return "This region does not advertise the UpdateGestureAgentInventory capability required to save gesture edits."
        case .badCapUrl:
            return "The ViewerAsset capability URL is not usable."
        case .notecardFetchFailed(let status):
            return "Could not download notecard (HTTP \(status))."
        case .notecardUploadFailed(let reason):
            return reason
        case .notecardModifyPermissionDenied:
            return "You do not have modify permission to edit this notecard."
        case .notecardPayloadTooLarge(let limit, let overBy):
            return "Notecard payload exceeds the \(limit)-byte Second Life limit by \(overBy) bytes."
        case .gestureFetchFailed(let status):
            return "Could not download gesture (HTTP \(status))."
        case .gestureUploadFailed(let reason):
            return reason
        case .gestureParseFailed:
            return "The gesture asset could not be parsed."
        case .gestureModifyPermissionDenied:
            return "You do not have modify permission to edit this gesture."
        case .gestureCreateUnavailable:
            return "This region does not advertise the NewFileAgentInventory capability required to create gestures."
        case .invalidCreatedFolderId:
            return "The service did not return a new folder ID."
        case .notecardSaveUnavailable:
            return "Notecard saving needs the base UpdateNotecardAgentInventory verbs — not yet available on iOS."
        case .folderNotWritable:
            return "Items cannot be created in this folder."
        case .scriptCreateUnavailable:
            return "This region does not advertise the NewFileAgentInventory capability required to create scripts."
        case .materialCreateUnavailable:
            return "This region does not advertise the NewFileAgentInventory capability required to create materials."
        case .settingsCreateUnavailable:
            return "This region does not advertise the NewFileAgentInventory capability required to create environment settings."
        case .wearableCreateUnavailable:
            return "Creating wearables requires an active UDP simulator connection."
        case .wearableCreationTimedOut:
            return "The simulator did not confirm the new wearable item in time. Please try again."
        case .creationFailed(let reason):
            return reason
        case .unsupportedVerb:
            return "That inventory action is not available in this build yet (the shared core has no verb for it)."
        }
    }
}

/// Failures the asset-upload store can report during local preparation or
/// two-step `NewFileAgentInventory` HTTP LLSD uploads.
enum AssetUploadBridgeError: LocalizedError, Equatable {
    case noSession
    case noUploadCapability
    case baseVerbMissing
    case invalidCapabilityURL
    case invalidUploaderURL
    case invalidCapabilityUrl
    case invalidUploaderUrl
    case blockedBySecurityPolicy(String)
    case invalidPayload(String)
    case httpStatus(Int)
    case malformedResponse(String)
    case serverError(String)
    case networkFailure(String)
    case transportError(String)
    case unsupportedRawEncoding(String)
    case invalidImagePayload
    case emptyPayload

    var errorDescription: String? {
        switch self {
        case .noSession:
            return "Not connected to Second Life"
        case .noUploadCapability:
            return "This region does not advertise the NewFileAgentInventory capability required for asset uploads."
        case .baseVerbMissing:
            return "Asset upload is not available in this build yet (the shared core has no upload verbs)."
        case .invalidCapabilityURL:
            return "The region returned an invalid NewFileAgentInventory capability URL."
        case .invalidUploaderURL:
            return "The region returned an invalid or insecure one-time uploader URL."
        case .invalidCapabilityUrl:
            return "The upload capability URL is invalid or uses an untrusted scheme."
        case .invalidUploaderUrl:
            return "The server returned an invalid or untrusted uploader URL."
        case .blockedBySecurityPolicy(let reason):
            return "Asset upload blocked by endpoint security policy: \(reason)"
        case .invalidPayload(let reason):
            return reason
        case .httpStatus(let code):
            return "Asset upload request failed with HTTP \(code)."
        case .malformedResponse(let detail):
            return detail.isEmpty ? "The region returned an unexpected upload response." : detail
        case .serverError(let message):
            return message.isEmpty ? "The simulator rejected the asset upload." : message
        case .networkFailure(let message):
            return "Asset upload network error: \(message)"
        case .transportError(let detail):
            return "Upload network request failed: \(detail)"
        case .unsupportedRawEncoding(let message):
            return message
        case .invalidImagePayload:
            return "Could not prepare a valid power-of-two JPEG 2000 (.j2c) image payload for upload."
        case .emptyPayload:
            return "Cannot upload an empty asset payload."
        }
    }
}

// MARK: - SessionLifecycleStore

@MainActor
@Observable
final class SessionLifecycleStore {
    /// Preference keys shared with LoginView and UserDefaults.
    enum Prefs {
        static let gridKey = "linkpoint.gridKey"
        static let customGridUrl = "linkpoint.customGridUrl"
        static let customGridLabel = "linkpoint.customGridLabel"
        static let rememberedName = "linkpoint.rememberedName"
        static let rememberName = "linkpoint.rememberName"
        static let savePassword = "linkpoint.savePassword"
        static let savePasswordAccountPrefix = "linkpoint.savePassword.account."
        static let startLocation = "linkpoint.startLocation"
        static let shadowDetail = "linkpoint.shadowDetail"
    }

    /// Outcome of an alt-switch attempt from `SavedAccountsSheet` or callers.
    enum AltSwitchOutcome: Equatable {
        case autoSignedIn
        case fallbackToLogin(reason: AltSwitchFallbackReason)
        /// A biometric unlock prompt is already in flight
        /// (mirror cycle 727 attempt guard); the second tap
        /// launches nothing and disturbs nothing.
        case alreadyInFlight
    }

    enum AltSwitchFallbackReason: Equatable {
        case noSavedPassword
        case missingTermsAcceptance
        case transportRejected
        case biometricCancelled
        case biometricUnavailable
        case biometricFailed
    }

    private(set) var state: LoginState = .idle

    /// Region name of the connected session, nil when not connected.
    var connectedRegionName: String? {
        if case .connected(let current) = state { return current.regionName }
        return nil
    }

    /// True while the app scene is `.active` in the foreground.
    /// `WorldViewportHostView` observes this alongside `scenePhase` to stop
    /// `CADisplayLink` and retire the `CAMetalLayer` swapchain on background.
    private(set) var isSceneForegroundActive: Bool = true
    /// Typed disconnect notice surfaced on the login screen when an unexpected
    /// disconnect returns the user to login.
    private(set) var sessionDisconnectNotice: NetworkHandoverRecoveryPolicy.DisconnectNotice?
    /// True while `scenePhase == .active`; observed by the Filament Metal
    /// `CADisplayLink` render loop and background workers to pause GPU
    /// submission when backgrounded.
    private(set) var isAppActive: Bool = true
    /// General `ViewerNotice` consumer (U-63 O-U63-5): surfaces all 20
    /// previously unwired core notice keys (session disconnect/circuit/caps,
    /// chat session/invite, group invite, camera preset, gesture, and
    /// inventory landmarks) to `ViewerNoticeBannerView`, `CameraView`, and
    /// `TextModeView`.
    private(set) var viewerNotices: [ViewerNoticeItem] = []
    @ObservationIgnored private let viewerNoticeQueue = ViewerNoticeQueue()
    /// One alt-switch biometric prompt at a time (mirror
    /// cycle 727); LoginView's own unlock already guards via
    /// `isUnlockingSavedPassword` + stale-account check.
    @ObservationIgnored private var biometricUnlockAttemptGuard =
        BiometricUnlockAttemptGuard()
    /// Active app locale provider wired by `SessionBridge` to
    /// `renderingSettingsStore.appLocale`.
    @ObservationIgnored var appLocaleProvider: (() -> Locale)?

    /// Latest active camera-preset error notice for `CameraView`'s inline error slot.
    var cameraErrorNotice: ViewerNoticeItem? {
        viewerNotices.first { $0.category == .camera }
    }

    /// Latest active gesture or landmark error notice for `TextModeView`'s inline error slot.
    var textModeErrorNotice: ViewerNoticeItem? {
        viewerNotices.first { $0.category == .textMode }
    }

    // MARK: - Simulator Alerts, Modals & LoadURL Presentation (Android PR #305 parity)

    /// Unified per-account notification feed (newest first, capped at `NotificationCenterPolicy.maxHistory`).
    private(set) var notifications: [NotificationRecord] = []
    /// Per-account Do Not Disturb flag: suppresses non-modal toasts, alert chimes/haptics,
    /// and automatic `LoadURL` popups while critical `modal == true` alerts still surface silently.
    private(set) var doNotDisturb: Bool = false
    /// Live Zen mode flag mirrored from the 3D viewport shell so IM/group toasts
    /// stay suppressed while Zen mode is active.
    private(set) var isZenMode: Bool = false
    /// Host callback returning whether a given IM or group conversation is
    /// currently visible on screen (suppresses redundant floating toasts).
    @ObservationIgnored var isConversationOpenProvider: ((ToastConversationKind) -> Bool)?
    /// Unread notification count for badges and VoiceOver summaries.
    var unreadNotificationCount: Int {
        NotificationCenterPolicy.unreadCount(notifications)
    }

    /// Active region-restart countdown and evacuation state, driven strictly
    /// through `RegionRestartStateMachine`.
    private(set) var regionRestartState: RegionRestartState?

    @ObservationIgnored private var activeNotificationAgentId: String?
    @ObservationIgnored private var lastRestartHandshakeRegionName: String?
    @ObservationIgnored private var lastRestartHandshakeRegionId: String?
    /// Live presentation coordinator for floating alert/IM toasts, sticky region
    /// restart countdown banners, blocking modal alerts, and queued `LoadURL`
    /// caution popups.
    @ObservationIgnored lazy var notificationPresentation: NotificationPresentationCoordinator = NotificationPresentationCoordinator(
        isDoNotDisturb: { [weak self] in
            self?.doNotDisturb ?? false
        },
        isZenMode: { [weak self] in
            self?.isZenMode ?? false
        },
        isConversationOpen: { [weak self] conversation in
            self?.isConversationOpenProvider?(conversation) ?? false
        },
        currentRegionName: { [weak self] in
            self?.connectedRegionName
        },
        onPlayAlertFeedback: { [weak self] in
            self?.onPlayAlertFeedback?()
        },
        onMarkNotificationRead: { [weak self] id in
            self?.markNotificationRead(id: id)
        },
        onMarkWebLinkOpened: { [weak self] id in
            self?.markWebLinkOpened(id: id)
        }
    )
    private(set) var backgroundSessionSettings: BackgroundSessionPolicy.Settings = BackgroundSessionSettingsStore.load()
    private(set) var notifyPrivateIM: Bool = {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "notify_private_im") != nil {
            return defaults.bool(forKey: "notify_private_im")
        }
        return BackgroundSessionSettingsStore.load(defaults: defaults).notifyImGroup
    }()

    private(set) var notifyGroupChat: Bool = {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "notify_group_chat") != nil {
            return defaults.bool(forKey: "notify_group_chat")
        }
        return BackgroundSessionSettingsStore.load(defaults: defaults).notifyImGroup
    }()

    private(set) var notifyWorldAlerts: Bool = {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "notify_world_alerts") != nil {
            return defaults.bool(forKey: "notify_world_alerts")
        }
        return true
    }()

    private(set) var isAutoReconnecting: Bool = false
    private(set) var reconnectingStatusText: String = BackgroundSessionPolicy.statusReconnecting
    private(set) var reconnectingAttempt: Int = 0
    @ObservationIgnored private var kickGate = DisconnectOrderingPolicy.KickGate()
    @ObservationIgnored let boundedKnownNamesCache = BoundedLruMap<UUID, String>(maxEntries: SessionCacheCaps.knownNames)
    @ObservationIgnored let boundedGroupNamesCache = BoundedLruMap<UUID, String>(maxEntries: SessionCacheCaps.groupNames)
    @ObservationIgnored private(set) var inMemoryLoginDraft: LoginFormDraft?
    /// c648: latest base recoveryState snapshot (nil until the
    /// base feed first emits; stays nil on XCFrameworks that
    /// predate linkpoint-base PR #33 — no fabricated state).
    private(set) var baseRecoverySnapshot648:
        SessionRecoveryBaseBridge648.Snapshot?
    private(set) var lastGridKey: String
    private(set) var lastCustomGridUrl: String
    private(set) var lastCustomGridLabel: String
    private(set) var rememberedName: String
    private(set) var rememberName: Bool
    private(set) var startLocation: String
    private(set) var savedProfiles: [LoginProfile] = []
    private(set) var pendingLoginDestination: SlurlDestination?
    private(set) var pendingLoginGridResolution: SlurlGridResolution?
    private(set) var pendingAccountCreationRequest: Bool = false
    private(set) var worldControlsOverlayReplayToken: Int = 0
    private(set) var sessionCapabilities: [String: String] = [:]
    /// c913: GridCapabilityProfile inputs the session
    /// stages feed separately (seed fetch, OpenSimExtras,
    /// SimulatorFeatures booleans). Held here so the
    /// live profile can light export/BakesOnMesh/PBR-off;
    /// cleared on logout with the capabilities.
    private(set) var gridSeedCapabilityUrl: String = ""
    private(set) var gridOpenSimExtras: [String: String] = [:]
    private(set) var gridHasOpenSimExtras: Bool = false
    private(set) var gridSimulatorFeatureBooleans:
        [String: Bool] = [:]
    /// s1759: typed SimulatorFeatures companions for
    /// SLua targets + server limits; each feature
    /// value lives in exactly one typed dictionary.
    private(set) var gridSimulatorFeatureStrings:
        [String: String] = [:]
    private(set) var gridSimulatorFeatureNumbers:
        [String: Double] = [:]
    private(set) var gridSimulatorFeatureLists:
        [String: [String]] = [:]
    private(set) var gridLoginMaxAgentGroups: Int?
    /// c914: monotonic generation for producer
    /// inputs; advanced on every clear so a late
    /// async completion from an earlier session
    /// or grid is dropped, never repopulated.
    private(set) var gridInputGeneration: Int = 0

    // MARK: - Wave 3: Endpoint Security, MFA Hardening, Redaction & Handover

    private(set) var endpointSecurityPolicy = EndpointSecurityPolicy(allowsLocal: false)
    private(set) var networkInterfaceTracker = NetworkHandoverRecoveryPolicy.InterfaceTracker()
    private(set) var lastNetworkHandoverAction: NetworkHandoverRecoveryPolicy.SnapshotAction?

    // Diagnostics & bug reporting state
    private struct DiagnosticsSnapshot: Sendable {
        let pendingReports: [BugReport]
        let fallbackPendingCount: Int
        let lastFlushDescription: String
        let lastFlushOutcome: BugReportUploadOutcome?
        let unacknowledgedCrashId: String?
    }

    private(set) var diagnosticsPendingReports: [BugReport] = []
    private(set) var diagnosticsPendingCount: Int = 0
    private(set) var diagnosticsLastFlush: String = "Never flushed"
    private(set) var diagnosticsLastFlushOutcome:
        BugReportUploadOutcome?
    private(set) var diagnosticsPendingCrashPrompt: BugReport?
    private(set) var diagnosticsCrashCount: Int = 0
    private(set) var diagnosticsSentReportIds: [String] = []
    private(set) var diagnosticsAutoSend: Bool = DiagnosticsSettings.autoSend
    private(set) var diagnosticsEndpointOverride: String = DiagnosticsSettings.endpointOverride
    @ObservationIgnored private var diagnosticsRefreshGeneration: UInt64 = 0
    @ObservationIgnored private var diagnosticsRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var diagnosticsRefreshIOStarted = false
    @ObservationIgnored private var diagnosticsRefreshNeedsFollowUp = false
    @ObservationIgnored private(set) var diagnosticsRefreshScanCount: Int = 0

    private var criticalMessageSeenGridKey: String?
    private let defaults: UserDefaults
    private let keychain: KeychainStore
    private let biometricEvaluator: BiometricAuthEvaluating

    /// In-memory-only login form draft (`LoginDraftRestorePolicy`).
    /// Never written to `UserDefaults`, `@SceneStorage`, `@AppStorage`, or Keychain.
    @ObservationIgnored private var loginFormDraft: LoginFormDraft?
    @ObservationIgnored private var loginDraftCustomStart: (customStartMode: Bool, customStartInput: String, start: String)?
    /// Injectable clock for deterministic `LoginDraftRestorePolicy` expiry tests.
    @ObservationIgnored var nowProvider: () -> TimeInterval = { Date().timeIntervalSince1970 }

    // Coordinator hooks (wired by SessionBridge)
    @ObservationIgnored var onCancelLoginRequested: (() -> Void)?
    @ObservationIgnored var onLogoutRequested: (() -> Void)?
    @ObservationIgnored var onReconnectRequested: ((_ password: String?, _ mfaToken: String) -> Void)?
    /// c648: returns true when base retryRecovery was invoked.
    @ObservationIgnored var onBaseRecoveryRetryRequested648: (() -> Bool)?
    @ObservationIgnored var onQueueInSessionTeleport: ((SlurlDestination) -> Void)?
    @ObservationIgnored var onSceneBecameActive: (() -> Void)?
    @ObservationIgnored var onScenePhaseChanged: ((ScenePhase) -> Void)?
    @ObservationIgnored var onCapabilitiesChanged: (([String: String]) -> Void)?
    @ObservationIgnored var onBackgroundSessionSettingsChanged: ((BackgroundSessionPolicy.Settings) -> Void)?
    @ObservationIgnored var onSwitchSavedAccount: (() -> Void)?
    @ObservationIgnored var onAltSwitchAutoLoginRequested: ((
        _ gridKey: String,
        _ customUrl: String,
        _ customLabel: String,
        _ name: String,
        _ password: String,
        _ start: String,
        _ allowInsecureHTTP: Bool
    ) -> Void)?
    @ObservationIgnored var onRemoveSavedAccount: ((LoginProfile) -> Void)?
    @ObservationIgnored var onPlayAlertFeedback: (() -> Void)?
    @ObservationIgnored var onSyncNotificationRead: ((String) -> Void)?
    @ObservationIgnored var onSyncWebLinkOpened: ((String) -> Void)?
    @ObservationIgnored var onRegionRestartActivated: ((RegionRestartState) -> Void)?
    @ObservationIgnored var onRegionRestartCleared: ((String, RegionRestartClearReason) -> Void)?
    #if canImport(linkpoint_base)
        @ObservationIgnored var onLoginRequested: ((linkpoint_base.Grid, String, String, String, String, Bool, Bool, Bool) -> Void)?
    #endif

    /// The session backing the connected shell, preserved across
    /// `.connected` and `.disconnected` recovery states so SwiftUI
    /// keeps `ConnectedView` / `DockedSessionHost` mounted without
    /// tearing down view identity.
    var activeShellSession: ConnectedSession? {
        switch state {
        case .connected(let session):
            return session
        case .disconnected(let disconnected):
            return disconnected.session
        default:
            return nil
        }
    }

    /// Whether a live connected session is active right now.
    var hasLiveSession: Bool {
        if case .connected = state { return true }
        return false
    }

    /// Display name of the currently signed-in avatar, or nil while logged out.
    var signedInDisplayName: String? {
        if case .connected(let session) = state {
            return session.displayName
        }
        return nil
    }

    /// Canonical UUID of the signed-in avatar, or nil while logged out.
    var selfId: UUID? {
        if case .connected(let session) = state {
            return UUID(uuidString: session.agentId)
        }
        return nil
    }

    /// Currently active account tuple when remembered, for pre-login preferences.
    var rememberedAccount: (gridKey: String, name: String)? {
        guard rememberName else { return nil }
        let trimmed = rememberedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return (gridKey: lastGridKey, name: trimmed)
    }

    /// Active account tuple for per-account local draft persistence, preferring
    /// the live or recoverable shell session and falling back to `rememberedAccount`.
    var activeDraftAccount: (gridKey: String, name: String)? {
        if let session = activeShellSession {
            let trimmed = session.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return (gridKey: lastGridKey, name: trimmed)
            }
        }
        return rememberedAccount
    }

    static func migratedGridKey(_ key: String) -> String {
        key == LocalRegion.legacyMockKey ? LocalRegion.gridKey : key
    }

    static var viewerVersion: String { installedAppVersion() }

    let updates = AppUpdateController()
    let launchModals = LaunchModalCoordinator()

    init(
        defaults: UserDefaults = .standard,
        keychain: KeychainStore = .shared,
        biometricEvaluator: BiometricAuthEvaluating = LocalAuthenticationBiometricEvaluator()
    ) {
        self.defaults = defaults
        self.keychain = keychain
        self.biometricEvaluator = biometricEvaluator
        let storedGridKey = defaults.string(forKey: Prefs.gridKey) ?? "agni"
        let migrated = Self.migratedGridKey(storedGridKey)
        self.lastGridKey = migrated
        if migrated != storedGridKey {
            defaults.set(migrated, forKey: Prefs.gridKey)
        }
        self.lastCustomGridUrl = defaults.string(forKey: Prefs.customGridUrl) ?? ""
        self.lastCustomGridLabel = defaults.string(forKey: Prefs.customGridLabel) ?? ""
        self.rememberedName = defaults.string(forKey: Prefs.rememberedName) ?? ""
        self.rememberName = defaults.bool(forKey: Prefs.rememberName)
        self.startLocation = defaults.string(forKey: Prefs.startLocation) ?? "last"
        self.savedProfiles = LoginProfileStore.load(from: defaults)
    }

    // MARK: - Onboarding & First-Run Controls Guide

    func hasCompletedFirstRunWelcome() -> Bool {
        OnboardingPreferences.hasCompletedFirstRunWelcome(in: defaults)
    }

    func markFirstRunWelcomeCompleted() {
        OnboardingPreferences.markFirstRunWelcomeCompleted(in: defaults)
    }

    func requestAccountCreationFromWelcome() {
        pendingAccountCreationRequest = true
    }

    @discardableResult
    func consumeAccountCreationRequest() -> Bool {
        guard pendingAccountCreationRequest else { return false }
        pendingAccountCreationRequest = false
        return true
    }

    func hasCompletedWorldControlsOverlay() -> Bool {
        OnboardingPreferences.hasCompletedWorldControlsOverlay(in: defaults)
    }

    func markWorldControlsOverlayCompleted() {
        OnboardingPreferences.markWorldControlsOverlayCompleted(in: defaults)
    }

    func replayWorldControlsOverlay() {
        OnboardingPreferences.resetWorldControlsOverlay(in: defaults)
        worldControlsOverlayReplayToken &+= 1
    }

    // MARK: - Login State Transitions

    func updateState(_ newState: LoginState) {
        // C.42: equal values do not rebuild observers.
        guard newState != state else { return }
        state = newState
        switch newState {
        case .disconnected, .idle, .failed:
            resetNotificationPresentation()
        case .working, .needsMfa, .connected:
            break
        }
    }

    func setSessionDisconnectNotice(
        _ notice: NetworkHandoverRecoveryPolicy.DisconnectNotice?,
        userInitiatedLogout: Bool = false
    ) {
        guard let notice else {
            dismissSessionDisconnectNotice()
            return
        }
        guard NetworkHandoverRecoveryPolicy.shouldRecordDisconnectNotice(
            userInitiatedLogout: userInitiatedLogout
        ) else {
            return
        }
        guard notice != sessionDisconnectNotice else { return }
        sessionDisconnectNotice = notice
    }

    func recordUnexpectedDisconnectNotice(
        reason: String,
        regionName: String? = nil,
        timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000),
        kicked: Bool = false,
        userInitiatedLogout: Bool = false
    ) {
        guard NetworkHandoverRecoveryPolicy.shouldRecordDisconnectNotice(
            userInitiatedLogout: userInitiatedLogout
        ) else {
            return
        }
        setSessionDisconnectNotice(
            NetworkHandoverRecoveryPolicy.DisconnectNotice(
                reason: reason,
                regionName: regionName,
                timestampMs: timestampMs,
                kicked: kicked
            ),
            userInitiatedLogout: false
        )
    }

    /// Dismisses the session-disconnect notice on the login screen.
    func dismissSessionDisconnectNotice() {
        sessionDisconnectNotice = nil
    }

    func updateConnectedRegionName(_ regionName: String?) {
        guard case .connected(let current) = state else { return }
        guard current.regionName != regionName else { return }
        let previousRegionName = current.regionName
        state = .connected(ConnectedSession(
            agentId: current.agentId,
            sessionId: current.sessionId,
            displayName: current.displayName,
            regionName: regionName
        ))
        notificationPresentation.handleRegionChange(
            regionName: regionName,
            previousRegionName: previousRegionName
        )
    }

    /// Updates Zen mode state mirrored from the 3D viewport shell.
    func setZenMode(_ enabled: Bool) {
        guard isZenMode != enabled else { return }
        isZenMode = enabled
    }

    func noteCriticalMessageSeen(forGridKey gridKey: String) {
        criticalMessageSeenGridKey = gridKey
    }

    func criticalMessageSeen(forGridKey gridKey: String) -> Bool {
        criticalMessageSeenGridKey == gridKey
    }

    func persistLoginSuccessPrefs(
        gridKey: String,
        name: String,
        start: String,
        customUrl: String = "",
        customGridLabel: String = ""
    ) {
        let isCustomGrid = CustomGridStore.isCustomKey(gridKey)
        let storedCustomGrid = CustomGridStore.record(forKey: gridKey, in: defaults)
        let trimmedCustomUrl = customUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let persistedCustomUrl = isCustomGrid
            ? (trimmedCustomUrl.isEmpty ? (storedCustomGrid?.loginUrl ?? "") : trimmedCustomUrl)
            : ""
        let trimmedCustomLabel = customGridLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let persistedCustomLabel = isCustomGrid
            ? (trimmedCustomLabel.isEmpty ? (storedCustomGrid?.label ?? "") : trimmedCustomLabel)
            : ""
        defaults.set(gridKey, forKey: Prefs.gridKey)
        defaults.set(persistedCustomUrl, forKey: Prefs.customGridUrl)
        defaults.set(persistedCustomLabel, forKey: Prefs.customGridLabel)
        defaults.set(rememberName, forKey: Prefs.rememberName)
        defaults.set(start, forKey: Prefs.startLocation)
        defaults.set(rememberName ? name : "", forKey: Prefs.rememberedName)
        lastGridKey = gridKey
        lastCustomGridUrl = persistedCustomUrl
        lastCustomGridLabel = persistedCustomLabel
        rememberedName = rememberName ? name : ""
        startLocation = start
        if rememberName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recordSavedAccount(
                gridKey: gridKey,
                name: name,
                start: start,
                customUrl: persistedCustomUrl,
                customGridLabel: persistedCustomLabel
            )
        }
        clearLoginDraft(reason: .loginSucceeded)
    }

    #if canImport(linkpoint_base)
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
            dismissSessionDisconnectNotice()
            onLoginRequested?(
                grid,
                name,
                password,
                start,
                mfaToken,
                rememberName ?? self.rememberName,
                savePassword,
                allowInsecureHTTP
            )
        }
    #endif

    func cancelLogin() {
        onCancelLoginRequested?()
    }

    func logout() {
        dismissSessionDisconnectNotice()
        onLogoutRequested?()
    }

    func reconnectSession(password: String? = nil, mfaToken: String = "") {
        onReconnectRequested?(password, mfaToken)
    }

    /// G-689-1 (s1415): banner Retry for a recoverable session
    /// notice. Same verb order as the c646 recovery banner: the
    /// base retry verb first, reconnectSession as the fallback.
    /// The notice itself stays up until reconnect clears it.
    func retryViewerNotice() {
        if requestBaseRecoveryRetry648() { return }
        reconnectSession(password: nil, mfaToken: "")
    }

    /// c648: equal snapshots do not rebuild observers.
    func applyBaseRecoverySnapshot648(
        _ snapshot: SessionRecoveryBaseBridge648.Snapshot
    ) {
        if baseRecoverySnapshot648 != snapshot {
            baseRecoverySnapshot648 = snapshot
        }
    }

    /// c648: true when the base retry verb actually ran; the
    /// shell falls back to reconnectSession when false.
    func requestBaseRecoveryRetry648() -> Bool {
        onBaseRecoveryRetryRequested648?() ?? false
    }

    // MARK: - Capabilities (Reactive StateFlow Feed)

    /// Registered Second Life Experiences capability names validated through
    /// `EndpointSecurityPolicy.filterCapabilityUrls`.
    static let experienceCapabilityKeys: [String] = ExperienceCapabilityKey.allKeys

    /// Validated Experience capability URLs currently advertised by the region.
    var experienceCapabilities: [String: String] {
        ExperienceLlsdCodec.filteredExperienceCapabilities(
            from: sessionCapabilities,
            policy: endpointSecurityPolicy
        )
    }

    /// Honest availability state for Experiences capabilities on the current session.
    var experienceCapabilityAvailability: CapabilityAvailability {
        guard activeShellSession != nil else { return .unavailable }
        return experienceCapabilities.isEmpty ? .unavailable : .available
    }

    /// Honest availability state for a specific Experience capability key.
    func experienceCapabilityAvailability(for key: String) -> CapabilityAvailability {
        guard activeShellSession != nil else { return .unavailable }
        return experienceCapabilities[key] != nil ? .available : .unavailable
    }

    /// Registered Second Life Pathfinding capability names validated through
    /// `EndpointSecurityPolicy.filterCapabilityUrls`.
    static let pathfindingCapabilityKeys: [String] = PathfindingCapabilityKey.allKeys

    /// Validated Pathfinding capability URLs currently advertised by the region.
    var pathfindingCapabilities: [String: String] {
        PathfindingLlsdCodec.filteredPathfindingCapabilities(
            from: sessionCapabilities,
            policy: endpointSecurityPolicy
        )
    }

    /// Honest availability state for Pathfinding capabilities on the current session.
    var pathfindingCapabilityAvailability: CapabilityAvailability {
        guard activeShellSession != nil else { return .unavailable }
        return pathfindingCapabilities.isEmpty ? .unavailable : .available
    }

    /// Honest availability state for a specific Pathfinding capability key.
    func pathfindingCapabilityAvailability(for key: String) -> CapabilityAvailability {
        guard activeShellSession != nil else { return .unavailable }
        return pathfindingCapabilities[key] != nil ? .available : .unavailable
    }

    /// s1758/c913: live GridCapabilityProfile (s1753)
    /// derived from state this store holds -- grid key,
    /// custom login URL, endpoint-filtered session
    /// capabilities, and the c913 seed/extras/feature
    /// inputs. Computed, never stored, so apply/forget/
    /// logout reflect immediately with no stale copy.
    var gridCapabilityProfile: GridCapabilityProfile {
        GridCapabilityProfile(
            platform: GridPlatform.detect(
                gridKey: lastGridKey,
                loginUrl: lastCustomGridUrl.isEmpty
                    ? nil : lastCustomGridUrl,
                simulatorFeatures: gridHasOpenSimExtras
                    ? ["OpenSimExtras": nil] : nil,
                isCustomGrid: CustomGridStore.isCustomKey(lastGridKey)
            ),
            seedCapabilityUrl: gridSeedCapabilityUrl,
            capabilities: sessionCapabilities,
            openSimExtras: gridOpenSimExtras,
            simulatorFeatureBooleans: gridSimulatorFeatureBooleans,
            simulatorFeatureStrings: gridSimulatorFeatureStrings,
            simulatorFeatureNumbers: gridSimulatorFeatureNumbers,
            simulatorFeatureLists: gridSimulatorFeatureLists,
            loginMaxAgentGroups: gridLoginMaxAgentGroups
        )
    }

    /// c913: feed GridCapabilityProfile inputs from the
    /// session stages that learn them (seed fetch,
    /// OpenSimExtras, SimulatorFeatures parse). Partial:
    /// nil leaves a field untouched, an explicit empty
    /// value clears it, so stages arriving in any order
    /// never clobber each other. Feature values must be
    /// genuine Booleans (s1753, no string coercion).
    /// c914: token an async producer stage captures
    /// at start and passes back on completion.
    func gridCapabilityInputToken()
        -> GridCapabilityInputToken914 {
        GridCapabilityInputToken914(
            generation: gridInputGeneration,
            gridKey: lastGridKey
        )
    }

    /// c914: token nil is the synchronous same-stage
    /// path (existing callers/tests); async producers
    /// must pass the token captured at stage start.
    /// Returns false when a stale completion is
    /// dropped (logout / grid switch since capture).
    @discardableResult
    func applyGridCapabilityInputs(
        token: GridCapabilityInputToken914? = nil,
        seedCapabilityUrl: String?,
        openSimExtras: [String: String]?,
        simulatorFeatureBooleans: [String: Bool]?,
        simulatorFeatureStrings: [String: String]? = nil,
        simulatorFeatureNumbers: [String: Double]? = nil,
        simulatorFeatureLists: [String: [String]]? = nil,
        loginMaxAgentGroups: Int?? = nil
    ) -> Bool {
        if let token,
           GridCapabilityInputGuard914.decide(
               captured: token,
               currentGeneration: gridInputGeneration,
               currentGridKey: lastGridKey
           ) != .accept {
            return false
        }
        if let seedCapabilityUrl {
            gridSeedCapabilityUrl = seedCapabilityUrl
        }
        if let openSimExtras {
            gridOpenSimExtras = openSimExtras
            gridHasOpenSimExtras = true
        }
        if let simulatorFeatureBooleans {
            gridSimulatorFeatureBooleans =
                simulatorFeatureBooleans
        }
        if let simulatorFeatureStrings {
            gridSimulatorFeatureStrings =
                simulatorFeatureStrings
        }
        if let simulatorFeatureNumbers {
            gridSimulatorFeatureNumbers =
                simulatorFeatureNumbers
        }
        if let simulatorFeatureLists {
            gridSimulatorFeatureLists =
                simulatorFeatureLists
        }
        if let loginMaxAgentGroups {
            gridLoginMaxAgentGroups = loginMaxAgentGroups
        }
        return true
    }

    /// c913: drop every grid input (logout / grid switch)
    /// so one grid's seed/extras/features never leak
    /// into the next login's profile.
    func clearGridCapabilityInputs() {
        gridInputGeneration =
            GridCapabilityInputGuard914
                .generationAfterClear(gridInputGeneration)
        gridSeedCapabilityUrl = ""
        gridOpenSimExtras = [:]
        gridHasOpenSimExtras = false
        gridSimulatorFeatureBooleans = [:]
        gridSimulatorFeatureStrings = [:]
        gridSimulatorFeatureNumbers = [:]
        gridSimulatorFeatureLists = [:]
        gridLoginMaxAgentGroups = nil
    }

    func applyCapabilities(_ capabilities: [String: String]) {
        let filtered = endpointSecurityPolicy.filterCapabilityUrls(capabilities)
        sessionCapabilities = filtered
        onCapabilitiesChanged?(filtered)
    }

    /// Forgets a capability URL (such as `ExtEnvironment` after HTTP 404/410)
    /// only when the currently active capability URL still matches `goneUrl`
    /// (`EnvironmentGonePolicy.decide`), disabling grid apply for the current
    /// session without disconnecting or clobbering a refreshed capability URL.
    @discardableResult
    func forgetGoneCapability(_ key: String, matching goneUrl: String) -> Bool {
        let decision = EnvironmentGonePolicy.decide(
            currentEnvironmentBase: sessionCapabilities[key],
            goneBase: goneUrl
        )
        guard decision.forgetEnvironmentBase else { return false }
        var updated = sessionCapabilities
        updated.removeValue(forKey: key)
        sessionCapabilities = updated
        onCapabilitiesChanged?(updated)
        return true
    }

    // MARK: - Saved Passwords & Biometric Unlock

    private func savePasswordPreferenceKey(gridKey: String, avatarName: String) -> String? {
        let normalized = KeychainStore.savedPasswordAccount(gridKey: gridKey, avatarName: avatarName)
        guard !normalized.isEmpty else { return nil }
        return "\(Prefs.savePasswordAccountPrefix)\(normalized)"
    }

    /// Returns whether the user has opted into saving a password for `(gridKey, avatarName)`.
    /// Stores only a boolean preference — never plaintext passwords.
    func savePasswordPreference(gridKey: String, avatarName: String) -> Bool {
        if hasSavedPassword(gridKey: gridKey, avatarName: avatarName) {
            return true
        }
        guard let prefKey = savePasswordPreferenceKey(gridKey: gridKey, avatarName: avatarName),
              defaults.object(forKey: prefKey) != nil else {
            return false
        }
        return defaults.bool(forKey: prefKey)
    }

    func setSavePasswordPreference(_ enabled: Bool, gridKey: String, avatarName: String) {
        defaults.set(enabled, forKey: Prefs.savePassword)
        if let prefKey = savePasswordPreferenceKey(gridKey: gridKey, avatarName: avatarName) {
            defaults.set(enabled, forKey: prefKey)
        }
    }

    /// Non-interactively checks whether a Keychain password exists for `(gridKey, avatarName)`.
    func hasSavedPassword(gridKey: String, avatarName: String) -> Bool {
        keychain.hasSavedPassword(gridKey: gridKey, avatarName: avatarName)
    }

    /// Persists a password to `KeychainStore` under `linkpoint.saved-password`
    /// with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and `.userPresence` ACL.
    @discardableResult
    func savePassword(_ password: String, gridKey: String, avatarName: String) -> OSStatus {
        let status = keychain.writeSavedPassword(password, gridKey: gridKey, avatarName: avatarName)
        if status == errSecSuccess {
            setSavePasswordPreference(true, gridKey: gridKey, avatarName: avatarName)
        }
        return status
    }

    /// Deletes the saved Keychain password for `(gridKey, avatarName)`, disables the
    /// account's save-password preference, and clears any host-held `LoginFormDraft`.
    @discardableResult
    func clearSavedPassword(gridKey: String, avatarName: String) -> OSStatus {
        let status = keychain.deleteSavedPassword(gridKey: gridKey, avatarName: avatarName)
        if let prefKey = savePasswordPreferenceKey(gridKey: gridKey, avatarName: avatarName) {
            defaults.removeObject(forKey: prefKey)
        }
        clearLoginDraft(reason: .savedPasswordsCleared)
        return status
    }

    /// Evaluates biometrics / device passcode and returns the unlocked saved password.
    func unlockSavedPassword(
        gridKey: String,
        avatarName: String,
        reason: String
    ) async -> BiometricUnlockOutcome {
        await biometricEvaluator.unlockSavedPassword(
            gridKey: gridKey,
            avatarName: avatarName,
            reason: reason,
            keychain: keychain
        )
    }

    // MARK: - In-Memory Login Draft (`LoginDraftRestorePolicy`)

    /// Syncs the in-memory login form draft for view recreation (e.g., runtime language switch).
    /// Plaintext passwords live strictly in process memory and never enter `UserDefaults` or state restoration.
    func syncLoginDraft(
        gridKey: String,
        avatarName: String,
        password: String,
        passwordVisible: Bool,
        passwordEditedManually: Bool,
        unlockedAccountKey: LoginDraftAccountKey? = nil,
        customStartMode: Bool? = nil,
        customStartInput: String? = nil,
        start: String? = nil
    ) {
        let accountKey = LoginDraftAccountKey(gridKey: gridKey, avatarName: avatarName)
        loginFormDraft = LoginDraftRestorePolicy.syncedDraft(
            accountKey: accountKey,
            password: password,
            passwordVisible: passwordVisible,
            passwordEditedManually: passwordEditedManually,
            unlockedAccountKey: unlockedAccountKey,
            now: nowProvider()
        )
        if let customStartMode, let customStartInput, let start {
            loginDraftCustomStart = (
                customStartMode: customStartMode,
                customStartInput: customStartInput,
                start: start
            )
        }
    }

    /// Builds a restore plan for a recreated `LoginView`, clearing the draft if expired.
    /// `unlockedAccountKey` is always `nil` and biometric unlocks never carry over across recreation.
    func restoreLoginDraftPlan(
        gridKey: String,
        avatarName: String,
        biometricGateEnabled: Bool = true
    ) -> LoginDraftRestorePolicy.RestorePlan? {
        let now = nowProvider()
        if let draft = loginFormDraft, draft.isExpired(now: now) {
            clearLoginDraft(reason: .draftExpired)
            return nil
        }
        let accountKey = LoginDraftAccountKey(gridKey: gridKey, avatarName: avatarName)
        return LoginDraftRestorePolicy.restorePlan(
            draft: loginFormDraft,
            accountKey: accountKey,
            hasSavedPassword: hasSavedPassword(gridKey: gridKey, avatarName: avatarName),
            biometricGateEnabled: biometricGateEnabled,
            now: now
        )
    }

    /// Returns the in-memory custom start state if still valid for the current draft lifetime.
    func currentLoginDraftCustomStart() -> (customStartMode: Bool, customStartInput: String, start: String)? {
        if let draft = loginFormDraft, draft.isExpired(now: nowProvider()) {
            clearLoginDraft(reason: .draftExpired)
            return nil
        }
        return loginDraftCustomStart
    }

    func resolveRestoredLoginDestination(
        customStartMode: Bool,
        customStartInput: String,
        start: String
    ) -> LoginDraftRestorePolicy.RestoredDestination {
        LoginDraftRestorePolicy.resolveRestoredDestination(
            customStartMode: customStartMode,
            customStartInput: customStartInput,
            start: start
        )
    }

    func clearLoginDraft(reason: LoginDraftRestorePolicy.ClearEvent) {
        guard LoginDraftRestorePolicy.shouldClear(on: reason) else { return }
        loginFormDraft = nil
        loginDraftCustomStart = nil
    }

    // MARK: - Saved Accounts

    func setRememberName(_ value: Bool) {
        rememberName = value
        defaults.set(value, forKey: Prefs.rememberName)
    }

    func recordSavedAccount(
        gridKey: String,
        name: String,
        start: String,
        customUrl: String = "",
        customGridLabel: String = ""
    ) {
        let isCustomGrid = CustomGridStore.isCustomKey(gridKey)
        let storedCustomGrid = CustomGridStore.record(forKey: gridKey, in: defaults)
        let trimmedCustomUrl = customUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedCustomUrl = isCustomGrid
            ? (trimmedCustomUrl.isEmpty ? (storedCustomGrid?.loginUrl ?? "") : trimmedCustomUrl)
            : ""
        let trimmedCustomLabel = customGridLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedCustomLabel = isCustomGrid
            ? (trimmedCustomLabel.isEmpty ? (storedCustomGrid?.label ?? "") : trimmedCustomLabel)
            : ""
        let sanitized = LoginProfile.sanitized(
            name: name,
            gridKey: gridKey,
            customUrl: resolvedCustomUrl,
            customGridLabel: resolvedCustomLabel,
            start: start,
            lastLoginMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        let profile = CustomGridStore.migrateLegacyCustomProfile(sanitized, in: defaults)
        savedProfiles = upsertLoginProfile(savedProfiles, profile)
        LoginProfileStore.save(savedProfiles, to: defaults)
    }

    func removeSavedAccount(_ profile: LoginProfile) {
        savedProfiles = removeLoginProfile(savedProfiles, name: profile.name, gridKey: profile.gridKey)
        LoginProfileStore.save(savedProfiles, to: defaults)
        MfaHardeningPolicy.deleteMfaHash(
            gridKey: profile.gridKey,
            name: profile.name,
            keychain: keychain
        )
        _ = clearSavedPassword(gridKey: profile.gridKey, avatarName: profile.name)
        if let onRemoveSavedAccount {
            onRemoveSavedAccount(profile)
        } else {
            OutfitLookbookStore.clearPersistedAccountData(
                gridKey: profile.gridKey,
                name: profile.name,
                defaults: defaults
            )
        }
    }

    private struct ResolvedSwitchTarget {
        let profile: LoginProfile
        let customUrl: String
        let customLabel: String
        let loginUrl: String
        let allowInsecureHTTP: Bool
        let gridOrigin: LocalSimulatorAutoStartPolicy.GridOrigin
    }

    private static func builtInLoginURL(forGridKey key: String) -> String {
        switch migratedGridKey(key) {
        case "agni":
            return "https://login.agni.lindenlab.com/cgi-bin/login.cgi"
        case "aditi":
            return "https://login.aditi.lindenlab.com/cgi-bin/login.cgi"
        case "osgrid":
            return "https://login.osgrid.org/"
        case "kitely":
            return "https://login.kitely.com/"
        case LocalRegion.gridKey:
            return LocalRegion.localLoginURL
        #if DEBUG
            case "opensim-local":
                return "http://127.0.0.1:9000/"
        #endif
        default:
            return "https://login.agni.lindenlab.com/cgi-bin/login.cgi"
        }
    }

    private func resolveSwitchTarget(for profile: LoginProfile) -> ResolvedSwitchTarget {
        let migratedProfile = CustomGridStore.migrateLegacyCustomProfile(profile, in: defaults)
        let isCustomGrid = CustomGridStore.isCustomKey(migratedProfile.gridKey)
        let resolvedCustomUrl: String
        let resolvedCustomLabel: String
        let resolvedAllowInsecureHTTP: Bool
        if isCustomGrid {
            let trimmedUrl = migratedProfile.customUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedLabel = migratedProfile.customGridLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedUrl.isEmpty {
                resolvedCustomUrl = trimmedUrl
                if CustomGridStore.isPersistedCustomKey(migratedProfile.gridKey),
                   CustomGridStore.grid(forKey: migratedProfile.gridKey, in: defaults) == nil {
                    CustomGridStore.add(
                        label: trimmedLabel.isEmpty
                            ? CustomGridStore.fallbackLabel(forLoginUrl: resolvedCustomUrl)
                            : trimmedLabel,
                        loginUrl: resolvedCustomUrl,
                        key: migratedProfile.gridKey,
                        to: defaults
                    )
                }
            } else {
                resolvedCustomUrl = CustomGridStore.grid(forKey: migratedProfile.gridKey, in: defaults)?.loginUrl ?? ""
            }
            if !trimmedLabel.isEmpty {
                resolvedCustomLabel = trimmedLabel
            } else {
                resolvedCustomLabel = CustomGridStore.grid(forKey: migratedProfile.gridKey, in: defaults)?.label ?? ""
            }
            resolvedAllowInsecureHTTP = CustomGridStore.record(
                forKey: migratedProfile.gridKey,
                in: defaults
            )?.allowInsecureHTTP ?? false
        } else {
            resolvedCustomUrl = ""
            resolvedCustomLabel = ""
            resolvedAllowInsecureHTTP = false
        }
        let loginUrl = isCustomGrid
            ? resolvedCustomUrl
            : Self.builtInLoginURL(forGridKey: migratedProfile.gridKey)
        let origin: LocalSimulatorAutoStartPolicy.GridOrigin = isCustomGrid ? .custom : .builtIn
        return ResolvedSwitchTarget(
            profile: migratedProfile,
            customUrl: resolvedCustomUrl,
            customLabel: resolvedCustomLabel,
            loginUrl: loginUrl,
            allowInsecureHTTP: resolvedAllowInsecureHTTP,
            gridOrigin: origin
        )
    }

    private func applySwitchAccountPrefs(_ target: ResolvedSwitchTarget) {
        clearLoginDraft(reason: .accountChanged)
        defaults.set(target.profile.gridKey, forKey: Prefs.gridKey)
        defaults.set(target.customUrl, forKey: Prefs.customGridUrl)
        defaults.set(target.customLabel, forKey: Prefs.customGridLabel)
        defaults.set(target.profile.name, forKey: Prefs.rememberedName)
        defaults.set(true, forKey: Prefs.rememberName)
        defaults.set(target.profile.start, forKey: Prefs.startLocation)
        rememberName = true
        lastGridKey = target.profile.gridKey
        lastCustomGridUrl = target.customUrl
        lastCustomGridLabel = target.customLabel
        rememberedName = target.profile.name
        startLocation = target.profile.start
    }

    private func fallbackSwitchToLoginForm(_ target: ResolvedSwitchTarget) {
        resetNotificationPresentation()
        onSwitchSavedAccount?()
        applySwitchAccountPrefs(target)
        if hasLiveSession {
            logout()
        } else {
            clearNotificationsForSessionEnd(summary: "Expired (switched account)")
            if state != .idle {
                state = .idle
            }
        }
    }

    private func preflightAltSwitchEligibility(_ target: ResolvedSwitchTarget) -> AltSwitchFallbackReason? {
        guard hasSavedPassword(gridKey: target.profile.gridKey, avatarName: target.profile.name) else {
            return .noSavedPassword
        }
        if LocalSimulatorAutoStartPolicy.requiresTermsAcceptance(
            gridKey: target.profile.gridKey,
            origin: target.gridOrigin
        ), !TosAcceptance.isAccepted(gridKey: target.profile.gridKey, defaults: defaults) {
            return .missingTermsAcceptance
        }
        let transportGridKey = target.gridOrigin == .builtIn
            ? target.profile.gridKey
            : CustomGridStore.legacyCustomKey
        if LoginTransportSecurity.validateLoginURL(
            target.loginUrl,
            gridKey: transportGridKey,
            allowInsecureHTTP: target.allowInsecureHTTP
        ) != .allow {
            return .transportRejected
        }
        return nil
    }

    /// Switches to a saved account. When a Keychain password is saved and both
    /// per-grid `TosAcceptance` and `LoginTransportSecurity.validateLoginURL` pass,
    /// prompts biometric unlock, logs out cleanly, and auto-signs into the target alt.
    /// Otherwise falls back immediately to the pre-filled `LoginView`.
    func switchToSavedAccount(_ profile: LoginProfile) {
        let target = resolveSwitchTarget(for: profile)
        if preflightAltSwitchEligibility(target) != nil {
            fallbackSwitchToLoginForm(target)
            return
        }
        Task { @MainActor [weak self] in
            _ = await self?.switchToSavedAccountAsync(profile)
        }
    }

    /// Async entry point for biometric alt switching (used by `switchToSavedAccount`
    /// and deterministic unit tests).
    @discardableResult
    func switchToSavedAccountAsync(
        _ profile: LoginProfile,
        biometricReason: String? = nil
    ) async -> AltSwitchOutcome {
        let target = resolveSwitchTarget(for: profile)
        let accountKey = KeychainStore.savedPasswordAccount(
            gridKey: target.profile.gridKey,
            avatarName: target.profile.name
        )
        guard let attempt = biometricUnlockAttemptGuard.begin(
            accountKey: accountKey
        ) else {
            return .alreadyInFlight
        }
        if let ineligibleReason = preflightAltSwitchEligibility(target) {
            _ = biometricUnlockAttemptGuard.complete(
                attempt: attempt,
                currentAccountKey: accountKey
            )
            fallbackSwitchToLoginForm(target)
            return .fallbackToLogin(reason: ineligibleReason)
        }

        let promptReason = biometricReason ?? "Sign in as \(target.profile.name)"
        let unlockOutcome = await unlockSavedPassword(
            gridKey: target.profile.gridKey,
            avatarName: target.profile.name,
            reason: promptReason
        )
        guard biometricUnlockAttemptGuard.complete(
            attempt: attempt,
            currentAccountKey: accountKey
        ) else {
            return .alreadyInFlight
        }
        switch unlockOutcome {
        case .unlocked(let unlockedPassword):
            resetNotificationPresentation()
            onSwitchSavedAccount?()
            applySwitchAccountPrefs(target)
            if let onAltSwitchAutoLoginRequested {
                onAltSwitchAutoLoginRequested(
                    target.profile.gridKey,
                    target.customUrl,
                    target.customLabel,
                    target.profile.name,
                    unlockedPassword,
                    target.profile.start,
                    target.allowInsecureHTTP
                )
            } else {
                if hasLiveSession {
                    logout()
                } else {
                    clearNotificationsForSessionEnd(summary: "Expired (switched account)")
                    if state != .idle {
                        state = .idle
                    }
                }
            }
            return .autoSignedIn
        case .notFound:
            fallbackSwitchToLoginForm(target)
            return .fallbackToLogin(reason: .noSavedPassword)
        case .cancelled:
            fallbackSwitchToLoginForm(target)
            return .fallbackToLogin(reason: .biometricCancelled)
        case .unavailable:
            fallbackSwitchToLoginForm(target)
            return .fallbackToLogin(reason: .biometricUnavailable)
        case .failed:
            fallbackSwitchToLoginForm(target)
            return .fallbackToLogin(reason: .biometricFailed)
        }
    }

    // MARK: - Background Session Policy (gap G-426-3)

    func setAutoReconnect(_ value: Bool) {
        var next = backgroundSessionSettings
        next.autoReconnect = value
        applyBackgroundSessionSettings(next)
    }

    func setNotifyImGroup(_ value: Bool) {
        var next = backgroundSessionSettings
        next.notifyImGroup = value
        applyBackgroundSessionSettings(next)
    }

    func setNotifyLocalChat(_ value: Bool) {
        var next = backgroundSessionSettings
        next.notifyLocalChat = value
        applyBackgroundSessionSettings(next)
    }

    func setKeepConnection(_ value: Bool) {
        var next = backgroundSessionSettings
        next.keepConnection = value
        applyBackgroundSessionSettings(next)
    }

    var notificationCategoryStates: [NotificationCategorySetting: Bool] {
        [
            .privateIM: notifyPrivateIM,
            .groupChat: notifyGroupChat,
            .localChat: backgroundSessionSettings.notifyLocalChat,
            .worldAlerts: notifyWorldAlerts,
        ]
    }

    func isNotificationCategoryEnabled(_ category: NotificationCategorySetting) -> Bool {
        switch category {
        case .privateIM:
            return notifyPrivateIM
        case .groupChat:
            return notifyGroupChat
        case .localChat:
            return backgroundSessionSettings.notifyLocalChat
        case .worldAlerts:
            return notifyWorldAlerts
        }
    }

    func setNotificationCategory(_ category: NotificationCategorySetting, enabled: Bool) {
        let defaults = UserDefaults.standard
        switch category {
        case .privateIM:
            notifyPrivateIM = enabled
            defaults.set(enabled, forKey: "notify_private_im")
            setNotifyImGroup(notifyPrivateIM || notifyGroupChat)
        case .groupChat:
            notifyGroupChat = enabled
            defaults.set(enabled, forKey: "notify_group_chat")
            setNotifyImGroup(notifyPrivateIM || notifyGroupChat)
        case .localChat:
            setNotifyLocalChat(enabled)
        case .worldAlerts:
            notifyWorldAlerts = enabled
            defaults.set(enabled, forKey: "notify_world_alerts")
        }
    }

    private func applyBackgroundSessionSettings(_ next: BackgroundSessionPolicy.Settings) {
        backgroundSessionSettings = next
        onBackgroundSessionSettingsChanged?(next)
    }

    func applyReloginState(active: Bool, statusText: String, attempt: Int) {
        // C.42: equal values do not rebuild observers.
        if isAutoReconnecting != active { isAutoReconnecting = active }
        if reconnectingStatusText != statusText { reconnectingStatusText = statusText }
        if reconnectingAttempt != attempt { reconnectingAttempt = attempt }
        if case .disconnected(let current) = state,
           current.isAutoReconnecting != active
           || current.reconnectingStatusText != (active ? statusText : nil)
           || current.reconnectingAttempt != (active ? attempt : 0)
           || current.isReconnecting != (active ? current.isReconnecting : false) {
            state = .disconnected(DisconnectedSession(
                session: current.session,
                reasonKey: current.reasonKey,
                isReconnecting: active ? current.isReconnecting : false,
                needsPassword: current.needsPassword,
                needsMfa: current.needsMfa,
                errorMessage: current.errorMessage,
                isAutoReconnecting: active,
                reconnectingStatusText: active ? statusText : nil,
                reconnectingAttempt: active ? attempt : 0
            ))
        }
    }

    @discardableResult
    func beginConnectionGeneration() -> Int {
        kickGate.beginConnection()
    }

    var mayAutoReconnectAfterDisconnect: Bool {
        kickGate.mayAutoReconnect()
    }

    @discardableResult
    func handleSimulatorKick(reason: String, generation: Int) -> DisconnectOrderingPolicy.KickDecision? {
        guard let decision = kickGate.handleKick(generation: generation) else { return nil }
        let sequence = DisconnectOrderingPolicy.kickEventSequence(reason: reason)
        for case .kickNotice(let resolvedReason, _) in sequence {
            recordUnexpectedDisconnectNotice(
                reason: resolvedReason,
                kicked: true
            )
        }
        if decision.cancelAutoReconnect {
            applyReloginState(
                active: false,
                statusText: DisconnectOrderingPolicy.defaultStatusText,
                attempt: 0
            )
        }
        return decision
    }

    func resetBoundedSessionCaches(clearKnownNames: Bool) {
        let plan = BoundedSessionCachesPolicy.resetPlan(clearKnownNames: clearKnownNames)
        if plan.clearKnownNames {
            boundedKnownNamesCache.clear()
        }
        if plan.clearGroupNames {
            boundedGroupNamesCache.clear()
        }
    }

    func syncLoginFormDraft(
        gridKey: String,
        avatarName: String,
        password: String,
        passwordVisible: Bool,
        passwordEditedManually: Bool,
        now: TimeInterval = Date().timeIntervalSince1970
    ) {
        let accountKey = LoginDraftAccountKey(gridKey: gridKey, avatarName: avatarName)
        inMemoryLoginDraft = LoginDraftRestorePolicy.syncedDraft(
            accountKey: accountKey,
            password: password,
            passwordVisible: passwordVisible,
            passwordEditedManually: passwordEditedManually,
            unlockedAccountKey: nil,
            now: now
        )
    }

    func loginFormRestorePlan(
        gridKey: String,
        avatarName: String,
        hasSavedPassword: Bool,
        biometricGateEnabled: Bool,
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> LoginDraftRestorePolicy.RestorePlan? {
        let accountKey = LoginDraftAccountKey(gridKey: gridKey, avatarName: avatarName)
        return LoginDraftRestorePolicy.restorePlan(
            draft: inMemoryLoginDraft,
            accountKey: accountKey,
            hasSavedPassword: hasSavedPassword,
            biometricGateEnabled: biometricGateEnabled,
            now: now
        )
    }

    func clearLoginFormDraft(on event: LoginDraftRestorePolicy.ClearEvent) {
        if LoginDraftRestorePolicy.shouldClear(on: event) {
            inMemoryLoginDraft = nil
        }
    }

    func loginLanguageButtonPlan(
        selectedTag: String,
        systemTag: String
    ) -> LoginDraftRestorePolicy.LanguageButtonPlan {
        LoginDraftRestorePolicy.languageButtonPlan(
            selectedTag: selectedTag,
            systemTag: systemTag
        )
    }

    // MARK: - SLurl Deep Links

    @discardableResult
    func handleExternalSlurl(_ rawUri: String) -> Bool {
        guard let dest = SlurlParser.parseUrl(rawUri) else { return false }
        AutoBugReporter.shared.recordBreadcrumb(
            category: "slurl",
            message: "External SLurl received: \(dest.toDisplayLabel())"
        )
        switch state {
        case .idle, .failed, .needsMfa:
            stagePendingLoginDestination(dest)
            return true
        case .working, .connected, .disconnected:
            onQueueInSessionTeleport?(dest)
            return true
        }
    }

    /// Stages a cross-grid SLurl destination before logging out of the active
    /// session so `LoginView` opens with the target grid and region prefilled
    /// (or with an inline recovery notice if the host is unknown or ambiguous).
    func stageCrossGridLoginDestination(_ dest: SlurlDestination) {
        stagePendingLoginDestination(dest)
    }

    private func stagePendingLoginDestination(_ dest: SlurlDestination) {
        let trimmedHost = dest.gridHost?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedHost.isEmpty {
            defaults.set(dest.toStartLocationUri(), forKey: Prefs.startLocation)
            startLocation = dest.toStartLocationUri()
            pendingLoginGridResolution = .unspecified
            pendingLoginDestination = dest
            return
        }

        switch GridRegistry.resolveHost(trimmedHost, in: defaults) {
        case .builtIn(let key):
            defaults.set(key, forKey: Prefs.gridKey)
            defaults.set("", forKey: Prefs.customGridUrl)
            defaults.set("", forKey: Prefs.customGridLabel)
            lastGridKey = key
            lastCustomGridUrl = ""
            lastCustomGridLabel = ""
            defaults.set(dest.toStartLocationUri(), forKey: Prefs.startLocation)
            startLocation = dest.toStartLocationUri()
            pendingLoginGridResolution = .builtIn(gridKey: key)
            pendingLoginDestination = dest
        case .custom(let record):
            defaults.set(record.key, forKey: Prefs.gridKey)
            defaults.set(record.loginUrl, forKey: Prefs.customGridUrl)
            defaults.set(record.label, forKey: Prefs.customGridLabel)
            lastGridKey = record.key
            lastCustomGridUrl = record.loginUrl
            lastCustomGridLabel = record.label
            defaults.set(dest.toStartLocationUri(), forKey: Prefs.startLocation)
            startLocation = dest.toStartLocationUri()
            pendingLoginGridResolution = .custom(record)
            pendingLoginDestination = dest
        case .ambiguous, .unknown:
            // Do not overwrite the active grid or start location when the host
            // cannot be resolved unambiguously; LoginView surfaces an inline
            // recovery notice for the pending destination.
            pendingLoginGridResolution = SlurlGridResolver.resolve(gridHost: dest.gridHost, in: defaults)
            pendingLoginDestination = dest
        }
    }

    func consumePendingLoginDestination() {
        pendingLoginDestination = nil
        pendingLoginGridResolution = nil
    }

    // MARK: - Scene Lifecycle

    func scenePhaseChanged(_ phase: ScenePhase) {
        isSceneForegroundActive = (phase == .active)
        isAppActive = (phase == .active)
        if phase == .background {
            clearLoginDraft(reason: .sceneBackgrounded)
            clearLoginFormDraft(on: .sceneBackgrounded)
        }
        onScenePhaseChanged?(phase)
        if phase == .active {
            onSceneBecameActive?()
        }
    }

    // MARK: - Diagnostics & Bug Reporting

    func refreshDiagnosticsState() {
        if diagnosticsRefreshTask != nil {
            if diagnosticsRefreshIOStarted {
                diagnosticsRefreshNeedsFollowUp = true
            }
            return
        }
        startDiagnosticsRefresh()
    }

    /// Wait for any in-flight (and queued follow-up) diagnostics refresh to complete.
    func waitForDiagnosticsRefresh() async {
        while let task = diagnosticsRefreshTask {
            await task.value
        }
    }

    private func invalidateAndRefreshDiagnosticsState() {
        diagnosticsRefreshGeneration &+= 1
        if diagnosticsRefreshTask != nil {
            diagnosticsRefreshNeedsFollowUp = true
        } else {
            startDiagnosticsRefresh()
        }
    }

    private func startDiagnosticsRefresh() {
        diagnosticsRefreshGeneration &+= 1
        let generation = diagnosticsRefreshGeneration
        diagnosticsRefreshIOStarted = false
        diagnosticsRefreshNeedsFollowUp = false

        diagnosticsRefreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            self.diagnosticsRefreshIOStarted = true
            self.diagnosticsRefreshScanCount += 1
            let snapshot = await AutoBugReporter.shared.performBackgroundIO {
                let reports = DiagnosticsReporter.shared.pendingReports()
                let fallbackCount = DiagnosticsReporter.shared.fallbackPendingCount
                let lastFlush = DiagnosticsReporter.shared.lastFlushDescription
                let lastOutcome = DiagnosticsReporter.shared.lastFlushOutcome
                let unacknowledgedId = DiagnosticsStore.loadUnacknowledgedCrashId()
                return DiagnosticsSnapshot(
                    pendingReports: reports,
                    fallbackPendingCount: fallbackCount,
                    lastFlushDescription: lastFlush,
                    lastFlushOutcome: lastOutcome,
                    unacknowledgedCrashId: unacknowledgedId
                )
            }
            guard !Task.isCancelled else {
                self.diagnosticsRefreshTask = nil
                self.diagnosticsRefreshIOStarted = false
                self.diagnosticsRefreshNeedsFollowUp = false
                return
            }
            if self.diagnosticsRefreshGeneration == generation {
                self.applyDiagnosticsSnapshot(snapshot)
            }
            self.diagnosticsRefreshTask = nil
            self.diagnosticsRefreshIOStarted = false
            if self.diagnosticsRefreshNeedsFollowUp {
                self.diagnosticsRefreshNeedsFollowUp = false
                self.startDiagnosticsRefresh()
            }
        }
    }

    private func applyDiagnosticsSnapshot(_ snapshot: DiagnosticsSnapshot) {
        let prompt = AutoBugReporter.shared.refreshPendingCrashPrompt(
            from: snapshot.pendingReports,
            preferredId: snapshot.unacknowledgedCrashId
        )
        diagnosticsPendingReports = snapshot.pendingReports
        diagnosticsPendingCount = snapshot.pendingReports.count + snapshot.fallbackPendingCount
        diagnosticsLastFlush = snapshot.lastFlushDescription
        diagnosticsLastFlushOutcome = snapshot.lastFlushOutcome
        diagnosticsPendingCrashPrompt = prompt
        diagnosticsCrashCount = snapshot.pendingReports.filter { $0.kind == .crash }.count
        diagnosticsSentReportIds = AutoBugReporter.shared.sentReportIds
    }

    func dismissCrashPrompt(reportId: String? = nil) {
        let knownCrashIds = diagnosticsPendingReports
            .filter { $0.kind == .crash }
            .map(\.id)
        AutoBugReporter.shared.dismissCrashPrompt(
            reportId,
            knownCrashIds: knownCrashIds.isEmpty ? nil : knownCrashIds
        )
        diagnosticsPendingCrashPrompt = nil
        diagnosticsSentReportIds = AutoBugReporter.shared.sentReportIds
        invalidateAndRefreshDiagnosticsState()
    }

    func reopenCrashPrompt(reportId: String) {
        let preloaded = diagnosticsPendingReports.first { $0.id == reportId }
        AutoBugReporter.shared.reopenCrashPrompt(reportId, report: preloaded)
        if let preloaded {
            diagnosticsPendingCrashPrompt = preloaded
        }
        invalidateAndRefreshDiagnosticsState()
    }

    func deleteBugReport(reportId: String) {
        AutoBugReporter.shared.deleteReport(reportId: reportId)
        invalidateAndRefreshDiagnosticsState()
    }

    func clearAllBugReports() {
        AutoBugReporter.shared.clearAll()
        invalidateAndRefreshDiagnosticsState()
    }

    func sendCrashReportToGitHub(
        report: BugReport,
        additionalNotes: String = "",
        urlOpener: ((URL) -> Void)? = nil
    ) -> (payload: GitHubIssuePayload, launched: Bool) {
        let knownCrashIds = diagnosticsPendingReports
            .filter { $0.kind == .crash }
            .map(\.id)
        let result = AutoBugReporter.shared.sendBugReportToGitHub(
            report: report,
            additionalNotes: additionalNotes,
            knownCrashIds: knownCrashIds.isEmpty ? nil : knownCrashIds,
            urlOpener: urlOpener
        )
        diagnosticsPendingCrashPrompt = nil
        diagnosticsSentReportIds = AutoBugReporter.shared.sentReportIds
        invalidateAndRefreshDiagnosticsState()
        return result
    }

    func createAndSendManualBugReportToGitHub(
        summary: String,
        notes: String,
        urlOpener: ((URL) -> Void)? = nil
    ) -> (payload: GitHubIssuePayload, launched: Bool)? {
        let result = AutoBugReporter.shared.createAndSendManualBugReportToGitHub(
            summary: summary, notes: notes, urlOpener: urlOpener
        )
        diagnosticsPendingCrashPrompt = nil
        diagnosticsSentReportIds = AutoBugReporter.shared.sentReportIds
        invalidateAndRefreshDiagnosticsState()
        return result
    }

    func flushBugReports() {
        Task { @MainActor [weak self] in
            _ = await DiagnosticsReporter.shared.flush()
            self?.invalidateAndRefreshDiagnosticsState()
        }
    }

    func flushBugReportsIfAutoSend() {
        guard AutoBugReporter.shouldAutoUpload() else { return }
        flushBugReports()
    }

    func captureManualBugReport(title: String, detail: String) {
        _ = DiagnosticsReporter.shared.capture(kind: .manual, title: title, detail: detail)
        invalidateAndRefreshDiagnosticsState()
        flushBugReports()
    }

    func setDiagnosticsAutoSend(_ value: Bool) {
        DiagnosticsSettings.autoSend = value
        diagnosticsAutoSend = value
    }

    func setDiagnosticsEndpointOverride(_ value: String) {
        DiagnosticsSettings.endpointOverride = value
        diagnosticsEndpointOverride = value
    }

    // MARK: - General ViewerNotice consumer (U-63 O-U63-5)

    /// Consume a core `ViewerNotice` identified by one of the 20 core notice
    /// keys in `docs/I18N-IOS.md:L122-L136`, resolving it in the active app
    /// locale with shell-side `{name}` / `{reason}` / `{status}` substitution.
    func consumeViewerNotice(
        key: ViewerNoticeKey,
        substitutions: [String: String] = [:]
    ) {
        let locale = appLocaleProvider?() ?? .current
        let message = key.localizedMessage(
            locale: locale,
            substitutions: substitutions
        )
        consumeViewerNotice(
            message: message,
            category: key.category,
            isDisconnect: key.isDisconnect,
            key: key.rawValue
        )
    }

    /// Consume an already-localized `ViewerNotice` message (e.g. emitted by
    /// `ViewerSession.t()` on the core side) and publish it to
    /// `ViewerNoticeBannerView` and any matching sheet inline error slot.
    func consumeViewerNotice(
        message: String,
        category: ViewerNoticeCategory = .general,
        isDisconnect: Bool = false,
        key: String? = nil
    ) {
        viewerNoticeQueue.enqueue(
            ViewerNoticeItem(
                key: key,
                category: category,
                message: message,
                isDisconnect: isDisconnect
            )
        )
        viewerNotices = viewerNoticeQueue.items
    }

    /// Dismiss a single surfaced `ViewerNotice` by id.
    func dismissViewerNotice(id: UUID) {
        viewerNoticeQueue.dismiss(id: id)
        viewerNotices = viewerNoticeQueue.items
    }

    /// Dismiss all surfaced `ViewerNotice` items for a specific category
    /// (e.g. inline error slot dismissal in `CameraView` or `TextModeView`).
    func dismissViewerNotices(in category: ViewerNoticeCategory) {
        viewerNoticeQueue.dismiss(category: category)
        viewerNotices = viewerNoticeQueue.items
    }

    /// Clear all surfaced `ViewerNotice` items (called on logout).
    func clearViewerNotices() {
        viewerNoticeQueue.clear()
        viewerNotices = []
    }

    // MARK: - Wave 3: Security, MFA, Redaction & Network Handover

    func updateEndpointSecurityPolicy(allowsLocal: Bool) {
        endpointSecurityPolicy = EndpointSecurityPolicy(allowsLocal: allowsLocal)
    }

    /// s1828: full-policy update -- the allowsLocal-only
    /// form dropped the per-grid cleartext/TLS opt-ins
    /// for every lifecycle-store consumer.
    func updateEndpointSecurityPolicy(
        _ policy: EndpointSecurityPolicy
    ) {
        endpointSecurityPolicy = policy
    }

    func isEndpointAddressAllowed(_ addressBytes: [UInt8]) -> Bool {
        endpointSecurityPolicy.isAllowed(addressBytes: addressBytes)
    }

    func isExplicitLocalLoginUrl(_ rawUrl: String) -> Bool {
        EndpointSecurityPolicy.isExplicitLocalUrl(rawUrl)
    }

    func sanitizeMfaCode(_ raw: String) -> String {
        MfaHardeningPolicy.sanitizeMfaToken(raw)
    }

    func showsMfaInputField(needsMfa: Bool, grid: String, input: String) -> Bool {
        MfaHardeningPolicy.showsMfaField(needsMfa: needsMfa, grid: grid, input: input)
    }

    func redactDiagnosticPair(key: String, renderedValue: String) -> String {
        PasswordRedactionCanonicalPolicy.pair(key: key, renderedValue: renderedValue)
    }

    @discardableResult
    func applyNetworkPathSnapshot(
        _ snapshot: NetworkHandoverRecoveryPolicy.PathSnapshot
    ) -> NetworkHandoverRecoveryPolicy.SnapshotAction {
        let action = networkInterfaceTracker.apply(snapshot)
        lastNetworkHandoverAction = action
        return action
    }

    // MARK: - Live Notifications, Restored History & Read Sync

    /// Restores persisted notifications for `agentId` on login/reconnect without
    /// replaying historical items as toasts, modals, or alert chimes.
    func restoreNotificationsForAgent(agentId: String) {
        activeNotificationAgentId = agentId
        let key = NotificationCenterPolicy.storageKey(agentId: agentId)
        let persisted = defaults.string(forKey: key).flatMap(NotificationCenterPolicy.decode)
            ?? PersistedNotifications()
        let restoredItems = NotificationCenterPolicy.expireSessionBound(
            persisted.items,
            summary: "Expired (previous session)"
        )
        notifications = restoredItems
        doNotDisturb = persisted.doNotDisturb
        notificationPresentation.reset()
        notificationPresentation.ingestRestoredHistory(restoredItems)
        persistNotifications()
    }

    /// Ingests a newly arrived live notification into the persistent feed and
    /// routes it through `notificationPresentation` for on-screen display.
    func receiveLiveNotification(_ record: NotificationRecord) {
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
        notificationPresentation.onLiveNotification(record)
    }

    /// Updates Do Not Disturb mode and persists it for the active account.
    func setDoNotDisturb(_ enabled: Bool) {
        guard doNotDisturb != enabled else { return }
        doNotDisturb = enabled
        persistNotifications()
    }

    /// Marks a notification as read in the local feed and forwards read-state
    /// sync to the session bridge (which guards `ViewerSession` calls by
    /// connection state).
    func markNotificationRead(id: String) {
        notifications = NotificationCenterPolicy.markRead(id: id, in: notifications)
        persistNotifications()
        onSyncNotificationRead?(id)
    }

    /// Marks a `LoadURL` / `IM_GOTO_URL` notification as opened/resolved and
    /// forwards the update to the session bridge (guarded by connection state).
    func markWebLinkOpened(id: String) {
        notifications = NotificationCenterPolicy.markWebLinkOpened(id: id, in: notifications)
        persistNotifications()
        onSyncWebLinkOpened?(id)
    }

    /// Resets all active toasts, auto-dismiss timers, and queued modals.
    func resetNotificationPresentation() {
        notificationPresentation.reset()
        _ = handleRegionRestartDisconnect()
    }

    // MARK: - Region-Restart Countdown & Evacuation State Machine

    /// Classifies an incoming simulator alert through `RegionRestartCountdownPolicy`,
    /// drives `RegionRestartStateMachine.apply`, updates `regionRestartState`, and
    /// routes the resulting `NotificationRecord` through `receiveLiveNotification`.
    @discardableResult
    func handleSimulatorAlert(
        _ record: NotificationRecord,
        extraParams: [String: String] = [:],
        currentRegionName: String? = nil,
        nowMs: Int64? = nil
    ) -> (record: NotificationRecord, transition: RegionRestartTransition) {
        let effectiveNowMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1_000)
        let input = RegionRestartAlertInput(
            title: record.title,
            body: record.body,
            params: extraParams,
            currentRegionName: currentRegionName ?? activeShellSession?.regionName,
            senderIsObject: record.senderIsObject
        )
        let classification: RegionRestartClassification = RegionRestartCountdownPolicy.classify(input)
        let previousState = regionRestartState
        let transition = RegionRestartStateMachine.apply(
            current: previousState,
            classification: classification,
            notificationId: record.id,
            rawMessage: record.body,
            nowMs: effectiveNowMs,
            modal: record.modal
        )

        var effectiveRecord = record
        switch transition {
        case .none:
            receiveLiveNotification(effectiveRecord)
        case .updated(let state):
            regionRestartState = state
            effectiveRecord.id = state.notificationId
            effectiveRecord.modal = state.modal
            receiveLiveNotification(effectiveRecord)
            if previousState == nil {
                onRegionRestartActivated?(state)
            }
        case .superseded(let previousId, let state):
            regionRestartState = state
            notificationPresentation.removeModalAlert(id: previousId)
            effectiveRecord.id = state.notificationId
            effectiveRecord.modal = state.modal
            receiveLiveNotification(effectiveRecord)
            onRegionRestartActivated?(state)
        case .cleared(let clearedId, let reason):
            regionRestartState = nil
            notificationPresentation.removeModalAlert(id: clearedId)
            receiveLiveNotification(effectiveRecord)
            onRegionRestartCleared?(clearedId, reason)
        }
        return (effectiveRecord, transition)
    }

    /// Evaluates a region handshake or region-ID change against
    /// `RegionRestartStateMachine.handshake` so same-region handshakes preserve
    /// active warnings while genuine moves or changed region IDs clear them.
    @discardableResult
    func handleRegionHandshake(
        regionName: String?,
        regionId: String? = nil
    ) -> RegionRestartTransition {
        let transition = RegionRestartStateMachine.handshake(
            current: regionRestartState,
            regionName: regionName,
            previousRegionName: lastRestartHandshakeRegionName,
            newRegionId: regionId,
            previousRegionId: lastRestartHandshakeRegionId
        )
        let trimmedName = regionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedName.isEmpty {
            lastRestartHandshakeRegionName = trimmedName
        }
        let trimmedId = regionId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedId.isEmpty {
            lastRestartHandshakeRegionId = trimmedId
        }
        if case .cleared(let notificationId, let reason) = transition {
            regionRestartState = nil
            notificationPresentation.removeModalAlert(id: notificationId)
            onRegionRestartCleared?(notificationId, reason)
        }
        return transition
    }

    /// Clears any active region-restart warning on session disconnect or logout
    /// through `RegionRestartStateMachine.disconnect`.
    @discardableResult
    func handleRegionRestartDisconnect() -> RegionRestartTransition {
        let transition = RegionRestartStateMachine.disconnect(current: regionRestartState)
        lastRestartHandshakeRegionName = nil
        lastRestartHandshakeRegionId = nil
        if case .cleared(let notificationId, let reason) = transition {
            regionRestartState = nil
            notificationPresentation.removeModalAlert(id: notificationId)
            onRegionRestartCleared?(notificationId, reason)
        }
        return transition
    }

    /// Executes a region-restart evacuation action on either the alert modal
    /// sheet or a Notification Center card through `RegionRestartEvacuationPolicy.actionPlan`.
    @discardableResult
    func executeRegionRestartAction(
        _ action: RegionRestartEvacuationPolicy.Action,
        notificationId: String,
        surface: RegionRestartEvacuationPolicy.Surface,
        connected: Bool? = nil,
        onTeleportLandmark: (String) -> Void,
        onTeleportHome: () -> Void,
        onDismissCard: (String) -> Void
    ) -> RegionRestartEvacuationPolicy.ActionPlan {
        let isConnected = connected ?? hasLiveSession
        let plan = RegionRestartEvacuationPolicy.actionPlan(
            action: action,
            state: regionRestartState,
            notificationId: notificationId,
            connected: isConnected,
            surface: surface
        )
        guard plan.enabled else { return plan }

        switch action {
        case .teleportLandmark(let itemId):
            onTeleportLandmark(itemId)
        case .teleportHome:
            onTeleportHome()
        case .stay, .dismiss:
            break
        }

        if plan.markRead {
            markNotificationRead(id: notificationId)
        }
        if plan.dismissCard {
            onDismissCard(notificationId)
        }
        if surface == .sheet || plan.dismissCard {
            notificationPresentation.removeModalAlert(id: notificationId)
        }
        return plan
    }

    private func persistNotifications() {
        guard let agentId = activeNotificationAgentId, !agentId.isEmpty else { return }
        let key = NotificationCenterPolicy.storageKey(agentId: agentId)
        let state = PersistedNotifications(items: notifications, doNotDisturb: doNotDisturb)
        if let encoded = NotificationCenterPolicy.encode(state) {
            defaults.set(encoded, forKey: key)
        }
    }

    private func clearNotificationsForSessionEnd(summary: String) {
        if activeNotificationAgentId != nil {
            notifications = NotificationCenterPolicy.expireSessionBound(
                notifications,
                summary: summary
            )
            persistNotifications()
        }
        resetNotificationPresentation()
        notifications = []
        doNotDisturb = false
        activeNotificationAgentId = nil
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        clearNotificationsForSessionEnd(summary: "Expired (logged out)")
        clearViewerNotices()
        sessionCapabilities = [:]
        clearGridCapabilityInputs()
        endpointSecurityPolicy = .publicOnly
        lastNetworkHandoverAction = nil
        // C.42: busy state is reset on logout, never stale past it.
        isAutoReconnecting = false
        reconnectingStatusText = BackgroundSessionPolicy.statusReconnecting
        reconnectingAttempt = 0
        state = .idle
    }
}

// MARK: - Companion Alt Monitor Badge (s1898)

// Android 02746f9c + 3a86f1f7: the compact alt-monitor
// badge keeps its visual label short ("Alts · N") and
// reports the inbox unread count independently to
// accessibility as state, never by expanding the badge
// text; the open action is labelled separately. The
// monitor cap message is formatted from the manager
// cap with singular/plural forms, never a baked-in 2.
// iOS has no companion session manager or badge host
// yet (code search: no companionUnread/altMonitor), so
// this is the policy seam the host consumes: visibility
// (active alts present, secondary actions not collapsed),
// compact label, accessibility label/value split,
// unread highlight, and the cap message. Counts clamp
// at zero. English forms match Android's default
// resources verbatim; catalog localization of these
// strings is owed with the host wiring.
// UNVERIFIED-ON-APPLE.
enum CompanionAltMonitorBadgePolicy {
    /// Android CompanionSessionManager cap.
    static let maxCompanionSessions = 2

    static func isVisible(
        activeCount: Int,
        collapseSecondary: Bool
    ) -> Bool {
        activeCount > 0 && !collapseSecondary
    }

    /// Compact visual label; unread never expands it.
    static func visualLabel(activeCount: Int) -> String {
        "Alts \u{00B7} \(max(0, activeCount))"
    }

    /// Accessibility label is the compact label alone;
    /// unread rides in `accessibilityValue` as state.
    static func accessibilityLabel(
        activeCount: Int
    ) -> String {
        visualLabel(activeCount: activeCount)
    }

    static func accessibilityValue(
        unreadCount: Int
    ) -> String {
        "\(max(0, unreadCount)) unread"
    }

    static let openActionLabel = "Open Alt Monitor"

    /// Unread drives the highlighted container/border.
    static func hasUnread(unreadCount: Int) -> Bool {
        unreadCount > 0
    }

    /// Cap message formatted from the cap itself, with
    /// Android's singular/plural English forms.
    static func limitMessage(
        limit: Int = maxCompanionSessions
    ) -> String {
        let cap = max(0, limit)
        if cap == 1 {
            return "Up to 1 companion alt can be "
                + "monitored at once."
        }
        return "Up to \(cap) companion alts can be "
            + "monitored at once."
    }
}

// MARK: - Companion Start Gate (mirror cycle 1024)

// Android CompanionSessionManager.startCompanion guard
// order, as the policy seam for the owed iOS companion
// host: primary-account match (case-insensitive scope)
// first, then terms acceptance and saved-password
// presence for non-local grids only, then already-
// monitored, then the session cap over every tracked
// companion (connected or not). The host passes only
// whether a non-blank saved password exists in the
// Keychain - the secret itself never enters policy or
// companion state, matching Android's ephemeral pass.
// Local grids skip terms/password, as on Android.
// Background-execution limits for headless companions
// stay with the host wiring. UNVERIFIED-ON-APPLE.
enum CompanionStartGatePolicy {
    enum Decision: Equatable {
        case started(accountScope: String)
        case alreadyActive(accountScope: String)
        case matchesPrimaryAccount
        case limitReached
        case missingSavedPassword
        case termsNotAccepted
    }

    static func evaluate(
        accountScope: String,
        primaryAccountScope: String,
        isLocalGrid: Bool,
        termsAccepted: Bool,
        hasSavedPassword: Bool,
        isAlreadyMonitored: Bool,
        monitoredCount: Int,
        limit: Int = CompanionAltMonitorBadgePolicy
            .maxCompanionSessions
    ) -> Decision {
        if accountScope.caseInsensitiveCompare(
            primaryAccountScope) == .orderedSame {
            return .matchesPrimaryAccount
        }
        if !isLocalGrid && !termsAccepted {
            return .termsNotAccepted
        }
        if !isLocalGrid && !hasSavedPassword {
            return .missingSavedPassword
        }
        if isAlreadyMonitored {
            return .alreadyActive(
                accountScope: accountScope)
        }
        if max(0, monitoredCount) >= max(0, limit) {
            return .limitReached
        }
        return .started(accountScope: accountScope)
    }
}

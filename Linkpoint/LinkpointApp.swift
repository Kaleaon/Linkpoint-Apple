// Linkpoint for iOS — app entry point.
//
// iOS parameters honoured here (see docs/LOGIN-IOS.md for the full list):
// - Single-window: one WindowGroup only. iOS is a single-window,
//   phone/tablet form factor; there is no multi-window scene support
//   in this shell (contrast macOS, which gets its own multi-window
//   shell in Kaleaon/linkpoint-mac — never copied here).
// - Lifecycle: scenePhase is observed and handed to the session
//   bridge. When connected and keepConnection is on, backgrounding
//   requests finite system grace time via beginBackgroundTask (no
//   fake UIBackgroundModes) and posts local alerts for incoming
//   messages while alive; after suspension, returning to .active
//   runs BackgroundSessionPolicy's deferred auto-relogin at "last"
//   and shows ReconnectingView until connected, MFA, or cancelled.
// - Safe areas: the root view lets the login screen lay out inside
//   the safe area (notch / Dynamic Island / Home indicator); only the
//   background colour extends under it.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import SwiftUI
#if os(visionOS) && canImport(RealityKit)
    import CoreGraphics
    import RealityKit
    import simd
#endif
#if canImport(UIKit)
    import UIKit
#endif

/// Shared identifiers for visionOS spatial scenes.
enum LinkpointXrSpace {
    static let immersiveSpaceId = "LinkpointImmersiveWorld"
}

/// Bridges Apple system visual accessibility environment settings
/// (`colorSchemeContrast`, `accessibilityDifferentiateWithoutColor`,
/// `accessibilityReduceTransparency`) with per-account
/// `RenderingSettingsStore.accessibilitySettings`, keeping
/// `appearanceTheme` synchronized and publishing `linkpointHighContrast`,
/// `linkpointColourblindPreset`, `linkpointDifferentiateWithoutColor`,
/// and `linkpointReduceTransparency`.
private struct LinkpointAccessibilityEnvironmentBridge<Content: View>: View {
    let renderingSettingsStore: RenderingSettingsStore
    @ViewBuilder let content: () -> Content

    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var systemDifferentiateWithoutColor
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    private var systemIncreasedContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var effectiveHighContrast: Bool {
        AccessibilitySettingsValue.effectiveHighContrast(
            inApp: renderingSettingsStore.accessibilitySettings.highContrast,
            systemIncreasedContrast: systemIncreasedContrast
        )
    }

    private var colourblindPreset: AccessibilityColourblindPreset {
        renderingSettingsStore.accessibilitySettings.colourblind
    }

    private var differentiateWithoutColor: Bool {
        systemDifferentiateWithoutColor || colourblindPreset != .off
    }

    var body: some View {
        content()
            .environment(\.linkpointTheme, renderingSettingsStore.appearanceTheme)
            .environment(\.linkpointHighContrast, effectiveHighContrast)
            .environment(\.linkpointColourblindPreset, colourblindPreset)
            .environment(\.linkpointDifferentiateWithoutColor, differentiateWithoutColor)
            .environment(\.linkpointReduceTransparency, systemReduceTransparency)
            .onAppear {
                renderingSettingsStore.setSystemHighContrast(systemIncreasedContrast)
                renderingSettingsStore.setSystemReduceTransparency(systemReduceTransparency)
            }
            .onChange(of: colorSchemeContrast) { _, newContrast in
                renderingSettingsStore.setSystemHighContrast(newContrast == .increased)
            }
            .onChange(of: systemReduceTransparency) { _, newReduceTransparency in
                renderingSettingsStore.setSystemReduceTransparency(newReduceTransparency)
            }
    }
}

/// Session 1785: live screen-capture feed for Privacy
/// Shield auto-activation (Android screenRecordingActive;
/// iOS UIScreen.isCaptured + capturedDidChangeNotification,
/// the same source SpokenReadoutCoordinator reads).
/// Capture state is never persisted. Non-iOS shells in
/// this repo report no capture -- disclosed.
private struct PrivacyShieldScreenCaptureObserver: ViewModifier {
    @Binding var isScreenCaptured: Bool
    /// Session 1787: screenshot-detected feed (Android
    /// ScreenCaptureCallback; iOS
    /// userDidTakeScreenshotNotification, after the fact
    /// and never blocking -- disclosed).
    var onScreenshot: () -> Void = {}

    func body(content: Content) -> some View {
        #if os(iOS) && canImport(UIKit)
            content
                .onAppear { refresh() }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: UIScreen
                            .capturedDidChangeNotification
                    )
                ) { _ in refresh() }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: UIApplication
                            .userDidTakeScreenshotNotification
                    )
                ) { _ in onScreenshot() }
        #else
            content
        #endif
    }

    #if os(iOS) && canImport(UIKit)
        private func refresh() {
            isScreenCaptured = UIScreen.main.isCaptured
        }
    #endif
}

@main
struct LinkpointApp: App {
    @State private var bridge = SessionBridge()
    @State private var xrSessionController = XrSessionController(probe: XrRuntimeProbeFactory.makeDefault())
    @State private var navigationCoordinator = NavigationCoordinator()
    @State private var shellCommandRouter = ShellCommandRouter()
    @State private var viewerUriRouter = ViewerUriRouter()
    /// D261 client-side AO (mirror cycle 339, fork (b)): the
    /// per-account profile store + the live session adapter.
    /// App-level so the sheet, the world view, and the login
    /// follow all share one instance.
    @State private var clientAoStore = ClientAoStore()
    @State private var clientAoAdapter = ClientAoSessionAdapter()
    @State private var contactSetsStore = ContactSetsStore()
    @State private var automationCoordinator = AutomationCoordinator()
    @State private var sharedMediaStore = SharedMediaStore()
    @State private var chatAutoReplaceStore = ChatAutoReplaceStore.shared
    private var crtEffects = CrtEffectsPreference.shared
    @Environment(\.scenePhase) private var scenePhase
    /// Privacy Shield manual toggle (Android Prefs
    /// privacy_shield_manual_enabled, default false;
    /// toggle surface is QuickPrefs, session 1786).
    @AppStorage(PrivacyShieldState.manualDefaultsKey)
    private var privacyShieldManualEnabled = false
    @State private var isScreenCaptured = false
    /// Transient screenshot notice + recording-locked
    /// notice (session 1787; never persisted).
    @State private var screenshotNoticeVisible = false
    @State private var recordingLockedNoticeVisible =
        false

    init() {
        SettingsBackupStore.v2CodecBridge = LinkpointBaseSettingsBackupCodecBridge()
    }

    private var privacyShieldState: PrivacyShieldState {
        PrivacyShieldState(
            manualEnabled: privacyShieldManualEnabled,
            screenRecordingActive: isScreenCaptured,
            screenshotNoticeVisible: screenshotNoticeVisible
        )
    }

    static func loginHeaderAccessibilityIdentifier(forPack pack: String) -> String? {
        LayeredTestStartupPolicy.loginHeaderIdentifier(pack: pack)
    }

    static func shouldPromptNotificationAuthorization(
        _ status: LayeredTestStartupPolicy.NotificationAuthorization
    ) -> Bool {
        LayeredTestStartupPolicy.shouldPromptForNotifications(status)
    }

    @ViewBuilder
    private func sharedSceneContent<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        LinkpointAccessibilityEnvironmentBridge(
            renderingSettingsStore: bridge.renderingSettingsStore
        ) {
            content()
                .environment(bridge.lifecycleStore)
                .environment(bridge.teleportStore)
                .environment(bridge.voiceStore)
                .environment(bridge.socialChatStore)
                .environment(bridge.cameraDirectorStore)
                .environment(bridge.commerceInventoryStore)
                .environment(bridge.renderingSettingsStore)
                .environment(bridge.experienceStore)
                .environment(bridge.eventReminderStore)
                .environment(bridge.scriptDebugStore)
                .environment(bridge.eventReminderNotificationCoordinator)
                .environment(bridge.mcpBridgeCoordinator)
                .environment(bridge.chatIntelligenceController)
                .environment(navigationCoordinator)
                .environment(shellCommandRouter)
                .environment(viewerUriRouter)
                .environment(bridge.parcelAudioPlayer)
                .environment(bridge.parcelMediaFilterStore)
                .environment(bridge.networkDataSaverMonitor)
                .environment(bridge.localRegionRuntime)
                .environment(bridge.launchModals)
                .environment(clientAoStore)
                .environment(clientAoAdapter)
                .environment(contactSetsStore)
                .environment(automationCoordinator)
                .environment(sharedMediaStore)
                .environment(chatAutoReplaceStore)
                // U-63 live switch (D-LANG-4): the root injects
                // `.environment(\.locale, bridge.renderingSettingsStore.appLocale)`
                // and `.environment(\.layoutDirection, bridge.renderingSettingsStore.appLayoutDirection)`
                // so SwiftUI controls using `LocalizedStringKey`
                // (`L10n.*.key`), computed strings using
                // `LocalizedStrings.resolve(_:locale:)`, and RTL
                // locales (Arabic) re-render live with no app restart.
                // Bare `String(localized:)` does NOT follow
                // `.environment(\.locale)`.
                .environment(\.locale, bridge.renderingSettingsStore.appLocale)
                .environment(\.layoutDirection, bridge.renderingSettingsStore.appLayoutDirection)
                .onChange(of: bridge.renderingSettingsStore.appSpeechLanguageTag) { _, newTag in
                    LinkpointAccessibilityAnnouncer.activeSpeechLanguageTag = newTag
                }
                // s1707 (Android 5f1807bd): persisted offer
                // notification text follows the in-app locale.
                .onChange(
                    of: bridge.renderingSettingsStore.appLocale,
                    initial: true
                ) { _, newLocale in
                    bridge.socialChatStore.notificationLocale =
                        newLocale
                }
                // CRT host pref (mirror cycle 353, Root.kt:76,81):
                // the shared pref feeds the environment value.
                .environment(\.crtEffectsEnabled, crtEffects.isEnabled)
                // Session 1788: effective Privacy Shield
                // state for world consumers (billboard
                // hover/nameplate gating in the host).
                .environment(
                    \.privacyShieldActive,
                    privacyShieldState.isActive
                )
                // Accessibility text scale (U-74, mirror cycle
                // 43): the saved shell multiplier, published
                // for scaled surfaces to read. System (1.0)
                // leaves Dynamic Type alone; Large / Extra
                // Large scale on top of it. `.linkpointFont(.body)`
                // sits inside the environment provider so it
                // reads the live multiplier and cascades scaled
                // body text to unstyled Text, Toggle, Picker,
                // Button, and LabeledContent controls.
                .linkpointFont(.body)
                .environment(\.linkpointTextScale, bridge.renderingSettingsStore.accessibilitySettings.textScale.multiplier)
                .tint(bridge.renderingSettingsStore.appearanceTheme.scheme.primary.color)
                // System chrome polarity (status bar, sheets, alerts,
                // navigation toolbars): follows resolved `effectiveLight`
                // so void-background layout packs override light palettes
                // to dark chrome.
                .preferredColorScheme(bridge.renderingSettingsStore.appearanceTheme.extra.isLight ? .light : .dark)
                // Accessibility reduce motion (U-74): the saved
                // in-app reduce-motion toggle, published for UI
                // transition gates to combine with the iOS
                // system setting.
                .environment(\.linkpointReduceMotion, bridge.renderingSettingsStore.accessibilitySettings.reduceMotion)
                // Preference-gated haptics: flows the persisted
                // Graphics & Quality haptic toggle to all SwiftUI
                // controls and presented sheets.
                .environment(\.hapticsEnabled, bridge.renderingSettingsStore.graphicsRenderPreferences.hapticFeedbackEnabled)
        }
    }

    var body: some Scene {
        WindowGroup {
            sharedSceneContent {
                DesktopChromeRootView(
                    isConnected: {
                        if case .connected =
                            bridge.lifecycleStore.state {
                            return true
                        }
                        return false
                    }(),
                    regionName: bridge.teleportStore
                        .minimapSnapshot?.regionName,
                    currentParcel: bridge.teleportStore
                        .currentParcel,
                    selfPosition: bridge.teleportStore
                        .minimapSnapshot?.selfPosition,
                    balanceLinden: bridge
                        .commerceInventoryStore
                        .lindenBalance,
                    fps: bridge.sceneDiagnostics?.fps,
                    isPrivacyShieldActive: privacyShieldState.isActive,
                    hideLocation: RlvaUiGateDecision
                        .decide(
                            store: bridge
                                .commerceInventoryStore
                                .rlvaRestrictions
                        )
                        .applyingPrivacyShield(
                            active: privacyShieldState
                                .isActive
                        )
                        .hideLocation,
                    onSendNearbyChat: { line in
                        bridge.socialChatStore
                            .sendChatLine(line) { _ in }
                    }
                ) {
                    ContentView()
                }
                .modifier(
                    PrivacyShieldScreenCaptureObserver(
                        isScreenCaptured: $isScreenCaptured,
                        onScreenshot: {
                            screenshotNoticeVisible =
                                PrivacyShieldNoticePolicy
                                    .afterScreenshot(
                                        privacyShieldState
                                    )
                                    .screenshotNoticeVisible
                        }
                    )
                )
                .onChange(
                    of: privacyShieldManualEnabled
                ) { _, enabled in
                    if enabled {
                        screenshotNoticeVisible = false
                    }
                }
                .onChange(of: isScreenCaptured) {
                    _, captured in
                    if captured {
                        screenshotNoticeVisible = false
                    }
                }
                .overlay(alignment: .top) {
                    VStack(spacing: 8) {
                        PrivacyShieldHeaderPillView(
                            state: privacyShieldState
                        ) {
                            switch PrivacyShieldNoticePolicy
                                .headerTapOutcome(
                                    privacyShieldState
                                ) {
                            case .noOp:
                                break
                            case .disabledManual:
                                privacyShieldManualEnabled =
                                    false
                            case .showRecordingLockedNotice:
                                recordingLockedNoticeVisible =
                                    true
                            }
                        }
                        if PrivacyShieldNoticePolicy
                            .shouldShowScreenshotBanner(
                                privacyShieldState
                            ) {
                            PrivacyShieldScreenshotBannerView(
                                onEnable: {
                                    privacyShieldManualEnabled =
                                        true
                                    screenshotNoticeVisible =
                                        false
                                },
                                onDismiss: {
                                    screenshotNoticeVisible =
                                        false
                                }
                            )
                        }
                        if recordingLockedNoticeVisible {
                            PrivacyShieldRecordingLockedView(
                                onDismiss: {
                                    recordingLockedNoticeVisible =
                                        false
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
                .overlay(alignment: .bottom) {
                    VStack(spacing: 8) {
                        VoiceLiveCaptionOverlayView()
                            .padding(.horizontal, 16)
                        if let banner = automationCoordinator.bannerState {
                            AutomationStatusBannerView(
                                banner: banner,
                                onStop: { automationCoordinator.stopActiveRoutine() },
                                onUndo: { _ = automationCoordinator.undoLastAutomationExecution() },
                                onDismiss: { automationCoordinator.dismissBanner() }
                            )
                            .padding(.horizontal, 16)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .padding(.bottom, 16)
                }
                #if os(macOS)
                .modifier(DesktopOpenWindowRouterModifier(shellCommandRouter: shellCommandRouter))
                #endif
                .onAppear {
                    // Session 1494 host launch call-site
                    // (bounded-stores remainder, Android
                    // 5726655a): classify this device and
                    // propagate its store caps through the
                    // owners before any session work can
                    // grow the stores past a constrained
                    // ceiling. Idempotent if onAppear
                    // fires again for a new scene.
                    DeviceTierPolicy.applyCurrentDeviceTier(
                        socialChatStore: bridge.socialChatStore,
                        commerceInventoryStore: bridge.commerceInventoryStore,
                        bugReporter: AutoBugReporter.shared,
                        filamatCacheStore: FilamatCacheStore.shared
                    )
                    // Session 1495: register the bounded
                    // stores as AssetCacheManager
                    // external contributors (Android
                    // ViewerHost list). Held by the
                    // rendering store across per-account
                    // manager rebuilds; replace-by-id
                    // makes a repeated onAppear harmless.
                    // Session 1496 adds the filamat
                    // cache (priority 2): no iOS
                    // material compiler writes there
                    // yet, so it reports zero bytes
                    // until one lands.
                    bridge.renderingSettingsStore
                        .registerExternalStorageContributors([
                            FilamatCacheStore.shared
                                .externalStorageContributor(),
                            bridge.commerceInventoryStore
                                .outfitLookbookExternalStorageContributor(),
                            AutoBugReporter.shared
                                .bugReportsExternalStorageContributor(),
                            bridge.socialChatStore
                                .chatLogExternalStorageContributor(),
                        ])
                    // Mirror cycle 739 (s1498 host-wiring
                    // catch-up): attach the live session
                    // context provider once, so persisted
                    // breadcrumbs carry real grid/avatar/
                    // region/layout values instead of the
                    // "—" defaults. Weak store captures:
                    // the reporter is a singleton and must
                    // not retain a scene's stores. Screen
                    // noting lives in ContentView /
                    // SessionShellHost (touch tab shell).
                    AutoBugReporter.shared
                        .attachContextProviderIfNeeded { [weak lifecycle = bridge.lifecycleStore, weak teleport = bridge.teleportStore, weak rendering = bridge.renderingSettingsStore] in
                            let connected: Bool = {
                                guard let lifecycle else { return false }
                                if case .connected = lifecycle.state {
                                    return true
                                }
                                return false
                            }()
                            return AutoBugReporter.hostSnapshot(
                                gridName: lifecycle?.lastGridKey,
                                avatarName: lifecycle?.signedInDisplayName,
                                regionName: teleport?.minimapSnapshot?.regionName,
                                connectionState: connected
                                    ? "connected" : "not-connected",
                                layoutPack: rendering?.appearanceLayoutKey
                            )
                        }
                    navigationCoordinator.attach(driver: SessionBridgeNavigationDriver(bridge: bridge, coordinator: navigationCoordinator))
                    bridge.renderingSettingsStore.autoPilotStateProvider = { [weak navigationCoordinator] in
                        navigationCoordinator?.autoPilotState ?? .idle
                    }
                    bridge.renderingSettingsStore.onManualMovement = { [weak navigationCoordinator] forward, strafe, up, turn in
                        navigationCoordinator?.noteManualMovement(forward: forward, strafe: strafe, up: up, turn: turn)
                    }
                    bridge.commerceInventoryStore.onTeleportToLandmark = { [weak navigationCoordinator] id, name in
                        guard let navigationCoordinator else { return false }
                        navigationCoordinator.teleportToLandmark(id: id, name: name)
                        return true
                    }
                    bridge.commerceInventoryStore.onTeleportHome = { [weak navigationCoordinator] in
                        guard let navigationCoordinator else { return false }
                        navigationCoordinator.teleportHome()
                        return true
                    }
                    bridge.socialChatStore.onHandleNavigationChatLine = { [weak navigationCoordinator, weak rendering = bridge.renderingSettingsStore] line, range in
                        guard let navigationCoordinator else { return nil }
                        if let rendering {
                            navigationCoordinator.noticeLocale = rendering.appLocale
                        }
                        return navigationCoordinator.handleChatLine(line, range: range)
                    }
                    configureAutomationWiring()
                    automationCoordinator.updateAppForeground(scenePhase != .background)
                    navigationCoordinator.setForegroundActive(scenePhase == .active)
                    _ = bridge.eventReminderStore.pruneExpired()
                    Task { @MainActor in
                        _ = await bridge.eventReminderNotificationCoordinator.refreshAuthorizationStatus()
                    }
                    if xrSessionController.state == .idle {
                        xrSessionController.probeRuntime()
                    }
                    if LayeredTestStartupPolicy.seamIsValid(LayeredTestStartupPolicy.hostTestSeam) {
                        _ = LayeredTestStartupPolicy.failureMode(for: .hostConstruction)
                    }
                }
                // SLurl deep links (mirror cycle 74): the app
                // opens secondlife://, sl:// and hop:// URLs
                // (CFBundleURLTypes in Info.plist). A non-SLurl
                // returns false from the store and is ignored.
                .onOpenURL { url in
                    let raw = url.absoluteString
                    if !bridge.lifecycleStore.handleExternalSlurl(raw) {
                        if let viewerUri = SlurlParser.parseViewerUri(raw) {
                            _ = viewerUriRouter.open(
                                viewerUri,
                                rawUrl: raw,
                                socialChatStore: bridge.socialChatStore,
                                teleportStore: bridge.teleportStore,
                                lifecycleStore: bridge.lifecycleStore
                            )
                        } else {
                            switch LayeredTestStartupPolicy.route(urlString: raw) {
                            case .pendingLoginStartLocation(let startLocation):
                                _ = bridge.lifecycleStore.handleExternalSlurl(startLocation)
                            case .peopleFriends, .world, .ignored:
                                break
                            }
                        }
                    }
                }
                // D261 login follow: point the AO store at the
                // signed-in account and attach the adapter on
                // connect; detach + clear back to viewer
                // defaults on logout. The store never leaks one
                // account's profile into another's sheet.
                .onChange(of: bridge.lifecycleStore.state) { _, state in
                    if case .connected = state {
                        clientAoStore.setAccount(bridge.lifecycleStore.signedInDisplayName)
                        clientAoAdapter.attach(store: bridge.commerceInventoryStore)
                        automationCoordinator.setAccount(
                            gridKey: bridge.lifecycleStore.lastGridKey,
                            accountName: bridge.lifecycleStore.signedInDisplayName
                        )
                        contactSetsStore.setAccount(
                            gridKey: bridge.lifecycleStore.lastGridKey,
                            accountName: bridge.lifecycleStore.signedInDisplayName
                        )
                        let notifAgent = bridge.lifecycleStore.selfId?.uuidString
                            ?? bridge.lifecycleStore.signedInDisplayName
                            ?? "default"
                        bridge.socialChatStore.restoreNotificationsForAccount(agentKey: notifAgent)
                        navigationCoordinator.bindTeleportHistoryAccount(
                            gridKey: bridge.lifecycleStore.lastGridKey,
                            accountName: bridge.lifecycleStore.signedInDisplayName
                        )
                        navigationCoordinator.attach(driver: SessionBridgeNavigationDriver(bridge: bridge, coordinator: navigationCoordinator))
                        navigationCoordinator.syncFromDriver()
                    } else {
                        clientAoAdapter.detach()
                        clientAoStore.setAccount(nil)
                        contactSetsStore.setAccount(gridKey: nil, accountName: nil)
                        automationCoordinator.setAccount(gridKey: nil, accountName: nil)
                        automationCoordinator.updateLocation(
                            regionName: nil,
                            regionHandle: nil,
                            parcelLocalId: nil,
                            parcelName: nil
                        )
                        shellCommandRouter.selectBuildStudioTarget(nil)
                        navigationCoordinator.resetForDisconnect()
                        viewerUriRouter.reset()
                        #if os(iOS)
                            // Mirror cycle 742: session cues
                            // must not sound over login.
                            if UiSoundLifecyclePolicy
                                .shouldStopEffectsOnDisconnect() {
                                UiInteractionCuePlayer.shared
                                    .stopEffects()
                            }
                        #endif
                    }
                }
                .onChange(of: bridge.lifecycleStore.lastGridKey) { _, nextGridKey in
                    let key = nextGridKey ?? GridWebDataStorePolicy.defaultKey
                    let actions = sharedMediaStore.gridSwitched(to: key)
                    GridWebStoreWebKitExecutor.execute(actions)
                }
                #if canImport(UIKit)
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: UIApplication.didReceiveMemoryWarningNotification
                    )
                ) { _ in
                    let actions = sharedMediaStore.handleMemoryWarning()
                    GridWebStoreWebKitExecutor.execute(actions)
                }
                #endif
                .onChange(of: bridge.teleportStore.minimapSnapshot?.regionHandle) { _, _ in
                    syncAutomationLocation()
                }
                .onChange(of: bridge.teleportStore.minimapSnapshot?.regionName) { _, _ in
                    syncAutomationLocation()
                }
                .onChange(of: bridge.teleportStore.currentParcel?.localId) { _, _ in
                    syncAutomationLocation()
                }
                .onChange(of: bridge.teleportStore.currentParcel?.name) { _, _ in
                    syncAutomationLocation()
                }
            }
        }
        #if os(macOS)
        .defaultSize(width: 1280, height: 800)
        .commands {
            LinkpointDesktopCommands(
                hasSession: bridge.lifecycleStore.activeShellSession != nil,
                shellCommandRouter: shellCommandRouter,
                voiceStore: bridge.voiceStore,
                teleportStore: bridge.teleportStore
            )
        }
        #endif
        .onChange(of: scenePhase) { _, phase in
            bridge.lifecycleStore.scenePhaseChanged(phase)
            navigationCoordinator.setForegroundActive(phase == .active)
            #if os(iOS)
                // Mirror cycle 742: pooled UI-sound effects
                // fall silent on backgrounding (iOS suspends
                // the single-window app shortly after), never
                // on transient inactive. Desktop shells keep
                // their own parameters — no stop here.
                let soundPhase: UiSoundScenePhase
                switch phase {
                case .background:
                    soundPhase = .background
                case .inactive:
                    soundPhase = .inactive
                default:
                    soundPhase = .active
                }
                if UiSoundLifecyclePolicy.shouldStopEffects(
                    on: soundPhase
                ) {
                    UiInteractionCuePlayer.shared.stopEffects()
                }
            #endif
            if phase == .background {
                automationCoordinator.updateAppForeground(false)
                let webActions = sharedMediaStore.handleSceneDidEnterBackground()
                GridWebStoreWebKitExecutor.execute(webActions)
            } else if phase == .active {
                automationCoordinator.updateAppForeground(true)
                _ = bridge.eventReminderStore.pruneExpired()
                Task {
                    await bridge.eventReminderNotificationCoordinator.refreshAuthorizationStatus()
                }
            }
        }
        .onChange(of: bridge.voiceStore.soundAudioSettings) { _, next in
            #if os(iOS)
                // Mirror cycle 1086: disabling UI sounds
                // or dropping UI volume to inaudible
                // stops cues already sounding (Android
                // 5e3ef552 settings-apply host; this one
                // onChange covers every VoiceStore setter
                // and any wholesale restore). Desktop
                // shells keep their own parameters.
                UiInteractionCuePlayer.shared
                    .onSettingsChanged(settings: next)
            #endif
        }

        #if os(macOS)
            Settings {
                sharedSceneContent {
                    DesktopSettingsSceneView()
                }
            }

            Window("Local Chat", id: LinkpointDesktopWindow.localChat.id) {
                sharedSceneContent {
                    DesktopSessionWindowGate(
                        title: "Local Chat",
                        systemImage: "bubble.left.and.bubble.right.fill"
                    ) { _ in
                        ChatScreenView()
                            .linkpointScreenSurface()
                    }
                }
            }
            .defaultSize(width: 520, height: 640)

            WindowGroup("Inventory", id: LinkpointDesktopWindow.inventory.id, for: UUID.self) { $paneId in
                sharedSceneContent {
                    DesktopSessionWindowGate(
                        title: "Inventory",
                        systemImage: "shippingbox.fill"
                    ) { _ in
                        InventoryView(paneId: paneId ?? UUID())
                            .linkpointScreenSurface()
                    }
                }
            } defaultValue: {
                UUID()
            }
            .defaultSize(width: 680, height: 700)

            Window("World Map", id: LinkpointDesktopWindow.worldMap.id) {
                sharedSceneContent {
                    DesktopSessionWindowGate(
                        title: "World Map",
                        systemImage: "map.fill"
                    ) { _ in
                        MapTabView()
                            .linkpointScreenSurface()
                    }
                }
            }
            .defaultSize(width: 820, height: 640)

            Window("Build Studio", id: LinkpointDesktopWindow.buildStudio.id) {
                sharedSceneContent {
                    DesktopSessionWindowGate(
                        title: "Build Studio",
                        systemImage: "hammer.fill"
                    ) { _ in
                        DesktopBuildStudioWindowView()
                            .linkpointScreenSurface()
                    }
                }
            }
            .defaultSize(width: 560, height: 700)
        #endif

        #if os(visionOS)
            ImmersiveSpace(id: LinkpointXrSpace.immersiveSpaceId) {
                VisionOsImmersiveWorldView(xrController: xrSessionController)
                    .environment(\.locale, bridge.renderingSettingsStore.appLocale)
                    .environment(\.layoutDirection, bridge.renderingSettingsStore.appLayoutDirection)
                    .environment(bridge.lifecycleStore)
                    .environment(bridge.cameraDirectorStore)
                    .environment(bridge.commerceInventoryStore)
                    .environment(bridge.renderingSettingsStore)
                    .environment(bridge.teleportStore)
                    .environment(bridge.scriptDebugStore)
                    .environment(bridge.mcpBridgeCoordinator)
                    .environment(bridge.localRegionRuntime)
            }
        #endif
    }

    @MainActor
    private func syncAutomationLocation() {
        let minimap = bridge.teleportStore.minimapSnapshot
        let parcel = bridge.teleportStore.currentParcel
        automationCoordinator.updateLocation(
            regionName: minimap?.regionName,
            regionHandle: minimap?.regionHandle,
            parcelLocalId: parcel?.localId,
            parcelName: parcel?.name
        )
    }

    @MainActor
    private func configureAutomationWiring() {
        let rendering = bridge.renderingSettingsStore
        let social = bridge.socialChatStore
        let lifecycle = bridge.lifecycleStore
        let aoStore = clientAoStore
        let aoAdapter = clientAoAdapter
        // s1760: bind the client-AO TYPING override owed
        // since s1750 (Android 546aec92 ViewerHost).
        // Re-read per composer typing edge; nil keeps
        // the built-in ANIM_AGENT_TYPE animation.
        social.typingAnimationIdProvider = {
            aoAdapter.typingAnimationId(
                profile: aoStore.profile
            )
        }
        // c915: Pose Stand offline preview feeds the
        // local-only renderer preview surface; initial
        // sync covers a preview set before wiring.
        aoAdapter.onPoseStandPreviewChanged = {
            [weak rendering] previewId in
            rendering?.syncPoseStandPreviewAnimation(
                previewId
            )
        }
        rendering.syncPoseStandPreviewAnimation(
            aoAdapter.poseStandRendererPreviewId
        )

        automationCoordinator.captureUndoSnapshot = {
            AutomationUndoSnapshot(
                drawDistance: rendering.drawDistance,
                glowOn: rendering.glowOn,
                batterySaverEnabled: rendering.graphicsRenderPreferences.batterySaverEnabled,
                maxAvatarComplexity: rendering.quickPrefsMaxAvatarComplexity,
                cameraPresetRaw: rendering.quickPrefsCameraPreset.rawValue,
                skyPresetRaw: rendering.quickPrefsSkyPreset.rawValue,
                presenceStatusRaw: social.presenceConfig.status.rawValue,
                aoEnabled: aoStore.profile.enabled,
                aoActiveSetId: aoStore.profile.activeSetId,
                capturedAtMs: Int64(Date().timeIntervalSince1970 * 1_000)
            )
        }

        automationCoordinator.restoreUndoSnapshot = { snapshot in
            rendering.setDrawDistance(snapshot.drawDistance)
            rendering.setGlowOn(snapshot.glowOn)
            rendering.setQuickPrefsBatterySaver(snapshot.batterySaverEnabled)
            rendering.setQuickPrefsMaxAvatarComplexity(snapshot.maxAvatarComplexity)
            if let cam = QuickCameraPreset(rawValue: snapshot.cameraPresetRaw) {
                _ = rendering.applyQuickCameraPreset(cam)
                rendering.quickPrefsCameraPreset = cam
            }
            if let sky = QuickSkyPreset(rawValue: snapshot.skyPresetRaw) {
                rendering.applyQuickSkyPreset(sky)
            }
            if let presence = PresenceStatus(rawValue: snapshot.presenceStatusRaw) {
                social.setPresenceStatus(presence)
            }
            if !snapshot.aoActiveSetId.isEmpty {
                aoStore.selectSet(id: snapshot.aoActiveSetId)
            }
            aoStore.setEnabled(snapshot.aoEnabled)
        }

        automationCoordinator.stepExecutor = { step in
            switch step.toolName {
            case AutomationStepKind.aoSet.toolName:
                let setId = step.stringArg("setId")
                let setName = step.stringArg("setName")
                if !setId.isEmpty {
                    aoStore.selectSet(id: setId)
                } else if !setName.isEmpty,
                          let matched = aoStore.profile.sets.first(where: {
                              $0.name.caseInsensitiveCompare(setName) == .orderedSame
                          }) ?? aoStore.profile.sets.first(where: {
                              $0.name.localizedCaseInsensitiveContains(setName)
                          }) {
                    aoStore.selectSet(id: matched.id)
                }
                if let enabled = step.arguments["enabled"]?.boolValue {
                    aoStore.setEnabled(enabled)
                }
                return AutomationStepExecutionResult(isError: false, message: "Updated AO set")

            case AutomationStepKind.eepEnvironment.toolName:
                let mode = step.stringArg("mode").lowercased()
                let preset = step.stringArg("preset").lowercased()
                if mode == "shared" || mode == "region" || preset == "region" {
                    rendering.applyQuickSkyPreset(.region)
                } else if let matched = QuickSkyPreset(rawValue: preset) {
                    rendering.applyQuickSkyPreset(matched)
                } else {
                    rendering.applyQuickSkyPreset(.midday)
                }
                return AutomationStepExecutionResult(isError: false, message: "Applied sky environment")

            case AutomationStepKind.camera.toolName:
                let raw = step.stringArg("preset").lowercased()
                let mapped: QuickCameraPreset = QuickCameraPreset(rawValue: raw) ?? .rear
                _ = rendering.applyQuickCameraPreset(mapped)
                rendering.quickPrefsCameraPreset = mapped
                return AutomationStepExecutionResult(isError: false, message: "Applied camera preset \(mapped.label)")

            case AutomationStepKind.presence.toolName:
                let raw = step.stringArg("presence").uppercased()
                let status = PresenceStatus(rawValue: raw) ?? .online
                social.setPresenceStatus(status)
                return AutomationStepExecutionResult(isError: false, message: "Presence set to \(status.shortLabel)")

            case AutomationStepKind.graphics.toolName:
                let presetRaw = step.stringArg("graphicsPreset").lowercased()
                if !presetRaw.isEmpty {
                    let targetPreset: GraphicsPreset?
                    switch presetRaw {
                    case "low":
                        targetPreset = .low
                    case "medium", "mid":
                        targetPreset = .mid
                    case "high":
                        targetPreset = .high
                    case "ultra":
                        targetPreset = .ultra
                    default:
                        targetPreset = nil
                    }
                    if let targetPreset {
                        let updated = rendering.graphicsRenderPreferences.applyingPreset(targetPreset)
                        rendering.updateGraphicsRenderPreferences(updated)
                    }
                }
                if let draw = step.intArg("drawDistanceMeters") {
                    rendering.setDrawDistance(draw)
                }
                if let batterySaver = step.arguments["batterySaverEnabled"]?.boolValue {
                    rendering.setQuickPrefsBatterySaver(batterySaver)
                }
                if let glow = step.arguments["glowEnabled"]?.boolValue {
                    rendering.setGlowOn(glow)
                }
                return AutomationStepExecutionResult(isError: false, message: "Applied graphics settings")

            case AutomationStepKind.stopMovement.toolName:
                rendering.stopMovementDispatch()
                return AutomationStepExecutionResult(isError: false, message: "Stopped avatar movement")

            case AutomationStepKind.hudTap.toolName:
                #if canImport(AppIntents)
                    _ = TriggerHudMacroIntent.self
                #endif
                let macroId = step.stringArg("macroId")
                let macroLabel = step.stringArg("macroLabel")
                let result = HudTapMacroRuntimeRegistry.shared.trigger(
                    macroId: macroId.isEmpty ? nil : macroId,
                    macroLabel: macroLabel.isEmpty ? nil : macroLabel
                )
                return AutomationStepExecutionResult(
                    isError: !result.succeeded,
                    message: result.message
                )

            case AutomationStepKind.landmark.toolName:
                let destination = step.stringArg("destination")
                if !destination.isEmpty {
                    _ = lifecycle.handleExternalSlurl(destination)
                }
                return AutomationStepExecutionResult(isError: false, message: "Requested teleport")

            default:
                return AutomationStepExecutionResult(isError: false, message: "Executed \(step.label)")
            }
        }
    }
}

#if os(visionOS)
    #if canImport(RealityKit)
        /// Geometry signature used to avoid rebuilding RealityKit `MeshResource`s
        /// when a prim only moved, rotated, or changed color.
        private struct VisionOsPrimGeometryKey: Equatable {
            var isAvatar: Bool
            var isAnimesh: Bool
            var sculptAssetId: UUID?
            var primParams: PrimParams
            var scaleZ: Float

            init(prim: WorldRenderPrim) {
                self.isAvatar = prim.isAvatar
                self.isAnimesh = prim.isAnimesh
                self.sculptAssetId = prim.sculptAssetId
                self.primParams = prim.primParams
                self.scaleZ = prim.isAvatar ? prim.scale.z : 1.0
            }
        }

        private struct VisionOsPreparedMeshPayload: @unchecked Sendable {
            let descriptors: [MeshDescriptor]
            let faceIndices: [Int]
            let collisionBounds: VisionOsCollisionBounds
        }

        /// Off-main-actor RealityKit geometry, collision hull, sky/IBL, and RGBA8 texture builder for visionOS.
        private enum VisionOsPbrAssetBuilder {
            /// Convert Second Life Z-up coordinates into RealityKit Y-up coordinates.
            @inline(__always)
            static func slToRealityKitPosition(_ p: SIMD3<Float>) -> SIMD3<Float> {
                SIMD3<Float>(p.x, p.z, -p.y)
            }

            @inline(__always)
            static func slToRealityKitNormal(_ n: SIMD3<Float>) -> SIMD3<Float> {
                let mapped = SIMD3<Float>(n.x, n.z, -n.y)
                let len = simd_length(mapped)
                return len > 1e-5 ? (mapped / len) : SIMD3<Float>(0, 1, 0)
            }

            static func buildPrimDescriptors(
                prim: WorldRenderPrim,
                meshSupply: WaterPrimMeshSupply?
            ) -> VisionOsPreparedMeshPayload {
                if prim.isAvatar && prim.sculptAssetId == nil {
                    let rig = WorldAvatarRigBuilder.buildArticulatedAvatarRig(
                        heightMeters: max(prim.scale.z, 0.5),
                        isAnimesh: prim.isAnimesh,
                        accentColor: prim.color
                    )
                    if let descriptor = makeDescriptor(
                        name: "avatar_\(prim.localId)",
                        vertices: rig.vertices,
                        indices: rig.indices
                    ) {
                        let positions = rig.vertices.map { slToRealityKitPosition($0.position) }
                        let bounds = VisionOsCollisionBounds.computeLocalBounds(
                            for: prim,
                            realityKitVertexPositions: positions
                        )
                        return VisionOsPreparedMeshPayload(
                            descriptors: [descriptor],
                            faceIndices: [0],
                            collisionBounds: bounds
                        )
                    }
                }

                let submeshes = WorldPrimGeometryBuilder.buildSubmeshes(
                    for: prim,
                    meshSupply: meshSupply
                )
                var descriptors: [MeshDescriptor] = []
                var faceIndices: [Int] = []
                var allPositions: [SIMD3<Float>] = []
                descriptors.reserveCapacity(submeshes.count)
                faceIndices.reserveCapacity(submeshes.count)

                for submesh in submeshes {
                    guard let descriptor = makeDescriptor(
                        name: "prim_\(prim.localId)_face_\(submesh.faceIndex)",
                        vertices: submesh.vertices,
                        indices: submesh.indices
                    ) else {
                        continue
                    }
                    descriptors.append(descriptor)
                    faceIndices.append(submesh.faceIndex)
                    for vertex in submesh.vertices {
                        allPositions.append(slToRealityKitPosition(vertex.position))
                    }
                }
                let bounds = VisionOsCollisionBounds.computeLocalBounds(
                    for: prim,
                    realityKitVertexPositions: allPositions
                )
                return VisionOsPreparedMeshPayload(
                    descriptors: descriptors,
                    faceIndices: faceIndices,
                    collisionBounds: bounds
                )
            }

            static func makeCollisionShape(from bounds: VisionOsCollisionBounds) -> ShapeResource {
                ShapeResource.generateBox(size: bounds.size).offsetBy(translation: bounds.center)
            }

            static func buildTerrainDescriptor(
                heights: [Float],
                waterHeight: Float,
                avatarOrigin: SIMD3<Float>
            ) -> MeshDescriptor? {
                let rawMesh = WorldProceduralGeometry.buildHeightfieldTerrainMesh(
                    heights: heights,
                    waterHeight: waterHeight,
                    maxCellsPerSide: 64
                ) ?? WorldProceduralGeometry.buildTerrainMesh(
                    centerX: avatarOrigin.x,
                    centerY: avatarOrigin.y,
                    extentMeters: 192.0,
                    cellsPerSide: 32
                )
                let shiftedVertices = rawMesh.vertices.map { vertex in
                    WorldLitVertex(
                        position: vertex.position - avatarOrigin,
                        normal: vertex.normal,
                        color: vertex.color,
                        uv: vertex.uv
                    )
                }
                return makeDescriptor(
                    name: "region_terrain",
                    vertices: shiftedVertices,
                    indices: rawMesh.indices
                )
            }

            static func buildWaterPlaneDescriptor(extentMeters: Float = 256.0) -> MeshDescriptor? {
                let half = extentMeters * 0.5
                let positions: [SIMD3<Float>] = [
                    SIMD3<Float>(-half, 0, -half),
                    SIMD3<Float>(half, 0, -half),
                    SIMD3<Float>(half, 0, half),
                    SIMD3<Float>(-half, 0, half),
                ]
                let normals = Array(repeating: SIMD3<Float>(0, 1, 0), count: 4)
                let uvs: [SIMD2<Float>] = [
                    SIMD2<Float>(0, 0),
                    SIMD2<Float>(8, 0),
                    SIMD2<Float>(8, 8),
                    SIMD2<Float>(0, 8),
                ]
                let indices: [UInt32] = [0, 2, 1, 0, 3, 2]
                var descriptor = MeshDescriptor(name: "region_water")
                descriptor.positions = MeshBuffer(positions)
                descriptor.normals = MeshBuffer(normals)
                descriptor.textureCoordinates = MeshBuffer(uvs)
                descriptor.primitives = .triangles(indices)
                return descriptor
            }

            /// Builds an inward-facing equirectangular UV sphere for the EEP sky dome.
            static func buildSkyDomeDescriptor(
                radius: Float = 180.0,
                latitudeSegments: Int = 16,
                longitudeSegments: Int = 24
            ) -> MeshDescriptor {
                var positions: [SIMD3<Float>] = []
                var normals: [SIMD3<Float>] = []
                var uvs: [SIMD2<Float>] = []
                var indices: [UInt32] = []

                let latCount = max(latitudeSegments, 8)
                let lonCount = max(longitudeSegments, 12)
                positions.reserveCapacity((latCount + 1) * (lonCount + 1))
                normals.reserveCapacity((latCount + 1) * (lonCount + 1))
                uvs.reserveCapacity((latCount + 1) * (lonCount + 1))

                for lat in 0 ... latCount {
                    let v = Float(lat) / Float(latCount)
                    let theta = v * Float.pi
                    let sinTheta = sin(theta)
                    let cosTheta = cos(theta)
                    for lon in 0 ... lonCount {
                        let u = Float(lon) / Float(lonCount)
                        let phi = (u * 2.0 - 1.0) * Float.pi
                        let dir = SIMD3<Float>(
                            sinTheta * sin(phi),
                            cosTheta,
                            -sinTheta * cos(phi)
                        )
                        positions.append(dir * radius)
                        normals.append(-dir)
                        uvs.append(SIMD2<Float>(u, 1.0 - v))
                    }
                }

                let stride = lonCount + 1
                for lat in 0 ..< latCount {
                    for lon in 0 ..< lonCount {
                        let i0 = UInt32(lat * stride + lon)
                        let i1 = UInt32(lat * stride + lon + 1)
                        let i2 = UInt32((lat + 1) * stride + lon)
                        let i3 = UInt32((lat + 1) * stride + lon + 1)
                        // Inward-facing winding so the interior of the dome is visible.
                        indices.append(contentsOf: [i0, i1, i2, i1, i3, i2])
                    }
                }

                var descriptor = MeshDescriptor(name: "eep_sky_dome")
                descriptor.positions = MeshBuffer(positions)
                descriptor.normals = MeshBuffer(normals)
                descriptor.textureCoordinates = MeshBuffer(uvs)
                descriptor.primitives = .triangles(indices)
                return descriptor
            }

            static func makeEquirectangularCGImage(
                from envState: VisionOsEepEnvironmentState,
                width: Int = 128,
                height: Int = 64
            ) -> CGImage? {
                let rgba = envState.synthesizeEquirectangularRgba8(width: width, height: height)
                let bytesPerRow = width * 4
                let colorSpace = CGColorSpaceCreateDeviceRGB()
                let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)
                guard let provider = CGDataProvider(data: rgba as CFData) else {
                    return nil
                }
                return CGImage(
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bitsPerPixel: 32,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo,
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: true,
                    intent: .defaultIntent
                )
            }

            static func makeDescriptor(
                name: String,
                vertices: [WorldLitVertex],
                indices: [UInt32]
            ) -> MeshDescriptor? {
                guard !vertices.isEmpty, indices.count >= 3 else { return nil }
                var positions: [SIMD3<Float>] = []
                var normals: [SIMD3<Float>] = []
                var uvs: [SIMD2<Float>] = []
                positions.reserveCapacity(vertices.count)
                normals.reserveCapacity(vertices.count)
                uvs.reserveCapacity(vertices.count)

                for v in vertices {
                    positions.append(slToRealityKitPosition(v.position))
                    normals.append(slToRealityKitNormal(v.normal))
                    uvs.append(v.uv)
                }

                var descriptor = MeshDescriptor(name: name)
                descriptor.positions = MeshBuffer(positions)
                descriptor.normals = MeshBuffer(normals)
                descriptor.textureCoordinates = MeshBuffer(uvs)
                descriptor.primitives = .triangles(indices)
                return descriptor
            }

            static func makeCGImage(from texture: PooledTextureData) -> CGImage? {
                guard texture.width > 0, texture.height > 0,
                      let level0 = texture.levels.first,
                      level0.count >= texture.width * texture.height * 4 else {
                    return nil
                }
                let bytesPerRow = texture.width * 4
                let colorSpace = CGColorSpaceCreateDeviceRGB()
                let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)
                guard let provider = CGDataProvider(data: level0 as CFData) else {
                    return nil
                }
                return CGImage(
                    width: texture.width,
                    height: texture.height,
                    bitsPerComponent: 8,
                    bitsPerPixel: 32,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo,
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: true,
                    intent: .defaultIntent
                )
            }
        }
    #endif

    /// visionOS `ImmersiveSpace` scene host backed by event-driven shared
    /// `WorldLiveSceneSnapshot` state, bounded RealityKit collision & spatial
    /// input gestures, a `RealityView` attachment HUD, EEP sky/directional/IBL
    /// lighting, streamed PBR textures (`PhysicallyBasedMaterial`), and
    /// `XrSessionController` head-pose transforms.
    private struct VisionOsImmersiveWorldView: View {
        let xrController: XrSessionController
        @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
        @Environment(TeleportStore.self) private var teleportStore
        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
        @Environment(\.locale) private var locale

        #if canImport(RealityKit)
            @State private var sceneRootEntity = Entity()
            @State private var hudAnchorEntity = AnchorEntity(.head)
            @State private var sunLightEntity = Entity()
            @State private var iblEntity = Entity()
            @State private var skyDomeEntity: ModelEntity?
            @State private var lastAtmosphereSignature: Int = 0
            @State private var primEntities: [Int64: ModelEntity] = [:]
            @State private var primGeometryKeys: [Int64: VisionOsPrimGeometryKey] = [:]
            @State private var primFaceIndices: [Int64: [Int]] = [:]
            @State private var pendingPrimBuildIds: Set<Int64> = []
            @State private var terrainEntity: ModelEntity?
            @State private var lastTerrainSignature: Int = 0
            @State private var waterEntity: ModelEntity?
            @State private var textureResources: [UUID: TextureResource] = [:]
            @State private var inFlightTextureIds: Set<UUID> = []
            @State private var scenePrims: [WorldRenderPrim] = []
            @State private var avatarOrigin: SIMD3<Float> = SIMD3<Float>(128, 128, 22)
            @State private var latestTerrainHeights: [Float] = []
            @State private var latestWaterState: WorldWaterSurfaceState = .default
            @State private var headPosition: [Double] = [0.0, 0.0, 0.0]
            @State private var headOrientation: [Double] = [0.0, 0.0, 0.0, 1.0]
            @State private var interactionState = VisionOsSpatialInteractionState()
            @State private var assetTasks: [Task<Void, Never>] = []
        #endif

        var body: some View {
            #if canImport(RealityKit)
                RealityView { content, attachments in
                    sceneRootEntity.name = "linkpoint_world_root"
                    sunLightEntity.name = "linkpoint_eep_sun_light"
                    iblEntity.name = "linkpoint_eep_ibl"
                    if sunLightEntity.parent == nil {
                        sceneRootEntity.addChild(sunLightEntity)
                    }
                    if iblEntity.parent == nil {
                        sceneRootEntity.addChild(iblEntity)
                    }
                    content.add(sceneRootEntity)
                    if let hudAttachment = attachments.entity(for: VisionOsSpatialAttachmentId.hud) {
                        hudAttachment.name = "linkpoint_spatial_hud"
                        hudAttachment.position = SIMD3<Float>(0, -0.32, -1.25)
                        hudAnchorEntity.addChild(hudAttachment)
                    }
                    content.add(hudAnchorEntity)
                    reconcileAtmosphereEntities()
                    reconcileSceneEntities(prims: scenePrims)
                    reconcileEnvironmentEntities()
                    applyHeadPoseTransform()
                } update: { _, attachments in
                    if let hudAttachment = attachments.entity(for: VisionOsSpatialAttachmentId.hud),
                       hudAttachment.parent == nil {
                        hudAttachment.name = "linkpoint_spatial_hud"
                        hudAttachment.position = SIMD3<Float>(0, -0.32, -1.25)
                        hudAnchorEntity.addChild(hudAttachment)
                    }
                    reconcileAtmosphereEntities()
                    reconcileSceneEntities(prims: scenePrims)
                    reconcileEnvironmentEntities()
                    applyHeadPoseTransform()
                } attachments: {
                    Attachment(id: VisionOsSpatialAttachmentId.hud) {
                        spatialHudAttachmentView
                    }
                }
                .gesture(
                    SpatialTapGesture()
                        .targetedToAnyEntity()
                        .onEnded { value in
                            handleSpatialTap(on: value.entity)
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0.02)
                        .targetedToAnyEntity()
                        .onChanged { value in
                            handleSpatialDragChanged(on: value.entity)
                        }
                        .onEnded { value in
                            handleSpatialDragEnded(on: value.entity)
                        }
                )
                .onAppear {
                    startImmersivePipeline()
                }
                .onDisappear {
                    stopImmersivePipeline()
                }
                .onChange(of: renderingSettingsStore.liveSceneRevision) { _, _ in
                    applySharedSnapshotIfAvailable()
                }
                .onChange(of: renderingSettingsStore.waterPrimDrawCount) { _, _ in
                    syncLiveSnapshotFromStores()
                }
                .onChange(of: renderingSettingsStore.waterFogRevision) { _, _ in
                    latestWaterState = WorldWaterSurfaceState(
                        settings: renderingSettingsStore.currentWaterFogSettings
                    )
                    reconcileAtmosphereEntities()
                    reconcileEnvironmentEntities()
                }
                .onChange(of: renderingSettingsStore.quickPrefsSkyPreset) { _, _ in
                    reconcileAtmosphereEntities()
                }
                .onChange(of: renderingSettingsStore.eepLocalPreview) { _, _ in
                    reconcileAtmosphereEntities()
                }
                .onChange(of: teleportStore.currentRegionTerrainHeights) { _, _ in
                    syncLiveSnapshotFromStores()
                }
                .onChange(of: lifecycleStore.state) { _, _ in
                    syncLiveSnapshotFromStores()
                }
            #else
                VStack(spacing: 12) {
                    Text(LocalizedStrings.resolve(
                        L10nKey(rawValue: "shell_xr_spatial_world"),
                        locale: locale
                    ))
                    Button(LocalizedStrings.resolve(
                        L10nKey(rawValue: "shell_xr_return_to_window"),
                        locale: locale
                    )) {
                        Task { await dismissImmersiveSpace() }
                    }
                }
            #endif
        }

        #if canImport(RealityKit)
            private var activeEepEnvironmentState: VisionOsEepEnvironmentState {
                VisionOsEepEnvironmentState.resolve(
                    skyPreset: renderingSettingsStore.quickPrefsSkyPreset,
                    eepPreview: renderingSettingsStore.eepLocalPreview,
                    waterSettings: renderingSettingsStore.currentWaterFogSettings
                )
            }

            private var spatialHudAttachmentView: some View {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LocalizedStrings.resolve(
                                L10nKey(rawValue: "shell_xr_spatial_world"),
                                locale: locale
                            ))
                            .linkpointFont(.headline)
                            .linkpointHeading(.h1)
                            Text(
                                L10n.Shell.AppShell.eepPresetLabel.formatted(
                                    in: locale,
                                    values: ["preset": activeEepEnvironmentState.presetLabel]
                                )
                            )
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button {
                            Task { await dismissImmersiveSpace() }
                        } label: {
                            Label(
                                LocalizedStrings.resolve(
                                    L10nKey(rawValue: "shell_xr_return_to_window"),
                                    locale: locale
                                ),
                                systemImage: "xmark.circle.fill"
                            )
                            .linkpointFont(.subheadline)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("visionos_hud_exit_immersive")
                    }

                    AccessibleInlineToggle(
                        title: L10n.Shell.AppShell.quickTouchOnPinch.localized(in: locale),
                        isOn: $interactionState.quickTouchEnabled,
                        accessibilityLabel: L10n.Shell.AppShell.quickTouchOnPinch.localized(in: locale),
                        accessibilityIdentifier: "visionos_hud_quick_touch_toggle"
                    )
                    .toggleStyle(.switch)

                    if let selectedId = interactionState.selectedLocalId {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(interactionState.selectedName ?? "Object #\(selectedId)")
                                    .linkpointFont(.subheadline)
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                                if let distance = interactionState.selectedDistanceMeters {
                                    Text(String(format: "%.1f m", distance))
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(
                                interactionState.selectedIsAvatar
                                    ? "Avatar · #\(selectedId)"
                                    : (interactionState.selectedIsScripted
                                        ? "Scripted Object · #\(selectedId)"
                                        : "Object · #\(selectedId)")
                            )
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                Button {
                                    VisionOsSpatialInteractionRouter.touchSelected(
                                        state: &interactionState,
                                        onTouchObject: { localId in
                                            commerceInventoryStore.touchObject(localId: localId)
                                        }
                                    )
                                } label: {
                                    Label(L10n.Shell.Docked.touch.key, systemImage: "hand.tap.fill")
                                        .linkpointFont(.subheadline)
                                }
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("visionos_hud_touch_selected")

                                Button {
                                    VisionOsSpatialInteractionRouter.clearSelection(state: &interactionState)
                                } label: {
                                    Text(L10n.Common.clear.key)
                                        .linkpointFont(.subheadline)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("visionos_hud_clear_selection")
                            }
                        }
                    } else if let summary = interactionState.lastActionSummary {
                        Text(summary)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .frame(width: 340)
                .glassBackgroundEffect()
            }

            @MainActor
            private func startImmersivePipeline() {
                if xrController.state == .idle {
                    xrController.probeRuntime()
                }
                if xrController.state == .ready {
                    xrController.beginSession()
                }
                headPosition = xrController.latestHeadPosition
                headOrientation = xrController.latestHeadOrientation
                xrController.onHeadPoseUpdated = { position, orientation in
                    Task { @MainActor in
                        headPosition = position
                        headOrientation = orientation
                        applyHeadPoseTransform()
                    }
                }

                syncLiveSnapshotFromStores()
                reconcileAtmosphereEntities()
                reconcileEnvironmentEntities()
            }

            @MainActor
            private func stopImmersivePipeline() {
                for task in assetTasks {
                    task.cancel()
                }
                assetTasks.removeAll()
                pendingPrimBuildIds.removeAll()
                inFlightTextureIds.removeAll()
                xrController.onHeadPoseUpdated = nil
                primEntities.removeAll()
                primGeometryKeys.removeAll()
                primFaceIndices.removeAll()
                terrainEntity?.removeFromParent()
                terrainEntity = nil
                waterEntity?.removeFromParent()
                waterEntity = nil
                skyDomeEntity?.removeFromParent()
                skyDomeEntity = nil
                lastAtmosphereSignature = 0
                textureResources.removeAll()
                sceneRootEntity.children.removeAll()
                hudAnchorEntity.children.removeAll()
                if xrController.state == .sessionRunning {
                    xrController.endSession()
                }
                if xrController.state == .sessionStopped {
                    xrController.reset()
                }
            }

            @MainActor
            private func applySharedSnapshotIfAvailable() {
                guard let snapshot = renderingSettingsStore.latestLiveSceneSnapshot else {
                    syncLiveSnapshotFromStores()
                    return
                }
                applyLiveSceneSnapshot(snapshot)
            }

            @MainActor
            private func syncLiveSnapshotFromStores() {
                let heights = teleportStore.currentRegionTerrainHeights
                let waterState = WorldWaterSurfaceState(settings: renderingSettingsStore.currentWaterFogSettings)
                latestTerrainHeights = heights
                latestWaterState = waterState
                if lifecycleStore.hasLiveSession {
                    let snapshot = renderingSettingsStore.fetchLiveSceneSnapshot(terrainHeights: heights)
                        ?? renderingSettingsStore.latestLiveSceneSnapshot
                        ?? WorldLiveSceneSnapshot(
                            isConnected: true,
                            prims: [],
                            wornHuds: [],
                            terrainHeights: heights,
                            waterState: waterState
                        )
                    applyLiveSceneSnapshot(snapshot)
                } else {
                    scenePrims = []
                    reconcileSceneEntities(prims: [])
                    reconcileEnvironmentEntities()
                }
            }

            @MainActor
            private func applyLiveSceneSnapshot(_ snapshot: WorldLiveSceneSnapshot) {
                latestTerrainHeights = snapshot.terrainHeights
                latestWaterState = snapshot.waterState
                avatarOrigin = snapshot.selfAvatarPosition ?? renderingSettingsStore.latestCameraPosition
                scenePrims = snapshot.prims
                reconcileSceneEntities(prims: snapshot.prims)
                reconcileEnvironmentEntities()
            }

            @MainActor
            private func handleSpatialTap(on entity: Entity) {
                guard let targetName = resolvePrimEntityName(from: entity) else { return }
                VisionOsSpatialInteractionRouter.handleTap(
                    entityName: targetName,
                    prims: scenePrims,
                    avatarOrigin: avatarOrigin,
                    state: &interactionState,
                    onTouchObject: { localId in
                        commerceInventoryStore.touchObject(localId: localId)
                    }
                )
            }

            @MainActor
            private func handleSpatialDragChanged(on entity: Entity) {
                guard let targetName = resolvePrimEntityName(from: entity) else { return }
                VisionOsSpatialInteractionRouter.handleDragChanged(
                    entityName: targetName,
                    prims: scenePrims,
                    avatarOrigin: avatarOrigin,
                    state: &interactionState
                )
            }

            @MainActor
            private func handleSpatialDragEnded(on entity: Entity) {
                guard let targetName = resolvePrimEntityName(from: entity) else { return }
                VisionOsSpatialInteractionRouter.handleDragEnded(
                    entityName: targetName,
                    prims: scenePrims,
                    avatarOrigin: avatarOrigin,
                    state: &interactionState,
                    onTouchObject: { localId in
                        commerceInventoryStore.touchObject(localId: localId)
                    }
                )
            }

            private func resolvePrimEntityName(from entity: Entity) -> String? {
                var cursor: Entity? = entity
                while let current = cursor {
                    if VisionOsEntityMetadata.localId(fromEntityName: current.name) != nil {
                        return current.name
                    }
                    cursor = current.parent
                }
                return nil
            }

            @MainActor
            private func reconcileAtmosphereEntities() {
                let envState = activeEepEnvironmentState

                // Update EEP directional sun light immediately on the scene root.
                if sunLightEntity.parent == nil {
                    sceneRootEntity.addChild(sunLightEntity)
                }
                if iblEntity.parent == nil {
                    sceneRootEntity.addChild(iblEntity)
                }
                let sunUIColor = UIColor(
                    red: CGFloat(envState.sunColor.x),
                    green: CGFloat(envState.sunColor.y),
                    blue: CGFloat(envState.sunColor.z),
                    alpha: 1.0
                )
                let directionalLight = DirectionalLightComponent(
                    color: sunUIColor,
                    intensity: envState.sunIntensityLux
                )
                sunLightEntity.components.set(directionalLight)
                sunLightEntity.look(
                    at: .zero,
                    from: envState.sunDirectionRealityKit * 100.0,
                    relativeTo: sceneRootEntity
                )

                let sig = envState.signature
                guard skyDomeEntity == nil || sig != lastAtmosphereSignature else { return }
                lastAtmosphereSignature = sig

                let task = Task.detached(priority: .utility) {
                    guard let cgImage = VisionOsPbrAssetBuilder.makeEquirectangularCGImage(from: envState) else {
                        return
                    }
                    let skyTexture = try? TextureResource.generate(
                        from: cgImage,
                        options: .init(semantic: .color)
                    )
                    let skyMesh: MeshResource? = try? MeshResource.generate(
                        from: [VisionOsPbrAssetBuilder.buildSkyDomeDescriptor()]
                    )
                    let envResource = try? await EnvironmentResource(equirectangular: cgImage)

                    await MainActor.run {
                        guard !Task.isCancelled else { return }
                        if let envResource {
                            iblEntity.components.set(
                                ImageBasedLightComponent(
                                    source: .single(envResource),
                                    intensityExponent: envState.iblIntensityExponent
                                )
                            )
                        }
                        if let skyTexture {
                            var skyMaterial = UnlitMaterial()
                            skyMaterial.color = UnlitMaterial.BaseColor(
                                texture: MaterialParameters.Texture(skyTexture)
                            )
                            if let existingDome = skyDomeEntity {
                                existingDome.model?.materials = [skyMaterial]
                            } else if let skyMesh {
                                let dome = ModelEntity(mesh: skyMesh, materials: [skyMaterial])
                                dome.name = "linkpoint_eep_sky_dome"
                                sceneRootEntity.addChild(dome)
                                skyDomeEntity = dome
                            }
                        }
                        if let waterEntity {
                            waterEntity.model?.materials = [makeWaterMaterial(envState: envState)]
                            waterEntity.components.set(
                                ImageBasedLightReceiverComponent(imageBasedLight: iblEntity)
                            )
                        }
                        if let terrainEntity {
                            terrainEntity.components.set(
                                ImageBasedLightReceiverComponent(imageBasedLight: iblEntity)
                            )
                        }
                        for entity in primEntities.values {
                            entity.components.set(
                                ImageBasedLightReceiverComponent(imageBasedLight: iblEntity)
                            )
                        }
                    }
                }
                assetTasks.append(task)
            }

            @MainActor
            private func makeWaterMaterial(envState: VisionOsEepEnvironmentState) -> PhysicallyBasedMaterial {
                var waterMaterial = PhysicallyBasedMaterial()
                waterMaterial.baseColor = PhysicallyBasedMaterial.BaseColor(
                    tint: UIColor(
                        red: CGFloat(envState.waterTint.x),
                        green: CGFloat(envState.waterTint.y),
                        blue: CGFloat(envState.waterTint.z),
                        alpha: 0.76
                    )
                )
                waterMaterial.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.12)
                waterMaterial.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.18)
                waterMaterial.blending = .transparent(
                    opacity: PhysicallyBasedMaterial.Opacity(floatLiteral: 0.76)
                )
                return waterMaterial
            }

            @MainActor
            private func reconcileEnvironmentEntities() {
                let currentOrigin = avatarOrigin
                let heights = latestTerrainHeights
                let waterHeight = latestWaterState.waterHeight
                let envState = activeEepEnvironmentState

                var hasher = Hasher()
                hasher.combine(heights.count)
                if let first = heights.first { hasher.combine(first.bitPattern) }
                if let mid = heights.dropFirst(heights.count / 2).first { hasher.combine(mid.bitPattern) }
                if let last = heights.last { hasher.combine(last.bitPattern) }
                hasher.combine(Int(currentOrigin.x.rounded()))
                hasher.combine(Int(currentOrigin.y.rounded()))
                let terrainSig = hasher.finalize()

                if terrainEntity == nil || terrainSig != lastTerrainSignature {
                    lastTerrainSignature = terrainSig
                    let task = Task.detached(priority: .utility) {
                        guard let descriptor = VisionOsPbrAssetBuilder.buildTerrainDescriptor(
                                  heights: heights,
                                  waterHeight: waterHeight,
                                  avatarOrigin: currentOrigin
                              ),
                              let mesh = try? MeshResource.generate(from: [descriptor]) else {
                            return
                        }
                        await MainActor.run {
                            var terrainMaterial = PhysicallyBasedMaterial()
                            terrainMaterial.baseColor = PhysicallyBasedMaterial.BaseColor(
                                tint: UIColor(red: 0.36, green: 0.50, blue: 0.33, alpha: 1.0) // linkpoint-theme-opt-out: RealityKit 3D terrain PBR base color
                            )
                            terrainMaterial.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.90)
                            terrainMaterial.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.0)
                            if let existing = terrainEntity {
                                existing.model = ModelComponent(mesh: mesh, materials: [terrainMaterial])
                                existing.components.set(
                                    ImageBasedLightReceiverComponent(imageBasedLight: iblEntity)
                                )
                            } else {
                                let entity = ModelEntity(mesh: mesh, materials: [terrainMaterial])
                                entity.name = "linkpoint_region_terrain"
                                entity.components.set(
                                    ImageBasedLightReceiverComponent(imageBasedLight: iblEntity)
                                )
                                sceneRootEntity.addChild(entity)
                                terrainEntity = entity
                            }
                        }
                    }
                    assetTasks.append(task)
                }

                if waterEntity == nil {
                    let task = Task.detached(priority: .utility) {
                        guard let descriptor = VisionOsPbrAssetBuilder.buildWaterPlaneDescriptor(),
                              let mesh = try? MeshResource.generate(from: [descriptor]) else {
                            return
                        }
                        await MainActor.run {
                            let waterMaterial = makeWaterMaterial(envState: envState)
                            let entity = ModelEntity(mesh: mesh, materials: [waterMaterial])
                            entity.name = "linkpoint_region_water"
                            entity.position = SIMD3<Float>(0, waterHeight - currentOrigin.z, 0)
                            entity.components.set(
                                ImageBasedLightReceiverComponent(imageBasedLight: iblEntity)
                            )
                            sceneRootEntity.addChild(entity)
                            waterEntity = entity
                        }
                    }
                    assetTasks.append(task)
                } else {
                    waterEntity?.position = SIMD3<Float>(0, waterHeight - currentOrigin.z, 0)
                    waterEntity?.model?.materials = [makeWaterMaterial(envState: envState)]
                }
            }

            @MainActor
            private func reconcileSceneEntities(prims: [WorldRenderPrim]) {
                var activeIds = Set<Int64>()
                let currentOrigin = avatarOrigin
                let meshSupply = renderingSettingsStore.waterPrimMeshSupply

                for prim in prims where !prim.isSelfAvatar {
                    activeIds.insert(prim.localId)
                    let geometryKey = VisionOsPrimGeometryKey(prim: prim)

                    if let existing = primEntities[prim.localId] {
                        applyTransform(of: prim, avatarOrigin: currentOrigin, to: existing)
                        if primGeometryKeys[prim.localId] != geometryKey,
                           !pendingPrimBuildIds.contains(prim.localId) {
                            scheduleAsyncPrimMeshBuild(
                                prim: prim,
                                geometryKey: geometryKey,
                                avatarOrigin: currentOrigin,
                                meshSupply: meshSupply
                            )
                        } else if let faceIndices = primFaceIndices[prim.localId] {
                            let materials = buildPbrMaterials(for: prim, faceIndices: faceIndices)
                            existing.model?.materials = materials
                        }
                    } else if !pendingPrimBuildIds.contains(prim.localId) {
                        scheduleAsyncPrimMeshBuild(
                            prim: prim,
                            geometryKey: geometryKey,
                            avatarOrigin: currentOrigin,
                            meshSupply: meshSupply
                        )
                    }
                }

                for (localId, entity) in primEntities where !activeIds.contains(localId) {
                    entity.removeFromParent()
                    primEntities.removeValue(forKey: localId)
                    primGeometryKeys.removeValue(forKey: localId)
                    primFaceIndices.removeValue(forKey: localId)
                }
            }

            @MainActor
            private func scheduleAsyncPrimMeshBuild(
                prim: WorldRenderPrim,
                geometryKey: VisionOsPrimGeometryKey,
                avatarOrigin: SIMD3<Float>,
                meshSupply: WaterPrimMeshSupply?
            ) {
                pendingPrimBuildIds.insert(prim.localId)
                let task = Task.detached(priority: .userInitiated) {
                    let payload = VisionOsPbrAssetBuilder.buildPrimDescriptors(
                        prim: prim,
                        meshSupply: meshSupply
                    )
                    guard !payload.descriptors.isEmpty,
                          let mesh = try? MeshResource.generate(from: payload.descriptors) else {
                        await MainActor.run {
                            pendingPrimBuildIds.remove(prim.localId)
                        }
                        return
                    }
                    let collisionShape = VisionOsPbrAssetBuilder.makeCollisionShape(
                        from: payload.collisionBounds
                    )
                    await MainActor.run {
                        pendingPrimBuildIds.remove(prim.localId)
                        let materials = buildPbrMaterials(for: prim, faceIndices: payload.faceIndices)
                        let entityName = VisionOsEntityMetadata.entityName(forLocalId: prim.localId)
                        if let existing = primEntities[prim.localId] {
                            existing.name = entityName
                            existing.model = ModelComponent(mesh: mesh, materials: materials)
                            existing.components.set(CollisionComponent(shapes: [collisionShape]))
                            existing.components.set(InputTargetComponent())
                            existing.components.set(
                                ImageBasedLightReceiverComponent(imageBasedLight: iblEntity)
                            )
                            applyTransform(of: prim, avatarOrigin: avatarOrigin, to: existing)
                        } else {
                            let created = ModelEntity(mesh: mesh, materials: materials)
                            created.name = entityName
                            created.components.set(CollisionComponent(shapes: [collisionShape]))
                            created.components.set(InputTargetComponent())
                            created.components.set(
                                ImageBasedLightReceiverComponent(imageBasedLight: iblEntity)
                            )
                            applyTransform(of: prim, avatarOrigin: avatarOrigin, to: created)
                            sceneRootEntity.addChild(created)
                            primEntities[prim.localId] = created
                        }
                        primGeometryKeys[prim.localId] = geometryKey
                        primFaceIndices[prim.localId] = payload.faceIndices
                    }
                }
                assetTasks.append(task)
            }

            @MainActor
            private func applyTransform(
                of prim: WorldRenderPrim,
                avatarOrigin: SIMD3<Float>,
                to entity: ModelEntity
            ) {
                // Convert Second Life Z-up coordinates relative to the avatar
                // into RealityKit Y-up world coordinates.
                let rel = prim.position - avatarOrigin
                entity.position = SIMD3<Float>(rel.x, rel.z, -rel.y)
                if prim.isAvatar && prim.sculptAssetId == nil {
                    entity.scale = SIMD3<Float>(repeating: 1.0)
                } else {
                    entity.scale = SIMD3<Float>(
                        max(prim.scale.x, 0.05),
                        max(prim.scale.z, 0.05),
                        max(prim.scale.y, 0.05)
                    )
                }
                let q = prim.rotation.vector
                entity.orientation = simd_quatf(ix: q.x, iy: q.z, iz: -q.y, r: q.w)
            }

            @MainActor
            private func buildPbrMaterials(
                for prim: WorldRenderPrim,
                faceIndices: [Int]
            ) -> [any Material] {
                faceIndices.map { faceIndex in
                    let appearance = prim.appearance(forFace: faceIndex)
                    let alpha = max(min(appearance.color.w, 1.0), 0.05)
                    // linkpoint-theme-opt-out: RealityKit 3D prim PBR material base color tint
                    let tint = UIColor(
                        red: CGFloat(max(min(appearance.color.x, 1.0), 0.0)),
                        green: CGFloat(max(min(appearance.color.y, 1.0), 0.0)),
                        blue: CGFloat(max(min(appearance.color.z, 1.0), 0.0)),
                        alpha: CGFloat(alpha)
                    )

                    var material = PhysicallyBasedMaterial()
                    if let texId = appearance.textureId {
                        if let cached = textureResources[texId] {
                            material.baseColor = PhysicallyBasedMaterial.BaseColor(
                                tint: tint,
                                texture: MaterialParameters.Texture(cached)
                            )
                        } else {
                            material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: tint)
                            requestAsyncTexture(id: texId)
                        }
                    } else {
                        material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: tint)
                    }

                    if prim.isWaterPrim {
                        material.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.14)
                        material.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.20)
                    } else {
                        material.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.65)
                        material.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.04)
                    }

                    if appearance.fullbright {
                        material.emissiveColor = PhysicallyBasedMaterial.EmissiveColor(color: tint)
                        material.emissiveIntensity = 0.85
                    }

                    if alpha < 0.99 || prim.isWaterPrim {
                        material.blending = .transparent(
                            opacity: PhysicallyBasedMaterial.Opacity(floatLiteral: Float(alpha))
                        )
                    }
                    return material
                }
            }

            @MainActor
            private func requestAsyncTexture(id: UUID) {
                guard textureResources[id] == nil,
                      !inFlightTextureIds.contains(id) else {
                    return
                }
                let source: TextureFetchSource = commerceInventoryStore.effectiveTextureFetchSource
                if let cached = source.peek(id: id) ?? source.peekMip(id: id) {
                    scheduleTextureUpload(id: id, data: cached)
                    return
                }
                inFlightTextureIds.insert(id)
                let started = source.observeFullAsync(
                    id: id,
                    targetMaxDimension: min(source.maxDimension, 1024),
                    highPriority: true,
                    onReady: { decoded in
                        Task { @MainActor in
                            scheduleTextureUpload(id: id, data: decoded)
                        }
                    },
                    onFailed: {
                        Task { @MainActor in
                            inFlightTextureIds.remove(id)
                        }
                    }
                )
                if !started {
                    inFlightTextureIds.remove(id)
                }
            }

            @MainActor
            private func scheduleTextureUpload(id: UUID, data: PooledTextureData) {
                inFlightTextureIds.insert(id)
                let task = Task.detached(priority: .utility) {
                    guard let cgImage = VisionOsPbrAssetBuilder.makeCGImage(from: data),
                          let resource = try? TextureResource.generate(
                              from: cgImage,
                              options: .init(semantic: .color)
                          ) else {
                        await MainActor.run {
                            inFlightTextureIds.remove(id)
                        }
                        return
                    }
                    await MainActor.run {
                        inFlightTextureIds.remove(id)
                        textureResources[id] = resource
                        reconcileSceneEntities(prims: scenePrims)
                    }
                }
                assetTasks.append(task)
            }

            @MainActor
            private func applyHeadPoseTransform() {
                let eyes = xrController.currentEyeViews()
                let eyeMidX = Float((eyes.left.position[0] + eyes.right.position[0]) * 0.5)
                let eyeMidY = Float((eyes.left.position[1] + eyes.right.position[1]) * 0.5)
                let eyeMidZ = Float((eyes.left.position[2] + eyes.right.position[2]) * 0.5)
                let pos = headPosition.count == 3
                    ? SIMD3<Float>(Float(headPosition[0]), Float(headPosition[2]), -Float(headPosition[1]))
                    : SIMD3<Float>(eyeMidX, eyeMidZ, -eyeMidY)
                let quat: simd_quatf
                if headOrientation.count == 4 {
                    quat = simd_quatf(
                        ix: Float(headOrientation[0]),
                        iy: Float(headOrientation[2]),
                        iz: -Float(headOrientation[1]),
                        r: Float(headOrientation[3])
                    )
                } else {
                    quat = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
                }
                sceneRootEntity.transform = Transform(
                    scale: SIMD3<Float>(repeating: 1.0),
                    rotation: quat.inverse,
                    translation: -pos
                )
            }
        #endif
    }
#endif

/// Root view: login screen until a session is connected, then the
/// six-tab navigation shell (`SessionShellHost` wrapping
/// `AppContentDispatcherView`).
///
/// Docked layout (T125.4, O122.2 carried — the `Main.kt:2892`
/// step): when the `layout.docked.enabled` flag is on, the
/// connected session shows the docked session window
/// (`DockedSessionHost`) instead of `SessionShellHost`.
/// The flag is read here, in `body` — SwiftUI re-evaluates this
/// branch when the observed session state changes, i.e. at
/// login/logout, so the read is a session-window-build-time read
/// and the toggle takes effect at the next login, never
/// mid-session (D-O2-1/D-O2-2).
struct ContentView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.scenePhase) private var scenePhase
    /// c646 live session-recovery banner (SessionRecoveryPolicy645
    /// wiring): NWPathMonitor + scenePhase feeds, non-modal.
    @State private var sessionRecovery646 =
        SessionRecoveryLiveController646()
    @State private var shellGroupTargetTrigger = 0
    @State private var dockedGroupTargetTrigger = 0
    @State private var outboxReviewSheetOpen = false
    @State private var outboxBannerDismissedForScope: String?
    @State private var outboxPendingCount = 0

    private var activeOutboxAccountScope: String {
        if let scope = socialChatStore.offlineOutboxAccountScope, !scope.isEmpty {
            return scope
        }
        return OfflineOutboxStore.canonicalAccountScope(
            gridKey: lifecycleStore.lastGridKey,
            accountName: lifecycleStore.rememberedName
        )
    }

    private func refreshOutboxStateOnConnect() {
        let scope = activeOutboxAccountScope
        guard !scope.isEmpty else {
            outboxPendingCount = 0
            return
        }
        _ = OfflineOutboxStore.shared.recoverInterruptedSyncingItems(accountScope: scope)
        outboxPendingCount = OfflineOutboxStore.shared.pendingCount(accountScope: scope)
    }

    /// c739 root screen name for crash-context noting; the
    /// connected shell refines it per tab in SessionShellHost.
    private var rootScreenName: String {
        if lifecycleStore.activeShellSession != nil { return "shell" }
        if lifecycleStore.isAutoReconnecting { return "reconnecting" }
        return "login"
    }

    var body: some View {
        Group {
            if let activeSession = lifecycleStore.activeShellSession {
                connectedShell(for: activeSession)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        VStack(spacing: 0) {
                            if case .disconnected(let disconnected) = lifecycleStore.state {
                                ReconnectRecoveryBannerView(disconnected: disconnected)
                            } else {
                                SessionRecoveryBannerView646(
                                    controller: sessionRecovery646
                                )
                                if case .connected = lifecycleStore.state,
                                   outboxPendingCount > 0,
                                   !activeOutboxAccountScope.isEmpty,
                                   outboxBannerDismissedForScope != activeOutboxAccountScope {
                                    OfflineOutboxReadyBannerView(
                                        pendingCount: outboxPendingCount,
                                        onReview: { outboxReviewSheetOpen = true },
                                        onDismiss: { outboxBannerDismissedForScope = activeOutboxAccountScope }
                                    )
                                }
                            }
                        }
                    }
                    .sheet(
                        isPresented: $outboxReviewSheetOpen,
                        onDismiss: {
                            let scope = activeOutboxAccountScope
                            outboxPendingCount = scope.isEmpty
                                ? 0
                                : OfflineOutboxStore.shared.pendingCount(accountScope: scope)
                        },
                        content: {
                            OfflineOutboxReviewSheet(
                                accountScope: activeOutboxAccountScope,
                                onComplete: {
                                    outboxReviewSheetOpen = false
                                    outboxPendingCount = 0
                                }
                            )
                            .linkpointScreenSurface()
                        }
                    )
            } else if lifecycleStore.isAutoReconnecting {
                ReconnectingView(
                    statusText: lifecycleStore.reconnectingStatusText,
                    attempt: lifecycleStore.reconnectingAttempt,
                    maxAttempts: BackgroundSessionPolicy.maxAutoReloginAttempts,
                    onCancel: { lifecycleStore.logout() }
                )
            } else {
                LoginView()
            }
        }
        // App Store update gate (mirror cycle 76): the throttled
        // launch check + the update alert, attached at the root so
        // it pops on the login screen as well as in session,
        // coordinated with the root post-crash sheet.
        .appUpdateGate(lifecycleStore.updates, coordinator: lifecycleStore.launchModals)
        // Root post-crash prompt gate: mirrors AppUpdateGateModifier so
        // automatic post-crash prompts present across both login and
        // connected sessions without colliding with update alerts or sheets.
        .crashPromptGate(coordinator: lifecycleStore.launchModals)
        // Root first-run welcome gate: lowest-priority launch modal shown on
        // clean installs with zero saved profiles without blocking SLurls or
        // auto-reconnect.
        .firstRunWelcomeGate(coordinator: lifecycleStore.launchModals)
        // Non-conflicting root teleport overlay: surfaces teleport
        // progress across connected screens without fighting sheets.
        .teleportProgressOverlay()
        // c646: start the path monitor once, wire Retry to the
        // bridge's existing reconnect verb, and feed scenePhase
        // (background/inactive defers like offline) plus the
        // auto-relogin attempt signals into the banner.
        .onAppear {
            sessionRecovery646.onRetryRequested = { [lifecycleStore] in
                if lifecycleStore.requestBaseRecoveryRetry648() { return }
                lifecycleStore.reconnectSession(
                    password: nil, mfaToken: ""
                )
            }
            sessionRecovery646.setAppActive(scenePhase == .active)
            sessionRecovery646.startPathMonitor()
            // c739: name the root screen for previous-run
            // crash context (login / reconnecting / shell).
            AutoBugReporter.shared.noteCurrentScreen(rootScreenName)
        }
        .onChange(of: scenePhase) { _, phase in
            sessionRecovery646.setAppActive(phase == .active)
        }
        .onChange(of: lifecycleStore.reconnectingAttempt) { _, attempt in
            if lifecycleStore.isAutoReconnecting {
                sessionRecovery646.noteReconnecting(
                    attempt: attempt,
                    maxRetries: BackgroundSessionPolicy.maxAutoReloginAttempts
                )
            }
        }
        .onChange(of: lifecycleStore.state) { _, state in
            if case .connected = state {
                sessionRecovery646.noteRecovered()
                outboxBannerDismissedForScope = nil
                refreshOutboxStateOnConnect()
            } else if case .idle = state {
                outboxPendingCount = 0
                outboxBannerDismissedForScope = nil
            }
            AutoBugReporter.shared.noteCurrentScreen(rootScreenName)
        }
        // c648: live base recoveryState feed into the banner;
        // nil (older base) leaves the shell feed in charge.
        .onChange(of: lifecycleStore.baseRecoverySnapshot648) { _, snapshot in
            if let snapshot {
                sessionRecovery646.applyBaseSnapshot648(snapshot)
            }
        }
    }

    @ViewBuilder
    private func connectedShell(for session: ConnectedSession) -> some View {
        if DockedLayoutFlag.isEnabled() {
            SessionShellContainer(
                session: session,
                onOpenGroupTarget: {
                    dockedGroupTargetTrigger &+= 1
                },
                content: {
                    DockedSessionHost(
                        session: session,
                        layoutPackKey: renderingSettingsStore.appearanceLayoutKey,
                        groupTargetTrigger: dockedGroupTargetTrigger
                    )
                }
            )
        } else {
            SessionShellContainer(
                session: session,
                onOpenGroupTarget: {
                    shellGroupTargetTrigger &+= 1
                },
                content: {
                    SessionShellHost(
                        session: session,
                        groupTargetTrigger: shellGroupTargetTrigger
                    )
                }
            )
        }
    }
}

/// Safe-area reconnect recovery banner displayed over the mounted
/// connected shell when iOS suspends the process and drops the UDP
/// circuit. Uses the existing `settings.reconnect_grid` and
/// `offlinegrid.retry_reconnection` localization keys (en / fr / ja)
/// and enforces touch-first >= 44 pt tap targets.
private struct ReconnectRecoveryBannerView: View {
    let disconnected: DisconnectedSession
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.locale) private var locale
    @State private var password = ""
    @State private var mfaCode = ""
    @State private var hasSavedPassword = false
    @State private var isUnlockingSavedPassword = false
    @State private var biometricUnlockFeedback: BiometricUnlockFeedback?
    @FocusState private var isPasswordFieldFocused: Bool
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private var reconnectGridKey: String {
        lifecycleStore.lastGridKey
    }

    private var reconnectAccountName: String {
        let remembered = lifecycleStore.rememberedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return remembered.isEmpty ? disconnected.session.displayName : remembered
    }

    private var minTouchTarget: CGFloat {
        CGFloat(BackgroundGraceReconnectPolicy.minTouchTargetPt)
    }

    private var reconnectAnnouncement: String? {
        if disconnected.isAutoReconnecting {
            let status = disconnected.reconnectingStatusText ?? BackgroundSessionPolicy.statusReconnecting
            return "\(status). \(attemptProgressText)"
        }
        guard disconnected.isReconnecting else { return nil }
        return L10nKey(rawValue: "settings.reconnect_grid").localized(in: locale)
    }

    private var canSubmitRetry: Bool {
        if disconnected.isReconnecting || disconnected.isAutoReconnecting { return false }
        if disconnected.needsPassword && password.isEmpty { return false }
        if disconnected.needsMfa && MfaHardeningPolicy.sanitizeMfaToken(mfaCode).isEmpty {
            return false
        }
        return true
    }

    private var attemptProgressText: String {
        if disconnected.reconnectingAttempt > 0 {
            return L10nKey(rawValue: "shell.reconnecting.attempt").formatted(
                in: locale,
                [
                    "attempt": "\(disconnected.reconnectingAttempt)",
                    "maxAttempts": "\(BackgroundSessionPolicy.maxAutoReloginAttempts)",
                ]
            )
        }
        return LocalizedStrings.resolve(
            L10nKey(rawValue: "shell.reconnecting.restoring"),
            locale: locale
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if disconnected.isAutoReconnecting {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                    Text(disconnected.reconnectingStatusText ?? BackgroundSessionPolicy.statusReconnecting)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .accessibilityIdentifier("reconnect_banner_title")
                }

                Text(attemptProgressText)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .accessibilityIdentifier("reconnect_banner_attempt")

                Button(role: .destructive) {
                    password = ""
                    mfaCode = ""
                    lifecycleStore.logout()
                } label: {
                    Text(LocalizedStringKey("shell.reconnecting.cancel"))
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("reconnect_cancel_button")
                .accessibilityLabel(LocalizedStrings.resolve(
                    L10nKey(rawValue: "shell.reconnecting.cancel"),
                    locale: locale
                ))
            } else {
                HStack(spacing: 8) {
                    if disconnected.isReconnecting {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: "wifi.exclamationmark")
                            .foregroundStyle(theme.statusChromeColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                            .accessibilityHidden(true)
                    }
                    Text(LocalizedStringKey("settings.reconnect_grid"))
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .accessibilityIdentifier("reconnect_banner_title")
                }

                if let reasonKey = disconnected.reasonKey {
                    Text(LocalizedStringKey(reasonKey))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                }

                if let errorMessage = disconnected.errorMessage, !errorMessage.isEmpty {
                    Text(errorMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.scheme.error.color)
                        .accessibilityIdentifier("reconnect_banner_error")
                }

                if disconnected.needsPassword {
                    if hasSavedPassword {
                        Button {
                            unlockSavedPasswordAndReconnect()
                        } label: {
                            Label {
                                Text(L10n.Shell.Login.unlockSavedPassword.key)
                            } icon: {
                                Image(systemName: "faceid")
                            }
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(
                            disconnected.isReconnecting
                                || isUnlockingSavedPassword
                                || biometricUnlockFeedback?.canRetry == false
                        )
                        .accessibilityIdentifier("reconnect_biometric_unlock_button")
                        .accessibilityLabel(L10n.Shell.Login.unlockSavedPassword.localized(in: locale))
                    }

                    if let feedback = biometricUnlockFeedback {
                        // Mirror cycle 1159: ThemedInline
                        // adoption, reconnect biometric-
                        // unlock feedback (last incumbent
                        // banner in this file; the login
                        // twin adopted in session 2077).
                        // Dynamic bannerRole (.status
                        // cancelled, .error not-found/
                        // unavailable/failed) resolves
                        // via the adoption plan: neutral
                        // polite / error assertive, no
                        // bottom action; incumbent font
                        // .footnote and identifier kept.
                        // No token/announceInitial gate
                        // exists on this reconnect site,
                        // so none is invented.
                        let reconnectPlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: feedback.bannerRole,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: feedback.messageKey
                                .localized(in: locale),
                            tone: reconnectPlan.tone,
                            announcementOverride:
                                reconnectPlan
                                .announcementOverride,
                            font: .footnote
                        )
                        .accessibilityIdentifier("reconnect_biometric_unlock_feedback")
                    }

                    AccessibleLabeledSecureField(
                        L10n.Login.password.key,
                        text: $password,
                        accessibilityIdentifier: "reconnect_password_field",
                        minHeight: minTouchTarget
                    )
                    .focused($isPasswordFieldFocused)
                    .textContentType(.password)
                    .textFieldStyle(.roundedBorder)
                    .disabled(disconnected.isReconnecting)
                    .onChange(of: password) { _, _ in
                        biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
                            current: biometricUnlockFeedback,
                            event: .manualPasswordEdit
                        )
                    }
                }

                if disconnected.needsMfa {
                    // Bevel per-field adoption
                    // (s2208): the reconnect
                    // authenticator-code well
                    // takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled forwarded
                    // from !isReconnecting,
                    // matching the disabled
                    // gate), host on the field
                    // control, caption label
                    // outside the overlay, per
                    // field not to the banner
                    // body. The s2063 gate
                    // keeps non-skeuomorph
                    // packs unchanged (host
                    // nil on shipped packs,
                    // G-544-1); the overlay is
                    // decorative and
                    // hit-test-transparent,
                    // label, binding,
                    // identifier, keyboard,
                    // rounded border, disabled
                    // and onChange untouched.
                    AccessibleLabeledTextField(
                        AppLocalization.string(.loginAuthenticatorCode, locale: locale),
                        text: $mfaCode,
                        accessibilityIdentifier: "reconnect_mfa_field",
                        minHeight: minTouchTarget,
                        bevelEnabled: !disconnected.isReconnecting,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.oneTimeCode)
                    .textFieldStyle(.roundedBorder)
                    .disabled(disconnected.isReconnecting)
                    .onChange(of: mfaCode) { _, newValue in
                        let filtered = MfaHardeningPolicy.filterMfaInput(newValue)
                        if filtered != newValue {
                            mfaCode = filtered
                        }
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
                            current: biometricUnlockFeedback,
                            event: .loginOrReconnectSubmitted
                        )
                        let enteredPassword = password.isEmpty ? nil : password
                        let enteredMfa = MfaHardeningPolicy.sanitizeMfaToken(mfaCode)
                        lifecycleStore.reconnectSession(password: enteredPassword, mfaToken: enteredMfa)
                    } label: {
                        Text(LocalizedStringKey("offlinegrid.retry_reconnection"))
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canSubmitRetry)
                    .accessibilityIdentifier("reconnect_retry_button")
                    .accessibilityLabel(LocalizedStrings.resolve(
                        L10nKey(rawValue: "offlinegrid.retry_reconnection"),
                        locale: locale
                    ))

                    Button(role: .destructive) {
                        pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                            .logout,
                            cancelLabel: L10n.Common.cancel.localized(in: locale)
                        ) {
                            password = ""
                            mfaCode = ""
                            lifecycleStore.logout()
                        }
                    } label: {
                        Text(LocalizedStringKey("shell.connected.log_out"))
                            .frame(minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("reconnect_logout_button")
                    .accessibilityLabel(LocalizedStrings.resolve(
                        L10nKey(rawValue: "shell.connected.log_out"),
                        locale: locale
                    ))
                }
            }
        }
        .destructiveConfirmation($pendingDestructiveAction)
        .padding()
        .background(theme.scheme.surface.color)
        .overlay(alignment: .bottom) {
            Divider()
        }
        .linkpointPoliteStatus(reconnectAnnouncement)
        .onAppear {
            refreshSavedPasswordAvailability()
        }
        .onChange(of: disconnected.needsPassword) { _, needsPassword in
            biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
                current: biometricUnlockFeedback,
                event: .accountOrGridChanged
            )
            if needsPassword {
                password = ""
                refreshSavedPasswordAvailability()
            }
        }
        .onDisappear {
            password = ""
            mfaCode = ""
            biometricUnlockFeedback = nil
        }
    }

    private func refreshSavedPasswordAvailability() {
        hasSavedPassword = lifecycleStore.hasSavedPassword(
            gridKey: reconnectGridKey,
            avatarName: reconnectAccountName
        )
    }

    private func unlockSavedPasswordAndReconnect() {
        guard !isUnlockingSavedPassword else { return }
        biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
            current: biometricUnlockFeedback,
            event: .unlockStarted
        )
        isUnlockingSavedPassword = true
        let targetGridKey = reconnectGridKey
        let targetName = reconnectAccountName
        let reason = L10n.Shell.Login.biometricUnlockReason.formatted(
            in: locale,
            values: ["name": targetName]
        )
        Task { @MainActor in
            defer { isUnlockingSavedPassword = false }
            let outcome = await lifecycleStore.unlockSavedPassword(
                gridKey: targetGridKey,
                avatarName: targetName,
                reason: reason
            )
            guard reconnectGridKey == targetGridKey,
                  reconnectAccountName.lowercased() == targetName.lowercased() else {
                return
            }
            switch outcome {
            case .unlocked(let unlockedPassword):
                biometricUnlockFeedback = nil
                let enteredMfa = MfaHardeningPolicy.sanitizeMfaToken(mfaCode)
                lifecycleStore.reconnectSession(password: unlockedPassword, mfaToken: enteredMfa)
            case .notFound, .cancelled, .unavailable, .failed:
                if let feedback = BiometricUnlockFeedbackPolicy.feedback(for: outcome) {
                    biometricUnlockFeedback = feedback
                    if feedback.shouldClearSavedPasswordAvailability {
                        hasSavedPassword = false
                    }
                    if feedback.shouldFocusPasswordField {
                        isPasswordFieldFocused = true
                    }
                }
            }
        }
    }
}

/// Displayed by `ContentView` while `BackgroundSessionPolicy` automatic
/// relogin is running after iOS suspension or disconnect, instead of
/// dropping the user straight back to `LoginView`.
private struct ReconnectingView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    let statusText: String
    let attempt: Int
    let maxAttempts: Int
    let onCancel: () -> Void

    private var attemptLine: String {
        L10nKey(rawValue: "shell.reconnecting.attempt").formatted(
            in: locale,
            [
                "attempt": "\(attempt)",
                "maxAttempts": "\(maxAttempts)",
            ]
        )
    }

    private var reconnectingAnnouncement: String {
        attempt > 0 ? "\(statusText). \(attemptLine)" : statusText
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            ProgressView()
                .controlSize(.large)
                .accessibilityHidden(true)
            Text(statusText)
                .linkpointFont(.title2)
                .fontWeight(.semibold)
                .accessibilityIdentifier("reconnecting_status_text")
            if attempt > 0 {
                Text(attemptLine)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text(LocalizedStringKey("shell.reconnecting.restoring"))
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button(LocalizedStringKey("shell.reconnecting.cancel"), role: .destructive, action: onCancel)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(minHeight: BackgroundSessionPolicy.minTouchTargetPt)
                .accessibilityIdentifier("reconnecting_cancel_button")
            Spacer()
        }
        .linkpointPoliteStatus(reconnectingAnnouncement)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.scheme.background.color, ignoresSafeAreaEdges: .all)
    }
}

/// Shared session lifecycle container wrapping both `SessionShellHost`
/// (six-tab) and `DockedSessionHost` (docked). Owns the theme
/// background, initial session state refreshes, `groupTarget`
/// routing, the centralized `SessionModalCoordinator`, and the single
/// root `.sheet(item:onDismiss:)` + external teleport `.alert` so the
/// two session shells cannot drift or drop UIKit modal presentations.
struct SessionShellContainer<Content: View>: View {
    let session: ConnectedSession
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(ExperienceCacheStore.self) private var experienceStore
    @Environment(ScriptDebugStore.self) private var scriptDebugStore
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter
    @Environment(ContactSetsStore.self) private var contactSetsStore
    @Environment(ViewerUriRouter.self) private var viewerUriRouter
    @Environment(McpBridgeCoordinator.self) private var mcpCoordinator: McpBridgeCoordinator?
    @Environment(\.linkpointTheme) private var theme
    @State private var modalCoordinator = SessionModalCoordinator()
    @State private var pendingAccountHubLogout: PendingDestructiveAction?
    let onOpenGroupTarget: () -> Void
    @ViewBuilder let content: () -> Content

    private var gridLabel: String {
        SessionBridge.grids.first { $0.key == lifecycleStore.lastGridKey }?.label ?? lifecycleStore.lastGridKey
    }

    private var currentPresenceStatus: MorePresenceStatus {
        switch socialChatStore.presenceConfig.status {
        case .online: return .online
        case .away: return .away
        case .busy: return .busy
        }
    }

    private func bridgePresenceStatus(from status: MorePresenceStatus) -> PresenceStatus {
        switch status {
        case .online: return .online
        case .away: return .away
        case .busy: return .busy
        }
    }

    private var activeScriptDialogId: String? {
        guard GroupSnoozeNotificationFilter.shouldShowScriptDialog(
            doNotDisturb: socialChatStore.notificationDoNotDisturb
        ) else {
            return nil
        }
        return socialChatStore.scriptDialogs.first?.id
    }

    private var isSceneActive: Bool {
        scenePhase == .active
    }

    private var activeCautionPermissionPrompt: ScriptPermissionPrompt? {
        socialChatStore.activeCautionPermissionPrompt(sceneActive: isSceneActive)
    }

    private var activeStandardPermissionPrompt: ScriptPermissionPrompt? {
        socialChatStore.activeStandardPermissionPrompt(sceneActive: isSceneActive)
    }

    var body: some View {
        applySessionPrompts(
            to: content()
                .environment(modalCoordinator)
                .background(theme.scheme.background.color)
                .onAppear(perform: refreshSessionStateOnAppear)
                .onChange(of: socialChatStore.groupTarget, initial: true) { _, target in
                    if target != nil {
                        onOpenGroupTarget()
                    }
                }
                .simultaneousGesture(
                    TapGesture().onEnded {
                        socialChatStore.recordUserInteraction()
                    }
                )
        )
        .notificationPresentationOverlay()
    }

    private func refreshSessionStateOnAppear() {
        voiceStore.refreshModerationContext()
        voiceStore.refreshNearbyRecordingConsent()
        socialChatStore.refreshScriptDialogs()
        socialChatStore.refreshGroupChat()
        commerceInventoryStore.refreshLindenBalance()
    }

    private func applySessionPrompts<V: View>(to content: V) -> some View {
        content
            .onChange(of: activeCautionPermissionPrompt, initial: true) { _, prompt in
                if let prompt {
                    modalCoordinator.dismissIfActive { modal in
                        if case .scriptDebitCaution(let active) = modal {
                            return active.id != prompt.id
                        }
                        return false
                    }
                    modalCoordinator.removeQueuedPrompts { modal in
                        if case .scriptDebitCaution(let queued) = modal {
                            return queued.id != prompt.id
                        }
                        return false
                    }
                    modalCoordinator.enqueuePrompt(.scriptDebitCaution(prompt))
                } else {
                    modalCoordinator.removeQueuedPrompts {
                        if case .scriptDebitCaution = $0 { return true }
                        return false
                    }
                    modalCoordinator.dismissIfActive {
                        if case .scriptDebitCaution = $0 { return true }
                        return false
                    }
                }
            }
            .onChange(of: activeStandardPermissionPrompt, initial: true) { _, prompt in
                if let prompt {
                    modalCoordinator.dismissIfActive { modal in
                        if case .scriptPermission(let active) = modal {
                            return active.id != prompt.id
                        }
                        return false
                    }
                    modalCoordinator.removeQueuedPrompts { modal in
                        if case .scriptPermission(let queued) = modal {
                            return queued.id != prompt.id
                        }
                        return false
                    }
                    modalCoordinator.enqueuePrompt(.scriptPermission(prompt))
                } else {
                    modalCoordinator.removeQueuedPrompts {
                        if case .scriptPermission = $0 { return true }
                        return false
                    }
                    modalCoordinator.dismissIfActive {
                        if case .scriptPermission = $0 { return true }
                        return false
                    }
                }
            }
            .onChange(of: commerceInventoryStore.paymentTarget, initial: true) { _, target in
                if let target {
                    modalCoordinator.dismissIfActive { modal in
                        if case .lindenPayment(let active) = modal {
                            return active != target
                        }
                        return false
                    }
                    modalCoordinator.removeQueuedPrompts { modal in
                        if case .lindenPayment(let queued) = modal {
                            return queued != target
                        }
                        return false
                    }
                    modalCoordinator.enqueuePrompt(.lindenPayment(target))
                } else {
                    modalCoordinator.removeQueuedPrompts {
                        if case .lindenPayment = $0 { return true }
                        return false
                    }
                    modalCoordinator.dismissIfActive {
                        if case .lindenPayment = $0 { return true }
                        return false
                    }
                }
            }
            .onChange(of: activeScriptDialogId, initial: true) { _, dialogId in
                if let dialogId {
                    modalCoordinator.dismissIfActive { modal in
                        if case .scriptDialog(let activeId) = modal {
                            return activeId != dialogId
                        }
                        return false
                    }
                    modalCoordinator.removeQueuedPrompts { modal in
                        if case .scriptDialog(let queuedId) = modal {
                            return queuedId != dialogId
                        }
                        return false
                    }
                    modalCoordinator.enqueuePrompt(.scriptDialog(id: dialogId))
                } else {
                    modalCoordinator.removeQueuedPrompts {
                        if case .scriptDialog = $0 { return true }
                        return false
                    }
                    modalCoordinator.dismissIfActive {
                        if case .scriptDialog = $0 { return true }
                        return false
                    }
                }
            }
            .onChange(of: socialChatStore.scriptDialogs.map(\.id)) { _, liveIds in
                let liveSet = Set(liveIds)
                modalCoordinator.removeQueuedPrompts { modal in
                    if case .scriptDialog(let queuedId) = modal {
                        return !liveSet.contains(queuedId)
                    }
                    return false
                }
                modalCoordinator.dismissIfActive { modal in
                    if case .scriptDialog(let activeId) = modal {
                        return !liveSet.contains(activeId)
                    }
                    return false
                }
            }
            .onChange(of: socialChatStore.showingNotificationDrawer, initial: true) { _, showing in
                if showing {
                    modalCoordinator.enqueuePrompt(.notificationDrawer)
                } else {
                    modalCoordinator.removeQueuedPrompts { $0 == .notificationDrawer }
                    modalCoordinator.dismissIfActive { $0 == .notificationDrawer }
                }
            }
            .onChange(of: mcpCoordinator?.pendingApproval, initial: true) { _, approval in
                if let approval {
                    modalCoordinator.dismissIfActive { modal in
                        if case .mcpApproval(let active) = modal {
                            return active.id != approval.id
                        }
                        return false
                    }
                    modalCoordinator.removeQueuedPrompts { modal in
                        if case .mcpApproval(let queued) = modal {
                            return queued.id != approval.id
                        }
                        return false
                    }
                    modalCoordinator.enqueuePrompt(.mcpApproval(approval))
                } else {
                    modalCoordinator.removeQueuedPrompts {
                        if case .mcpApproval = $0 { return true }
                        return false
                    }
                    modalCoordinator.dismissIfActive {
                        if case .mcpApproval = $0 { return true }
                        return false
                    }
                }
            }
            .onChange(of: socialChatStore.profileTarget, initial: true) { _, target in
                if let target {
                    modalCoordinator.transition(to: .residentProfile(target))
                } else {
                    modalCoordinator.dismissIfActive {
                        if case .residentProfile = $0 { return true }
                        return false
                    }
                }
            }
            .onChange(of: viewerUriRouter.presentedGroupProfile, initial: true) { _, presentation in
                if let presentation {
                    modalCoordinator.transition(to: .viewerUriGroupProfile(presentation))
                } else {
                    modalCoordinator.dismissIfActive {
                        if case .viewerUriGroupProfile = $0 { return true }
                        return false
                    }
                }
            }
            .onChange(of: viewerUriRouter.presentedExperienceProfile, initial: true) { _, presentation in
                if let presentation {
                    modalCoordinator.transition(to: .viewerUriExperienceProfile(presentation))
                } else {
                    modalCoordinator.dismissIfActive {
                        if case .viewerUriExperienceProfile = $0 { return true }
                        return false
                    }
                }
            }
            .onChange(of: viewerUriRouter.presentedDetail, initial: true) { _, detail in
                if let detail {
                    modalCoordinator.transition(to: .viewerUriDetail(detail))
                } else {
                    modalCoordinator.dismissIfActive {
                        if case .viewerUriDetail = $0 { return true }
                        return false
                    }
                }
            }
            .sheet(
                item: Binding(
                    get: { modalCoordinator.activeModal },
                    set: { newValue in
                        if newValue == nil {
                            modalCoordinator.beginDismissFromBinding()
                        }
                    }
                ),
                onDismiss: handleModalDismiss
            ) { destination in
                modalView(for: destination)
                    .environment(lifecycleStore)
                    .environment(teleportStore)
                    .environment(voiceStore)
                    .environment(socialChatStore)
                    .environment(commerceInventoryStore)
                    .environment(renderingSettingsStore)
                    .environment(experienceStore)
                    .environment(scriptDebugStore)
                    .environment(modalCoordinator)
                    .environment(navigationCoordinator)
                    .environment(viewerUriRouter)
                    .environment(clientAoStore)
                    .environment(clientAoAdapter)
                    .environment(contactSetsStore)
            }
            .paidGroupInviteConfirmationSheet(inDrawer: false)
            .alert(
                externalTeleportAlertTitle(for: teleportStore.pendingTeleportPrompt),
                isPresented: Binding(
                    get: { teleportStore.pendingTeleportPrompt != nil },
                    set: { showing in if !showing { teleportStore.dismissPendingTeleport() } }
                ),
                presenting: teleportStore.pendingTeleportPrompt
            ) { dest in
                Button(L10n.Common.cancel.key, role: .cancel) {
                    teleportStore.dismissPendingTeleport()
                }
                .accessibilityIdentifier("external_teleport_cancel")
                if case .crossGrid = sessionTeleportHostDecision(for: dest) {
                    Button(L10n.Shell.AppShell.switchGridAndLogOutAction.key, role: .destructive) {
                        if let confirmed = teleportStore.consumePendingTeleportPrompt() {
                            lifecycleStore.stageCrossGridLoginDestination(confirmed)
                            lifecycleStore.logout()
                        }
                    }
                    .accessibilityIdentifier("external_teleport_switch_grid")
                } else {
                    Button(L10n.Shell.AppShell.teleportAction.key) {
                        if let confirmed = teleportStore.consumePendingTeleportPrompt() {
                            navigationCoordinator.teleportToSlurl(confirmed)
                        }
                    }
                    .accessibilityIdentifier("external_teleport_confirm")
                }
            } message: { dest in
                Text(externalTeleportMessage(for: dest))
            }
            .alert(
                L10n.Common.send.key,
                isPresented: Binding(
                    get: { viewerUriRouter.pendingChatCommand != nil },
                    set: { showing in
                        if !showing { viewerUriRouter.dismissPendingChatCommand() }
                    }
                ),
                presenting: viewerUriRouter.pendingChatCommand
            ) { _ in
                Button(L10n.Common.cancel.key, role: .cancel) {
                    viewerUriRouter.dismissPendingChatCommand()
                }
                .accessibilityIdentifier("viewer_uri_chat_cancel")
                Button(L10n.Common.send.key) {
                    viewerUriRouter.confirmPendingChatCommand(using: socialChatStore)
                }
                .accessibilityIdentifier("viewer_uri_chat_confirm")
            } message: { command in
                Text(command.confirmationMessage)
            }
    }

    private func handleModalDismiss() {
        guard let dismissed = modalCoordinator.handleDismiss() else { return }
        switch dismissed {
        case .residentProfile(let target):
            if socialChatStore.profileTarget == target {
                socialChatStore.dismissProfile()
            }
        case .marketplace:
            commerceInventoryStore.refreshAfterMarketplaceDismissal()
        case .viewerUriGroupProfile(let presentation):
            if viewerUriRouter.presentedGroupProfile?.id == presentation.id {
                viewerUriRouter.dismissPresentedGroupProfile()
            }
        case .viewerUriExperienceProfile(let presentation):
            if viewerUriRouter.presentedExperienceProfile?.id == presentation.id {
                viewerUriRouter.dismissPresentedExperienceProfile()
            }
        case .viewerUriDetail(let detail):
            if viewerUriRouter.presentedDetail?.id == detail.id {
                viewerUriRouter.dismissPresentedDetail()
            }
        case .scriptDebitCaution(let prompt):
            if isSceneActive,
               socialChatStore.pendingScriptPermissions.contains(where: { $0.id == prompt.id }) {
                socialChatStore.answerScriptPermission(prompt, grant: false, sceneActive: isSceneActive)
            }
        case .scriptPermission(let prompt):
            if isSceneActive,
               socialChatStore.pendingScriptPermissions.contains(where: { $0.id == prompt.id }) {
                socialChatStore.answerScriptPermission(prompt, grant: false, sceneActive: isSceneActive)
            }
        case .lindenPayment(let target):
            if commerceInventoryStore.paymentTarget == target {
                commerceInventoryStore.dismissPaymentModal()
            }
        case .scriptDialog(let dialogId):
            if let dialog = NotificationCenterPolicy.dialogToDismiss(
                in: socialChatStore.scriptDialogs,
                dismissedId: dialogId,
                id: \.id
            ) {
                socialChatStore.dismissScriptDialog(dialog)
            }
        case .notificationDrawer:
            if socialChatStore.showingNotificationDrawer {
                socialChatStore.showingNotificationDrawer = false
            }
        case .mcpApproval(let approval):
            // Swipe-down dismissal without a button choice denies the
            // tool call (the old dispatcher binding's nil-setter rule).
            if mcpCoordinator?.pendingApproval?.id == approval.id {
                mcpCoordinator?.denyPendingTool()
            }
        case .accountHub:
            pendingAccountHubLogout = nil
        case .messages, .gridSearch, .areaSearch, .outfits, .voiceControls, .tool, .hub, .unavailable:
            break
        }
    }

    @ViewBuilder
    private func modalView(for destination: SessionModalDestination) -> some View {
        switch destination {
        case .accountHub:
            AccountHubSheet(
                balance: AppContentDispatcher.formattedBalance(commerceInventoryStore.lindenBalance),
                presenceStatus: currentPresenceStatus,
                canGoBack: navigationCoordinator.canGoBack,
                canGoForward: navigationCoordinator.canGoForward,
                savedAccountCount: lifecycleStore.savedProfiles.count,
                accountLabel: session.displayName,
                gridLabel: gridLabel,
                onOpenMyProfile: {
                    modalCoordinator.openMyProfile(
                        using: socialChatStore,
                        selfId: lifecycleStore.selfId,
                        displayName: lifecycleStore.signedInDisplayName
                    )
                },
                onLogout: {
                    pendingAccountHubLogout = PendingDestructiveAction.fromPolicy(
                        .logout,
                        cancelLabel: L10n.Common.cancel.localized(in: locale)
                    ) {
                        modalCoordinator.dismiss()
                        lifecycleStore.logout()
                    }
                },
                onSelectPresence: { status in
                    socialChatStore.setPresenceStatus(bridgePresenceStatus(from: status))
                },
                onTeleportBack: {
                    modalCoordinator.dismiss()
                    navigationCoordinator.teleportBack()
                },
                onTeleportForward: {
                    modalCoordinator.dismiss()
                    navigationCoordinator.teleportForward()
                },
                onOpenAltSwitcher: {
                    modalCoordinator.transition(to: .tool(.savedAccounts))
                },
                onOpenPresenceSettings: {
                    modalCoordinator.transition(to: .tool(.presenceSettings))
                }
            )
            .destructiveConfirmation($pendingAccountHubLogout)
        case .residentProfile(let target):
            ResidentProfileSheet(target: target)
                .linkpointScreenSurface()
        case .viewerUriGroupProfile(let presentation):
            ViewerUriGroupProfileSheet(initialPresentation: presentation)
                .linkpointScreenSurface()
        case .viewerUriExperienceProfile(let presentation):
            ExperienceProfileSheetView(
                experienceId: presentation.experienceId,
                onDismissOverride: {
                    viewerUriRouter.dismissPresentedExperienceProfile()
                }
            )
            .linkpointScreenSurface()
        case .viewerUriDetail(let detail):
            ViewerUriDetailSheet(initialDetail: detail)
                .linkpointScreenSurface()
        case .messages:
            MessagesView()
                .linkpointScreenSurface()
        case .gridSearch:
            GridSearchView()
                .linkpointScreenSurface()
        case .areaSearch:
            DockedAreaSearchPanelHost()
                .linkpointScreenSurface()
        case .outfits:
            OutfitsView()
                .linkpointScreenSurface()
        case .marketplace(let url):
            MarketplaceSafariSheetContainer(url: url)
        case .voiceControls(let plan):
            VoiceMixerView()
                .padding(.horizontal, CGFloat(plan.sheetHorizontalPadding))
                .padding(.bottom, CGFloat(plan.sheetBottomPadding))
                .linkpointScreenSurface()
                .accessibilityIdentifier(plan.sheetIdentifier)
            #if canImport(UIKit)
                .presentationDetents(plan.sheetLargeDetentOnly ? [.large] : [.medium, .large])
            #endif
        case .tool(let tool):
            SessionToolSheetDestinationView(tool: tool, session: session)
        case .hub(.settings):
            UnifiedSettingsHubView(
                session: session,
                initialDestination: modalCoordinator.pendingSettingsDestinationId.flatMap(SettingsDestination.init(rawValue:))
            )
        case .hub(let hub):
            SessionToolHubSheetView(hub: hub, session: session)
        case .unavailable(let notice):
            UnavailableFeatureSheetView(notice: notice)
        case .scriptDebitCaution(let prompt):
            ScriptDebitCautionModalView(prompt: prompt)
        case .scriptPermission(let prompt):
            ScriptPermissionModalView(prompt: prompt)
        case .lindenPayment(let target):
            LindenPaymentView(
                target: target,
                onDismiss: {
                    commerceInventoryStore.dismissPaymentModal()
                    modalCoordinator.dismiss()
                }
            )
        case .scriptDialog(let dialogId):
            if NotificationCenterPolicy.resolveTargetDialog(
                in: socialChatStore.scriptDialogs,
                targetId: dialogId,
                id: \.id
            ) != nil {
                ScriptDialogView(targetDialogId: dialogId)
            }
        case .mcpApproval(let approval):
            McpApprovalSheetView(
                approval: approval,
                onApproveOnce: { mcpCoordinator?.approvePendingTool(forSession: false) },
                onApproveSession: { mcpCoordinator?.approvePendingTool(forSession: true) },
                onDeny: { mcpCoordinator?.denyPendingTool() }
            )
        case .notificationDrawer:
            NotificationCenterDrawerView(
                onOpenSettings: {
                    socialChatStore.handleNotificationDrawerSettingsShortcut()
                }
            )
        }
    }

    private func sessionTeleportHostDecision(for dest: SlurlDestination) -> GridRegistry.SessionTeleportHostDecision {
        GridRegistry.evaluateSessionTeleportHost(
            dest.gridHost,
            activeGridKey: lifecycleStore.lastGridKey,
            activeGridLoginUrl: lifecycleStore.lastCustomGridUrl
        )
    }

    private func externalTeleportAlertTitle(for dest: SlurlDestination?) -> LocalizedStringKey {
        if let dest, case .crossGrid = sessionTeleportHostDecision(for: dest) {
            return L10n.Shell.AppShell.crossGridTeleportTitle.key
        }
        return L10n.Shell.AppShell.teleportToSlurlTitle.key
    }

    /// The confirm dialog's message: shows the destination label, the target
    /// grid/host when named, and either a same-grid teleport confirmation or a
    /// cross-grid Switch Grid and Log Out explanation.
    private func externalTeleportMessage(for dest: SlurlDestination) -> String {
        var parts = [dest.toDisplayLabel()]
        switch sessionTeleportHostDecision(for: dest) {
        case .sameGrid:
            if let host = dest.gridHost, !host.isEmpty {
                parts.append(L10n.Shell.AppShell.externalTeleportGridHost.formatted(in: locale, ["host": host]))
            }
            parts.append(L10n.Shell.AppShell.externalTeleportConfirmBody.localized(in: locale))
        case .crossGrid(let resolution):
            let targetHostLabel: String?
            switch resolution {
            case .builtIn(let key):
                targetHostLabel = SessionBridge.builtInGrids.first { $0.key == key }?.label ?? dest.gridHost
            case .custom(let record):
                targetHostLabel = record.label
            case .ambiguous, .unknown:
                targetHostLabel = dest.gridHost
            }
            if let targetHostLabel, !targetHostLabel.isEmpty {
                parts.append(L10n.Shell.AppShell.externalTeleportGridHost.formatted(in: locale, ["host": targetHostLabel]))
            }
            parts.append(
                L10n.Shell.AppShell.crossGridTeleportMessage.formatted(
                    in: locale,
                    values: ["currentGrid": gridLabel]
                )
            )
        }
        return parts.joined(separator: "\n")
    }
}

/// The weak back-reference for the docked window's GROUPS raise
/// (T125.4): the window's `onRaiseGroups` closure is stored on
/// the window at init, so it cannot capture the window itself —
/// it captures this box strongly and the box holds the window
/// weakly (no retain cycle: window -> closure -> box - - > window).
private final class DockedWindowRef {
    weak var window: DockedSessionWindow?
}

/// Host for the docked session window (T125.4, O122.2 carried):
/// owns one `DockedSessionWindow` for one login, built once from
/// the flag read at session-window build time. The host lives
/// only under ContentView's `.connected` branch, so SwiftUI
/// destroys it on logout and builds a fresh one — with a fresh
/// flag read and a fresh persisted-layout load — on the next
/// login (D-O2-1/D-O2-2).
///
/// TODO(first-Xcode-build): the `@StateObject` + weak-ref-box
/// wiring is a first-build pin (T125.3) — no Xcode compile on
/// this VM, Apple proof pending.
/// Canonical top-level settings destinations pushed inside
/// `UnifiedSettingsHubView` from both `SessionShellHost` and
/// `DockedSessionHost`.
enum SettingsDestination: String, Hashable, Identifiable, CaseIterable {
    case appearance
    case dockedLayout
    case language
    case accessibility
    case notifications
    case connectionBackground
    case graphics
    case quickPrefs
    case assetStreaming
    case controls
    case sound
    case voiceModeration
    case privacy
    case paymentSecurity
    case spendGuardrails
    case messageRules
    case chatAutoReplace
    case savedAccounts
    case presence
    case cache
    case diagnostics
    case bugReports
    case helpAndAbout
    case updates
    case developerSettings
    case backupAndRestore

    var id: String { rawValue }
}

/// Shared push-navigation Settings hub mounted by both `SessionShellHost`
/// and `DockedSessionHost` via a single `NavigationStack`.
struct UnifiedSettingsHubView: View {
    let session: ConnectedSession
    let initialDestination: SettingsDestination?
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointSheetPresentationContext) private var sheetPresentationContext
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase

    @State private var powerStatus: IOSBackgroundPowerStatus = currentIOSBackgroundPowerStatus()
    @State private var navigationPath: [SettingsDestination]
    @State private var searchQuery: String = ""
    @State private var collapsedSectionIds: Set<String> =
        SettingsHubSectionCollapsePolicy
            .defaultCollapsedSectionIds

    private var isSearchingSettings: Bool {
        !MoreHubSearch.normalizedTokens(
            from: searchQuery, locale: locale
        ).isEmpty
    }

    init(
        session: ConnectedSession,
        initialDestination: SettingsDestination? = nil
    ) {
        self.session = session
        self.initialDestination = initialDestination
        _navigationPath = State(initialValue: initialDestination.map { [$0] } ?? [])
    }

    private struct SettingsRowDescriptor: Identifiable {
        let title: String
        let subtitle: String
        let systemImage: String
        let role: SettingsSectionRole
        let destination: SettingsDestination
        var accessibilityId: String?

        var id: SettingsDestination { destination }
    }

    private struct SettingsSectionDescriptor: Identifiable {
        let id: String
        let headerKey: L10nKey
        let panelKey: SettingsPanelKey?
        let rows: [SettingsRowDescriptor]
    }

    private var activeNotificationCategories: Int {
        NotificationsConnectionSettingsPolicy.activeCategoryCount(
            lifecycleStore.notificationCategoryStates
        )
    }

    private var notificationsPanelSubtitle: String {
        NotificationsConnectionSettingsPolicy.notificationsSubtitle(
            active: activeNotificationCategories
        )
    }

    private var connectionPanelSubtitle: String {
        NotificationsConnectionSettingsPolicy.connectionSubtitle(
            autoReconnect: lifecycleStore.backgroundSessionSettings.autoReconnect,
            power: powerStatus
        )
    }

    private var allSections: [SettingsSectionDescriptor] {
        [
            SettingsSectionDescriptor(
                id: "appearance_interface",
                headerKey: L10n.Shell.AppShell.sectionAppearanceInterface,
                panelKey: nil,
                rows: [
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.appearance.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.appearanceSubtitle.localized(in: locale),
                        systemImage: "paintpalette.fill",
                        role: .appearance,
                        destination: .appearance
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.dockedLayout.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.dockedLayoutSubtitle.localized(in: locale),
                        systemImage: "rectangle.split.3x1",
                        role: .appearance,
                        destination: .dockedLayout
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.language.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.languageSubtitle.localized(in: locale),
                        systemImage: "globe",
                        role: .appearance,
                        destination: .language
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.accessibility.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.accessibilitySubtitle.localized(in: locale),
                        systemImage: "accessibility",
                        role: .appearance,
                        destination: .accessibility
                    ),
                ]
            ),
            SettingsSectionDescriptor(
                id: SettingsPanelKey.notifications.rawValue,
                headerKey: L10n.Shell.AppShell.notificationsTitle,
                panelKey: .notifications,
                rows: [
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.notificationsTitle.localized(in: locale),
                        subtitle: notificationsPanelSubtitle,
                        systemImage: "bell.badge.fill",
                        role: .notifications,
                        destination: .notifications
                    ),
                ]
            ),
            SettingsSectionDescriptor(
                id: SettingsPanelKey.connection.rawValue,
                headerKey: L10n.Shell.AppShell.sectionConnectionBackground,
                panelKey: .connection,
                rows: [
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.sectionConnectionBackground.localized(in: locale),
                        subtitle: connectionPanelSubtitle,
                        systemImage: "wifi",
                        role: .connectivity,
                        destination: .connectionBackground,
                        accessibilityId: "session_background_settings_button"
                    ),
                ]
            ),
            SettingsSectionDescriptor(
                id: SettingsPanelKey.graphics.rawValue,
                headerKey: L10n.Shell.AppShell.sectionGraphicsRendering,
                panelKey: .graphics,
                rows: [
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.graphics.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.graphicsSubtitle.localized(in: locale),
                        systemImage: "sparkles",
                        role: .graphics,
                        destination: .graphics
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.quickPrefs.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.quickPrefsSubtitle.localized(in: locale),
                        systemImage: "slider.horizontal.3",
                        role: .graphics,
                        destination: .quickPrefs,
                        accessibilityId: "world_quick_prefs_chip"
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.assetStreaming.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.assetStreamingSubtitle.localized(in: locale),
                        systemImage: "arrow.down.circle",
                        role: .graphics,
                        destination: .assetStreaming
                    ),
                ]
            ),
            SettingsSectionDescriptor(
                id: "controls_voice_privacy",
                headerKey: L10n.Shell.AppShell.sectionControlsVoicePrivacy,
                panelKey: nil,
                rows: [
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.controls.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.controlsSubtitle.localized(in: locale),
                        systemImage: "gamecontroller.fill",
                        role: .controls,
                        destination: .controls
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.soundVoiceMedia.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.soundSubtitle.localized(in: locale),
                        systemImage: "speaker.wave.3.fill",
                        role: .controls,
                        destination: .sound
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.voiceModeration.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.voiceModerationSubtitle.localized(in: locale),
                        systemImage: "speaker.wave.2.fill",
                        role: .controls,
                        destination: .voiceModeration
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.privacy.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.privacySubtitle.localized(in: locale),
                        systemImage: "hand.raised.fill",
                        role: .controls,
                        destination: .privacy
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.paymentSecurity.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.paymentSecuritySubtitle.localized(in: locale),
                        systemImage: "faceid",
                        role: .controls,
                        destination: .paymentSecurity
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.spendGuardrails.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.spendGuardrailsSubtitle.localized(in: locale),
                        systemImage: "shield.lefthalf.filled",
                        role: .controls,
                        destination: .spendGuardrails,
                        accessibilityId: "settings_destination_spendGuardrails"
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.messageRules.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.messageRulesSubtitle.localized(in: locale),
                        systemImage: "line.3.horizontal.decrease.circle",
                        role: .controls,
                        destination: .messageRules
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AutoReplace.rowTitle.localized(in: locale),
                        subtitle: L10n.Shell.AutoReplace.enableSubtitle.localized(in: locale),
                        systemImage: "text.badge.checkmark",
                        role: .controls,
                        destination: .chatAutoReplace,
                        accessibilityId: "settings_destination_chatAutoReplace"
                    ),
                ]
            ),
            SettingsSectionDescriptor(
                id: "account_system",
                headerKey: L10n.Shell.AppShell.sectionAccountSystem,
                panelKey: nil,
                rows: [
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.savedAccounts.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.savedAccountsSubtitle.localized(in: locale),
                        systemImage: "person.2.fill",
                        role: .overview,
                        destination: .savedAccounts
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.backupAndRestore.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.backupAndRestoreSubtitle.localized(in: locale),
                        systemImage: "externaldrive.badge.timemachine",
                        role: .overview,
                        destination: .backupAndRestore,
                        accessibilityId: "settings_destination_backupAndRestore"
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.presenceAutoReply.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.presenceAutoReplySubtitle.localized(in: locale),
                        systemImage: "person.crop.circle.badge.checkmark",
                        role: .overview,
                        destination: .presence
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.cache.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.cacheSubtitle.localized(in: locale),
                        systemImage: "internaldrive",
                        role: .advanced,
                        destination: .cache
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.diagnostics.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.diagnosticsSubtitle.localized(in: locale),
                        systemImage: "waveform.path.ecg",
                        role: .advanced,
                        destination: .diagnostics,
                        accessibilityId: "session_diagnostics_button"
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.bugReports.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.bugReportsSubtitle.localized(in: locale),
                        systemImage: "ladybug.fill",
                        role: .advanced,
                        destination: .bugReports
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.helpAndAbout.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.helpAndAboutSubtitle.localized(in: locale),
                        systemImage: "questionmark.circle",
                        role: .advanced,
                        destination: .helpAndAbout,
                        accessibilityId: "session_help_about_button"
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.updates.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.updatesSubtitle.localized(in: locale),
                        systemImage: "arrow.triangle.2.circlepath",
                        role: .advanced,
                        destination: .updates
                    ),
                    SettingsRowDescriptor(
                        title: L10n.Shell.AppShell.developerSettings.localized(in: locale),
                        subtitle: L10n.Shell.AppShell.developerSettingsSubtitle.localized(in: locale),
                        systemImage: "wrench.and.screwdriver",
                        role: .advanced,
                        destination: .developerSettings
                    ),
                ]
            ),
        ]
    }

    private var filteredSections: [SettingsSectionDescriptor] {
        guard !MoreHubSearch.normalizedTokens(from: searchQuery, locale: locale).isEmpty else {
            return allSections
        }
        return allSections.compactMap { section in
            let sectionTitle = section.headerKey.localized(in: locale)
            let matchedRows = section.rows.filter { row in
                MoreHubSearch.matchesSetting(
                    destinationId: row.destination.rawValue,
                    title: row.title,
                    subtitle: row.subtitle,
                    sectionTitle: sectionTitle,
                    query: searchQuery,
                    locale: locale
                )
            }
            guard !matchedRows.isEmpty else { return nil }
            return SettingsSectionDescriptor(
                id: section.id,
                headerKey: section.headerKey,
                panelKey: section.panelKey,
                rows: matchedRows
            )
        }
    }

    var body: some View {
        // linkpoint-theme-opt-out: root navigation host with NavigationPath
        NavigationStack(path: $navigationPath) {
            ScrollViewReader { proxy in
                List {
                    if filteredSections.isEmpty {
                        ContentUnavailableView.search(text: searchQuery)
                            .accessibilityIdentifier("settings_hub_search_empty")
                    } else {
                        ForEach(filteredSections) { section in
                            settingsHubSection(section)
                        }
                    }
                }
                .linkpointFormSurface()
                .searchable(text: $searchQuery, prompt: L10n.Common.search.key)
                .onAppear {
                    powerStatus = currentIOSBackgroundPowerStatus()
                    consumeScrollTargetIfNeeded(using: proxy)
                }
                .onChange(of: socialChatStore.pendingSettingsScrollTarget.pendingKey) { _, _ in
                    consumeScrollTargetIfNeeded(using: proxy)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if NotificationsConnectionSettingsPolicy.shouldRefreshPowerStatus(
                        sceneBecameActive: newPhase == .active
                    ) {
                        powerStatus = currentIOSBackgroundPowerStatus()
                    }
                }
            }
            .navigationTitle(L10n.Screen.settings.key)
            .navigationBarTitleDisplayMode(.inline)
            .linkpointScreenSurface()
            .toolbar {
                if SheetChromeModifier.shouldShowDismissButton(
                    override: nil,
                    environment: sheetPresentationContext
                ) {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Shell.Common.done.key) { dismiss() }
                            .accessibilityIdentifier("settings_hub_done_button")
                    }
                }
            }
            .navigationDestination(for: SettingsDestination.self) { destination in
                destinationView(for: destination)
            }
        }
        .accessibilityIdentifier("unified_settings_hub_view")
    }

    @ViewBuilder
    private func settingsHubSection(
        _ section: SettingsSectionDescriptor
    ) -> some View {
        let expanded =
            SettingsHubSectionCollapsePolicy.isExpanded(
                section.id,
                collapsedSectionIds: collapsedSectionIds,
                isSearching: isSearchingSettings
            )
        if let panelKey = section.panelKey {
            Section {
                if expanded {
                    settingsSectionRows(section)
                }
            } header: {
                settingsSectionHeader(
                    section, expanded: expanded
                )
            }
            .id(panelKey.rawValue)
            .accessibilityIdentifier(panelKey.rawValue)
        } else {
            Section {
                if expanded {
                    settingsSectionRows(section)
                }
            } header: {
                settingsSectionHeader(
                    section, expanded: expanded
                )
            }
        }
    }

    @ViewBuilder
    private func settingsSectionRows(
        _ section: SettingsSectionDescriptor
    ) -> some View {
        ForEach(section.rows) { row in
            settingsRow(
                title: row.title,
                subtitle: row.subtitle,
                systemImage: row.systemImage,
                role: row.role,
                destination: row.destination,
                accessibilityId: row.accessibilityId
            )
        }
    }

    private func settingsSectionHeader(
        _ section: SettingsSectionDescriptor,
        expanded: Bool
    ) -> some View {
        Button {
            guard !isSearchingSettings else { return }
            collapsedSectionIds =
                SettingsHubSectionCollapsePolicy.toggled(
                    section.id, in: collapsedSectionIds
                )
        } label: {
            HStack(spacing: 8) {
                Text(section.headerKey.key)
                Spacer()
                Image(
                    systemName: expanded
                        ? "chevron.up" : "chevron.down"
                )
                .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.linkpointFocusableRectangle)
        .accessibilityValue(
            expanded
                ? L10n.Shell.Accessibility.stateExpanded
                .localized(in: locale)
                : L10n.Shell.Accessibility.stateCollapsed
                .localized(in: locale)
        )
        .accessibilityIdentifier(
            "settings_section_toggle_" + section.id
        )
    }

    private func consumeScrollTargetIfNeeded(using proxy: ScrollViewProxy) {
        guard let panel = socialChatStore.consumePendingSettingsScrollTarget() else { return }
        collapsedSectionIds =
            SettingsHubSectionCollapsePolicy.expanding(
                panel.rawValue, in: collapsedSectionIds
            )
        withAnimation {
            proxy.scrollTo(panel.rawValue, anchor: .top)
        }
    }

    private func accentColor(for role: SettingsSectionRole) -> Color {
        let token = NotificationsConnectionSettingsPolicy.sectionAccent(
            role: role,
            family: .all
        )
        switch token {
        case .primary: return theme.scheme.primary.color
        case .secondary: return theme.scheme.secondary.color
        case .tertiary: return theme.scheme.tertiary.color
        case .info: return theme.extra.info.color
        case .ok: return theme.extra.ok.color
        case .warn: return theme.extra.warn.color
        }
    }

    private func settingsRow(
        title: String,
        subtitle: String,
        systemImage: String,
        role: SettingsSectionRole,
        destination: SettingsDestination,
        accessibilityId: String? = nil
    ) -> some View {
        NavigationLink(value: destination) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .frame(width: 24)
                    .foregroundStyle(accentColor(for: role))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier(accessibilityId ?? "settings_destination_\(destination.rawValue)")
    }

    @ViewBuilder
    private func destinationView(for destination: SettingsDestination) -> some View {
        switch destination {
        case .appearance:
            AppearanceView(embeddedInNavigationStack: true)
        case .dockedLayout:
            DockedLayoutSettingsView()
        case .language:
            LanguageSettingsView(embeddedInNavigationStack: true)
        case .accessibility:
            AccessibilitySettingsView(embeddedInNavigationStack: true)
        case .notifications:
            NotificationsSettingsView(embeddedInNavigationStack: true)
        case .connectionBackground:
            ConnectionBackgroundSettingsView(embeddedInNavigationStack: true)
        case .graphics:
            GraphicsSettingsView(embeddedInNavigationStack: true)
        case .quickPrefs:
            QuickPrefsView(embeddedInNavigationStack: true)
        case .assetStreaming:
            AssetStreamingView(embeddedInNavigationStack: true)
        case .controls:
            WorldInputSettingsView(
                controller: renderingSettingsStore.worldInputController,
                onChange: { next in
                    _ = renderingSettingsStore.applyWorldInputConfig(next)
                },
                onControlStyleChange: { next in
                    renderingSettingsStore.setMovementControlStyle(next)
                }
            )
        case .sound:
            SoundSettingsView(embeddedInNavigationStack: true)
        case .voiceModeration:
            VoiceModerationView(embeddedInNavigationStack: true)
        case .privacy:
            RecordingConsentView(embeddedInNavigationStack: true)
        case .paymentSecurity:
            BiometricPaymentSettingsView(embeddedInNavigationStack: true)
        case .spendGuardrails:
            LindenSpendGuardrailsSettingsView(embeddedInNavigationStack: true)
        case .messageRules:
            OmnifilterSettingsView(embeddedInNavigationStack: true)
        case .chatAutoReplace:
            ChatAutoReplaceSettingsView(embeddedInNavigationStack: true)
        case .savedAccounts:
            SavedAccountsSheet(embeddedInNavigationStack: true)
        case .presence:
            PresenceSettingsView(
                config: socialChatStore.presenceConfig,
                chatTypingPreferences: socialChatStore.chatTypingPreferences,
                embeddedInNavigationStack: true
            )
        case .cache:
            CacheSettingsView(embeddedInNavigationStack: true)
        case .diagnostics:
            DiagnosticsSummaryView(
                regionName: session.regionName ?? "",
                embeddedInNavigationStack: true
            )
        case .bugReports:
            BugReportsView(
                embeddedInNavigationStack: true,
                arcSummaryProvider: {
                    renderingSettingsStore
                        .diagnosticsArcSummary()
                }
            )
        case .helpAndAbout:
            HelpAndAboutView(
                regionName: session.regionName ?? "",
                embeddedInNavigationStack: true
            )
        case .updates:
            UpdateSettingsView(
                controller: lifecycleStore.updates,
                embeddedInNavigationStack: true
            )
        case .developerSettings:
            DeveloperSettingsView(embeddedInNavigationStack: true)
        case .backupAndRestore:
            SettingsBackupView(embeddedInNavigationStack: true)
        }
    }
}

struct DockedSessionHost: View {
    let session: ConnectedSession
    @State private var window: DockedSessionWindow
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(ShellCommandRouter.self) private var shellCommandRouter
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    let groupTargetTrigger: Int

    init(session: ConnectedSession, layoutPackKey: String, groupTargetTrigger: Int = 0) {
        self.session = session
        self.groupTargetTrigger = groupTargetTrigger
        // The window is built once per host identity. The
        // viewport here is provisional (iPhone 14 logical
        // points): `DockedSessionView`'s `.task(id: proxy.size)`
        // adopts the real post-safe-area viewport on first
        // layout, panels preserved (D-O2-IOS-8).
        let ref = DockedWindowRef()
        let window = DockedSessionWindow(
            initialState: DockedSessionWindow.loadLayoutState(
                packKey: layoutPackKey,
                viewport: DockedViewportDefaults.initialViewport
            ),
            panelBuilders: Self.panelBuilders(
                session: session,
                onOpenGraphicsSettings: { ref.window?.raisePanel("settings") },
                onOpenVoiceControls: { ref.window?.raisePanel("voice") },
                onOpenAreaSearch: {
                    let route = SplitCockpitHeaderPolicy.areaSearchRoute(
                        cockpitDocked: true,
                        hasPaneOpener: ref.window != nil
                    )
                    switch route {
                    case .dockedPane:
                        ref.window?.raisePanel("area_search")
                    case .moreDestination:
                        ref.window?.raisePanel("area_search")
                    }
                },
                onOpenInventory: { ref.window?.raisePanel("inventory") }
            ),
            onStateChange: {
                DockedSessionWindow.saveLayoutState($0)
            },
            onRaiseGroups: { ref.window?.raisePanel("groups") }
        )
        ref.window = window
        _window = State(initialValue: window)
    }

    var body: some View {
        VStack(spacing: 0) {
            if parcelAudioPlayer.playbackState.isPlayingOrLoading {
                HStack {
                    Spacer(minLength: 0)
                    ParcelAudioHudControl(style: .chip, activeStreamOnly: true)
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }
            if !lifecycleStore.viewerNotices.isEmpty {
                ViewerNoticeBannerView(
                    onRetry: { _ in lifecycleStore.retryViewerNotice() },
                    onAcknowledgeToLogin: { _ in lifecycleStore.logout() },
                    onViewInventory: { _ in window.raisePanel("inventory") }
                )
                .padding(.horizontal)
                .padding(.top, 8)
            }
            DockedSessionView(window: window)
        }
        .linkpointScreenSurface()
        .onChange(of: renderingSettingsStore.appearanceLayoutKey) { _, key in
            // O5: the one handler (D-O5-5) — every pack change
            // (Appearance sheet tile, header quick-switcher)
            // flows through bridge.setLayout, which publishes
            // appearanceLayoutKey; the live docked window
            // follows by switching packs (the geometry half),
            // while the theme re-resolves from the same key.
            // switchPack no-ops when the key is already
            // current, so this cannot loop. The tabbed window
            // has no host, so the same tap is theme-only there
            // (V-O5-10); the login window never builds a host
            // (D-O5-11).
            if key != window.state.packKey {
                _ = window.switchPack(key)
            }
        }
        .onChange(of: socialChatStore.imTargetPartner?.id) { _, targetId in
            if targetId != nil {
                window.raisePanel("chat.im")
            }
        }
        .onChange(of: groupTargetTrigger) { _, _ in
            window.raiseGroups()
        }
        .onChange(of: socialChatStore.imTarget) { _, target in
            if target != nil {
                window.chatMode = .im
                window.raisePanel("chat")
            }
        }
        .onChange(of: socialChatStore.openSettingsRequestCount) { _, _ in
            window.raisePanel("settings")
        }
        .onChange(of: shellCommandRouter.sequence) { _, _ in
            guard let command = shellCommandRouter.lastCommand else { return }
            switch command {
            case .openSettings:
                window.raisePanel("settings")
            case .openLocalChat:
                #if !os(macOS)
                    window.chatMode = .local
                    window.raisePanel("chat")
                #endif
            case .openInventory:
                #if !os(macOS)
                    window.raisePanel("inventory")
                #endif
            case .openWorldMap:
                #if !os(macOS)
                    window.raisePanel("map")
                #endif
            case .openBuildStudio:
                #if !os(macOS)
                    window.raisePanel("material_editor")
                #endif
            case .toggleHud:
                window.toggleZen()
            case .openDiagnostics:
                window.raisePanel("diagnostics")
            case .openParcelInfo:
                window.raisePanel("parcel")
            case .openNearbyObjects:
                window.raisePanel("objects")
            case .openPeople:
                window.raisePanel("people")
            case .openGroups:
                window.raiseGroups()
            case .openRadar:
                window.raisePanel("radar")
            case .openOutfits:
                window.raisePanel("outfits")
            case .openAppearance:
                window.raisePanel("settings")
            case .openAnimationOverrider:
                window.raisePanel("animation_override")
            case .captureSnapshot,
                 .toggleWornHuds,
                 .sitOnGround,
                 .standUp,
                 .cycleCameraMode,
                 .setCameraMode,
                 .snapCamera,
                 .resetCamera:
                break
            }
        }
    }

    /// The builders map (the `Main.kt:2892` step, iOS form):
    /// every panel in `LpLayoutModel.registry` (33 panels) plus
    /// `"chat.im"` and `"people"` (35 builders total), handed to the
    /// adapter to build lazily on first open and cache — never rebuilt
    /// (D-O2-9 carried). Each builder reads its scoped `@Observable`
    /// domain stores (or `@EnvironmentObject` stores) from the
    /// SwiftUI environment injected by `LinkpointApp`.
    static func panelBuilders(
        session: ConnectedSession,
        onOpenGraphicsSettings: @escaping () -> Void = {},
        onOpenVoiceControls: (() -> Void)? = nil,
        onOpenAreaSearch: (() -> Void)? = nil,
        onOpenInventory: (() -> Void)? = nil
    ) -> [String: DockedPanelBuilder] {
        [
            "world_3d": DockedPanelBuilder(ownsNavigationStack: false) {
                AnyView(
                    KeyedWorldViewportHost(
                        onOpenGraphicsSettings: onOpenGraphicsSettings,
                        onOpenVoiceControls: onOpenVoiceControls,
                        onOpenAreaSearch: onOpenAreaSearch
                    )
                    .linkpointScreenSurface()
                )
            },
            "radar": DockedPanelBuilder(ownsNavigationStack: false) {
                AnyView(RadarScreenView().linkpointScreenSurface())
            },
            "map": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(MapTabView().linkpointScreenSurface())
            },
            "teleport": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedTeleportPanelHost(session: session).linkpointScreenSurface())
            },
            "parcel": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(ParcelInfoView().linkpointScreenSurface())
            },
            "region_estate": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedRegionEstatePanelHost(session: session).linkpointScreenSurface())
            },
            "objects": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedObjectsPanelHost().linkpointScreenSurface())
            },
            "chat": DockedPanelBuilder(ownsNavigationStack: false) {
                AnyView(ChatScreenView().linkpointScreenSurface())
            },
            "chat.im": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(MessagesView().linkpointScreenSurface())
            },
            "people": DockedPanelBuilder(ownsNavigationStack: false) {
                AnyView(FriendsScreenView().linkpointScreenSurface())
            },
            "friends": DockedPanelBuilder(ownsNavigationStack: false) {
                AnyView(FriendsScreenView().linkpointScreenSurface())
            },
            "groups": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(GroupChatView().linkpointScreenSurface())
            },
            "notices": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedNoticesPanelHost(onViewInventory: onOpenInventory.map { open in { _ in open() } }).linkpointScreenSurface())
            },
            "mute_list": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(MuteAndBlacklistView(initialTab: .muted).linkpointScreenSurface())
            },
            "inventory": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(InventoryView().linkpointScreenSurface())
            },
            "outfits": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(OutfitsView().linkpointScreenSurface())
            },
            "profile": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedResidentProfilePanelHost(session: session).linkpointScreenSurface())
            },
            "transactions": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(BalanceAndPaymentsView().linkpointScreenSurface())
            },
            "search": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(GridSearchView().linkpointScreenSurface())
            },
            "settings": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(UnifiedSettingsHubView(session: session).linkpointScreenSurface())
            },
            "cache": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(CacheSettingsView().linkpointScreenSurface())
            },
            "diagnostics": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DiagnosticsSummaryView(regionName: session.regionName ?? "").linkpointScreenSurface())
            },
            "offline_grid": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(LocalRegionView().linkpointScreenSurface())
            },
            "grid_console": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedGridConsolePanelHost(session: session).linkpointScreenSurface())
            },
            "area_search": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedAreaSearchPanelHost().linkpointScreenSurface())
            },
            "blacklist": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(MuteAndBlacklistView(initialTab: .blacklist).linkpointScreenSurface())
            },
            "animation_override": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedClientAoPanelHost().linkpointScreenSurface())
            },
            "poser": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedPoserPanelHost().linkpointScreenSurface())
            },
            "photo_tools": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedPhotoToolsPanelHost().linkpointScreenSurface())
            },
            "material_editor": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(DockedMaterialEditorPanelHost().linkpointScreenSurface())
            },
            "automation": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(MacroConsoleView().linkpointScreenSurface())
            },
            "text_mode": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(TextModeView().linkpointScreenSurface())
            },
            "camera": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(CameraView().linkpointScreenSurface())
            },
            "voice": DockedPanelBuilder(ownsNavigationStack: true) {
                AnyView(VoiceMixerView().linkpointScreenSurface())
            },
            "offers": DockedPanelBuilder(ownsNavigationStack: false) {
                AnyView(PendingOffersBannerView().linkpointScreenSurface())
            },
            "asset_upload": DockedPanelBuilder(
                ownsNavigationStack: true,
                hasCloseToolbarItem: true
            ) {
                AnyView(AssetUploadView().linkpointScreenSurface())
            },
        ]
    }
}

/// Wrapper that keys `WorldViewportHostView` by `renderingSettingsStore.renderBackend`
/// inside static panel-builder closures (`DockedSessionHost`).
private struct KeyedWorldViewportHost: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    var onOpenGraphicsSettings: () -> Void = {}
    var onOpenVoiceControls: (() -> Void)?
    var onOpenAreaSearch: (() -> Void)?

    var body: some View {
        WorldViewportHostView(
            onOpenGraphicsSettings: onOpenGraphicsSettings,
            onOpenVoiceControls: onOpenVoiceControls,
            onOpenAreaSearch: onOpenAreaSearch
        )
        .id(renderingSettingsStore.renderBackend)
    }
}

/// Shared destination router for all `SessionToolSheet` modals presented from
/// `SessionShellContainer` and `SessionToolHubSheetView`.
private struct SessionToolSheetDestinationView: View {
    let tool: SessionToolSheet
    let session: ConnectedSession
    var embeddedInNavigationStack: Bool = false

    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter

    var body: some View {
        switch tool {
        case .macroConsole:
            MacroConsoleView(embeddedInNavigationStack: embeddedInNavigationStack)
        case .textMode:
            TextModeView()
                .environment(navigationCoordinator)
        case .gestures:
            GesturesView()
        case .quickPrefs:
            QuickPrefsView()
        case .minimap:
            MapTabView()
                .environment(navigationCoordinator)
        case .camera:
            CameraView(embeddedInNavigationStack: embeddedInNavigationStack)
        case .director:
            DirectorView(embeddedInNavigationStack: embeddedInNavigationStack)
        case .lodSettings:
            LodSettingsView()
        case .voiceMixer:
            VoiceMixerView()
        case .voiceModeration:
            VoiceModerationView()
        case .soundSettings:
            SoundSettingsView()
        case .privacy:
            RecordingConsentView()
        case .motionSmoothing:
            MotionInterpolationView()
        case .language:
            LanguageSettingsView()
        case .accessibility:
            AccessibilitySettingsView()
        case .controls:
            WorldInputSettingsView(
                controller: renderingSettingsStore.worldInputController,
                onChange: { next in
                    _ = renderingSettingsStore.applyWorldInputConfig(next)
                },
                onControlStyleChange: { next in
                    renderingSettingsStore.setMovementControlStyle(next)
                }
            )
            .linkpointSheetChrome(
                title: L10n.Shell.Connected.controls,
                embeddedInNavigationStack: embeddedInNavigationStack,
                showsDismissButton: false
            )
        case .clientAo:
            ClientAoSettingsView(
                store: clientAoStore,
                adapter: clientAoAdapter,
                embeddedInNavigationStack: embeddedInNavigationStack
            )
        case .shadowDetail:
            SpotShadowView()
        case .graphicsSettings:
            GraphicsSettingsView()
        case .glow:
            GlowSettingsView()
        case .assetStreaming:
            AssetStreamingView()
        case .cache:
            CacheSettingsView()
        case .omnifilter:
            OmnifilterSettingsView()
        case .bugReports:
            BugReportsView(
                arcSummaryProvider: {
                    renderingSettingsStore
                        .diagnosticsArcSummary()
                }
            )
        case .diagnostics:
            DiagnosticsSummaryView(regionName: session.regionName ?? "")
        case .helpAndAbout:
            HelpAndAboutView(regionName: session.regionName ?? "")
        case .localRegion:
            LocalRegionView()
        case .dockedLayout:
            DockedLayoutSettingsView()
                .linkpointSheetChrome(
                    title: L10n.Shell.Connected.dockedLayout,
                    embeddedInNavigationStack: embeddedInNavigationStack,
                    showsDismissButton: false
                )
        case .appearance:
            AppearanceView()
        case .updates:
            UpdateSettingsView(controller: lifecycleStore.updates)
        case .balance:
            BalanceAndPaymentsView()
        case .spendGuardrails:
            LindenSpendGuardrailsSettingsView(embeddedInNavigationStack: embeddedInNavigationStack)
        case .groups:
            GroupChatView()
        case .savedAccounts:
            SavedAccountsSheet()
        case .chatLogs:
            ChatLogHistoryView(embeddedInNavigationStack: embeddedInNavigationStack)
        case .notifications:
            NotificationCenterSheetView()
        case .inventory:
            InventoryView()
        case .outfits:
            OutfitsView()
        case .avatarHealth:
            AvatarHealthSheetView()
        case .assetUpload:
            AssetUploadView()
        case .presenceSettings:
            PresenceSettingsView(
                config: socialChatStore.presenceConfig,
                chatTypingPreferences: socialChatStore.chatTypingPreferences
            )
        case .backgroundSession:
            BackgroundSessionSettingsView()
        case .developerSettings:
            DeveloperSettingsView()
        case .calendarComposer:
            CalendarEventComposerView()
        case .contacts:
            ContactsView()
        case .parcelInfo:
            ParcelInfoView()
        case .experiences:
            ExperiencesHubView()
        case .regionEstate:
            RegionEstateView()
        case .areaSearch:
            DockedAreaSearchPanelHost(showCloseButton: true)
        case .objects:
            DockedObjectsPanelHost(showCloseButton: true)
        case .blocked:
            MuteAndBlacklistView(initialTab: .muted, showsDoneButton: true)
        case .mcpAgent:
            McpControlCenterView(embeddedInNavigationStack: embeddedInNavigationStack)
        case .marketplaceListings:
            MarketplaceListingsSheetView(embeddedInNavigationStack: embeddedInNavigationStack)
        case .scriptDebugConsole:
            ScriptDebugConsoleView(embeddedInNavigationStack: embeddedInNavigationStack)
        case .scriptInfo:
            ScriptInfoView(embeddedInNavigationStack: embeddedInNavigationStack)
        }
    }
}

/// Observes UIKit keyboard show/hide notifications to update `isKeyboardVisible`
/// on narrow screens without referencing UIKit symbols on non-UIKit builds.
private struct KeyboardVisibilityObserverModifier: ViewModifier {
    @Binding var isKeyboardVisible: Bool

    func body(content: Content) -> some View {
        #if canImport(UIKit)
            content
                .onReceive(
                    NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)
                ) { _ in
                    isKeyboardVisible = AppContentDispatcher.nextKeyboardVisibility(
                        current: isKeyboardVisible,
                        event: .willShow
                    )
                }
                .onReceive(
                    NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)
                ) { _ in
                    isKeyboardVisible = AppContentDispatcher.nextKeyboardVisibility(
                        current: isKeyboardVisible,
                        event: .willHide
                    )
                }
        #else
            content
        #endif
    }
}

/// Primary connected iOS session host: mounts `AppContentDispatcherView`
/// inside the six-tab shell (`Chat`, `People`, `Radar`, `Map`, `World`,
/// `More`), populates `AppContentShellInputs` and `MoreMountInputs` from
/// `SessionBridge` and `ConnectedSession`, routes every `MoreScreen` tap
/// to a live iOS view or grouped settings hub via `SessionModalCoordinator`,
/// and preserves all root session lifecycle hooks and prompts.
struct SessionShellHost: View {
    let session: ConnectedSession
    var groupTargetTrigger: Int = 0
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(SessionModalCoordinator.self) private var modalCoordinator
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @Environment(ShellCommandRouter.self) private var shellCommandRouter
    @Environment(ParcelAudioPlayerController.self) private var parcelAudioPlayer
    @Environment(\.locale) private var locale

    @State private var selectedTab: DesignPackTab = .chat
    @State private var isKeyboardVisible = false
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private var gridLabel: String {
        SessionBridge.grids.first { $0.key == lifecycleStore.lastGridKey }?.label ?? lifecycleStore.lastGridKey
    }

    private var currentPresenceStatus: MorePresenceStatus {
        switch socialChatStore.presenceConfig.status {
        case .online: return .online
        case .away: return .away
        case .busy: return .busy
        }
    }

    private func bridgePresenceStatus(from status: MorePresenceStatus) -> PresenceStatus {
        switch status {
        case .online: return .online
        case .away: return .away
        case .busy: return .busy
        }
    }

    private var shellInputs: AppContentShellInputs {
        AppContentShellInputs(
            title: AppContentDispatcher.headerTitle(regionName: session.regionName),
            subtitle: session.displayName,
            balance: AppContentDispatcher.formattedBalance(commerceInventoryStore.lindenBalance),
            canGoBack: navigationCoordinator.teleportHistory.canGoBack,
            canGoForward: navigationCoordinator.teleportHistory.canGoForward,
            savedAccountCount: lifecycleStore.savedProfiles.count,
            accountLabel: session.displayName,
            gridLabel: gridLabel,
            isKeyboardVisible: isKeyboardVisible,
            onOpenBalance: {
                commerceInventoryStore.refreshLindenBalance()
                modalCoordinator.present(.tool(.balance))
            },
            onOpenMyProfile: {
                modalCoordinator.openMyProfile(
                    using: socialChatStore,
                    selfId: lifecycleStore.selfId,
                    displayName: lifecycleStore.signedInDisplayName
                )
            },
            onOpenAppearance: {
                modalCoordinator.present(.tool(.appearance))
            },
            onLogout: {
                pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                    .logout,
                    cancelLabel: L10n.Common.cancel.localized(in: locale)
                ) {
                    lifecycleStore.logout()
                }
            },
            onSelectPresence: { status in
                socialChatStore.setPresenceStatus(bridgePresenceStatus(from: status))
            },
            onTeleportBack: { navigationCoordinator.teleportBack() },
            onTeleportForward: { navigationCoordinator.teleportForward() },
            onOpenAltSwitcher: {
                modalCoordinator.transition(to: .tool(.savedAccounts))
            },
            onOpenPresenceSettings: {
                modalCoordinator.transition(to: .tool(.presenceSettings))
            }
        )
    }

    private var moreInputs: MoreMountInputs {
        MoreMountInputs(
            accountLabel: session.displayName,
            presenceStatus: currentPresenceStatus,
            onOpenProfile: {
                modalCoordinator.openMyProfile(
                    using: socialChatStore,
                    selfId: lifecycleStore.selfId,
                    displayName: lifecycleStore.signedInDisplayName
                )
            },
            onOpenScreen: handleMoreScreen,
            onOpenSettingsDestination: { destinationId in
                modalCoordinator.presentSettings(destinationId: destinationId)
            },
            onOpenMcpAgent: {
                modalCoordinator.present(.tool(.mcpAgent))
            }
        )
    }

    private var radarYawDegrees: CGFloat {
        CGFloat(-Double(renderingSettingsStore.movementBodyYaw) * 180.0 / .pi)
    }

    private var radarInputs: RadarMountInputs {
        RadarMountInputs(
            yawDegrees: radarYawDegrees,
            selfPoint: CGPoint(x: 0.5, y: 0.5),
            showMapBackdrop: false
        )
    }

    @State private var isWorldZenMode = false

    var body: some View {
        VStack(spacing: 0) {
            if selectedTab != .world, parcelAudioPlayer.playbackState.isPlayingOrLoading {
                HStack {
                    Spacer(minLength: 0)
                    ParcelAudioHudControl(style: .chip, activeStreamOnly: true)
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }
            AppContentDispatcherView(
                layout: renderingSettingsStore.appearanceTheme.layout,
                radar: radarInputs,
                more: moreInputs,
                shell: shellInputs,
                initialTab: .chat,
                selectedTab: $selectedTab,
                isZenMode: $isWorldZenMode,
                worldContent: { AnyView(worldTabView) }
            )
        }
        .background {
            WorldKeyCommandHostView(focusController: renderingSettingsStore.worldInputFocusController)
                .frame(width: 0, height: 0)
        }
        .onAppear {
            AutoBugReporter.shared.noteCurrentScreen(
                "tab:\(String(describing: selectedTab))"
            )
        }
        .onChange(of: selectedTab) { _, tab in
            AutoBugReporter.shared.noteCurrentScreen(
                "tab:\(String(describing: tab))"
            )
        }
        .onChange(of: isWorldZenMode, initial: true) { _, isZen in
            lifecycleStore.setZenMode(isZen)
        }
        .onChange(of: groupTargetTrigger) { _, _ in
            selectedTab = .people
        }
        .onChange(of: socialChatStore.openSettingsRequestCount) { _, _ in
            selectedTab = .more
            modalCoordinator.present(.hub(.settings))
        }
        .onChange(of: shellCommandRouter.sequence) { _, _ in
            guard let command = shellCommandRouter.lastCommand else { return }
            switch command {
            case .openSettings:
                modalCoordinator.present(.hub(.settings))
            case .openLocalChat:
                #if !os(macOS)
                    selectedTab = .chat
                #endif
            case .openInventory:
                #if !os(macOS)
                    modalCoordinator.present(.tool(.inventory))
                #endif
            case .openWorldMap:
                #if !os(macOS)
                    selectedTab = .map
                #endif
            case .openBuildStudio:
                #if !os(macOS)
                    modalCoordinator.present(.tool(.objects))
                #endif
            case .toggleHud:
                isWorldZenMode.toggle()
                renderingSettingsStore.worldInputController.onAction?(.toggleHud)
            case .openDiagnostics:
                modalCoordinator.present(.hub(.diagnostics))
            case .openParcelInfo:
                modalCoordinator.present(.tool(.parcelInfo))
            case .openNearbyObjects:
                modalCoordinator.present(.tool(.objects))
            case .openPeople:
                selectedTab = .people
            case .openGroups:
                modalCoordinator.present(.tool(.groups))
            case .openRadar:
                selectedTab = .radar
            case .openOutfits:
                modalCoordinator.present(.outfits)
            case .openAppearance:
                modalCoordinator.present(.tool(.appearance))
            case .openAnimationOverrider:
                modalCoordinator.present(.tool(.clientAo))
            case .captureSnapshot,
                 .toggleWornHuds,
                 .sitOnGround,
                 .standUp,
                 .cycleCameraMode,
                 .setCameraMode,
                 .snapCamera,
                 .resetCamera:
                break
            }
        }
        .onDisappear {
            isKeyboardVisible = AppContentDispatcher.nextKeyboardVisibility(
                current: isKeyboardVisible,
                event: .hostDidDisappear
            )
        }
        .modifier(KeyboardVisibilityObserverModifier(isKeyboardVisible: $isKeyboardVisible))
        .destructiveConfirmation($pendingDestructiveAction)
    }

    /// World tab content: full-bleed 3D MetalKit viewport keyed by
    /// `.id(renderingSettingsStore.renderBackend)` so switching render backends
    /// tears down the old engine and mounts the new one cleanly.
    @ViewBuilder
    private var worldTabView: some View {
        // Shared 3D world viewport host keyed by `renderingSettingsStore.renderBackend`
        // so switching between `.metal` and `.metalReduced` tears down the old
        // engine and remounts the new tier cleanly.
        WorldViewportHostView(
            onOpenGraphicsSettings: {
                modalCoordinator.present(.tool(.graphicsSettings))
            },
            onOpenVoiceControls: {
                modalCoordinator.present(.tool(.voiceMixer))
            },
            onZenModeChanged: { isZen in
                isWorldZenMode = isZen
            }
        )
        .id(renderingSettingsStore.renderBackend)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func handleMoreScreen(_ screen: MoreScreen) {
        switch screen.route {
        case .inventory:
            modalCoordinator.present(.tool(.inventory))
        case .outfits:
            modalCoordinator.present(.outfits)
        case .groups:
            selectedTab = .people
        case .gridSearch:
            modalCoordinator.present(.gridSearch)
        case .gestures:
            modalCoordinator.present(.tool(.gestures))
        case .assetUpload:
            modalCoordinator.present(.tool(.assetUpload))
        case .controls:
            modalCoordinator.present(.hub(.controls))
        case .areaSearch:
            modalCoordinator.present(.tool(.areaSearch))
        case .objects:
            modalCoordinator.present(.tool(.objects))
        case .parcel:
            modalCoordinator.present(.tool(.parcelInfo))
        case .experiences:
            modalCoordinator.present(.tool(.experiences))
        case .regionEstate:
            modalCoordinator.present(.tool(.regionEstate))
        case .sound:
            modalCoordinator.present(.tool(.soundSettings))
        case .contacts:
            modalCoordinator.present(.tool(.contacts))
        case .blocked:
            modalCoordinator.present(.tool(.blocked))
        case .calendar:
            modalCoordinator.present(.tool(.calendarComposer))
        case .marketplace:
            if case .present(let url) = MarketplacePolicy.launchDecision(
                url: commerceInventoryStore.marketplaceUrl,
                sheetPresented: {
                    if case .marketplace = modalCoordinator.activeModal { return true }
                    return false
                }()
            ) {
                modalCoordinator.present(.marketplace(url))
            }
        case .settings:
            modalCoordinator.present(.hub(.settings))
        case .diagnostics:
            modalCoordinator.present(.hub(.diagnostics))
        case .developerSettings:
            modalCoordinator.present(.tool(.developerSettings))
        case .unavailable(let unavailableScreen):
            modalCoordinator.present(.unavailable(.forScreen(unavailableScreen)))
        }
    }
}

/// Grouped live-tool hub sheet presented from `MoreHubView`.
/// Pushes each live child tool onto the hub's `NavigationStack`
/// rather than presenting nested modal sheets.
private struct SessionToolHubSheetView: View {
    let hub: SessionHubSheet
    let session: ConnectedSession

    @Environment(SessionModalCoordinator.self) private var modalCoordinator
    @Environment(ScriptDebugStore.self) private var scriptDebugStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    private struct ToolRow: Identifiable {
        let title: L10nKey
        let subtitle: L10nKey
        let systemImage: String
        let tool: SessionToolSheet
        var accessibilityId: String?

        var id: String { tool.id }
    }

    private struct ToolSection: Identifiable {
        let title: L10nKey
        let rows: [ToolRow]

        var id: String { title.rawValue }
    }

    private var navigationTitle: L10nKey {
        switch hub {
        case .settings: return L10n.Shell.Typed.ToolHub.settings
        case .controls: return L10n.Shell.Typed.ToolHub.controlsAndCamera
        case .diagnostics: return L10n.Shell.Typed.ToolHub.diagnosticsAndTools
        }
    }

    private var sections: [ToolSection] {
        switch hub {
        case .settings:
            // Routed directly to `UnifiedSettingsHubView` in `SessionShellContainer.modalView(for:)`.
            return []
        case .controls:
            return [
                ToolSection(title: L10n.Shell.Typed.ToolHub.controlsAndCamera, rows: [
                    ToolRow(title: L10n.Shell.Typed.ToolHub.cameraTitle, subtitle: L10n.Shell.Typed.ToolHub.cameraSubtitle, systemImage: "camera.fill", tool: .camera),
                    ToolRow(title: L10n.Shell.Typed.ToolHub.directorTitle, subtitle: L10n.Shell.Typed.ToolHub.directorSubtitle, systemImage: "film", tool: .director),
                    ToolRow(title: L10n.Shell.Typed.ToolHub.aoTitle, subtitle: L10n.Shell.Typed.ToolHub.aoSubtitle, systemImage: "figure.walk", tool: .clientAo),
                ]),
            ]
        case .diagnostics:
            return [
                ToolSection(title: L10n.Shell.Typed.ToolHub.logsAndAutomation, rows: [
                    ToolRow(title: L10n.Shell.Typed.ToolHub.scriptDebugTitle, subtitle: L10n.Shell.Typed.ToolHub.scriptDebugSubtitle, systemImage: "ladybug.fill", tool: .scriptDebugConsole, accessibilityId: "more_item_script_debug_console"),
                    ToolRow(title: L10n.Shell.Typed.ToolHub.scriptInfoTitle, subtitle: L10n.Shell.Typed.ToolHub.scriptInfoSubtitle, systemImage: "memorychip", tool: .scriptInfo, accessibilityId: "more_item_script_info"),
                    ToolRow(title: L10n.Shell.Typed.ToolHub.chatLogsTitle, subtitle: L10n.Shell.Typed.ToolHub.chatLogsSubtitle, systemImage: "text.bubble", tool: .chatLogs),
                    ToolRow(title: L10n.Shell.Typed.ToolHub.automationTitle, subtitle: L10n.Shell.Typed.ToolHub.automationSubtitle, systemImage: "terminal.fill", tool: .macroConsole),
                    ToolRow(title: L10n.Shell.Typed.ToolHub.mcpAgentTitle, subtitle: L10n.Shell.Typed.ToolHub.mcpAgentSubtitle, systemImage: "cpu", tool: .mcpAgent, accessibilityId: "more_item_mcp_agent"),
                ]),
            ]
        }
    }

    var body: some View {
        List {
            ForEach(sections) { section in
                Section(section.title.key) {
                    ForEach(section.rows) { row in
                        NavigationLink(value: row.tool) {
                            HStack(spacing: 12) {
                                Image(systemName: row.systemImage)
                                    .frame(width: 24)
                                    .foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.title.key)
                                        .foregroundStyle(.primary)
                                    Text(row.subtitle.key)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if row.tool == .scriptDebugConsole,
                                   scriptDebugStore.unreadErrorCount > 0 {
                                    Spacer()
                                    Text("\(scriptDebugStore.unreadErrorCount)")
                                        .linkpointMonospacedFont(.caption2)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(theme.scheme.error.color.opacity(0.18), in: Capsule())
                                        .foregroundStyle(theme.scheme.error.color)
                                        .accessibilityIdentifier("script_debug_unread_badge")
                                }
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier(row.accessibilityId ?? "settings_tool_\(row.tool.rawValue)")
                    }
                }
            }

            Section(L10n.Screen.settings.key) {
                Button {
                    modalCoordinator.transition(to: .hub(.settings))
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "gear")
                            .frame(width: 24)
                            .foregroundStyle(.tint)
                        Text(L10n.Login.openSettings.key)
                            .foregroundStyle(.primary)
                        Spacer()
                        DirectionalIcon(.chevronForward)
                            .linkpointFont(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("tool_hub_open_settings_button")
            }
        }
        .linkpointFormSurface()
        .navigationDestination(for: SessionToolSheet.self) { tool in
            SessionToolSheetDestinationView(
                tool: tool,
                session: session,
                embeddedInNavigationStack: true
            )
        }
        .linkpointSheetChrome(title: navigationTitle)
    }
}

/// Persistent notification center sheet backed by `SocialChatStore` and
/// `NotificationCenterPolicy` (Wave 2 wiring).
private struct NotificationCenterSheetView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var selectedTab: NotificationCenterPolicy.FilterTab = .all

    private var filteredItems: [NotificationRecord] {
        socialChatStore.filteredNotifications(tab: selectedTab)
    }

    private var emptyCategoryMessage: String {
        String(
            format: LocalizedStrings.resolve(
                L10nKey(rawValue: "shell_notification_center_no_notifications_in"),
                locale: locale
            ),
            locale: locale,
            selectedTab.labelKey.localized(in: locale)
        )
    }

    var body: some View {
        List {
            if !socialChatStore.supportsLiveNotificationProtocols {
                Section {
                    Label(
                        L10n.Shell.AppShell.notificationsLiveProtocolsNotice.key,
                        systemImage: "info.circle"
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                }
            }

            Section {
                Picker(L10n.Shell.AppShell.notificationsFilter.key, selection: $selectedTab) {
                    Text(NotificationCenterPolicy.FilterTab.all.labelKey.key)
                        .tag(NotificationCenterPolicy.FilterTab.all)
                    Text(NotificationCenterPolicy.FilterTab.actionable.labelKey.key)
                        .tag(NotificationCenterPolicy.FilterTab.actionable)
                    Text(NotificationCenterPolicy.FilterTab.links.labelKey.key)
                        .tag(NotificationCenterPolicy.FilterTab.links)
                    Text(NotificationCenterPolicy.FilterTab.alerts.labelKey.key)
                        .tag(NotificationCenterPolicy.FilterTab.alerts)
                }
                .pickerStyle(.segmented)

                AccessibleSwitchRow(
                    title: L10n.Shell.AppShell.doNotDisturb.localized(in: locale),
                    isOn: Binding(
                        get: { socialChatStore.notificationsDoNotDisturb },
                        set: { socialChatStore.setNotificationsDoNotDisturb($0) }
                    )
                )
            }

            Section(L10n.Shell.AppShell.notificationsCountHeader.formatted(in: locale, ["count": "\(filteredItems.count)"])) {
                if filteredItems.isEmpty {
                    Text(emptyCategoryMessage)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredItems, id: \.id) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.title)
                                    .linkpointFont(.headline)
                                Spacer()
                                Text(item.status.labelKey.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if !item.subtitle.isEmpty {
                                Text(item.subtitle)
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            if !item.body.isEmpty {
                                Text(item.body)
                                    .linkpointFont(.footnote)
                            }
                            if let rawUrl = item.url,
                               case .valid(let validUrl, _, let host) = socialChatStore.validateNotificationUrl(rawUrl) {
                                Text("\(host) — \(validUrl)")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 12) {
                                if item.status == .unread {
                                    Button(L10n.Shell.AppShell.markRead.key) {
                                        socialChatStore.markNotificationRead(id: item.id)
                                    }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 44)
                                }
                                if item.isActive {
                                    Button(L10n.Common.dismiss.key) {
                                        socialChatStore.dismissNotification(id: item.id)
                                    }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 44)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .linkpointFormSurface()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Shell.AppShell.markAllRead.key) {
                    socialChatStore.markAllNotificationsRead()
                }
                .disabled(socialChatStore.unreadNotificationCount == 0)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) { dismiss() }
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.AppShell.notificationsTitle,
            showsDismissButton: false
        )
        .accessibilityIdentifier("notification_center_sheet")
    }
}

// MARK: - Unavailable destination notice sheet

/// Explicit, accessible notice presented for unbuilt `MoreScreen`
/// destinations so no tap ever fails silently.
struct UnavailableFeatureSheetView: View {
    let notice: UnavailableFeatureNotice
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: notice.sfSymbol)
                .linkpointFont(44)
                .foregroundStyle(theme.scheme.primary.color)
                .accessibilityHidden(true)
            Text(notice.title)
                .linkpointFont(.title2)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
            if !notice.subtitle.isEmpty {
                Text(notice.subtitle)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Text(notice.message)
                .linkpointFont(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
            Button(L10n.Shell.Common.done.key) { dismiss() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 24)
                .accessibilityIdentifier("unavailable_destination_dismiss_button")
        }
        .padding(.vertical, 24)
        .linkpointSheetChrome(title: L10n.Shell.AppShell.notAvailableYetTitle)
        .accessibilityIdentifier("unavailable_destination_sheet")
    }
}

#if os(macOS)
    /// Bridges `ShellCommandRouter` detachable-window commands to SwiftUI's
    /// macOS `@Environment(\.openWindow)` action.
    private struct DesktopOpenWindowRouterModifier: ViewModifier {
        let shellCommandRouter: ShellCommandRouter
        @Environment(\.openWindow) private var openWindow

        func body(content: Content) -> some View {
            content
                .onAppear {
                    shellCommandRouter.openWindowHandler = { window in
                        if window == .inventory {
                            openWindow(id: window.id, value: UUID())
                        } else {
                            openWindow(id: window.id)
                        }
                    }
                }
                .onDisappear {
                    shellCommandRouter.openWindowHandler = nil
                }
        }
    }

    /// Expanded macOS desktop menu bar commands exposing View, World, Camera,
    /// Build, People, and Appearance menus with keyboard shortcuts and live
    /// session gating. Native macOS `Settings` owns `Cmd+,` before and during login.
    private struct LinkpointDesktopCommands: Commands {
        let hasSession: Bool
        let shellCommandRouter: ShellCommandRouter
        let voiceStore: VoiceStore
        let teleportStore: TeleportStore

        @Environment(\.openWindow) private var openWindow

        var body: some Commands {
            CommandGroup(after: .toolbar) {
                Divider()
                Button(L10n.Shell.AppShell.menuLocalChat.key) {
                    openWindow(id: LinkpointDesktopWindow.localChat.id)
                    shellCommandRouter.send(.openLocalChat)
                }
                .keyboardShortcut("1", modifiers: [.command])
                .disabled(!hasSession)

                Button(L10n.Screen.inventory.key) {
                    openWindow(id: LinkpointDesktopWindow.inventory.id, value: UUID())
                    shellCommandRouter.send(.openInventory)
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(!hasSession)

                Button(L10n.Shell.InventoryExt.newInventoryWindow.key) {
                    openWindow(id: LinkpointDesktopWindow.inventory.id, value: UUID())
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(!hasSession)

                Button(L10n.Shell.WorldMap.modeWorldMap.key) {
                    openWindow(id: LinkpointDesktopWindow.worldMap.id)
                    shellCommandRouter.send(.openWorldMap)
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!hasSession)

                Divider()

                Button(L10n.Shell.AppShell.menuHideShowHud.key) {
                    shellCommandRouter.send(.toggleHud)
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(!hasSession)

                Button(L10n.Shell.AppShell.menuHideShowWornHuds.key) {
                    shellCommandRouter.send(.toggleWornHuds)
                }
                .keyboardShortcut("h", modifiers: [.option, .shift])
                .disabled(!hasSession)

                Button(L10n.Shell.AppShell.diagnostics.key) {
                    shellCommandRouter.send(.openDiagnostics)
                }
                .keyboardShortcut("d", modifiers: [.command, .option])
                .disabled(!hasSession)
            }

            CommandMenu(L10n.Shell.AppShell.menuWorld.key) {
                Button(L10n.Shell.AppShell.teleportHome.key) {
                    teleportStore.teleportHome()
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(!hasSession)

                Button(L10n.Shell.AppShell.menuParcelInfo.key) {
                    shellCommandRouter.send(.openParcelInfo)
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(!hasSession)

                Divider()

                Button(L10n.Shell.AppShell.menuTakeSnapshot.key) {
                    shellCommandRouter.send(.captureSnapshot)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!hasSession)

                Button(L10n.Shell.TextMode.sitOnGround.key) {
                    shellCommandRouter.send(.sitOnGround)
                }
                .keyboardShortcut("g", modifiers: [.command, .option])
                .disabled(!hasSession)

                Button(L10n.Shell.AppShell.menuStandUp.key) {
                    shellCommandRouter.send(.standUp)
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(!hasSession)

                Divider()

                Button(L10n.Shell.AppShell.menuToggleVoiceMute.key) {
                    voiceStore.toggleVoiceMicrophoneMute()
                }
                .keyboardShortcut("m", modifiers: [.command, .option])
                .disabled(!hasSession)
            }

            CommandMenu(L10n.Shell.Connected.camera.key) {
                Button(L10n.Shell.AppShell.menuCycleCameraMode.key) {
                    shellCommandRouter.send(.cycleCameraMode)
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(!hasSession)

                Divider()

                Button(L10n.Shell.AppShell.menuFollowMode.key) {
                    shellCommandRouter.send(.setCameraMode(.follow))
                }
                .keyboardShortcut("1", modifiers: [.command, .option])
                .disabled(!hasSession)

                Button(L10n.Shell.AppShell.menuFreeOrbit.key) {
                    shellCommandRouter.send(.setCameraMode(.freeOrbit))
                }
                .keyboardShortcut("2", modifiers: [.command, .option])
                .disabled(!hasSession)

                Button(L10n.Shell.AppShell.menuCameraPan.key) {
                    shellCommandRouter.send(.setCameraMode(.cameraPan))
                }
                .keyboardShortcut("3", modifiers: [.command, .option])
                .disabled(!hasSession)

                Button(L10n.Shell.AppShell.menuMouselook.key) {
                    shellCommandRouter.send(.setCameraMode(.mouselook))
                }
                .keyboardShortcut("4", modifiers: [.command, .option])
                .disabled(!hasSession)

                Divider()

                Menu(L10n.Shell.AppShell.menuSnapCamera.key) {
                    ForEach(CameraSnapPreset.allCases, id: \.self) { preset in
                        Button(preset.label) {
                            shellCommandRouter.send(.snapCamera(preset))
                        }
                    }
                }
                .disabled(!hasSession)

                Button(L10n.Shell.Typed.WorldAction.resetCamera.key) {
                    shellCommandRouter.send(.resetCamera)
                }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(!hasSession)
            }

            CommandMenu(L10n.Shell.Ui.build.key) {
                Button(L10n.Shell.AppShell.menuBuildStudio.key) {
                    openWindow(id: LinkpointDesktopWindow.buildStudio.id)
                    shellCommandRouter.send(.openBuildStudio)
                }
                .keyboardShortcut("b", modifiers: [.command])
                .disabled(!hasSession)

                Button(L10n.Shell.Docked.nearbyObjects.key) {
                    shellCommandRouter.send(.openNearbyObjects)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(!hasSession)
            }

            CommandMenu(L10n.Shell.Ui.people.key) {
                Button(L10n.Shell.AppShell.menuFriendsAndPeople.key) {
                    shellCommandRouter.send(.openPeople)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(!hasSession)

                Button(L10n.Screen.groups.key) {
                    shellCommandRouter.send(.openGroups)
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!hasSession)

                Button(L10n.Screen.radar.key) {
                    shellCommandRouter.send(.openRadar)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!hasSession)
            }

            CommandMenu(L10n.Shell.AppShell.appearance.key) {
                Button(L10n.Shell.Outfits.title.key) {
                    shellCommandRouter.send(.openOutfits)
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(!hasSession)

                Button(L10n.Shell.AppShell.menuThemeAndLayout.key) {
                    shellCommandRouter.send(.openAppearance)
                }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(!hasSession)

                Button(L10n.Shell.Ui.animationOverrider.key) {
                    shellCommandRouter.send(.openAnimationOverrider)
                }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(!hasSession)
            }
        }
    }

    /// Native macOS `Settings` scene host accessible before and during a session.
    private struct DesktopSettingsSceneView: View {
        @Environment(SessionLifecycleStore.self) private var lifecycleStore

        var body: some View {
            Group {
                if let session = lifecycleStore.activeShellSession {
                    UnifiedSettingsHubView(session: session)
                } else {
                    DesktopPreSessionSettingsView()
                }
            }
            .frame(minWidth: 620, minHeight: 520)
            .linkpointScreenSurface()
        }
    }

    /// Pre-login macOS settings tabs allowing graphics, accessibility, appearance,
    /// and language configuration before connecting to a grid.
    private struct DesktopPreSessionSettingsView: View {
        var body: some View {
            TabView {
                // linkpoint-theme-opt-out: macOS Settings TabView navigation host
                NavigationStack {
                    GraphicsSettingsView(embeddedInNavigationStack: true)
                }
                .tabItem {
                    Label(L10n.Shell.AppShell.graphics.key, systemImage: "sparkles.tv")
                }

                // linkpoint-theme-opt-out: macOS Settings TabView navigation host
                NavigationStack {
                    AccessibilitySettingsView(embeddedInNavigationStack: true)
                }
                .tabItem {
                    Label(L10n.Shell.AppShell.accessibility.key, systemImage: "accessibility")
                }

                // linkpoint-theme-opt-out: macOS Settings TabView navigation host
                NavigationStack {
                    AppearanceView(embeddedInNavigationStack: true)
                }
                .tabItem {
                    Label(L10n.Shell.AppShell.appearance.key, systemImage: "paintpalette")
                }

                // linkpoint-theme-opt-out: macOS Settings TabView navigation host
                NavigationStack {
                    LanguageSettingsView(embeddedInNavigationStack: true)
                }
                .tabItem {
                    Label(L10n.Shell.AppShell.language.key, systemImage: "globe")
                }

                // linkpoint-theme-opt-out: macOS Settings TabView navigation host
                NavigationStack {
                    SettingsBackupView(embeddedInNavigationStack: true, preLoginMode: true)
                }
                .tabItem {
                    Label(
                        L10n.Shell.Backup.screenTitle.key,
                        systemImage: LinkpointIcons.System.storageCache.systemName
                    )
                }
            }
            .padding(12)
        }
    }

    /// Guards detachable secondary macOS tool windows so disconnected sessions
    /// render a clear signed-out empty state instead of stale controls.
    private struct DesktopSessionWindowGate<Content: View>: View {
        let title: String
        let systemImage: String
        @ViewBuilder let content: (ConnectedSession) -> Content

        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @Environment(\.locale) private var locale

        var body: some View {
            if let session = lifecycleStore.activeShellSession {
                content(session)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: systemImage)
                        .linkpointFont(.largeTitle)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    Text(title)
                        .linkpointFont(.title3, weight: .semibold)
                        .foregroundStyle(.primary)
                        .linkpointHeading(.h1)

                    Text(
                        L10n.Shell.AppShell.desktopWindowSignInPrompt.formatted(
                            in: locale,
                            values: ["title": title]
                        )
                    )
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
                .linkpointScreenSurface()
            }
        }
    }

    /// Detachable macOS Build Studio window hosting `BuildStudioSheetView` for
    /// the active right-clicked/selected object, or `DockedMaterialEditorPanelHost`
    /// when choosing a nearby object.
    private struct DesktopBuildStudioWindowView: View {
        @Environment(ShellCommandRouter.self) private var shellCommandRouter

        var body: some View {
            if let selection = shellCommandRouter.activeBuildStudioSelection {
                VStack(spacing: 0) {
                    HStack {
                        Text(selection.label)
                            .linkpointFont(.headline)
                            .lineLimit(1)
                            .linkpointHeading(.h1)
                        Spacer()
                        Button(L10n.Shell.AppShell.chooseObject.key) {
                            shellCommandRouter.selectBuildStudioTarget(nil)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    Divider()

                    BuildStudioSheetView(
                        target: BuildStudioTarget(
                            localId: selection.localId,
                            objectId: selection.objectId,
                            label: selection.label,
                            initialFaceIndex: selection.initialFaceIndex
                        )
                    )
                    .id(selection)
                }
            } else {
                DockedMaterialEditorPanelHost()
            }
        }
    }
#endif

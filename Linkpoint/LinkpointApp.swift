// Linkpoint for iOS — app entry point.
//
// iOS parameters honoured here (see docs/LOGIN-IOS.md for the full list):
// - Single-window: one WindowGroup only. iOS is a single-window,
//   phone/tablet form factor; there is no multi-window scene support
//   in this shell (contrast macOS, which gets its own multi-window
//   shell in Kaleaon/linkpoint-mac — never copied here).
// - Lifecycle: scenePhase is observed and handed to the session
//   bridge. The viewer session is NOT torn down on backgrounding in
//   this milestone — no UIBackgroundModes are declared, so iOS may
//   suspend the app; on return the bridge re-reads session state and
//   the login screen re-appears if the session died. Background
//   keepalive is an open follow-up, not silently assumed.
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

@main
struct LinkpointApp: App {
    @StateObject private var bridge = SessionBridge()
    /// D261 client-side AO (mirror cycle 339, fork (b)): the
    /// per-account profile store + the live session adapter.
    /// App-level so the sheet, the world view, and the login
    /// follow all share one instance.
    @StateObject private var clientAoStore = ClientAoStore()
    @StateObject private var clientAoAdapter = ClientAoSessionAdapter()
    @ObservedObject private var crtEffects = CrtEffectsPreference.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bridge)
                .environmentObject(clientAoStore)
                .environmentObject(clientAoAdapter)
                // SLurl deep links (mirror cycle 74): the app
                // opens secondlife://, sl:// and hop:// URLs
                // (CFBundleURLTypes in Info.plist). A non-SLurl
                // returns false from the bridge and is ignored.
                .onOpenURL { url in
                    _ = bridge.handleExternalSlurl(url.absoluteString)
                }
                // D261 login follow: point the AO store at the
                // signed-in account and attach the adapter on
                // connect; detach + clear back to viewer
                // defaults on logout. The store never leaks one
                // account's profile into another's sheet.
                .onChange(of: bridge.state) { _, state in
                    if case .connected = state {
                        clientAoStore.setAccount(bridge.signedInDisplayName)
                        clientAoAdapter.attach(bridge: bridge)
                    } else {
                        clientAoAdapter.detach()
                        clientAoStore.setAccount(nil)
                    }
                }
                // U-63 live switch (D-LANG-4, mirror cycle 27):
                // the app renders catalogue strings
                // (`Text` with a Localizable key,
                // `String(localized:)`) in the resolved
                // language — no restart. The Language sheet is
                // the first catalogue-rendered surface; the
                // rest of the chrome is still hardcoded
                // English literals (O-U63-5).
                .environment(\.locale, bridge.appLocale)
                // Layout packs + theme (mirror cycle 35): the
                // resolved theme for the bridge's current keys —
                // re-resolves live on every picker tap.
                .environment(\.linkpointTheme, bridge.appearanceTheme)
                // CRT host pref (mirror cycle 353, Root.kt:76,81):
                // the shared pref feeds the environment value.
                .environment(\.crtEffectsEnabled, crtEffects.isEnabled)
                // Accessibility text scale (U-74, mirror cycle
                // 43): the saved shell multiplier, published
                // for scaled surfaces to read. System (1.0)
                // leaves Dynamic Type alone; Large / Extra
                // Large scale on top of it.
                .environment(\.linkpointTextScale, bridge.accessibilitySettings.textScale.multiplier)
        }
        .onChange(of: scenePhase) { _, phase in
            bridge.scenePhaseChanged(phase)
        }
    }
}

/// Root view: login screen until a session is connected, then the
/// six-tab navigation shell (`SessionShellHost` wrapping
/// `AppContentDispatcherView`).
///
/// Docked layout (T125.4, O122.2 carried — the `Main.kt:2892`
/// step): when the `layout.docked.enabled` flag is on, the
/// connected session shows the docked session window
/// (`DockedSessionHost`) instead of the six-tab
/// `SessionShellHost`.
/// The flag is read here, in `body` — SwiftUI re-evaluates this
/// branch when the observed session state changes, i.e. at
/// login/logout, so the read is a session-window-build-time read
/// and the toggle takes effect at the next login, never
/// mid-session (D-O2-1/D-O2-2). The six-tab shell stays the
/// default when the flag is off.
struct ContentView: View {
    @EnvironmentObject private var bridge: SessionBridge

    var body: some View {
        Group {
            switch bridge.state {
            case .connected(let session):
                if DockedLayoutFlag.isEnabled() {
                    DockedSessionHost(
                        layoutPackKey: bridge.appearanceLayoutKey)
                } else {
                    SessionShellHost(session: session)
                }
            default:
                LoginView()
            }
        }
        // App Store update gate (mirror cycle 76): the throttled
        // launch check + the update alert, attached at the root so
        // it pops on the login screen as well as in session.
        .appUpdateGate(bridge.updates)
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
struct DockedSessionHost: View {
    @StateObject private var window: DockedSessionWindow
    @EnvironmentObject private var bridge: SessionBridge

    init(layoutPackKey: String) {
        // The window is built once per host identity. The
        // viewport here is provisional (iPhone 14 logical
        // points): `DockedSessionView`'s `.task(id: proxy.size)`
        // adopts the real post-safe-area viewport on first
        // layout, panels preserved (D-O2-IOS-8).
        let ref = DockedWindowRef()
        let window = DockedSessionWindow(
            initialState: DockedSessionWindow.loadLayoutState(
                packKey: layoutPackKey,
                viewport: LpViewport(widthPx: 390, heightPx: 844)),
            panelBuilders: Self.panelBuilders(),
            onStateChange: {
                DockedSessionWindow.saveLayoutState($0)
            },
            onRaiseGroups: { ref.window?.raisePanel("groups") }
        )
        ref.window = window
        _window = StateObject(wrappedValue: window)
    }

    var body: some View {
        DockedSessionView(window: window)
            .onChange(of: bridge.appearanceLayoutKey) { _, key in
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
    }

    /// The builders map (the `Main.kt:2892` step, iOS form):
    /// every panel view the shell already builds today, handed
    /// to the adapter to re-parent — never rebuilt (D-O2-9
    /// carried). Views take no constructor arguments; each reads
    /// the session bridge from the environment, which flows down
    /// from `LinkpointApp`'s `.environmentObject(bridge)`.
    ///
    /// Wired (12): world_3d (honest not-landed placeholder — the
    /// 3D view has not landed on iOS yet, M5.1 carried), chat
    /// (the in-session local-chat composer), map, offers, groups,
    /// inventory, asset_upload, settings (the T125.1 toggle pane
    /// itself), automation, text_mode, camera, voice.
    ///
    /// Deliberately unwired: chat.im — iOS has no Messages view
    /// yet, so the adapter shows its honest not-available label,
    /// the trunk's Basic-mode shape (chat.im has no builder
    /// there either). Every other unwired tab id has no iOS view
    /// yet and rides the MORE · LEGACY list until its O4
    /// migration; the adapter's guarded-builder placeholder
    /// (D-O2-IOS-7) covers any panel raised before then.
    /// Poser / PhotoTools are NOT wired: their files are staged
    /// untracked pieces, not in the tree — referencing them
    /// would break the Xcode build.
    private static func panelBuilders() -> [String: () -> AnyView] {
        [
            "world_3d": {
                AnyView(
                    Text("The 3D world view lands in a later milestone — this cycle is the login milestone.")
                        .accessibilityLabel("3D world view not available yet"))
            },
            "chat": { AnyView(ChatComposerView()) },
            "radar": { AnyView(RadarScreenView()) },
            "map": { AnyView(MinimapView()) },
            "offers": { AnyView(PendingOffersBannerView()) },
            "groups": { AnyView(GroupChatView()) },
            "inventory": { AnyView(InventoryView()) },
            "outfits": { AnyView(OutfitsView()) },
            "asset_upload": { AnyView(AssetUploadView()) },
            "settings": { AnyView(DockedLayoutSettingsView()) },
            "automation": { AnyView(MacroConsoleView()) },
            "text_mode": { AnyView(TextModeView()) },
            "camera": { AnyView(CameraView()) },
            "voice": { AnyView(VoiceModerationView()) },
        ]
    }
}

/// Every modal tool sheet reachable from `SessionShellHost`
/// (top header, World banner, or `MoreHubView` / grouped hubs).
private enum SessionToolSheet: String, Identifiable {
    case macroConsole
    case textMode
    case gestures
    case minimap
    case camera
    case quickPrefs
    case director
    case lodSettings
    case voiceModeration
    case privacy
    case motionSmoothing
    case language
    case accessibility
    case controls
    case clientAo
    case shadowDetail
    case graphicsSettings
    case glow
    case assetStreaming
    case cache
    case omnifilter
    case bugReports
    case diagnostics
    case localRegion
    case dockedLayout
    case appearance
    case updates
    case balance
    case groups
    case savedAccounts
    case chatLogs
    case inventory
    case outfits
    case assetUpload
    case presenceSettings

    var id: String { rawValue }
}

/// Grouped hub sheets opened from `MoreHubView` when a `MoreScreen`
/// destination aggregates multiple live iOS tools or settings panes.
private enum SessionHubSheet: String, Identifiable {
    case settings
    case controls
    case diagnostics
    case privacyAndRules
    case accountsAndLogs
    case tools
    case outfits

    var id: String { rawValue }
}

/// A sheet destination presented directly by `SessionShellHost`.
private enum SessionPresentedSheet: Identifiable {
    case tool(SessionToolSheet)
    case hub(SessionHubSheet)

    var id: String {
        switch self {
        case .tool(let tool): return "tool_\(tool.id)"
        case .hub(let hub): return "hub_\(hub.id)"
        }
    }
}

/// Primary connected iOS session host: mounts `AppContentDispatcherView`
/// inside the six-tab shell (`Chat`, `People`, `Radar`, `Map`, `World`,
/// `More`), populates `AppContentShellInputs` and `MoreMountInputs` from
/// `SessionBridge` and `ConnectedSession`, routes every `MoreScreen` tap
/// to a live iOS view or grouped settings hub, and preserves all root
/// session lifecycle hooks and prompts.
struct SessionShellHost: View {
    let session: ConnectedSession
    @EnvironmentObject private var bridge: SessionBridge
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.linkpointTheme) private var theme

    @State private var selectedTab: DesignPackTab = .chat
    @State private var presentedSheet: SessionPresentedSheet?

    /// Whether the bridge reports a connected session (for the
    /// teleport progress sheet's disconnected hint).
    private var isConnected: Bool {
        if case .connected = bridge.state { return true }
        return false
    }

    private var gridLabel: String {
        SessionBridge.grids.first { $0.key == bridge.lastGridKey }?.label ?? bridge.lastGridKey
    }

    private var currentPresenceStatus: MorePresenceStatus {
        switch bridge.presenceConfig.status {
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
            balance: AppContentDispatcher.formattedBalance(bridge.lindenBalance),
            canGoBack: false,
            canGoForward: false,
            savedAccountCount: bridge.savedProfiles.count,
            accountLabel: session.displayName,
            gridLabel: gridLabel,
            isKeyboardVisible: false,
            onOpenBalance: {
                bridge.refreshLindenBalance()
                presentedSheet = .tool(.balance)
            },
            onOpenMyProfile: {
                presentedSheet = .hub(.accountsAndLogs)
            },
            onOpenAppearance: {
                presentedSheet = .tool(.appearance)
            },
            onLogout: {
                bridge.logout()
            },
            onSelectPresence: { status in
                bridge.setPresenceStatus(bridgePresenceStatus(from: status))
            },
            onTeleportBack: {},
            onTeleportForward: {},
            onOpenAltSwitcher: {
                presentedSheet = .tool(.savedAccounts)
            },
            onOpenPresenceSettings: {
                presentedSheet = .tool(.presenceSettings)
            }
        )
    }

    private var moreInputs: MoreMountInputs {
        MoreMountInputs(
            accountLabel: session.displayName,
            presenceStatus: currentPresenceStatus,
            onOpenProfile: {
                presentedSheet = .hub(.accountsAndLogs)
            },
            onOpenScreen: handleMoreScreen
        )
    }

    private var radarYawDegrees: CGFloat {
        CGFloat(-Double(bridge.movementBodyYaw) * 180.0 / .pi)
    }

    private var radarInputs: RadarMountInputs {
        RadarMountInputs(
            yawDegrees: radarYawDegrees,
            selfPoint: CGPoint(x: 0.5, y: 0.5),
            showMapBackdrop: false
        )
    }

    var body: some View {
        let dispatcher = AppContentDispatcherView(
            layout: bridge.appearanceTheme.layout,
            radar: radarInputs,
            more: moreInputs,
            shell: shellInputs,
            initialTab: .chat,
            selectedTab: $selectedTab,
            worldContent: { AnyView(worldTabView) }
        )
        .background(
            WorldKeyCommandHostView(focusController: bridge.worldInputFocusController)
                .frame(width: 0, height: 0)
        )
        .onAppear(perform: refreshSessionStateOnAppear)
        .onChange(of: bridge.groupTarget) { _, target in
            if target != nil {
                selectedTab = .people
            }
        }
        .sheet(item: $presentedSheet) { destination in
            sheetView(for: destination)
        }

        return applySessionPrompts(to: dispatcher)
    }

    /// World tab content: session summary, render backend status
    /// banner (`bridge.renderBackendStatus.showFallbackBanner`), and
    /// the world placeholder keyed by `.id(bridge.renderBackend)`.
    @ViewBuilder
    private var worldTabView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Logged in as \(session.displayName)")
                    .linkpointFont(22)
                if let region = session.regionName {
                    Text("Region: \(region)")
                        .linkpointFont(17)
                        .foregroundStyle(.secondary)
                }
                Text("Session \(session.sessionId.prefix(8))…")
                    .linkpointFont(12)
                    .foregroundStyle(.secondary)
                Text(bridge.voiceAvailability.statusText)
                    .linkpointFont(13)
                    .foregroundStyle(.secondary)
                if let notice = bridge.selfModeratorMutedNotice {
                    Text(notice)
                        .linkpointFont(13)
                        .foregroundStyle(.secondary)
                }
                voiceCallControlsSection

                // Mirror cycle 177: the world placeholder is keyed by the
                // selected render backend (`key(renderEngineBackend)` in
                // Android Root.kt) — when the Metal world view lands, the
                // same key tears the old engine down and mounts the new
                // one on a backend change.
                Group {
                    Text("The 3D world view lands in a later milestone — this cycle is the login milestone.")
                        .linkpointFont(13)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("3D world view not available yet")
                    if bridge.renderBackendStatus.showFallbackBanner {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(bridge.renderBackendStatus.fallbackReason ?? "Running on Reduced Metal.")
                                .linkpointFont(13)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 12) {
                                Button("Dismiss") { bridge.dismissRenderFallbackNotice() }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .accessibilityIdentifier("render_fallback_dismiss_button")
                                Button("Open Graphics Settings") {
                                    bridge.dismissRenderFallbackNotice()
                                    presentedSheet = .tool(.graphicsSettings)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .accessibilityIdentifier("render_fallback_settings_button")
                            }
                        }
                        .accessibilityIdentifier("render_fallback_banner")
                    }
                }
                .id(bridge.renderBackend)

                HStack(spacing: 12) {
                    Button("Quick-Prefs") { presentedSheet = .tool(.quickPrefs) }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityIdentifier("world_quick_prefs_chip")
                    Button("Camera") { presentedSheet = .tool(.camera) }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(theme.scheme.background.color)
    }

    @ViewBuilder
    private var voiceCallControlsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(voiceCallStatusLine)
                .linkpointFont(13)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("voice_call_status_text")
            if bridge.voiceAudioInterrupted {
                Text("Voice audio interrupted by system audio session.")
                    .linkpointFont(12)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if bridge.voiceCallState.isActive {
                    Button("Leave voice") {
                        bridge.leaveVoice()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("voice_leave_button")

                    Button(bridge.voiceMicrophoneMuted ? "Unmute mic" : "Mute mic") {
                        bridge.toggleVoiceMicrophoneMute()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(bridge.voiceListenOnly)
                    .accessibilityIdentifier("voice_mute_button")
                } else {
                    Button("Join voice") {
                        bridge.joinLocalVoice()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(bridge.voiceAvailability != .webRTC || bridge.voiceCallState == .connecting)
                    .accessibilityIdentifier("voice_join_button")
                }
            }
        }
    }

    private var voiceCallStatusLine: String {
        let base = bridge.voiceCallState.statusText
        if bridge.voiceListenOnly && bridge.voiceCallState.isActive {
            return "\(base) (Listen-only — microphone access denied)"
        }
        return base
    }

    private func handleMoreScreen(_ screen: MoreScreen) {
        switch screen {
        case .inventory:
            presentedSheet = .tool(.inventory)
        case .outfits:
            // Presented directly by AppContentDispatcherView when
            // AppContentDispatcher.moreDestination(for: .outfits) == .outfits.
            break
        case .groups:
            selectedTab = .people
        case .gridSearch:
            presentedSheet = .tool(.minimap)
        case .gestures:
            presentedSheet = .tool(.gestures)
        case .assetUpload:
            presentedSheet = .tool(.assetUpload)
        case .controls:
            presentedSheet = .hub(.controls)
        case .areaSearch, .objects:
            presentedSheet = .tool(.textMode)
        case .parcel:
            presentedSheet = .tool(.localRegion)
        case .sound:
            presentedSheet = .tool(.voiceModeration)
        case .contacts:
            presentedSheet = .hub(.accountsAndLogs)
        case .blocked:
            presentedSheet = .hub(.privacyAndRules)
        case .calendar:
            presentedSheet = .hub(.tools)
        case .settings:
            presentedSheet = .hub(.settings)
        case .diagnostics, .developerSettings:
            presentedSheet = .hub(.diagnostics)
        }
    }

    @ViewBuilder
    private func sheetView(for destination: SessionPresentedSheet) -> some View {
        switch destination {
        case .tool(let tool):
            toolSheetView(for: tool)
        case .hub(let hub):
            SessionToolHubSheetView(
                hub: hub,
                toolBuilder: { tool in AnyView(toolSheetView(for: tool)) }
            )
        }
    }

    @ViewBuilder
    private func toolSheetView(for tool: SessionToolSheet) -> some View {
        switch tool {
        case .macroConsole:
            MacroConsoleView()
        case .textMode:
            TextModeView()
        case .gestures:
            GesturesView()
        case .quickPrefs:
            QuickPrefsView()
                .environmentObject(bridge)
        case .minimap:
            MinimapView()
                .environmentObject(bridge)
        case .camera:
            CameraView()
        case .director:
            DirectorView()
        case .lodSettings:
            LodSettingsView()
        case .voiceModeration:
            VoiceModerationView()
        case .privacy:
            RecordingConsentView()
        case .motionSmoothing:
            MotionInterpolationView()
        case .language:
            LanguageSettingsView()
        case .accessibility:
            AccessibilitySettingsView()
        case .controls:
            NavigationStack {
                WorldInputSettingsView(controller: bridge.worldInputController) { next in
                    _ = bridge.applyWorldInputConfig(next)
                }
            }
        case .clientAo:
            ClientAoSettingsView(store: clientAoStore, adapter: clientAoAdapter)
        case .shadowDetail:
            SpotShadowView()
        case .graphicsSettings:
            GraphicsSettingsView()
                .environmentObject(bridge)
        case .glow:
            GlowSettingsView()
                .environmentObject(bridge)
        case .assetStreaming:
            AssetStreamingView()
        case .cache:
            CacheSettingsView()
                .environmentObject(bridge)
        case .omnifilter:
            OmnifilterSettingsView()
        case .bugReports:
            BugReportsView()
        case .diagnostics:
            DiagnosticsSummaryView(regionName: session.regionName ?? "")
        case .localRegion:
            LocalRegionView()
        case .dockedLayout:
            NavigationStack { DockedLayoutSettingsView() }
        case .appearance:
            AppearanceView()
        case .updates:
            UpdateSettingsView(controller: bridge.updates)
        case .balance:
            BalanceAndPaymentsView()
        case .groups:
            GroupChatView()
                .environmentObject(bridge)
        case .savedAccounts:
            SavedAccountsSheet()
                .environmentObject(bridge)
        case .chatLogs:
            ChatLogHistoryView()
                .environmentObject(bridge)
        case .inventory:
            InventoryView()
                .environmentObject(bridge)
        case .outfits:
            OutfitsView()
                .environmentObject(bridge)
        case .assetUpload:
            AssetUploadView()
                .environmentObject(bridge)
        case .presenceSettings:
            PresenceSettingsView(config: bridge.presenceConfig)
                .environmentObject(bridge)
        }
    }

    private func refreshSessionStateOnAppear() {
        bridge.refreshVoiceAvailability()
        bridge.refreshModerationContext()
        bridge.refreshVoiceParticipants()
        bridge.refreshNearbyRecordingConsent()
        bridge.refreshScriptDialogs()
        bridge.refreshGroupChat()
        bridge.refreshLindenBalance()
    }

    private func applySessionPrompts<V: View>(to content: V) -> some View {
        content
            .sheet(isPresented: Binding(
                get: { bridge.teleportSession != nil },
                set: { showing in if !showing { bridge.cancelTeleportSession() } }
            )) {
                if let teleportSession = bridge.teleportSession {
                    TeleportProgressView(
                        session: teleportSession,
                        isConnected: isConnected,
                        onRetry: { bridge.retryTeleport() },
                        onCancel: { bridge.cancelTeleportSession() },
                        onDismiss: { bridge.cancelTeleportSession() }
                    )
                    .onAppear {
                        bridge.refreshTeleportSession()
                    }
                }
            }
            .sheet(isPresented: Binding(
                get: { bridge.scriptDialogs.first != nil },
                set: { showing in if !showing, let dialog = bridge.scriptDialogs.first { bridge.dismissScriptDialog(dialog) } }
            )) {
                if bridge.scriptDialogs.first != nil {
                    ScriptDialogView()
                }
            }
            .sheet(item: Binding(
                get: { bridge.paymentTarget },
                set: { target in if target == nil { bridge.dismissPaymentModal() } }
            )) { target in
                LindenPaymentView(target: target, onDismiss: { bridge.dismissPaymentModal() })
            }
            .alert(
                "Teleport to SLurl?",
                isPresented: Binding(
                    get: { bridge.pendingTeleportPrompt != nil },
                    set: { showing in if !showing { bridge.dismissPendingTeleport() } }
                ),
                presenting: bridge.pendingTeleportPrompt
            ) { dest in
                Button("Cancel", role: .cancel) {
                    bridge.dismissPendingTeleport()
                }
                .accessibilityIdentifier("external_teleport_cancel")
                Button("Teleport") {
                    bridge.confirmPendingTeleport()
                }
                .accessibilityIdentifier("external_teleport_confirm")
            } message: { dest in
                Text(externalTeleportMessage(for: dest))
            }
    }

    /// The confirm dialog's message, mirroring Android Root.kt:
    /// the destination label, the grid host when the link named
    /// one, and the confirm line.
    private func externalTeleportMessage(for dest: SlurlDestination) -> String {
        var parts = [dest.toDisplayLabel()]
        if let host = dest.gridHost, !host.isEmpty {
            parts.append("Grid host: \(host)")
        }
        parts.append("An external link requested an in-world teleport to this region and coordinates. Confirm to teleport now.")
        return parts.joined(separator: "\n")
    }
}

/// Grouped tool/settings hub sheet presented from `MoreHubView`.
/// Presents each child tool via `.sheet(item:)` so existing views
/// that manage their own `NavigationStack` and `@Environment(\.dismiss)`
/// work identically to how `ConnectedView` presented them.
private struct SessionToolHubSheetView: View {
    let hub: SessionHubSheet
    let toolBuilder: (SessionToolSheet) -> AnyView

    @Environment(\.dismiss) private var dismiss
    @State private var activeTool: SessionToolSheet?

    private struct ToolRow: Identifiable {
        let title: String
        let subtitle: String
        let systemImage: String
        let tool: SessionToolSheet
        var accessibilityId: String? = nil

        var id: String { tool.id }
    }

    private struct ToolSection: Identifiable {
        let title: String
        let rows: [ToolRow]

        var id: String { title }
    }

    private var navigationTitle: String {
        switch hub {
        case .settings: return "Settings & Appearance"
        case .controls: return "Controls & Camera"
        case .diagnostics: return "Diagnostics & Reports"
        case .privacyAndRules: return "Privacy & Message Rules"
        case .accountsAndLogs: return "Accounts & Chat Logs"
        case .tools: return "Tools & Automation"
        case .outfits: return "Outfits & Avatar"
        }
    }

    private var sections: [ToolSection] {
        switch hub {
        case .settings:
            return [
                ToolSection(title: "Appearance & Layout", rows: [
                    ToolRow(title: "Appearance", subtitle: "Themes, palettes & layout packs", systemImage: "paintpalette.fill", tool: .appearance),
                    ToolRow(title: "Docked layout", subtitle: "Opt-in multi-panel workspace on next login", systemImage: "rectangle.split.3x1", tool: .dockedLayout),
                    ToolRow(title: "Quick-Prefs", subtitle: "Fast render & complexity adjustments", systemImage: "slider.horizontal.3", tool: .quickPrefs, accessibilityId: "world_quick_prefs_chip"),
                    ToolRow(title: "Language", subtitle: "App language & script sharing", systemImage: "globe", tool: .language),
                    ToolRow(title: "Accessibility", subtitle: "Text scale, reduce motion & remaps", systemImage: "accessibility", tool: .accessibility),
                ]),
                ToolSection(title: "Graphics & Rendering", rows: [
                    ToolRow(title: "Graphics", subtitle: "Render backend & visual quality", systemImage: "sparkles", tool: .graphicsSettings),
                    ToolRow(title: "LOD", subtitle: "Mesh level of detail & draw distance", systemImage: "cube.transparent", tool: .lodSettings),
                    ToolRow(title: "Shadow detail", subtitle: "Spot shadows & lighting quality", systemImage: "shadow", tool: .shadowDetail),
                    ToolRow(title: "Glow / bloom", subtitle: "Bloom intensity & glow pass", systemImage: "sun.max.fill", tool: .glow),
                    ToolRow(title: "Motion smoothing", subtitle: "Interpolation & dead-reckoning settings", systemImage: "waveform.path", tool: .motionSmoothing),
                ]),
                ToolSection(title: "Controls & Avatar", rows: [
                    ToolRow(title: "Controls", subtitle: "Movement pad, joystick & input settings", systemImage: "gamecontroller.fill", tool: .controls),
                    ToolRow(title: "Camera", subtitle: "Camera presets, zoom & FoV", systemImage: "camera.fill", tool: .camera),
                    ToolRow(title: "Director", subtitle: "Camera tracks & cinematic playback", systemImage: "film", tool: .director),
                    ToolRow(title: "Outfits", subtitle: "Currently worn, attachments & saved looks", systemImage: "hanger", tool: .outfits),
                    ToolRow(title: "Animation overrider", subtitle: "Client-side AO profiles & states", systemImage: "figure.walk", tool: .clientAo),
                    ToolRow(title: "Gestures", subtitle: "Trigger animations, sounds & text", systemImage: "mic.fill", tool: .gestures, accessibilityId: "session_gestures_button"),
                ]),
                ToolSection(title: "World & Tools", rows: [
                    ToolRow(title: "Automation (/lua)", subtitle: "Run & manage macro scripts", systemImage: "terminal.fill", tool: .macroConsole),
                    ToolRow(title: "Text mode", subtitle: "Nearby objects, sit/stand & text verbs", systemImage: "doc.plaintext", tool: .textMode),
                    ToolRow(title: "Local Region", subtitle: "On-device region settings", systemImage: "mountain.2.fill", tool: .localRegion),
                    ToolRow(title: "Chat logs", subtitle: "Searchable transcript history", systemImage: "text.bubble", tool: .chatLogs),
                    ToolRow(title: "Minimap", subtitle: "Region map, markers & waypoints", systemImage: "map.fill", tool: .minimap),
                ]),
                ToolSection(title: "Voice, Privacy & Filters", rows: [
                    ToolRow(title: "Voice moderation", subtitle: "Parcel voice moderation & audio processing", systemImage: "speaker.wave.2.fill", tool: .voiceModeration),
                    ToolRow(title: "Privacy", subtitle: "Nearby recording consent settings", systemImage: "hand.raised.fill", tool: .privacy),
                    ToolRow(title: "Message rules", subtitle: "Omnifilter chat & alert rules", systemImage: "line.3.horizontal.decrease.circle", tool: .omnifilter),
                    ToolRow(title: "Presence & auto-reply", subtitle: "Online, Away & Busy messages", systemImage: "person.crop.circle.badge.checkmark", tool: .presenceSettings),
                ]),
                ToolSection(title: "Network, Cache & System", rows: [
                    ToolRow(title: "Asset streaming", subtitle: "Priority streaming & diagnostics", systemImage: "arrow.down.circle", tool: .assetStreaming),
                    ToolRow(title: "Cache", subtitle: "Storage usage & cache clearing", systemImage: "internaldrive", tool: .cache),
                    ToolRow(title: "Diagnostics", subtitle: "Live session metrics & health", systemImage: "waveform.path.ecg", tool: .diagnostics, accessibilityId: "session_diagnostics_button"),
                    ToolRow(title: "Bug reports", subtitle: "Crash logs & issue submission", systemImage: "ladybug.fill", tool: .bugReports),
                    ToolRow(title: "Updates", subtitle: "App version & update checks", systemImage: "arrow.triangle.2.circlepath", tool: .updates),
                    ToolRow(title: "Saved accounts", subtitle: "Switch or remove saved logins", systemImage: "person.2.fill", tool: .savedAccounts),
                ]),
            ]
        case .controls:
            return [
                ToolSection(title: "Controls & Camera", rows: [
                    ToolRow(title: "Controls", subtitle: "Movement pad, joystick & input settings", systemImage: "gamecontroller.fill", tool: .controls),
                    ToolRow(title: "Camera", subtitle: "Camera presets, zoom & FoV", systemImage: "camera.fill", tool: .camera),
                    ToolRow(title: "Director", subtitle: "Camera tracks & cinematic playback", systemImage: "film", tool: .director),
                    ToolRow(title: "Animation overrider", subtitle: "Client-side AO profiles & states", systemImage: "figure.walk", tool: .clientAo),
                    ToolRow(title: "Quick-Prefs", subtitle: "Fast render & complexity adjustments", systemImage: "slider.horizontal.3", tool: .quickPrefs, accessibilityId: "world_quick_prefs_chip"),
                ]),
            ]
        case .diagnostics:
            return [
                ToolSection(title: "Diagnostics & Reports", rows: [
                    ToolRow(title: "Diagnostics", subtitle: "Live session metrics & health", systemImage: "waveform.path.ecg", tool: .diagnostics, accessibilityId: "session_diagnostics_button"),
                    ToolRow(title: "Bug reports", subtitle: "Crash logs & issue submission", systemImage: "ladybug.fill", tool: .bugReports),
                    ToolRow(title: "Updates", subtitle: "App version & update checks", systemImage: "arrow.triangle.2.circlepath", tool: .updates),
                    ToolRow(title: "Chat logs", subtitle: "Searchable transcript history", systemImage: "text.bubble", tool: .chatLogs),
                    ToolRow(title: "Automation (/lua)", subtitle: "Run & manage macro scripts", systemImage: "terminal.fill", tool: .macroConsole),
                ]),
            ]
        case .privacyAndRules:
            return [
                ToolSection(title: "Privacy & Message Rules", rows: [
                    ToolRow(title: "Message rules", subtitle: "Omnifilter chat & alert rules", systemImage: "line.3.horizontal.decrease.circle", tool: .omnifilter),
                    ToolRow(title: "Privacy", subtitle: "Nearby recording consent settings", systemImage: "hand.raised.fill", tool: .privacy),
                ]),
            ]
        case .accountsAndLogs:
            return [
                ToolSection(title: "Account & Transcripts", rows: [
                    ToolRow(title: "Saved accounts", subtitle: "Switch or remove saved logins", systemImage: "person.2.fill", tool: .savedAccounts),
                    ToolRow(title: "Presence & auto-reply", subtitle: "Online, Away & Busy messages", systemImage: "person.crop.circle.badge.checkmark", tool: .presenceSettings),
                    ToolRow(title: "Chat logs", subtitle: "Searchable transcript history", systemImage: "text.bubble", tool: .chatLogs),
                    ToolRow(title: "L$ Balance & payments", subtitle: "View balance & payment history", systemImage: "dollarsign.circle", tool: .balance),
                ]),
            ]
        case .tools:
            return [
                ToolSection(title: "Tools & Automation", rows: [
                    ToolRow(title: "Automation (/lua)", subtitle: "Run & manage macro scripts", systemImage: "terminal.fill", tool: .macroConsole),
                    ToolRow(title: "Text mode", subtitle: "Nearby objects, sit/stand & text verbs", systemImage: "doc.plaintext", tool: .textMode),
                    ToolRow(title: "Chat logs", subtitle: "Searchable transcript history", systemImage: "text.bubble", tool: .chatLogs),
                    ToolRow(title: "Groups", subtitle: "Group chat, notices & .ics events", systemImage: "person.3", tool: .groups),
                ]),
            ]
        case .outfits:
            return [
                ToolSection(title: "Outfits & Avatar", rows: [
                    ToolRow(title: "Outfits", subtitle: "Currently worn, attachments & saved looks", systemImage: "hanger", tool: .outfits),
                    ToolRow(title: "Animation overrider", subtitle: "Client-side AO profiles & states", systemImage: "figure.walk", tool: .clientAo),
                    ToolRow(title: "Inventory", subtitle: "Folders, wearables & items", systemImage: "archivebox", tool: .inventory),
                    ToolRow(title: "Gestures", subtitle: "Trigger animations, sounds & text", systemImage: "mic.fill", tool: .gestures, accessibilityId: "session_gestures_button"),
                ]),
            ]
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(sections) { section in
                    Section(section.title) {
                        ForEach(section.rows) { row in
                            Button {
                                activeTool = row.tool
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: row.systemImage)
                                        .frame(width: 24)
                                        .foregroundStyle(.tint)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.title)
                                            .foregroundStyle(.primary)
                                        Text(row.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier(row.accessibilityId ?? "settings_tool_\(row.tool.rawValue)")
                        }
                    }
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $activeTool) { tool in
                toolBuilder(tool)
            }
        }
    }
}

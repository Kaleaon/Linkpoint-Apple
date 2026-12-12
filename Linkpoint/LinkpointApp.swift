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
    @State private var bridge = SessionBridge()
    /// D261 client-side AO (mirror cycle 339, fork (b)): the
    /// per-account profile store + the live session adapter.
    @StateObject private var clientAoStore = ClientAoStore()
    @StateObject private var clientAoAdapter = ClientAoSessionAdapter()
    @ObservedObject private var crtEffects = CrtEffectsPreference.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(updates: bridge.updates)
                .environment(bridge.lifecycleStore)
                .environment(bridge.teleportStore)
                .environment(bridge.voiceStore)
                .environment(bridge.socialChatStore)
                .environment(bridge.cameraDirectorStore)
                .environment(bridge.commerceInventoryStore)
                .environment(bridge.renderingSettingsStore)
                .environmentObject(clientAoStore)
                .environmentObject(clientAoAdapter)
                .onOpenURL { url in
                    _ = bridge.lifecycleStore.handleExternalSlurl(url.absoluteString)
                }
                .onChange(of: bridge.lifecycleStore.state) { _, state in
                    if case .connected = state {
                        clientAoStore.setAccount(bridge.lifecycleStore.signedInDisplayName)
                        clientAoAdapter.attach(store: bridge.commerceInventoryStore)
                    } else {
                        clientAoAdapter.detach()
                        clientAoStore.setAccount(nil)
                    }
                }
                .environment(\.locale, bridge.renderingSettingsStore.appLocale)
                .environment(\.linkpointTheme, bridge.renderingSettingsStore.appearanceTheme)
                .environment(\.crtEffectsEnabled, crtEffects.isEnabled)
                .environment(\.linkpointTextScale, bridge.renderingSettingsStore.accessibilitySettings.textScale.multiplier)
        }
        .onChange(of: scenePhase) { _, phase in
            bridge.lifecycleStore.scenePhaseChanged(phase)
        }
    }
}

struct ContentView: View {
    let updates: AppUpdateController
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    var body: some View {
        Group {
            switch lifecycleStore.state {
            case .connected(let session):
                if DockedLayoutFlag.isEnabled() {
                    DockedSessionHost(
                        layoutPackKey: renderingSettingsStore.appearanceLayoutKey)
                } else {
                    ConnectedView(session: session, updates: updates)
                }
            default:
                LoginView()
            }
        }
        .appUpdateGate(updates)
    }
}

private final class DockedWindowRef {
    weak var window: DockedSessionWindow?
}

struct DockedSessionHost: View {
    @StateObject private var window: DockedSessionWindow
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    init(layoutPackKey: String) {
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
            .onChange(of: renderingSettingsStore.appearanceLayoutKey) { _, key in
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
            "map": { AnyView(MinimapView()) },
            "offers": { AnyView(PendingOffersBannerView()) },
            "groups": { AnyView(GroupChatView()) },
            "inventory": { AnyView(InventoryView()) },
            "asset_upload": { AnyView(AssetUploadView()) },
            "settings": { AnyView(DockedLayoutSettingsView()) },
            "automation": { AnyView(MacroConsoleView()) },
            "text_mode": { AnyView(TextModeView()) },
            "camera": { AnyView(CameraView()) },
            "voice": { AnyView(VoiceModerationView()) },
        ]
    }
}

/// Placeholder for the connected state: agent name, region and a
/// logout button. The world view replaces this in a later milestone.
struct ConnectedView: View {
    let session: ConnectedSession
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.linkpointTheme) private var theme
    @State private var showingMacroConsole = false
    @State private var showingTextMode = false
    /// The Gestures sheet (mirror cycle 151, Android b5d51ec9):
    /// the GESTURES chip's iOS translation — a button beside
    /// "Text mode" opening the gesture list as its own sheet,
    /// instead of buried in TextModeView's Gestures section.
    @State private var showingGestures = false
    @State private var showingMinimap = false
    @State private var showingCamera = false
    @State private var showingLodSettings = false
    @State private var showingVoiceModeration = false
    @State private var showingPrivacy = false
    @State private var showingMotionSmoothing = false
    @State private var showingLanguage = false
    @State private var showingAccessibility = false
    @State private var showingControls = false
    /// The AO sheet (mirror cycle 339, D261): the Animation
    /// Overrider sheet, beside Controls in the settings list.
    @State private var showingClientAo = false
    @State private var showingShadowDetail = false
    @State private var showingGraphicsSettings = false
    @State private var showingGlow = false
    @State private var showingAssetStreaming = false
    @State private var showingCache = false
    /// The Local Region sheet (mirror cycle 180, Android
    /// PR #23): the on-device region's settings panel.
    @State private var showingLocalRegion = false
    @State private var showingOmnifilter = false
    @State private var showingDirector = false
    @State private var showingBugReports = false
    /// The Diagnostics sheet (G-D1, mirror cycle 137): the
    /// header-level surface for the live session values, beside
    /// Bug reports in the button list.
    @State private var showingDiagnostics = false
    @State private var showingAppearance = false
    @State private var showingUpdates = false
    @State private var showingBalance = false
    @State private var showingGroups = false
    /// The Saved Accounts sheet (mirror cycle 341, Android
    /// a60b1d1c): the Alt Switcher — switch/remove saved
    /// accounts from inside the session.
    @State private var showingSavedAccounts = false
    /// The Chat Logs sheet (mirror cycle 340, Android a60b1d1c):
    /// the "Logs" chip's iOS translation — a button beside
    /// "Groups" opening the searchable transcript history.
    @State private var showingChatLogs = false
    @State private var showingInventory = false
    @State private var showingAssetUpload = false
    @State private var showingDockedLayout = false

    /// The Quick-Prefs sheet (mirror cycle 344, Android
    /// a60b1d1c `WorldScreen` cockpit "Quick" chip,
    /// testTag `world_quick_prefs_chip`). iOS mount: a sheet
    /// from ConnectedView, NOT an in-world overlay — there is
    /// no 3D world viewport on iOS yet (the placeholder in
    /// `sessionHeaderSection`). When the Metal world view
    /// lands, the mount moves to the cockpit chip and this
    /// sheet becomes the in-world panel; the drawer itself
    /// does not change.
    @State private var showingQuickPrefs = false

    /// Whether the lifecycle store reports a connected session (for the
    /// teleport progress sheet's disconnected hint).
    private var isConnected: Bool {
        lifecycleStore.hasLiveSession
    }

    /// The L$ balance button's label (mirror cycle 77): the balance
    /// when the core has reported one, "L$ —" until the first
    /// MoneyBalanceReply — never a guessed number.
    private var lindenBalanceLabel: String {
        if let balance = commerceInventoryStore.lindenBalance {
            return "L$ Balance — L$ \(balance)"
        }
        return "L$ Balance — L$ —"
    }

    var body: some View {
        let baseStack = NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    sessionHeaderSection
                    primaryFeatureButtons
                    settingsFeatureButtons
                    commerceAndFooterSection
                }
                .padding()
            }
            .background(theme.scheme.background.color)
            .background(
                WorldKeyCommandHostView(focusController: renderingSettingsStore.worldInputFocusController)
                    .frame(width: 0, height: 0)
            )
            .navigationTitle(theme.header("Linkpoint"))
            .onAppear(perform: refreshSessionStateOnAppear)
            .onChange(of: socialChatStore.groupTarget) { _, target in
                if target != nil {
                    showingGroups = true
                }
            }
        }
        return applySessionPrompts(
            to: applySettingsSheets(
                to: applyPrimarySheets(to: baseStack)
            )
        )
    }

    @ViewBuilder
    private var sessionHeaderSection: some View {
        // Mirror cycle 144 (be19cf5b slice 6): the session
        // header reads the shell text scale through the
        // token — the same base sizes its semantic fonts
        // carried (title2 22, body 17, caption 12,
        // footnote 13), so SYSTEM renders exactly as
        // before and Large / Extra Large scale the whole
        // header. The buttons below keep their default
        // fonts until the K19 token pass (O-U74-IOS-1).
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
        Text(voiceStore.voiceAvailability.statusText)
            .linkpointFont(13)
            .foregroundStyle(.secondary)
        if let notice = voiceStore.selfModeratorMutedNotice {
            Text(notice)
                .linkpointFont(13)
                .foregroundStyle(.secondary)
        }
        voiceCallControlsSection
        // Mirror cycle 177: the world placeholder is keyed by the
        // selected render backend (the trunk's
        // `key(renderEngineBackend)` in Root.kt) — when the Metal
        // world view lands, the same key tears the old engine down
        // and mounts the new one on a backend change.
        Group {
            Text("The 3D world view lands in a later milestone — this cycle is the login milestone.")
                .linkpointFont(13)
                .foregroundStyle(.secondary)
            if renderingSettingsStore.renderBackendStatus.showFallbackBanner {
                VStack(alignment: .leading, spacing: 6) {
                    Text(renderingSettingsStore.renderBackendStatus.fallbackReason ?? "Running on Reduced Metal.")
                        .linkpointFont(13)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button("Dismiss") { renderingSettingsStore.dismissRenderFallbackNotice() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("render_fallback_dismiss_button")
                        Button("Open Graphics Settings") {
                            renderingSettingsStore.dismissRenderFallbackNotice()
                            showingGraphicsSettings = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("render_fallback_settings_button")
                    }
                }
                .accessibilityIdentifier("render_fallback_banner")
            }
        }
        .id(renderingSettingsStore.renderBackend)
    }

    @ViewBuilder
    private var voiceCallControlsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(voiceCallStatusLine)
                .linkpointFont(13)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("voice_call_status_text")
            if voiceStore.voiceAudioInterrupted {
                Text("Voice audio interrupted by system audio session.")
                    .linkpointFont(12)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if voiceStore.voiceCallState.isActive {
                    Button("Leave voice") {
                        voiceStore.leaveVoice()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("voice_leave_button")

                    Button(voiceStore.voiceMicrophoneMuted ? "Unmute mic" : "Mute mic") {
                        voiceStore.toggleVoiceMicrophoneMute()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(voiceStore.voiceListenOnly)
                    .accessibilityIdentifier("voice_mute_button")
                } else {
                    Button("Join voice") {
                        voiceStore.joinLocalVoice()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(voiceStore.voiceAvailability != .webRTC || voiceStore.voiceCallState == .connecting)
                    .accessibilityIdentifier("voice_join_button")
                }
            }
        }
    }

    private var voiceCallStatusLine: String {
        let base = voiceStore.voiceCallState.statusText
        if voiceStore.voiceListenOnly && voiceStore.voiceCallState.isActive {
            return "\(base) (Listen-only — microphone access denied)"
        }
        return base
    }

    @ViewBuilder
    private var primaryFeatureButtons: some View {
        Button("Automation (/lua)") { showingMacroConsole = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Text mode") { showingTextMode = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Gestures") { showingGestures = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("session_gestures_button")
        Button("Minimap") { showingMinimap = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Camera") { showingCamera = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Quick-Prefs") { showingQuickPrefs = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("world_quick_prefs_chip")
        Button("Director") { showingDirector = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("LOD") { showingLodSettings = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Voice moderation") { showingVoiceModeration = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Privacy") { showingPrivacy = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
    }

    @ViewBuilder
    private var settingsFeatureButtons: some View {
        Button("Motion smoothing") { showingMotionSmoothing = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Language") { showingLanguage = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Accessibility") { showingAccessibility = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Controls") { showingControls = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Animation overrider") { showingClientAo = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Shadow detail") { showingShadowDetail = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Graphics") { showingGraphicsSettings = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Glow / bloom") { showingGlow = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Asset streaming") { showingAssetStreaming = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Message rules") { showingOmnifilter = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Bug reports") { showingBugReports = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Diagnostics") { showingDiagnostics = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("session_diagnostics_button")
        Button("Local Region") { showingLocalRegion = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Docked layout") { showingDockedLayout = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
    }

    @ViewBuilder
    private var commerceAndFooterSection: some View {
        Button("Appearance") { showingAppearance = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Updates") { showingUpdates = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Cache") { showingCache = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(lindenBalanceLabel) {
            commerceInventoryStore.refreshLindenBalance()
            showingBalance = true
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityIdentifier("topbar_balance_pill")
        Button("Groups") { showingGroups = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Saved accounts") { showingSavedAccounts = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Chat logs") { showingChatLogs = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Inventory") { showingInventory = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Upload") { showingAssetUpload = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        PendingOffersBannerView()
        ChatComposerView()
        Spacer()
        Button("Log out", role: .destructive) {
            lifecycleStore.logout()
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .frame(maxWidth: .infinity)
    }

    private func refreshSessionStateOnAppear() {
        // StateFlow-backed domains (voice availability, participants,
        // script dialogs, group chat, teleport) stream reactively via
        // FlowBridge. Refresh only the non-StateFlow metadata surfaces.
        voiceStore.refreshModerationContext()
        voiceStore.refreshNearbyRecordingConsent()
    }

    private func applyPrimarySheets<V: View>(to content: V) -> some View {
        content
            .sheet(isPresented: $showingMacroConsole) { MacroConsoleView() }
            .sheet(isPresented: $showingTextMode) { TextModeView() }
            .sheet(isPresented: $showingGestures) { GesturesView() }
            .sheet(isPresented: $showingQuickPrefs) { QuickPrefsView() }
            .sheet(isPresented: $showingMinimap) { MinimapView() }
            .sheet(isPresented: $showingCamera) { CameraView() }
            .sheet(isPresented: $showingDirector) { DirectorView() }
            .sheet(isPresented: $showingLodSettings) { LodSettingsView() }
            .sheet(isPresented: $showingVoiceModeration) { VoiceModerationView() }
            .sheet(isPresented: $showingPrivacy) { RecordingConsentView() }
            .sheet(isPresented: $showingMotionSmoothing) { MotionInterpolationView() }
    }

    private func applySettingsSheets<V: View>(to content: V) -> some View {
        content
            .sheet(isPresented: $showingLanguage) { LanguageSettingsView() }
            .sheet(isPresented: $showingAccessibility) { AccessibilitySettingsView() }
            .sheet(isPresented: $showingControls) {
                NavigationStack {
                    WorldInputSettingsView(controller: renderingSettingsStore.worldInputController) { next in
                        _ = renderingSettingsStore.applyWorldInputConfig(next)
                    }
                }
            }
            .sheet(isPresented: $showingClientAo) {
                ClientAoSettingsView(store: clientAoStore, adapter: clientAoAdapter)
            }
            .sheet(isPresented: $showingShadowDetail) { SpotShadowView() }
            .sheet(isPresented: $showingGraphicsSettings) { GraphicsSettingsView() }
            .sheet(isPresented: $showingGlow) { GlowSettingsView() }
            .sheet(isPresented: $showingAssetStreaming) { AssetStreamingView() }
            .sheet(isPresented: $showingCache) { CacheSettingsView() }
            .sheet(isPresented: $showingOmnifilter) { OmnifilterSettingsView() }
            .sheet(isPresented: $showingBugReports) { BugReportsView() }
            .sheet(isPresented: $showingDiagnostics) {
                DiagnosticsSummaryView(regionName: session.regionName ?? "")
            }
            .sheet(isPresented: $showingLocalRegion) { LocalRegionView() }
            .sheet(isPresented: $showingDockedLayout) {
                NavigationStack { DockedLayoutSettingsView() }
            }
            .sheet(isPresented: $showingAppearance) { AppearanceView() }
            .sheet(isPresented: $showingUpdates) { UpdateSettingsView(controller: lifecycleStore.updates) }
            .sheet(isPresented: $showingBalance) { BalanceAndPaymentsView() }
            .sheet(isPresented: $showingGroups) { GroupChatView() }
            .sheet(isPresented: $showingSavedAccounts) { SavedAccountsSheet() }
            .sheet(isPresented: $showingChatLogs) { ChatLogHistoryView() }
            .sheet(isPresented: $showingInventory) { InventoryView() }
            .sheet(isPresented: $showingAssetUpload) { AssetUploadView() }
    }

    private func applySessionPrompts<V: View>(to content: V) -> some View {
        content
            .sheet(isPresented: Binding(
                get: { teleportStore.teleportSession != nil },
                set: { showing in if !showing { teleportStore.cancelTeleportSession() } }
            )) {
                if let teleportSession = teleportStore.teleportSession {
                    TeleportProgressView(
                        session: teleportSession,
                        isConnected: isConnected,
                        onRetry: { teleportStore.retryTeleport(isConnected: isConnected) },
                        onCancel: { teleportStore.cancelTeleportSession() },
                        onDismiss: { teleportStore.cancelTeleportSession() }
                    )
                }
            }
            .sheet(isPresented: Binding(
                get: { socialChatStore.scriptDialogs.first != nil },
                set: { showing in if !showing, let dialog = socialChatStore.scriptDialogs.first { socialChatStore.dismissScriptDialog(dialog) } }
            )) {
                if socialChatStore.scriptDialogs.first != nil {
                    ScriptDialogView()
                }
            }
            .sheet(item: Binding(
                get: { commerceInventoryStore.paymentTarget },
                set: { target in if target == nil { commerceInventoryStore.dismissPaymentModal() } }
            )) { target in
                LindenPaymentView(target: target, onDismiss: { commerceInventoryStore.dismissPaymentModal() })
            }
            .alert(
                "Teleport to SLurl?",
                isPresented: Binding(
                    get: { teleportStore.pendingTeleportPrompt != nil },
                    set: { showing in if !showing { teleportStore.dismissPendingTeleport() } }
                ),
                presenting: teleportStore.pendingTeleportPrompt
            ) { dest in
                Button("Cancel", role: .cancel) {
                    teleportStore.dismissPendingTeleport()
                }
                .accessibilityIdentifier("external_teleport_cancel")
                Button("Teleport") {
                    teleportStore.confirmPendingTeleport()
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

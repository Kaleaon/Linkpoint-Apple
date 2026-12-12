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
/// connected placeholder (the Filament world view lands in a later
/// milestone; this cycle is the login milestone only).
///
/// Docked layout (T125.4, O122.2 carried — the `Main.kt:2892`
/// step): when the `layout.docked.enabled` flag is on, the
/// connected session shows the docked session window
/// (`DockedSessionHost`) instead of the tabbed `ConnectedView`.
/// The flag is read here, in `body` — SwiftUI re-evaluates this
/// branch when the observed session state changes, i.e. at
/// login/logout, so the read is a session-window-build-time read
/// and the toggle takes effect at the next login, never
/// mid-session (D-O2-1/D-O2-2). The tabbed window stays the
/// fallback when the flag is off; nothing in it is removed.
struct ContentView: View {
    @EnvironmentObject private var bridge: SessionBridge

    var body: some View {
        Group {
            if let activeSession = bridge.activeShellSession {
                connectedShell(for: activeSession)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if case .disconnected(let disconnected) = bridge.state {
                            ReconnectRecoveryBannerView(disconnected: disconnected)
                        }
                    }
            } else {
                LoginView()
            }
        }
        // App Store update gate (mirror cycle 76): the throttled
        // launch check + the update alert, attached at the root so
        // it pops on the login screen as well as in session.
        .appUpdateGate(bridge.updates)
    }

    @ViewBuilder
    private func connectedShell(for session: ConnectedSession) -> some View {
        if DockedLayoutFlag.isEnabled() {
            DockedSessionHost(
                layoutPackKey: bridge.appearanceLayoutKey)
        } else {
            ConnectedView(session: session)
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
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.linkpointTheme) private var theme
    @State private var password = ""
    @State private var mfaCode = ""

    private var minTouchTarget: CGFloat {
        CGFloat(BackgroundGraceReconnectPolicy.minTouchTargetPt)
    }

    private var canSubmitRetry: Bool {
        if disconnected.isReconnecting { return false }
        if disconnected.needsPassword && password.isEmpty { return false }
        if disconnected.needsMfa && mfaCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if disconnected.isReconnecting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(.orange)
                }
                Text("settings.reconnect_grid")
                    .font(.headline)
                    .accessibilityIdentifier("reconnect_banner_title")
            }

            if let reasonKey = disconnected.reasonKey {
                Text(LocalizedStringKey(reasonKey))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let errorMessage = disconnected.errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("reconnect_banner_error")
            }

            if disconnected.needsPassword {
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: minTouchTarget)
                    .disabled(disconnected.isReconnecting)
                    .accessibilityIdentifier("reconnect_password_field")
            }

            if disconnected.needsMfa {
                TextField("Authenticator code", text: $mfaCode)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: minTouchTarget)
                    .disabled(disconnected.isReconnecting)
                    .accessibilityIdentifier("reconnect_mfa_field")
            }

            HStack(spacing: 12) {
                Button {
                    let enteredPassword = password.isEmpty ? nil : password
                    let enteredMfa = mfaCode.trimmingCharacters(in: .whitespacesAndNewlines)
                    bridge.reconnectSession(password: enteredPassword, mfaToken: enteredMfa)
                } label: {
                    Text("offlinegrid.retry_reconnection")
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canSubmitRetry)
                .accessibilityIdentifier("reconnect_retry_button")

                Button(role: .destructive) {
                    password = ""
                    mfaCode = ""
                    bridge.logout()
                } label: {
                    Text("Log out")
                        .frame(minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("reconnect_logout_button")
            }
        }
        .padding()
        .background(theme.scheme.surface.color)
        .overlay(alignment: .bottom) {
            Divider()
        }
        .onChange(of: disconnected.needsPassword) { _, needsPassword in
            if needsPassword {
                password = ""
            }
        }
        .onDisappear {
            password = ""
            mfaCode = ""
        }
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
    @EnvironmentObject private var bridge: SessionBridge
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

    /// Whether the bridge reports a connected session (for the
    /// teleport progress sheet's disconnected hint).
    private var isConnected: Bool {
        if case .connected = bridge.state { return true }
        return false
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
                WorldKeyCommandHostView(focusController: bridge.worldInputFocusController)
                    .frame(width: 0, height: 0)
            )
            .navigationTitle(theme.header("Linkpoint"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        bridge.refreshLindenBalance()
                        showingBalance = true
                    } label: {
                        Text(LindenPaymentModalDefaults.balancePillLabel(for: bridge.lindenBalance))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(theme.scheme.primary.color)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(theme.scheme.primaryContainer.color.opacity(0.55), in: Capsule())
                            .overlay(Capsule().stroke(theme.scheme.primary.color.opacity(0.5), lineWidth: 1))
                    }
                    .accessibilityIdentifier("topbar_balance_pill")
                    .accessibilityLabel("L$ Balance, \(LindenPaymentModalDefaults.balancePillLabel(for: bridge.lindenBalance))")
                }
            }
            .onAppear(perform: refreshSessionStateOnAppear)
            .onChange(of: bridge.groupTarget) { _, target in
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
        // selected render backend (the trunk's
        // `key(renderEngineBackend)` in Root.kt) — when the Metal
        // world view lands, the same key tears the old engine down
        // and mounts the new one on a backend change.
        Group {
            Text("The 3D world view lands in a later milestone — this cycle is the login milestone.")
                .linkpointFont(13)
                .foregroundStyle(.secondary)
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
        .id(bridge.renderBackend)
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
            bridge.logout()
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .frame(maxWidth: .infinity)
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

    private func applyPrimarySheets<V: View>(to content: V) -> some View {
        content
            .sheet(isPresented: $showingMacroConsole) { MacroConsoleView() }
            .sheet(isPresented: $showingTextMode) { TextModeView() }
            .sheet(isPresented: $showingGestures) { GesturesView() }
            .sheet(isPresented: $showingQuickPrefs) {
                QuickPrefsView()
                    .environmentObject(bridge)
            }
            .sheet(isPresented: $showingMinimap) {
                MinimapView()
                    .environmentObject(bridge)
            }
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
                    WorldInputSettingsView(controller: bridge.worldInputController) { next in
                        _ = bridge.applyWorldInputConfig(next)
                    }
                }
            }
            .sheet(isPresented: $showingClientAo) {
                ClientAoSettingsView(store: clientAoStore, adapter: clientAoAdapter)
            }
            .sheet(isPresented: $showingShadowDetail) { SpotShadowView() }
            .sheet(isPresented: $showingGraphicsSettings) {
                GraphicsSettingsView()
                    .environmentObject(bridge)
            }
            .sheet(isPresented: $showingGlow) {
                GlowSettingsView()
                    .environmentObject(bridge)
            }
            .sheet(isPresented: $showingAssetStreaming) { AssetStreamingView() }
            .sheet(isPresented: $showingCache) {
                CacheSettingsView()
                    .environmentObject(bridge)
            }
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
            .sheet(isPresented: $showingUpdates) { UpdateSettingsView(controller: bridge.updates) }
            .sheet(isPresented: $showingBalance) { BalanceAndPaymentsView() }
            .sheet(isPresented: $showingGroups) {
                GroupChatView()
                    .environmentObject(bridge)
            }
            .sheet(isPresented: $showingSavedAccounts) {
                SavedAccountsSheet()
                    .environmentObject(bridge)
            }
            .sheet(isPresented: $showingChatLogs) {
                ChatLogHistoryView()
                    .environmentObject(bridge)
            }
            .sheet(isPresented: $showingInventory) {
                InventoryView()
                    .environmentObject(bridge)
            }
            .sheet(isPresented: $showingAssetUpload) {
                AssetUploadView()
                    .environmentObject(bridge)
            }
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

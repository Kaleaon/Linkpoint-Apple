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
                // Accessibility reduce motion (U-74): the saved
                // in-app reduce-motion toggle, published for UI
                // transition gates to combine with the iOS
                // system setting.
                .environment(\.linkpointReduceMotion, bridge.accessibilitySettings.reduceMotion)
                // Preference-gated haptics: flows the persisted
                // Graphics & Quality haptic toggle to all SwiftUI
                // controls and presented sheets.
                .environment(\.hapticsEnabled, bridge.graphicsRenderPreferences.hapticFeedbackEnabled)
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
/// (`DockedSessionHost`) instead of `SessionShellHost`.
/// The flag is read here, in `body` — SwiftUI re-evaluates this
/// branch when the observed session state changes, i.e. at
/// login/logout, so the read is a session-window-build-time read
/// and the toggle takes effect at the next login, never
/// mid-session (D-O2-1/D-O2-2).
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
            SessionShellHost(session: session)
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
    /// Wired (15): world_3d (honest not-landed placeholder — the
    /// 3D view has not landed on iOS yet, M5.1 carried), chat
    /// (`LocalChatPanelView`: scrollable local transcript +
    /// speech-range/channel composer), chat.im (`MessagesPanelView`:
    /// 1-on-1 IM threads + `DetachedConversationSheet` host), radar,
    /// map, offers, groups, inventory, outfits, asset_upload, settings
    /// (the T125.1 toggle pane itself), automation, text_mode, camera,
    /// voice.
    ///
    /// Every other unwired tab id has no iOS view yet and rides the
    /// MORE · LEGACY list until its O4 migration; the adapter's
    /// guarded-builder placeholder (D-O2-IOS-7) covers any panel
    /// raised before then.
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
            "chat": { AnyView(LocalChatPanelView()) },
            "chat.im": { AnyView(MessagesPanelView()) },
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

/// Placeholder for the connected state: agent name, region and a
/// logout button. The world view replaces this in a later milestone.
struct ConnectedView: View {
    let session: ConnectedSession
    @EnvironmentObject private var bridge: SessionBridge
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @State private var showingMacroConsole = false
    @State private var showingTextMode = false
    /// The Gestures sheet (mirror cycle 151, Android b5d51ec9):
    /// the GESTURES chip's iOS translation — a button beside
    /// "Text mode" opening the gesture list as its own sheet,
    /// instead of buried in TextModeView's Gestures section.
    @State private var showingGestures = false
    @State private var showingRadar = false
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
    @State private var showingMessages = false
    /// The Saved Accounts sheet (mirror cycle 341, Android
    /// a60b1d1c): the Alt Switcher — switch/remove saved
    /// accounts from inside the session.
    @State private var showingSavedAccounts = false
    /// The Chat Logs sheet (mirror cycle 340, Android a60b1d1c):
    /// the "Logs" chip's iOS translation — a button beside
    /// "Groups" opening the searchable transcript history.
    @State private var showingChatLogs = false
    @State private var showingInventory = false
    @State private var showingOutfits = false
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

    /// Whether periodic teleport session polling should be active.
    /// Flipping to `false` (on disconnect, cancel, or core auto-clear)
    /// cancels the sheet's structured `.task(id:)` polling loop.
    private var teleportPollActive: Bool {
        isConnected && bridge.teleportSession != nil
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
                        Button(AppLocalization.string(.commonDismiss, locale: locale)) { bridge.dismissRenderFallbackNotice() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("render_fallback_dismiss_button")
                        Button(AppLocalization.string(.shellActionOpenGraphicsSettings, locale: locale)) {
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
        Button(AppLocalization.string(.shellActionAutomation, locale: locale)) { showingMacroConsole = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionTextMode, locale: locale)) { showingTextMode = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionGestures, locale: locale)) { showingGestures = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("session_gestures_button")
        Button("Radar") { showingRadar = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("session_radar_button")
        Button(AppLocalization.string(.shellActionMinimap, locale: locale)) { showingMinimap = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionCamera, locale: locale)) { showingCamera = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionQuickPrefs, locale: locale)) { showingQuickPrefs = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("world_quick_prefs_chip")
        Button(AppLocalization.string(.shellActionDirector, locale: locale)) { showingDirector = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionLod, locale: locale)) { showingLodSettings = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionVoiceModeration, locale: locale)) { showingVoiceModeration = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionPrivacy, locale: locale)) { showingPrivacy = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
    }

    @ViewBuilder
    private var settingsFeatureButtons: some View {
        Button(AppLocalization.string(.shellActionMotionSmoothing, locale: locale)) { showingMotionSmoothing = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellLanguageTitle, locale: locale)) { showingLanguage = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionAccessibility, locale: locale)) { showingAccessibility = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionControls, locale: locale)) { showingControls = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionAnimationOverrider, locale: locale)) { showingClientAo = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionShadowDetail, locale: locale)) { showingShadowDetail = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionGraphics, locale: locale)) { showingGraphicsSettings = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionGlowBloom, locale: locale)) { showingGlow = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionAssetStreaming, locale: locale)) { showingAssetStreaming = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionMessageRules, locale: locale)) { showingOmnifilter = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionBugReports, locale: locale)) { showingBugReports = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.screenDiagnostics, locale: locale)) { showingDiagnostics = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("session_diagnostics_button")
        Button(AppLocalization.string(.shellActionLocalRegion, locale: locale)) { showingLocalRegion = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionDockedLayout, locale: locale)) { showingDockedLayout = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
    }

    @ViewBuilder
    private var commerceAndFooterSection: some View {
        Button(AppLocalization.string(.shellAppearanceTitle, locale: locale)) { showingAppearance = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionUpdates, locale: locale)) { showingUpdates = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.screenCache, locale: locale)) { showingCache = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.screenGroups, locale: locale)) { showingGroups = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Messages") { showingMessages = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .frame(minHeight: 44)
            .accessibilityIdentifier("session_messages_button")
        Button(AppLocalization.string(.shellActionSavedAccounts, locale: locale)) { showingSavedAccounts = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.shellActionChatLogs, locale: locale)) { showingChatLogs = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button(AppLocalization.string(.screenInventory, locale: locale)) { showingInventory = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        Button("Outfits") { showingOutfits = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("more_item_outfits")
        Button(AppLocalization.string(.shellActionUpload, locale: locale)) { showingAssetUpload = true }
            .buttonStyle(.bordered)
            .controlSize(.large)
        PendingOffersBannerView()
        LocalChatPanelView(transcriptHeight: 220)
        Spacer()
        Button(AppLocalization.string(.shellActionLogOut, locale: locale), role: .destructive) {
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
            .sheet(isPresented: $showingRadar) {
                NavigationStack {
                    RadarScreenView()
                        .navigationTitle("Radar")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showingRadar = false }
                            }
                        }
                }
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
                    WorldInputSettingsView(
                        controller: bridge.worldInputController,
                        onChange: { next in
                            _ = bridge.applyWorldInputConfig(next)
                        },
                        onControlStyleChange: { next in
                            bridge.setMovementControlStyle(next)
                        }
                    )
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
            .sheet(isPresented: $showingMessages) {
                NavigationStack {
                    MessagesPanelView()
                        .environmentObject(bridge)
                        .navigationTitle("Messages")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showingMessages = false }
                                    .frame(minHeight: 44)
                            }
                        }
                }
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
            .sheet(isPresented: $showingOutfits) {
                OutfitsView()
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
                    .task(id: teleportPollActive) {
                        guard teleportPollActive else { return }
                        bridge.refreshTeleportSession()
                        while !Task.isCancelled && isConnected && bridge.teleportSession != nil {
                            do {
                                try await Task.sleep(for: .milliseconds(250))
                            } catch {
                                break
                            }
                            guard !Task.isCancelled && isConnected && bridge.teleportSession != nil else {
                                break
                            }
                            bridge.refreshTeleportSession()
                        }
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

// MARK: - Six-tab session shell host

/// Sheets launched directly from `SessionShellHost` (header actions,
/// More hub routes, render-fallback CTA, and unavailable notices).
private enum SessionShellSheet: Identifiable {
    case balance
    case appearance
    case presenceSettings
    case savedAccounts
    case inventory
    case groups
    case gestures
    case assetUpload
    case controls
    case diagnostics
    case sound
    case settings
    case graphicsSettings
    case unavailable(UnavailableFeatureNotice)

    var id: String {
        switch self {
        case .balance: return "balance"
        case .appearance: return "appearance"
        case .presenceSettings: return "presenceSettings"
        case .savedAccounts: return "savedAccounts"
        case .inventory: return "inventory"
        case .groups: return "groups"
        case .gestures: return "gestures"
        case .assetUpload: return "assetUpload"
        case .controls: return "controls"
        case .diagnostics: return "diagnostics"
        case .sound: return "sound"
        case .settings: return "settings"
        case .graphicsSettings: return "graphicsSettings"
        case .unavailable(let notice): return "unavailable-\(notice.id)"
        }
    }
}

/// Default connected root for iOS: mounts `AppContentDispatcherView`
/// with live `SessionBridge` inputs, hosts `PendingOffersBannerView`
/// and the render-fallback notice, runs `refreshSessionStateOnAppear`,
/// and attaches all session-level modal prompts (teleport progress,
/// script dialogs, L$ payments, and external SLurl confirmation).
struct SessionShellHost: View {
    let session: ConnectedSession
    @EnvironmentObject private var bridge: SessionBridge
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.linkpointTheme) private var theme

    @State private var activeSheet: SessionShellSheet?

    private var isConnected: Bool {
        if case .connected = bridge.state { return true }
        return false
    }

    private var teleportPollActive: Bool {
        isConnected && bridge.teleportSession != nil
    }

    private var compactBalanceText: String {
        if let balance = bridge.lindenBalance {
            return "L$ \(balance)"
        }
        return "L$ —"
    }

    private var shellTitle: String {
        if let region = session.regionName, !region.isEmpty {
            return region
        }
        return "Linkpoint"
    }

    private var shellSubtitle: String {
        if let region = session.regionName, !region.isEmpty {
            return session.displayName
        }
        return "Session \(session.sessionId.prefix(8))…"
    }

    private var gridLabel: String {
        SessionBridge.grid(forKey: bridge.lastGridKey).label
    }

    private var radarYawDegrees: CGFloat {
        CGFloat(-Double(bridge.movementBodyYaw) * 180.0 / .pi)
    }

    private var shellInputs: AppContentShellInputs {
        AppContentShellInputs(
            title: shellTitle,
            subtitle: shellSubtitle,
            balance: compactBalanceText,
            canGoBack: false,
            canGoForward: false,
            savedAccountCount: bridge.savedProfiles.count,
            accountLabel: bridge.chatLogAccountLabel,
            gridLabel: gridLabel,
            isKeyboardVisible: false,
            onOpenBalance: {
                bridge.refreshLindenBalance()
                activeSheet = .balance
            },
            onOpenMyProfile: {
                activeSheet = .unavailable(.profile)
            },
            onOpenAppearance: {
                activeSheet = .appearance
            },
            onLogout: {
                bridge.logout()
            },
            onSelectPresence: { next in
                bridge.setPresenceStatus(PresenceStatus(next))
            },
            onTeleportBack: {},
            onTeleportForward: {},
            onOpenAltSwitcher: {
                activeSheet = .savedAccounts
            },
            onOpenPresenceSettings: {
                activeSheet = .presenceSettings
            }
        )
    }

    private var moreInputs: MoreMountInputs {
        MoreMountInputs(
            accountLabel: bridge.chatLogAccountLabel,
            presenceStatus: bridge.presenceConfig.status.morePresenceStatus,
            onOpenProfile: {
                activeSheet = .unavailable(.profile)
            },
            onOpenScreen: { screen in
                handleMoreScreen(screen)
            }
        )
    }

    private var radarInputs: RadarMountInputs {
        RadarMountInputs(
            yawDegrees: radarYawDegrees,
            selfPoint: CGPoint(x: 0.5, y: 0.5),
            showMapBackdrop: false
        )
    }

    var body: some View {
        let content = VStack(spacing: 0) {
            PendingOffersBannerView()
            if bridge.renderBackendStatus.showFallbackBanner {
                renderFallbackBanner
            }
            AppContentDispatcherView(
                layout: bridge.appearanceTheme.layout,
                radar: radarInputs,
                more: moreInputs,
                shell: shellInputs
            )
        }
        .background(theme.scheme.background.color)
        .onAppear(perform: refreshSessionStateOnAppear)
        .onChange(of: bridge.groupTarget) { _, target in
            if target != nil {
                activeSheet = .groups
            }
        }
        .sheet(item: $activeSheet) { sheet in
            sheetContent(for: sheet)
        }

        return applySessionPrompts(to: content)
    }

    @ViewBuilder
    private var renderFallbackBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(bridge.renderBackendStatus.fallbackReason ?? "Running on Reduced Metal.")
                .linkpointFont(13)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Dismiss") { bridge.dismissRenderFallbackNotice() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("render_fallback_dismiss_button")
                Button("Open Graphics Settings") {
                    bridge.dismissRenderFallbackNotice()
                    activeSheet = .graphicsSettings
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(minHeight: 44)
                .accessibilityIdentifier("render_fallback_settings_button")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(theme.scheme.surfaceContainerHigh.color)
        .accessibilityIdentifier("render_fallback_banner")
        .id(bridge.renderBackend)
    }

    private func handleMoreScreen(_ screen: MoreScreen) {
        switch screen.route {
        case .inventory:
            activeSheet = .inventory
        case .groups:
            activeSheet = .groups
        case .gestures:
            activeSheet = .gestures
        case .assetUpload:
            activeSheet = .assetUpload
        case .controls:
            activeSheet = .controls
        case .diagnostics:
            activeSheet = .diagnostics
        case .sound:
            activeSheet = .sound
        case .settings:
            activeSheet = .settings
        case .unavailable(let unbuilt):
            activeSheet = .unavailable(UnavailableFeatureNotice.forScreen(unbuilt))
        }
    }

    @ViewBuilder
    private func sheetContent(for sheet: SessionShellSheet) -> some View {
        switch sheet {
        case .balance:
            BalanceAndPaymentsView()
                .environmentObject(bridge)
        case .appearance:
            AppearanceView()
                .environmentObject(bridge)
        case .presenceSettings:
            PresenceSettingsView(config: bridge.presenceConfig)
                .environmentObject(bridge)
        case .savedAccounts:
            SavedAccountsSheet()
                .environmentObject(bridge)
        case .inventory:
            InventoryView()
                .environmentObject(bridge)
        case .groups:
            GroupChatView()
                .environmentObject(bridge)
        case .gestures:
            GesturesView()
                .environmentObject(bridge)
        case .assetUpload:
            AssetUploadView()
                .environmentObject(bridge)
        case .controls:
            NavigationStack {
                WorldInputSettingsView(controller: bridge.worldInputController) { next in
                    _ = bridge.applyWorldInputConfig(next)
                }
            }
        case .diagnostics:
            DiagnosticsSummaryView(regionName: session.regionName ?? "")
                .environmentObject(bridge)
        case .sound:
            VoiceModerationView()
                .environmentObject(bridge)
        case .settings:
            SettingsHubView(session: session)
                .environmentObject(bridge)
                .environmentObject(clientAoStore)
                .environmentObject(clientAoAdapter)
        case .graphicsSettings:
            GraphicsSettingsView()
                .environmentObject(bridge)
        case .unavailable(let notice):
            UnavailableFeatureSheetView(notice: notice)
        }
    }

    private func refreshSessionStateOnAppear() {
        bridge.refreshVoiceAvailability()
        bridge.refreshModerationContext()
        bridge.refreshVoiceParticipants()
        bridge.refreshNearbyRecordingConsent()
        bridge.refreshScriptDialogs()
        bridge.refreshGroupChat()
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
                    .task(id: teleportPollActive) {
                        guard teleportPollActive else { return }
                        bridge.refreshTeleportSession()
                        while !Task.isCancelled && isConnected && bridge.teleportSession != nil {
                            do {
                                try await Task.sleep(for: .milliseconds(250))
                            } catch {
                                break
                            }
                            guard !Task.isCancelled && isConnected && bridge.teleportSession != nil else {
                                break
                            }
                            bridge.refreshTeleportSession()
                        }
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

    private func externalTeleportMessage(for dest: SlurlDestination) -> String {
        var parts = [dest.toDisplayLabel()]
        if let host = dest.gridHost, !host.isEmpty {
            parts.append("Grid host: \(host)")
        }
        parts.append("An external link requested an in-world teleport to this region and coordinates. Confirm to teleport now.")
        return parts.joined(separator: "\n")
    }
}

// MARK: - Categorized Settings Hub

private enum SettingsHubSheet: String, Identifiable {
    case appearance
    case language
    case accessibility
    case dockedLayout
    case graphics
    case shadowDetail
    case glow
    case lod
    case motionSmoothing
    case assetStreaming
    case quickPrefs
    case camera
    case controls
    case clientAo
    case gestures
    case minimap
    case groups
    case chatLogs
    case omnifilter
    case voiceModeration
    case privacy
    case macroConsole
    case textMode
    case director
    case assetUpload
    case balance
    case inventory
    case presenceSettings
    case savedAccounts
    case diagnostics
    case bugReports
    case localRegion
    case cache
    case updates

    var id: String { rawValue }
}

/// Categorized Settings & Tools hub launched from `MoreScreen.settings`.
/// Exposes every feature and settings sheet previously presented from
/// `ConnectedView` so zero capabilities are hidden by the six-tab shell.
struct SettingsHubView: View {
    let session: ConnectedSession
    @EnvironmentObject private var bridge: SessionBridge
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme

    @State private var activeSheet: SettingsHubSheet?

    private var lindenBalanceRowTitle: String {
        if let balance = bridge.lindenBalance {
            return "L$ Balance — L$ \(balance)"
        }
        return "L$ Balance — L$ —"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Appearance & Interface") {
                    row("Appearance", systemImage: "paintpalette.fill") { activeSheet = .appearance }
                    row("Language", systemImage: "globe") { activeSheet = .language }
                    row("Accessibility", systemImage: "figure.roll") { activeSheet = .accessibility }
                    row("Docked layout", systemImage: "rectangle.split.2x2") { activeSheet = .dockedLayout }
                }

                Section("Graphics & Rendering") {
                    row("Graphics", systemImage: "sparkles.tv") { activeSheet = .graphics }
                    row("Shadow detail", systemImage: "shadow") { activeSheet = .shadowDetail }
                    row("Glow / bloom", systemImage: "sun.max.fill") { activeSheet = .glow }
                    row("LOD", systemImage: "slider.horizontal.3") { activeSheet = .lod }
                    row("Motion smoothing", systemImage: "waveform.path") { activeSheet = .motionSmoothing }
                    row("Asset streaming", systemImage: "arrow.down.circle") { activeSheet = .assetStreaming }
                }

                Section("World & Avatar") {
                    row("Quick-Prefs", systemImage: "dial.medium", identifier: "world_quick_prefs_chip") {
                        activeSheet = .quickPrefs
                    }
                    row("Camera", systemImage: "camera.fill") { activeSheet = .camera }
                    row("Controls", systemImage: "gamecontroller.fill") { activeSheet = .controls }
                    row("Animation overrider", systemImage: "figure.walk") { activeSheet = .clientAo }
                    row("Gestures", systemImage: "mic.fill", identifier: "session_gestures_button") {
                        activeSheet = .gestures
                    }
                    row("Minimap", systemImage: "map.fill") { activeSheet = .minimap }
                }

                Section("Communication & Privacy") {
                    row("Groups", systemImage: "person.3.fill") { activeSheet = .groups }
                    row("Chat logs", systemImage: "text.alignleft") { activeSheet = .chatLogs }
                    row("Message rules", systemImage: "line.3.horizontal.decrease.circle") {
                        activeSheet = .omnifilter
                    }
                    row("Voice moderation", systemImage: "speaker.wave.2.fill") {
                        activeSheet = .voiceModeration
                    }
                    row("Privacy", systemImage: "hand.raised.fill") { activeSheet = .privacy }
                }

                Section("Tools & Automation") {
                    row("Automation (/lua)", systemImage: "terminal.fill") { activeSheet = .macroConsole }
                    row("Text mode", systemImage: "doc.plaintext") { activeSheet = .textMode }
                    row("Director", systemImage: "film.fill") { activeSheet = .director }
                    row("Upload", systemImage: "square.and.arrow.up") { activeSheet = .assetUpload }
                }

                Section("Account & Commerce") {
                    row(lindenBalanceRowTitle, systemImage: "creditcard.fill") {
                        bridge.refreshLindenBalance()
                        activeSheet = .balance
                    }
                    row("Inventory", systemImage: "archivebox.fill") { activeSheet = .inventory }
                    row("Presence & Auto-Reply", systemImage: "person.badge.clock") {
                        activeSheet = .presenceSettings
                    }
                    row("Saved accounts", systemImage: "arrow.triangle.2.circlepath") {
                        activeSheet = .savedAccounts
                    }
                    Button(role: .destructive) {
                        dismiss()
                        bridge.logout()
                    } label: {
                        Label("Log out", systemImage: "rectangle.portrait.and.arrow.right")
                            .frame(minHeight: 44)
                    }
                }

                Section("System & Diagnostics") {
                    row("Diagnostics", systemImage: "waveform.path.ecg", identifier: "session_diagnostics_button") {
                        activeSheet = .diagnostics
                    }
                    row("Bug reports", systemImage: "ladybug.fill") { activeSheet = .bugReports }
                    row("Local Region", systemImage: "house.fill") { activeSheet = .localRegion }
                    row("Cache", systemImage: "internaldrive") { activeSheet = .cache }
                    row("Updates", systemImage: "arrow.triangle.2.circlepath.circle") { activeSheet = .updates }
                }
            }
            .navigationTitle(theme.header("Settings & Tools"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("settings_hub_done_button")
                }
            }
            .sheet(item: $activeSheet) { sheet in
                destinationView(for: sheet)
            }
        }
        .accessibilityIdentifier("settings_hub_view")
    }

    private func row(
        _ title: String,
        systemImage: String,
        identifier: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier ?? "settings_hub_\(title.lowercased().replacingOccurrences(of: " ", with: "_"))")
    }

    @ViewBuilder
    private func destinationView(for sheet: SettingsHubSheet) -> some View {
        switch sheet {
        case .appearance:
            AppearanceView()
                .environmentObject(bridge)
        case .language:
            LanguageSettingsView()
                .environmentObject(bridge)
        case .accessibility:
            AccessibilitySettingsView()
                .environmentObject(bridge)
        case .dockedLayout:
            NavigationStack { DockedLayoutSettingsView() }
        case .graphics:
            GraphicsSettingsView()
                .environmentObject(bridge)
        case .shadowDetail:
            SpotShadowView()
                .environmentObject(bridge)
        case .glow:
            GlowSettingsView()
                .environmentObject(bridge)
        case .lod:
            LodSettingsView()
                .environmentObject(bridge)
        case .motionSmoothing:
            MotionInterpolationView()
                .environmentObject(bridge)
        case .assetStreaming:
            AssetStreamingView()
                .environmentObject(bridge)
        case .quickPrefs:
            QuickPrefsView()
                .environmentObject(bridge)
        case .camera:
            CameraView()
                .environmentObject(bridge)
        case .controls:
            NavigationStack {
                WorldInputSettingsView(controller: bridge.worldInputController) { next in
                    _ = bridge.applyWorldInputConfig(next)
                }
            }
        case .clientAo:
            ClientAoSettingsView(store: clientAoStore, adapter: clientAoAdapter)
        case .gestures:
            GesturesView()
                .environmentObject(bridge)
        case .minimap:
            MinimapView()
                .environmentObject(bridge)
        case .groups:
            GroupChatView()
                .environmentObject(bridge)
        case .chatLogs:
            ChatLogHistoryView()
                .environmentObject(bridge)
        case .omnifilter:
            OmnifilterSettingsView()
                .environmentObject(bridge)
        case .voiceModeration:
            VoiceModerationView()
                .environmentObject(bridge)
        case .privacy:
            RecordingConsentView()
                .environmentObject(bridge)
        case .macroConsole:
            MacroConsoleView()
                .environmentObject(bridge)
        case .textMode:
            TextModeView()
                .environmentObject(bridge)
        case .director:
            DirectorView()
                .environmentObject(bridge)
        case .assetUpload:
            AssetUploadView()
                .environmentObject(bridge)
        case .balance:
            BalanceAndPaymentsView()
                .environmentObject(bridge)
        case .inventory:
            InventoryView()
                .environmentObject(bridge)
        case .presenceSettings:
            PresenceSettingsView(config: bridge.presenceConfig)
                .environmentObject(bridge)
        case .savedAccounts:
            SavedAccountsSheet()
                .environmentObject(bridge)
        case .diagnostics:
            DiagnosticsSummaryView(regionName: session.regionName ?? "")
                .environmentObject(bridge)
        case .bugReports:
            BugReportsView()
                .environmentObject(bridge)
        case .localRegion:
            LocalRegionView()
                .environmentObject(bridge)
        case .cache:
            CacheSettingsView()
                .environmentObject(bridge)
        case .updates:
            UpdateSettingsView(controller: bridge.updates)
        }
    }
}

// MARK: - Unavailable destination notice sheet

/// Explicit, accessible notice presented for unbuilt `MoreScreen`
/// destinations and `onOpenProfile` so no tap ever fails silently.
struct UnavailableFeatureSheetView: View {
    let notice: UnavailableFeatureNotice
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Spacer()
                Image(systemName: notice.sfSymbol)
                    .font(.system(size: 44))
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityHidden(true)
                Text(notice.title)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                if !notice.subtitle.isEmpty {
                    Text(notice.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Text(notice.message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("unavailable_destination_dismiss_button")
            }
            .padding(.vertical, 24)
            .navigationTitle("Not Available Yet")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .accessibilityIdentifier("unavailable_destination_sheet")
    }
}

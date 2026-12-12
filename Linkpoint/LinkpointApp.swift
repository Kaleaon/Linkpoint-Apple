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

@main
struct LinkpointApp: App {
    @State private var bridge = SessionBridge()
    @StateObject private var navigationCoordinator = NavigationCoordinator()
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
                .environment(bridge)
                .environmentObject(bridge.launchModals)
                .environmentObject(navigationCoordinator)
                .environmentObject(clientAoStore)
                .environmentObject(clientAoAdapter)
                .onAppear {
                    navigationCoordinator.attach(driver: SessionBridgeNavigationDriver(bridge: bridge))
                    bridge.onManualMovement = { [weak navigationCoordinator] forward, strafe, up, turn in
                        navigationCoordinator?.noteManualMovement(forward: forward, strafe: strafe, up: up, turn: turn)
                    }
                    navigationCoordinator.setForegroundActive(scenePhase == .active)
                }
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
                        navigationCoordinator.attach(driver: SessionBridgeNavigationDriver(bridge: bridge))
                        navigationCoordinator.syncFromDriver()
                    } else {
                        clientAoAdapter.detach()
                        clientAoStore.setAccount(nil)
                        navigationCoordinator.resetForDisconnect()
                    }
                }
                .onChange(of: bridge.teleportSession) { _, session in
                    navigationCoordinator.observeTeleportUpdate(session)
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
                // Large scale on top of it. `.linkpointFont(.body)`
                // sits inside the environment provider so it
                // reads the live multiplier and cascades scaled
                // body text to unstyled Text, Toggle, Picker,
                // Button, and LabeledContent controls.
                .linkpointFont(.body)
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
            navigationCoordinator.setForegroundActive(phase == .active)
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
    @Environment(SessionBridge.self) private var bridge

    var body: some View {
        Group {
            if let activeSession = bridge.activeShellSession {
                connectedShell(for: activeSession)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if case .disconnected(let disconnected) = bridge.state {
                            ReconnectRecoveryBannerView(disconnected: disconnected)
                        }
                    }
            } else if bridge.isAutoReconnecting {
                ReconnectingView(
                    statusText: bridge.reconnectingStatusText,
                    attempt: bridge.reconnectingAttempt,
                    maxAttempts: BackgroundSessionPolicy.maxAutoReloginAttempts,
                    onCancel: { bridge.logout() }
                )
            } else {
                LoginView()
            }
        }
        // App Store update gate (mirror cycle 76): the throttled
        // launch check + the update alert, attached at the root so
        // it pops on the login screen as well as in session,
        // coordinated with LoginView's post-crash sheet.
        .appUpdateGate(bridge.updates, coordinator: bridge.launchModals)
        // Non-conflicting root teleport overlay: surfaces teleport
        // progress across connected screens without fighting sheets.
        .teleportProgressOverlay()
    }

    @ViewBuilder
    private func connectedShell(for session: ConnectedSession) -> some View {
        if DockedLayoutFlag.isEnabled() {
            DockedSessionHost(
                session: session,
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
    @Environment(SessionBridge.self) private var bridge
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
                Text(LocalizedStringKey("settings.reconnect_grid"))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                    .accessibilityIdentifier("reconnect_banner_title")
            }

            if let reasonKey = disconnected.reasonKey {
                Text(LocalizedStringKey(reasonKey))
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let errorMessage = disconnected.errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .linkpointFont(.footnote)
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
                    Text(LocalizedStringKey("offlinegrid.retry_reconnection"))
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
                    Text(LocalizedStringKey("shell.connected.log_out"))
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
        String(localized: "shell.reconnecting.attempt", locale: locale)
            .substitutingPlaceholders([
                "attempt": "\(attempt)",
                "maxAttempts": "\(maxAttempts)",
            ])
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            ProgressView()
                .controlSize(.large)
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
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.scheme.background.color.ignoresSafeArea())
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
/// Shared session chrome applied to both `ConnectedView` and
/// `DockedSessionHost`: runs the initial session-state refresh on
/// appear, observes `bridge.groupTarget`, and attaches all four
/// session-level prompts (teleport progress sheet, script dialog
/// sheet, L$ payment modal sheet, and external SLurl confirm alert).
struct SessionChromeModifier: ViewModifier {
    @Environment(SessionBridge.self) private var bridge
    let onGroupTarget: () -> Void

    private var isConnected: Bool {
        if case .connected = bridge.state { return true }
        return false
    }

    private var teleportPollActive: Bool {
        isConnected && bridge.teleportSession != nil
    }

    func body(content: Content) -> some View {
        content
            .onAppear(perform: refreshSessionStateOnAppear)
            .onChange(of: bridge.groupTarget) { _, target in
                if target != nil {
                    onGroupTarget()
                }
            }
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

    private func refreshSessionStateOnAppear() {
        bridge.refreshVoiceAvailability()
        bridge.refreshModerationContext()
        bridge.refreshVoiceParticipants()
        bridge.refreshNearbyRecordingConsent()
        bridge.refreshScriptDialogs()
        bridge.refreshGroupChat()
        bridge.refreshLindenBalance()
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

private extension View {
    func sessionChrome(onGroupTarget: @escaping () -> Void) -> some View {
        modifier(SessionChromeModifier(onGroupTarget: onGroupTarget))
    }
}

/// Grouped settings and feature launcher hub for the docked window's
/// `settings` panel: hosts `DockedLayoutSettingsView` plus sheet
/// launchers for all settings and feature sheets from `ConnectedView`.
struct DockedSettingsHubView: View {
    let session: ConnectedSession
    @Environment(SessionBridge.self) private var bridge
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @State private var activeSheet: DockedSettingsSheet?

    private enum DockedSettingsSheet: String, Identifiable {
        case appearance
        case language
        case accessibility
        case savedAccounts
        case balance
        case graphics
        case shadowDetail
        case glow
        case lod
        case motionSmoothing
        case assetStreaming
        case quickPrefs
        case controls
        case clientAo
        case gestures
        case director
        case localRegion
        case privacy
        case omnifilter
        case chatLogs
        case cache
        case diagnostics
        case bugReports
        case updates

        var id: String { rawValue }
    }

    private var lindenBalanceLabel: String {
        if let balance = bridge.lindenBalance {
            return "L$ Balance — L$ \(balance)"
        }
        return "L$ Balance — L$ —"
    }

    var body: some View {
        Form {
            Section("Layout & Session") {
                NavigationLink("Docked layout") {
                    DockedLayoutSettingsView()
                }
                Button("Appearance") { activeSheet = .appearance }
                Button("Language") { activeSheet = .language }
                Button("Accessibility") { activeSheet = .accessibility }
                Button("Saved accounts") { activeSheet = .savedAccounts }
                Button(lindenBalanceLabel) {
                    bridge.refreshLindenBalance()
                    activeSheet = .balance
                }
                .accessibilityIdentifier("docked_settings_balance_button")
            }

            Section("Graphics & Rendering") {
                Button("Graphics") { activeSheet = .graphics }
                Button("Shadow detail") { activeSheet = .shadowDetail }
                Button("Glow / bloom") { activeSheet = .glow }
                Button("LOD") { activeSheet = .lod }
                Button("Motion smoothing") { activeSheet = .motionSmoothing }
                Button("Asset streaming") { activeSheet = .assetStreaming }
            }

            Section("Controls & World") {
                Button("Quick-Prefs") { activeSheet = .quickPrefs }
                Button("Controls") { activeSheet = .controls }
                Button("Animation overrider") { activeSheet = .clientAo }
                Button("Gestures") { activeSheet = .gestures }
                Button("Director") { activeSheet = .director }
                Button("Local Region") { activeSheet = .localRegion }
            }

            Section("Chat & Privacy") {
                Button("Privacy") { activeSheet = .privacy }
                Button("Message rules") { activeSheet = .omnifilter }
                Button("Chat logs") { activeSheet = .chatLogs }
            }

            Section("System & Diagnostics") {
                Button("Cache") { activeSheet = .cache }
                Button("Diagnostics") { activeSheet = .diagnostics }
                Button("Bug reports") { activeSheet = .bugReports }
                Button("Updates") { activeSheet = .updates }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            sheetView(for: sheet)
        }
    }

    @ViewBuilder
    private func sheetView(for sheet: DockedSettingsSheet) -> some View {
        switch sheet {
        case .appearance:
            AppearanceView()
        case .language:
            LanguageSettingsView()
        case .accessibility:
            AccessibilitySettingsView()
        case .savedAccounts:
            SavedAccountsSheet()
                .environment(bridge)
        case .balance:
            BalanceAndPaymentsView()
        case .graphics:
            GraphicsSettingsView()
                .environment(bridge)
        case .shadowDetail:
            SpotShadowView()
        case .glow:
            GlowSettingsView()
                .environment(bridge)
        case .lod:
            LodSettingsView()
        case .motionSmoothing:
            MotionInterpolationView()
        case .assetStreaming:
            AssetStreamingView()
        case .quickPrefs:
            QuickPrefsView()
                .environment(bridge)
        case .controls:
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
        case .clientAo:
            ClientAoSettingsView(store: clientAoStore, adapter: clientAoAdapter)
        case .gestures:
            GesturesView()
        case .director:
            DirectorView()
        case .localRegion:
            LocalRegionView()
        case .privacy:
            RecordingConsentView()
        case .omnifilter:
            OmnifilterSettingsView()
        case .chatLogs:
            ChatLogHistoryView()
                .environment(bridge)
        case .cache:
            CacheSettingsView()
                .environment(bridge)
        case .diagnostics:
            DiagnosticsSummaryView(regionName: session.regionName ?? "")
        case .bugReports:
            BugReportsView()
        case .updates:
            UpdateSettingsView(controller: bridge.updates)
        }
    }
}

struct DockedSessionHost: View {
    let session: ConnectedSession
    @StateObject private var window: DockedSessionWindow
    @Environment(SessionBridge.self) private var bridge

    init(session: ConnectedSession, layoutPackKey: String) {
        self.session = session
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
            panelBuilders: Self.panelBuilders(session: session),
            onStateChange: {
                DockedSessionWindow.saveLayoutState($0)
            },
            onRaiseGroups: { ref.window?.raisePanel("groups") }
        )
        ref.window = window
        _window = StateObject(wrappedValue: window)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !bridge.viewerNotices.isEmpty {
                ViewerNoticeBannerView()
                    .padding(.horizontal)
                    .padding(.top, 8)
            }
            DockedSessionView(window: window)
        }
        .sessionChrome {
            window.raisePanel("groups")
        }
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
    /// carried). Views read the session bridge from the
    /// environment, which flows down from `LinkpointApp`'s
    /// `.environment(bridge)`.
    ///
    /// Wired (19): world_3d (honest not-landed placeholder — the
    /// 3D view has not landed on iOS yet, M5.1 carried), chat
    /// (`LocalChatPanelView`: scrollable local transcript +
    /// speech-range/channel composer), chat.im (`MessagesPanelView`:
    /// 1-on-1 IM threads + `DetachedConversationSheet` host), radar,
    /// map, offers, groups, inventory, outfits, asset_upload,
    /// settings (`DockedSettingsHubView`), cache (`CacheSettingsView`),
    /// diagnostics (`DiagnosticsSummaryView`), transactions
    /// (`BalanceAndPaymentsView`), offline_grid (`LocalRegionView`),
    /// automation, text_mode, camera, voice.
    ///
    /// Every other unwired tab id has no iOS view yet and rides the
    /// MORE · LEGACY list until its O4 migration; the adapter's
    /// guarded-builder placeholder (D-O2-IOS-7) covers any panel
    /// raised before then.
    /// Poser / PhotoTools are NOT wired: their files are staged
    /// untracked pieces, not in the tree — referencing them
    /// would break the Xcode build.
    private static func panelBuilders(session: ConnectedSession) -> [String: () -> AnyView] {
        [
            "world_3d": {
                AnyView(
                    Text(LocalizedStringKey("shell.connected.world_placeholder"))
                        .accessibilityLabel(Text(LocalizedStringKey("shell.connected.world_placeholder_a11y"))))
            },
            "chat": { AnyView(LocalChatPanelView()) },
            "chat.im": { AnyView(MessagesPanelView()) },
            "radar": { AnyView(RadarScreenView()) },
            "map": { AnyView(MapTabView()) },
            "offers": { AnyView(PendingOffersBannerView()) },
            "groups": { AnyView(GroupChatView().environment(\.linkpointSheetPresentationContext, .dockedPanel)) },
            "inventory": { AnyView(InventoryView()) },
            "outfits": { AnyView(OutfitsView()) },
            "asset_upload": { AnyView(AssetUploadView().environment(\.linkpointSheetPresentationContext, .dockedPanel)) },
            "settings": { AnyView(DockedSettingsHubView(session: session)) },
            "cache": { AnyView(CacheSettingsView()) },
            "diagnostics": { AnyView(DiagnosticsSummaryView(regionName: session.regionName ?? "")) },
            "transactions": { AnyView(BalanceAndPaymentsView()) },
            "offline_grid": { AnyView(LocalRegionView()) },
            "automation": { AnyView(MacroConsoleView()) },
            "text_mode": { AnyView(TextModeView()) },
            "camera": { AnyView(CameraView()) },
            "voice": { AnyView(VoiceModerationView()) },
        ]
    }
}

/// Top-level tabs in the connected iOS session shell.
enum ConnectedTab: Hashable {
    case world
    case chat
    case inventory
    case settings
}

/// Secondary modal tools launched from compact triggers in the World
/// and Chat tabs, bound to a single `.sheet(item:)` modifier.
enum ActiveToolSheet: String, Identifiable, Hashable {
    case radar
    case minimap
    case camera
    case director
    case textMode
    case gestures
    case outfits
    case macroConsole
    case localRegion
    case quickPrefs
    case chatLogs

    var id: String { rawValue }
}

/// Sub-sections grouped inside the Chat tab.
private enum ChatWorkspaceSection: String, CaseIterable, Hashable {
    case local = "Local Chat"
    case messages = "Messages"
    case groups = "Groups"
}

/// Sub-sections grouped inside the Inventory tab.
private enum InventoryWorkspaceSection: String, CaseIterable, Hashable {
    case inventory = "Inventory"
    case upload = "Upload"
    case balance = "L$ Balance"
}

/// Navigation destinations inside `SettingsHubView`.
enum SettingsDestination: Hashable {
    case graphicsQuality
    case assetStreaming
    case cache
    case controls
    case clientAo
    case accessibility
    case language
    case voiceModeration
    case privacy
    case omnifilter
    case diagnostics
    case bugReports
    case updates
    case appearance
    case dockedLayout
    case backgroundSession
    case savedAccounts
}

/// Root prompt presenter mounted above the connected `TabView`.
/// Tracks `bridge.teleportSession`, `bridge.pendingTeleportPrompt`,
/// `bridge.paymentTarget`, and `bridge.scriptDialogs` in a priority
/// queue (`SessionPromptRouter`) and presents prompts via
/// `.fullScreenCover` / `.alert`, yielding any open secondary tool
/// sheet so active sheets or Settings navigation never suppress live
/// prompts.
struct SessionPromptPresenter<Content: View>: View {
    @Environment(SessionBridge.self) private var bridge
    @Environment(\.locale) private var locale
    @Binding var activeToolSheet: ActiveToolSheet?
    @Binding var isWaitingForToolSheetDismiss: Bool
    @ViewBuilder let content: () -> Content

    @State private var router = SessionPromptRouter()
    @State private var presentedCoverPrompt: SessionPromptKind?
    @State private var showingExternalTeleportAlert = false

    private var isConnected: Bool {
        if case .connected = bridge.state { return true }
        return false
    }

    /// Whether periodic teleport session polling should be active.
    /// Flipping to `false` (on disconnect, cancel, or core auto-clear)
    /// cancels the cover's structured `.task(id:)` polling loop.
    private var teleportPollActive: Bool {
        isConnected && bridge.teleportSession != nil
    }

    private var promptSignals: SessionPromptSignals {
        SessionPromptSignals(
            hasTeleportSession: bridge.teleportSession != nil,
            hasPendingTeleportPrompt: bridge.pendingTeleportPrompt != nil,
            hasPaymentTarget: bridge.paymentTarget != nil,
            hasScriptDialog: bridge.scriptDialogs.first != nil
        )
    }

    var body: some View {
        content()
            .onAppear { syncPromptPresentation() }
            .onChange(of: promptSignals) { _, _ in syncPromptPresentation() }
            .onChange(of: bridge.paymentTarget?.id) { _, _ in syncPromptPresentation() }
            .onChange(of: bridge.scriptDialogs.count) { _, _ in syncPromptPresentation() }
            .onChange(of: activeToolSheet) { _, _ in syncPromptPresentation() }
            .onChange(of: isWaitingForToolSheetDismiss) { _, _ in syncPromptPresentation() }
            .fullScreenCover(item: $presentedCoverPrompt, onDismiss: handleCoverDismiss) { kind in
                promptCoverContent(for: kind)
            }
            .alert(
                LocalizedStringKey("shell.connected.slurl_alert_title"),
                isPresented: $showingExternalTeleportAlert,
                presenting: bridge.pendingTeleportPrompt
            ) { dest in
                Button(LocalizedStringKey("common.cancel"), role: .cancel) {
                    bridge.dismissPendingTeleport()
                    syncPromptPresentation()
                }
                .accessibilityIdentifier("external_teleport_cancel")
                Button(LocalizedStringKey("screen.teleport")) {
                    bridge.confirmPendingTeleport()
                    syncPromptPresentation()
                }
                .accessibilityIdentifier("external_teleport_confirm")
            } message: { dest in
                Text(externalTeleportMessage(for: dest))
            }
    }

    @ViewBuilder
    private func promptCoverContent(for kind: SessionPromptKind) -> some View {
        switch kind {
        case .teleportProgress:
            if let teleportSession = bridge.teleportSession {
                TeleportProgressView(
                    session: teleportSession,
                    isConnected: isConnected,
                    onRetry: { bridge.retryTeleport() },
                    onCancel: {
                        bridge.cancelTeleportSession()
                        presentedCoverPrompt = nil
                    },
                    onDismiss: {
                        bridge.cancelTeleportSession()
                        presentedCoverPrompt = nil
                    }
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
        case .payment:
            if let target = bridge.paymentTarget {
                LindenPaymentView(target: target, onDismiss: {
                    bridge.dismissPaymentModal()
                    presentedCoverPrompt = nil
                })
            }
        case .scriptDialog:
            if bridge.scriptDialogs.first != nil {
                ScriptDialogView()
            }
        case .externalTeleportConfirm:
            EmptyView()
        }
    }

    private func syncPromptPresentation() {
        let action = router.resolve(
            signals: promptSignals,
            activeToolSheetId: activeToolSheet?.id,
            isWaitingForToolSheetDismiss: isWaitingForToolSheetDismiss
        )
        switch action {
        case .idle:
            if presentedCoverPrompt != nil {
                presentedCoverPrompt = nil
            }
            if showingExternalTeleportAlert {
                showingExternalTeleportAlert = false
            }
        case .yieldActiveToolSheet:
            if activeToolSheet != nil {
                isWaitingForToolSheetDismiss = true
                activeToolSheet = nil
            }
        case .present(let kind):
            if kind.usesFullScreenCover {
                if showingExternalTeleportAlert {
                    showingExternalTeleportAlert = false
                }
                if presentedCoverPrompt != kind {
                    presentedCoverPrompt = kind
                }
            } else {
                if presentedCoverPrompt != nil {
                    presentedCoverPrompt = nil
                }
                if !showingExternalTeleportAlert {
                    showingExternalTeleportAlert = true
                }
            }
        }
    }

    private func handleCoverDismiss() {
        switch router.activePrompt {
        case .teleportProgress:
            if bridge.teleportSession != nil {
                bridge.cancelTeleportSession()
            }
        case .payment:
            if bridge.paymentTarget != nil {
                bridge.dismissPaymentModal()
            }
        case .scriptDialog:
            if let dialog = bridge.scriptDialogs.first {
                bridge.dismissScriptDialog(dialog)
            }
        case .externalTeleportConfirm, nil:
            break
        }
        syncPromptPresentation()
    }

    /// The confirm dialog's message, mirroring Android Root.kt:
    /// the destination label, the grid host when the link named
    /// one, and the confirm line.
    private func externalTeleportMessage(for dest: SlurlDestination) -> String {
        var parts = [dest.toDisplayLabel()]
        if let host = dest.gridHost, !host.isEmpty {
            parts.append(
                String(
                    localized: "shell.connected.slurl_grid_host",
                    defaultValue: "Grid host: {host}",
                    bundle: .main,
                    locale: locale
                ).substitutingPlaceholders(["host": host])
            )
        }
        parts.append(
            String(
                localized: "shell.connected.slurl_alert_body",
                defaultValue: "An external link requested an in-world teleport to this region and coordinates. Confirm to teleport now.",
                bundle: .main,
                locale: locale
            )
        )
        return parts.joined(separator: "\n")
    }
}

/// Connected iOS session shell: four-tab `TabView` (World, Chat,
/// Inventory, Settings), a single `.sheet(item:)` for secondary tools,
/// and a root `SessionPromptPresenter` for live prompts.
struct ConnectedView: View {
    let session: ConnectedSession
    @Environment(SessionBridge.self) private var bridge
    @EnvironmentObject private var navigationCoordinator: NavigationCoordinator
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    @State private var selectedTab: ConnectedTab = .world
    @State private var activeToolSheet: ActiveToolSheet?
    @State private var isWaitingForToolSheetDismiss = false
    @State private var chatSection: ChatWorkspaceSection = .local
    @State private var inventorySection: InventoryWorkspaceSection = .inventory
    @State private var settingsPath: [SettingsDestination] = []

    /// The L$ balance label (mirror cycle 77): the balance
    /// when the core has reported one, "L$ —" until the first
    /// MoneyBalanceReply — never a guessed number.
    private var lindenBalanceLabel: String {
        if let balance = bridge.lindenBalance {
            return String(
                localized: "shell.connected.linden_balance",
                defaultValue: "L$ Balance — L$ {balance}",
                bundle: .main,
                locale: locale
            ).substitutingPlaceholders(["balance": "\(balance)"])
        }
        return String(
            localized: "shell.connected.linden_balance_unknown",
            defaultValue: "L$ Balance — L$ —",
            bundle: .main,
            locale: locale
        )
    }

    private var loggedInAsLine: String {
        String(
            localized: "shell.connected.logged_in_as",
            defaultValue: "Logged in as {name}",
            bundle: .main,
            locale: locale
        ).substitutingName(session.displayName)
    }

    private func regionLine(_ region: String) -> String {
        String(
            localized: "shell.connected.region",
            defaultValue: "Region: {region}",
            bundle: .main,
            locale: locale
        ).substitutingPlaceholders(["region": region])
    }

    private var sessionIdLine: String {
        String(
            localized: "shell.connected.session_id",
            defaultValue: "Session {id}…",
            bundle: .main,
            locale: locale
        ).substitutingPlaceholders(["id": String(session.sessionId.prefix(8))])
    }

    private var fallbackReasonLine: String {
        bridge.renderBackendStatus.fallbackReason ?? String(
            localized: "shell.connected.reduced_metal_fallback",
            defaultValue: "Running on Reduced Metal.",
            bundle: .main,
            locale: locale
        )
    }
    var body: some View {
        SessionPromptPresenter(
            activeToolSheet: $activeToolSheet,
            isWaitingForToolSheetDismiss: $isWaitingForToolSheetDismiss
        ) {
            TabView(selection: $selectedTab) {
                worldTab
                    .tabItem {
                        Label("World", systemImage: "globe")
                    }
                    .tag(ConnectedTab.world)

                chatTab
                    .tabItem {
                        Label("Chat", systemImage: "bubble.left.and.bubble.right")
                    }
                    .tag(ConnectedTab.chat)

                inventoryTab
                    .tabItem {
                        Label(AppLocalization.string(.screenInventory, locale: locale), systemImage: "shippingbox")
                    }
                    .tag(ConnectedTab.inventory)

                ConnectedSettingsHubView(session: session, path: $settingsPath)
                    .tabItem {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .tag(ConnectedTab.settings)
            }
            .onAppear(perform: refreshSessionStateOnAppear)
            .onChange(of: bridge.groupTarget) { _, target in
                if target != nil {
                    chatSection = .groups
                    selectedTab = .chat
                }
            }
            .sheet(item: $activeToolSheet, onDismiss: {
                isWaitingForToolSheetDismiss = false
            }) { tool in
                toolSheetContent(for: tool)
            }
        }
    }

    // MARK: - World Tab

    private var worldTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ViewerNoticeBannerView()
                    sessionHeaderSection
                    worldToolsBar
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
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        bridge.refreshLindenBalance()
                        inventorySection = .balance
                        selectedTab = .inventory
                    } label: {
                        Text(LindenPaymentModalDefaults.balancePillLabel(for: bridge.lindenBalance))
                            .linkpointFont(.subheadline, monospacedDigit: true)
                            .fontWeight(.semibold)
                            .foregroundStyle(theme.scheme.primary.color)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(theme.scheme.primaryContainer.color.opacity(0.55), in: Capsule())
                            .overlay(Capsule().stroke(theme.scheme.primary.color.opacity(0.5), lineWidth: 1))
                    }
                    .accessibilityIdentifier("topbar_balance_pill")
                    .accessibilityLabel(lindenBalanceLabel)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        activeToolSheet = .minimap
                    } label: {
                        Image(systemName: "map")
                    }
                    .accessibilityLabel(AppLocalization.string(.shellActionMinimap, locale: locale))
                    Button {
                        activeToolSheet = .camera
                    } label: {
                        Image(systemName: "camera")
                    }
                    .accessibilityLabel(AppLocalization.string(.shellActionCamera, locale: locale))
                    Button {
                        activeToolSheet = .quickPrefs
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel(AppLocalization.string(.shellActionQuickPrefs, locale: locale))
                    .accessibilityIdentifier("world_quick_prefs_chip")
                    Menu {
                        Button("Radar", systemImage: "dot.radiowaves.left.and.right") {
                            activeToolSheet = .radar
                        }
                        Button("Outfits", systemImage: "tshirt") {
                            activeToolSheet = .outfits
                        }
                        Button(AppLocalization.string(.shellActionDirector, locale: locale), systemImage: "film") {
                            activeToolSheet = .director
                        }
                        Button(AppLocalization.string(.shellActionTextMode, locale: locale), systemImage: "doc.plaintext") {
                            activeToolSheet = .textMode
                        }
                        Button(AppLocalization.string(.shellActionGestures, locale: locale), systemImage: "hand.wave") {
                            activeToolSheet = .gestures
                        }
                        Button(AppLocalization.string(.shellActionAutomation, locale: locale), systemImage: "terminal") {
                            activeToolSheet = .macroConsole
                        }
                        Button(AppLocalization.string(.shellActionLocalRegion, locale: locale), systemImage: "server.rack") {
                            activeToolSheet = .localRegion
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More world tools")
                }
            }
        }
    }

    @ViewBuilder
    private var worldToolsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey("shell.connected.world_tools"))
                .linkpointFont(.headline)
                .linkpointHeading(.h2)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button("Radar") { activeToolSheet = .radar }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("session_radar_button")
                    Button(AppLocalization.string(.shellActionMinimap, locale: locale)) { activeToolSheet = .minimap }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(AppLocalization.string(.shellActionCamera, locale: locale)) { activeToolSheet = .camera }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(AppLocalization.string(.shellActionDirector, locale: locale)) { activeToolSheet = .director }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(AppLocalization.string(.shellActionTextMode, locale: locale)) { activeToolSheet = .textMode }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(AppLocalization.string(.shellActionGestures, locale: locale)) { activeToolSheet = .gestures }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("session_gestures_button")
                    Button("Outfits") { activeToolSheet = .outfits }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("more_item_outfits")
                    Button(AppLocalization.string(.shellActionAutomation, locale: locale)) { activeToolSheet = .macroConsole }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(AppLocalization.string(.shellActionLocalRegion, locale: locale)) { activeToolSheet = .localRegion }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Chat Tab

    private var chatTab: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PendingOffersBannerView()
                    .padding(.horizontal)
                    .padding(.top, 8)

                Picker("Chat Section", selection: $chatSection) {
                    ForEach(ChatWorkspaceSection.allCases, id: \.self) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                switch chatSection {
                case .local:
                    LocalChatPanelView()
                case .messages:
                    MessagesPanelView()
                case .groups:
                    GroupChatView(embeddedInNavigationStack: true)
                }
            }
            .background(theme.scheme.background.color)
            .navigationTitle(chatSection.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppLocalization.string(.shellActionChatLogs, locale: locale)) {
                        activeToolSheet = .chatLogs
                    }
                    .accessibilityLabel(AppLocalization.string(.shellActionChatLogs, locale: locale))
                }
            }
        }
    }

    // MARK: - Inventory Tab

    private var inventoryTab: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Inventory Section", selection: $inventorySection) {
                    ForEach(InventoryWorkspaceSection.allCases, id: \.self) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                switch inventorySection {
                case .inventory:
                    InventoryView(embeddedInNavigationStack: true)
                case .upload:
                    AssetUploadView()
                case .balance:
                    BalanceAndPaymentsView(embeddedInNavigationStack: true)
                }
            }
            .background(theme.scheme.background.color)
            .onChange(of: inventorySection) { _, next in
                if next == .balance {
                    bridge.refreshLindenBalance()
                }
            }
        }
    }

    // MARK: - Session Header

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
        Text(loggedInAsLine)
            .linkpointFont(22)
        if let region = session.regionName {
            Text(regionLine(region))
                .linkpointFont(17)
                .foregroundStyle(.secondary)
        }
        Text(sessionIdLine)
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
            Text(LocalizedStringKey("shell.connected.world_placeholder"))
                .linkpointFont(13)
                .foregroundStyle(.secondary)
            if bridge.renderBackendStatus.showFallbackBanner {
                VStack(alignment: .leading, spacing: 6) {
                    Text(fallbackReasonLine)
                        .linkpointFont(13)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button(AppLocalization.string(.commonDismiss, locale: locale)) { bridge.dismissRenderFallbackNotice() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("render_fallback_dismiss_button")
                        Button(AppLocalization.string(.shellActionOpenGraphicsSettings, locale: locale)) {
                            bridge.dismissRenderFallbackNotice()
                            settingsPath = [.graphicsQuality]
                            selectedTab = .settings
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
                Text(LocalizedStringKey("shell.connected.voice_interrupted"))
                    .linkpointFont(12)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if bridge.voiceCallState.isActive {
                    Button(LocalizedStringKey("shell.connected.voice_leave")) {
                        bridge.leaveVoice()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("voice_leave_button")

                    Button(LocalizedStringKey(bridge.voiceMicrophoneMuted ? "shell.connected.voice_unmute_mic" : "shell.connected.voice_mute_mic")) {
                        bridge.toggleVoiceMicrophoneMute()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(bridge.voiceListenOnly)
                    .accessibilityIdentifier("voice_mute_button")
                } else {
                    Button(LocalizedStringKey("shell.connected.voice_join")) {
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
            return String(
                localized: "shell.connected.voice_listen_only_suffix",
                defaultValue: "{status} (Listen-only — microphone access denied)",
                bundle: .main,
                locale: locale
            ).substitutingStatus(base)
        }
        return base
    }

    // MARK: - Secondary Tool Sheet Content

    @ViewBuilder
    private func toolSheetContent(for tool: ActiveToolSheet) -> some View {
        switch tool {
        case .radar:
            NavigationStack {
                RadarScreenView()
                    .navigationTitle(LocalizedStringKey("screen.radar"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(AppLocalization.string(.commonDone, locale: locale)) { activeToolSheet = nil }
                        }
                    }
            }
            .environment(bridge)
            .environmentObject(navigationCoordinator)
        case .minimap:
            MapTabView()
                .environment(bridge)
                .environmentObject(navigationCoordinator)
        case .camera:
            CameraView()
        case .director:
            DirectorView()
        case .textMode:
            TextModeView()
                .environment(bridge)
                .environmentObject(navigationCoordinator)
        case .gestures:
            GesturesView()
        case .outfits:
            OutfitsView()
                .environment(bridge)
        case .macroConsole:
            MacroConsoleView()
        case .localRegion:
            LocalRegionView()
        case .quickPrefs:
            QuickPrefsView()
                .environment(bridge)
        case .chatLogs:
            ChatLogHistoryView()
                .environment(bridge)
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
}

/// Categorized Settings hub hosted inside the Settings tab of `ConnectedView`.
struct ConnectedSettingsHubView: View {
    let session: ConnectedSession
    @Binding var path: [SettingsDestination]
    @Environment(SessionBridge.self) private var bridge
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Graphics & Quality") {
                    NavigationLink(value: SettingsDestination.graphicsQuality) {
                        Label("Graphics & Quality", systemImage: "sparkles.tv")
                    }
                    NavigationLink(value: SettingsDestination.assetStreaming) {
                        Label(AppLocalization.string(.shellActionAssetStreaming, locale: locale), systemImage: "arrow.down.circle")
                    }
                    NavigationLink(value: SettingsDestination.cache) {
                        Label(AppLocalization.string(.screenCache, locale: locale), systemImage: "internaldrive")
                    }
                }
                Section("World & Input") {
                    NavigationLink(value: SettingsDestination.controls) {
                        Label(AppLocalization.string(.shellActionControls, locale: locale), systemImage: "gamecontroller")
                    }
                    NavigationLink(value: SettingsDestination.clientAo) {
                        Label(AppLocalization.string(.shellActionAnimationOverrider, locale: locale), systemImage: "figure.walk")
                    }
                    NavigationLink(value: SettingsDestination.accessibility) {
                        Label(AppLocalization.string(.shellActionAccessibility, locale: locale), systemImage: "accessibility")
                    }
                    NavigationLink(value: SettingsDestination.language) {
                        Label(AppLocalization.string(.shellLanguageTitle, locale: locale), systemImage: "globe")
                    }
                }
                Section("Audio & Privacy") {
                    NavigationLink(value: SettingsDestination.voiceModeration) {
                        Label(AppLocalization.string(.shellActionVoiceModeration, locale: locale), systemImage: "mic")
                    }
                    NavigationLink(value: SettingsDestination.privacy) {
                        Label(AppLocalization.string(.shellActionPrivacy, locale: locale), systemImage: "hand.raised")
                    }
                    NavigationLink(value: SettingsDestination.omnifilter) {
                        Label(AppLocalization.string(.shellActionMessageRules, locale: locale), systemImage: "line.3.horizontal.decrease.circle")
                    }
                }

                Section("Diagnostics & System") {
                    NavigationLink(value: SettingsDestination.diagnostics) {
                        Label(AppLocalization.string(.screenDiagnostics, locale: locale), systemImage: "stethoscope")
                    }
                    .accessibilityIdentifier("session_diagnostics_button")
                    NavigationLink(value: SettingsDestination.bugReports) {
                        Label(AppLocalization.string(.shellActionBugReports, locale: locale), systemImage: "ladybug")
                    }
                    NavigationLink(value: SettingsDestination.updates) {
                        Label(AppLocalization.string(.shellActionUpdates, locale: locale), systemImage: "arrow.triangle.2.circlepath")
                    }
                }

                Section("Account & Layout") {
                    NavigationLink(value: SettingsDestination.appearance) {
                        Label(AppLocalization.string(.shellAppearanceTitle, locale: locale), systemImage: "paintbrush")
                    }
                    NavigationLink(value: SettingsDestination.dockedLayout) {
                        Label(AppLocalization.string(.shellActionDockedLayout, locale: locale), systemImage: "rectangle.split.2x2")
                    }
                    NavigationLink(value: SettingsDestination.backgroundSession) {
                        Label("Background & Notifications", systemImage: "bell.badge")
                    }
                    .accessibilityIdentifier("session_background_settings_button")
                    NavigationLink(value: SettingsDestination.savedAccounts) {
                        Label(AppLocalization.string(.shellActionSavedAccounts, locale: locale), systemImage: "person.2")
                    }
                    Button(AppLocalization.string(.shellActionLogOut, locale: locale), role: .destructive) {
                        bridge.logout()
                    }
                    .accessibilityIdentifier("settings_logout_button")
                }
            }
            .navigationTitle("Settings")
            .navigationDestination(for: SettingsDestination.self) { destination in
                destinationView(for: destination)
            }
        }
    }

    @ViewBuilder
    private func destinationView(for destination: SettingsDestination) -> some View {
        switch destination {
        case .graphicsQuality:
            GraphicsSettingsView(embeddedInNavigationStack: true)
                .environment(bridge)
        case .assetStreaming:
            AssetStreamingView(embeddedInNavigationStack: true)
        case .cache:
            CacheSettingsView(embeddedInNavigationStack: true)
                .environment(bridge)
        case .controls:
            WorldInputSettingsView(
                controller: bridge.worldInputController,
                onChange: { next in
                    _ = bridge.applyWorldInputConfig(next)
                },
                onControlStyleChange: { next in
                    bridge.setMovementControlStyle(next)
                }
            )
        case .clientAo:
            ClientAoSettingsView(
                store: clientAoStore,
                adapter: clientAoAdapter,
                embeddedInNavigationStack: true
            )
        case .accessibility:
            AccessibilitySettingsView(embeddedInNavigationStack: true)
        case .language:
            LanguageSettingsView(embeddedInNavigationStack: true)
        case .voiceModeration:
            VoiceModerationView(embeddedInNavigationStack: true)
        case .privacy:
            RecordingConsentView(embeddedInNavigationStack: true)
        case .omnifilter:
            OmnifilterSettingsView(embeddedInNavigationStack: true)
        case .diagnostics:
            DiagnosticsSummaryView(
                regionName: session.regionName ?? "",
                embeddedInNavigationStack: true
            )
        case .bugReports:
            BugReportsView(embeddedInNavigationStack: true)
        case .updates:
            UpdateSettingsView(
                controller: bridge.updates,
                embeddedInNavigationStack: true
            )
        case .appearance:
            AppearanceView(embeddedInNavigationStack: true)
        case .dockedLayout:
            DockedLayoutSettingsView()
        case .backgroundSession:
            BackgroundSessionSettingsView(embeddedInNavigationStack: true)
                .environment(bridge)
        case .savedAccounts:
            SavedAccountsSheet(embeddedInNavigationStack: true)
                .environment(bridge)
        }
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
    @Environment(SessionBridge.self) private var bridge
    @EnvironmentObject private var navigationCoordinator: NavigationCoordinator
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
            canGoBack: navigationCoordinator.canGoBack,
            canGoForward: navigationCoordinator.canGoForward,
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
            onTeleportBack: { navigationCoordinator.teleportBack() },
            onTeleportForward: { navigationCoordinator.teleportForward() },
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
                .environment(bridge)
        case .appearance:
            AppearanceView()
                .environment(bridge)
        case .presenceSettings:
            PresenceSettingsView(config: bridge.presenceConfig)
                .environment(bridge)
        case .savedAccounts:
            SavedAccountsSheet()
                .environment(bridge)
        case .inventory:
            InventoryView()
                .environment(bridge)
        case .groups:
            GroupChatView()
                .environment(bridge)
        case .gestures:
            GesturesView()
                .environment(bridge)
        case .assetUpload:
            AssetUploadView()
                .environment(bridge)
        case .controls:
            NavigationStack {
                WorldInputSettingsView(controller: bridge.worldInputController) { next in
                    _ = bridge.applyWorldInputConfig(next)
                }
            }
        case .diagnostics:
            DiagnosticsSummaryView(regionName: session.regionName ?? "")
                .environment(bridge)
        case .sound:
            VoiceModerationView()
                .environment(bridge)
        case .settings:
            SettingsHubView(session: session)
                .environment(bridge)
                .environmentObject(navigationCoordinator)
                .environmentObject(clientAoStore)
                .environmentObject(clientAoAdapter)
        case .graphicsSettings:
            GraphicsSettingsView()
                .environment(bridge)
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
    @Environment(SessionBridge.self) private var bridge
    @EnvironmentObject private var navigationCoordinator: NavigationCoordinator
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
                    .linkpointFont(.caption)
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
                .environment(bridge)
        case .language:
            LanguageSettingsView()
                .environment(bridge)
        case .accessibility:
            AccessibilitySettingsView()
                .environment(bridge)
        case .dockedLayout:
            NavigationStack { DockedLayoutSettingsView() }
        case .graphics:
            GraphicsSettingsView()
                .environment(bridge)
        case .shadowDetail:
            SpotShadowView()
                .environment(bridge)
        case .glow:
            GlowSettingsView()
                .environment(bridge)
        case .lod:
            LodSettingsView()
                .environment(bridge)
        case .motionSmoothing:
            MotionInterpolationView()
                .environment(bridge)
        case .assetStreaming:
            AssetStreamingView()
                .environment(bridge)
        case .quickPrefs:
            QuickPrefsView()
                .environment(bridge)
        case .camera:
            CameraView()
                .environment(bridge)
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
                .environment(bridge)
        case .minimap:
            MapTabView()
                .environment(bridge)
                .environmentObject(navigationCoordinator)
        case .groups:
            GroupChatView()
                .environment(bridge)
        case .chatLogs:
            ChatLogHistoryView()
                .environment(bridge)
        case .omnifilter:
            OmnifilterSettingsView()
                .environment(bridge)
        case .voiceModeration:
            VoiceModerationView()
                .environment(bridge)
        case .privacy:
            RecordingConsentView()
                .environment(bridge)
        case .macroConsole:
            MacroConsoleView()
                .environment(bridge)
        case .textMode:
            TextModeView()
                .environment(bridge)
                .environmentObject(navigationCoordinator)
        case .director:
            DirectorView()
                .environment(bridge)
        case .assetUpload:
            AssetUploadView()
                .environment(bridge)
        case .balance:
            BalanceAndPaymentsView()
                .environment(bridge)
        case .inventory:
            InventoryView()
                .environment(bridge)
        case .presenceSettings:
            PresenceSettingsView(config: bridge.presenceConfig)
                .environment(bridge)
        case .savedAccounts:
            SavedAccountsSheet()
                .environment(bridge)
        case .diagnostics:
            DiagnosticsSummaryView(regionName: session.regionName ?? "")
                .environment(bridge)
        case .bugReports:
            BugReportsView()
                .environment(bridge)
        case .localRegion:
            LocalRegionView()
                .environment(bridge)
        case .cache:
            CacheSettingsView()
                .environment(bridge)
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

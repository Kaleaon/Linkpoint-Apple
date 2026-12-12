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
                Text("settings.reconnect_grid")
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

/// Displayed by `ContentView` while `BackgroundSessionPolicy` automatic
/// relogin is running after iOS suspension or disconnect, instead of
/// dropping the user straight back to `LoginView`.
private struct ReconnectingView: View {
    @Environment(\.linkpointTheme) private var theme
    let statusText: String
    let attempt: Int
    let maxAttempts: Int
    let onCancel: () -> Void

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
                Text("Attempt \(attempt) of \(maxAttempts) — returning to your last location")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("Restoring your session at your last location")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Cancel and sign in manually", role: .destructive, action: onCancel)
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
                get: {
                    GroupSnoozeNotificationFilter.shouldShowScriptDialog(
                        doNotDisturb: bridge.notificationDoNotDisturb
                    ) && bridge.scriptDialogs.first != nil
                },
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
        DockedSessionView(window: window)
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
            .onChange(of: bridge.imTargetPartner?.id) { _, targetId in
                if targetId != nil {
                    window.raisePanel("chat.im")
                }
            }
            .sheet(isPresented: Binding(
                get: { bridge.showingNotificationDrawer },
                set: { bridge.showingNotificationDrawer = $0 }
            )) {
                NotificationCenterDrawerView()
                    .environment(bridge)
            }
            .sheet(item: Binding(
                get: { bridge.residentProfileTarget },
                set: { bridge.residentProfileTarget = $0 }
            )) { profile in
                ResidentProfileView(profile: profile)
                    .environment(bridge)
            }
            .sheet(item: Binding(
                get: { bridge.pendingWebLinkModal.map { IdentifiableNotificationRecord(record: $0) } },
                set: { wrapper in if wrapper == nil { bridge.pendingWebLinkModal = nil } }
            )) { wrapper in
                LoadUrlModalView(record: wrapper.record)
                    .environment(bridge)
            }
            .sheet(item: Binding(
                get: {
                    GroupSnoozeNotificationFilter.shouldShowScriptCautionModal(
                        hasCautionPrompt: bridge.firstCautionPermissionPrompt != nil
                    ) ? bridge.firstCautionPermissionPrompt : nil
                },
                set: { prompt in
                    if prompt == nil, let current = bridge.firstCautionPermissionPrompt {
                        bridge.answerScriptPermission(current, grant: false)
                    }
                }
            )) { prompt in
                ScriptDebitCautionModalView(prompt: prompt)
                    .environment(bridge)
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
                    Text("The 3D world view lands in a later milestone — this cycle is the login milestone.")
                        .accessibilityLabel("3D world view not available yet"))
            },
            "chat": { AnyView(ChatScreenView()) },
            "chat.im": { AnyView(MessagesView()) },
            "people": { AnyView(FriendsScreenView()) },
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
    case backgroundSession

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
    @Environment(SessionBridge.self) private var bridge
    @EnvironmentObject private var navigationCoordinator: NavigationCoordinator
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.linkpointTheme) private var theme

    @State private var selectedTab: DesignPackTab = .chat
    @State private var presentedSheet: SessionPresentedSheet?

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
            canGoBack: navigationCoordinator.canGoBack,
            canGoForward: navigationCoordinator.canGoForward,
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
            onTeleportBack: { navigationCoordinator.teleportBack() },
            onTeleportForward: { navigationCoordinator.teleportForward() },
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
    /// `WorldControlHostView` keyed by `.id(bridge.renderBackend)`.
    @ViewBuilder
    private var worldTabView: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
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

            Divider()

            // Mirror cycle 177: the world viewport host is keyed by the
            // selected render backend (`key(renderEngineBackend)` in
            // Android Root.kt) — when the Metal world view lands, the
            // same key tears the old engine down and mounts the new
            // one on a backend change.
            WorldControlHostView()
                .id(bridge.renderBackend)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .environment(bridge)
                .environmentObject(navigationCoordinator)
        case .gestures:
            GesturesView()
        case .quickPrefs:
            QuickPrefsView()
                .environment(bridge)
        case .minimap:
            MapTabView()
                .environment(bridge)
                .environmentObject(navigationCoordinator)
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
        case .shadowDetail:
            SpotShadowView()
        case .graphicsSettings:
            GraphicsSettingsView()
                .environment(bridge)
        case .glow:
            GlowSettingsView()
                .environment(bridge)
        case .assetStreaming:
            AssetStreamingView()
        case .cache:
            CacheSettingsView()
                .environment(bridge)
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
                .environment(bridge)
        case .savedAccounts:
            SavedAccountsSheet()
                .environment(bridge)
        case .chatLogs:
            ChatLogHistoryView()
                .environment(bridge)
        case .inventory:
            InventoryView()
                .environment(bridge)
        case .outfits:
            OutfitsView()
                .environment(bridge)
        case .assetUpload:
            AssetUploadView()
                .environment(bridge)
        case .presenceSettings:
            PresenceSettingsView(config: bridge.presenceConfig)
                .environment(bridge)
        case .backgroundSession:
            BackgroundSessionSettingsView()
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

    private func applySessionPrompts<V: View>(to content: V) -> some View {
        content
            .sheet(isPresented: Binding(
                get: {
                    GroupSnoozeNotificationFilter.shouldShowScriptDialog(
                        doNotDisturb: bridge.notificationDoNotDisturb
                    ) && bridge.scriptDialogs.first != nil
                },
                set: { showing in if !showing, let dialog = bridge.scriptDialogs.first { bridge.dismissScriptDialog(dialog) } }
            )) {
                if bridge.scriptDialogs.first != nil {
                    ScriptDialogView()
                }
            }
            .sheet(isPresented: Binding(
                get: { bridge.showingNotificationDrawer },
                set: { bridge.showingNotificationDrawer = $0 }
            )) {
                NotificationCenterDrawerView()
                    .environment(bridge)
            }
            .sheet(item: Binding(
                get: { bridge.residentProfileTarget },
                set: { bridge.residentProfileTarget = $0 }
            )) { profile in
                ResidentProfileView(profile: profile)
                    .environment(bridge)
            }
            .sheet(item: Binding(
                get: { bridge.pendingWebLinkModal.map { IdentifiableNotificationRecord(record: $0) } },
                set: { wrapper in if wrapper == nil { bridge.pendingWebLinkModal = nil } }
            )) { wrapper in
                LoadUrlModalView(record: wrapper.record)
                    .environment(bridge)
            }
            .sheet(item: Binding(
                get: {
                    GroupSnoozeNotificationFilter.shouldShowScriptCautionModal(
                        hasCautionPrompt: bridge.firstCautionPermissionPrompt != nil
                    ) ? bridge.firstCautionPermissionPrompt : nil
                },
                set: { prompt in
                    if prompt == nil, let current = bridge.firstCautionPermissionPrompt {
                        bridge.answerScriptPermission(current, grant: false)
                    }
                }
            )) { prompt in
                ScriptDebitCautionModalView(prompt: prompt)
                    .environment(bridge)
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
                    ToolRow(title: "Background & Notifications", subtitle: "Keep connection & local alerts while backgrounded", systemImage: "bell.badge", tool: .backgroundSession, accessibilityId: "session_background_settings_button"),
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
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .linkpointFont(.caption)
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
                "Teleport to SLurl?",
                isPresented: $showingExternalTeleportAlert,
                presenting: bridge.pendingTeleportPrompt
            ) { dest in
                Button("Cancel", role: .cancel) {
                    bridge.dismissPendingTeleport()
                    syncPromptPresentation()
                }
                .accessibilityIdentifier("external_teleport_cancel")
                Button("Teleport") {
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
            parts.append("Grid host: \(host)")
        }
        parts.append("An external link requested an in-world teleport to this region and coordinates. Confirm to teleport now.")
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
            .sheet(isPresented: Binding(
                get: { bridge.showingNotificationDrawer },
                set: { bridge.showingNotificationDrawer = $0 }
            )) {
                NotificationCenterDrawerView()
                    .environment(bridge)
            }
            .sheet(item: Binding(
                get: { bridge.residentProfileTarget },
                set: { bridge.residentProfileTarget = $0 }
            )) { profile in
                ResidentProfileView(profile: profile)
                    .environment(bridge)
            }
            .sheet(item: Binding(
                get: { bridge.pendingWebLinkModal.map { IdentifiableNotificationRecord(record: $0) } },
                set: { wrapper in if wrapper == nil { bridge.pendingWebLinkModal = nil } }
            )) { wrapper in
                LoadUrlModalView(record: wrapper.record)
                    .environment(bridge)
            }
            .sheet(item: Binding(
                get: {
                    GroupSnoozeNotificationFilter.shouldShowScriptCautionModal(
                        hasCautionPrompt: bridge.firstCautionPermissionPrompt != nil
                    ) ? bridge.firstCautionPermissionPrompt : nil
                },
                set: { prompt in
                    if prompt == nil, let current = bridge.firstCautionPermissionPrompt {
                        bridge.answerScriptPermission(current, grant: false)
                    }
                }
            )) { prompt in
                ScriptDebitCautionModalView(prompt: prompt)
                    .environment(bridge)
            }
        }
    }

    // MARK: - World Tab

    private var worldTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
                    .accessibilityLabel("L$ Balance, \(LindenPaymentModalDefaults.balancePillLabel(for: bridge.lindenBalance))")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NotificationBellButton()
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
            .onChange(of: bridge.imTargetPartner?.id) { _, targetId in
                if targetId != nil {
                    chatSection = .messages
                    selectedTab = .chat
                }
            }
        }
    }

    @ViewBuilder
    private var worldToolsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("World Tools")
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
        Text(bridge.voiceSessionState.statusText)
            .linkpointFont(13)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("voice_session_status")
        if let failure = bridge.voiceFailureMessage, !failure.isEmpty {
            Text(failure)
                .linkpointFont(13)
                .foregroundStyle(.red)
                .accessibilityIdentifier("voice_failure_message")
        }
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
            if bridge.voiceListenOnly && bridge.voiceSessionState.isActive {
                Text("Listen-only — microphone access denied.")
                    .linkpointFont(12)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("voice_listen_only_text")
            }
            if bridge.voiceAudioInterrupted {
                Text("Voice audio interrupted by system audio session.")
                    .linkpointFont(12)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if bridge.voiceSessionState.isActive {
                    Button("Leave voice") {
                        bridge.leaveVoice()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("voice_leave_button")
                } else {
                    Button("Join spatial voice") {
                        bridge.joinSpatialVoice()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!bridge.voiceAvailability.permitsJoin)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("voice_join_button")
                }
                Button(bridge.microphoneMuted ? "Unmute mic" : "Mute mic") {
                    bridge.toggleMicrophoneMute()
                }
                .buttonStyle(.bordered)
                .disabled(bridge.voiceListenOnly)
                .frame(minHeight: 44)
                .accessibilityIdentifier("voice_mute_button")
            }
            Text(bridge.isPushToTalkActive ? "Talking (release to mute)" : "Hold to talk")
                .linkpointFont(16, weight: .medium)
                .padding(.horizontal, 16)
                .frame(minWidth: 140, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(bridge.isPushToTalkActive ? Color.accentColor : Color.secondary.opacity(0.18))
                )
                .foregroundStyle(bridge.isPushToTalkActive ? Color.white : Color.primary)
                .opacity(bridge.voiceListenOnly ? 0.5 : 1.0)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if !bridge.voiceListenOnly && !bridge.isPushToTalkActive {
                                bridge.setPushToTalk(true)
                            }
                        }
                        .onEnded { _ in
                            bridge.setPushToTalk(false)
                        }
                )
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Push to talk")
                .accessibilityValue(bridge.isPushToTalkActive ? "Active" : "Inactive")
                .accessibilityIdentifier("voice_ptt_button")
        }
    }

    // MARK: - Secondary Tool Sheet Content

    @ViewBuilder
    private func toolSheetContent(for tool: ActiveToolSheet) -> some View {
        switch tool {
        case .radar:
            NavigationStack {
                RadarScreenView()
                    .navigationTitle("Radar")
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

/// Thin `Identifiable` wrapper for `NotificationRecord` so SwiftUI
/// `.sheet(item:)` can present `LoadUrlModalView` without modifying
/// `NotificationRecord`'s protocol conformances.
private struct IdentifiableNotificationRecord: Identifiable {
    let record: NotificationRecord
    var id: String { record.id }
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

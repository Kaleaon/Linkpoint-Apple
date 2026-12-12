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
            switch bridge.state {
            case .connected(let session):
                if DockedLayoutFlag.isEnabled() {
                    DockedSessionHost(
                        layoutPackKey: bridge.appearanceLayoutKey)
                } else {
                    ConnectedView(session: session)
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
    case minimap
    case camera
    case director
    case textMode
    case gestures
    case macroConsole
    case localRegion
    case quickPrefs
    case chatLogs

    var id: String { rawValue }
}

/// Sub-sections grouped inside the Chat tab.
private enum ChatWorkspaceSection: String, CaseIterable, Hashable {
    case local = "Local Chat"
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
    @EnvironmentObject private var bridge: SessionBridge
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
                .onAppear {
                    bridge.refreshTeleportSession()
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
    @EnvironmentObject private var bridge: SessionBridge
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter
    @Environment(\.linkpointTheme) private var theme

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
                        Label("Inventory", systemImage: "shippingbox")
                    }
                    .tag(ConnectedTab.inventory)

                SettingsHubView(session: session, path: $settingsPath)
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
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        activeToolSheet = .minimap
                    } label: {
                        Image(systemName: "map")
                    }
                    .accessibilityLabel("Minimap")
                    Button {
                        activeToolSheet = .camera
                    } label: {
                        Image(systemName: "camera")
                    }
                    .accessibilityLabel("Camera")
                    Button {
                        activeToolSheet = .quickPrefs
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("Quick-Prefs")
                    .accessibilityIdentifier("world_quick_prefs_chip")
                    Menu {
                        Button("Director", systemImage: "film") {
                            activeToolSheet = .director
                        }
                        Button("Text mode", systemImage: "doc.plaintext") {
                            activeToolSheet = .textMode
                        }
                        Button("Gestures", systemImage: "hand.wave") {
                            activeToolSheet = .gestures
                        }
                        Button("Automation (/lua)", systemImage: "terminal") {
                            activeToolSheet = .macroConsole
                        }
                        Button("Local Region", systemImage: "server.rack") {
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
            Text("World Tools")
                .font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button("Minimap") { activeToolSheet = .minimap }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Camera") { activeToolSheet = .camera }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Director") { activeToolSheet = .director }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Text mode") { activeToolSheet = .textMode }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Gestures") { activeToolSheet = .gestures }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("session_gestures_button")
                    Button("Automation (/lua)") { activeToolSheet = .macroConsole }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Local Region") { activeToolSheet = .localRegion }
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
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ChatComposerView()
                        }
                        .padding()
                    }
                case .groups:
                    GroupChatView(embeddedInNavigationStack: true)
                }
            }
            .background(theme.scheme.background.color)
            .navigationTitle(chatSection == .local ? "Chat" : "Groups")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Logs") {
                        activeToolSheet = .chatLogs
                    }
                    .accessibilityLabel("Chat logs")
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

    // MARK: - Secondary Tool Sheet Content

    @ViewBuilder
    private func toolSheetContent(for tool: ActiveToolSheet) -> some View {
        switch tool {
        case .minimap:
            MinimapView()
                .environmentObject(bridge)
        case .camera:
            CameraView()
        case .director:
            DirectorView()
        case .textMode:
            TextModeView()
        case .gestures:
            GesturesView()
        case .macroConsole:
            MacroConsoleView()
        case .localRegion:
            LocalRegionView()
        case .quickPrefs:
            QuickPrefsView()
                .environmentObject(bridge)
        case .chatLogs:
            ChatLogHistoryView()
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
}

/// Categorized Settings hub hosted inside the Settings tab.
struct SettingsHubView: View {
    let session: ConnectedSession
    @Binding var path: [SettingsDestination]
    @EnvironmentObject private var bridge: SessionBridge
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Graphics & Quality") {
                    NavigationLink(value: SettingsDestination.graphicsQuality) {
                        Label("Graphics & Quality", systemImage: "sparkles.tv")
                    }
                    NavigationLink(value: SettingsDestination.assetStreaming) {
                        Label("Asset Streaming", systemImage: "arrow.down.circle")
                    }
                    NavigationLink(value: SettingsDestination.cache) {
                        Label("Cache", systemImage: "internaldrive")
                    }
                }

                Section("World & Input") {
                    NavigationLink(value: SettingsDestination.controls) {
                        Label("Controls", systemImage: "gamecontroller")
                    }
                    NavigationLink(value: SettingsDestination.clientAo) {
                        Label("Animation Overrider", systemImage: "figure.walk")
                    }
                    NavigationLink(value: SettingsDestination.accessibility) {
                        Label("Accessibility", systemImage: "accessibility")
                    }
                    NavigationLink(value: SettingsDestination.language) {
                        Label("Language", systemImage: "globe")
                    }
                }

                Section("Audio & Privacy") {
                    NavigationLink(value: SettingsDestination.voiceModeration) {
                        Label("Voice Moderation", systemImage: "mic")
                    }
                    NavigationLink(value: SettingsDestination.privacy) {
                        Label("Privacy", systemImage: "hand.raised")
                    }
                    NavigationLink(value: SettingsDestination.omnifilter) {
                        Label("Message Rules", systemImage: "line.3.horizontal.decrease.circle")
                    }
                }

                Section("Diagnostics & System") {
                    NavigationLink(value: SettingsDestination.diagnostics) {
                        Label("Diagnostics", systemImage: "stethoscope")
                    }
                    .accessibilityIdentifier("session_diagnostics_button")
                    NavigationLink(value: SettingsDestination.bugReports) {
                        Label("Bug Reports", systemImage: "ladybug")
                    }
                    NavigationLink(value: SettingsDestination.updates) {
                        Label("Updates", systemImage: "arrow.triangle.2.circlepath")
                    }
                }

                Section("Account & Layout") {
                    NavigationLink(value: SettingsDestination.appearance) {
                        Label("Appearance", systemImage: "paintbrush")
                    }
                    NavigationLink(value: SettingsDestination.dockedLayout) {
                        Label("Docked Layout", systemImage: "rectangle.split.2x2")
                    }
                    NavigationLink(value: SettingsDestination.savedAccounts) {
                        Label("Saved Accounts", systemImage: "person.2")
                    }
                    Button("Log out", role: .destructive) {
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
                .environmentObject(bridge)
        case .assetStreaming:
            AssetStreamingView(embeddedInNavigationStack: true)
        case .cache:
            CacheSettingsView(embeddedInNavigationStack: true)
                .environmentObject(bridge)
        case .controls:
            WorldInputSettingsView(controller: bridge.worldInputController) { next in
                _ = bridge.applyWorldInputConfig(next)
            }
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
        case .savedAccounts:
            SavedAccountsSheet(embeddedInNavigationStack: true)
                .environmentObject(bridge)
        }
    }
}

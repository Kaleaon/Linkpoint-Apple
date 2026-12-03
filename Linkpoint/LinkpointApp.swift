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
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bridge)
                // SLurl deep links (mirror cycle 74): the app
                // opens secondlife://, sl:// and hop:// URLs
                // (CFBundleURLTypes in Info.plist). A non-SLurl
                // returns false from the bridge and is ignored.
                .onOpenURL { url in
                    _ = bridge.handleExternalSlurl(url.absoluteString)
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
                // Accessibility text scale (U-74, mirror cycle
                // 43): the saved shell multiplier, published
                // for scaled surfaces to read. System (1.0)
                // leaves Dynamic Type alone; Large / Extra
                // Large scale on top of it.
                .environment(\.linkpointTextScale, bridge.accessibilitySettings.textScale.multiplier)
        }
        .onChange(of: scenePhase) { phase in
            bridge.scenePhaseChanged(phase)
        }
    }
}

/// Root view: login screen until a session is connected, then the
/// connected placeholder (the Filament world view lands in a later
/// milestone; this cycle is the login milestone only).
struct ContentView: View {
    @EnvironmentObject private var bridge: SessionBridge

    var body: some View {
        Group {
            switch bridge.state {
            case .connected(let session):
                ConnectedView(session: session)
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

/// Placeholder for the connected state: agent name, region and a
/// logout button. The world view replaces this in a later milestone.
struct ConnectedView: View {
    let session: ConnectedSession
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.linkpointTheme) private var theme
    @State private var showingMacroConsole = false
    @State private var showingTextMode = false
    @State private var showingMinimap = false
    @State private var showingCamera = false
    @State private var showingLodSettings = false
    @State private var showingVoiceModeration = false
    @State private var showingPrivacy = false
    @State private var showingMotionSmoothing = false
    @State private var showingLanguage = false
    @State private var showingAccessibility = false
    @State private var showingControls = false
    @State private var showingShadowDetail = false
    @State private var showingGlow = false
    @State private var showingAssetStreaming = false
    @State private var showingOmnifilter = false
    @State private var showingDirector = false
    @State private var showingBugReports = false
    @State private var showingAppearance = false
    @State private var showingUpdates = false
    @State private var showingBalance = false
    @State private var showingGroups = false
    @State private var showingInventory = false

    /// Whether the bridge reports a connected session (for the
    /// teleport progress sheet's disconnected hint).
    private var isConnected: Bool {
        if case .connected = bridge.state { return true }
        return false
    }

    /// The L$ balance button's label (mirror cycle 77): the balance
    /// when the core has reported one, "L$ —" until the first
    /// MoneyBalanceReply — never a guessed number.
    private var lindenBalanceLabel: String {
        if let balance = bridge.lindenBalance {
            return "L$ Balance — L$ \(balance)"
        }
        return "L$ Balance — L$ —"
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Logged in as \(session.displayName)")
                    .font(.title2)
                if let region = session.regionName {
                    Text("Region: \(region)")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                Text("Session \(session.sessionId.prefix(8))…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // Voice gate (base 5569886f): the region's voice
                // availability as the core reports it — available
                // (WebRTC), unknown, or unavailable. This is a gate
                // status, NOT a live call: no voice engine is
                // installed in this shell yet, so no voice session
                // can be up behind this line. The value refreshes
                // when the view appears (the region's
                // SimulatorFeatures answer usually lands after the
                // login returns); `.unknown` is the honest state
                // until then.
                Text(bridge.voiceAvailability.statusText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                // Self-mute banner (U-62): a moderator muted / unmuted
                // the local user on the spatial channel. The core cut
                // the microphone on mute; it never re-enables it on
                // unmute — the user presses push-to-talk again. The
                // notice carries NO moderator name (O-B8.12-7).
                if let notice = bridge.selfModeratorMutedNotice {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Text("Voice calls are not wired yet — this line reports the region's voice availability only.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("The 3D world view lands in a later milestone — this cycle is the login milestone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Automation (/lua)") {
                    showingMacroConsole = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Text mode (U-60): the Radegast-style text shell's
                // verb UI — no-asset-fetch toggle, touch / grab /
                // landmarks / gestures / animations, World-menu verbs.
                // The full text shell (Chat / Friends / Groups /
                // Inventory / Search / Map tabs) is the follow-up;
                // this sheet is the settings mirror + verb adapter
                // made tappable.
                Button("Text mode") {
                    showingTextMode = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Minimap (U-79, mirror cycle 44): the live
                // minimap strip + WAYPOINT row — the MAP-tab
                // strip (D-U79-1). There is no MAP tab in the
                // iOS shell yet, so the strip lives as its own
                // sheet until the shell grows one — the same
                // pattern as Text Mode and Camera.
                Button("Minimap") {
                    showingMinimap = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Camera (U-61): the camera floater — the preset
                // picker (six value-pinned built-ins + customs,
                // save / apply / delete / reset), the zoom + FoV
                // sliders as preset editors, the current-pose
                // readout, the mode row, and the LEAP getCamera
                // read-out (read-only).
                Button("Camera") {
                    showingCamera = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Director (U-66, mirror cycle 33): the keyframed
                // machinima camera — the timeline sheet (keyframe
                // chips + playhead, playback controls, capture
                // from the live camera, track settings, recorder
                // seam). Track editing works offline; capture /
                // playback need a session.
                Button("Director") {
                    showingDirector = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // LOD (design §6, mirror cycle 14): the Settings
                // LOD section (SETTINGS · 4030) — lodFactor slider
                // + DISABLED avatar LOD control + draw-distance
                // slider + showLodDebug toggle — and the debug
                // overlay, shown inside the sheet while the toggle
                // is on. There is no unified Settings screen in
                // the iOS shell yet, so this section lives as its
                // own sheet, the same pattern as Camera and Text
                // Mode. The overlay is NOT attached to a live 3D
                // view (no Filament world view yet) and selection
                // does not exist, so it shows "No selection" and
                // "—" until the renderer feeds a snapshot.
                Button("LOD") {
                    showingLodSettings = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Voice moderation (U-62, mirror cycle 18): the
                // Nearby-voice participant list + moderation menu
                // (hidden when not a moderator, never disabled) +
                // self-mute banner + voice-processing settings
                // (echo / AGC / noise 0..4, defaults 1/1/4). The
                // menu hangs off this sheet until the iOS shell
                // grows a CHAT · 2010 floater to host it — see
                // docs/VOICE-MODERATION-IOS.md.
                Button("Voice moderation") {
                    showingVoiceModeration = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Recording consent (U-67, mirror cycle 22): the
                // Settings PRIVACY section — "Don't include me in
                // other people's recordings" (default OFF) + the
                // scope line + the push state. One store, two
                // doors: the recorder UI's Privacy row (the
                // Director panel / U-73 capture UI, M3) shows the
                // same toggle when a recorder exists. The sheet
                // lives here until the iOS shell grows a unified
                // Settings screen — the same pattern as Camera and
                // Text Mode.
                Button("Privacy") {
                    showingPrivacy = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Motion smoothing (U-68, mirror cycle 23): the
                // Settings GRAPHICS MOTION SMOOTHING sub-section —
                // the five interpolation settings, visible but
                // DISABLED in M2 with the honest line "Motion
                // smoothing arrives with the 3D view (M3)." — no
                // file is written, no save is claimed. The sheet
                // lives here until the iOS shell grows a unified
                // Settings screen — the same pattern as Camera and
                // Text Mode.
                Button("Motion smoothing") {
                    showingMotionSmoothing = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Language (U-63, mirror cycle 24; LANGUAGE
                // section spec, mirror cycle 27): the Settings
                // LANGUAGE section — the UI-language picker
                // (System default / English / Français / 日本語)
                // + the share-with-scripts toggle, behind the
                // section's own APPLY button (D-LANG-3,
                // staged — nothing is written or pushed until
                // Apply) + the resolved language + the push
                // state. The sheet lives here until the iOS
                // shell grows a unified Settings screen — the
                // same pattern as Camera and Text Mode.
                Button("Language") {
                    showingLanguage = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Accessibility (U-74, mirror cycle 43): the
                // Settings ACCESSIBILITY section — text size,
                // colourblind preset, high contrast (disabled),
                // reduce motion, input remapping, comfort field
                // of view, live captions (honest-unavailable),
                // screen reader (informational) — behind the
                // section's own APPLY button. The sheet lives
                // here until the iOS shell grows a unified
                // Settings screen — the same pattern as Language
                // and Privacy.
                Button("Accessibility") {
                    showingAccessibility = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Controls (world HUD a11y + input focus, mirror
                // cycle 78): the Settings CONTROLS pane —
                // keyboard/controller toggles, deadzone /
                // sensitivity / turn-speed sliders, invert
                // toggles, and the key/gamepad rebind rows with
                // the capture sheet (Bind Esc / Bind Tab,
                // Overwrite/Cancel conflicts). The sheet lives
                // here until the iOS shell grows a unified
                // Settings screen — the same pattern as
                // Accessibility and Camera. The settings persist
                // now; the world view applies them when it lands.
                Button("Controls") {
                    showingControls = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Shadow detail (E-3 spot shadows, mirror cycle
                // 25): the Settings GRAPHICS SHADOW DETAIL
                // sub-section — the viewer's RenderShadowDetail
                // (0 None / 1 Sun/Moon / 2 Sun/Moon + Projectors)
                // as live rows; the ≤ 2 winning spots cast shadows
                // once the 3D view exists. Level 1 is a no-op (sun
                // shadows not built yet) and its row says so. The
                // sheet lives here until the iOS shell grows a
                // unified Settings screen — the same pattern as
                // Camera and Text Mode.
                Button("Shadow detail") {
                    showingShadowDetail = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Glow / bloom (E-5, mirror cycle 45): the
                // viewer's RenderGlow — a Graphics section switch.
                // The sheet pattern matches LOD / Shadow detail:
                // there is no unified Settings screen yet.
                Button("Glow / bloom") {
                    showingGlow = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Asset streaming (U-69 STREAMING half, mirror
                // cycle 28): the Diagnostics STREAMING detail
                // card ([NET-03-STRM] — queue counts, bytes,
                // budget state, polled 1 s) + the Settings
                // NETWORK and Cache pointer rows + the
                // contract-only on-demand section. Read-only in
                // M2: counts are real (mostly 0 — the texture /
                // sculpt fetchers are unwired in the core), the
                // budget + on-demand rows are NOT CONNECTED with
                // their honest lines, and no rate / ETA /
                // percentage appears anywhere. The M3 pill is
                // spec-only until the 3D view lands. The sheet
                // lives here until the iOS shell grows a unified
                // Settings screen and a Diagnostics screen — the
                // same pattern as Camera and Text Mode.
                Button("Asset streaming") {
                    showingAssetStreaming = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Message rules (U-65, mirror cycle 30): the
                // Omnifilter editor sheet (rule list + one-rule
                // editor + rule-set manager + filter log +
                // import/export) and the Chat Commands tab (CmdLine
                // master toggle + the 20 shipped words). The sheet
                // lives here until the iOS shell grows a unified
                // Settings screen and a CHAT · 2010 screen — the
                // same pattern as Camera and Text Mode.
                Button("Message rules") {
                    showingOmnifilter = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Bug reports (automated bug/log reporting, Joe's
                // order Dec 1, 2026, mirror cycle 35): the MANUAL
                // button's home — there is no About/Help view
                // anywhere in the shell, so this sheet IS the
                // equivalent. It lists the queued reports, sends
                // one manually, sends the queue now, and holds the
                // auto-send toggle + endpoint override. The sheet
                // lives here until the iOS shell grows a unified
                // Settings screen and a Diagnostics screen — the
                // same pattern as Camera and Text Mode.
                Button("Bug reports") {
                    showingBugReports = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Appearance (layout packs + theme, mirror cycle
                // 35, catalogue grown cycle 80): the Theme & Layout
                // picker — 8 layout packs × 30 colour packs, applied
                // live and persisted to this account's file. The sheet
                // lives here until the iOS shell grows a unified
                // Settings screen — the same pattern as Camera and
                // Text Mode.
                Button("Appearance") {
                    showingAppearance = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Updates (App Store check, mirror cycle 76): the
                // manual "Check for updates" + the installed
                // version line + the App Store hand-off. The sheet
                // lives here until the iOS shell grows a unified
                // Settings screen — the same pattern as Camera and
                // Text Mode. There is no in-app download on iOS:
                // "Update now" opens the App Store page.
                Button("Updates") {
                    showingUpdates = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // L$ Balance (mirror cycle 77): the trunk's
                // tappable top-bar L$ pill, translated to iOS
                // parameters — there is no top bar in this shell
                // yet, so the pill is a button in the same list
                // as the other sheets. It shows the balance when
                // known and opens the balance + payment-notices
                // sheet; tapping a notice there opens the payment
                // sheet for that notice's target. The label never
                // claims a balance before the first
                // MoneyBalanceReply lands ("L$ —" until then).
                Button(lindenBalanceLabel) {
                    bridge.refreshLindenBalance()
                    showingBalance = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("topbar_balance_pill")
                // Groups (group chat sessions + notices, Android
                // PR #5, mirror cycle 82): the Groups sheet — the
                // group list, one open session (transcript +
                // composer + notices panel), and the pending
                // ChatterBox invitations. There is no CHAT · 2010
                // screen in this shell yet, so Groups lives as its
                // own sheet, the same pattern as Text Mode and
                // Minimap. Sessions open lazily on demand, never at
                // login.
                Button("Groups") {
                    showingGroups = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Inventory (AISv3 mutations + item actions, Android
                // PR #15, mirror cycle 83): the inventory workspace
                // — folder navigation, global search, and the
                // organisation actions (create / rename / move /
                // trash / delete, landmark teleport confirm,
                // notecard reader). There is no INVENTORY screen in
                // this shell yet, so Inventory lives as its own
                // sheet, the same pattern as Text Mode and Groups.
                // Empty Trash is not wired (the base has no purge
                // verb — BF-83-1); Wear / Attach / Rez / Activate
                // are not wired (no base verbs — BF-83-6).
                Button("Inventory") {
                    showingInventory = true
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                // Pending offers (Android PR #5, mirror cycle 82):
                // the interactive banner for teleport lures, friend
                // requests, inventory offers and group invitations
                // — first offer only, Accept / Decline. It sits
                // above the chat composer, where the trunk puts it
                // above its chat tabs. ScriptDialog offers never
                // reach it (their sheet presents them); there is no
                // Block button (O82-2: the base has no mute verb).
                PendingOffersBannerView()
                // Chat composer (U-65): the first iOS chat bar —
                // trim → `/lua` macro first → the core's CmdLine
                // word match (`sendChatLine`, channel 0) → Say.
                // The bar lives here until the iOS shell grows a
                // CHAT · 2010 screen. See ChatComposer.swift.
                ChatComposerView()
                Spacer()
                Button("Log out", role: .destructive) {
                    bridge.logout()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
            }
            .padding()
            .background(theme.scheme.background.color)
            .navigationTitle(theme.header("Linkpoint"))
            .onAppear {
                // Voice gate: re-read the core's gate state now that
                // the session view is on screen — the region's
                // SimulatorFeatures answer usually lands after the
                // login returns, so the login-time read is stale.
                bridge.refreshVoiceAvailability()
                // U-62: re-read the moderation eligibility now that
                // the session view is on screen — group powers and
                // parcel data may have populated since login, and
                // enablement is evaluated fresh, never cached.
                bridge.refreshModerationContext()
                bridge.refreshVoiceParticipants()
                // U-67: re-read the nearby recording-consent
                // snapshot now that the session view is on screen
                // — the self row populates with the nearby feed
                // once the base half lands the field; until then
                // the snapshot stays empty, never fabricated.
                bridge.refreshNearbyRecordingConsent()
                // Script dialogs (mirror cycle 37): re-read the
                // core's ScriptDialog offers now that the session
                // view is on screen — a dialog the sim sent during
                // login surfaces here; the sheet presents while one
                // waits.
                bridge.refreshScriptDialogs()
                // Group chat / notices / offers (mirror cycle 82,
                // PR #5): re-read the core's group state now that
                // the session view is on screen — the membership
                // list, sessions, notices and offers usually land
                // after the login returns, so the login-time read
                // is stale.
                bridge.refreshGroupChat()
            }
            .onChange(of: bridge.groupTarget) { target in
                // A group opened from outside the Groups sheet
                // (the trunk's ViewerHost.groupTarget): open the
                // sheet; the sheet itself consumes the target.
                if target != nil {
                    showingGroups = true
                }
            }
            .sheet(isPresented: $showingMacroConsole) {
                MacroConsoleView()
            }
            .sheet(isPresented: $showingTextMode) {
                TextModeView()
            }
            .sheet(isPresented: $showingMinimap) {
                MinimapView()
                    .environmentObject(bridge)
            }
            .sheet(isPresented: $showingCamera) {
                CameraView()
            }
            .sheet(isPresented: $showingDirector) {
                DirectorView()
            }
            .sheet(isPresented: $showingLodSettings) {
                LodSettingsView()
            }
            .sheet(isPresented: $showingVoiceModeration) {
                VoiceModerationView()
            }
            .sheet(isPresented: $showingPrivacy) {
                RecordingConsentView()
            }
            .sheet(isPresented: $showingMotionSmoothing) {
                MotionInterpolationView()
            }
            .sheet(isPresented: $showingLanguage) {
                LanguageSettingsView()
            }
            .sheet(isPresented: $showingAccessibility) {
                AccessibilitySettingsView()
            }
            .sheet(isPresented: $showingControls) {
                WorldInputSettingsView(controller: bridge.worldInputController) { next in
                    _ = bridge.applyWorldInputConfig(next)
                }
            }
            .sheet(isPresented: $showingShadowDetail) {
                SpotShadowView()
            }
            .sheet(isPresented: $showingGlow) {
                GlowSettingsView()
                    .environmentObject(bridge)
            }
            .sheet(isPresented: $showingAssetStreaming) {
                AssetStreamingView()
            }
            .sheet(isPresented: $showingOmnifilter) {
                OmnifilterSettingsView()
            }
            .sheet(isPresented: $showingBugReports) {
                BugReportsView()
            }
            .sheet(isPresented: $showingAppearance) {
                AppearanceView()
            }
            .sheet(isPresented: $showingUpdates) {
                UpdateSettingsView(controller: bridge.updates)
            }
            // L$ Balance & Payments (mirror cycle 77): the balance
            // sheet opens from the "L$ Balance" button; tapping a
            // notice inside it opens the payment sheet for that
            // notice's target (the sheet owns that nested
            // presentation — see BalanceAndPaymentsView).
            .sheet(isPresented: $showingBalance) {
                BalanceAndPaymentsView()
            }
            // Groups (group chat sessions + notices, mirror cycle
            // 82, PR #5): the Groups sheet — the list, one open
            // session, the notices panel and the ChatterBox
            // invitations. It lives here until the iOS shell grows
            // a CHAT · 2010 screen — the same pattern as Text Mode
            // and Minimap.
            .sheet(isPresented: $showingGroups) {
                GroupChatView()
                    .environmentObject(bridge)
            }
            // Inventory (AISv3 mutations + item actions, mirror
            // cycle 83, PR #15): the inventory workspace — folder
            // navigation, global search, organisation actions,
            // landmark teleport confirm, notecard reader. It lives
            // here until the iOS shell grows an INVENTORY screen —
            // the same pattern as Text Mode and Groups.
            .sheet(isPresented: $showingInventory) {
                InventoryView()
                    .environmentObject(bridge)
            }
            // Teleport progress (mirror cycle 17): the sheet
            // presents whenever the bridge publishes a teleport
            // session and dismisses when it clears. A swipe-dismiss
            // clears the mirror through the bridge (the same clear
            // the Dismiss button performs). Caveat: the teleport
            // verbs live in the Text Mode sheet, and iOS shows one
            // modal at a time — started from inside that sheet, this
            // progress sheet may not surface until the Text Mode
            // sheet is dismissed; the live-leg / first-Xcode-build
            // pass decides whether the progress view moves inline
            // into TextModeView or the verbs move out. See
            // docs/TELEPORT-UI-IOS.md.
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
            // Script dialogs (llDialog / llTextBox, mirror cycle
            // 37): the sheet presents whenever an unanswered dialog
            // waits and dismisses when the queue clears. One at a
            // time, oldest first — the dialog the sheet shows is
            // `bridge.scriptDialogs.first`, so answering or ignoring
            // it surfaces the next. A swipe-dismiss ignores the
            // dialog (sends nothing; the script's listen times out).
            // The sheet lives here until the iOS shell grows a
            // CHAT · 2010 screen to host it — see
            // docs/SCRIPT-DIALOGS-IOS.md.
            .sheet(isPresented: Binding(
                get: { bridge.scriptDialogs.first != nil },
                set: { showing in if !showing, let dialog = bridge.scriptDialogs.first { bridge.dismissScriptDialog(dialog) } }
            )) {
                if bridge.scriptDialogs.first != nil {
                    ScriptDialogView()
                }
            }
            // Confirmed L$ payment (mirror cycle 77): the sheet
            // presents whenever the bridge holds a payment target
            // (People/profile entry when that view lands; today the
            // Text Mode Pay button and balance-notice taps present
            // the sheet locally from inside their own sheet, D77.7
            // — iOS shows one modal at a time) and dismisses when
            // it clears. A swipe-dismiss clears the target through
            // the bridge, sending nothing.
            .sheet(item: Binding(
                get: { bridge.paymentTarget },
                set: { target in if target == nil { bridge.dismissPaymentModal() } }
            )) { target in
                LindenPaymentView(target: target, onDismiss: { bridge.dismissPaymentModal() })
            }
            // External SLurl teleport confirm (mirror cycle 74,
            // Android Root.kt `ExternalTeleportConfirmDialog`):
            // an external link received while connected queues a
            // prompt on the bridge; the alert confirms the
            // teleport or dismisses it. The live teleport itself
            // waits on the direct-handle verb — confirming stamps
            // the teleport session and the live leg drives it (see
            // SessionBridge.teleportToSlurlDestination).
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

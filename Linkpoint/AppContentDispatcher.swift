// AppContentDispatcher.swift — Mirror cycle 357 (STAGED, not landed)
//
// The Apple mount decision (D-MOUNT-1..4, coordinator cycle 357):
// both Apple shells adopt Android's `activeContent` dispatcher
// pattern — mount in the dispatcher, frame in the shell. A shell
// takes only a content slot + the dispatcher's tab→screen switch;
// no screen is ever mounted through a shell.
//
// Android source (pinned-rev at a60b1d1c, commit
// a60b1d1ce7477f1946cd67cc0c63a1fc678f0500, v2.0.0.106,
// Root.kt blob 18fa1635f1171abffbc2b5e452f6180025ac969a,
// 110,022 B, 2,401 lines — git-blob SHA recomputed locally,
// MATCH): `Root.kt:222-289` — `activeContent` is a
// `movableContentOf { currentTab, isZen, toggleZen in ... }`
// whose `when (currentTab)` renders CHAT→ChatScreen,
// PEOPLE→FriendsScreen, RADAR→RadarScreen, MAP→MapScreen,
// WORLD→worldViewport, MORE→MoreScreen (Root.kt:261-280), and
// each of the four design-pack shells renders it through the
// same slot (`activeContent(tab, ...)` at Root.kt:297-508).
// `isWide` is `maxWidth >= 680.dp` (Root.kt:302).
//
// iOS PARAMETERS (translation, never a copy of Android code):
// - The six arms are keyed on staged-353 `DesignPackTab`
//   (chat/people/radar/map/world/more, same labels + SF Symbols)
//   — one enum for both the dispatcher and the shells, exactly
//   as Android's `Tab` serves both `Root` and the shells.
// - SwiftUI has no `movableContentOf`: the dispatcher renders
//   its arms as a `@ViewBuilder` computed property, and SwiftUI
//   preserves each arm's `@State` by view identity across tab
//   switches. Whether that preserves the world/chat state the
//   way Android's movable content does is a first-Xcode-build
//   check (D357-4) — it is NOT claimed here.
// - Android's zen mode has no iOS equivalent in this file: the
//   dispatcher takes no zen flag and hides no banners. The
//   banners Android renders above the slot (offers, autopilot,
//   script permission/dialog, error recovery, teleport sheet —
//   Root.kt:228-238, 282-283) are NOT re-authored here; they
//   belong to their own mirror pieces and mount above this
//   dispatcher's slot when they land.
// - Touch input, single-window phone/tablet, safe areas from the
//   host sheet. No macOS code: macOS mirrors D-MOUNT-1..4 in its
//   own parameters (D-C351-11 / D-C352-11 / D-C353-11).
//
// MOUNTS (this leg closes the three staged mount gaps):
// - D351-3 (DECIDED D-MOUNT-2): the scope canvas is a NEW
//   `RadarScreenView` — NOT a MinimapView reconciliation.
//   MinimapView is untouched; it stays the MAP arm's content.
//   The RADAR arm renders `RadarScreenView`, which composes the
//   staged-351 `RadarScopeOverlayView` with the host inputs
//   (`yawDegrees` = `-degrees(bodyYawRadians)`, `selfPoint` unit
//   canvas coords, `showMapBackdrop`).
// - D352-3 (DECIDED D-MOUNT-3): the More hub mounts as the
//   dispatcher's MORE arm → staged-352 `MoreHubView`. The host
//   supplies `accountLabel` + `presenceStatus` (no default —
//   the D352-2 rule) and receives the tapped `MoreScreen` /
//   profile tap; navigation itself stays with the host.
// - D353-3 (DECIDED D-MOUNT-4): staged-353
//   `DesignPackShellHost` mounts through the dispatcher — the
//   dispatcher owns wide/narrow + shell selection and passes
//   the arms as the host's single content slot. Legacy chromes
//   render the content bare until their shells are ported
//   (`DesignPackShellDispatch.shellKind` returns nil → content
//   bare, staged-353 `DesignPackShellHost.body`).
//
// LANDING DEPENDENCY: this file mounts the 351/352/353 pieces,
// so it lands WITH or AFTER 351 + 352 + 353 (and after
// 338→356 in the staged queue order — see LANDING-NOTE §4).
// It references staged-351 `RadarScopeOverlayView`, staged-352
// `MoreHubView` / `MorePresenceStatus` / `MoreScreen`, and
// staged-353 `DesignPackTab` / `DesignPackShellHost` /
// `DesignPackShellContext` / `DesignPackShellDispatch` /
// `CrtEffectsPreference` — it does NOT compile until those
// three land. It must NOT be applied to the staged-351/352/353
// files, which it never edits.

import SwiftUI

// MARK: - Mount inputs

/// Host inputs for the RADAR arm (D351-2, closed by this mount).
/// The avatar dots and the map backdrop are pre-existing trunk
/// elements, NOT part of R3 and NOT drawn by the overlay — the
/// future host composes them with this view (D357-2); this
/// struct carries only what the overlay itself takes.
struct RadarMountInputs {
    /// Body yaw in degrees, same sign as the trunk's `yawDeg`
    /// (`-degrees(bodyYawRadians)`).
    var yawDegrees: CGFloat = 0
    /// Self position in unit canvas coordinates (0...1);
    /// defaults to the canvas centre.
    var selfPoint: CGPoint = CGPoint(x: 0.5, y: 0.5)
    /// Whether the map backdrop is shown — the dim only
    /// applies then.
    var showMapBackdrop: Bool = false
}

/// Host inputs for the MORE arm (D352-2 / D352-3, closed by
/// this mount). `presenceStatus` has NO default — the host
/// must supply the real status once base lands
/// `presenceConfig` (live presence is BLOCKED ON BASE); do not
/// invent a default (ONLINE would misrepresent an unknown
/// status).
struct MoreMountInputs {
    /// The resident name — the host decides the label source
    /// (live `LoginProfile` has `label` as
    /// `"\(name) (\(gridKey))"` but no `activeAccountLabel`
    /// equivalent).
    var accountLabel: String
    var presenceStatus: MorePresenceStatus
    var onOpenProfile: () -> Void = {}
    var onOpenScreen: (MoreScreen) -> Void = { _ in }
}

/// Host inputs for the shell frame (D353-9, closed by this
/// mount). Everything the shells render except the three facts
/// the dispatcher itself owns: `selectedTab` (the dispatcher's
/// own state), `isWide` (measured here from the width), and
/// `presenceStatus` (taken from the MORE arm's inputs, so the
/// shell chip and the hub card can never disagree).
struct AppContentShellInputs {
    var title: String
    var subtitle: String
    var balance: String
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    var savedAccountCount: Int = 0
    var accountLabel: String = "Resident"
    var gridLabel: String = "—"
    var isKeyboardVisible: Bool = false
    var onOpenBalance: () -> Void = {}
    var onOpenMyProfile: () -> Void = {}
    var onOpenAppearance: () -> Void = {}
    var onLogout: () -> Void = {}
    var onSelectPresence: (MorePresenceStatus) -> Void = { _ in }
    var onTeleportBack: () -> Void = {}
    var onTeleportForward: () -> Void = {}
    var onOpenAltSwitcher: () -> Void = {}
    var onOpenPresenceSettings: () -> Void = {}
}

// MARK: - Radar screen (D-MOUNT-2)

/// The NEW RadarScreen view (D351-3 DECIDED): the scope canvas
/// is its own view, not a MinimapView reconciliation.
/// Composes the staged-351 overlay with the mount inputs; the
/// CRT value comes from the shared pref (D357-1 — the D351-1
/// mount stance flips to the pref here, at the landing of the
/// dispatcher, exactly as staged-353 §4 prescribes).
/// Avatar dots + map backdrop compose here in a follow-up
/// (D357-2) — they are NOT invented here.
struct RadarScreenView: View {
    var layout: LayoutPack
    var inputs: RadarMountInputs = RadarMountInputs()

    #if canImport(UIKit)
    @EnvironmentObject private var bridge: SessionBridge
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @State private var actionAvatar: RadarNearbyAvatar?
    @State private var pollTimer: Timer?

    private static let waterColor = Color(red: 27 / 255, green: 58 / 255, blue: 92 / 255)
    #endif

    var body: some View {
        #if canImport(UIKit)
        VStack(spacing: 0) {
            if navigation.autoPilotState != .idle {
                autoPilotBanner
            }
            radarCanvas
            radarControlsAndList
        }
        .onAppear { startForegroundRadar() }
        .onDisappear { stopForegroundRadar() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                startForegroundRadar()
            } else {
                stopForegroundRadar()
            }
        }
        .confirmationDialog(
            actionAvatar?.name ?? "Resident",
            isPresented: Binding(
                get: { actionAvatar != nil },
                set: { showing in if !showing { actionAvatar = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let avatar = actionAvatar {
                Button("Teleport to \(avatar.name ?? "Resident")") {
                    navigation.teleportToAvatar(avatar)
                }
                Button("Walk To") {
                    navigation.walkToAvatar(avatar)
                }
                Button("Follow") {
                    _ = navigation.followAvatar(avatar)
                }
                Button("Look At") {
                    navigation.lookAtAvatar(avatar)
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        #else
        RadarScopeOverlayView(
            layout: layout,
            crtEffectsEnabled: CrtEffectsPreference.shared.isEnabled,
            yawDegrees: inputs.yawDegrees,
            selfPoint: inputs.selfPoint,
            showMapBackdrop: inputs.showMapBackdrop
        )
        #endif
    }

    #if canImport(UIKit)
    private var autoPilotBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.walk")
                .accessibilityHidden(true)
            Text(autoPilotBannerText)
                .font(.subheadline)
                .lineLimit(2)
            Spacer()
            Button("Stop", role: .destructive) {
                navigation.stopAutoPilot()
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 44)
            .accessibilityLabel("Stop auto-pilot")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.regularMaterial)
    }

    private var autoPilotBannerText: String {
        switch navigation.autoPilotState {
        case .idle:
            return ""
        case .walkingTo(_, _, _, let label):
            return "Walking to \(label)"
        case .following(_, let targetName, _):
            return "Following \(targetName ?? "Resident")"
        }
    }

    private var nearbyAvatars: [RadarNearbyAvatar] {
        guard let markers = bridge.minimapSnapshot?.markers else { return [] }
        return markers.compactMap { marker in
            guard marker.kind == .friend || marker.kind == .other || marker.kind == .party,
                  let uuid = UUID(uuidString: marker.id) else { return nil }
            return RadarNearbyAvatar(
                id: uuid,
                name: marker.name,
                x: Int(marker.x.rounded()),
                y: Int(marker.y.rounded()),
                z: Int(marker.z.rounded())
            )
        }
    }

    private var radarCanvas: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let snapshot = bridge.minimapSnapshot
            let selfPos = snapshot?.selfPosition
            let selfPoint = selfPos.map {
                CGPoint(
                    x: min(max($0.x / 256.0, 0), 1),
                    y: min(max(1.0 - $0.y / 256.0, 0), 1)
                )
            } ?? inputs.selfPoint
            let yawDegrees: CGFloat = snapshot?.cameraYawRadians.map {
                CGFloat(-Double($0) * 180.0 / Double.pi)
            } ?? inputs.yawDegrees
            let showBackdrop = navigation.showRadarMapBackdrop || inputs.showMapBackdrop
            let _ = navigation.tileLoader.revision

            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Self.waterColor)

                if showBackdrop,
                   let snapshot,
                   !snapshot.isVectorGrid,
                   snapshot.regionHandle != 0,
                   let server = navigation.mapServerURL {
                    let grid = MinimapGeometry.regionGridXY(handle: snapshot.regionHandle)
                    if let uiImage = navigation.tileLoader.cachedImage(
                        x: grid.x, y: grid.y, mapServerURL: server, zoomLevel: 1
                    ) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .interpolation(.medium)
                            .frame(width: size, height: size)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityHidden(true)
                    }
                }

                RadarScopeOverlayView(
                    layout: layout,
                    crtEffectsEnabled: CrtEffectsPreference.shared.isEnabled,
                    yawDegrees: yawDegrees,
                    selfPoint: selfPoint,
                    showMapBackdrop: showBackdrop
                )
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                // Nearby avatar dots positioned via RadarMapGeometry
                ForEach(nearbyAvatars, id: \.id) { avatar in
                    let pt = RadarMapGeometry.regionCoordsToCanvasOffset(
                        regionX: Float(avatar.x),
                        regionY: Float(avatar.y),
                        canvasWidth: Float(size),
                        canvasHeight: Float(size)
                    )
                    Circle()
                        .fill(Color.cyan)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                        .position(x: CGFloat(pt.x), y: CGFloat(pt.y))
                        .accessibilityHidden(true)
                }

                // Self marker
                if let selfPos {
                    let pt = RadarMapGeometry.regionCoordsToCanvasOffset(
                        regionX: Float(selfPos.x),
                        regionY: Float(selfPos.y),
                        canvasWidth: Float(size),
                        canvasHeight: Float(size)
                    )
                    Circle()
                        .fill(Color.yellow)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Color.white, lineWidth: 2))
                        .position(x: CGFloat(pt.x), y: CGFloat(pt.y))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: size, height: size)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            .contentShape(Rectangle())
            .onTapGesture { point in
                let originX = (proxy.size.width - size) / 2
                let originY = (proxy.size.height - size) / 2
                let localX = Float(point.x - originX)
                let localY = Float(point.y - originY)
                if let hit = RadarMapGeometry.hitTestAvatarOnCanvas(
                    tapX: localX,
                    tapY: localY,
                    canvasWidth: Float(size),
                    canvasHeight: Float(size),
                    nearby: nearbyAvatars,
                    hitRadiusPx: 22
                ) {
                    navigation.selectedRadarAvatar = hit
                    actionAvatar = hit
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(radarAccessibilitySummary)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 440)
        .padding(.horizontal)
    }

    private var radarAccessibilitySummary: String {
        if let snapshot = bridge.minimapSnapshot {
            return "Radar scope. \(RadarAccessibility.summarizeMinimap(snapshot))"
        }
        return "Radar scope. Not connected."
    }

    private var radarControlsAndList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Map backdrop", isOn: $navigation.showRadarMapBackdrop)
                .frame(minHeight: 44)
                .padding(.horizontal)
                .accessibilityLabel("Show map tile backdrop under radar scope")

            if let notice = navigation.lastNavigationNotice, !notice.isEmpty {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
            }

            List {
                Section("Nearby Residents (\(nearbyAvatars.count))") {
                    if nearbyAvatars.isEmpty {
                        Text("No nearby residents detected.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(nearbyAvatars, id: \.id) { avatar in
                            Button {
                                navigation.selectedRadarAvatar = avatar
                                actionAvatar = avatar
                            } label: {
                                HStack {
                                    Text(avatar.name ?? "Resident")
                                        .font(.body)
                                    Spacer()
                                    Text("(\(avatar.x), \(avatar.y), \(avatar.z))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44)
                            }
                            .accessibilityLabel("\(avatar.name ?? "Resident") at \(avatar.x), \(avatar.y), \(avatar.z)")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private func startForegroundRadar() {
        guard scenePhase == .active else { return }
        navigation.setMapOrRadarVisible(true)
        bridge.refreshMinimap()
        requestRadarTile()
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                bridge.refreshMinimap()
            }
        }
    }

    private func stopForegroundRadar() {
        pollTimer?.invalidate()
        pollTimer = nil
        navigation.setMapOrRadarVisible(false)
    }

    private func requestRadarTile() {
        guard let snapshot = bridge.minimapSnapshot,
              !snapshot.isVectorGrid,
              snapshot.regionHandle != 0,
              let server = navigation.mapServerURL else { return }
        let grid = MinimapGeometry.regionGridXY(handle: snapshot.regionHandle)
        navigation.tileLoader.requestTile(x: grid.x, y: grid.y, mapServerURL: server, zoomLevel: 1)
    }
    #endif
}

// MARK: - Dispatcher

/// The iOS `activeContent` dispatcher (D-MOUNT-1): the
/// tab→screen switch for the connected session. The six arms
/// mirror Android `Root.kt:261-280` (CHAT→ChatScreen,
/// PEOPLE→FriendsScreen, RADAR→RadarScreen, MAP→MapScreen,
/// WORLD→worldViewport, MORE→MoreScreen), translated to the
/// live iOS surfaces that exist today:
///
/// - CHAT → `ChatComposerView` (live — the in-session local-chat
///   composer; a full ChatScreen lands in a later milestone).
/// - PEOPLE → `GroupChatView` (live — the nearest live people
///   surface; a FriendsScreen does NOT exist on iOS yet, D357-3).
/// - RADAR → `RadarScreenView` (NEW this leg — the staged-351
///   scope, D-MOUNT-2).
/// - MAP → `MinimapView` (live — untouched by this leg; the MAP
///   arm uses it as the map screen, which is not a reconciliation
///   of the radar scope into it).
/// - WORLD → the honest not-landed placeholder (the 3D world
///   view has not landed on iOS yet — same copy as live
///   `DockedSessionHost`'s `world_3d` panel builder).
/// - MORE → `MoreHubView` (staged-352, D-MOUNT-3).
///
/// The dispatcher owns `isWide` (measured here, `width >= 680`
/// pt — staged-353 D353-7, Android `Root.kt:302`) and shell
/// selection (via staged-353 `DesignPackShellHost`), and passes
/// the arms as the shell's single content slot. A shell never
/// mounts a screen itself.
enum AppContentDispatcher {

    /// Pure, testable arm table: which content kind each tab
    /// renders. The view's `activeContent` switch must match
    /// this table arm for arm (vectors §5 asserts it).
    enum ScreenKind: Equatable {
        case chat
        case people
        case radar
        case map
        case world
        case more
    }

    static func screenKind(for tab: DesignPackTab) -> ScreenKind {
        switch tab {
        case .chat: return .chat
        case .people: return .people
        case .radar: return .radar
        case .map: return .map
        case .world: return .world
        case .more: return .more
        }
    }

    /// Wide rule (D353-7): `width >= 680` pt, the staged-353
    /// `DesignPackShellDispatch.wideWidthThreshold` (Android
    /// `Root.kt:302`, `maxWidth >= 680.dp`). The dispatcher
    /// measures its own width; the shells take the boolean.
    static func isWide(width: CGFloat) -> Bool {
        width >= DesignPackShellDispatch.wideWidthThreshold
    }

    /// Pure, testable shell-context builder: the dispatcher
    /// supplies `selectedTab`, `isWide`, and `presenceStatus`
    /// (from the MORE arm's inputs); everything else comes
    /// from `AppContentShellInputs`. The `onSelectTab` callback
    /// is the dispatcher's own tab switch, passed in by the
    /// view (it cannot be built here, so it defaults to a
    /// no-op for the pure-function tests).
    static func makeShellContext(
        shell: AppContentShellInputs,
        selectedTab: DesignPackTab,
        isWide: Bool,
        presenceStatus: MorePresenceStatus,
        onSelectTab: @escaping (DesignPackTab) -> Void = { _ in }
    ) -> DesignPackShellContext {
        DesignPackShellContext(
            title: shell.title,
            subtitle: shell.subtitle,
            balance: shell.balance,
            selectedTab: selectedTab,
            isWide: isWide,
            isKeyboardVisible: shell.isKeyboardVisible,
            presenceStatus: presenceStatus,
            canGoBack: shell.canGoBack,
            canGoForward: shell.canGoForward,
            savedAccountCount: shell.savedAccountCount,
            accountLabel: shell.accountLabel,
            gridLabel: shell.gridLabel,
            onSelectTab: onSelectTab,
            onOpenBalance: shell.onOpenBalance,
            onOpenMyProfile: shell.onOpenMyProfile,
            onOpenAppearance: shell.onOpenAppearance,
            onLogout: shell.onLogout,
            onSelectPresence: shell.onSelectPresence,
            onTeleportBack: shell.onTeleportBack,
            onTeleportForward: shell.onTeleportForward,
            onOpenAltSwitcher: shell.onOpenAltSwitcher,
            onOpenPresenceSettings: shell.onOpenPresenceSettings
        )
    }
}

/// The dispatcher view: measures its width, frames the active
/// arm in the design-pack shell (or bare, for legacy chromes),
/// and switches arms on tab selection. STAGED — the ContentView
/// wiring is a landing-step patch (D357-5): the mount site
/// needs the session facts (presence, account label, yaw) from
/// the bridge, which are the standing base gaps, so no
/// ContentView patch is staged here and no bridge API is
/// invented.
#if canImport(UIKit)
struct AppContentDispatcherView: View {
    var layout: LayoutPack
    var radar: RadarMountInputs = RadarMountInputs()
    var more: MoreMountInputs
    var shell: AppContentShellInputs
    var initialTab: DesignPackTab = .chat

    @State private var selectedTab: DesignPackTab

    init(
        layout: LayoutPack,
        radar: RadarMountInputs = RadarMountInputs(),
        more: MoreMountInputs,
        shell: AppContentShellInputs,
        initialTab: DesignPackTab = .chat
    ) {
        self.layout = layout
        self.radar = radar
        self.more = more
        self.shell = shell
        self.initialTab = initialTab
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = AppContentDispatcher.isWide(width: proxy.size.width)
            let context = AppContentDispatcher.makeShellContext(
                shell: shell,
                selectedTab: selectedTab,
                isWide: wide,
                presenceStatus: more.presenceStatus,
                onSelectTab: { selectedTab = $0 }
            )
            DesignPackShellHost(layout: layout, context: context) {
                activeContent
            }
        }
    }

    /// The tab→screen switch (D-MOUNT-1): the single content
    /// slot the shells frame. Must match
    /// `AppContentDispatcher.screenKind(for:)` arm for arm.
    @ViewBuilder
    private var activeContent: some View {
        switch selectedTab {
        case .chat:
            ChatComposerView()
        case .people:
            GroupChatView()
        case .radar:
            RadarScreenView(layout: layout, inputs: radar)
        case .map:
            MapTabView()
        case .world:
            Text("The 3D world view lands in a later milestone — this cycle is the login milestone.")
                .accessibilityLabel("3D world view not available yet")
        case .more:
            MoreHubView(
                accountLabel: more.accountLabel,
                presenceStatus: more.presenceStatus,
                onOpenProfile: more.onOpenProfile,
                onOpenScreen: more.onOpenScreen
            )
        }
    }
}
#endif

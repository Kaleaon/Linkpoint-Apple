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
    var onOpenSettingsDestination: (String) -> Void = { _ in }
    var onOpenMcpAgent: (() -> Void)?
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
    var voiceHostPresent: Bool = false
    var collapseSecondaryHeaderActions: Bool = false
    var voiceInputs: SplitCockpitHeaderPolicy.VoiceInputs = .init()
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
/// Composes the decorative `RadarScopeOverlayView` with live
/// nearby avatar dots, self dot, tap hit-testing via
/// `RadarMapGeometry`, a distance-sorted resident list, a VoiceOver
/// spatial summary, and a resident action sheet wired to
/// `SessionBridge`.
struct RadarScreenView: View {
    @Environment(\.locale) private var locale
    var layout: LayoutPack?
    var inputs: RadarMountInputs = RadarMountInputs()

    #if canImport(UIKit)
        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @Environment(TeleportStore.self) private var teleportStore
        @Environment(SocialChatStore.self) private var socialChatStore
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
        @Environment(NavigationCoordinator.self) private var navigation
        @Environment(ContactSetsStore.self) private var contactSetsStore
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointColourblindPreset) private var colourblindPreset
        @Environment(\.linkpointHighContrast) private var highContrast
        @Environment(\.scenePhase) private var scenePhase
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var pollTimer: Timer?
        @State private var activeModal: RadarScreenModal?
        @State private var statusBanner: String?
        @State private var expandedResidentId: String?
        @State private var selectedContactSetId: UUID?
        @State private var searchQuery = ""
        @State private var avatarFilter: RadarAvatarFilter = .all
        @State private var avatarSort: RadarAvatarSort = .distance
        @State private var moderationBarResidentIds: Set<String> = []
        @State private var expandedObjectLocalId: Int64?
        @State private var nearbySceneObjects: [TextModeObject] = []
        @State private var pulseActive = false
        @State private var showAlertSettings = false
        @State private var pendingDestructiveAction: PendingDestructiveAction?

        private static let waterColor = Color(red: 27 / 255, green: 58 / 255, blue: 92 / 255) // linkpoint-theme-opt-out: 2D radar/map water surface rendering tint

        private var resolvedLayout: LayoutPack {
            layout ?? theme.layout
        }

        private var resolvedYawDegrees: CGFloat {
            if inputs.yawDegrees != 0 {
                return inputs.yawDegrees
            }
            if let cameraYaw = teleportStore.minimapSnapshot?.cameraYawRadians {
                return CGFloat(-Double(cameraYaw) * 180.0 / Double.pi)
            }
            return -CGFloat(renderingSettingsStore.movementBodyYaw) * 180 / .pi
        }

        private var isConnected: Bool {
            lifecycleStore.hasLiveSession
        }

        private var canModerateLand: Bool {
            teleportStore.isCurrentSessionGodlike
                || teleportStore.isGodlike
                || teleportStore.isCurrentRegionEstateManager
                || teleportStore.parcelCapabilities.supportsSlice2AnyParcelMutation
        }

        var body: some View {
            @Bindable var navigation = navigation
            let snapshot = teleportStore.minimapSnapshot
            // @shownames=n anonymises at the source (session
            // 1481): scope labels, the resident list, the
            // VoiceOver summary, and the action sheet all read
            // these values, so none can leak a real name while
            // ids (pay/follow/profile) stay intact.
            let alertSettings = teleportStore.radarAlertSettings
            let residents = (snapshot.map(RadarScreenModel.residents(from:)) ?? [])
                .map { resident -> RadarResident in
                    let bornOn = resident.uuid.flatMap { socialChatStore.cachedBornOn(for: $0) }
                    let ageDays = RadarAvatarAgeParser.ageDays(from: bornOn)
                    let isYoung = RadarAvatarAgeParser.isYoungAvatar(
                        ageDays: ageDays,
                        thresholdDays: alertSettings.ageAlertThresholdDays
                    )
                    return RadarResident(
                        id: resident.id,
                        name: RlvaUiGateDecision.displayResidentName(
                            resident.name,
                            store: commerceInventoryStore.rlvaRestrictions
                        ),
                        kind: resident.kind,
                        x: resident.x,
                        y: resident.y,
                        z: resident.z,
                        distanceMetres: resident.distanceMetres,
                        bearingDegrees: resident.bearingDegrees,
                        altitudeMark: resident.altitudeMark,
                        ageDays: ageDays,
                        isYoungAvatarAlert: isYoung,
                        firstSeenAt: resident.firstSeenAt,
                        isTyping: resident.isTyping,
                        isSitting: resident.isSitting
                    )
                }
            let polarObjects = RadarPolarScopeModel.polarObjects(
                from: nearbySceneObjects,
                selfPosition: snapshot?.selfPosition
            )
            let nearestSummary = RadarPolarScopeModel.nearestTargetSummary(
                residents: residents,
                objects: polarObjects,
                selfPosition: snapshot?.selfPosition
            )
            ScrollView {
                VStack(alignment: .leading, spacing: theme.spacing(.relaxed)) {
                    navigationAutoPilotBanner
                    if let statusBanner = statusBanner ?? teleportStore.lastRadarAlertBanner ?? navigation.lastNavigationNotice,
                       !statusBanner.isEmpty {
                        HStack(spacing: theme.spacing(.cozy)) {
                            Text(statusBanner)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Button(L10n.Common.dismiss.key) {
                                self.statusBanner = nil
                                teleportStore.dismissRadarAlertBanner()
                                navigation.lastNavigationNotice = nil
                            }
                            .linkpointFont(.footnote)
                            .frame(minWidth: 48, minHeight: 48)
                        }
                        .linkpointPadding(.horizontal, .regular)
                        .linkpointPadding(.vertical, .compact)
                        .linkpointCardSurface(.small)
                        .linkpointPoliteStatus(statusBanner)
                        .accessibilityIdentifier("radar_status_banner")
                    }

                    radarScope(
                        snapshot: snapshot,
                        residents: residents,
                        polarObjects: polarObjects,
                        nearestSummary: nearestSummary
                    )
                    AccessibleSwitchRow(
                        title: L10n.Shell.Radar.mapBackdrop.localized(in: locale),
                        isOn: $navigation.showRadarMapBackdrop,
                        accessibilityLabelOverride: L10n.Shell.Radar.mapBackdropA11y.localized(in: locale)
                    )
                    radarAlertSettingsCard
                    residentList(snapshot: snapshot, residents: residents)
                    nearbyObjectsList(snapshot: snapshot, polarObjects: polarObjects)
                }
                .padding()
            }
            .background(theme.scheme.background.color)
            .onAppear {
                startForegroundRadar()
                if !reduceMotion {
                    withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                        pulseActive = true
                    }
                }
            }
            .onDisappear {
                stopForegroundRadar()
                pulseActive = false
            }
            .onChange(of: reduceMotion) { _, isReduced in
                if isReduced {
                    pulseActive = false
                } else {
                    withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                        pulseActive = true
                    }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    startForegroundRadar()
                } else {
                    stopForegroundRadar()
                }
            }
            .sheet(item: $activeModal) { modal in
                switch modal {
                case .actions(let resident):
                    radarResidentActionSheet(for: resident)
                case .inspectObject(let object):
                    ObjectInteractionSheetView(object: object)
                case .payment(let target):
                    LindenPaymentView(target: target) {
                        commerceInventoryStore.dismissPaymentModal()
                        activeModal = nil
                    }
                case .teleport:
                    radarTeleportModalContent
                case .reportAbuse(let prefill):
                    AbuseReportSheetView(prefill: prefill) { confirmation in
                        statusBanner = confirmation
                    }
                }
            }
            .destructiveConfirmation($pendingDestructiveAction)
        }

        private func radarResidentActionSheet(for resident: RadarResident) -> some View {
            let isSelfAvatar = resident.uuid != nil && resident.uuid == lifecycleStore.selfId
            return RadarResidentActionSheet(
                resident: resident,
                availability: teleportStore.radarActionAvailability(
                    for: resident,
                    isConnected: isConnected,
                    movementAutoPilotState: navigation.autoPilotState
                ),
                isSelfAvatar: isSelfAvatar,
                renderSetting: renderingSettingsStore.avatarRenderSetting(for: resident.uuid),
                onSetRenderSetting: { nextSetting in
                    guard let uuid = resident.uuid else { return false }
                    let accepted = renderingSettingsStore.setAvatarRenderSetting(
                        nextSetting,
                        for: uuid,
                        name: resident.displayName,
                        selfAvatarId: lifecycleStore.selfId
                    )
                    if accepted {
                        statusBanner = "Set \(resident.displayName) to \(nextSetting.label)."
                    }
                    return accepted
                },
                onSendIM: { text in
                    guard let uuid = resident.uuid else {
                        return .disabled(reason: L10n.Shell.Radar.imUnavailableId.localized(in: locale))
                    }
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        return .failed(reason: L10n.Shell.Radar.imEnterMessage.localized(in: locale))
                    }
                    if socialChatStore.sendInstantMessage(partnerId: uuid, text: trimmed) {
                        statusBanner = L10n.Shell.Radar.sentImTo.formatted(
                            in: locale,
                            values: ["name": resident.displayName]
                        )
                        return .sentInstantMessage(partnerId: uuid, text: trimmed)
                    }
                    // Session 1478 (s1477 residue): a send
                    // refused by `@sendim=n` reports the
                    // restriction, not the generic failure.
                    // Per-target exception yields nil here.
                    return .failed(
                        reason: RlvaUiGateDecision
                            .sendImBlockedNotice(
                                store: commerceInventoryStore
                                    .rlvaRestrictions,
                                targetId: uuid,
                                locale: locale
                            )
                            ?? L10n.Shell.Radar.imSendFailed
                            .localized(in: locale)
                    )
                },
                onPay: {
                    performAvatarAction(.pay, for: resident)
                },
                onTeleport: {
                    performAvatarTeleport(for: resident)
                },
                onWalkTo: {
                    let avatar = radarNearbyAvatar(for: resident)
                    navigation.walkToAvatar(avatar)
                    statusBanner = L10n.Shell.Radar.walkingTo.formatted(
                        in: locale,
                        values: ["name": resident.displayName]
                    )
                    activeModal = nil
                },
                onLookAt: {
                    performAvatarAction(.lookAt, for: resident)
                    activeModal = nil
                },
                onToggleFollow: {
                    toggleAvatarFollow(for: resident)
                },
                onProfile: {
                    guard let uuid = resident.uuid else {
                        return .disabled(reason: L10n.Shell.Radar.profileUnavailableId.localized(in: locale))
                    }
                    socialChatStore.openProfile(id: uuid, name: resident.displayName)
                    activeModal = nil
                    return .requestedProfile(agentId: uuid)
                },
                onMute: {
                    guard let uuid = resident.uuid else {
                        return .disabled(reason: L10n.Shell.Radar.muteUnavailableId.localized(in: locale))
                    }
                    let outcome = socialChatStore.muteResident(agentId: uuid, name: resident.displayName)
                    statusBanner = outcome.statusMessage
                    switch outcome {
                    case .succeeded:
                        return .mutedAvatar(agentId: uuid)
                    case .disconnected(let reason), .unsupported(let reason):
                        return .disabled(reason: reason)
                    case .rejected(let reason), .failed(let reason):
                        return .failed(reason: reason)
                    }
                },
                onClose: {
                    activeModal = nil
                }
            )
        }

        @ViewBuilder
        private var radarTeleportModalContent: some View {
            if let teleportSession = navigation.teleportSession {
                TeleportProgressView(
                    session: teleportSession,
                    isConnected: isConnected,
                    onRetry: { navigation.retryTeleport() },
                    onCancel: {
                        navigation.cancelTeleport()
                        activeModal = nil
                    },
                    onDismiss: {
                        navigation.cancelTeleport()
                        activeModal = nil
                    }
                )
            } else {
                VStack(spacing: theme.spacing(.regular)) {
                    Text(L10n.Shell.Radar.teleportSessionEnded.key)
                        .linkpointFont(.body)
                    Button(L10n.Shell.Common.done.key) { activeModal = nil }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
                .padding()
            }
        }

        @ViewBuilder
        private var navigationAutoPilotBanner: some View {
            if navigation.autoPilotState != .idle {
                HStack(spacing: theme.spacing(.regular)) {
                    Image(systemName: LinkpointIcons.Avatar.walk.systemName)
                        .accessibilityHidden(true)
                    Text(navigationAutoPilotBannerText)
                        .linkpointFont(.subheadline)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Button(L10n.Shell.Radar.stop.key, role: .destructive) {
                        navigation.stopAutoPilot()
                        statusBanner = AutoPilotStopMessageLabels
                            .autopilotStopped(locale: locale)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .accessibilityLabel(L10n.Shell.Radar.stopAutopilotA11y.key)
                }
                .linkpointPadding(.regular)
                .background(theme.scheme.primaryContainer.color.opacity(0.35), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                .accessibilityIdentifier("radar_autopilot_banner")
            }
        }

        private var navigationAutoPilotBannerText: String {
            switch navigation.autoPilotState {
            case .idle:
                return ""
            case .walkingTo(let label, _, _, _, _):
                return L10n.Shell.Radar.walkingToLabel.formatted(in: locale, values: ["label": label])
            case .following(_, let targetName, let distance):
                return L10n.Shell.Radar.followingDistance.formatted(
                    in: locale,
                    values: ["name": targetName, "distance": "\(Int(distance.rounded()))"]
                )
            }
        }

        private func radarScope(
            snapshot: MinimapSnapshot?,
            residents: [RadarResident],
            polarObjects: [RadarPolarObject],
            nearestSummary: RadarNearestTargetSummary
        ) -> some View {
            let spatialSummary = snapshot.map { RadarAccessibility.summarizeMinimap($0, locale: locale) }
                ?? L10n.Shell.Radar.regionRadarNotConnected.localized(in: locale)
            let preset = renderingSettingsStore.accessibilitySettings.colourblind
            let friendColor = AccessibilityCueColors.color(for: .radarFriend, preset: preset)
                ?? theme.extra.ok.color
            let strangerColor = AccessibilityCueColors.color(for: .radarStranger, preset: preset)
                ?? theme.scheme.error.color
            let blockedColor = theme.scheme.error.color
            let objectColor = theme.scheme.tertiary.color
            let selfColor = theme.scheme.primary.color
            let borderColor = theme.scheme.onPrimary.color
            let showBackdrop = navigation.showRadarMapBackdrop || inputs.showMapBackdrop
            let selfX = Float(snapshot?.selfPosition?.x ?? 128)
            let selfY = Float(snapshot?.selfPosition?.y ?? 128)
            let selfZ = snapshot?.selfPosition?.z
            _ = navigation.tileLoader.revision

            return GeometryReader { proxy in
                ZStack {
                    if showBackdrop {
                        RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                            .fill(Self.waterColor)
                        if let snapshot,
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
                                    .frame(width: proxy.size.width, height: proxy.size.height)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                                    .accessibilityHidden(true)
                            }
                        }
                    }

                    RadarScopeOverlayView(
                        layout: resolvedLayout,
                        crtEffectsEnabled: CrtEffectsPreference.shared.isEnabled,
                        yawDegrees: resolvedYawDegrees,
                        selfPoint: CGPoint(x: 0.5, y: 0.5),
                        showMapBackdrop: showBackdrop,
                        usePolarRings: true
                    )

                    // Self-centered resident pulse (gated on Reduce Motion).
                    if !reduceMotion {
                        Circle()
                            .stroke(selfColor.opacity(pulseActive ? 0.15 : 0.65), lineWidth: 2)
                            .frame(width: pulseActive ? 34 : 14, height: pulseActive ? 34 : 14)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }

                    Canvas { context, size in
                        let width = Float(size.width)
                        let height = Float(size.height)

                        // Nearby object square markers.
                        for obj in polarObjects.prefix(40) {
                            let pos = RadarPolarScopeModel.polarCoordsToCanvasOffset(
                                targetX: Float(obj.x),
                                targetY: Float(obj.y),
                                selfX: selfX,
                                selfY: selfY,
                                canvasWidth: width,
                                canvasHeight: height
                            )
                            let center = CGPoint(x: CGFloat(pos.x), y: CGFloat(pos.y))
                            let half: CGFloat = 4.5
                            let square = CGRect(x: center.x - half, y: center.y - half, width: half * 2, height: half * 2)
                            let path = Path(square)
                            context.fill(path, with: .color(objectColor.opacity(0.32)))
                            context.stroke(path, with: .color(objectColor), lineWidth: 1.5)
                        }

                        // Nearby resident markers (Friend diamond, Resident circle, Blocked crossed square).
                        for resident in residents {
                            let pos = RadarPolarScopeModel.polarCoordsToCanvasOffset(
                                targetX: Float(resident.x),
                                targetY: Float(resident.y),
                                selfX: selfX,
                                selfY: selfY,
                                canvasWidth: width,
                                canvasHeight: height
                            )
                            let center = CGPoint(x: CGFloat(pos.x), y: CGFloat(pos.y))
                            let isBlocked = resident.uuid.map { socialChatStore.isResidentMuted($0, name: resident.displayName) } ?? false
                            let shape = RadarPolarScopeModel.markerShape(for: resident, isBlocked: isBlocked)

                            switch shape {
                            case .friendDiamond:
                                let half: CGFloat = 6.5
                                var diamond = Path()
                                diamond.move(to: CGPoint(x: center.x, y: center.y - half))
                                diamond.addLine(to: CGPoint(x: center.x + half, y: center.y))
                                diamond.addLine(to: CGPoint(x: center.x, y: center.y + half))
                                diamond.addLine(to: CGPoint(x: center.x - half, y: center.y))
                                diamond.closeSubpath()
                                context.fill(diamond, with: .color(friendColor))
                                context.stroke(diamond, with: .color(borderColor), lineWidth: 1.5)
                            case .residentCircle:
                                let radius: CGFloat = 5.5
                                let circleRect = CGRect(
                                    x: center.x - radius,
                                    y: center.y - radius,
                                    width: radius * 2,
                                    height: radius * 2
                                )
                                let circle = Path(ellipseIn: circleRect)
                                context.fill(circle, with: .color(strangerColor))
                                context.stroke(circle, with: .color(borderColor), lineWidth: 1.5)
                                if resident.isParty {
                                    context.stroke(
                                        Path(ellipseIn: circleRect.insetBy(dx: -3, dy: -3)),
                                        with: .color(friendColor),
                                        lineWidth: 1.25
                                    )
                                }
                            case .blockedCrossedSquare:
                                let half: CGFloat = 6
                                let rect = CGRect(x: center.x - half, y: center.y - half, width: half * 2, height: half * 2)
                                context.fill(Path(rect), with: .color(blockedColor.opacity(0.25)))
                                context.stroke(Path(rect), with: .color(blockedColor), lineWidth: 1.75)
                                var cross = Path()
                                cross.move(to: CGPoint(x: rect.minX, y: rect.minY))
                                cross.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                                cross.move(to: CGPoint(x: rect.maxX, y: rect.minY))
                                cross.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                                context.stroke(cross, with: .color(blockedColor), lineWidth: 1.5)
                            case .objectSquare:
                                break
                            }

                            if let badge = RadarPolarScopeModel.formatElevationBadge(targetZ: resident.z, selfZ: selfZ) {
                                // GraphicsContext.draw needs a Text, not some View,
                                // so style with Text-returning modifiers here.
                                let text = Text(badge)
                                    .font(UiFontScale.font(basePt: 11, scale: 1)) // Canvas GraphicsContext.draw requires a Text-returning font modifier; UiFontScale keeps Dynamic Type scaling
                                    .foregroundStyle(theme.scheme.onSurface.color)
                                context.draw(text, at: CGPoint(x: center.x + 14, y: center.y - 8), anchor: .leading)
                            }
                        }

                        // Self marker anchored at exact scope centre.
                        let selfCenter = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                        let selfRadius: CGFloat = 5.5
                        let selfRect = CGRect(
                            x: selfCenter.x - selfRadius,
                            y: selfCenter.y - selfRadius,
                            width: selfRadius * 2,
                            height: selfRadius * 2
                        )
                        let dotPath = Path(ellipseIn: selfRect)
                        context.fill(dotPath, with: .color(selfColor))
                        context.stroke(dotPath, with: .color(borderColor), lineWidth: 2)
                    }
                    .accessibilityHidden(true)

                    // Top-right ring legend & bottom-left nearest-target readout.
                    VStack {
                        HStack {
                            Spacer(minLength: 0)
                            polarRingLegend
                        }
                        Spacer(minLength: 0)
                        HStack {
                            polarNearestTargetReadout(nearestSummary)
                            Spacer(minLength: 0)
                        }
                    }
                    .linkpointPadding(.cozy)
                    .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture().onEnded { value in
                        guard let hit = RadarPolarScopeModel.hitTestPolarTarget(
                            tapX: Float(value.location.x),
                            tapY: Float(value.location.y),
                            canvasWidth: Float(proxy.size.width),
                            canvasHeight: Float(proxy.size.height),
                            selfX: selfX,
                            selfY: selfY,
                            residents: residents,
                            objects: polarObjects
                        ) else {
                            return
                        }
                        switch hit {
                        case .avatar(let resident):
                            expandedResidentId = expandedResidentId == resident.id ? nil : resident.id
                        case .object(let object):
                            expandedObjectLocalId = expandedObjectLocalId == object.localId ? nil : object.localId
                        }
                    }
                )
            }
            .aspectRatio(1, contentMode: .fit)
            .linkpointFocusableSurface(shape: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(spatialSummary). \(nearestSummary.accessibilityLabel)")
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("radar_scope_canvas")
        }

        private var polarRingLegend: some View {
            VStack(alignment: .trailing, spacing: theme.spacing(.micro)) {
                Text(RadarDistanceBand.whisper.ringLabelKey.key)
                    .linkpointFont(.caption2)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.scheme.secondary.color)
                Text(RadarDistanceBand.chat.ringLabelKey.key)
                    .linkpointFont(.caption2)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.scheme.primary.color)
                Text(RadarDistanceBand.shout.ringLabelKey.key)
                    .linkpointFont(.caption2)
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.scheme.tertiary.color)
            }
            .linkpointPadding(.horizontal, .cozy)
            .linkpointPadding(.vertical, .micro)
            .background(theme.scheme.surfaceContainerLow.color.opacity(0.9), in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
            .accessibilityLabel(RadarPolarScopeCopy.ringLegendAccessibility.key)
            .accessibilityIdentifier("radar_polar_ring_legend")
        }

        private func polarNearestTargetReadout(_ summary: RadarNearestTargetSummary) -> some View {
            Text(summary.readoutText)
                .linkpointFont(.caption)
                .fontWeight(.medium)
                .lineLimit(1)
                .foregroundStyle(theme.scheme.onSurface.color)
                .linkpointPadding(.horizontal, .cozy)
                .linkpointPadding(.vertical, .micro)
                .background(theme.scheme.surfaceContainerLow.color.opacity(0.9), in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                .accessibilityLabel(summary.accessibilityLabel)
                .accessibilityIdentifier("radar_nearest_target_readout")
        }

        private func residentList(snapshot: MinimapSnapshot?, residents: [RadarResident]) -> some View {
            let followingId: UUID? = {
                if case .following(let targetId, _, _) = navigation.autoPilotState {
                    return targetId
                }
                return nil
            }()
            let selfZ = snapshot?.selfPosition?.z
            let hideNames = !commerceInventoryStore.rlvaRestrictions.canShowNames()
            let hideLocation = RlvaUiGateDecision.decide(store: commerceInventoryStore.rlvaRestrictions).hideLocation
            let activeFilter = RadarScreenModel.effectiveAvatarFilter(avatarFilter, hideLocation: hideLocation)
            let activeSort = RadarScreenModel.effectiveAvatarSort(
                avatarSort,
                hideNames: hideNames,
                hideLocation: hideLocation
            )
            let filterSortedResidents = RadarScreenModel.filterAndSortResidents(
                residents,
                query: searchQuery,
                filter: activeFilter,
                sort: activeSort,
                selfZ: selfZ,
                hideNames: hideNames,
                hideLocation: hideLocation
            )
            let activeSet = selectedContactSetId.flatMap { contactSetsStore.set(id: $0) }
            let filteredResidents: [RadarResident]
            if let activeSet {
                let memberSet = Set(activeSet.memberIds)
                filteredResidents = filterSortedResidents.filter { resident in
                    guard let uuid = resident.uuid else { return false }
                    return memberSet.contains(uuid)
                }
            } else {
                filteredResidents = filterSortedResidents
            }

            return VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                HStack(alignment: .firstTextBaseline) {
                    Text(
                        L10n.Shell.Radar.nearbyResidentsCount.formatted(
                            in: locale,
                            values: ["count": "\(filteredResidents.count)"]
                        )
                    )
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                    Spacer(minLength: 8)
                    if let regionName = snapshot?.regionName, !regionName.isEmpty {
                        Text(regionName)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: theme.spacing(.cozy)) {
                    Image(systemName: LinkpointIcons.Action.search.systemName)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField(
                        hideNames
                            ? L10n.Shell.Radar.searchHiddenPlaceholder.key
                            : L10n.Shell.Radar.searchPlaceholder.key,
                        text: hideNames ? .constant("") : $searchQuery
                    )
                    .linkpointFont(.body)
                    .disabled(hideNames)
                    .accessibilityIdentifier("radar_search_input")
                }
                .linkpointPadding(horizontal: .regular, vertical: .cozy)
                .frame(minHeight: 44)
                .linkpointCornerBackground(theme.scheme.surfaceContainerHigh.color, cornerRole: .medium)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: theme.spacing(.cozy)) {
                        ForEach(RadarAvatarFilter.allCases) { filterOption in
                            if !(hideLocation && filterOption == .sameAltitude) {
                                let isSelected = activeFilter == filterOption
                                Button {
                                    avatarFilter = filterOption
                                } label: {
                                    Text(filterLabelKey(for: filterOption))
                                        .linkpointFont(.caption)
                                        .fontWeight(isSelected ? .semibold : .regular)
                                        .linkpointPadding(.horizontal, .regular)
                                        .linkpointPadding(.vertical, .cozy)
                                        .frame(minHeight: 44)
                                        .background(
                                            isSelected
                                                ? theme.scheme.primaryContainer.color
                                                : theme.scheme.surfaceContainerHigh.color,
                                            in: Capsule()
                                        )
                                        .foregroundStyle(
                                            isSelected
                                                ? theme.scheme.onPrimaryContainer.color
                                                : theme.scheme.onSurface.color
                                        )
                                }
                                .buttonStyle(.linkpointFocusableCapsule)
                                .accessibilityIdentifier("radar_filter_\(filterOption.rawValue)")
                            }
                        }

                        Menu {
                            ForEach(RadarAvatarSort.allCases) { sortOption in
                                if !(hideNames && sortOption == .name),
                                   !(hideLocation && sortOption == .altitude) {
                                    Button {
                                        avatarSort = sortOption
                                    } label: {
                                        if activeSort == sortOption {
                                            Label {
                                                Text(sortLabelKey(for: sortOption))
                                            } icon: {
                                                Image(systemName: LinkpointIcons.Status.confirm.systemName)
                                            }
                                        } else {
                                            Text(sortLabelKey(for: sortOption))
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: theme.spacing(.micro)) {
                                LinkpointIconImage(LinkpointIcons.Action.sort)
                                    .linkpointFont(.caption)
                                    .accessibilityHidden(true)
                                Text(sortLabelKey(for: activeSort))
                                    .linkpointFont(.caption)
                                    .fontWeight(.semibold)
                            }
                            .linkpointPadding(.horizontal, .regular)
                            .linkpointPadding(.vertical, .cozy)
                            .frame(minHeight: 44)
                            .background(theme.scheme.secondaryContainer.color, in: Capsule())
                            .foregroundStyle(theme.scheme.onSecondaryContainer.color)
                        }
                        .accessibilityLabel(L10n.Shell.Radar.sortLabel.key)
                        .accessibilityIdentifier("radar_sort_menu")
                    }
                }

                if !contactSetsStore.sets.isEmpty {
                    ContactSetFilterBar(
                        sets: contactSetsStore.sets,
                        selectedSetId: $selectedContactSetId,
                        showsCreateButton: false
                    )
                }

                if snapshot == nil {
                    Text(L10n.Shell.Radar.notConnectedRadarHint.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                } else if filteredResidents.isEmpty {
                    Text(L10n.Shell.Radar.noOtherResidentsNearby.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVStack(spacing: theme.spacing(.cozy)) {
                        ForEach(filteredResidents) { resident in
                            let isFollowing = followingId != nil && resident.uuid == followingId
                            let isExpanded = expandedResidentId == resident.id
                            let isBlocked = resident.uuid.map {
                                socialChatStore.isResidentMuted($0, name: resident.displayName)
                            } ?? false
                            residentExpandableRow(
                                resident: resident,
                                selfZ: selfZ,
                                isFollowing: isFollowing,
                                isBlocked: isBlocked,
                                isExpanded: isExpanded
                            )
                        }
                    }
                }
            }
        }

        private func filterLabelKey(for filter: RadarAvatarFilter) -> LocalizedStringKey {
            switch filter {
            case .all: return L10n.Shell.Radar.filterAll.key
            case .chatRange: return L10n.Shell.Radar.filterChatRange.key
            case .friends: return L10n.Shell.Radar.filterFriends.key
            case .sameAltitude: return L10n.Shell.Radar.filterSameAltitude.key
            }
        }

        private func sortLabelKey(for sort: RadarAvatarSort) -> LocalizedStringKey {
            switch sort {
            case .distance: return L10n.Shell.Radar.sortDistance.key
            case .name: return L10n.Shell.Radar.sortName.key
            case .altitude: return L10n.Shell.Radar.sortAltitude.key
            case .friendsFirst: return L10n.Shell.Radar.sortFriendsFirst.key
            }
        }

        private func residentExpandableRow(
            resident: RadarResident,
            selfZ: Double?,
            isFollowing: Bool,
            isBlocked: Bool,
            isExpanded: Bool
        ) -> some View {
            let elevationBadge = RadarPolarScopeModel.formatElevationBadge(targetZ: resident.z, selfZ: selfZ)
            let band = resident.distanceMetres.map(RadarPolarScopeModel.classifyDistanceBand)
            let moderationAvailability = RadarModerationAvailability(
                isConnected: isConnected,
                hasValidUUID: resident.uuid != nil,
                canModerateLand: canModerateLand,
                isBlocked: isBlocked,
                supportedLandModerationActions: []
            )
            let showingModeration = moderationBarResidentIds.contains(resident.id)
            let hideNames = !commerceInventoryStore.rlvaRestrictions.canShowNames()
            let effectiveHighContrast = highContrast || theme.highContrast
            let memberSets: [ContactSet] = resident.uuid.map { contactSetsStore.sets(for: $0) } ?? []
            let resolvedSetColor: Color? = {
                guard !isBlocked, let uuid = resident.uuid else { return nil }
                return contactSetsStore.resolvedColorRGB(
                    for: uuid,
                    against: theme.scheme.surface,
                    colourblindPreset: colourblindPreset,
                    highContrast: effectiveHighContrast
                )?.color
            }()
            let rowDisplayName: String = {
                guard let uuid = resident.uuid else { return resident.displayName }
                return contactSetsStore.displayName(
                    for: uuid,
                    gridName: resident.displayName,
                    hideResidentNames: hideNames
                )
            }()
            let rowSubtitleGridName: String? = resident.uuid.flatMap {
                contactSetsStore.secondaryGridName(
                    for: $0,
                    gridName: resident.displayName,
                    hideResidentNames: hideNames
                )
            }
            let markerColor: Color = isBlocked
                ? theme.scheme.error.color
                : (resolvedSetColor ?? (resident.isFriend ? theme.scheme.primary.color : theme.scheme.secondary.color))
            let nameColor: Color = isBlocked
                ? theme.scheme.error.color
                : (resolvedSetColor ?? theme.scheme.onSurface.color)

            return VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                Button {
                    expandedResidentId = isExpanded ? nil : resident.id
                } label: {
                    HStack(spacing: theme.spacing(.regular)) {
                        Image(systemName: isBlocked ? "xmark.square" : (resident.isFriend ? "diamond.fill" : "circle.fill"))
                            .foregroundStyle(markerColor)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                            HStack(spacing: theme.spacing(.compact)) {
                                Text(rowDisplayName)
                                    .linkpointFont(.body)
                                    .foregroundStyle(nameColor)
                                    .multilineTextAlignment(.leading)
                                if resident.isFriend {
                                    Text(L10n.Shell.Radar.friend.key)
                                        .linkpointFont(.caption2)
                                        .fontWeight(.semibold)
                                        .linkpointPadding(.horizontal, .compact)
                                        .linkpointPadding(.vertical, .micro)
                                        .background(theme.scheme.primaryContainer.color, in: Capsule())
                                        .foregroundStyle(theme.scheme.onPrimaryContainer.color)
                                } else if resident.isParty {
                                    Text(L10n.Shell.Radar.party.key)
                                        .linkpointFont(.caption2)
                                        .fontWeight(.semibold)
                                        .linkpointPadding(.horizontal, .compact)
                                        .linkpointPadding(.vertical, .micro)
                                        .background(theme.scheme.secondaryContainer.color, in: Capsule())
                                        .foregroundStyle(theme.scheme.onSecondaryContainer.color)
                                }
                                if isFollowing {
                                    Text(L10n.Shell.Radar.following.key)
                                        .linkpointFont(.caption2)
                                        .fontWeight(.semibold)
                                        .linkpointPadding(.horizontal, .compact)
                                        .linkpointPadding(.vertical, .micro)
                                        .background(theme.scheme.tertiaryContainer.color, in: Capsule())
                                        .foregroundStyle(theme.scheme.onTertiaryContainer.color)
                                }
                                if let ageBadge = resident.ageBadgeText {
                                    HStack(spacing: theme.spacing(.micro)) {
                                        if resident.isYoungAvatarAlert {
                                            Image(systemName: LinkpointIcons.Status.warning.systemName)
                                                .linkpointFont(.caption2)
                                                .accessibilityHidden(true)
                                        }
                                        Text(ageBadge)
                                            .linkpointFont(.caption2)
                                            .fontWeight(.semibold)
                                            .monospacedDigit()
                                    }
                                    .linkpointPadding(.horizontal, .compact)
                                    .linkpointPadding(.vertical, .micro)
                                    .background(
                                        resident.isYoungAvatarAlert
                                            ? theme.scheme.errorContainer.color
                                            : theme.scheme.surfaceContainerHigh.color,
                                        in: Capsule()
                                    )
                                    .foregroundStyle(
                                        resident.isYoungAvatarAlert
                                            ? theme.scheme.onErrorContainer.color
                                            : theme.scheme.onSurfaceVariant.color
                                    )
                                    .accessibilityIdentifier(
                                GroupRowAccessibilityPolicy.personIdentifier(
                                    prefix: "radar_resident_age_badge",
                                    personId: resident.id) ?? "")
                                }
                                if resident.isTyping {
                                    Text(L10n.Shell.Radar.statusTyping.key)
                                        .linkpointFont(.caption2)
                                        .fontWeight(.semibold)
                                        .linkpointPadding(.horizontal, .compact)
                                        .linkpointPadding(.vertical, .micro)
                                        .background(theme.scheme.tertiaryContainer.color, in: Capsule())
                                        .foregroundStyle(theme.scheme.onTertiaryContainer.color)
                                }
                                if resident.isSitting {
                                    Text(L10n.Shell.Radar.statusSitting.key)
                                        .linkpointFont(.caption2)
                                        .fontWeight(.semibold)
                                        .linkpointPadding(.horizontal, .compact)
                                        .linkpointPadding(.vertical, .micro)
                                        .background(theme.scheme.surfaceContainerHigh.color, in: Capsule())
                                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                                }
                            }
                            if let rowSubtitleGridName {
                                Text(verbatim: rowSubtitleGridName)
                                    .linkpointFont(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if !isBlocked && !memberSets.isEmpty {
                                ContactSetBadgesRow(sets: memberSets)
                            }
                            HStack(spacing: theme.spacing(.compact)) {
                                if let bearing = resident.bearingWord {
                                    Text(bearing)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if let band {
                                    Text(band.shortLabelKey.key)
                                        .linkpointFont(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                if let seenText = resident.seenDurationText() {
                                    Text(verbatim: seenText)
                                        .linkpointFont(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: theme.spacing(.micro)) {
                            Text(resident.distanceText)
                                .linkpointFont(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(theme.scheme.onSurface.color)
                            if let elevationBadge {
                                Text(elevationBadge)
                                    .linkpointFont(.caption)
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .linkpointPadding(.horizontal, .compact)
                                    .linkpointPadding(.vertical, .micro)
                                    .background(theme.scheme.secondaryContainer.color, in: Capsule())
                                    .foregroundStyle(theme.scheme.onSecondaryContainer.color)
                            }
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(resident.accessibilityLabel)
                .accessibilityIdentifier(
                GroupRowAccessibilityPolicy.personIdentifier(
                    prefix: "radar_resident_row",
                    personId: resident.id) ?? "")

                if isExpanded {
                    avatarInlineActionsBar(
                        resident: resident,
                        isFollowing: isFollowing,
                        isBlocked: isBlocked,
                        showingModeration: showingModeration,
                        moderationAvailability: moderationAvailability
                    )
                }
            }
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.vertical, .cozy)
            .linkpointCardSurface(.medium)
            .contextMenu {
                ForEach(RadarAvatarInlineAction.allCases) { action in
                    Button {
                        performAvatarAction(action, for: resident)
                    } label: {
                        Label(action.title(isFollowing: isFollowing), systemImage: action.systemImage(isFollowing: isFollowing))
                    }
                }
                Divider()
                ForEach(RadarModerationAction.allCases) { modAction in
                    Button(role: .destructive) {
                        performModerationAction(modAction, for: resident, availability: moderationAvailability)
                    } label: {
                        Label(modAction.title(isBlocked: isBlocked), systemImage: modAction.systemImage(isBlocked: isBlocked))
                    }
                    .disabled(!moderationAvailability.isEnabled(modAction))
                }
            }
        }

        private func avatarInlineActionsBar(
            resident: RadarResident,
            isFollowing: Bool,
            isBlocked: Bool,
            showingModeration: Bool,
            moderationAvailability: RadarModerationAvailability
        ) -> some View {
            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 112), spacing: 6)],
                    alignment: .leading,
                    spacing: 6
                ) {
                    ForEach(RadarAvatarInlineAction.allCases) { action in
                        Button {
                            performAvatarAction(action, for: resident)
                        } label: {
                            Label(
                                action.title(isFollowing: isFollowing),
                                systemImage: action.systemImage(isFollowing: isFollowing)
                            )
                            .linkpointFont(.caption)
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("\(action.title(isFollowing: isFollowing)) \(resident.displayName)")
                        .accessibilityIdentifier(
            GroupRowAccessibilityPolicy.personIdentifier(
                prefix: "radar_avatar_action_\(action.rawValue)",
                personId: resident.id) ?? "")
                    }
                }

                Button {
                    if showingModeration {
                        moderationBarResidentIds.remove(resident.id)
                    } else {
                        moderationBarResidentIds.insert(resident.id)
                    }
                } label: {
                    HStack(spacing: theme.spacing(.compact)) {
                        Image(systemName: "shield.lefthalf.filled")
                            .accessibilityHidden(true)
                        Text((showingModeration ? RadarPolarScopeCopy.moderationBarHide : RadarPolarScopeCopy.moderationBarShow).key)
                            .linkpointFont(.caption)
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .tint(theme.scheme.error.color)
                .accessibilityIdentifier(
                GroupRowAccessibilityPolicy.personIdentifier(
                    prefix: "radar_moderation_toggle",
                    personId: resident.id) ?? "")

                if showingModeration {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 104), spacing: 6)],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(RadarModerationAction.allCases) { modAction in
                            let disabledReason = moderationAvailability.disabledReason(for: modAction)
                            let enabled = disabledReason == nil
                            Button(role: .destructive) {
                                performModerationAction(modAction, for: resident, availability: moderationAvailability)
                            } label: {
                                Label(
                                    modAction.title(isBlocked: isBlocked),
                                    systemImage: modAction.systemImage(isBlocked: isBlocked)
                                )
                                .linkpointFont(.caption)
                                .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!enabled)
                            .accessibilityLabel("\(modAction.title(isBlocked: isBlocked)) \(resident.displayName)")
                            .accessibilityHint(disabledReason ?? "")
                            .accessibilityIdentifier(
                GroupRowAccessibilityPolicy.personIdentifier(
                    prefix: "radar_mod_\(modAction.rawValue)",
                    personId: resident.id) ?? "")
                        }
                    }

                    if moderationAvailability.hasUnsupportedLandModerationActions {
                        Text(RadarModerationAvailability.unsupportedLandModerationSummary)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier(
                    GroupRowAccessibilityPolicy.personIdentifier(
                        prefix: "radar_mod_unsupported_notice",
                        personId: resident.id) ?? "")
                    }
                }
            }
        }

        private func nearbyObjectsList(snapshot: MinimapSnapshot?, polarObjects: [RadarPolarObject]) -> some View {
            let selfZ = snapshot?.selfPosition?.z
            return VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                Text("\(RadarPolarScopeCopy.nearbyObjectsHeading.localized(in: locale)) (\(polarObjects.count))")
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)

                if polarObjects.isEmpty {
                    Text(RadarPolarScopeCopy.noNearbyObjectsHint.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVStack(spacing: theme.spacing(.cozy)) {
                        ForEach(polarObjects.prefix(25)) { obj in
                            let isExpanded = expandedObjectLocalId == obj.localId
                            let elevationBadge = RadarPolarScopeModel.formatElevationBadge(targetZ: obj.z, selfZ: selfZ)
                            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                                Button {
                                    expandedObjectLocalId = isExpanded ? nil : obj.localId
                                } label: {
                                    HStack(spacing: theme.spacing(.regular)) {
                                        Image(systemName: "square.fill")
                                            .linkpointFont(.caption)
                                            .foregroundStyle(theme.scheme.tertiary.color)
                                            .accessibilityHidden(true)
                                        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                                            Text(obj.displayName)
                                                .linkpointFont(.body)
                                                .foregroundStyle(theme.scheme.onSurface.color)
                                                .lineLimit(1)
                                            Text(AreaSearchRangeModel.formatAreaSearchCoordinates(x: obj.x, y: obj.y, z: obj.z))
                                                .linkpointFont(.caption)
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer(minLength: 8)
                                        HStack(spacing: theme.spacing(.micro)) {
                                            Text(obj.distanceText)
                                                .linkpointFont(.subheadline)
                                                .monospacedDigit()
                                                .foregroundStyle(theme.scheme.onSurface.color)
                                            if let elevationBadge {
                                                Text(elevationBadge)
                                                    .linkpointFont(.caption)
                                                    .fontWeight(.semibold)
                                                    .monospacedDigit()
                                                    .linkpointPadding(.horizontal, .compact)
                                                    .linkpointPadding(.vertical, .micro)
                                                    .background(theme.scheme.secondaryContainer.color, in: Capsule())
                                                    .foregroundStyle(theme.scheme.onSecondaryContainer.color)
                                            }
                                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                                .linkpointFont(.caption)
                                                .foregroundStyle(.secondary)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("radar_object_row_\(obj.localId)")

                                if isExpanded {
                                    LazyVGrid(
                                        columns: [GridItem(.adaptive(minimum: 104), spacing: 6)],
                                        alignment: .leading,
                                        spacing: 6
                                    ) {
                                        ForEach(RadarObjectInlineAction.allCases) { action in
                                            Button {
                                                performObjectAction(action, for: obj)
                                            } label: {
                                                Label(action.title, systemImage: action.systemImage)
                                                    .linkpointFont(.caption)
                                                    .frame(maxWidth: .infinity, minHeight: 48)
                                            }
                                            .buttonStyle(.bordered)
                                            .disabled(isObjectActionDisabled(action, for: obj))
                                            .accessibilityLabel("\(action.title) \(obj.displayName)")
                                            .accessibilityIdentifier("radar_object_action_\(action.rawValue)_\(obj.localId)")
                                        }
                                    }
                                }
                            }
                            .linkpointPadding(.horizontal, .regular)
                            .linkpointPadding(.vertical, .cozy)
                            .linkpointCardSurface(.medium)
                            .contextMenu {
                                ForEach(RadarObjectInlineAction.allCases) { action in
                                    Button {
                                        performObjectAction(action, for: obj)
                                    } label: {
                                        Label(action.title, systemImage: action.systemImage)
                                    }
                                    .disabled(isObjectActionDisabled(action, for: obj))
                                }
                            }
                        }
                    }
                }
            }
        }

        private func radarNearbyAvatar(for resident: RadarResident) -> RadarNearbyAvatar {
            RadarNearbyAvatar(
                id: resident.uuid ?? UUID(),
                name: resident.displayName,
                x: Int(resident.x.rounded()),
                y: Int(resident.y.rounded()),
                z: Int(resident.z.rounded())
            )
        }

        private func performAvatarTeleport(for resident: RadarResident) -> RadarActionDispatchResult {
            let result = navigation.teleportToAvatar(radarNearbyAvatar(for: resident))
            if case .startedTeleport = result, navigation.teleportSession != nil {
                activeModal = .teleport
            } else if case .disabled(let reason) = result {
                statusBanner = reason
            } else if case .failed(let reason) = result {
                statusBanner = reason
            }
            return result
        }

        private func toggleAvatarFollow(for resident: RadarResident) -> RadarActionDispatchResult {
            let availability = teleportStore.radarActionAvailability(
                for: resident,
                isConnected: isConnected,
                movementAutoPilotState: navigation.autoPilotState
            )
            if availability.isFollowingTarget {
                navigation.stopAutoPilot()
                statusBanner = L10n.Shell.Radar.stoppedFollowing.formatted(
                    in: locale,
                    values: ["name": resident.displayName]
                )
                return .stoppedFollow
            }
            guard isConnected else {
                let reason = L10n.Shell.Radar.notConnectedSession.localized(in: locale)
                statusBanner = reason
                return .disabled(reason: reason)
            }
            guard let uuid = resident.uuid else {
                let reason = L10n.Shell.Radar.followUnavailableId.localized(in: locale)
                statusBanner = reason
                return .disabled(reason: reason)
            }
            if navigation.followAvatar(radarNearbyAvatar(for: resident)) {
                statusBanner = L10n.Shell.Radar.followingName.formatted(
                    in: locale,
                    values: ["name": resident.displayName]
                )
                return .startedFollow(targetId: uuid, targetName: resident.displayName)
            }
            let reason = L10n.Shell.Radar.notNearbyToFollow.formatted(
                in: locale,
                values: ["name": resident.displayName]
            )
            statusBanner = reason
            return .failed(reason: reason)
        }

        private func performAvatarAction(_ action: RadarAvatarInlineAction, for resident: RadarResident) {
            switch action {
            case .profile:
                guard let uuid = resident.uuid else {
                    statusBanner = L10n.Shell.Radar.profileUnavailableId.localized(in: locale)
                    return
                }
                socialChatStore.openProfile(id: uuid, name: resident.displayName)
            case .im:
                activeModal = .actions(resident)
            case .track:
                _ = teleportStore.setWaypointFromMapTap(x: resident.x, y: resident.y, z: resident.z)
                statusBanner = "\(RadarPolarScopeCopy.trackWaypointSetPrefix.localized(in: locale)) \(resident.displayName) \(AreaSearchRangeModel.formatAreaSearchCoordinates(x: resident.x, y: resident.y, z: resident.z))"
            case .teleportTo:
                _ = performAvatarTeleport(for: resident)
            case .offerTeleport:
                guard let uuid = resident.uuid else {
                    statusBanner = L10n.Shell.Radar.imUnavailableId.localized(in: locale)
                    return
                }
                let outcome = socialChatStore.offerTeleport(toId: uuid, name: resident.displayName)
                statusBanner = outcome.statusMessage
            case .follow:
                _ = toggleAvatarFollow(for: resident)
            case .lookAt:
                navigation.lookAtAvatar(radarNearbyAvatar(for: resident))
                _ = renderingSettingsStore.focusCameraOnWorldPoint(
                    x: resident.x,
                    y: resident.y,
                    z: resident.z
                )
                statusBanner = L10n.Shell.Radar.lookingAt.formatted(
                    in: locale,
                    values: ["name": resident.displayName]
                )
            case .addFriend:
                guard let uuid = resident.uuid else {
                    statusBanner = L10n.Shell.Radar.profileUnavailableId.localized(in: locale)
                    return
                }
                let outcome = socialChatStore.offerFriendship(toId: uuid, name: resident.displayName)
                statusBanner = outcome.statusMessage
            case .pay:
                guard let uuid = resident.uuid else {
                    statusBanner = L10n.Shell.Radar.profileUnavailableId.localized(in: locale)
                    return
                }
                let target = PaymentTarget.resident(id: uuid, name: resident.displayName)
                commerceInventoryStore.openPaymentModal(target)
                activeModal = .payment(target)
            }
        }

        private func performModerationAction(
            _ action: RadarModerationAction,
            for resident: RadarResident,
            availability: RadarModerationAvailability
        ) {
            if let reason = availability.disabledReason(for: action) {
                statusBanner = reason
                return
            }
            guard let uuid = resident.uuid else { return }
            switch action {
            case .muteOrUnblock:
                if availability.isBlocked {
                    let outcome = socialChatStore.unmuteResident(agentId: uuid, name: resident.displayName)
                    statusBanner = outcome.statusMessage
                } else {
                    pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                        .muteResident,
                        name: resident.displayName
                    ) {
                        let outcome = socialChatStore.muteResident(agentId: uuid, name: resident.displayName)
                        statusBanner = outcome.statusMessage
                    }
                }
            case .derender:
                let regionName = teleportStore.minimapSnapshot?.regionName ?? ""
                pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
                    .derenderAvatar,
                    name: resident.displayName
                ) {
                    let entry = AssetBlacklistEntry(
                        id: uuid,
                        name: resident.displayName,
                        type: .avatar,
                        regionName: regionName,
                        timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
                    )
                    _ = socialChatStore.addAssetBlacklistEntry(entry, permanent: false)
                    statusBanner = "\(RadarPolarScopeCopy.derenderedPrefix.localized(in: locale)) \(resident.displayName)"
                }
            case .freeze, .eject, .ban, .returnObjects:
                statusBanner = RadarModerationAvailability.unsupportedLandModerationReason(for: action)
            case .report:
                activeModal = .reportAbuse(AbuseReportPrefill(
                    source: .radar,
                    abuserName: resident.displayName,
                    abuserId: uuid,
                    regionName: teleportStore.minimapSnapshot?.regionName ?? "",
                    coordinates: AbuseReportCoordinates(
                        x: resident.x,
                        y: resident.y,
                        z: resident.z
                    )
                ))
            }
        }

        private func isObjectActionDisabled(
            _ action: RadarObjectInlineAction,
            for object: RadarPolarObject
        ) -> Bool {
            switch action {
            case .mute:
                return object.uuid == nil || !socialChatStore.muteCapabilities.muteListSync
            case .inspect, .touch, .derender, .track, .focus:
                return false
            }
        }

        private func performObjectAction(_ action: RadarObjectInlineAction, for object: RadarPolarObject) {
            switch action {
            case .inspect:
                if let raw = nearbySceneObjects.first(where: { $0.localId == object.localId }) {
                    activeModal = .inspectObject(raw)
                } else {
                    activeModal = .inspectObject(TextModeObject(
                        localId: object.localId,
                        fullId: object.fullId,
                        isAvatar: false,
                        isAnimeshRoot: object.isAnimeshRoot,
                        name: object.displayName,
                        ownerName: object.ownerName,
                        x: object.x,
                        y: object.y,
                        z: object.z
                    ))
                }
            case .touch:
                commerceInventoryStore.touchObject(localId: object.localId)
                statusBanner = "\(RadarPolarScopeCopy.touchedPrefix.localized(in: locale)) \(object.displayName)"
            case .mute:
                guard let uuid = object.uuid else {
                    statusBanner = L10n.Shell.Radar.muteUnavailableId.localized(in: locale)
                    return
                }
                guard socialChatStore.muteCapabilities.muteListSync else {
                    statusBanner = L10n.Shell.AssetBlacklist.muteSyncUnavailable.localized(in: locale)
                    return
                }
                Task {
                    let ok = await socialChatStore.addMuteEntry(
                        id: uuid,
                        name: object.displayName,
                        type: .object,
                        flags: MuteFlags.all.rawValue
                    )
                    statusBanner = ok
                        ? "\(RadarPolarScopeCopy.mutedPrefix.localized(in: locale)) \(object.displayName)"
                        : (socialChatStore.muteListStatusMessage ?? "Could not mute \(object.displayName).")
                }
            case .derender:
                if let uuid = object.uuid {
                    let entry = AssetBlacklistEntry(
                        id: uuid,
                        name: object.displayName,
                        type: .object,
                        regionName: teleportStore.minimapSnapshot?.regionName ?? "",
                        timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
                    )
                    _ = socialChatStore.addAssetBlacklistEntry(entry, permanent: false)
                    statusBanner = "\(RadarPolarScopeCopy.derenderedPrefix.localized(in: locale)) \(object.displayName)"
                }
            case .track:
                _ = teleportStore.setWaypointFromMapTap(x: object.x, y: object.y, z: object.z)
                statusBanner = "\(RadarPolarScopeCopy.trackWaypointSetPrefix.localized(in: locale)) \(object.displayName) \(AreaSearchRangeModel.formatAreaSearchCoordinates(x: object.x, y: object.y, z: object.z))"
            case .focus:
                navigation.lookAtAvatar(RadarNearbyAvatar(
                    id: object.uuid ?? UUID(),
                    name: object.displayName,
                    x: Int(object.x.rounded()),
                    y: Int(object.y.rounded()),
                    z: Int(object.z.rounded())
                ))
                statusBanner = "\(RadarPolarScopeCopy.focusPrefix.localized(in: locale)) \(object.displayName)"
            }
        }

        private var radarAlertSettingsCard: some View {
            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                Button {
                    showAlertSettings.toggle()
                } label: {
                    HStack(spacing: theme.spacing(.cozy)) {
                        Image(systemName: "bell.badge")
                            .foregroundStyle(theme.scheme.primary.color)
                            .accessibilityHidden(true)
                        Text(L10n.Shell.Radar.alertsTitle.key)
                            .linkpointFont(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(theme.scheme.onSurface.color)
                        Spacer(minLength: 8)
                        Image(systemName: showAlertSettings ? "chevron.up" : "chevron.down")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("radar_alert_settings_toggle")

                if showAlertSettings {
                    radarAlertToggleControls
                }
            }
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.vertical, .cozy)
            .linkpointCardSurface(.medium)
        }

        private var radarAlertToggleControls: some View {
            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                AccessibleSwitchRow(
                    title: L10n.Shell.Radar.alertChatEnter.localized(in: locale),
                    isOn: radarAlertBinding(\.reportChatRangeEnter),
                    accessibilityIdentifier: "radar_alert_chat_enter"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Radar.alertChatLeave.localized(in: locale),
                    isOn: radarAlertBinding(\.reportChatRangeLeave),
                    accessibilityIdentifier: "radar_alert_chat_leave"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Radar.alertDrawEnter.localized(in: locale),
                    isOn: radarAlertBinding(\.reportDrawRangeEnter),
                    accessibilityIdentifier: "radar_alert_draw_enter"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Radar.alertDrawLeave.localized(in: locale),
                    isOn: radarAlertBinding(\.reportDrawRangeLeave),
                    accessibilityIdentifier: "radar_alert_draw_leave"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Radar.alertRegionEnter.localized(in: locale),
                    isOn: radarAlertBinding(\.reportRegionEnter),
                    accessibilityIdentifier: "radar_alert_region_enter"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Radar.alertRegionLeave.localized(in: locale),
                    isOn: radarAlertBinding(\.reportRegionLeave),
                    accessibilityIdentifier: "radar_alert_region_leave"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Radar.alertYoungAvatar.localized(in: locale),
                    isOn: radarAlertBinding(\.ageAlertEnabled),
                    accessibilityIdentifier: "radar_alert_young_avatar"
                )
                AccessibleLabeledSlider(
                    label: L10n.Shell.Radar.alertAgeThresholdDays.localized(in: locale),
                    value: radarAgeThresholdBinding,
                    range: Double(RadarAlertSettings.minAgeThresholdDays) ... Double(RadarAlertSettings.maxAgeThresholdDays),
                    step: 1,
                    unit: .integer,
                    accessibilityIdentifier: "radar_alert_age_threshold_slider"
                )
            }
        }

        private func radarAlertBinding(_ keyPath: WritableKeyPath<RadarAlertSettings, Bool>) -> Binding<Bool> {
            Binding(
                get: { teleportStore.radarAlertSettings[keyPath: keyPath] },
                set: { newValue in
                    var updated = teleportStore.radarAlertSettings
                    updated[keyPath: keyPath] = newValue
                    teleportStore.updateRadarAlertSettings(updated)
                }
            )
        }

        private var radarAgeThresholdBinding: Binding<Double> {
            Binding(
                get: { Double(teleportStore.radarAlertSettings.ageAlertThresholdDays) },
                set: { newValue in
                    var updated = teleportStore.radarAlertSettings
                    updated.ageAlertThresholdDays = RadarAlertSettings.clampedThresholdDays(Int(newValue.rounded()))
                    teleportStore.updateRadarAlertSettings(updated)
                }
            )
        }

        private func startForegroundRadar() {
            guard scenePhase == .active else { return }
            navigation.setMapOrRadarVisible(true)
            teleportStore.refreshMinimap()
            nearbySceneObjects = commerceInventoryStore.nearbyObjects()
            requestRadarTile()
            startPolling()
        }

        private func stopForegroundRadar() {
            stopPolling()
            navigation.setMapOrRadarVisible(false)
        }

        private func requestRadarTile() {
            guard let snapshot = teleportStore.minimapSnapshot,
                  !snapshot.isVectorGrid,
                  snapshot.regionHandle != 0,
                  let server = navigation.mapServerURL else { return }
            let grid = MinimapGeometry.regionGridXY(handle: snapshot.regionHandle)
            navigation.tileLoader.requestTile(x: grid.x, y: grid.y, mapServerURL: server, zoomLevel: 1)
        }

        private func startPolling() {
            stopPolling()
            pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
                Task { @MainActor in
                    teleportStore.refreshMinimap()
                    nearbySceneObjects = commerceInventoryStore.nearbyObjects()
                }
            }
        }

        private func stopPolling() {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    #else
        var body: some View {
            RadarScopeOverlayView(
                layout: layout ?? LayoutPacks.default,
                crtEffectsEnabled: CrtEffectsPreference.shared.isEnabled,
                yawDegrees: inputs.yawDegrees,
                selfPoint: CGPoint(x: 0.5, y: 0.5),
                showMapBackdrop: inputs.showMapBackdrop,
                usePolarRings: true
            )
        }
    #endif
}

#if canImport(UIKit)
    private enum RadarScreenModal: Identifiable {
        case actions(RadarResident)
        case inspectObject(TextModeObject)
        case payment(PaymentTarget)
        case teleport
        case reportAbuse(AbuseReportPrefill)

        var id: String {
            switch self {
            case .actions(let resident): return "actions-\(resident.id)"
            case .inspectObject(let object): return "inspect-\(object.localId)"
            case .payment(let target): return "payment-\(target.id)"
            case .teleport: return "teleport"
            case .reportAbuse(let prefill): return "report-abuse-\(prefill.id.uuidString)"
            }
        }
    }

    /// Action sheet presented when tapping a radar avatar dot or resident row.
    private struct RadarResidentActionSheet: View {
        @Environment(\.locale) private var locale
        @Environment(\.linkpointTheme) private var theme
        let resident: RadarResident
        let availability: RadarActionAvailability
        let isSelfAvatar: Bool
        let renderSetting: AvatarRenderSetting
        let onSetRenderSetting: (AvatarRenderSetting) -> Bool
        let onSendIM: (String) -> RadarActionDispatchResult
        let onPay: () -> Void
        let onTeleport: () -> RadarActionDispatchResult
        let onWalkTo: () -> Void
        let onLookAt: () -> Void
        let onToggleFollow: () -> RadarActionDispatchResult
        let onProfile: () -> RadarActionDispatchResult
        let onMute: () -> RadarActionDispatchResult
        let onClose: () -> Void

        @State private var imText = ""
        @State private var feedbackMessage: String?
        @State private var selectedRenderSetting: AvatarRenderSetting = .renderNormally

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: theme.spacing(.relaxed)) {
                    headerSection
                    if let feedbackMessage {
                        Text(feedbackMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("radar_action_feedback")
                    }
                    instantMessageSection
                    actionButtonsSection
                }
                .padding()
            }
            .linkpointSheetChrome(
                title: resident.displayName,
                dismissLabel: L10n.Common.close,
                dismissPlacement: .cancellationAction,
                onDismiss: onClose
            )
            .presentationDetents([.medium, .large])
            .onAppear {
                selectedRenderSetting = renderSetting
            }
            .onChange(of: renderSetting) { _, next in
                selectedRenderSetting = next
            }
        }

        private var headerDetailText: String {
            var detailParts: [String] = [resident.distanceText]
            if let bearing = resident.bearingWord {
                detailParts.append(bearing)
            }
            if let alt = resident.altitudeSpoken {
                detailParts.append(alt)
            }
            return detailParts.joined(separator: " · ")
        }

        private var headerSection: some View {
            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                HStack(spacing: theme.spacing(.cozy)) {
                    Text(resident.displayName)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                    if resident.isFriend {
                        Text(L10n.Shell.Radar.friend.key)
                            .linkpointFont(.caption)
                            .fontWeight(.semibold)
                            .linkpointPadding(.horizontal, .compact)
                            .linkpointPadding(.vertical, .micro)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text(headerDetailText)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                Text(
                    L10n.Shell.Radar.regionCoords.formatted(
                        in: locale,
                        values: [
                            "x": "\(Int(resident.x.rounded()))",
                            "y": "\(Int(resident.y.rounded()))",
                            "z": "\(Int(resident.z.rounded()))",
                        ]
                    )
                )
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            }
        }

        private var instantMessageSection: some View {
            let disabledReason = availability.disabledReason(for: .instantMessage)
            return VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                Text(L10n.Shell.Radar.instantMessage.key)
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                HStack(spacing: theme.spacing(.cozy)) {
                    TextField(
                        L10n.Shell.Radar.messagePlaceholder.formatted(
                            in: locale,
                            values: ["name": resident.displayName]
                        ),
                        text: $imText
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 44)
                    .disabled(disabledReason != nil)
                    .accessibilityIdentifier("radar_im_field")
                    // Bevel per-field
                    // adoption (s2243): the
                    // radar IM field takes
                    // the s2066 text-field
                    // bevel host (sunken,
                    // rimless), applied on
                    // the field control,
                    // caption label outside
                    // the overlay. Second
                    // plain-TextField census
                    // gap after the labeled
                    // census completed at
                    // 144 opt-in call sites
                    // (c1266 abuse
                    // coordinate was first).
                    // Enabled forwards the
                    // field's own disabled
                    // gate (disabledReason
                    // == nil), matching
                    // .disabled above. The
                    // s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil
                    // on shipped packs,
                    // G-544-1); the overlay
                    // is decorative and
                    // hit-test-transparent,
                    // label, binding, style,
                    // frame, disabled gate
                    // and accessibility
                    // identifier untouched.
                    .textFieldWellBevelHost(
                        enabled: disabledReason == nil,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                    Button(L10n.Shell.Radar.sendIm.key) {
                        let result = onSendIM(imText)
                        switch result {
                        case .sentInstantMessage:
                            imText = ""
                            onClose()
                        case .disabled(let reason), .failed(let reason):
                            feedbackMessage = reason
                        default:
                            break
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .disabled(disabledReason != nil || imText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("radar_action_im")
                }
                if let disabledReason {
                    Text(disabledReason)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }

        private var actionButtonsSection: some View {
            VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
                actionRow(
                    title: L10n.Shell.Radar.payLinden.localized(in: locale),
                    systemImage: "dollarsign.circle",
                    action: .pay,
                    identifier: "radar_action_pay"
                ) {
                    onPay()
                }

                actionRow(
                    title: L10n.Shell.Radar.teleportToAvatar.localized(in: locale),
                    systemImage: LinkpointIcons.World.locateSelf.systemName,
                    action: .teleportToAvatar,
                    identifier: "radar_action_teleport"
                ) {
                    let result = onTeleport()
                    if case .disabled(let reason) = result {
                        feedbackMessage = reason
                    } else if case .failed(let reason) = result {
                        feedbackMessage = reason
                    }
                }

                Button(action: onWalkTo) {
                    Label(L10n.Shell.Radar.walkTo.key, systemImage: LinkpointIcons.Avatar.animation.systemName)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("radar_action_walk_to")

                Button(action: onLookAt) {
                    Label(L10n.Shell.Radar.lookAt.key, systemImage: "eye")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("radar_action_look_at")

                actionRow(
                    title: PeoplePresenceAndFollowLabels.localized(in: locale)
                        .followLabel(isFollowing: availability.isFollowingTarget),
                    systemImage: availability.isFollowingTarget ? "hand.raised.fill" : "figure.walk",
                    action: .follow,
                    identifier: "radar_action_follow"
                ) {
                    let result = onToggleFollow()
                    switch result {
                    case .startedFollow, .stoppedFollow:
                        onClose()
                    case .disabled(let reason), .failed(let reason):
                        feedbackMessage = reason
                    default:
                        break
                    }
                }

                actionRow(
                    title: L10n.Shell.Radar.viewProfile.localized(in: locale),
                    systemImage: "person.text.rectangle",
                    action: .profile,
                    identifier: "radar_action_profile"
                ) {
                    let result = onProfile()
                    switch result {
                    case .requestedProfile:
                        onClose()
                    case .disabled(let reason), .failed(let reason):
                        feedbackMessage = reason
                    default:
                        break
                    }
                }

                if let uuid = resident.uuid {
                    if !isSelfAvatar {
                        Divider()
                        VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                            Text(L10n.Shell.QuickPrefs.avatarRender.key)
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                            Picker(
                                L10n.Shell.QuickPrefs.avatarRender.localized(in: locale),
                                selection: Binding(
                                    get: { selectedRenderSetting },
                                    set: { nextSetting in
                                        let accepted = onSetRenderSetting(nextSetting)
                                        if accepted {
                                            selectedRenderSetting = nextSetting
                                            feedbackMessage = "Set \(resident.displayName) to \(nextSetting.label)."
                                        } else {
                                            feedbackMessage = "Could not update render setting for \(resident.displayName)."
                                        }
                                    }
                                )
                            ) {
                                ForEach(AvatarRenderSetting.allCases, id: \.self) { setting in
                                    Text(setting.label).tag(setting)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("radar_action_avatar_render_picker")
                            Text(L10n.Shell.QuickPrefs.avatarRenderOverridesComplexity.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    ResidentSocialActionsSection(
                        residentId: uuid,
                        residentName: resident.displayName
                    ) { result in
                        feedbackMessage = result.statusMessage
                    }
                } else {
                    actionRow(
                        title: L10n.Shell.Radar.mute.localized(in: locale),
                        systemImage: "speaker.slash",
                        action: .mute,
                        identifier: "radar_action_mute"
                    ) {
                        let result = onMute()
                        if case .disabled(let reason) = result {
                            feedbackMessage = reason
                        } else if case .failed(let reason) = result {
                            feedbackMessage = reason
                        }
                    }
                }
            }
        }

        private func actionRow(
            title: String,
            systemImage: String,
            action: RadarActionKind,
            identifier: String,
            perform: @escaping () -> Void
        ) -> some View {
            let disabledReason = availability.disabledReason(for: action)
            return VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                Button(action: perform) {
                    Label(title, systemImage: systemImage)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(disabledReason != nil)
                .accessibilityIdentifier(identifier)
                if let disabledReason {
                    Text(disabledReason)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("\(identifier)_disabled_reason")
                }
            }
        }
    }
#endif

// MARK: - Dispatcher

/// The iOS `activeContent` dispatcher (D-MOUNT-1): the
/// tab→screen switch for the connected session. The six arms
/// mirror Android `Root.kt:261-280` (CHAT→ChatScreen,
/// PEOPLE→FriendsScreen, RADAR→RadarScreen, MAP→MapScreen,
/// WORLD→worldViewport, MORE→MoreScreen), translated to the
/// live iOS surfaces that exist today:
///
/// - CHAT → `ChatScreenView` (live local chat transcript +
///   enhanced composer + Messages / Groups segments).
/// - PEOPLE → `FriendsScreenView` (typed Friends and Nearby lists
///   with tap-to-open-profile and direct IM actions).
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
        case inventory
        case outfits
        case objects
        case parcel
        case transactions
        case muteList
        case more
    }

    /// Pure, testable More-hub destination routing.
    enum MoreDestination: Equatable {
        case outfits
        case gridSearch
        case hostHandled
    }

    static func moreDestination(for screen: MoreScreen) -> MoreDestination {
        switch screen {
        case .outfits:
            return .outfits
        case .gridSearch:
            return .gridSearch
        default:
            return .hostHandled
        }
    }

    static func screenKind(for tab: DesignPackTab) -> ScreenKind {
        switch tab {
        case .chat: return .chat
        case .people: return .people
        case .radar: return .radar
        case .map: return .map
        case .world: return .world
        case .inventory: return .inventory
        case .outfits: return .outfits
        case .objects: return .objects
        case .parcel: return .parcel
        case .transactions: return .transactions
        case .muteList: return .muteList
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

    /// Declutter slice 5 (#2444, Android c383a0f6):
    /// secondary header actions collapse below 840 pt
    /// (or text scale > 1.3), independently of isWide
    /// (680), which still drives split layout.
    static func collapseSecondaryHeaderActions(
        width: CGFloat, textScale: CGFloat
    ) -> Bool {
        ReflowOverflowPolicy.shouldCollapseHeaderActions(
            availableWidth: Double(width),
            textScale: Double(textScale)
        )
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
            voiceHostPresent: shell.voiceHostPresent,
            collapseSecondaryHeaderActions: shell.collapseSecondaryHeaderActions,
            voiceInputs: shell.voiceInputs,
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

    /// Pure, testable helper binding `TeleportHistoryStore` navigation state
    /// (`canGoBack`, `canGoForward`, `onTeleportBack`, `onTeleportForward`)
    /// onto `AppContentShellInputs`.
    static func bindTeleportHistory(
        to shell: AppContentShellInputs,
        history: TeleportHistoryStore,
        onTeleportBack: @escaping () -> Void,
        onTeleportForward: @escaping () -> Void
    ) -> AppContentShellInputs {
        var updated = shell
        updated.canGoBack = history.canGoBack
        updated.canGoForward = history.canGoForward
        updated.onTeleportBack = onTeleportBack
        updated.onTeleportForward = onTeleportForward
        return updated
    }

    /// Formats the compact header balance pill text — never invents
    /// a balance before `MoneyBalanceReply` arrives.
    static func formattedBalance(_ balance: Int?) -> String {
        if let balance {
            return "L$ \(balance)"
        }
        return "L$ —"
    }

    /// Resolves the shell header title from the connected region
    /// name, falling back to `"Linkpoint"` when nil or blank.
    static func headerTitle(regionName: String?) -> String {
        if let region = regionName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !region.isEmpty {
            return region
        }
        return "Linkpoint"
    }

    /// Keyboard lifecycle events observed by `SessionShellHost` to hide
    /// narrow-screen bottom bars while typing and restore them cleanly.
    enum KeyboardVisibilityEvent: Equatable {
        case willShow
        case willHide
        case hostDidDisappear
    }

    /// Pure state transition for `SessionShellHost.isKeyboardVisible`,
    /// shared between the UIKit notification observer and unit tests.
    static func nextKeyboardVisibility(
        current: Bool,
        event: KeyboardVisibilityEvent
    ) -> Bool {
        switch event {
        case .willShow:
            return true
        case .willHide, .hostDidDisappear:
            return false
        }
    }
}

private struct OpenWorldAreaSearchKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct WorldZenModeChangedKey: EnvironmentKey {
    static let defaultValue: ((Bool) -> Void)? = nil
}

extension EnvironmentValues {
    var openWorldAreaSearch: (() -> Void)? {
        get { self[OpenWorldAreaSearchKey.self] }
        set { self[OpenWorldAreaSearchKey.self] = newValue }
    }

    var onWorldZenModeChanged: ((Bool) -> Void)? {
        get { self[WorldZenModeChangedKey.self] }
        set { self[WorldZenModeChangedKey.self] = newValue }
    }
}

// s1385: AppContentDispatcherView is platform-neutral SwiftUI (no
// UIKit API; its arm views are ungated or app-target files excluded
// from SwiftPM LinkpointCore) and LinkpointApp's SessionShellHost
// (both app targets) mounts it — gate on !SWIFT_PACKAGE, not UIKit
// (7847567a Appetize macOS job 153459829885; c666 precedent).
#if !SWIFT_PACKAGE
    /// The dispatcher view: measures its width, frames the active
    /// arm in the design-pack shell (or `DefaultTabShellView` for
    /// non-design-pack chromes), and switches arms on tab selection
    /// while preserving per-tab state across switches.
    struct AppContentDispatcherView: View {
        @Environment(TeleportStore.self) private var teleportStore
        @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
        @Environment(SocialChatStore.self) private var socialChatStore
        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @Environment(SessionModalCoordinator.self) private var modalCoordinator: SessionModalCoordinator?
        @Environment(VoiceStore.self) private var voiceStore
        @Environment(NavigationCoordinator.self) private var navigation
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(McpBridgeCoordinator.self) private var mcpCoordinator: McpBridgeCoordinator?
        @Environment(\.linkpointTextScale) private var textScale

        var layout: LayoutPack
        var radar: RadarMountInputs = RadarMountInputs()
        var more: MoreMountInputs
        var shell: AppContentShellInputs
        var initialTab: DesignPackTab = .chat
        private var externalSelectedTab: Binding<DesignPackTab>?
        private var externalIsZenMode: Binding<Bool>?
        private var worldContent: (() -> AnyView)?

        @State private var internalSelectedTab: DesignPackTab
        @State private var visitedTabs: Set<DesignPackTab>
        @State private var internalIsZenMode = false
        @State private var splitCockpitEnabled = false
        @State private var splitCockpitPane: SplitCockpitHeaderPolicy.Pane = .chat
        @State private var isWorldZenMode = false

        init(
            layout: LayoutPack,
            radar: RadarMountInputs = RadarMountInputs(),
            more: MoreMountInputs,
            shell: AppContentShellInputs,
            initialTab: DesignPackTab = .chat,
            selectedTab: Binding<DesignPackTab>? = nil,
            isZenMode: Binding<Bool>? = nil,
            worldContent: (() -> AnyView)? = nil
        ) {
            self.layout = layout
            self.radar = radar
            self.more = more
            self.shell = shell
            self.initialTab = initialTab
            self.externalSelectedTab = selectedTab
            self.externalIsZenMode = isZenMode
            self.worldContent = worldContent
            let startTab = selectedTab?.wrappedValue ?? initialTab
            _internalSelectedTab = State(initialValue: startTab)
            _visitedTabs = State(initialValue: [startTab])
        }

        private var activeTab: DesignPackTab {
            externalSelectedTab?.wrappedValue ?? internalSelectedTab
        }

        private var isZenMode: Bool {
            externalIsZenMode?.wrappedValue ?? internalIsZenMode
        }

        private var effectiveZenMode: Bool {
            isZenMode || isWorldZenMode
        }

        private func selectTab(_ tab: DesignPackTab) {
            // Mirror cycle 671: exactly one tab-switch cue on an
            // actual change, zero button-tap; re-tapping the
            // active tab is silent (667 tabCue). This is the sole
            // user tab-tap entry (shells call onSelectTab);
            // programmatic selectedTab assignments in the host
            // bypass it and stay silent.
            UiInteractionCuePlayer.shared.play(
                UiInteractionCuePolicy.tabCue(
                    wasSelected: tab == activeTab
                ),
                settings: voiceStore.soundAudioSettings
            )
            visitedTabs.insert(tab)
            if let binding = externalSelectedTab {
                binding.wrappedValue = tab
            } else {
                internalSelectedTab = tab
            }
        }

        var body: some View {
            GeometryReader { proxy in
                let wide = AppContentDispatcher.isWide(width: proxy.size.width)
                let hudSlots = HudMeasuredSlotLayout.solveTopSlots(
                    viewportWidth: Double(proxy.size.width),
                    viewportHeight: Double(proxy.size.height),
                    safeAreaTop: Double(proxy.safeAreaInsets.top),
                    safeAreaLeading: Double(proxy.safeAreaInsets.leading),
                    safeAreaTrailing: Double(proxy.safeAreaInsets.trailing),
                    zenMode: effectiveZenMode,
                    mcpKillSwitchVisible: mcpCoordinator?.killSwitchChipVisible ?? false,
                    topStartContentHeight: HudMeasuredSlot.minTouchTarget,
                    bannerActive: !socialChatStore.pendingOffers.isEmpty,
                    bannerHeight: HudMeasuredSlot.minBannerHeight,
                    minimapVisible: activeTab == .world
                )
                let canDockSplitCockpit = proxy.size.width >= AdaptiveSplitCockpitGeometry.wideLayoutMinWidth
                    && !effectiveZenMode
                let isSplitCockpitDocked = canDockSplitCockpit && splitCockpitEnabled
                let reopenPlan = SplitCockpitHeaderPolicy.reopenPlan(
                    isZen: effectiveZenMode,
                    availableWidth: Double(proxy.size.width),
                    cockpitEnabled: splitCockpitEnabled
                )
                let resolvedShell = resolvedShellInputs(
                    width: proxy.size.width
                )
                let context = AppContentDispatcher.makeShellContext(
                    shell: resolvedShell,
                    selectedTab: activeTab,
                    isWide: wide,
                    presenceStatus: more.presenceStatus,
                    onSelectTab: selectTab
                )
                DesignPackShellHost(layout: layout, context: context) {
                    VStack(spacing: 0) {
                        PendingOffersBannerView()
                            .environment(\.hudMeasuredTopSlots, hudSlots)
                        ZStack(alignment: .topTrailing) {
                            HStack(spacing: 0) {
                                activeContent
                                    .environment(\.hudMeasuredTopSlots, hudSlots)
                                    .environment(\.openWorldAreaSearch) {
                                        handleWorldAreaSearch(cockpitDocked: isSplitCockpitDocked)
                                    }
                                    .environment(\.onWorldZenModeChanged) { zen in
                                        isWorldZenMode = zen
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                                if isSplitCockpitDocked {
                                    Divider()
                                    AdaptiveSplitCockpitPaneView(
                                        selectedPane: $splitCockpitPane,
                                        chatUnread: socialChatStore.chatUnreadCounts.totalCount,
                                        peopleUnread: peopleUnreadCount,
                                        onCollapse: {
                                            splitCockpitEnabled = false
                                        }
                                    )
                                    .frame(width: AdaptiveSplitCockpitGeometry.paneWidth(for: proxy.size.width))
                                    .frame(maxHeight: .infinity)
                                }
                            }

                            HStack(spacing: 8) {
                                if let mcp = mcpCoordinator, mcp.killSwitchChipVisible {
                                    McpKillSwitchChipView(
                                        killSwitchEngaged: mcp.killSwitchEngaged,
                                        pendingCount: mcp.pendingApproval == nil ? 0 : 1,
                                        onTap: {
                                            if mcp.killSwitchEngaged {
                                                modalCoordinator?.present(.tool(.mcpAgent))
                                            } else {
                                                mcp.engageKillSwitch()
                                            }
                                        }
                                    )
                                }

                                if reopenPlan.visible {
                                    ThemedHudChip(
                                        label: reopenPlan.label,
                                        systemImage: "sidebar.right",
                                        accessibilityId: reopenPlan.identifier,
                                        onTap: {
                                            splitCockpitEnabled = true
                                        }
                                    )
                                    .frame(minHeight: CGFloat(reopenPlan.minTarget))
                                    .accessibilityLabel(reopenPlan.accessibilityLabel)
                                }
                            }
                            .padding(CGFloat(reopenPlan.edgePadding))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .onChange(of: commerceInventoryStore.pendingInventoryReveal) { _, request in
                    guard request != nil else { return }
                    handleInventoryReveal(cockpitDocked: isSplitCockpitDocked)
                }
            }
            .linkpointScreenSurface()
            .onChange(of: activeTab) { _, tab in
                visitedTabs.insert(tab)
                if tab != .world {
                    isWorldZenMode = false
                }
            }
            .onChange(of: socialChatStore.imTarget) { _, target in
                if target != nil {
                    modalCoordinator?.transition(to: .messages)
                }
            }
            // MCP tool approval presents through SessionShellContainer's
            // single root sheet (.mcpApproval system prompt, s1581) — no
            // competing .sheet here.
        }

        private var peopleUnreadCount: Int {
            socialChatStore.chatUnreadCounts.imTotal
                + socialChatStore.groupChatInvites.count
                + socialChatStore.pendingOffers.count
        }

        private func handleWorldAreaSearch(cockpitDocked: Bool) {
            let route = SplitCockpitHeaderPolicy.areaSearchRoute(
                cockpitDocked: cockpitDocked,
                hasPaneOpener: true
            )
            switch route {
            case .dockedPane(let pane):
                splitCockpitPane = pane
                splitCockpitEnabled = true
            case .moreDestination:
                modalCoordinator?.present(.areaSearch)
            }
        }

        private func handleInventoryReveal(cockpitDocked: Bool) {
            if cockpitDocked {
                splitCockpitPane = .inventory
                splitCockpitEnabled = true
            } else {
                modalCoordinator?.present(.tool(.inventory))
            }
        }

        private func resolvedShellInputs(
            width: CGFloat
        ) -> AppContentShellInputs {
            var copy = shell
            copy.canGoBack = navigation.canGoBack
            copy.canGoForward = navigation.canGoForward
            copy.voiceHostPresent = lifecycleStore.activeShellSession != nil
            copy.collapseSecondaryHeaderActions =
                AppContentDispatcher
                    .collapseSecondaryHeaderActions(
                        width: width, textScale: textScale
                    )
            copy.voiceInputs = SplitCockpitHeaderPolicy.voiceInputs(from: voiceStore)
            copy.onOpenMyProfile = {
                socialChatStore.openMyProfile(
                    id: lifecycleStore.selfId,
                    name: lifecycleStore.signedInDisplayName
                )
            }
            copy.onTeleportBack = {
                navigation.teleportBack()
            }
            copy.onTeleportForward = {
                navigation.teleportForward()
            }
            return copy
        }

        /// The tab→screen switch (D-MOUNT-1): the single content
        /// slot the shells frame. Must match
        /// `AppContentDispatcher.screenKind(for:)` arm for arm.
        /// Lazily mounts each tab on first visit and keeps visited
        /// arms alive in a `ZStack` so switching tabs preserves
        /// in-session `@State` (draft chat text, open group thread,
        /// minimap zoom/selection, scroll position).
        @ViewBuilder
        private var activeContent: some View {
            ZStack {
                if visitedTabs.contains(.chat) {
                    ChatScreenView(
                        hideResidentNames: RlvaUiGateDecision.decide(
                            store: commerceInventoryStore.rlvaRestrictions
                        ).hideNames
                    )
                    .opacity(activeTab == .chat ? 1 : 0)
                    .allowsHitTesting(activeTab == .chat)
                    .accessibilityHidden(activeTab != .chat)
                }
                if visitedTabs.contains(.people) {
                    FriendsScreenView()
                        .opacity(activeTab == .people ? 1 : 0)
                        .allowsHitTesting(activeTab == .people)
                        .accessibilityHidden(activeTab != .people)
                }
                if visitedTabs.contains(.radar) {
                    RadarScreenView(layout: layout, inputs: radar)
                        .opacity(activeTab == .radar ? 1 : 0)
                        .allowsHitTesting(activeTab == .radar)
                        .accessibilityHidden(activeTab != .radar)
                }
                if visitedTabs.contains(.map) {
                    MapTabView()
                        .opacity(activeTab == .map ? 1 : 0)
                        .allowsHitTesting(activeTab == .map)
                        .accessibilityHidden(activeTab != .map)
                }
                if activeTab == .world {
                    if let worldContent {
                        worldContent()
                    } else {
                        WorldViewportHostView(
                            onZenModeChanged: { isZen in
                                internalIsZenMode = isZen
                            }
                        )
                        .id(renderingSettingsStore.renderBackend)
                    }
                }
                if visitedTabs.contains(.inventory) {
                    InventoryView()
                        .opacity(activeTab == .inventory ? 1 : 0)
                        .allowsHitTesting(activeTab == .inventory)
                        .accessibilityHidden(activeTab != .inventory)
                }
                if visitedTabs.contains(.outfits) {
                    OutfitsView()
                        .opacity(activeTab == .outfits ? 1 : 0)
                        .allowsHitTesting(activeTab == .outfits)
                        .accessibilityHidden(activeTab != .outfits)
                }
                if visitedTabs.contains(.objects) {
                    DockedObjectsPanelHost(showCloseButton: false)
                        .opacity(activeTab == .objects ? 1 : 0)
                        .allowsHitTesting(activeTab == .objects)
                        .accessibilityHidden(activeTab != .objects)
                }
                if visitedTabs.contains(.parcel) {
                    ParcelInfoView()
                        .opacity(activeTab == .parcel ? 1 : 0)
                        .allowsHitTesting(activeTab == .parcel)
                        .accessibilityHidden(activeTab != .parcel)
                }
                if visitedTabs.contains(.transactions) {
                    BalanceAndPaymentsView()
                        .opacity(activeTab == .transactions ? 1 : 0)
                        .allowsHitTesting(activeTab == .transactions)
                        .accessibilityHidden(activeTab != .transactions)
                }
                if visitedTabs.contains(.muteList) {
                    MuteAndBlacklistView(initialTab: .muted)
                        .opacity(activeTab == .muteList ? 1 : 0)
                        .allowsHitTesting(activeTab == .muteList)
                        .accessibilityHidden(activeTab != .muteList)
                }
                if visitedTabs.contains(.more) {
                    MoreHubView(
                        accountLabel: more.accountLabel,
                        presenceStatus: more.presenceStatus,
                        parcelMutationAvailable: teleportStore.supportsParcelMutation,
                        marketplaceAvailable: commerceInventoryStore.marketplaceUrl != nil,
                        onOpenProfile: {
                            socialChatStore.openMyProfile(
                                id: lifecycleStore.selfId,
                                name: lifecycleStore.signedInDisplayName
                            )
                        },
                        onOpenScreen: { screen in
                            switch AppContentDispatcher.moreDestination(for: screen) {
                            case .gridSearch:
                                modalCoordinator?.present(.gridSearch)
                            case .outfits:
                                modalCoordinator?.present(.outfits)
                            case .hostHandled:
                                more.onOpenScreen(screen)
                            }
                        },
                        onOpenSettingsDestination: more.onOpenSettingsDestination,
                        onOpenMcpAgent: more.onOpenMcpAgent
                    )
                    .opacity(activeTab == .more ? 1 : 0)
                    .allowsHitTesting(activeTab == .more)
                    .accessibilityHidden(activeTab != .more)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
#endif

private struct HudMeasuredTopSlotsKey: EnvironmentKey {
    static let defaultValue: HudTopSlotGeometry? = nil
}

extension EnvironmentValues {
    /// Measured top HUD slot geometry solved by `HudMeasuredSlotLayout.solveTopSlots`
    /// inside `AppContentDispatcherView` (Mirror Cycle 528, G-528-1).
    var hudMeasuredTopSlots: HudTopSlotGeometry? {
        get { self[HudMeasuredTopSlotsKey.self] }
        set { self[HudMeasuredTopSlotsKey.self] = newValue }
    }
}

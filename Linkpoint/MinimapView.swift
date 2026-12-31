// Linkpoint for iOS — live minimap strip (U-79, design §14).
//
// The minimap surface in iOS parameters: a SwiftUI strip (the
// MAP-tab strip, D-U79-1 — there is no MAP tab in this shell yet,
// so the strip lives as its own sheet off ConnectedView until the
// shell grows one, the same pattern as Text mode / Camera), with
// the WAYPOINT row, the zoom control, the ROTATE toggle shown
// disabled, and the status line.
//
// Touch-first (no hover, no right-click, no double-click):
// - Tap the canvas sets the waypoint at the tapped region-local
//   point (§6.2, map-tap path — same-region only; the tap maps to
//   the nearest in-region point when self stands near a region
//   edge, and the row shows the actual coords, so nothing is
//   hidden). Double-tap sets the waypoint the same way (§6.4 —
//   the teleport half waits on the direct-handle verb, so a
//   double-tap that teleported would be a lie; it sets only).
// - Tap a marker ROW (below the canvas) to select a marker —
//   its name + distance show on the canvas. Touch has no hover;
//   selection through the row list is the iOS translation of
//   "name on hover/select" (§5.2/§5.3).
// - Every control is a large touch target (44 pt minimum — the
//   U-74 touch-target floor); the canvas itself is a square sized
//   to the available width.
//
// Safe areas: the strip sizes to the available width and never
// draws under the notch / Dynamic Island / Home indicator — only
// the background colour extends under it (the LinkpointApp rule).
//
// What is NOT here (honest gaps, see docs/MINIMAP-IOS.md):
// - The M3 3D-view corner overlay (D-U79-2, 256×256 over the 3D
//   view) — landed mirror c857 as `cornerOverlay` mode:
//   canvas only, same 1 s foreground poll, tap sets the
//   waypoint exactly as in the strip.
// - ROTATE (§4.3) — the toggle is shown disabled with the honest
//   line; the minimap stays north-up and no heading is guessed.
// - Camera wedge feed (mirror cycle 141): the wedge geometry +
//   drawing landed, but the yaw feed waits on the verified
//   heading source (same gap as ROTATE) — `cameraYawRadians`
//   stays nil, so no wedge draws until then. The range rings
//   draw (Whisper 10 / Chat 20 / Shout 100 m — the 96-vs-100
//   question is resolved: Firestorm pins shout at 100 m,
//   mirror cycle 146; see docs/MINIMAP-RANGE-RINGS-IOS.md).
// - TELEPORT TO WAYPOINT (§6.5) — the button is shown disabled
//   with the honest line until the direct-handle verb lands.
// - Region tile images (§4.6) — the tile-host decision (O-U79-4)
//   is open, so the vector fallback (water colour + border + name
//   label) shows on every grid, with the status line saying so.
// - Party markers (§5.4) and ping pins (§9) — the model supports
//   the kinds, but no U-78 party snapshot and no U-75 ping surface
//   exist in this shell yet; the bridge feeds none until they land.
// - Muted-avatar dots (§11) — no U-67 mute surface yet; muted
//   avatars render normally and the row says so.
//
// The 1 s poll (§4.7) runs only while this sheet is visible —
// the view refreshes on appear and every second after; nothing
// is polled in background (no background modes are declared).
//
// UNVERIFIED-ON-APPLE: no Xcode compile here — Apple proof pending.

import SwiftUI

/// The live minimap strip + WAYPOINT row (U-79, M2).
struct MinimapView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    /// Mirror cycle 935: live Privacy Shield state
    /// (session 1788 environment feed) for the
    /// minimap location/name gates below.
    @Environment(\.privacyShieldActive)
    private var privacyShieldActive

    /// When true, show the standalone NavigationStack + Done toolbar
    /// (sheet presentation). When false, embed cleanly inside `MapTabView`.
    var isStandaloneSheet: Bool = true

    /// When true, renders without its own `NavigationStack` (used when embedded
    /// inside `WorldMapView`'s mode toggle).
    var embedded: Bool = false

    /// Mirror c857 (D-U79-2): canvas-only corner overlay
    /// over the 3D view — no zoom/waypoint/marker rows,
    /// no NavigationStack; the host sizes it (256 pt
    /// square, HudMiniMapMountPolicy) and owns the
    /// expand-to-sheet button.
    var cornerOverlay: Bool = false

    /// `@shownames=n` / `@showloc=n` live values (session
    /// 1485); MapTabView (the minimap's host) already reads
    /// the commerce store, so the env is present here.
    private var gateDecision: RlvaUiGateDecision {
        // Mirror cycle 935: shield-active hides the
        // region label, location readouts, and
        // resident names on this surface (Android
        // WorldMinimapHud effective gates); the
        // underlying RLVa decision is untouched.
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        )
        .applyingPrivacyShield(active: privacyShieldActive)
    }

    private var hideResidentNames: Bool { gateDecision.hideNames }
    private var hideLocation: Bool { gateDecision.hideLocation }

    /// The zoom span (§4.2) — display state only, not session
    /// state; the snapshot's distances/bearings are
    /// zoom-independent and the view projects with this span.
    @State private var zoom: MinimapZoom = .medium
    /// Whether the map rotates to match the live camera heading.
    /// Falls back to north-up when `cameraYawRadians` is nil.
    @State private var rotateMap = false
    /// Whether the range rings draw (mirror cycle 141, pc pass 2
    /// `showRangeRings`, default true). Display state only, like
    /// the zoom — the pc keeps it a panel field, not session
    /// state, and so does this strip.
    @State private var showRangeRings = true
    /// Whether 4-meter parcel property lines and restricted/ban-line highlights draw.
    @State private var showPropertyLines = false
    /// Whether for-sale and auction parcel overlays draw.
    @State private var showParcelsForSale = false
    /// Per-revision cache so the 1 s minimap refresh never re-parses 4,096 cells.
    @State private var parcelOverlayCache = MinimapParcelOverlayCache()
    /// The selected marker's id — its name + distance show on the
    /// canvas. Set by tapping a marker row.
    @State private var selectedMarkerId: String?
    /// The SLurl / region destination input (mirror cycle 74,
    /// Android MapScreen's destination field), parsed live through
    /// SlurlParser; the Go button teleports to the parsed destination.
    @State private var slurlDestinationInput = ""

    /// The live parse of the destination field, if any.
    private var parsedSlurlDestination: SlurlDestination? {
        slurlDestinationInput.isEmpty ? nil : SlurlParser.parse(slurlDestinationInput)
    }

    /// Keyboard-accessible same-region waypoint coordinates (0...256).
    @State private var waypointXInput = ""
    @State private var waypointYInput = ""

    /// Parsed and clamped (0...256) waypoint coordinates when both fields are valid numbers.
    private var parsedWaypointCoordinates: (x: Double, y: Double)? {
        guard let x = MinimapGeometry.parseClampedCoordinate(waypointXInput),
              let y = MinimapGeometry.parseClampedCoordinate(waypointYInput) else {
            return nil
        }
        return (x, y)
    }

    /// Whether map rotation is actively applied (toggle is on and a live
    /// camera heading is available).
    private func isRotationActive(for snapshot: MinimapSnapshot) -> Bool {
        rotateMap && snapshot.cameraYawRadians != nil
    }

    /// Active heading in degrees (0 = north-up, or live camera bearing when
    /// map rotation is active).
    private func activeHeadingDegrees(for snapshot: MinimapSnapshot) -> Double {
        guard rotateMap, let yaw = snapshot.cameraYawRadians else { return 0 }
        return MinimapGeometry.cameraBearingDegrees(yawRadians: yaw)
    }

    /// The 1 s poll timer (§4.7) — started on appear, stopped on
    /// disappear. Never runs in background.
    @State private var pollTimer: Timer?

    var body: some View {
        Group {
            if cornerOverlay {
                cornerOverlayBody
            } else {
                stripBody
            }
        }
    }

    private var cornerOverlayBody: some View {
        Group {
            if let snapshot =
                teleportStore.minimapSnapshot {
                minimapCanvas(
                    snapshot: snapshot,
                    tileImage: currentTileImage(
                        for: snapshot
                    )
                )
            } else {
                Text(L10n.Shell.Minimap.notConnected.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .linkpointPadding(.cozy)
            }
        }
        .onAppear {
            startForegroundPolling()
        }
        .onDisappear {
            stopForegroundPolling()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                startForegroundPolling()
            } else {
                stopForegroundPolling()
            }
        }
        .onChange(
            of: teleportStore.minimapSnapshot?
                .regionHandle
        ) { _, _ in
            requestCurrentRegionTile()
        }
    }

    private var stripBody: some View {
        let content = ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing(.relaxed)) {
                if let snapshot = teleportStore.minimapSnapshot {
                    let rotated = isRotationActive(for: snapshot)
                    let tileImage = currentTileImage(for: snapshot)
                    let hasTile = tileImage != nil
                    zoomRow(snapshot: snapshot)
                    minimapCanvas(snapshot: snapshot, tileImage: tileImage)
                    miniReadoutCard(snapshot: snapshot)
                    waypointRow(snapshot: snapshot)
                    slurlDestinationRow
                    let status = snapshot.statusLine(
                        zoom: zoom,
                        rotated: rotated,
                        hasTiles: hasTile,
                        locale: locale
                    )
                    Text(status)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(
                            AppLocalization.string(
                                .mapMinimapStatusA11y,
                                locale: locale,
                                placeholders: ["status": status]
                            )
                        )
                    markerList(snapshot: snapshot)
                    mutedLine
                } else {
                    Text(L10n.Shell.Minimap.notConnected.key)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                    Text(L10n.Shell.Minimap.theMinimapIsLiveOnly.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .linkpointScreenSurface()
        .linkpointFont(.body)
        .onAppear {
            startForegroundPolling()
        }
        .onDisappear {
            stopForegroundPolling()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                startForegroundPolling()
            } else {
                stopForegroundPolling()
            }
        }
        .onChange(of: teleportStore.minimapSnapshot?.regionHandle) { _, _ in
            requestCurrentRegionTile()
        }

        if isStandaloneSheet {
            content
                .linkpointSheetChrome(title: L10n.Shell.Connected.minimap)
                .teleportProgressOverlay()
        } else {
            content
        }
    }

    private func startForegroundPolling() {
        guard scenePhase == .active else { return }
        navigation.setMapOrRadarVisible(true)
        teleportStore.refreshMinimap()
        requestCurrentRegionTile()
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                teleportStore.refreshMinimap()
            }
        }
    }

    private func stopForegroundPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        navigation.setMapOrRadarVisible(false)
    }

    private func requestCurrentRegionTile() {
        guard let snapshot = teleportStore.minimapSnapshot,
              !snapshot.isVectorGrid,
              snapshot.regionHandle != 0,
              let server = navigation.mapServerURL else { return }
        let grid = MinimapGeometry.regionGridXY(handle: snapshot.regionHandle)
        navigation.tileLoader.requestTile(x: grid.x, y: grid.y, mapServerURL: server, zoomLevel: 1)
    }

    private func currentTileImage(for snapshot: MinimapSnapshot) -> PlatformImage? {
        _ = navigation.tileLoader.revision
        guard !snapshot.isVectorGrid,
              snapshot.regionHandle != 0,
              let server = navigation.mapServerURL else { return nil }
        let grid = MinimapGeometry.regionGridXY(handle: snapshot.regionHandle)
        return navigation.tileLoader.cachedImage(x: grid.x, y: grid.y, mapServerURL: server, zoomLevel: 1)
    }

    // MARK: - Zoom + rotate (§4.2/§4.3)


    /// Session 1859: Map MINI telemetry card (Android
    /// MapMiniReadout) under the canvas in the strip. Heading
    /// comes from the verified camera yaw when present, never
    /// guessed; draw distance is the live rendering setting;
    /// RLVa/privacy-shield hideLocation redacts region+position.
    private func miniReadoutCard(
        snapshot: MinimapSnapshot
    ) -> some View {
        let heading = snapshot.cameraYawRadians.map {
            Int(MinimapGeometry
                .cameraBearingDegrees(yawRadians: $0)
                .rounded())
        }
        let readout = MapMiniReadoutPolicy.readout(
            regionName: snapshot.regionName,
            agentPosition: snapshot.selfPosition,
            headingDegrees: heading,
            compassLabel: heading.map {
                MinimapGeometry.directionWord(
                    bearingDegrees: Double($0))
            },
            drawDistanceMeters: Float(
                renderingSettingsStore.drawDistance),
            hideLocation: hideLocation,
            labels: (
                region: L10n.Shell.Minimap.miniRegionLabel
                    .localized(in: locale),
                position: L10n.Shell.Minimap.miniPositionLabel
                    .localized(in: locale),
                heading: L10n.Shell.Minimap.miniHeadingLabel
                    .localized(in: locale),
                draw: L10n.Shell.Minimap.miniDrawLabel
                    .localized(in: locale)),
            locale: locale)
        return VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack(alignment: .top, spacing: theme.spacing(.regular)) {
                miniReadoutCell(readout.cells[0])
                miniReadoutCell(readout.cells[1])
            }
            HStack(alignment: .top, spacing: theme.spacing(.regular)) {
                miniReadoutCell(readout.cells[2])
                miniReadoutCell(readout.cells[3])
            }
            Divider()
            Text(L10n.Shell.Minimap.miniFooter.formatted(
                in: locale,
                values: ["draw": "\(readout.drawMeters)"]))
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityIdentifier(
                    MapMiniReadoutPolicy.footerIdentifier)
        }
        .padding(
            .horizontal,
            MapMiniReadoutPolicy.horizontalPadding)
        .padding(
            .vertical,
            MapMiniReadoutPolicy.verticalPadding)
        .background(
            .thinMaterial,
            in: theme.roundedRectangle(.medium))
        .overlay(
            theme.roundedRectangle(.medium)
                .stroke(
                    theme.scheme.outlineVariant.color,
                    lineWidth: 1))
        .accessibilityIdentifier(
            MapMiniReadoutPolicy.containerIdentifier)
    }

    private func miniReadoutCell(
        _ cell: MapMiniReadoutPolicy.Cell
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: MapMiniReadoutPolicy.metricGap
        ) {
            Text(cell.label)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(cell.value)
                .linkpointFont(.body)
                .fontWeight(.medium)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(cell.identifier)
    }

    private func zoomRow(snapshot: MinimapSnapshot) -> some View {
        let hasHeading = snapshot.cameraYawRadians != nil
        return VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            Picker(L10n.Shell.Camera.zoom.key, selection: $zoom) {
                ForEach(MinimapZoom.allCases, id: \.self) { level in
                    Text(level.localizedLabel(in: locale)).tag(level)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel(AppLocalization.string(.mapMinimapZoomA11y, locale: locale))
            AccessibleSwitchRow(
                title: L10n.Shell.Minimap.rotate.localized(in: locale),
                isOn: $rotateMap,
                summary: hasHeading ? nil : L10n.Shell.Minimap.rotateWaitingHeading.localized(in: locale),
                enabled: hasHeading,
                accessibilityLabelOverride: hasHeading
                    ? L10n.Shell.Minimap.rotateA11y.localized(in: locale)
                    : L10n.Shell.Minimap.rotateUnavailableA11y.localized(in: locale)
            )
            // RINGS (mirror cycle 141, pc pass 2): the
            // Whisper/Chat/Shout rings, on by default like the pc's
            // `showRangeRings` (its `JToggleButton("RINGS")`). A
            // plain Toggle — the iOS shape for it; a phone has no
            // room for the pc's toggle-button row beside the zoom
            // picker. 44 pt minimum touch target (the U-74 floor).
            AccessibleSwitchRow(
                title: L10n.Shell.Minimap.rangeRings.localized(in: locale),
                isOn: $showRangeRings,
                accessibilityLabelOverride: L10n.Shell.Minimap.rangeRingsA11y.localized(in: locale)
            )
            AccessibleSwitchRow(
                title: L10n.Shell.Minimap.propertyLines.localized(in: locale),
                isOn: $showPropertyLines,
                accessibilityLabelOverride: L10n.Shell.Minimap.propertyLinesA11y.localized(in: locale)
            )
            AccessibleSwitchRow(
                title: L10n.Shell.Minimap.parcelsForSale.localized(in: locale),
                isOn: $showParcelsForSale,
                accessibilityLabelOverride: L10n.Shell.Minimap.parcelsForSaleA11y.localized(in: locale)
            )
        }
    }

    // MARK: - Canvas (§4/§5)

    /// Self marker & camera wedge accent contrast-checked against `waterRGB`.
    private var selfMarkerColor: Color {
        theme.mapCartographicPalette.waterChromeAccent(theme.extra.warn).color
    }

    private func minimapCanvas(snapshot: MinimapSnapshot, tileImage: PlatformImage?) -> some View {
        let heading = activeHeadingDegrees(for: snapshot)
        let mapPalette = theme.mapCartographicPalette
        return GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            ZStack {
                // Grid-aware map tile backdrop with clean themed water fallback
                // on OpenSim/local grids or while loading.
                theme.roundedRectangle(.small)
                    .fill(mapPalette.waterRGB.color)
                if let tileImage {
                    let tileScale = 256.0 / zoom.spanMetres
                    let tileSizePx = size * tileScale
                    let selfOffsetX = snapshot.selfPosition.map { (128.0 - $0.x) * (size / zoom.spanMetres) } ?? 0
                    let selfOffsetY = snapshot.selfPosition.map { ($0.y - 128.0) * (size / zoom.spanMetres) } ?? 0
                    Image(platformImage: tileImage)
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: tileSizePx, height: tileSizePx)
                        .offset(x: selfOffsetX, y: selfOffsetY)
                        .rotationEffect(
                            heading != 0
                                ? .degrees(-heading)
                                : .zero
                        )
                        .frame(width: size, height: size)
                        .linkpointCornerClip(.small)
                        .accessibilityHidden(true)
                }
                if showPropertyLines || showParcelsForSale,
                   let parcelGeometry = parcelOverlayCache.geometry(for: snapshot.parcelOverlay),
                   !parcelGeometry.isEmpty {
                    parcelOverlayLayer(
                        geometry: parcelGeometry,
                        snapshot: snapshot,
                        headingDegrees: heading,
                        size: size
                    )
                }
                theme.roundedRectangle(.small)
                    .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
                if !hideLocation, let region = snapshot.regionName {
                    // Mirror cycle 725: the region label rides the
                    // label scrim at the single-sourced alpha the
                    // palette derivation enforces AA against, with
                    // opaque ink -- bare translucent ink over an
                    // arbitrary tile has no contrast guarantee.
                    Text(region)
                        .linkpointFont(.caption)
                        .foregroundStyle(mapPalette.overlayInk.color)
                        .minimapOverlayLabelScrim(mapPalette, theme: theme, reduceTransparency: reduceTransparency)
                        .position(x: size / 2, y: 16)
                        .accessibilityHidden(true)
                }
                // Range rings (mirror cycle 141, pc pass 2):
                // Whisper/Chat/Shout around SELF, drawn right after
                // the edge circle like the pc — under the bearing
                // line and the markers. A ring larger than the span
                // is not drawn, never clipped into a lie (`visibleRangeRings`).
                if showRangeRings {
                    rangeRings(size: size)
                }
                // Camera-direction wedge (mirror cycle 141, pc
                // pass 2): where the 3D camera looks, from its
                // real yaw — absent a yaw source, no wedge, never
                // invented.
                if let yaw = snapshot.cameraYawRadians {
                    cameraWedge(yawRadians: yaw, headingDegrees: heading, size: size)
                }
                // Bearing line (§6/§6.3): same-region — from the
                // self marker to the waypoint point; cross-region
                // — from the self marker to the edge circle in the
                // region-bearing direction (a REGION bearing, not
                // a position bearing).
                if let waypoint = snapshot.waypoint {
                    bearingLine(snapshot: snapshot, waypoint: waypoint, headingDegrees: heading, size: size)
                }
                // Markers (§5).
                ForEach(snapshot.markers) { marker in
                    markerShape(marker, snapshot: snapshot, headingDegrees: heading, size: size)
                }
                // The waypoint flag (§6) — drawn after the markers
                // so it stays on top.
                if let waypoint = snapshot.waypoint {
                    waypointFlag(snapshot: snapshot, waypoint: waypoint, headingDegrees: heading, size: size)
                }
                // Self marker (§5.1): filled circle + contrasting ring +
                // `YOU`, always centred.
                if snapshot.selfPosition != nil {
                    Circle()
                        .fill(selfMarkerColor)
                        .frame(width: 14, height: 14)
                        .overlay {
                            Circle().stroke(mapPalette.overlayInk.color, lineWidth: 2)
                        }
                        .position(x: size / 2, y: size / 2)
                    Text(L10n.Shell.Minimap.you.key)
                        .linkpointFont(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(mapPalette.overlayInk.color)
                        .minimapOverlayLabelScrim(mapPalette, theme: theme, reduceTransparency: reduceTransparency)
                        .position(x: size / 2, y: size / 2 + 18)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .linkpointFocusableSurface(shape: theme.roundedRectangle(.small))
            .onTapGesture(count: 2) { point in
                if let waypoint = tapToSetWaypoint(at: point, snapshot: snapshot, headingDegrees: heading, size: size) {
                    navigation.teleportToWaypoint(waypoint)
                }
            }
            .onTapGesture { point in
                tapToSetWaypoint(at: point, snapshot: snapshot, headingDegrees: heading, size: size)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(canvasAccessibilityLabel(snapshot: snapshot))
            .accessibilityAction(named: "Set waypoint at current position") {
                guard let selfPosition = snapshot.selfPosition else { return }
                let x = min(max(selfPosition.x, 0), MinimapGeometry.regionSizeMetres)
                let y = min(max(selfPosition.y, 0), MinimapGeometry.regionSizeMetres)
                teleportStore.setWaypointFromMapTap(x: x, y: y, z: selfPosition.z)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 480)
    }

    /// Draws the cached 4-meter parcel overlay layer aligned with the region
    /// tile (same zoom span, self-centered offset, and rotation angle) using
    /// cartographic palette tokens and non-color-only hatch cues.
    private func parcelOverlayLayer(
        geometry: MinimapParcelOverlayGeometry,
        snapshot: MinimapSnapshot,
        headingDegrees: Double,
        size: Double
    ) -> some View {
        let mapPalette = theme.mapCartographicPalette
        let forSaleFill = theme.extra.warn.color.opacity(0.26)
        let forSaleHatch = mapPalette.waterChromeAccent(theme.extra.warn).color.opacity(0.72)
        let auctionFill = theme.scheme.tertiary.color.opacity(0.28)
        let auctionHatch = mapPalette.waterChromeAccent(theme.scheme.tertiary).color.opacity(0.75)
        let restrictedFill = theme.scheme.error.color.opacity(0.24)
        let restrictedHatch = mapPalette.waterChromeAccent(theme.scheme.error).color.opacity(0.78)
        let borderScrim = mapPalette.overlayScrimRGB.color.opacity(0.55)
        let borderInk = mapPalette.overlayInk.color.opacity(0.88)
        let pxPerMetre = size / zoom.spanMetres
        let regionWidthPx = geometry.regionWidthMetres * pxPerMetre
        let regionHeightPx = geometry.regionHeightMetres * pxPerMetre
        let halfRegionWidth = geometry.regionWidthMetres / 2.0
        let halfRegionHeight = geometry.regionHeightMetres / 2.0
        let selfOffsetX = snapshot.selfPosition.map { (halfRegionWidth - $0.x) * pxPerMetre } ?? 0
        let selfOffsetY = snapshot.selfPosition.map { ($0.y - halfRegionHeight) * pxPerMetre } ?? 0
        let drawPropertyLines = showPropertyLines
        let drawParcelsForSale = showParcelsForSale

        return Canvas { context, _ in
            context.translateBy(x: size / 2.0, y: size / 2.0)
            if headingDegrees != 0 {
                context.rotate(by: .degrees(-headingDegrees))
            }
            context.translateBy(
                x: selfOffsetX - regionWidthPx / 2.0,
                y: selfOffsetY - regionHeightPx / 2.0
            )

            func rectInCanvas(_ cellRect: MinimapParcelCellRect) -> CGRect {
                let x = cellRect.minX * pxPerMetre
                let y = (geometry.regionHeightMetres - cellRect.maxY) * pxPerMetre
                let w = (cellRect.maxX - cellRect.minX) * pxPerMetre
                let h = (cellRect.maxY - cellRect.minY) * pxPerMetre
                return CGRect(x: x, y: y, width: w, height: h)
            }

            func hatchPath(in rect: CGRect, spacing: Double, forward: Bool) -> Path { // linkpoint-theme-opt-out: 2D minimap parcel hatch pattern spacing
                var path = Path()
                let step = max(spacing, 4.0)
                let height = Double(rect.height)
                var offset = -height
                while offset < Double(rect.width) + height {
                    if forward {
                        path.move(to: CGPoint(x: Double(rect.minX) + offset, y: Double(rect.maxY)))
                        path.addLine(to: CGPoint(x: Double(rect.minX) + offset + height, y: Double(rect.minY)))
                    } else {
                        path.move(to: CGPoint(x: Double(rect.minX) + offset, y: Double(rect.minY)))
                        path.addLine(to: CGPoint(x: Double(rect.minX) + offset + height, y: Double(rect.maxY)))
                    }
                    offset += step
                }
                return path
            }

            if drawParcelsForSale {
                for cellRect in geometry.forSaleCells {
                    let rect = rectInCanvas(cellRect)
                    context.fill(Path(rect), with: .color(forSaleFill))
                    context.drawLayer { layer in
                        layer.clip(to: Path(rect))
                        layer.stroke(
                            hatchPath(in: rect, spacing: 6.0, forward: true), // linkpoint-theme-opt-out: 2D minimap parcel hatch pattern spacing
                            with: .color(forSaleHatch),
                            lineWidth: 1.0
                        )
                    }
                }
                for cellRect in geometry.auctionCells {
                    let rect = rectInCanvas(cellRect)
                    context.fill(Path(rect), with: .color(auctionFill))
                    context.drawLayer { layer in
                        layer.clip(to: Path(rect))
                        layer.stroke(
                            hatchPath(in: rect, spacing: 6.0, forward: true), // linkpoint-theme-opt-out: 2D minimap parcel hatch pattern spacing
                            with: .color(auctionHatch),
                            lineWidth: 1.0
                        )
                        layer.stroke(
                            hatchPath(in: rect, spacing: 6.0, forward: false), // linkpoint-theme-opt-out: 2D minimap parcel hatch pattern spacing
                            with: .color(auctionHatch),
                            lineWidth: 1.0
                        )
                    }
                }
            }

            if drawPropertyLines {
                for cellRect in geometry.restrictedCells {
                    let rect = rectInCanvas(cellRect)
                    context.fill(Path(rect), with: .color(restrictedFill))
                    context.drawLayer { layer in
                        layer.clip(to: Path(rect))
                        layer.stroke(
                            hatchPath(in: rect, spacing: 6.0, forward: false), // linkpoint-theme-opt-out: 2D minimap parcel hatch pattern spacing
                            with: .color(restrictedHatch),
                            style: StrokeStyle(lineWidth: 1.0, dash: [3, 2])
                        )
                    }
                }

                if !geometry.borderSegments.isEmpty {
                    var borderPath = Path()
                    for segment in geometry.borderSegments {
                        let start = CGPoint(
                            x: segment.startX * pxPerMetre,
                            y: (geometry.regionHeightMetres - segment.startY) * pxPerMetre
                        )
                        let end = CGPoint(
                            x: segment.endX * pxPerMetre,
                            y: (geometry.regionHeightMetres - segment.endY) * pxPerMetre
                        )
                        borderPath.move(to: start)
                        borderPath.addLine(to: end)
                    }
                    context.stroke(borderPath, with: .color(borderScrim), lineWidth: 2.5)
                    context.stroke(borderPath, with: .color(borderInk), lineWidth: 1.25)
                }
            }
        }
        .frame(width: size, height: size)
        .linkpointCornerClip(.small)
        .accessibilityHidden(true)
    }

    /// The visible range rings for this zoom + canvas size (pc
    /// `visibleRangeRings` / `minimapRingRadiusPx`): white
    /// 110/255-alpha circles, 1 pt stroke, with the label at the
    /// top of each ring (pc `drawString` position: centre + 3,
    /// centre − r + 11 — the SwiftUI label is centred on that
    /// point, the same spot). Hidden from VoiceOver — the canvas
    /// summary carries the rings state instead.
    private func rangeRings(size: Double) -> some View {
        let centre = size / 2
        let mapPalette = theme.mapCartographicPalette
        return ZStack {
            ForEach(MinimapGeometry.visibleRangeRings(spanMetres: zoom.spanMetres, canvasSize: size), id: \.label) { ring in
                let radius = MinimapGeometry.rangeRingRadiusPx(rangeMetres: ring.rangeMetres, spanMetres: zoom.spanMetres, canvasSize: size)
                Circle()
                    .stroke(mapPalette.overlayInk.color.opacity(110 / 255), lineWidth: 1)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(x: centre, y: centre)
                Text(ring.localizedLabel(in: locale))
                    .linkpointFont(.caption2)
                    .foregroundStyle(mapPalette.overlayInk.color)
                    .minimapOverlayLabelScrim(mapPalette, theme: theme, reduceTransparency: reduceTransparency)
                    .position(x: centre + 3, y: centre - radius + 11)
            }
        }
        .accessibilityHidden(true)
    }

    /// The camera FOV wedge (pc `cameraWedgePoints`): a themed
    /// 70/255-alpha triangle from the centre, radius centre ×
    /// 0.55, ±30° around the camera bearing (pc
    /// `cameraBearingDegrees` from the real yaw, adjusted by
    /// `headingDegrees` when map rotation is active). Hidden from
    /// VoiceOver — the canvas summary names the bearing instead.
    private func cameraWedge(yawRadians: Float, headingDegrees: Double, size: Double) -> some View {
        let centre = size / 2
        let bearing = MinimapGeometry.cameraBearingDegrees(yawRadians: yawRadians) - headingDegrees
        let points = MinimapGeometry.cameraWedgePoints(centre: centre, bearingDegrees: bearing, radiusPx: centre * 0.55)
        return Path { path in
            path.move(to: CGPoint(x: points[0].x, y: points[0].y))
            path.addLine(to: CGPoint(x: points[1].x, y: points[1].y))
            path.addLine(to: CGPoint(x: points[2].x, y: points[2].y))
            path.closeSubpath()
        }
        .fill(selfMarkerColor.opacity(70 / 255))
        .accessibilityHidden(true)
    }

    /// The bearing line for the waypoint.
    private func bearingLine(snapshot: MinimapSnapshot, waypoint: MinimapWaypoint, headingDegrees: Double, size: Double) -> some View {
        let centre = size / 2
        let radius = size / 2
        let end: (x: Double, y: Double)
        if waypoint.isCrossRegion(currentHandle: snapshot.regionHandle) {
            guard let bearing = MinimapGeometry.regionBearingDegrees(
                fromHandle: snapshot.regionHandle, toHandle: waypoint.regionHandle
            ) else {
                return AnyView(EmptyView())
            }
            let radians = (bearing - headingDegrees) * Double.pi / 180
            end = (centre + sin(radians) * radius, centre - cos(radians) * radius)
        } else {
            guard let selfPosition = snapshot.selfPosition else {
                return AnyView(EmptyView())
            }
            let point = MinimapGeometry.clampedPoint(
                offsetDx: waypoint.x - selfPosition.x,
                offsetDy: waypoint.y - selfPosition.y,
                spanMetres: zoom.spanMetres,
                canvasSize: size,
                headingDegrees: headingDegrees
            )
            end = (point.x, point.y)
        }
        return AnyView(
            Path { path in
                path.move(to: CGPoint(x: centre, y: centre))
                path.addLine(to: CGPoint(x: end.x, y: end.y))
            }
            .stroke(theme.mapCartographicPalette.overlayInk.color.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            .accessibilityHidden(true)
        )
    }

    /// One marker, drawn by kind (§5) — shapes, never colour-only.
    private func markerShape(_ marker: MinimapMarker, snapshot: MinimapSnapshot, headingDegrees: Double, size: Double) -> some View {
        guard let selfPosition = snapshot.selfPosition else {
            return AnyView(EmptyView())
        }
        let point = MinimapGeometry.clampedPoint(
            offsetDx: marker.x - selfPosition.x,
            offsetDy: marker.y - selfPosition.y,
            spanMetres: zoom.spanMetres,
            canvasSize: size,
            headingDegrees: headingDegrees
        )
        let mapPalette = theme.mapCartographicPalette
        let selected = selectedMarkerId == marker.id
        let preset = renderingSettingsStore.accessibilitySettings.colourblind
        let friendColor = AccessibilityCueColors.color(for: .radarFriend, preset: preset)
            ?? theme.extra.ok.color
        let strangerColor = AccessibilityCueColors.color(for: .radarStranger, preset: preset)
            ?? theme.scheme.error.color
        let pingColor = mapPalette.waterChromeAccent(theme.extra.warn).color
        // Edge arrow (§5.5): an avatar outside the span clamps
        // to the edge circle as a triangle pointing outward
        // (WoW/Forever shape, survey T3). Waypoint and ping pins
        // keep their flag/pin glyph at the edge instead — they
        // never become triangles. The triangle's colour is the
        // kind's cue colour; the distance label is the distance,
        // not a name.
        if point.clamped,
           marker.kind == .friend || marker.kind == .other || marker.kind == .party {
            let kindColor = marker.kind == .other ? strangerColor : friendColor
            let outwardX = point.x - size / 2
            let outwardY = point.y - size / 2
            let angle = atan2(outwardX, -outwardY) * 180 / Double.pi
            return AnyView(
                ZStack {
                    triangle(size: 14, color: kindColor)
                        .rotationEffect(.degrees(angle))
                    if selected, let name = marker.displayName(hideResidentNames: hideResidentNames) {
                        Text(L10n.Shell.Ui.label3.formatted(in: locale, ["v1": "\(name)", "v2": "\(marker.isLeader ? " " + L10n.Shell.Minimap.leaderTag.localized(in: locale) : "")"]))
                            .linkpointFont(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(mapPalette.badgeForeground.color)
                            .linkpointPadding(.horizontal, .compact)
                            .background(mapPalette.badgeBackground)
                            .linkpointCornerClip(.small)
                            .offset(y: -20)
                    }
                    if let distance = marker.distanceMetres,
                       RadarAccessibility.displayRoundedMeters(
                           distanceMeters: distance
                       ) != nil {
                        Text(MinimapDistanceLabel.text(metres: distance, locale: locale))
                            .linkpointFont(.caption2)
                            .foregroundStyle(mapPalette.overlayInk.color)
                            .minimapOverlayLabelScrim(mapPalette, theme: theme, reduceTransparency: reduceTransparency)
                            .offset(y: 14)
                    }
                }
                .position(x: point.x, y: point.y)
                .accessibilityHidden(true)
            )
        }
        let shape: AnyView
        switch marker.kind {
        case .friend:
            // Filled circle (§5.2).
            shape = AnyView(
                Circle()
                    .fill(friendColor)
                    .frame(width: 12, height: 12)
                    .overlay {
                        if selected {
                            Circle().stroke(mapPalette.overlayInk.color, lineWidth: 2)
                        }
                    }
            )
        case .other:
            // Hollow diamond (§5.3).
            shape = AnyView(
                Rectangle()
                    .stroke(strangerColor, lineWidth: 2)
                    .frame(width: 10, height: 10)
                    .rotationEffect(.degrees(45))
                    .overlay {
                        if selected {
                            Rectangle()
                                .stroke(mapPalette.overlayInk.color, lineWidth: 1)
                                .rotationEffect(.degrees(45))
                        }
                    }
            )
        case .party:
            // Filled circle with a double ring (§5.4); the leader
            // carries the `LEADER` word tag — a word, never colour
            // alone.
            shape = AnyView(
                Circle()
                    .fill(friendColor)
                    .frame(width: 12, height: 12)
                    .overlay {
                        Circle().stroke(friendColor, lineWidth: 2).padding(-4)
                    }
                    .overlay {
                        if selected {
                            Circle().stroke(mapPalette.overlayInk.color, lineWidth: 2)
                        }
                    }
            )
        case .pingPin:
            // Pin glyph + the type word (§9).
            shape = AnyView(
                VStack(spacing: theme.spacing(.none)) {
                    Circle()
                        .fill(pingColor)
                        .frame(width: 10, height: 10)
                    triangle(size: 8, color: pingColor)
                    if let type = marker.pingType {
                        Text(type)
                            .linkpointFont(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(mapPalette.overlayInk.color)
                            .minimapOverlayLabelScrim(mapPalette, theme: theme, reduceTransparency: reduceTransparency)
                    }
                }
            )
        case .selfMarker, .waypointFlag:
            // Self is drawn separately (always centred); the
            // waypoint flag is drawn separately (it rides the
            // bearing line). Neither reaches here.
            shape = AnyView(EmptyView())
        }
        return AnyView(
            ZStack {
                shape
                if selected, let name = marker.displayName(hideResidentNames: hideResidentNames) {
                    Text(L10n.Shell.Ui.label4.formatted(in: locale, ["v1": "\(name)", "v2": "\(marker.isLeader ? " " + L10n.Shell.Minimap.leaderTag.localized(in: locale) : "")", "v3": "\(marker.altitudeMark.glyph.isEmpty ? "" : " \(marker.altitudeMark.glyph)")"]))
                        .linkpointFont(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(mapPalette.badgeForeground.color)
                        .linkpointPadding(.horizontal, .compact)
                        .background(mapPalette.badgeBackground)
                        .linkpointCornerClip(.small)
                        .offset(y: -20)
                } else if point.clamped, let distance = marker.distanceMetres,
                          RadarAccessibility.displayRoundedMeters(
                              distanceMeters: distance
                          ) != nil {
                    // Edge arrow (§5.5): the triangle + the
                    // distance label. The label is the distance,
                    // not a name.
                    Text(MinimapDistanceLabel.text(metres: distance, locale: locale))
                        .linkpointFont(.caption2)
                        .foregroundStyle(mapPalette.overlayInk.color)
                        .minimapOverlayLabelScrim(mapPalette, theme: theme, reduceTransparency: reduceTransparency)
                        .offset(y: 14)
                }
            }
            .position(x: point.x, y: point.y)
            .accessibilityHidden(true)
        )
    }

    /// The VoiceOver label for a marker (§10 shape): name,
    /// distance, bearing, kind, altitude mark. `edgeClamped`
    /// comes from the view's render-time clamp (§5.5) — the zoom
    /// span lives in the view, not the snapshot.
    private func markerLabel(_ marker: MinimapMarker, edgeClamped: Bool) -> String {
        var parts: [String] = []
        if let name = marker.displayName(hideResidentNames: hideResidentNames) { parts.append(name) }
        if let distance = marker.distanceMetres, let bearing = marker.bearingDegrees,
           let distanceMeters = RadarAccessibility.displayRoundedMeters(
               distanceMeters: distance
           ),
           bearing.isFinite,
           let bearingRounded = RadarAccessibility
               .saturatingRoundedMeters(bearing) {
            parts.append(L10n.Shell.Minimap.markerDistanceA11y.formatted(in: locale, values: ["distance": "\(distanceMeters)", "bearing": "\(bearingRounded)", "direction": MinimapGeometry.directionWord(bearingDegrees: bearing)]))
        }
        parts.append(marker.localizedKindWord(in: locale))
        if marker.isLeader { parts.append(L10n.Shell.Minimap.leaderA11y.localized(in: locale)) }
        if !marker.altitudeMark.glyph.isEmpty {
            parts.append(marker.altitudeMark == .above ? L10n.Shell.Minimap.aboveA11y.localized(in: locale) : L10n.Shell.Minimap.belowA11y.localized(in: locale))
        }
        if edgeClamped { parts.append(L10n.Shell.Minimap.offMapClampedA11y.localized(in: locale)) }
        return parts.joined(separator: ", ")
    }

    /// The waypoint flag + distance label (§6).
    private func waypointFlag(snapshot: MinimapSnapshot, waypoint: MinimapWaypoint, headingDegrees: Double, size: Double) -> some View {
        if waypoint.isCrossRegion(currentHandle: snapshot.regionHandle) {
            guard let bearing = MinimapGeometry.regionBearingDegrees(
                fromHandle: snapshot.regionHandle, toHandle: waypoint.regionHandle
            ) else {
                return AnyView(EmptyView())
            }
            let centre = size / 2
            let radians = (bearing - headingDegrees) * Double.pi / 180
            let point = (centre + sin(radians) * (size / 2 - 10), centre - cos(radians) * (size / 2 - 10))
            return AnyView(
                flagGlyph(at: point, label: waypoint.regionName
                    ?? L10n.Shell.Minimap.unknownRegion
                    .localized(in: locale))
            )
        }
        guard let selfPosition = snapshot.selfPosition else {
            return AnyView(EmptyView())
        }
        let point = MinimapGeometry.clampedPoint(
            offsetDx: waypoint.x - selfPosition.x,
            offsetDy: waypoint.y - selfPosition.y,
            spanMetres: zoom.spanMetres,
            canvasSize: size,
            headingDegrees: headingDegrees
        )
        let dx = waypoint.x - selfPosition.x
        let dy = waypoint.y - selfPosition.y
        let distance = MinimapGeometry.distanceMetres(dx: dx, dy: dy)
        // Cycle 780: nil at the avatar's own position — the flag
        // label then shows distance only, never 0° North.
        let bearing = SamePositionBearingPolicy
            .knownBearingDegrees(dx: dx, dy: dy)
        return AnyView(
            flagGlyph(
                at: (point.x, point.y),
                label: MinimapDistanceLabel.waypointFlagLabel(
                    distanceMetres: distance,
                    bearingDegrees: bearing, locale: locale
                )
            )
        )
    }

    /// A flag glyph (pole + triangle) with a label underneath.
    private func flagGlyph(at point: (x: Double, y: Double), label: String) -> some View {
        let mapPalette = theme.mapCartographicPalette
        return VStack(spacing: theme.spacing(.none)) {
            HStack(alignment: .top, spacing: theme.spacing(.none)) {
                Rectangle()
                    .fill(mapPalette.overlayInk.color)
                    .frame(width: 2, height: 18)
                triangle(size: 10, color: mapPalette.overlayInk.color)
                    .rotationEffect(.degrees(90))
            }
            Text(label)
                .linkpointFont(.caption2)
                .fontWeight(.bold)
                .foregroundStyle(mapPalette.badgeForeground.color)
                .linkpointPadding(.horizontal, .compact)
                .background(mapPalette.badgeBackground)
                .linkpointCornerClip(.small)
        }
        .position(x: point.x, y: point.y)
        .accessibilityHidden(true)
    }

    /// A small filled triangle pointing up.
    private func triangle(size: CGFloat, color: Color) -> some View {
        Path { path in
            path.move(to: CGPoint(x: size / 2, y: 0))
            path.addLine(to: CGPoint(x: size, y: size))
            path.addLine(to: CGPoint(x: 0, y: size))
            path.closeSubpath()
        }
        .fill(color)
        .frame(width: size, height: size)
    }

    /// Map-tap set (§6.2): the tapped canvas point becomes a
    /// region-local (x, y) at the avatar's z. Same-region only —
    /// the minimap shows only the current region, so a tap can
    /// never set a cross-region waypoint. Taps that map outside
    /// the region clamp to the nearest in-region point (self
    /// near a region edge); the row shows the actual coords.
    @discardableResult
    private func tapToSetWaypoint(
        at point: CGPoint,
        snapshot: MinimapSnapshot,
        headingDegrees: Double,
        size: Double
    ) -> MinimapWaypoint? {
        guard let selfPosition = snapshot.selfPosition else { return nil }
        let coords = MinimapGeometry.regionCoordinates(
            forCanvasPoint: (x: Double(point.x), y: Double(point.y)),
            selfPosition: (x: selfPosition.x, y: selfPosition.y),
            spanMetres: zoom.spanMetres,
            canvasSize: size,
            headingDegrees: headingDegrees
        )
        return teleportStore.setWaypointFromMapTap(x: coords.x, y: coords.y, z: selfPosition.z)
    }

    /// The canvas's VoiceOver summary: region, span, nearest
    /// marker, waypoint distance (§10 narrator shape).
    private func canvasAccessibilityLabel(snapshot: MinimapSnapshot) -> String {
        var parts: [String] = [L10n.Shell.Minimap.canvasTitleA11y.localized(in: locale)]
        if !hideLocation, let region = snapshot.regionName { parts.append(L10n.Shell.Minimap.canvasRegionA11y.formatted(in: locale, values: ["region": region])) }
        let orientation = isRotationActive(for: snapshot)
            ? L10n.Shell.Minimap.orientationRotatedA11y.localized(in: locale)
            : L10n.Shell.Minimap.orientationNorthUpA11y.localized(in: locale)
        parts.append(L10n.Shell.Minimap.canvasSpanA11y.formatted(in: locale, values: ["span": "\(Int(zoom.spanMetres))", "orientation": orientation]))
        parts.append(showRangeRings ? L10n.Shell.Minimap.rangeRingsShownA11y.localized(in: locale) : L10n.Shell.Minimap.rangeRingsHiddenA11y.localized(in: locale))
        if showPropertyLines {
            parts.append(L10n.Shell.Minimap.propertyLinesShownA11y.localized(in: locale))
        }
        if showParcelsForSale {
            parts.append(L10n.Shell.Minimap.parcelsForSaleShownA11y.localized(in: locale))
        }
        if let yaw = snapshot.cameraYawRadians {
            let bearing = MinimapGeometry.cameraBearingDegrees(yawRadians: yaw)
            parts.append(L10n.Shell.Minimap.cameraLookingA11y.formatted(in: locale, values: ["bearing": "\(Int(bearing.rounded()))", "direction": MinimapGeometry.directionWord(bearingDegrees: bearing)]))
        }
        if let nearest = snapshot.markers.first, let label = nearest.textModeRow(hideResidentNames: hideResidentNames, locale: locale) {
            parts.append(L10n.Shell.Minimap.nearestMarkerA11y.formatted(in: locale, values: ["label": label]))
        }
        // PR #7 radar spatial summary (mirror cycle 81): the same
        // spoken string Android announces from its radar canvas —
        // count + nearest distance + compass bearing, never a
        // bearing when the self position is unknown.
        parts.append(RadarAccessibility.summarizeMinimap(snapshot, locale: locale))
        if let row = snapshot.waypointRowText(hideResidentNames: hideResidentNames, locale: locale) {
            parts.append(row)
        }
        return parts.joined(separator: ". ")
    }

    // MARK: - WAYPOINT row (§6.5)

    private func waypointRow(snapshot: MinimapSnapshot) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            if let waypoint = snapshot.waypoint, let row = snapshot.waypointRowText(hideResidentNames: hideResidentNames, locale: locale) {
                let canTeleport = waypoint.slurlDestination(
                    currentRegionName: snapshot.regionName,
                    currentRegionHandle: snapshot.regionHandle
                ) != nil
                Text(row)
                    .linkpointFont(.body)
                    .accessibilityLabel(
                        AppLocalization.string(
                            .mapWaypointLabelA11y,
                            locale: locale,
                            placeholders: ["name": row]
                        )
                    )
                HStack(spacing: theme.spacing(.regular)) {
                    Button(L10n.Shell.Minimap.clearWaypoint.key) {
                        teleportStore.clearWaypoint()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityLabel(L10n.Shell.Minimap.clearWaypoint.key)
                    Button(L10n.Shell.Minimap.teleportToWaypoint.key) {
                        navigation.teleportToWaypoint(waypoint)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .disabled(!canTeleport || !teleportStore.isSessionConnected)
                    .accessibilityLabel(
                        AppLocalization.string(
                            canTeleport ? .mapWaypointTeleportA11y : .mapWaypointTeleportUnavailableA11y,
                            locale: locale
                        )
                    )
                }
                if !canTeleport {
                    Text(AppLocalization.string(.mapWaypointRegionRequired, locale: locale))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(L10n.Shell.Minimap.noWaypointPromoteAPing.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(AppLocalization.string(.mapWaypointNoneA11y, locale: locale))
            }
            waypointCoordinateForm(snapshot: snapshot)
        }
    }

    /// Keyboard- and VoiceOver-accessible same-region waypoint input
    /// (WCAG 2.2 SC 2.1.1, SC 2.5.1): labeled X/Y numeric fields
    /// clamped to `0...256` with a native Set waypoint button.
    private func waypointCoordinateForm(snapshot: MinimapSnapshot) -> some View {
        let hasInput = !waypointXInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !waypointYInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            Text(AppLocalization.string(.mapWaypointSetByCoords, locale: locale))
                .linkpointFont(.subheadline)
                .fontWeight(.semibold)
            HStack(alignment: .bottom, spacing: theme.spacing(.regular)) {
                VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                    Text(AppLocalization.string(.mapWaypointCoordX, locale: locale))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    TextField("0–256", text: $waypointXInput)
                        .keyboardType(.decimalPad)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .linkpointPadding(.horizontal, .regular)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .background(.quaternary, in: theme.roundedRectangle(.small))
                        // Bevel per-field adoption (s2140):
                        // the waypoint X well takes the
                        // s2066 text-field bevel host
                        // (sunken, rimless, enabled
                        // forwarded -- this field is
                        // never disabled), following
                        // s2138/s2139. The s2063 gate
                        // keeps every non-skeuomorph pack
                        // on the quaternary well above
                        // unchanged; the overlay is
                        // decorative and
                        // hit-test-transparent, so entry,
                        // the Y sibling, VoiceOver label
                        // and identifier, and the minimum
                        // row height are untouched.
                        // Corner is the pack cornerSmall
                        // floored at 8 pt, 0 when the
                        // pack geometry is rectangular.
                        .textFieldWellBevelHost(
                            enabled: true,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                        .accessibilityLabel(AppLocalization.string(.mapWaypointCoordXA11y, locale: locale))
                        .accessibilityIdentifier("minimap_waypoint_x_input")
                }
                VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                    Text(AppLocalization.string(.mapWaypointCoordY, locale: locale))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    TextField("0–256", text: $waypointYInput)
                        .keyboardType(.decimalPad)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .linkpointPadding(.horizontal, .regular)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .background(.quaternary, in: theme.roundedRectangle(.small))
                        // Bevel per-field adoption (c1198):
                        // the waypoint Y well takes the
                        // s2066 text-field bevel host
                        // (sunken, rimless, enabled
                        // forwarded -- this field is
                        // never disabled), following
                        // s2138-s2140 and completing the
                        // waypoint coordinate pair. The
                        // s2063 gate keeps every
                        // non-skeuomorph pack on the
                        // quaternary well above
                        // unchanged; the overlay is
                        // decorative and
                        // hit-test-transparent, so entry,
                        // the X sibling, VoiceOver label
                        // and identifier, and the minimum
                        // row height are untouched.
                        // Corner is the pack cornerSmall
                        // floored at 8 pt, 0 when the
                        // pack geometry is rectangular.
                        .textFieldWellBevelHost(
                            enabled: true,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                        .accessibilityLabel(AppLocalization.string(.mapWaypointCoordYA11y, locale: locale))
                        .accessibilityIdentifier("minimap_waypoint_y_input")
                }
                Button(AppLocalization.string(.mapWaypointSetButton, locale: locale)) {
                    guard let coords = parsedWaypointCoordinates else { return }
                    let z = snapshot.selfPosition?.z ?? 25.0
                    teleportStore.setWaypointFromMapTap(x: coords.x, y: coords.y, z: z)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(parsedWaypointCoordinates == nil)
                .accessibilityLabel(AppLocalization.string(.mapWaypointSetButton, locale: locale))
                .accessibilityIdentifier("minimap_set_waypoint_button")
            }
            if hasInput && parsedWaypointCoordinates == nil {
                Text(AppLocalization.string(.mapWaypointInvalidCoords, locale: locale))
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.error.color)
            }
        }
    }

    // MARK: - SLurl destination (§6.5, mirror cycle 74)

    /// The "Go to region or SLurl" row: parses input live through `SlurlParser`
    /// and teleports via `NavigationCoordinator.teleportToSlurl(_:)` when connected.
    private var slurlDestinationRow: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            AccessibleSectionHeader(L10n.Shell.Minimap.goToRegionOrSlurl.localized(in: locale))
            HStack(spacing: theme.spacing(.regular)) {
                TextField(L10n.Shell.Minimap.region12812830Or.key, text: $slurlDestinationInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit {
                        if teleportStore.isSessionConnected, let dest = parsedSlurlDestination {
                            navigation.teleportToSlurl(dest)
                        }
                    }
                    .linkpointPadding(.horizontal, .regular)
                    .frame(minHeight: 44)
                    .background(.quaternary, in: theme.roundedRectangle(.small))
                    // Bevel per-field adoption (s2141):
                    // the SLurl destination well takes
                    // the s2066 text-field bevel host
                    // (sunken, rimless, enabled
                    // forwarded -- this field is
                    // never disabled; only the Go
                    // button gates on connection and
                    // a parsed destination), following
                    // s2138-c1198. The s2063 gate keeps
                    // every non-skeuomorph pack on the
                    // quaternary well above unchanged;
                    // the overlay is decorative and
                    // hit-test-transparent, so entry,
                    // submit, the Go sibling, the
                    // destination identifier, and the
                    // 44 pt minimum height are
                    // untouched. Corner is the pack
                    // cornerSmall floored at 8 pt, 0
                    // when the pack geometry is
                    // rectangular.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                    .accessibilityIdentifier("map_destination_input")
                Button(L10n.Shell.Common.go.key) {
                    if let dest = parsedSlurlDestination {
                        navigation.teleportToSlurl(dest)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(!teleportStore.isSessionConnected || parsedSlurlDestination == nil)
                .accessibilityLabel(
                    parsedSlurlDestination.map {
                        AppLocalization.string(
                            .mapTeleportToA11y,
                            locale: locale,
                            placeholders: ["destination": $0.toDisplayLabel()]
                        )
                    } ?? AppLocalization.string(.mapSlurlGoInvalidA11y, locale: locale)
                )
            }
            if !slurlDestinationInput.isEmpty {
                if let dest = parsedSlurlDestination {
                    Text(
                        AppLocalization.string(
                            .mapDestinationLabel,
                            locale: locale,
                            placeholders: ["destination": dest.toDisplayLabel()]
                        )
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                } else {
                    Text(L10n.Shell.Login.enterAValidRegionName.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.scheme.error.color)
                }
            }
            if let notice = navigation.lastNavigationNotice, !notice.isEmpty {
                Text(notice)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(
                        AppLocalization.string(
                            .mapNoticeA11y,
                            locale: locale,
                            placeholders: ["status": notice]
                        )
                    )
            }
        }
    }

    // MARK: - Marker list (§10 text-mode shape)

    /// The marker rows: one row per marker with distance +
    /// bearing as numbers (§10). Tapping a row selects the marker
    /// on the canvas. The list never hides a resident the grid
    /// reports (§11 — a muted avatar's dot dims with the claim;
    /// the row still lists the avatar).
    private func markerList(snapshot: MinimapSnapshot) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            AccessibleSectionHeader(L10n.Shell.Minimap.markers.localized(in: locale))
            if snapshot.markers.isEmpty {
                Text(L10n.Shell.Minimap.noOtherAvatarsInThis.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(snapshot.markers) { marker in
                    let clamped = isMarkerEdgeClamped(marker, snapshot: snapshot)
                    Button {
                        selectedMarkerId = selectedMarkerId == marker.id ? nil : marker.id
                    } label: {
                        HStack {
                            Text(
                                marker.textModeRow(hideResidentNames: hideResidentNames, locale: locale)
                                    ?? marker.displayName(hideResidentNames: hideResidentNames, locale: locale)
                                    ?? AppLocalization.string(.commonUnknown, locale: locale)
                            )
                            .linkpointFont(.body)
                            Spacer()
                            // s1566: 16-point badge bearing + elevation
                            // delta (Android RadarElevationLogic, c765
                            // policy) — hidden under RLVa @showloc=n,
                            // absent without a self position.
                            if !hideLocation, let selfPosition = snapshot.selfPosition,
                               let bearing = RadarElevationPolicy.compassPoint(
                                   dx: marker.x - selfPosition.x,
                                   dy: marker.y - selfPosition.y,
                                   locale: locale
                               ) {
                                Text(
                                    L10n.Shell.Minimap.bearingElevationBadge.formatted(
                                        in: locale,
                                        values: [
                                            "bearing": bearing,
                                            "badge": RadarElevationPolicy.badgeLabel(
                                                deltaMeters: RadarElevationPolicy.elevationDeltaMeters(
                                                    targetZ: marker.z, selfZ: selfPosition.z
                                                ),
                                                hideLocation: hideLocation, locale: locale
                                            ),
                                        ]
                                    )
                                )
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            }
                            if selectedMarkerId == marker.id {
                                Text(L10n.Shell.Minimap.selected.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(markerLabel(marker, edgeClamped: clamped))
                    .accessibilityAction(named: AppLocalization.string(.mapWaypointSetHereA11y, locale: locale)) {
                        let x = min(max(marker.x, 0), MinimapGeometry.regionSizeMetres)
                        let y = min(max(marker.y, 0), MinimapGeometry.regionSizeMetres)
                        teleportStore.setWaypointFromMapTap(x: x, y: y, z: marker.z)
                    }
                }
            }
        }
    }

    /// Computes whether `marker` clamps to the minimap edge at the
    /// current `zoom` span so the accessible marker list stays in
    /// sync with the canvas (§5.5, §10).
    private func isMarkerEdgeClamped(_ marker: MinimapMarker, snapshot: MinimapSnapshot) -> Bool {
        guard let selfPosition = snapshot.selfPosition else { return false }
        return MinimapGeometry.clampedPoint(
            offsetDx: marker.x - selfPosition.x,
            offsetDy: marker.y - selfPosition.y,
            spanMetres: zoom.spanMetres,
            canvasSize: 200
        ).clamped
    }

    /// Muted-avatar dots (§11, O353.8, G-U79-7 — proposed, claim
    /// decides): the shell proposes a `muted_dot` setting with
    /// hide/dim, default DIM. Until the claim decides, muted
    /// avatars render normally and this row shows the honest line.
    private var mutedLine: some View {
        Text(L10n.Shell.Minimap.mutedAvatarDotsArriveWith.key)
            .linkpointFont(.footnote)
            .foregroundStyle(.secondary)
    }
}

/// Label scrim for minimap text drawn over the map tile
/// (mirror cycles 725-726): opaque `overlayInk` on
/// `overlayScrimRGB` at the single-sourced label-scrim
/// alpha -- the exact
/// composite the palette derivation enforces AA against for
/// black and white tiles. Bare or translucent ink over an
/// arbitrary tile has no contrast guarantee, so every
/// tile-overlaid minimap label (region, YOU, range-ring,
/// edge distance, ping type) rides this scrim.
private extension View {
    func minimapOverlayLabelScrim(
        _ palette: MapCartographicPalette,
        theme: LinkpointTheme,
        reduceTransparency: Bool
    ) -> some View {
        padding(.horizontal, 4)
            .linkpointPadding(.vertical, .micro)
            .background(
                theme.scrimSurfaceColor(
                    palette.overlayScrimRGB,
                    opacity: MapCartographicPalette.labelScrimAlpha,
                    reduceTransparency: reduceTransparency
                )
            )
            .linkpointCornerClip(.small)
    }
}

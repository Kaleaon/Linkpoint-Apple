// WorldMapView.swift — Touch-first World Map, MapTabView mode switcher,
// and Landmarks, Destination Guide, and Teleport History map hub sections.
//
// Backed by `NavigationCoordinator`, `MapTileLoader`, `TeleportStore`,
// `CommerceInventoryStore`, and `MapSearchTeleportPolicy`. Respects 44 pt
// minimum tap targets, safe areas, Dynamic Type, VoiceOver labels, and
// foreground-only tile fetches.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Mode switch for the `.map` tab: World Map, Minimap, Landmarks,
/// Destination Guide, and Teleport History.
enum MapTabMode: String, CaseIterable, Identifiable {
    case worldMap = "World Map"
    case minimap = "Minimap"
    case landmarks = "Landmarks"
    case destinations = "Destinations"
    case history = "History"

    var id: String { rawValue }

    var titleKey: L10nKey {
        switch self {
        case .worldMap: return L10n.Shell.WorldMap.modeWorldMap
        case .minimap: return L10n.Shell.WorldMap.modeMinimap
        case .landmarks: return L10n.Shell.WorldMap.modeLandmarks
        case .destinations: return L10n.Shell.WorldMap.modeDestinations
        case .history: return L10n.Shell.WorldMap.modeHistory
        }
    }

    var systemImage: String {
        switch self {
        case .worldMap: return "map"
        case .minimap: return "location.north.circle"
        case .landmarks: return "mappin.and.ellipse"
        case .destinations: return "sparkles"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

/// Top-level `.map` tab surface hosting World Map, Minimap, Landmarks,
/// Destination Guide, and Teleport History behind a touch-friendly mode
/// switcher, plus a Search button opening the unified `GridSearchView`.
struct MapTabView: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var mode: MapTabMode = .worldMap
    @State private var showingSearch = false

    private var activeGridKey: String {
        let tileGrid = teleportStore.worldMapTileStore.currentGridKey
        return tileGrid.isEmpty ? lifecycleStore.lastGridKey : tileGrid
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(MapTabMode.allCases) { item in
                                modeButton(for: item)
                            }
                        }
                    }

                    Button {
                        showingSearch = true
                    } label: {
                        Label(L10n.Shell.WorldMap.search.key, systemImage: WorldHudSymbols.search)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.WorldMap.searchA11y.key)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)

                Divider()

                switch mode {
                case .worldMap:
                    WorldMapView(onOpenSearch: { showingSearch = true })
                case .minimap:
                    MinimapView(isStandaloneSheet: false)
                case .landmarks:
                    MapLandmarksSectionView()
                case .destinations:
                    MapDestinationGuideSectionView(gridKey: activeGridKey)
                case .history:
                    MapTeleportHistorySectionView()
                }
            }
            .linkpointScreenSurface()
            .linkpointFont(.body)
            .navigationTitle(mode.titleKey.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.Shell.Common.done.key) { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .sheet(isPresented: $showingSearch) {
                GridSearchView()
                    .linkpointScreenSurface()
            }
        }
        .teleportProgressOverlay()
    }

    @ViewBuilder
    private func modeButton(for item: MapTabMode) -> some View {
        let isSelected = mode == item
        let modeA11y = L10n.Shell.WorldMap.modeViewA11y.formatted(
            in: locale,
            values: ["mode": item.titleKey.localized(in: locale)]
        )
        if isSelected {
            Button {
                mode = item
            } label: {
                Label(item.titleKey.key, systemImage: item.systemImage)
                    .linkpointFont(.subheadline)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel(modeA11y)
            .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                mode = item
            } label: {
                Label(item.titleKey.key, systemImage: item.systemImage)
                    .linkpointFont(.subheadline)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(modeA11y)
        }
    }
}

/// Touch-first interactive World Map with pan, pinch-zoom, grid-aware
/// tiles (`MapTileLoader` + `waterColor` fallback), teleport history
/// Back/Forward buttons, and tap-to-inspect region card.
struct WorldMapView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale

    var onOpenSearch: () -> Void = {}

    @State private var dragStartViewport: WorldMapViewport?
    @State private var zoomStartTileSize: Float?
    @State private var slurlInput = ""

    /// Cartographic water fallback derived from the active theme's sky/scrim
    /// tokens so tile-unavailable grids remain readable across all palettes.
    private var waterRGB: LinkpointRGB {
        ColorContrast.blend(
            theme.extra.sky2,
            theme.scheme.scrim,
            fraction: theme.extra.isLight ? 0.55 : 0.35
        )
    }

    /// High-contrast ink over `waterRGB` (WCAG AA >= 4.5:1).
    private var mapOverlayInk: LinkpointRGB {
        ColorContrast.bestOnColor(
            container: waterRGB,
            preferred: theme.scheme.onSurface,
            alternate: theme.scheme.inverseOnSurface
        )
    }

    private var mapBadgeBackground: Color {
        theme.scheme.scrim.color.opacity(0.6)
    }

    private var mapBadgeForeground: Color {
        ColorContrast.bestOnColor(
            container: theme.scheme.scrim,
            preferred: theme.scheme.onSurface,
            alternate: theme.scheme.inverseOnSurface
        ).color
    }

    private var isGestureActive: Bool {
        dragStartViewport != nil || zoomStartTileSize != nil
    }

    private var parsedSlurl: SlurlDestination? {
        slurlInput.isEmpty ? nil : SlurlParser.parse(slurlInput)
    }

    var body: some View {
        VStack(spacing: 0) {
            controlsBar
            AccessibleDirectionalPanBar(
                accessibilityIdPrefix: "world_map_pan",
                resetTitle: "Center",
                resetSystemImage: "location.fill",
                resetAccessibilityLabel: "Center map on current region",
                onPan: { direction in
                    panWorldMap(direction)
                },
                onReset: {
                    navigation.centerWorldMapOnCurrentRegion()
                    return centeredRegionAnnouncement()
                }
            )
            .padding(.horizontal)
            .padding(.vertical, 4)
            mapCanvas
            if let selected = navigation.selectedMapTap {
                selectedRegionCard(selected)
            }
            quickSlurlBar
        }
        .onAppear {
            navigation.setMapOrRadarVisible(true)
            navigation.centerWorldMapOnCurrentRegion()
        }
        .onDisappear {
            navigation.setMapOrRadarVisible(false)
        }
        .onChange(of: scenePhase) { _, phase in
            navigation.setMapOrRadarVisible(phase == .active)
        }
    }

    private var controlsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    navigation.teleportBack()
                } label: {
                    Label(L10n.Shell.Docked.back.key, systemImage: "chevron.backward")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!navigation.canGoBack)
                .accessibilityLabel(L10n.Shell.WorldMap.teleportBackA11y.key)

                Button {
                    navigation.teleportForward()
                } label: {
                    Label(L10n.Shell.Docked.forward.key, systemImage: "chevron.forward")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!navigation.canGoForward)
                .accessibilityLabel(L10n.Shell.WorldMap.teleportForwardA11y.key)

                Button {
                    navigation.centerWorldMapOnCurrentRegion()
                } label: {
                    Label(L10n.Shell.WorldMap.center.key, systemImage: "location.fill")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.WorldMap.centerA11y.key)

                Button {
                    navigation.worldMapViewport = navigation.worldMapViewport.zoomBy(factor: 0.8)
                } label: {
                    Image(systemName: WorldHudSymbols.zoomOut)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.WorldMap.zoomOutA11y.key)

                Button {
                    navigation.worldMapViewport = navigation.worldMapViewport.zoomBy(factor: 1.25)
                } label: {
                    Image(systemName: WorldHudSymbols.zoomIn)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.WorldMap.zoomInA11y.key)

                Button {
                    onOpenSearch()
                } label: {
                    Label(L10n.Shell.WorldMap.directory.key, systemImage: "list.bullet.rectangle")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.WorldMap.directoryA11y.key)
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
    }

    private var mapCanvas: some View {
        _ = navigation.tileLoader.revision
        return GeometryReader { proxy in
            let width = Float(max(proxy.size.width, 1))
            let height = Float(max(proxy.size.height, 1))
            let viewport = navigation.worldMapViewport
            let visible = viewport.visibleGridBounds(width: width, height: height)
            let render = viewport.renderGridBounds(visible: visible)
            let tileSize = CGFloat(viewport.tileSize)

            ZStack {
                waterRGB.color
                tileGrid(viewport: viewport, render: render, tileSize: tileSize, width: width, height: height)
                selfPin(viewport: viewport, width: width, height: height)
                tapPin(viewport: viewport, width: width, height: height)
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        let base = dragStartViewport ?? navigation.worldMapViewport
                        if dragStartViewport == nil { dragStartViewport = base }
                        navigation.worldMapViewport = base.panByPoints(
                            panX: Float(value.translation.width),
                            panY: Float(value.translation.height)
                        )
                    }
                    .onEnded { _ in
                        dragStartViewport = nil
                        if !isGestureActive {
                            navigation.requestVisibleWorldMapTiles(width: width, height: height)
                        }
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { scale in
                        let startSize = zoomStartTileSize ?? navigation.worldMapViewport.tileSize
                        if zoomStartTileSize == nil { zoomStartTileSize = startSize }
                        var next = navigation.worldMapViewport
                        next.tileSize = min(
                            max(startSize * Float(scale), WorldMapViewport.minTileSize),
                            WorldMapViewport.maxTileSize
                        )
                        navigation.worldMapViewport = next
                    }
                    .onEnded { _ in
                        zoomStartTileSize = nil
                        if !isGestureActive {
                            navigation.requestVisibleWorldMapTiles(width: width, height: height)
                        }
                    }
            )
            .onTapGesture { point in
                navigation.handleWorldMapTap(
                    tapX: Float(point.x),
                    tapY: Float(point.y),
                    width: width,
                    height: height
                )
            }
            .onAppear {
                navigation.requestVisibleWorldMapTiles(width: width, height: height)
            }
            .onChange(of: navigation.worldMapViewport) { _, _ in
                if isGestureActive {
                    navigation.scheduleVisibleWorldMapTiles(width: width, height: height)
                } else {
                    navigation.requestVisibleWorldMapTiles(width: width, height: height)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(worldMapAccessibilitySummary)
            .accessibilityAction(named: "Pan North") {
                LinkpointAccessibilityAnnouncer.announcePolite(panWorldMap(.north))
            }
            .accessibilityAction(named: "Pan South") {
                LinkpointAccessibilityAnnouncer.announcePolite(panWorldMap(.south))
            }
            .accessibilityAction(named: "Pan East") {
                LinkpointAccessibilityAnnouncer.announcePolite(panWorldMap(.east))
            }
            .accessibilityAction(named: "Pan West") {
                LinkpointAccessibilityAnnouncer.announcePolite(panWorldMap(.west))
            }
            .accessibilityAction(named: "Center on current region") {
                navigation.centerWorldMapOnCurrentRegion()
                LinkpointAccessibilityAnnouncer.announcePolite(centeredRegionAnnouncement())
            }
            .accessibilityAction(named: "Inspect centered region") {
                navigation.handleWorldMapTap(
                    tapX: width / 2,
                    tapY: height / 2,
                    width: width,
                    height: height
                )
                LinkpointAccessibilityAnnouncer.announcePolite(selectedRegionAnnouncement())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func panWorldMap(_ direction: AccessiblePanDirection) -> String {
        let next = AccessibleControlsDefaults.worldMapPanViewport(
            navigation.worldMapViewport,
            direction: direction
        )
        navigation.worldMapViewport = next
        let gx = Int(floor(next.centerGridX))
        let gy = Int(floor(next.centerGridY))
        if let name = navigation.mapBlocks["\(gx),\(gy)"]?.name, !name.isEmpty {
            return "Panned \(direction.defaultTitle.lowercased()) to \(name), grid \(gx), \(gy)"
        }
        return "Panned \(direction.defaultTitle.lowercased()) to grid \(gx), \(gy)"
    }

    private func centeredRegionAnnouncement() -> String {
        if let region = teleportStore.minimapSnapshot?.regionName, !region.isEmpty {
            return "Centered map on \(region)"
        }
        return "Centered map on current region"
    }

    private func selectedRegionAnnouncement() -> String {
        guard let tap = navigation.selectedMapTap else {
            return "No region selected"
        }
        switch tap {
        case .onlineRegion(_, _, let localX, let localY, let name, _, _):
            return "Selected \(name) at \(Int(localX)), \(Int(localY))"
        case .offlineWater(let gx, let gy):
            return "Selected offline water at grid \(gx), \(gy)"
        }
    }

    @ViewBuilder
    private func tileGrid(viewport: WorldMapViewport, render: GridBounds,
                          tileSize: CGFloat, width: Float, height: Float) -> some View {
        ForEach(render.minX ... render.maxX, id: \.self) { gx in
            ForEach(render.minY ... render.maxY, id: \.self) { gy in
                tileCell(gx: gx, gy: gy, viewport: viewport,
                         tileSize: tileSize, width: width, height: height)
            }
        }
    }

    @ViewBuilder
    private func tileCell(gx: Int, gy: Int, viewport: WorldMapViewport,
                          tileSize: CGFloat, width: Float, height: Float) -> some View {
        let origin = viewport.gridToScreen(
            worldX: Float(gx), worldY: Float(gy + 1), width: width, height: height
        )
        let block = navigation.mapBlocks["\(gx),\(gy)"]
        ZStack(alignment: .bottomLeading) {
            #if canImport(UIKit)
                if let server = navigation.mapServerURL,
                   let uiImage = navigation.tileLoader.cachedImage(
                       x: gx, y: gy, mapServerURL: server, zoomLevel: 1
                   ) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: tileSize, height: tileSize)
                } else if block != nil {
                    theme.extra.info.color.opacity(0.35)
                } else {
                    waterRGB.color
                }
            #else
                waterRGB.color
            #endif

            if let block, !block.name.isEmpty {
                Text(block.name)
                    .linkpointFont(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(mapBadgeForeground)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(mapBadgeBackground, in: RoundedRectangle(cornerRadius: 4))
                    .padding(3)
            }
        }
        .frame(width: tileSize, height: tileSize)
        .overlay {
            Rectangle().stroke(mapOverlayInk.color.opacity(0.14), lineWidth: 0.5)
        }
        .position(
            x: CGFloat(origin.0) + tileSize / 2,
            y: CGFloat(origin.1) + tileSize / 2
        )
    }

    @ViewBuilder
    private func selfPin(viewport: WorldMapViewport, width: Float, height: Float) -> some View {
        if let snapshot = teleportStore.minimapSnapshot,
           snapshot.regionHandle != 0,
           let selfPos = snapshot.selfPosition {
            let grid = MinimapGeometry.regionGridXY(handle: snapshot.regionHandle)
            let pos = viewport.gridToScreen(
                worldX: Float(grid.x) + Float(selfPos.x / 256.0),
                worldY: Float(grid.y) + Float(selfPos.y / 256.0),
                width: width, height: height
            )
            let pinFill = ColorContrast.ensureMinContrast(
                fg: theme.extra.warn,
                bg: waterRGB,
                minRatio: ColorContrast.wcagAAChrome
            ).color
            Circle()
                .fill(pinFill)
                .frame(width: 12, height: 12)
                .overlay {
                    Circle().stroke(mapOverlayInk.color, lineWidth: 2)
                }
                .position(x: CGFloat(pos.0), y: CGFloat(pos.1))
                .accessibilityHidden(true)
        }
    }

    private func tapWorldPoint(_ tap: MapTapResult) -> (Float, Float) {
        switch tap {
        case .onlineRegion(let gx, let gy, let localX, let localY, _, _, _):
            return (Float(gx) + localX / 256.0, Float(gy) + localY / 256.0)
        case .offlineWater(let gx, let gy):
            return (Float(gx) + 0.5, Float(gy) + 0.5)
        }
    }

    @ViewBuilder
    private func tapPin(viewport: WorldMapViewport, width: Float, height: Float) -> some View {
        if let tap = navigation.selectedMapTap {
            let point = tapWorldPoint(tap)
            let pos = viewport.gridToScreen(
                worldX: point.0, worldY: point.1, width: width, height: height
            )
            let pinStroke = ColorContrast.ensureMinContrast(
                fg: theme.scheme.error,
                bg: waterRGB,
                minRatio: ColorContrast.wcagAAChrome
            ).color
            Circle()
                .stroke(pinStroke, lineWidth: 2.5)
                .frame(width: 18, height: 18)
                .position(x: CGFloat(pos.0), y: CGFloat(pos.1))
                .accessibilityHidden(true)
        }
    }

    private var worldMapAccessibilitySummary: String {
        var parts = [L10n.Shell.WorldMap.mapSummaryBase.localized(in: locale)]
        if let region = teleportStore.minimapSnapshot?.regionName {
            parts.append(
                L10n.Shell.WorldMap.mapSummaryRegion.formatted(in: locale, values: ["region": region])
            )
        }
        if let tap = navigation.selectedMapTap {
            switch tap {
            case .onlineRegion(_, _, let localX, let localY, let name, _, _):
                parts.append(
                    L10n.Shell.WorldMap.mapSummaryOnline.formatted(
                        in: locale,
                        values: [
                            "name": name,
                            "x": "\(Int(localX))",
                            "y": "\(Int(localY))",
                        ]
                    )
                )
            case .offlineWater(let gx, let gy):
                parts.append(
                    L10n.Shell.WorldMap.mapSummaryOffline.formatted(
                        in: locale,
                        values: ["x": "\(gx)", "y": "\(gy)"]
                    )
                )
            }
        }
        return parts.joined(separator: ". ")
    }

    private func selectedRegionCard(_ tap: MapTapResult) -> some View {
        let regionName: String
        let coordsText: String
        let rating: String?
        let agents: Int?
        let teleportTarget: TeleportTarget?
        switch tap {
        case .onlineRegion(let gx, let gy, let localX, let localY, let name, let access, let handle):
            regionName = name
            coordsText = "(\(Int(localX)), \(Int(localY)), 25)"
            rating = MapSearchTeleportPolicy.ratingName(access: access)
            agents = navigation.mapBlocks["\(gx),\(gy)"]?.agents
            teleportTarget = name.isEmpty
                ? TeleportTarget.regionHandle(
                    handle: handle, x: localX, y: localY, z: 25,
                    label: L10n.Shell.WorldMap.gridCoords.formatted(in: locale, values: ["x": "\(gx)", "y": "\(gy)"])
                )
                : TeleportTarget.namedRegion(
                    regionName: name, x: localX, y: localY, z: 25, gridHost: nil
                )
        case .offlineWater(let gx, let gy):
            regionName = L10n.Shell.WorldMap.gridCoords.formatted(in: locale, values: ["x": "\(gx)", "y": "\(gy)"])
            coordsText = L10n.Shell.WorldMap.offlineWater.localized(in: locale)
            rating = nil
            agents = nil
            teleportTarget = nil
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(regionName)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                    HStack(spacing: 8) {
                        Text(coordsText)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        if let rating {
                            Text(rating)
                                .linkpointFont(.caption)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.scheme.surfaceContainer.color, in: Capsule())
                        }
                        if let agents, agents > 0 {
                            Text(
                                L10n.Shell.WorldMap.agentsOnline.formatted(
                                    in: locale,
                                    values: ["count": "\(agents)"]
                                )
                            )
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Button(L10n.Shell.Docked.teleport.key) {
                    if let teleportTarget {
                        navigation.teleport(to: teleportTarget)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .frame(minHeight: 44)
                .disabled(teleportTarget == nil)
                .accessibilityLabel(
                    L10n.Shell.Docked.teleportToNameA11y.formatted(in: locale, values: ["name": regionName])
                )
            }
            if let notice = navigation.lastNavigationNotice, !notice.isEmpty {
                Text(notice)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(theme.scheme.surfaceContainerHigh.color)
        .overlay(alignment: .top) {
            Divider()
                .background(theme.scheme.outlineVariant.color)
        }
    }

    private var quickSlurlBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            AccessibleLabeledField(L10n.Shell.WorldMap.slurlA11y.key) {
                TextField(L10n.Shell.WorldMap.slurlPlaceholder.key, text: $slurlInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 8))
            }
            Button(L10n.Shell.WorldMap.go.key) {
                if let dest = parsedSlurl {
                    navigation.teleportToSlurl(dest)
                }
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 44)
            .disabled(parsedSlurl == nil)
            .accessibilityLabel(L10n.Shell.Docked.teleportToDestinationA11y.key)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }
}

// MARK: - Map Hub Sections (Landmarks, Destination Guide, Teleport History)

/// Landmarks browser and one-tap landmark creation inside `MapTabView`,
/// backed by `CommerceInventoryStore` without altering `TextModeView` or
/// `InventoryView` landmark workflows.
struct MapLandmarksSectionView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(\.locale) private var locale

    @State private var landmarkName = ""
    @State private var landmarkDescription = ""
    @State private var statusMessage: String?

    private var landmarks: [TextModeLandmark] {
        commerceInventoryStore.landmarks()
    }

    private var defaultLandmarkName: String {
        switch lifecycleStore.state {
        case .connected(let session):
            if let region = session.regionName, !region.isEmpty {
                return region
            }
        case .disconnected(let disconnected):
            if let region = disconnected.session.regionName, !region.isEmpty {
                return region
            }
        default:
            break
        }
        if case .onlineRegion(_, _, _, _, let regionName, _, _) = navigation.selectedMapTap,
           !regionName.isEmpty {
            return regionName
        }
        return L10n.Shell.WorldMap.currentLocation.localized(in: locale)
    }

    var body: some View {
        List {
            Section(L10n.Shell.WorldMap.createLandmarkHere.key) {
                AccessibleLabeledTextField(
                    L10n.Shell.WorldMap.landmarkNameA11y.localized(in: locale),
                    text: $landmarkName,
                    prompt: L10n.Shell.WorldMap.landmarkNamePlaceholder.formatted(
                        in: locale,
                        values: ["name": defaultLandmarkName]
                    )
                )

                AccessibleLabeledTextField(
                    L10n.Shell.WorldMap.landmarkDescriptionA11y.key,
                    text: $landmarkDescription,
                    prompt: L10n.Shell.WorldMap.descriptionOptional.key
                )

                Button {
                    let trimmedName = landmarkName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let targetName = trimmedName.isEmpty ? defaultLandmarkName : trimmedName
                    let trimmedDesc = landmarkDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                    let created = commerceInventoryStore.createLandmark(
                        name: targetName,
                        description: trimmedDesc
                    )
                    if created {
                        statusMessage = L10n.Shell.WorldMap.createdLandmark.formatted(
                            in: locale,
                            values: ["name": targetName]
                        )
                        landmarkName = ""
                        landmarkDescription = ""
                    } else {
                        statusMessage = L10n.Shell.WorldMap.createLandmarkFailed.localized(in: locale)
                    }
                } label: {
                    Label(L10n.Shell.WorldMap.createLandmarkHere.key, systemImage: "mappin.and.ellipse")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(L10n.Shell.WorldMap.createLandmarkA11y.key)

                if let statusMessage {
                    Text(statusMessage)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L10n.Shell.WorldMap.savedLandmarksCount.formatted(in: locale, values: ["count": "\(landmarks.count)"])) {
                if landmarks.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.Shell.WorldMap.noLandmarksSaved.key)
                            .linkpointFont(.headline)
                        Text(L10n.Shell.WorldMap.noLandmarksHint.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    ForEach(landmarks) { landmark in
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            Text(landmark.name)
                                .linkpointFont(.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button(L10n.Shell.Docked.teleport.key) {
                                commerceInventoryStore.teleportToLandmark(id: landmark.id)
                            }
                            .buttonStyle(.borderedProminent)
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel(
                                L10n.Shell.Docked.teleportToLandmarkA11y.formatted(
                                    in: locale,
                                    values: ["name": landmark.name]
                                )
                            )
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .linkpointFormSurface()
    }
}

/// Region-health badge for destination rows (G-692
/// catch-up): icon + catalog label, never colour alone.
/// Unknown health renders nothing — absence of held
/// data proves nothing and must not clutter every row
/// with a guessed verdict.
struct TeleportRegionHealthBadge: View {
    let health: TeleportRegionHealth

    private var labelKey: L10nKey {
        switch health {
        case .online: return L10n.Teleport.regionHealthOnline
        case .full: return L10n.Teleport.regionHealthFull
        case .offline: return L10n.Teleport.regionHealthOffline
        case .unknown: return L10n.Teleport.regionHealthUnknown
        }
    }

    private var tint: Color {
        switch health {
        case .online: return .green
        case .full: return .orange
        case .offline: return .red
        case .unknown: return .secondary
        }
    }

    var body: some View {
        if health.showsDestinationBadge {
            Label(labelKey.key, systemImage: health.badgeIconName)
                .linkpointFont(.caption2)
                .foregroundStyle(tint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
                .accessibilityIdentifier("teleport-region-health-badge")
        }
    }
}

/// Grid-aware Destination Guide inside `MapTabView`.
/// Second Life destinations are fetched live on Second Life grids (`agni`/`aditi`)
/// with an automatic offline fallback to `DestinationGuideCatalog.secondLifeCuratedDestinations`;
/// OpenSim, Local Region, and custom grids show an honest empty state and never
/// emit hardcoded Second Life URLs.
struct MapDestinationGuideSectionView: View {
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.locale) private var locale

    let gridKey: String
    var customCatalog: [DestinationGuideItem] = []
    var service: DestinationGuideService = .shared

    @State private var selectedCategory: String = "All"
    @State private var searchQuery: String = ""
    @State private var loadedDestinations: [DestinationGuideItem] = []
    @State private var isLoading: Bool = false
    @State private var isOfflineFallback: Bool = false
    @State private var hasLoadedOnce: Bool = false

    private var isSupported: Bool {
        DestinationGuideCatalog.isSupported(gridKey: gridKey, customCatalog: customCatalog)
    }

    private var reloadTaskID: String {
        let customIDs = customCatalog.map(\.id).joined(separator: ",")
        return "\(gridKey.lowercased())|\(customIDs)"
    }

    private var categories: [String] {
        ["All"] + DestinationGuideCatalog.categories(in: loadedDestinations)
    }

    private var filteredDestinations: [DestinationGuideItem] {
        DestinationGuideCatalog.filter(
            loadedDestinations,
            category: selectedCategory,
            query: searchQuery
        )
    }

    var body: some View {
        Group {
            if !isSupported {
                unavailableView
            } else if isLoading, !hasLoadedOnce {
                AccessibleLoadingStateView(
                    L10n.Shell.WorldMap.destinationGuideLoading.localized(in: locale)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loadedDestinations.isEmpty {
                unavailableView
            } else {
                guideContentView
            }
        }
        .task(id: reloadTaskID) {
            selectedCategory = "All"
            searchQuery = ""
            await loadDestinations(forceRefresh: false)
        }
    }

    private var unavailableView: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .linkpointFont(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.Shell.WorldMap.destinationGuideUnavailableTitle.key)
                .linkpointFont(.headline)
                .linkpointHeading(.h2)
            Text(L10n.Shell.WorldMap.destinationGuideUnavailableDetail.key)
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .accessibilityElement(children: .combine)
    }

    private var guideContentView: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 6)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(categories, id: \.self) { category in
                        categoryChip(category)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }

            if isOfflineFallback {
                offlineFallbackBanner
            }

            Divider()

            List {
                if filteredDestinations.isEmpty {
                    Text(L10n.Shell.WorldMap.destinationGuideNoMatches.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                } else {
                    ForEach(filteredDestinations) { destination in
                        destinationRow(destination)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .linkpointFormSurface()
            .refreshable {
                await loadDestinations(forceRefresh: true)
            }
        }
    }

    private var searchBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            AccessibleLabeledField(L10n.Shell.WorldMap.search.key) {
                TextField(
                    L10n.Shell.WorldMap.destinationGuideSearchPlaceholder.key,
                    text: $searchQuery
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            }

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Common.clear.key)
            }
        }
    }

    private var offlineFallbackBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L10n.Shell.WorldMap.destinationGuideOfflineBanner.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.4))
        .accessibilityElement(children: .combine)
    }

    private func destinationRow(_ destination: DestinationGuideItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                destinationThumbnail(destination.thumbnailURL)

                VStack(alignment: .leading, spacing: 4) {
                    Text(destination.name)
                        .linkpointFont(.headline)
                    HStack(spacing: 6) {
                        Text(destination.category)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        if let traffic = destination.trafficCount {
                            Label(
                                L10n.Shell.WorldMap.destinationGuideTraffic.formatted(
                                    in: locale,
                                    values: ["count": String(traffic)]
                                ),
                                systemImage: "person.2"
                            )
                            .linkpointFont(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Text(destination.maturity)
                    .linkpointFont(.caption2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }

            if !destination.summary.isEmpty {
                Text(destination.summary)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack {
                if let parsed = destination.parsedDestination {
                    TeleportRegionHealthBadge(
                        health: teleportStore.regionHealth(
                            forRegion: parsed.region
                        )
                    )
                }
                Spacer()
                Button(L10n.Shell.Docked.teleport.key) {
                    if let parsed = destination.parsedDestination {
                        navigation.teleportToSlurl(parsed)
                    }
                }
                .buttonStyle(.borderedProminent)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(destination.parsedDestination == nil)
                .accessibilityLabel(
                    L10n.Shell.Docked.teleportToNameA11y.formatted(
                        in: locale,
                        values: ["name": destination.name]
                    )
                )
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func destinationThumbnail(_ url: URL?) -> some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case let .success(image):
                    image
                        .resizable()
                        .scaledToFill()
                case .empty, .failure:
                    thumbnailPlaceholder
                @unknown default:
                    thumbnailPlaceholder
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
        } else {
            thumbnailPlaceholder
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
        }
    }

    private var thumbnailPlaceholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(.quaternary)
            Image(systemName: "sparkles")
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    @MainActor
    private func loadDestinations(forceRefresh: Bool) async {
        guard isSupported else {
            loadedDestinations = []
            isOfflineFallback = false
            isLoading = false
            hasLoadedOnce = true
            return
        }
        if !forceRefresh {
            isLoading = true
        }
        let result = await service.fetchDestinations(
            forGridKey: gridKey,
            customCatalog: customCatalog,
            forceRefresh: forceRefresh
        )
        guard !Task.isCancelled else { return }
        loadedDestinations = result.items
        isOfflineFallback = result.isOfflineFallback
        if selectedCategory != "All",
           !result.categories.contains(selectedCategory) {
            selectedCategory = "All"
        }
        isLoading = false
        hasLoadedOnce = true
    }

    @ViewBuilder
    private func categoryChip(_ category: String) -> some View {
        let displayTitle = category == "All"
            ? L10n.Shell.WorldMap.categoryAll.localized(in: locale)
            : category
        let chipA11y = L10n.Shell.WorldMap.categoryA11y.formatted(
            in: locale,
            values: ["category": displayTitle]
        )
        if selectedCategory == category {
            Button(displayTitle) {
                selectedCategory = category
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 44)
            .accessibilityLabel(chipA11y)
            .accessibilityAddTraits(.isSelected)
        } else {
            Button(displayTitle) {
                selectedCategory = category
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
            .accessibilityLabel(chipA11y)
        }
    }
}

/// Browsable Teleport History inside `MapTabView`, backed by
/// `NavigationCoordinator.teleportHistory` Back/Forward controls and stacks so
/// residents can revisit any recently visited location in one tap.
struct MapTeleportHistorySectionView: View {
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.locale) private var locale

    private var historyEntries: [TeleportHistoryEntry] {
        Array(navigation.teleportHistory.backStack.reversed())
            + navigation.teleportHistory.forwardStack
    }

    var body: some View {
        List {
            Section(L10n.Shell.WorldMap.quickNavigation.key) {
                HStack(spacing: 12) {
                    Button {
                        navigation.teleportBack()
                    } label: {
                        Label(L10n.Shell.Docked.back.key, systemImage: "chevron.backward")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!navigation.teleportHistory.canGoBack)
                    .accessibilityLabel(L10n.Shell.WorldMap.teleportBackShortA11y.key)

                    Button {
                        navigation.teleportForward()
                    } label: {
                        Label(L10n.Shell.Docked.forward.key, systemImage: "chevron.forward")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!navigation.teleportHistory.canGoForward)
                    .accessibilityLabel(L10n.Shell.WorldMap.teleportForwardShortA11y.key)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }

            Section(L10n.Shell.WorldMap.visitedLocations.key) {
                if !historyEntries.isEmpty {
                    ForEach(Array(historyEntries.enumerated()), id: \.offset) { _, entry in
                        // One health verdict per row, shared by
                        // the visual badge and the VoiceOver
                        // label so they can never disagree
                        // (mirror cycle 713 exactly-once).
                        let health = teleportStore.regionHealth(
                            forRegionHandle: entry.regionHandle,
                            regionName: entry.regionName
                        )
                        Button {
                            if entry.regionHandle != 0 {
                                navigation.teleport(to: .regionHandle(
                                    handle: UInt64(bitPattern: entry.regionHandle),
                                    x: entry.x,
                                    y: entry.y,
                                    z: entry.z,
                                    label: entry.regionName
                                ))
                            } else {
                                navigation.teleport(to: .namedRegion(
                                    regionName: entry.regionName,
                                    x: entry.x,
                                    y: entry.y,
                                    z: entry.z
                                ))
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.regionName)
                                        .linkpointFont(.headline)
                                        .foregroundStyle(.primary)
                                    Text("(\(Int(entry.x)), \(Int(entry.y)), \(Int(entry.z)))")
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                TeleportRegionHealthBadge(
                                    health: health
                                )
                                .accessibilityHidden(true)
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityLabel(
                            health.historyRowAccessibilityLabel(
                                base: L10n.Shell.WorldMap
                                    .teleportToRegionCoordsA11y
                                    .formatted(
                                        in: locale,
                                        values: [
                                            "region": entry.regionName,
                                            "x": "\(Int(entry.x))",
                                            "y": "\(Int(entry.y))",
                                            "z": "\(Int(entry.z))",
                                        ]
                                    ),
                                healthLabel: L10nKey(
                                    rawValue: health.badgeLabelKey
                                ).localized(in: locale)
                            )
                        )
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.Shell.WorldMap.noTeleportHistory.key)
                            .linkpointFont(.headline)
                        Text(L10n.Shell.WorldMap.noTeleportHistoryHint.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .listStyle(.insetGrouped)
        .linkpointFormSurface()
    }
}

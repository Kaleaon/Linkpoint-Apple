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
    @Environment(\.locale) private var locale
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss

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
                        Label(
                            AppLocalization.string(.commonSearch, locale: locale),
                            systemImage: WorldHudSymbols.search
                        )
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(AppLocalization.string(.mapWorldSearchA11y, locale: locale))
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
            .navigationTitle(mode.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLocalization.string(.commonDone, locale: locale)) { dismiss() }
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
        if isSelected {
            Button {
                mode = item
            } label: {
                Label(item.rawValue, systemImage: item.systemImage)
                    .linkpointFont(.subheadline)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel(
                AppLocalization.string(
                    .mapWorldViewTabA11y,
                    locale: locale,
                    placeholders: ["name": item.rawValue]
                )
            )
            .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                mode = item
            } label: {
                Label(item.rawValue, systemImage: item.systemImage)
                    .linkpointFont(.subheadline)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(
                AppLocalization.string(
                    .mapWorldViewTabA11y,
                    locale: locale,
                    placeholders: ["name": item.rawValue]
                )
            )
        }
    }
}

/// Touch-first interactive World Map with pan, pinch-zoom, grid-aware
/// tiles (`MapTileLoader` + `waterColor` fallback), teleport history
/// Back/Forward buttons, and tap-to-inspect region card.
struct WorldMapView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(TeleportStore.self) private var teleportStore
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.scenePhase) private var scenePhase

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
                    Label(
                        AppLocalization.string(.commonBack, locale: locale),
                        systemImage: "chevron.backward"
                    )
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!navigation.canGoBack)
                .accessibilityLabel(AppLocalization.string(.mapWorldTeleportBackA11y, locale: locale))

                Button {
                    navigation.teleportForward()
                } label: {
                    Label(
                        AppLocalization.string(.commonForward, locale: locale),
                        systemImage: "chevron.forward"
                    )
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!navigation.canGoForward)
                .accessibilityLabel(AppLocalization.string(.mapWorldTeleportForwardA11y, locale: locale))

                Button {
                    navigation.centerWorldMapOnCurrentRegion()
                } label: {
                    Label(
                        AppLocalization.string(.commonCenter, locale: locale),
                        systemImage: "location.fill"
                    )
                    .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(AppLocalization.string(.mapWorldCenterA11y, locale: locale))

                Button {
                    navigation.worldMapViewport = navigation.worldMapViewport.zoomBy(factor: 0.8)
                } label: {
                    Image(systemName: WorldHudSymbols.zoomOut)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(AppLocalization.string(.mapWorldZoomOutA11y, locale: locale))

                Button {
                    navigation.worldMapViewport = navigation.worldMapViewport.zoomBy(factor: 1.25)
                } label: {
                    Image(systemName: WorldHudSymbols.zoomIn)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(AppLocalization.string(.mapWorldZoomInA11y, locale: locale))

                Button {
                    onOpenSearch()
                } label: {
                    Label(
                        AppLocalization.string(.commonDirectory, locale: locale),
                        systemImage: "list.bullet.rectangle"
                    )
                    .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(AppLocalization.string(.mapWorldOpenDirectoryA11y, locale: locale))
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
        var parts = ["World map"]
        if let region = teleportStore.minimapSnapshot?.regionName {
            parts.append("current region \(region)")
        }
        if let tap = navigation.selectedMapTap {
            switch tap {
            case .onlineRegion(_, _, let localX, let localY, let name, _, _):
                parts.append("selected \(name) at \(Int(localX)), \(Int(localY))")
            case .offlineWater(let gx, let gy):
                parts.append("selected offline water at grid \(gx), \(gy)")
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
                    label: "Grid (\(gx), \(gy))"
                )
                : TeleportTarget.namedRegion(
                    regionName: name, x: localX, y: localY, z: 25, gridHost: nil
                )
        case .offlineWater(let gx, let gy):
            regionName = "Grid (\(gx), \(gy))"
            coordsText = "Offline / water"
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
                                AppLocalization.string(
                                    .mapRegionAgentsOnline,
                                    locale: locale,
                                    placeholders: ["count": "\(agents)"]
                                )
                            )
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Button(AppLocalization.string(.screenTeleport, locale: locale)) {
                    if let teleportTarget {
                        navigation.teleport(to: teleportTarget)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .frame(minHeight: 44)
                .disabled(teleportTarget == nil)
                .accessibilityLabel(
                    AppLocalization.string(
                        .mapTeleportToA11y,
                        locale: locale,
                        placeholders: ["destination": regionName]
                    )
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
            AccessibleLabeledField(AppLocalization.string(.mapWorldDestinationA11y, locale: locale)) {
                TextField(
                    AppLocalization.string(.mapWorldDestinationPlaceholder, locale: locale),
                    text: $slurlInput
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(theme.scheme.surfaceContainer.color, in: RoundedRectangle(cornerRadius: 8))
            }
            Button(AppLocalization.string(.shellCommonGo, locale: locale)) {
                if let dest = parsedSlurl {
                    navigation.teleportToSlurl(dest)
                }
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 44)
            .disabled(parsedSlurl == nil)
            .accessibilityLabel(AppLocalization.string(.mapWorldGoA11y, locale: locale))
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
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @EnvironmentObject private var navigation: NavigationCoordinator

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
        return "Current Location"
    }

    var body: some View {
        List {
            Section(AppLocalization.string(.mapLandmarksCreateHere, locale: locale)) {
                AccessibleLabeledTextField(
                    AppLocalization.string(.shellTextModeLandmarkName, locale: locale),
                    text: $landmarkName,
                    prompt: AppLocalization.string(
                        .mapLandmarksNameDefaultPlaceholder,
                        locale: locale,
                        placeholders: ["name": defaultLandmarkName]
                    )
                )

                AccessibleLabeledTextField(
                    AppLocalization.string(.mapLandmarksDescriptionA11y, locale: locale),
                    text: $landmarkDescription,
                    prompt: AppLocalization.string(.shellTextModeDescriptionOptional, locale: locale)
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
                        statusMessage = "Created landmark \"\(targetName)\"."
                        landmarkName = ""
                        landmarkDescription = ""
                    } else {
                        statusMessage = "Unable to create landmark right now. Connect to a region first."
                    }
                } label: {
                    Label(
                        AppLocalization.string(.mapLandmarksCreateHere, locale: locale),
                        systemImage: "mappin.and.ellipse"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(AppLocalization.string(.mapLandmarksCreateA11y, locale: locale))

                if let statusMessage {
                    Text(statusMessage)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(
                AppLocalization.string(
                    .mapLandmarksSavedSection,
                    locale: locale,
                    placeholders: ["count": "\(landmarks.count)"]
                )
            ) {
                if landmarks.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(AppLocalization.string(.mapLandmarksEmpty, locale: locale))
                            .linkpointFont(.headline)
                        Text(AppLocalization.string(.mapLandmarksEmptyHint, locale: locale))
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
                            Button(AppLocalization.string(.screenTeleport, locale: locale)) {
                                commerceInventoryStore.teleportToLandmark(id: landmark.id)
                            }
                            .buttonStyle(.borderedProminent)
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel(
                                AppLocalization.string(
                                    .mapLandmarksTeleportA11y,
                                    locale: locale,
                                    placeholders: ["name": landmark.name]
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

/// Grid-aware Destination Guide inside `MapTabView`.
/// Second Life destinations are shown only on Second Life grids (`agni`/`aditi`);
/// OpenSim, Local Region, and custom grids show an honest empty state and never
/// emit hardcoded Second Life URLs.
struct MapDestinationGuideSectionView: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var navigation: NavigationCoordinator

    let gridKey: String
    var customCatalog: [DestinationGuideItem] = []

    @State private var selectedCategory: String = "All"

    private var isSupported: Bool {
        DestinationGuideCatalog.isSupported(gridKey: gridKey, customCatalog: customCatalog)
    }

    private var allDestinations: [DestinationGuideItem] {
        DestinationGuideCatalog.destinations(forGridKey: gridKey, customCatalog: customCatalog)
    }

    private var categories: [String] {
        ["All"] + DestinationGuideCatalog.categories(forGridKey: gridKey, customCatalog: customCatalog)
    }

    private var filteredDestinations: [DestinationGuideItem] {
        guard selectedCategory != "All" else { return allDestinations }
        return allDestinations.filter { $0.category == selectedCategory }
    }

    var body: some View {
        if !isSupported || allDestinations.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .linkpointFont(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(AppLocalization.string(.mapGuideUnavailableTitle, locale: locale))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h2)
                Text(AppLocalization.string(.mapGuideUnavailableBody, locale: locale))
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
            .accessibilityElement(children: .combine)
        } else {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories, id: \.self) { category in
                            categoryChip(category)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                Divider()

                List(filteredDestinations) { destination in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(destination.name)
                                    .linkpointFont(.headline)
                                Text(destination.category)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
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
                            Spacer()
                            Button(AppLocalization.string(.screenTeleport, locale: locale)) {
                                if let parsed = destination.parsedDestination {
                                    navigation.teleportToSlurl(parsed)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .frame(minWidth: 44, minHeight: 44)
                            .disabled(destination.parsedDestination == nil)
                            .accessibilityLabel(
                                AppLocalization.string(
                                    .mapTeleportToA11y,
                                    locale: locale,
                                    placeholders: ["destination": destination.name]
                                )
                            )
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.insetGrouped)
                .linkpointFormSurface()
            }
        }
    }

    @ViewBuilder
    private func categoryChip(_ category: String) -> some View {
        if selectedCategory == category {
            Button(category) {
                selectedCategory = category
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 44)
            .accessibilityLabel(
                AppLocalization.string(
                    .mapGuideCategoryA11y,
                    locale: locale,
                    placeholders: ["name": category]
                )
            )
            .accessibilityAddTraits(.isSelected)
        } else {
            Button(category) {
                selectedCategory = category
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
            .accessibilityLabel(
                AppLocalization.string(
                    .mapGuideCategoryA11y,
                    locale: locale,
                    placeholders: ["name": category]
                )
            )
        }
    }
}

/// Browsable Teleport History inside `MapTabView`, backed by
/// `NavigationCoordinator.teleportHistory` Back/Forward controls and stacks so
/// residents can revisit any recently visited location in one tap.
struct MapTeleportHistorySectionView: View {
    @Environment(\.locale) private var locale
    @EnvironmentObject private var navigation: NavigationCoordinator

    private var historyEntries: [TeleportHistoryEntry] {
        Array(navigation.teleportHistory.backStack.reversed())
            + navigation.teleportHistory.forwardStack
    }

    var body: some View {
        List {
            Section(AppLocalization.string(.mapHistoryQuickNav, locale: locale)) {
                HStack(spacing: 12) {
                    Button {
                        navigation.teleportBack()
                    } label: {
                        Label(
                            AppLocalization.string(.commonBack, locale: locale),
                            systemImage: "chevron.backward"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!navigation.teleportHistory.canGoBack)
                    .accessibilityLabel(AppLocalization.string(.mapHistoryTeleportBackA11y, locale: locale))

                    Button {
                        navigation.teleportForward()
                    } label: {
                        Label(
                            AppLocalization.string(.commonForward, locale: locale),
                            systemImage: "chevron.forward"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!navigation.teleportHistory.canGoForward)
                    .accessibilityLabel(AppLocalization.string(.mapHistoryTeleportForwardA11y, locale: locale))
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }

            Section(AppLocalization.string(.mapHistoryVisitedSection, locale: locale)) {
                if !historyEntries.isEmpty {
                    ForEach(Array(historyEntries.enumerated()), id: \.offset) { _, entry in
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
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityLabel(
                            AppLocalization.string(
                                .mapTeleportToA11y,
                                locale: locale,
                                placeholders: [
                                    "destination": "\(entry.regionName) (\(Int(entry.x)), \(Int(entry.y)), \(Int(entry.z)))",
                                ]
                            )
                        )
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(AppLocalization.string(.mapHistoryEmpty, locale: locale))
                            .linkpointFont(.headline)
                        Text(AppLocalization.string(.mapHistoryEmptyHint, locale: locale))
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

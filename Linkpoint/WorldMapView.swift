// WorldMapView.swift — Interactive multi-region world map with mode toggle to MinimapView,
// grid-aware async tile loading (MapTileLRUCache), procedural terrain/water fallbacks,
// WorldMapViewport pan/zoom/tap resolution, and Grid Search toolbar integration.

import SwiftUI
import UIKit

/// Display mode for the Map tab / Map panel.
enum WorldMapDisplayMode: String, CaseIterable, Identifiable {
    case worldMap
    case minimap

    var id: String { rawValue }

    var title: String {
        switch self {
        case .worldMap: return "World Map"
        case .minimap: return "Minimap"
        }
    }
}

/// Interactive multi-region world map view with a toggle to `MinimapView`.
struct WorldMapView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var displayMode: WorldMapDisplayMode = .worldMap
    @State private var viewport = WorldMapViewport(
        centerGridX: 1000.5,
        centerGridY: 1000.5,
        tileSize: WorldMapViewport.defaultTileSize
    )
    @State private var didCenterOnRegion = false
    @State private var dragStartViewport: WorldMapViewport?
    @State private var zoomStartViewport: WorldMapViewport?
    @State private var selectedTap: MapTapResult?
    @State private var loadedTiles: [String: UIImage] = [:]
    @State private var terrainFallbackTiles: [String: UIImage] = [:]
    @State private var showingGridSearch = false

    /// Current region grid coordinates derived from the session's region handle.
    private var currentGridXY: (x: Int, y: Int) {
        let handle = bridge.minimapSnapshot?.regionHandle ?? 0
        guard handle != 0 else { return (1000, 1000) }
        return MinimapGeometry.regionGridXY(handle: handle)
    }

    private var currentRegionName: String? {
        bridge.minimapSnapshot?.regionName
    }

    private var currentRegionAccess: Int? {
        let grid = currentGridXY
        return bridge.worldMapBlocks["\(grid.x),\(grid.y)"]?.access ?? 13
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                modePickerBar
                if displayMode == .minimap {
                    MinimapView(embedded: true)
                } else {
                    worldMapContent
                }
            }
            .background(theme.scheme.background.color)
            .navigationTitle(displayMode == .worldMap ? "World Map" : "Minimap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingGridSearch = true
                    } label: {
                        Label("Grid Search", systemImage: "magnifyingglass")
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Open Grid Search")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .sheet(isPresented: $showingGridSearch) {
                GridSearchView()
                    .environmentObject(bridge)
            }
            .onAppear {
                bridge.refreshMinimap()
                centerOnCurrentRegionIfNeeded()
            }
        }
    }

    // MARK: - Mode toggle

    private var modePickerBar: some View {
        Picker("Map Mode", selection: $displayMode) {
            ForEach(WorldMapDisplayMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .accessibilityLabel("Map view mode: World Map or Minimap")
    }

    // MARK: - World map canvas & controls

    private var worldMapContent: some View {
        VStack(spacing: 0) {
            if !bridge.isSessionConnected {
                VStack(spacing: 12) {
                    Text("Not connected")
                        .font(.headline)
                    Text("Connect to a Second Life or OpenSim grid to browse adjacent regions and teleport.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { proxy in
                    let width = max(1, Float(proxy.size.width))
                    let height = max(1, Float(proxy.size.height))
                    let visibleBounds = viewport.visibleGridBounds(width: width, height: height, paddingTiles: 1)
                    let renderBounds = viewport.renderGridBounds(visible: visibleBounds)
                    let grid = currentGridXY

                    ZStack(alignment: .bottomTrailing) {
                        mapCanvas(
                            width: proxy.size.width,
                            height: proxy.size.height,
                            renderBounds: renderBounds,
                            currentGrid: grid
                        )
                        .gesture(panGesture)
                        .simultaneousGesture(magnificationGesture)
                        .onTapGesture { location in
                            let resolved = viewport.resolveTap(
                                tapX: Float(location.x),
                                tapY: Float(location.y),
                                width: width,
                                height: height,
                                blocks: bridge.worldMapBlocks,
                                currentGridX: grid.x,
                                currentGridY: grid.y,
                                currentRegionName: currentRegionName,
                                currentAccess: currentRegionAccess
                            )
                            selectedTap = resolved
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            WorldMapAccessibility.canvasSummary(
                                currentRegionName: currentRegionName,
                                visibleOnlineRegionCount: countVisibleOnlineRegions(
                                    bounds: renderBounds,
                                    currentGrid: grid
                                ),
                                selectedRegion: selectedTap
                            )
                        )
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment:
                                viewport = viewport.zoomBy(factor: 1.25)
                            case .decrement:
                                viewport = viewport.zoomBy(factor: 0.8)
                            @unknown default:
                                break
                            }
                        }

                        mapOverlayControls
                            .padding(12)
                    }
                    .clipped()
                    .task(id: "\(renderBounds.minX),\(renderBounds.maxX),\(renderBounds.minY),\(renderBounds.maxY),\(Int(viewport.tileSize))") {
                        bridge.requestMapBlocks(bounds: visibleBounds)
                        await fetchVisibleTiles(bounds: renderBounds, currentGrid: grid)
                    }
                }

                if let selectedTap {
                    regionActionBar(for: selectedTap)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    mapFooterBar
                }
            }
        }
    }

    private func mapCanvas(
        width: CGFloat,
        height: CGFloat,
        renderBounds: GridBounds,
        currentGrid: (x: Int, y: Int)
    ) -> some View {
        let tileSize = CGFloat(viewport.tileSize)
        let wFloat = Float(width)
        let hFloat = Float(height)
        let waterColor = colorFromARGB(MapSearchTeleportPolicy.waterColor)

        return ZStack {
            Rectangle()
                .fill(waterColor)

            ForEach(renderBounds.minY...renderBounds.maxY, id: \.self) { gy in
                ForEach(renderBounds.minX...renderBounds.maxX, id: \.self) { gx in
                    let blockKey = "\(gx),\(gy)"
                    let block = bridge.worldMapBlocks[blockKey]
                    let isCurrent = gx == currentGrid.x && gy == currentGrid.y
                    let isOnline = isCurrent || MapSearchTeleportPolicy.isBlockOnline(block)
                    let center = viewport.gridToScreen(
                        worldX: Float(gx) + 0.5,
                        worldY: Float(gy) + 0.5,
                        width: wFloat,
                        height: hFloat
                    )
                    let tileCacheKey = WorldMapTileKey(x: gx, y: gy, zoomLevel: 1).cacheKey

                    tileCell(
                        gx: gx,
                        gy: gy,
                        block: block,
                        isCurrent: isCurrent,
                        isOnline: isOnline,
                        image: loadedTiles[tileCacheKey] ?? terrainFallbackTiles[tileCacheKey],
                        tileSize: tileSize
                    )
                    .position(x: CGFloat(center.0), y: CGFloat(center.1))
                }
            }

            if let selectedTap, case .onlineRegion(let gx, let gy, let lx, let ly, _, _, _) = selectedTap {
                let pinPos = viewport.gridToScreen(
                    worldX: Float(gx) + (lx / 256.0),
                    worldY: Float(gy) + (ly / 256.0),
                    width: wFloat,
                    height: hFloat
                )
                Image(systemName: "mappin.circle.fill")
                    .font(.title2)
                    .foregroundStyle(theme.scheme.primary.color)
                    .background(Circle().fill(Color.white).padding(3))
                    .position(x: CGFloat(pinPos.0), y: CGFloat(pinPos.1))
                    .accessibilityHidden(true)
            }
        }
        .frame(width: width, height: height)
    }

    @ViewBuilder
    private func tileCell(
        gx: Int,
        gy: Int,
        block: MapSearchTeleportPolicy.MapBlock?,
        isCurrent: Bool,
        isOnline: Bool,
        image: UIImage?,
        tileSize: CGFloat
    ) -> some View {
        let fallbackColor = colorFromARGB(
            WorldMapTerrainRenderer.fallbackTileARGB(block: block, isCurrentRegion: isCurrent)
        )
        let label = block?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? block!.name
            : (isCurrent ? (currentRegionName ?? "Current Region") : "")

        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: tileSize, height: tileSize)
                    .clipped()
            } else {
                Rectangle()
                    .fill(fallbackColor)
                    .frame(width: tileSize, height: tileSize)
            }

            Rectangle()
                .stroke(
                    isCurrent ? Color.yellow : Color.white.opacity(isOnline ? 0.45 : 0.14),
                    lineWidth: isCurrent ? 2 : 0.75
                )
                .frame(width: tileSize, height: tileSize)

            if isOnline && tileSize >= 64 {
                VStack(spacing: 2) {
                    if !label.isEmpty {
                        Text(label)
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
                    }
                    if isCurrent {
                        Text("YOU")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.yellow, in: RoundedRectangle(cornerRadius: 3))
                    }
                }
                .padding(4)
            }
        }
        .frame(width: tileSize, height: tileSize)
        .accessibilityHidden(true)
    }

    // MARK: - Gestures

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let base = dragStartViewport ?? viewport
                if dragStartViewport == nil {
                    dragStartViewport = viewport
                }
                viewport = base.panByPoints(
                    panX: Float(value.translation.width),
                    panY: Float(value.translation.height)
                )
            }
            .onEnded { _ in
                dragStartViewport = nil
            }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                let base = zoomStartViewport ?? viewport
                if zoomStartViewport == nil {
                    zoomStartViewport = viewport
                }
                viewport = base.zoomBy(factor: Float(scale))
            }
            .onEnded { _ in
                zoomStartViewport = nil
            }
    }

    // MARK: - Overlay controls (44pt minimum touch targets)

    private var mapOverlayControls: some View {
        VStack(spacing: 8) {
            Button {
                viewport = viewport.zoomBy(factor: 1.25)
            } label: {
                Image(systemName: "plus")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Zoom in world map")

            Button {
                viewport = viewport.zoomBy(factor: 0.8)
            } label: {
                Image(systemName: "minus")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("Zoom out world map")

            Button {
                centerOnCurrentRegion()
            } label: {
                Image(systemName: "location.fill")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.bordered)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel("Center world map on current region")
        }
    }

    // MARK: - Region action bar & footer

    private func regionActionBar(for selection: MapTapResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch selection {
            case .onlineRegion(_, _, let localX, let localY, let regionName, let access, let handle):
                let rating = MapSearchTeleportPolicy.ratingName(access: access)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(regionName)
                            .font(.headline)
                            .lineLimit(1)
                        Text("\(rating) · Landing (\(Int(localX)), \(Int(localY)), 30)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Teleport") {
                        let label = "\(regionName) (\(Int(localX)), \(Int(localY)), 30)"
                        bridge.teleportToRegionHandle(
                            handle,
                            x: localX,
                            y: localY,
                            z: 30,
                            label: label,
                            regionName: regionName
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Teleport to \(regionName), rated \(rating)")

                    Button {
                        selectedTap = nil
                    } label: {
                        Image(systemName: "xmark")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Clear selected region")
                }
            case .offlineWater:
                HStack {
                    Text("Open water or offline region — teleport unavailable.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Dismiss") {
                        selectedTap = nil
                    }
                    .buttonStyle(.bordered)
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WorldMapAccessibility.selectionSummary(selection))
    }

    private var mapFooterBar: some View {
        HStack {
            Text(
                bridge.worldMapTileStore.mapServerURL != nil
                    ? "Live grid map tiles · Drag to pan, pinch to zoom, tap a region to teleport"
                    : "Procedural terrain & water map · Drag to pan, pinch to zoom, tap a region to teleport"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    // MARK: - Helpers

    private func centerOnCurrentRegionIfNeeded() {
        guard !didCenterOnRegion else { return }
        centerOnCurrentRegion()
        didCenterOnRegion = true
    }

    private func centerOnCurrentRegion() {
        let grid = currentGridXY
        viewport = WorldMapViewport(
            centerGridX: Float(grid.x) + 0.5,
            centerGridY: Float(grid.y) + 0.5,
            tileSize: viewport.tileSize
        )
    }

    private func countVisibleOnlineRegions(bounds: GridBounds, currentGrid: (x: Int, y: Int)) -> Int {
        var count = 0
        for gy in bounds.minY...bounds.maxY {
            for gx in bounds.minX...bounds.maxX {
                if (gx == currentGrid.x && gy == currentGrid.y)
                    || MapSearchTeleportPolicy.isBlockOnline(bridge.worldMapBlocks["\(gx),\(gy)"]) {
                    count += 1
                }
            }
        }
        return count
    }

    private func fetchVisibleTiles(bounds: GridBounds, currentGrid: (x: Int, y: Int)) async {
        for gy in bounds.minY...bounds.maxY {
            for gx in bounds.minX...bounds.maxX {
                let key = WorldMapTileKey(x: gx, y: gy, zoomLevel: 1).cacheKey
                if loadedTiles[key] != nil { continue }

                if let image = await bridge.loadMapTileImage(x: gx, y: gy, zoomLevel: 1) {
                    loadedTiles[key] = image
                } else if gx == currentGrid.x && gy == currentGrid.y,
                          terrainFallbackTiles[key] == nil,
                          let terrainImg = bridge.renderCurrentRegionTerrainTile() {
                    terrainFallbackTiles[key] = terrainImg
                }
            }
        }
    }

    private func colorFromARGB(_ argb: UInt32) -> Color {
        let c = WorldMapTerrainRenderer.unpackARGB(argb)
        return Color(
            red: Double(c.r) / 255.0,
            green: Double(c.g) / 255.0,
            blue: Double(c.b) / 255.0,
            opacity: Double(c.a) / 255.0
        )
    }
}

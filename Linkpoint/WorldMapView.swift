// WorldMapView.swift — Touch-first World Map, MapTabView mode switcher,
// and Places / Events / Groups directory search & inspector sheets.
//
// Backed by `NavigationCoordinator`, `MapTileLoader`, and
// `MapSearchTeleportPolicy`. Respects 44 pt minimum tap targets, safe
// areas, Dynamic Type, VoiceOver labels, and foreground-only tile fetches.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Mode switch for the `.map` tab: World Map vs live Minimap.
enum MapTabMode: String, CaseIterable, Identifiable {
    case worldMap = "World Map"
    case minimap = "Minimap"

    var id: String { rawValue }
}

/// Top-level `.map` tab surface hosting both the touch-first World Map
/// and the live Minimap strip behind a segmented mode switcher, plus a
/// Search button opening the Places / Events / Groups directory sheet.
struct MapTabView: View {
    @Environment(SessionBridge.self) private var bridge
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var mode: MapTabMode = .worldMap
    @State private var showingSearch = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Picker("Map mode", selection: $mode) {
                        ForEach(MapTabMode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Map view mode")

                    Button {
                        showingSearch = true
                    } label: {
                        Label("Search", systemImage: "magnifyingglass")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Search places, events, and groups")
                }
                .padding(.horizontal)
                .padding(.vertical, 8)

                Divider()

                switch mode {
                case .worldMap:
                    WorldMapView(onOpenSearch: { showingSearch = true })
                case .minimap:
                    MinimapView(isStandaloneSheet: false)
                }
            }
            .linkpointScreenSurface()
            .linkpointFont(.body)
            .navigationTitle(mode.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingSearch) {
                DirectorySearchSheet()
                    .environment(bridge)
                    .environmentObject(navigation)
                    .linkpointScreenSurface()
            }
        }
        .teleportProgressOverlay()
    }
}

/// Touch-first interactive World Map with pan, pinch-zoom, grid-aware
/// tiles (`MapTileLoader` + `waterColor` fallback), teleport history
/// Back/Forward buttons, and tap-to-inspect region card.
struct WorldMapView: View {
    @Environment(SessionBridge.self) private var bridge
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.scenePhase) private var scenePhase

    var onOpenSearch: () -> Void = {}

    @State private var dragStartViewport: WorldMapViewport?
    @State private var zoomStartTileSize: Float?
    @State private var slurlInput = ""

    private static let waterColor = Color(red: 27 / 255, green: 58 / 255, blue: 92 / 255)

    private var parsedSlurl: SlurlDestination? {
        slurlInput.isEmpty ? nil : SlurlParser.parse(slurlInput)
    }

    var body: some View {
        VStack(spacing: 0) {
            controlsBar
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
                    Label("Back", systemImage: "chevron.backward")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!navigation.teleportHistory.canGoBack)
                .accessibilityLabel("Teleport back to previous location")

                Button {
                    navigation.teleportForward()
                } label: {
                    Label("Forward", systemImage: "chevron.forward")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(!navigation.teleportHistory.canGoForward)
                .accessibilityLabel("Teleport forward to next location")

                Button {
                    navigation.centerWorldMapOnCurrentRegion()
                } label: {
                    Label("Center", systemImage: "location.fill")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Center map on current region")

                Button {
                    navigation.worldMapViewport = navigation.worldMapViewport.zoomBy(factor: 0.8)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Zoom out world map")

                Button {
                    navigation.worldMapViewport = navigation.worldMapViewport.zoomBy(factor: 1.25)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Zoom in world map")

                Button {
                    onOpenSearch()
                } label: {
                    Label("Directory", systemImage: "list.bullet.rectangle")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Open places, events, and groups search")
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
                Self.waterColor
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
                        navigation.requestVisibleWorldMapTiles(width: width, height: height)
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
                        navigation.requestVisibleWorldMapTiles(width: width, height: height)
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
                navigation.requestVisibleWorldMapTiles(width: width, height: height)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(worldMapAccessibilitySummary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    Color.teal.opacity(0.35)
                } else {
                    Self.waterColor
                }
            #else
                Self.waterColor
            #endif

            if let block, !block.name.isEmpty {
                Text(block.name)
                    .linkpointFont(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
                    .padding(3)
            }
        }
        .frame(width: tileSize, height: tileSize)
        .overlay(Rectangle().stroke(Color.white.opacity(0.14), lineWidth: 0.5))
        .position(
            x: CGFloat(origin.0) + tileSize / 2,
            y: CGFloat(origin.1) + tileSize / 2
        )
    }

    @ViewBuilder
    private func selfPin(viewport: WorldMapViewport, width: Float, height: Float) -> some View {
        if let snapshot = bridge.minimapSnapshot,
           snapshot.regionHandle != 0,
           let selfPos = snapshot.selfPosition {
            let grid = MinimapGeometry.regionGridXY(handle: snapshot.regionHandle)
            let pos = viewport.gridToScreen(
                worldX: Float(grid.x) + Float(selfPos.x / 256.0),
                worldY: Float(grid.y) + Float(selfPos.y / 256.0),
                width: width, height: height
            )
            Circle()
                .fill(Color.yellow)
                .frame(width: 12, height: 12)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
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
            Circle()
                .stroke(Color.red, lineWidth: 2.5)
                .frame(width: 18, height: 18)
                .position(x: CGFloat(pos.0), y: CGFloat(pos.1))
                .accessibilityHidden(true)
        }
    }

    private var worldMapAccessibilitySummary: String {
        var parts = ["World map"]
        if let region = bridge.minimapSnapshot?.regionName {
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
                                .background(.quaternary, in: Capsule())
                        }
                        if let agents, agents > 0 {
                            Text("\(agents) online")
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Button("Teleport") {
                    if let teleportTarget {
                        navigation.teleport(to: teleportTarget)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .frame(minHeight: 44)
                .disabled(teleportTarget == nil)
                .accessibilityLabel("Teleport to \(regionName)")
            }
            if let notice = navigation.lastNavigationNotice, !notice.isEmpty {
                Text(notice)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.regularMaterial)
    }

    private var quickSlurlBar: some View {
        HStack(spacing: 8) {
            TextField("Region/128/128/25 or SLurl", text: $slurlInput)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("Destination region or SLurl")
            Button("Go") {
                if let dest = parsedSlurl {
                    navigation.teleportToSlurl(dest)
                }
            }
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 44)
            .disabled(parsedSlurl == nil)
            .accessibilityLabel("Teleport to entered destination")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }
}

// MARK: - Directory Search & Inspectors (Places, Events, Groups)

struct DirectorySearchSheet: View {
    @Environment(SessionBridge.self) private var bridge
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Category", selection: $navigation.searchCategory) {
                    ForEach(DirectorySearchCategory.allCases) { category in
                        Text(category.rawValue).tag(category)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .accessibilityLabel("Directory search category")

                HStack(spacing: 8) {
                    TextField("Search \(navigation.searchCategory.rawValue.lowercased())…", text: $navigation.searchQuery)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Search query")
                }
                .padding(.horizontal)

                List {
                    switch navigation.searchCategory {
                    case .places:
                        placesSection
                    case .events:
                        eventsSection
                    case .groups:
                        groupsSection
                    }
                }
                .listStyle(.insetGrouped)
                .linkpointFormSurface()
            }
            .linkpointScreenSurface()
            .linkpointFont(.body)
            .navigationTitle("Directory Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $navigation.activeInspector) { target in
                switch target {
                case .place(let place):
                    PlaceInspectorSheet(place: place)
                        .environmentObject(navigation)
                        .environment(bridge)
                        .linkpointScreenSurface()
                case .event(let event):
                    EventInspectorSheet(event: event)
                        .environmentObject(navigation)
                        .environment(bridge)
                        .linkpointScreenSurface()
                case .group(let group):
                    GroupInspectorSheet(group: group)
                        .environmentObject(navigation)
                        .environment(bridge)
                        .linkpointScreenSurface()
                }
            }
        }
        .teleportProgressOverlay()
    }

    private var filteredPlaces: [DirectoryPlaceItem] {
        let q = navigation.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return navigation.placeResults }
        return navigation.placeResults.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.simName.localizedCaseInsensitiveContains(q)
        }
    }

    private var filteredEvents: [DirectoryEventItem] {
        let q = navigation.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return navigation.eventResults }
        return navigation.eventResults.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.simName.localizedCaseInsensitiveContains(q)
        }
    }

    private var filteredGroups: [DirectoryGroupItem] {
        let q = navigation.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return navigation.groupResults }
        return navigation.groupResults.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.charter.localizedCaseInsensitiveContains(q)
        }
    }

    @ViewBuilder
    private var placesSection: some View {
        if filteredPlaces.isEmpty {
            Text("No places found.")
                .foregroundStyle(.secondary)
        } else {
            ForEach(filteredPlaces) { place in
                Button {
                    navigation.activeInspector = .place(place)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(place.name)
                            .linkpointFont(.headline)
                        HStack(spacing: 8) {
                            Text(place.simName.isEmpty ? "Unknown region" : place.simName)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            Text(place.coords.maturityLabel)
                                .linkpointFont(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityLabel("\(place.name), \(place.simName), \(place.coords.maturityLabel)")
            }
        }
    }

    @ViewBuilder
    private var eventsSection: some View {
        if filteredEvents.isEmpty {
            Text("No events found.")
                .foregroundStyle(.secondary)
        } else {
            ForEach(filteredEvents) { event in
                Button {
                    navigation.activeInspector = .event(event)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.name)
                            .linkpointFont(.headline)
                        Text("\(event.dateString) · \(event.simName)")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityLabel("\(event.name), \(event.dateString), \(event.simName)")
            }
        }
    }

    @ViewBuilder
    private var groupsSection: some View {
        if filteredGroups.isEmpty {
            Text("No groups found.")
                .foregroundStyle(.secondary)
        } else {
            ForEach(filteredGroups) { group in
                Button {
                    navigation.activeInspector = .group(group)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.name)
                            .linkpointFont(.headline)
                        Text("\(group.memberCount) members\(group.membershipFee > 0 ? " · L$\(group.membershipFee)" : " · Free")")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityLabel("\(group.name), \(group.memberCount) members")
            }
        }
    }
}

struct PlaceInspectorSheet: View {
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss
    let place: DirectoryPlaceItem

    var body: some View {
        let coords = place.coords
        NavigationStack {
            Form {
                Section("Place") {
                    Text(place.name)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                    if !place.description.isEmpty {
                        Text(place.description).linkpointFont(.body)
                    }
                    LabeledContent("Region", value: place.simName.isEmpty ? "Unknown" : place.simName)
                    LabeledContent("Maturity", value: coords.maturityLabel)
                    if coords.hasGlobalCoords {
                        LabeledContent("Coordinates", value: "\(Int(coords.localX)), \(Int(coords.localY)), \(Int(coords.localZ))")
                    }
                    LabeledContent("Area", value: "\(place.area) m²")
                    LabeledContent("Traffic", value: "\(Int(place.dwell.rounded()))")
                    if place.salePrice > 0 {
                        LabeledContent("For Sale", value: "L$ \(place.salePrice)")
                    }
                }
                if let err = navigation.inspectorError {
                    Section {
                        Text(err).foregroundStyle(.red)
                    }
                }
                Section {
                    Button("Teleport to Place") {
                        navigation.teleportFromInspector(
                            name: place.name,
                            simName: place.simName,
                            coords: coords
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel("Teleport to \(place.name)")
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Place Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .teleportProgressOverlay()
    }
}

struct EventInspectorSheet: View {
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss
    let event: DirectoryEventItem

    var body: some View {
        let coords = event.coords
        NavigationStack {
            Form {
                Section("Event") {
                    Text(event.name)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                    if !event.description.isEmpty {
                        Text(event.description).linkpointFont(.body)
                    }
                    LabeledContent("Category", value: event.category)
                    LabeledContent("When", value: event.dateString)
                    LabeledContent("Duration", value: "\(event.durationMinutes) min")
                    LabeledContent("Cover", value: event.coverCharge > 0 ? "L$ \(event.coverCharge)" : "Free")
                    LabeledContent("Region", value: event.simName.isEmpty ? "Unknown" : event.simName)
                    LabeledContent("Maturity", value: coords.maturityLabel)
                }
                if let err = navigation.inspectorError {
                    Section {
                        Text(err).foregroundStyle(.red)
                    }
                }
                Section {
                    Button("Teleport to Event") {
                        navigation.teleportFromInspector(
                            name: event.name,
                            simName: event.simName,
                            coords: coords
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel("Teleport to \(event.name)")
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Event Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .teleportProgressOverlay()
    }
}

struct GroupInspectorSheet: View {
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss
    let group: DirectoryGroupItem
    @State private var showingFeeConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Group") {
                    Text(group.name)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                    if !group.charter.isEmpty {
                        Text(group.charter).linkpointFont(.body)
                    }
                    LabeledContent("Members", value: "\(group.memberCount)")
                    LabeledContent("Enrollment", value: group.openEnrollment ? "Open" : "Invite only")
                    LabeledContent("Fee", value: group.membershipFee > 0 ? "L$ \(group.membershipFee)" : "Free")
                }
                if let err = navigation.inspectorError {
                    Section {
                        Text(err).foregroundStyle(.red)
                    }
                }
                Section {
                    if group.isMember {
                        Label("Member", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button(group.openEnrollment ? "Join Group" : "Invite Only") {
                            if group.requiresFeeConfirmation {
                                showingFeeConfirm = true
                            } else {
                                _ = navigation.joinGroup(group)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(!group.openEnrollment)
                        .accessibilityLabel(group.openEnrollment ? "Join \(group.name)" : "\(group.name) is invite only")
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle("Group Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog(
                "Join \(group.name) for L$\(group.membershipFee)?",
                isPresented: $showingFeeConfirm,
                titleVisibility: .visible
            ) {
                Button("Pay L$\(group.membershipFee) and Join") {
                    _ = navigation.joinGroup(group)
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .teleportProgressOverlay()
    }
}

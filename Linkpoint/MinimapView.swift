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
//   view) — specified-not-built; no placeholder claims it.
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
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.dismiss) private var dismiss

    /// The zoom span (§4.2) — display state only, not session
    /// state; the snapshot's distances/bearings are
    /// zoom-independent and the view projects with this span.
    @State private var zoom: MinimapZoom = .medium
    /// Whether the range rings draw (mirror cycle 141, pc pass 2
    /// `showRangeRings`, default true). Display state only, like
    /// the zoom — the pc keeps it a panel field, not session
    /// state, and so does this strip.
    @State private var showRangeRings = true
    /// The selected marker's id — its name + distance show on the
    /// canvas. Set by tapping a marker row.
    @State private var selectedMarkerId: String?
    /// The SLurl / region destination input (mirror cycle 74,
    /// Android MapScreen's destination field): parsed live through
    /// SlurlParser; the Go button stays disabled until the
    /// direct-handle teleport verb lands (same verb the Teleport
    /// to waypoint button waits on).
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
    /// The 1 s poll timer (§4.7) — started on appear, stopped on
    /// disappear. Never runs in background.
    @State private var pollTimer: Timer?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let snapshot = bridge.minimapSnapshot {
                        zoomRow
                        minimapCanvas(snapshot: snapshot)
                        waypointRow(snapshot: snapshot)
                        slurlDestinationRow
                        Text(snapshot.statusLine(zoom: zoom))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Minimap status: \(snapshot.statusLine(zoom: zoom))")
                        markerList(snapshot: snapshot)
                        mutedLine
                    } else {
                        Text("Not connected")
                            .font(.body)
                            .foregroundStyle(.secondary)
                        Text("The minimap is live only while a session is connected.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("Minimap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                bridge.refreshMinimap()
                pollTimer?.invalidate()
                pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
                    bridge.refreshMinimap()
                }
            }
            .onDisappear {
                pollTimer?.invalidate()
                pollTimer = nil
            }
        }
    }

    // MARK: - Zoom + rotate (§4.2/§4.3)

    private var zoomRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Zoom", selection: $zoom) {
                ForEach(MinimapZoom.allCases, id: \.self) { level in
                    Text(level.label).tag(level)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Minimap zoom: close 64 metres, medium 128 metres, far 256 metres")
            // ROTATE (§4.3, D-U79-4): north-up only in M2. The
            // toggle is shown DISABLED with the honest line — the
            // heading source is the M3 claim item (derive a compass
            // heading from `ViewerSession.bodyYawRadians` :5132 and
            // record the convention then). The shell never rotates
            // the minimap by a guessed heading.
            Toggle("Rotate", isOn: .constant(false))
                .disabled(true)
                .accessibilityLabel("Rotate minimap — unavailable: rotate arrives with the 3D view, no heading source yet")
            Text("Rotate arrives with the 3D view — no heading source yet.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            // RINGS (mirror cycle 141, pc pass 2): the
            // Whisper/Chat/Shout rings, on by default like the pc's
            // `showRangeRings` (its `JToggleButton("RINGS")`). A
            // plain Toggle — the iOS shape for it; a phone has no
            // room for the pc's toggle-button row beside the zoom
            // picker. 44 pt minimum touch target (the U-74 floor).
            Toggle("Range rings", isOn: $showRangeRings)
                .accessibilityLabel("Range rings — whisper, chat and shout ranges around your position")
        }
    }

    // MARK: - Canvas (§4/§5)

    /// The vector-fallback water colour (§4.6):
    /// `MapTiles.WATER_COLOR` (`0xFF1B3A5C`).
    private static let waterColor = Color(red: 27 / 255, green: 58 / 255, blue: 92 / 255)

    private func minimapCanvas(snapshot: MinimapSnapshot) -> some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            ZStack {
                // Vector fallback background (§4.6): water colour
                // + border + name label. Always on OpenSim; on SL
                // until the tile fetch lands (O-U79-4).
                RoundedRectangle(cornerRadius: 8)
                    .fill(Self.waterColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary, lineWidth: 1)
                    )
                if let region = snapshot.regionName {
                    Text(region)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                        .position(x: size / 2, y: 16)
                        .accessibilityHidden(true)
                }
                // Range rings (mirror cycle 141, pc pass 2):
                // Whisper/Chat/Shout around SELF, white, drawn
                // right after the edge circle like the pc — under
                // the bearing line and the markers. A ring larger
                // than the span is not drawn, never clipped into
                // a lie (`visibleRangeRings`).
                if showRangeRings {
                    rangeRings(size: size)
                }
                // Camera-direction wedge (mirror cycle 141, pc
                // pass 2): where the 3D camera looks, from its
                // real yaw — absent a yaw source, no wedge, never
                // invented (the same heading-source gap as
                // ROTATE; `cameraYawRadians` is nil until a
                // verified heading source lands).
                if let yaw = snapshot.cameraYawRadians {
                    cameraWedge(yawRadians: yaw, size: size)
                }
                // Bearing line (§6/§6.3): same-region — from the
                // self marker to the waypoint point; cross-region
                // — from the self marker to the edge circle in the
                // region-bearing direction (a REGION bearing, not
                // a position bearing).
                if let waypoint = snapshot.waypoint {
                    bearingLine(snapshot: snapshot, waypoint: waypoint, size: size)
                }
                // Markers (§5).
                ForEach(snapshot.markers) { marker in
                    markerShape(marker, snapshot: snapshot, size: size)
                }
                // The waypoint flag (§6) — drawn after the markers
                // so it stays on top.
                if let waypoint = snapshot.waypoint {
                    waypointFlag(snapshot: snapshot, waypoint: waypoint, size: size)
                }
                // Self marker (§5.1): filled circle + white ring +
                // `YOU`, always centred. M2: a plain dot — no
                // arrow, no FOV wedge (D-U79-5).
                if snapshot.selfPosition != nil {
                    Circle()
                        .fill(Color.yellow)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Color.white, lineWidth: 2))
                        .position(x: size / 2, y: size / 2)
                    Text("YOU")
                        .font(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .position(x: size / 2, y: size / 2 + 18)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .onTapGesture { point in
                tapToSetWaypoint(at: point, snapshot: snapshot, size: size)
            }
            .onTapGesture(count: 2) { point in
                // Double-tap sets the waypoint only (§6.4) — the
                // teleport half waits on the direct-handle verb.
                // Same path as the single tap; setting twice is
                // idempotent (replace, no queue).
                tapToSetWaypoint(at: point, snapshot: snapshot, size: size)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(canvasAccessibilityLabel(snapshot: snapshot))
            .accessibilityAction(named: "Set waypoint at current position") {
                guard let selfPosition = snapshot.selfPosition else { return }
                let x = min(max(selfPosition.x, 0), MinimapGeometry.regionSizeMetres)
                let y = min(max(selfPosition.y, 0), MinimapGeometry.regionSizeMetres)
                bridge.setWaypointFromMapTap(x: x, y: y, z: selfPosition.z)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 480)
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
        return ZStack {
            ForEach(MinimapGeometry.visibleRangeRings(spanMetres: zoom.spanMetres, canvasSize: size), id: \.label) { ring in
                let radius = MinimapGeometry.rangeRingRadiusPx(rangeMetres: ring.rangeMetres, spanMetres: zoom.spanMetres, canvasSize: size)
                Circle()
                    .stroke(Color.white.opacity(110 / 255), lineWidth: 1)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(x: centre, y: centre)
                Text(ring.label)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.85))
                    .position(x: centre + 3, y: centre - radius + 11)
            }
        }
        .accessibilityHidden(true)
    }

    /// The camera FOV wedge (pc `cameraWedgePoints`): a yellow
    /// 70/255-alpha triangle from the centre, radius centre ×
    /// 0.55, ±30° around the camera bearing (pc
    /// `cameraBearingDegrees` from the real yaw). Hidden from
    /// VoiceOver — the canvas summary names the bearing instead.
    private func cameraWedge(yawRadians: Float, size: Double) -> some View {
        let centre = size / 2
        let bearing = MinimapGeometry.cameraBearingDegrees(yawRadians: yawRadians)
        let points = MinimapGeometry.cameraWedgePoints(centre: centre, bearingDegrees: bearing, radiusPx: centre * 0.55)
        return Path { path in
            path.move(to: CGPoint(x: points[0].x, y: points[0].y))
            path.addLine(to: CGPoint(x: points[1].x, y: points[1].y))
            path.addLine(to: CGPoint(x: points[2].x, y: points[2].y))
            path.closeSubpath()
        }
        .fill(Color.yellow.opacity(70 / 255))
        .accessibilityHidden(true)
    }

    /// The bearing line for the waypoint.
    private func bearingLine(snapshot: MinimapSnapshot, waypoint: MinimapWaypoint, size: Double) -> some View {
        let centre = size / 2
        let radius = size / 2
        let end: (x: Double, y: Double)
        if waypoint.isCrossRegion(currentHandle: snapshot.regionHandle) {
            guard let bearing = MinimapGeometry.regionBearingDegrees(
                fromHandle: snapshot.regionHandle, toHandle: waypoint.regionHandle
            ) else {
                return AnyView(EmptyView())
            }
            let radians = bearing * Double.pi / 180
            end = (centre + sin(radians) * radius, centre - cos(radians) * radius)
        } else {
            guard let selfPosition = snapshot.selfPosition else {
                return AnyView(EmptyView())
            }
            let point = MinimapGeometry.clampedPoint(
                offsetDx: waypoint.x - selfPosition.x,
                offsetDy: waypoint.y - selfPosition.y,
                spanMetres: zoom.spanMetres, canvasSize: size
            )
            end = (point.x, point.y)
        }
        return AnyView(
            Path { path in
                path.move(to: CGPoint(x: centre, y: centre))
                path.addLine(to: CGPoint(x: end.x, y: end.y))
            }
            .stroke(Color.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            .accessibilityHidden(true)
        )
    }

    /// One marker, drawn by kind (§5) — shapes, never colour-only.
    private func markerShape(_ marker: MinimapMarker, snapshot: MinimapSnapshot, size: Double) -> some View {
        guard let selfPosition = snapshot.selfPosition else {
            return AnyView(EmptyView())
        }
        let point = MinimapGeometry.clampedPoint(
            offsetDx: marker.x - selfPosition.x,
            offsetDy: marker.y - selfPosition.y,
            spanMetres: zoom.spanMetres, canvasSize: size
        )
        let selected = selectedMarkerId == marker.id
        let preset = bridge.accessibilitySettings.colourblind
        let friendColor = AccessibilityCueColors.color(for: .radarFriend, preset: preset)
            ?? Color(red: 0, green: 0.62, blue: 0.45)
        let strangerColor = AccessibilityCueColors.color(for: .radarStranger, preset: preset)
            ?? Color(red: 0.84, green: 0.37, blue: 0)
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
                    if selected, let name = marker.name {
                        Text("\(name)\(marker.isLeader ? " LEADER" : "")")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .background(Color.black.opacity(0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .offset(y: -20)
                    }
                    if let distance = marker.distanceMetres {
                        Text("\(Int(distance.rounded())) m")
                            .font(.caption2)
                            .foregroundStyle(.white)
                            .offset(y: 14)
                    }
                }
                .position(x: point.x, y: point.y)
                .accessibilityHidden(true)
                .accessibilityLabel(markerLabel(marker, edgeClamped: true))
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
                            Circle().stroke(Color.white, lineWidth: 2)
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
                                .stroke(Color.white, lineWidth: 1)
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
                    .overlay(Circle().stroke(friendColor, lineWidth: 2).padding(-4))
                    .overlay {
                        if selected {
                            Circle().stroke(Color.white, lineWidth: 2)
                        }
                    }
            )
        case .pingPin:
            // Pin glyph + the type word (§9).
            shape = AnyView(
                VStack(spacing: 0) {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 10, height: 10)
                    triangle(size: 8, color: .orange)
                    if let type = marker.pingType {
                        Text(type)
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(.white)
                    }
                }
            )
        case .selfMarker, .waypointFlag:
            // Self is drawn separately (always centred); the
            // waypoint flag is drawn separately (it rides the
            // bearing line). Neither reaches here.
            shape = AnyView(EmptyView())
        }
        let label = markerLabel(marker, edgeClamped: point.clamped)
        return AnyView(
            ZStack {
                shape
                if selected, let name = marker.name {
                    Text("\(name)\(marker.isLeader ? " LEADER" : "")\(marker.altitudeMark.glyph.isEmpty ? "" : " \(marker.altitudeMark.glyph)")")
                        .font(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .background(Color.black.opacity(0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .offset(y: -20)
                } else if point.clamped, let distance = marker.distanceMetres {
                    // Edge arrow (§5.5): the triangle + the
                    // distance label. The label is the distance,
                    // not a name.
                    Text("\(Int(distance.rounded())) m")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .offset(y: 14)
                }
            }
            .position(x: point.x, y: point.y)
            .accessibilityHidden(true)
            .accessibilityLabel(label)
        )
    }

    /// The VoiceOver label for a marker (§10 shape): name,
    /// distance, bearing, kind, altitude mark. `edgeClamped`
    /// comes from the view's render-time clamp (§5.5) — the zoom
    /// span lives in the view, not the snapshot.
    private func markerLabel(_ marker: MinimapMarker, edgeClamped: Bool) -> String {
        var parts: [String] = []
        if let name = marker.name { parts.append(name) }
        if let distance = marker.distanceMetres, let bearing = marker.bearingDegrees {
            parts.append("\(Int(distance.rounded())) metres away, \(Int(bearing.rounded())) degrees \(MinimapGeometry.directionWord(bearingDegrees: bearing))")
        }
        parts.append(marker.kindWord)
        if marker.isLeader { parts.append("leader") }
        if !marker.altitudeMark.glyph.isEmpty {
            parts.append(marker.altitudeMark == .above ? "above" : "below")
        }
        if edgeClamped { parts.append("off-map, clamped to edge") }
        return parts.joined(separator: ", ")
    }

    /// The waypoint flag + distance label (§6).
    private func waypointFlag(snapshot: MinimapSnapshot, waypoint: MinimapWaypoint, size: Double) -> some View {
        if waypoint.isCrossRegion(currentHandle: snapshot.regionHandle) {
            // Cross-region (§6.3): no dot — the flag rides the
            // edge circle in the region-bearing direction, with
            // the region name.
            guard let bearing = MinimapGeometry.regionBearingDegrees(
                fromHandle: snapshot.regionHandle, toHandle: waypoint.regionHandle
            ) else {
                return AnyView(EmptyView())
            }
            let centre = size / 2
            let radians = bearing * Double.pi / 180
            let point = (centre + sin(radians) * (size / 2 - 10), centre - cos(radians) * (size / 2 - 10))
            return AnyView(
                flagGlyph(at: point, label: waypoint.regionName ?? "Unknown region")
            )
        }
        guard let selfPosition = snapshot.selfPosition else {
            return AnyView(EmptyView())
        }
        let point = MinimapGeometry.clampedPoint(
            offsetDx: waypoint.x - selfPosition.x,
            offsetDy: waypoint.y - selfPosition.y,
            spanMetres: zoom.spanMetres, canvasSize: size
        )
        let dx = waypoint.x - selfPosition.x
        let dy = waypoint.y - selfPosition.y
        let distance = MinimapGeometry.distanceMetres(dx: dx, dy: dy)
        let bearing = MinimapGeometry.bearingDegrees(dx: dx, dy: dy)
        return AnyView(
            flagGlyph(
                at: (point.x, point.y),
                label: "\(Int(distance.rounded())) m · \(Int(bearing.rounded()))°"
            )
        )
    }

    /// A flag glyph (pole + triangle) with a label underneath.
    private func flagGlyph(at point: (x: Double, y: Double), label: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: 18)
                triangle(size: 10, color: .white)
                    .rotationEffect(.degrees(90))
            }
            Text(label)
                .font(.caption2)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .background(Color.black.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 4))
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
    private func tapToSetWaypoint(at point: CGPoint, snapshot: MinimapSnapshot, size: Double) {
        guard let selfPosition = snapshot.selfPosition else { return }
        let scale = size / zoom.spanMetres
        let centre = size / 2
        let dx = (point.x - centre) / scale
        let dy = (centre - point.y) / scale
        let x = min(max(selfPosition.x + dx, 0), 256)
        let y = min(max(selfPosition.y + dy, 0), 256)
        bridge.setWaypointFromMapTap(x: x, y: y, z: selfPosition.z)
    }

    /// The canvas's VoiceOver summary: region, span, nearest
    /// marker, waypoint distance (§10 narrator shape).
    private func canvasAccessibilityLabel(snapshot: MinimapSnapshot) -> String {
        var parts: [String] = ["Minimap"]
        if let region = snapshot.regionName { parts.append("region \(region)") }
        parts.append("span \(Int(zoom.spanMetres)) metres, north-up")
        parts.append(showRangeRings ? "range rings shown" : "range rings hidden")
        if let yaw = snapshot.cameraYawRadians {
            let bearing = MinimapGeometry.cameraBearingDegrees(yawRadians: yaw)
            parts.append("camera looking \(Int(bearing.rounded())) degrees \(MinimapGeometry.directionWord(bearingDegrees: bearing))")
        }
        if let nearest = snapshot.markers.first, let label = nearest.textModeRow {
            parts.append("nearest marker: \(label)")
        }
        // PR #7 radar spatial summary (mirror cycle 81): the same
        // spoken string Android announces from its radar canvas —
        // count + nearest distance + compass bearing, never a
        // bearing when the self position is unknown.
        parts.append(RadarAccessibility.summarizeMinimap(snapshot))
        if let row = snapshot.waypointRowText() {
            parts.append(row)
        }
        return parts.joined(separator: ". ")
    }

    // MARK: - WAYPOINT row (§6.5)

    private func waypointRow(snapshot: MinimapSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let row = snapshot.waypointRowText() {
                Text(row)
                    .font(.body)
                    .accessibilityLabel("Waypoint: \(row)")
                HStack(spacing: 12) {
                    Button("Clear waypoint") {
                        bridge.clearWaypoint()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityLabel("Clear waypoint")
                    // TELEPORT TO WAYPOINT (§6.5, D-U79-8): the
                    // button exists in v1 and is enabled only
                    // when the claim has landed the direct-handle
                    // teleport verb. Until then the row never
                    // offers TELEPORT (the map spec's U-75 M2 rule
                    // stands — K-U79-3). The shell never
                    // synthesises it from `teleport(regionName,
                    // …)` (D-U79-S6).
                    Button("Teleport to waypoint") {}
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(true)
                        .accessibilityLabel("Teleport to waypoint — unavailable until the direct-handle teleport verb lands")
                }
                Text("Teleport to waypoint arrives with the direct-handle teleport verb — the waypoint already knows its region handle, so no name lookup is needed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("No waypoint — tap the minimap, choose a marker action, or enter coordinates below to set one.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("No waypoint set")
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
        return VStack(alignment: .leading, spacing: 8) {
            Text("Set waypoint by coordinates")
                .font(.subheadline)
                .fontWeight(.semibold)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("X (0–256)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("0–256", text: $waypointXInput)
                        .keyboardType(.decimalPad)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .padding(.horizontal, 12)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Waypoint X coordinate, 0 to 256")
                        .accessibilityIdentifier("minimap_waypoint_x_input")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Y (0–256)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("0–256", text: $waypointYInput)
                        .keyboardType(.decimalPad)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .padding(.horizontal, 12)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Waypoint Y coordinate, 0 to 256")
                        .accessibilityIdentifier("minimap_waypoint_y_input")
                }
                Button("Set waypoint") {
                    guard let coords = parsedWaypointCoordinates else { return }
                    let z = snapshot.selfPosition?.z ?? 25.0
                    bridge.setWaypointFromMapTap(x: coords.x, y: coords.y, z: z)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(parsedWaypointCoordinates == nil)
                .accessibilityLabel("Set waypoint")
                .accessibilityIdentifier("minimap_set_waypoint_button")
            }
            if hasInput && parsedWaypointCoordinates == nil {
                Text("Enter numeric X and Y coordinates between 0 and 256.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    // MARK: - SLurl destination (§6.5, mirror cycle 74)

    /// The "Go to region or SLurl" row: the MapScreen
    /// destination field in iOS parameters — a text field parsed
    /// live through SlurlParser, a destination label, and a Go
    /// button that stays DISABLED until the direct-handle
    /// teleport verb lands. The field never teleports on its own:
    /// a Go tap that teleported without the verb would be a lie,
    /// the same rule the waypoint button follows (D-U79-S6).
    private var slurlDestinationRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Go to region or SLurl")
                .font(.headline)
            HStack(spacing: 12) {
                TextField("Region/128/128/30 or secondlife://…", text: $slurlDestinationInput)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("map_destination_input")
                Button("Go") {}
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(true)
                    .accessibilityLabel("Go — unavailable until the direct-handle teleport verb lands")
            }
            if !slurlDestinationInput.isEmpty {
                if let dest = parsedSlurlDestination {
                    Text("Destination: \(dest.toDisplayLabel())")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Enter a valid region name, Region/x/y/z, or SLurl")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            Text("Teleport to a SLurl destination arrives with the direct-handle teleport verb — the same verb the Teleport to waypoint button waits on.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Marker list (§10 text-mode shape)

    /// The marker rows: one row per marker with distance +
    /// bearing as numbers (§10). Tapping a row selects the marker
    /// on the canvas. The list never hides a resident the grid
    /// reports (§11 — a muted avatar's dot dims with the claim;
    /// the row still lists the avatar).
    private func markerList(snapshot: MinimapSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Markers")
                .font(.headline)
            if snapshot.markers.isEmpty {
                Text("No other avatars in this region.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(snapshot.markers) { marker in
                    Button {
                        selectedMarkerId = selectedMarkerId == marker.id ? nil : marker.id
                    } label: {
                        HStack {
                            Text(marker.textModeRow ?? marker.name ?? "Unknown")
                                .font(.body)
                            Spacer()
                            if selectedMarkerId == marker.id {
                                Text("Selected")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // The row's label never claims an edge clamp:
                    // clamping depends on the canvas zoom, which
                    // lives in the strip, not this list.
                    .accessibilityLabel(markerLabel(marker, edgeClamped: false))
                    .accessibilityAction(named: "Set waypoint here") {
                        let x = min(max(marker.x, 0), MinimapGeometry.regionSizeMetres)
                        let y = min(max(marker.y, 0), MinimapGeometry.regionSizeMetres)
                        bridge.setWaypointFromMapTap(x: x, y: y, z: marker.z)
                    }
                }
            }
        }
    }

    /// Muted-avatar dots (§11, O353.8, G-U79-7 — proposed, claim
    /// decides): the shell proposes a `muted_dot` setting with
    /// hide/dim, default DIM. Until the claim decides, muted
    /// avatars render normally and this row shows the honest line.
    private var mutedLine: some View {
        Text("Muted-avatar dots arrive with the U-79 core.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

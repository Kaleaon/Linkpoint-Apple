// Linkpoint for iOS — live minimap + waypoint model (U-79, design §14).
//
// The pure model + geometry for the live minimap: marker kinds, zoom
// spans, north-up projection, edge clamping, bearings, the one
// waypoint slot, and the snapshot the bridge publishes. No base
// imports, no session — the bridge maps the core feeds onto this
// shape (see SessionBridge Minimap section), and the views render it.
//
// Grounded in the Windows U-79 shell spec
// (u79-shell-spec.md, 790 lines, §§0–17, session 222) — translated
// to iOS parameters, never copied:
// - The minimap is a SwiftUI strip at the top of the MAP tab
//   (D-U79-1); on iOS there is no MAP tab yet, so the strip lives
//   as its own sheet off ConnectedView until the shell grows one
//   (same pattern as Text mode / Camera).
// - Touch-first: tap sets the waypoint, tap a marker to select it
//   (name + distance); there is no hover and no right-click.
// - Safe areas: the strip sizes to the available width and never
//   draws under the notch / Dynamic Island / Home indicator.
// - Single-window, no background modes: the 1 s poll runs only
//   while the strip is visible; nothing is polled in background.
// - M3 3D-view overlay (D-U79-2, 256×256 corner overlay) is
//   specified-not-built: no code claims it here.
// - ROTATE is NOT wired (M3-gated, §4.3 — no verified heading
//   source; `bodyYawRadians` exists in base at
//   ViewerSession.kt:5132 but the compass convention is
//   unverified). The toggle is shown disabled with the honest line.
// - Mirror cycle 141 (pc `be19cf5b` slice 4) adds the range rings
//   (Whisper 10 / Chat 20 / Shout 100 m) + the camera FOV wedge
//   geometry. The wedge draws only when
//   `MinimapSnapshot.cameraYawRadians` is non-nil; no verified
//   heading source exists yet (the same gap as ROTATE), so no
//   wedge draws until one lands — never a guessed heading.
//   RESOLVED (mirror cycle 146, Dec 4, 2026): the pc shipped
//   the Shout ring at 96 m, but Firestorm's source pins the
//   shout range at 100 m (lfsimfeaturehandler.cpp:39-41, :105-107,
//   :263-265, ref 847bfc54; the minimap draws the ring from
//   shoutRange(), llnetmap.cpp:892-894) — the ring is 100 m
//   here now. See docs/MINIMAP-RANGE-RINGS-IOS.md (D141.1).
// - TELEPORT TO WAYPOINT is NOT wired (§6.5, claim-gated on the
//   direct-handle verb, D-U79-S6). The shell never synthesises it
//   from `teleport(regionName, …)` — the handle is already known
//   and the round trip would re-resolve a name the waypoint
//   already resolved. Double-tap sets the waypoint only (§6.4).
// - No base half exists: zero waypoint / marker / ping types in
//   base commonMain (re-grepped this leg at base-seed HEAD
//   9ab9dd4), no U-79 WORK-QUEUE item. The C-ABI shape is
//   PROPOSED-ONLY (§12: 0 events + 1 capabilities getter +
//   3 actions, provisionally +4 → 177 / 243, NOT frozen here).
// - Marker kinds are shapes-never-colour-only (U-74 cue table —
//   the `.minimap` cue's redundancy is "Shape + label per marker").
//
// UNVERIFIED-ON-APPLE: no Xcode compile here — Apple proof pending.
// The first Xcode build must confirm the bridge's `.value_` reads
// (see SessionBridge Minimap section TODOs), not this file: this
// file is pure Swift with no framework imports.

import Foundation

// MARK: - Zoom (spec §4.2, D-U79-3)

/// The minimap zoom: three FIXED spans, default MEDIUM. The shell's
/// steps are a stand-in, labelled as such — the exact SL
/// Close/Medium/Far metre spans are unpinned (O353.2, G-U79-1);
/// if the claim pins different values, these three steps change to
/// the SL values and this enum is corrected then. The shell never
/// presents its steps as the SL values.
enum MinimapZoom: String, CaseIterable {
    case close
    case medium
    case far

    /// The span in metres shown across the minimap canvas.
    var spanMetres: Double {
        switch self {
        case .close: return 64
        case .medium: return 128
        case .far: return 256
        }
    }

    /// The segmented-control label.
    var label: String {
        switch self {
        case .close: return "CLOSE"
        case .medium: return "MEDIUM"
        case .far: return "FAR"
        }
    }

    /// The segmented-control label in `locale` (session 1520).
    func localizedLabel(in locale: Locale) -> String {
        switch self {
        case .close: return L10n.Shell.Minimap.zoomClose.localized(in: locale)
        case .medium: return L10n.Shell.Minimap.zoomMedium.localized(in: locale)
        case .far: return L10n.Shell.Minimap.zoomFar.localized(in: locale)
        }
    }

    static let `default`: MinimapZoom = .medium
}

// MARK: - Marker kinds (spec §5)

/// A marker kind. Shapes, never colour-only (U-74 F347.5): the
/// colour is the Ktheme/U-74 cue, the shape + label is the
/// differentiator. The U-74 radar rows are the same two shapes,
/// applied here.
enum MinimapMarkerKind: String {
    /// Self: filled circle with a white ring + `YOU` label (§5.1).
    /// M2: a plain dot — no arrow, no FOV wedge (D-U79-5).
    case selfMarker
    /// Friend: filled circle + name on select (§5.2). The U-74
    /// radar friend cue (bluishGreen #009E73) paints it; the
    /// filled circle + label carries it with colour removed.
    case friend
    /// Other resident: hollow diamond + name on select (§5.3). The
    /// U-74 radar stranger cue (vermillion #D55E00) paints it; the
    /// hollow diamond carries it with colour removed.
    case other
    /// Party member: filled circle with a double ring + name, the
    /// leader carries the `LEADER` word tag (§5.4, D-U78-S5). A
    /// party member who is also a friend shows the party shape,
    /// not the friend shape — one marker per avatar, the party
    /// kind wins. Fed only once the U-78 party snapshot lands on
    /// iOS (no party surface exists in this shell yet — see
    /// docs/MINIMAP-IOS.md).
    case party
    /// Ping pin: pin glyph + the type word (§9, U-75 §6.3 adapter).
    /// The type is a word, never colour alone. Fed only once the
    /// U-75 ping surface lands on iOS (no ping surface exists in
    /// this shell yet).
    case pingPin
    /// Waypoint flag: flag glyph + bearing line + distance (§6).
    case waypointFlag
}

/// The altitude mark riding a marker (§4.5): `^` above / `v` below
/// per the SL legend, threshold 10 m PROPOSED (O353.3, G-U79-2).
/// The mark rides the marker shape, never colour alone. The
/// threshold is the survey's proposal; the claim pins it.
enum MinimapAltitudeMark: String {
    /// Inside ±10 m: plain marker, no mark.
    case none
    /// dz ≥ +10 m: `^`.
    case above
    /// dz ≤ −10 m: `v`.
    case below

    var glyph: String {
        switch self {
        case .none: return ""
        case .above: return "^"
        case .below: return "v"
        }
    }
}

// MARK: - Waypoint (spec §6)

/// How the waypoint was set (§6.2). One slot, shared by U-75 and
/// U-79 (D-U79-S5) — there is no second waypoint surface and no
/// per-sender waypoint row (K-U79-6).
enum WaypointSource: String, Codable {
    /// Tap the minimap canvas — same-region only.
    case mapTap
    /// Click a `secondlife://<region>/<x>/<y>/<z>` link in chat —
    /// any region. The chat surface does not exist on iOS yet, so
    /// this path is fed by `SessionBridge.setWaypointFromChatLink`
    /// once the chat screen + teleport §4 resolver land.
    case chatLink
    /// PROMOTE TO WAYPOINT from a ping line (U-75 §5.3/§6.1) — a
    /// ping becomes a waypoint only when the receiver promotes it.
    /// Fed once the U-75 ping surface lands on iOS.
    case promotedPing

    /// The file-format word (`WaypointStore`).
    var fileWord: String {
        switch self {
        case .mapTap: return "map-tap"
        case .chatLink: return "chat-link"
        case .promotedPing: return "promoted-ping"
        }
    }

    static func from(fileWord: String) -> WaypointSource? {
        switch fileWord {
        case "map-tap": return .mapTap
        case "chat-link": return .chatLink
        case "promoted-ping": return .promotedPing
        default: return nil
        }
    }
}

/// One waypoint: region handle + x/y/z + source + created time
/// (spec §6.1 model, proposed v1 — the claim pins it). Persists
/// until cleared, replaced, or arrival. Setting a new waypoint
/// replaces the old one (FFXIV Flag rule — one at a time, no queue,
/// no history). A waypoint is NOT a landmark (TELEPORT · 1040):
/// landmarks are inventory items that teleport; waypoints are
/// session-local pins that do not teleport — until the claim lands
/// the direct-handle verb (§6.5).
struct MinimapWaypoint: Codable, Equatable {
    /// The region handle — the waypoint's region key. Grid coords
    /// derive as `(handle ushr 32)/256`, `(handle and
    /// 0xFFFFFFFF)/256` (map spec §3).
    var regionHandle: Int64
    /// The region name, when known. Carried for the row text; a
    /// cross-region waypoint shows as region-name + bearing line,
    /// never a dot (§6.3).
    var regionName: String?
    /// Region-local metres (float x/y/z).
    var x: Double
    var y: Double
    var z: Double
    /// How the waypoint was set.
    var source: WaypointSource
    /// The ping sender, for a promoted ping (`WAYPOINT ·
    /// <sender> <TYPE> <x, y, z> · <N> m`). Nil otherwise.
    var sender: String?
    /// The ping type word (`GOING`, `DEFENDING`, … — the U-75
    /// §2.1 enum, 0–6; the enum lives with U-75, this model takes
    /// the word). Nil unless promoted from a ping.
    var pingType: String?
    /// When the waypoint was set (Unix milliseconds).
    var createdAtMs: Int64

    /// Coordinates are normalized on construction: x/y clamp to
    /// the region-local `0...256` the waypoint file accepts, z
    /// to the SLurl `0...4095`, and NaN lands on the lower bound.
    /// Chat-link and map-tap inputs arrive unclamped, and the
    /// waypoint row / teleport labels convert coordinates with
    /// `Int(_:)` — an unclamped `1e30` or `inf` would trap there.
    init(
        regionHandle: Int64,
        regionName: String?,
        x: Double,
        y: Double,
        z: Double,
        source: WaypointSource,
        sender: String?,
        pingType: String?,
        createdAtMs: Int64
    ) {
        self.regionHandle = regionHandle
        self.regionName = regionName
        self.x = Self.normalized(x, max: 256)
        self.y = Self.normalized(y, max: 256)
        self.z = Self.normalized(z, max: 4095)
        self.source = source
        self.sender = sender
        self.pingType = pingType
        self.createdAtMs = createdAtMs
    }

    private static func normalized(_ value: Double, max upper: Double) -> Double {
        if value.isNaN { return 0 }
        return min(upper, max(0, value))
    }

    private enum CodingKeys: String, CodingKey {
        case regionHandle, regionName, x, y, z, source, sender, pingType, createdAtMs
    }

    /// Decoded waypoints rebuild through the normalizing
    /// initializer: synthesized Codable would otherwise carry
    /// persisted out-of-range coordinates past the clamp.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            regionHandle: try container.decode(Int64.self, forKey: .regionHandle),
            regionName: try container.decodeIfPresent(String.self, forKey: .regionName),
            x: try container.decode(Double.self, forKey: .x),
            y: try container.decode(Double.self, forKey: .y),
            z: try container.decode(Double.self, forKey: .z),
            source: try container.decode(WaypointSource.self, forKey: .source),
            sender: try container.decodeIfPresent(String.self, forKey: .sender),
            pingType: try container.decodeIfPresent(String.self, forKey: .pingType),
            createdAtMs: try container.decode(Int64.self, forKey: .createdAtMs)
        )
    }

    /// Whether the waypoint is in another region than the current
    /// one (§6.3): it shows as region-name + bearing line, never
    /// a dot. No position data exists for another region, so the
    /// shell never draws a dot for it, never invents coordinates,
    /// and never shows a distance more precise than the
    /// region-to-region distance.
    func isCrossRegion(currentHandle: Int64) -> Bool {
        regionHandle != currentHandle
    }

    /// Resolve this waypoint to a `SlurlDestination` with coordinates clamped
    /// to SLurl bounds (`x`/`y` in `0...255`, `z` in `0...4095`).
    ///
    /// For cross-region waypoints, `regionName` must be present on the waypoint
    /// itself (never falling back to the current region). For same-region
    /// waypoints, `currentRegionName` is used as a fallback when `regionName`
    /// is nil or blank.
    func slurlDestination(currentRegionName: String?, currentRegionHandle: Int64) -> SlurlDestination? {
        let resolvedRegion: String?
        if let ownName = regionName?.trimmingCharacters(in: .whitespacesAndNewlines), !ownName.isEmpty {
            resolvedRegion = ownName
        } else if !isCrossRegion(currentHandle: currentRegionHandle),
                  let fallback = currentRegionName?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !fallback.isEmpty {
            resolvedRegion = fallback
        } else {
            resolvedRegion = nil
        }
        guard let region = resolvedRegion else { return nil }
        return SlurlDestination(
            region: region,
            x: Self.clampCoordinate(x, min: SlurlParser.minXY, max: SlurlParser.maxXY),
            y: Self.clampCoordinate(y, min: SlurlParser.minXY, max: SlurlParser.maxXY),
            z: Self.clampCoordinate(z, min: SlurlParser.minZ, max: SlurlParser.maxZ)
        )
    }

    private static func clampCoordinate(_ value: Double, min minVal: Int, max maxVal: Int) -> Int {
        guard value.isFinite else { return minVal }
        let rounded = value.rounded()
        return Int(Swift.min(Swift.max(rounded, Double(minVal)), Double(maxVal)))
    }
}

// MARK: - Markers

/// One marker on the minimap. Region-local metres; z already in
/// metres (the bridge converts CoarseLocation z ×4 — spec §4.1).
struct MinimapMarker: Identifiable, Equatable {
    /// Stable id: the avatar's full id string, `waypoint` for the
    /// flag, `ping-<n>` for a ping pin.
    var id: String
    /// Display name, when known. Shown on select (touch has no
    /// hover); the edge-arrow label is the distance, not a name
    /// (§5.5).
    var name: String?
    var kind: MinimapMarkerKind
    /// Region-local metres.
    var x: Double
    var y: Double
    var z: Double
    /// Distance from self in metres, when the self position is
    /// known. Nil → the marker carries no distance label.
    var distanceMetres: Double?
    /// Bearing from self in degrees, 0 = north, clockwise
    /// (`atan2(dx, dy)` — spec §4.1). Nil when the self position
    /// is unknown.
    var bearingDegrees: Double?
    /// The altitude mark (§4.5).
    var altitudeMark: MinimapAltitudeMark
    /// Party leader: carries the `LEADER` word tag (§5.4).
    /// False for every non-party marker.
    var isLeader: Bool
    /// The ping type word, for a ping pin (§9). Nil otherwise.
    var pingType: String?
    /// Timestamp when this resident was first seen in the current region, if tracked.
    var firstSeenAt: Date? = nil
    /// Whether this resident is currently playing the typing animation.
    var isTyping: Bool = false
    /// Whether this resident is currently seated.
    var isSitting: Bool = false
    // NOTE: whether the marker is clamped to the edge circle is
    // NOT stored here — it depends on the view's zoom span, so the
    // view computes it at render time from `clampedPoint` (§5.5).

    /// The VoiceOver / text-mode kind word (§10).
    var kindWord: String {
        switch kind {
        case .selfMarker: return "YOU"
        case .friend: return "FRIEND"
        case .other: return "RESIDENT"
        case .party: return "PARTY"
        case .pingPin: return "PING"
        case .waypointFlag: return "WAYPOINT"
        }
    }

    /// The kind word in `locale` (session 1520). The English
    /// `kindWord` stays for the text-mode row until that row's
    /// own localization slice.
    func localizedKindWord(in locale: Locale) -> String {
        switch kind {
        case .selfMarker: return L10n.Shell.Minimap.kindYou.localized(in: locale)
        case .friend: return L10n.Shell.Minimap.kindFriend.localized(in: locale)
        case .other: return L10n.Shell.Minimap.kindResident.localized(in: locale)
        case .party: return L10n.Shell.Minimap.kindParty.localized(in: locale)
        case .pingPin: return L10n.Shell.Minimap.kindPing.localized(in: locale)
        case .waypointFlag: return L10n.Shell.Minimap.kindWaypoint.localized(in: locale)
        }
    }

    /// Name as it may be shown under `@shownames=n` /
    /// `@shownametags=n` (session 1485): other residents
    /// (incl. a ping pin's sender) anonymise to "Resident";
    /// the self marker and the waypoint flag keep their
    /// labels. Nil stays nil when the lock is off.
    func displayName(
        hideResidentNames: Bool, locale: Locale? = nil
    ) -> String? {
        if hideResidentNames, kind != .selfMarker,
           kind != .waypointFlag {
            // Session 1521: the anonymised label localizes when
            // a locale is threaded in; nil keeps the shipped
            // English exactly.
            if let locale {
                return L10n.Shell.Minimap.residentName
                    .localized(in: locale)
            }
            return "Resident"
        }
        return name
    }

    /// The text-mode row (§10): `<name> — <N> m away ·
    /// <bearing>° <direction> · <KIND>` + altitude mark where it
    /// applies. The self marker has no row (it is the centre).
    func textModeRow(
        hideResidentNames: Bool = false, locale: Locale? = nil
    ) -> String? {
        guard kind != .selfMarker else { return nil }
        // Session 1521: with a locale the whole composed row
        // localizes (name fallback, kind word, leader tag,
        // format); nil keeps the shipped English exactly.
        let shown = displayName(
            hideResidentNames: hideResidentNames, locale: locale
        ) ?? locale.map {
            L10n.Shell.Minimap.unknownName.localized(in: $0)
        } ?? "Unknown"
        let kind = locale.map { localizedKindWord(in: $0) }
            ?? kindWord
        guard let distance = distanceMetres, let bearing = bearingDegrees,
              let distanceMeters = RadarDistanceRounding.displayRoundedMeters(
                  distanceMeters: distance
              ),
              bearing.isFinite,
              let bearingRounded = RadarDistanceRounding
                  .saturatingRoundedMeters(bearing)
        else {
            return "\(shown) · \(kind)"
        }
        let direction = MinimapGeometry.directionWord(bearingDegrees: bearing)
        let mark = altitudeMark.glyph.isEmpty ? "" : " \(altitudeMark.glyph)"
        let type = pingType.map { " \($0)" } ?? ""
        let leader = isLeader
            ? " " + (locale.map {
                L10n.Shell.Minimap.leaderTag.localized(in: $0)
            } ?? "LEADER")
            : ""
        if let locale {
            return L10n.Shell.Minimap.markerRow.formatted(
                in: locale,
                values: [
                    "name": shown,
                    "distance": "\(distanceMeters)",
                    "bearing": "\(bearingRounded)",
                    "direction": direction,
                    "kind": kind,
                    "type": type,
                    "leader": leader,
                    "mark": mark,
                ]
            )
        }
        return "\(shown) — \(distanceMeters) m away · \(bearingRounded)° \(direction) · \(kind)\(type)\(leader)\(mark)"
    }
}

/// Pure distance rounding for radar/minimap chips (session
/// 1547). Lives in this SwiftPM-included file because
/// `RadarAccessibility` sits in the SwiftPM-excluded
/// MapRadarLogoAccessibility.swift; that enum delegates here so
/// there is one implementation. Android:
/// saturatingRoundedMeters / displayRoundedMeters (b03adaae).
enum RadarDistanceRounding {
    /// Rounded metres saturating at Int bounds instead of
    /// trapping; nil only for NaN.
    static func saturatingRoundedMeters(_ meters: Double) -> Int? {
        if meters.isNaN { return nil }
        if meters >= Double(Int.max) { return Int.max }
        if meters <= Double(Int.min) { return Int.min }
        return Int(meters.rounded())
    }

    /// Rounded metres for a distance chip, or nil (unknown)
    /// for a negative/non-finite wire distance: "-5 m" is a
    /// fabricated measurement, while a genuine 0 renders as 0.
    /// Huge finite distances saturate, never trap.
    static func displayRoundedMeters(distanceMeters: Double) -> Int? {
        guard distanceMeters.isFinite, distanceMeters >= 0 else {
            return nil
        }
        return saturatingRoundedMeters(distanceMeters)
    }
}

/// Numeric metre labels for the minimap canvas (session 1524):
/// the edge-arrow distance label and the waypoint flag label.
/// These were the last verbatim canvas strings — a bare
/// `\(n) m` in every locale. With a locale the unit symbol
/// localizes (Arabic/Russian/Chinese differ; the Latin `m`
/// locales are audited passthroughs on the localization
/// allowlist, like the waypoint-row formats). Nil locale keeps
/// the shipped English exactly.
enum MinimapDistanceLabel {
    static func text(
        metres: Double, locale: Locale? = nil
    ) -> String {
        guard let rounded = RadarDistanceRounding.displayRoundedMeters(
            distanceMeters: metres
        ) else { return "\u{2014}" }
        guard let locale else { return "\(rounded) m" }
        return L10n.Shell.Minimap.distanceMeters.formatted(
            in: locale, values: ["distance": "\(rounded)"]
        )
    }

    static func waypointFlagLabel(
        distanceMetres: Double, bearingDegrees: Double?,
        locale: Locale? = nil
    ) -> String {
        let distance = RadarDistanceRounding
            .saturatingRoundedMeters(distanceMetres) ?? 0
        // Cycle 780 (Android 66bcaac7): a same-position waypoint
        // has no bearing — the flag shows distance only, never a
        // fabricated 0° North.
        guard let bearingDegrees else {
            return text(metres: distanceMetres, locale: locale)
        }
        let bearing = RadarDistanceRounding
            .saturatingRoundedMeters(bearingDegrees) ?? 0
        guard let locale else {
            return "\(distance) m \u{00B7} \(bearing)\u{00B0}"
        }
        return L10n.Shell.Minimap.waypointFlagLabel.formatted(
            in: locale,
            values: [
                "distance": "\(distance)",
                "bearing": "\(bearing)",
            ]
        )
    }
}

// MARK: - Geometry (spec §4.1)

/// Pure minimap geometry. Survey F353.6 / T1–T3, carried, not
/// re-derived — the shell re-checks the ones with a UI face
/// (vectors T1–T7 in docs/MINIMAP-IOS.md).
enum MinimapGeometry {
    /// A region is 256×256 m; CoarseLocation axes are u8 (0–255,
    /// 1 m steps), z ×4 to metres.
    static let regionSizeMetres: Double = 256

    /// Arrival radius, PROPOSED 4 m (O353.4, G-U79-3): when the
    /// live distance from `RegionInfo.position` drops below 4 m,
    /// the waypoint clears (survey T7: 3.61 m → clear, 5 m →
    /// keep). SL's world-map beacon clears "within a few meters"
    /// — unpinned; the claim pins it.
    static let arrivalRadiusMetres: Double = 4

    /// Altitude-mark threshold, PROPOSED 10 m (O353.3, G-U79-2).
    static let altitudeThresholdMetres: Double = 10

    /// North-up or heading-rotated mapping: `px = centre + rotDx*scale`,
    /// `py = centre − rotDy*scale` (north is +y, screen y flips). When
    /// `headingDegrees` is non-zero, rotates the offset by `-headingDegrees`
    /// in compass coordinates so the active heading points up (survey T2).
    static func point(
        offsetDx: Double, offsetDy: Double,
        spanMetres: Double, canvasSize: Double,
        headingDegrees: Double = 0
    ) -> (x: Double, y: Double) {
        let scale = canvasSize / spanMetres
        let centre = canvasSize / 2
        let rotated = rotateOffset(dx: offsetDx, dy: offsetDy, headingDegrees: headingDegrees)
        return (centre + rotated.dx * scale, centre - rotated.dy * scale)
    }

    /// Heading-up mapping using a camera yaw in radians (matching
    /// `cameraBearingDegrees`).
    static func point(
        offsetDx: Double, offsetDy: Double,
        spanMetres: Double, canvasSize: Double,
        rotateHeadingYawRadians: Float?
    ) -> (x: Double, y: Double) {
        let headingDegrees = rotateHeadingYawRadians.map { cameraBearingDegrees(yawRadians: $0) } ?? 0
        return point(
            offsetDx: offsetDx,
            offsetDy: offsetDy,
            spanMetres: spanMetres,
            canvasSize: canvasSize,
            headingDegrees: headingDegrees
        )
    }

    /// Rotate a region-local `(dx, dy)` offset so `headingDegrees` (clockwise
    /// from north) aligns with +y (up on canvas).
    private static func rotateOffset(dx: Double, dy: Double, headingDegrees: Double) -> (dx: Double, dy: Double) {
        guard headingDegrees != 0 else { return (dx, dy) }
        let radians = headingDegrees * Double.pi / 180
        let cosH = cos(radians)
        let sinH = sin(radians)
        return (
            dx: dx * cosH - dy * sinH,
            dy: dx * sinH + dy * cosH
        )
    }

    /// Rotates a world horizontal offset `(dx East, dy North)` into
    /// heading-up canvas space so the camera/avatar heading points up.
    static func rotatedOffset(
        dx: Double, dy: Double,
        headingYawRadians: Float
    ) -> (dx: Double, dy: Double) {
        let bearingRadians = -Double(headingYawRadians)
        let cosA = cos(bearingRadians)
        let sinA = sin(bearingRadians)
        return (
            dx: dx * cosA - dy * sinA,
            dy: dx * sinA + dy * cosA
        )
    }

    /// Inverse of `rotatedOffset`: converts a heading-up canvas offset
    /// back into world `(dx East, dy North)` for tap-to-set-waypoint.
    static func unrotatedOffset(
        screenDx: Double, screenDy: Double,
        headingYawRadians: Float
    ) -> (dx: Double, dy: Double) {
        let bearingRadians = -Double(headingYawRadians)
        let cosA = cos(bearingRadians)
        let sinA = sin(bearingRadians)
        return (
            dx: screenDx * cosA + screenDy * sinA,
            dy: -screenDx * sinA + screenDy * cosA
        )
    }

    /// Derives verified camera yaw in radians (matching `cameraBearingDegrees`)
    /// from camera position and focus point in region coordinates (`+X` East, `+Y` North).
    /// Returns nil if the horizontal look vector is degenerate or non-finite.
    static func cameraYawRadians(
        fromCameraPosition position: (x: Float, y: Float),
        focus: (x: Float, y: Float)
    ) -> Float? {
        let dx = Double(focus.x - position.x)
        let dy = Double(focus.y - position.y)
        guard dx.isFinite && dy.isFinite else { return nil }
        guard hypot(dx, dy) > 1e-4 else { return nil }
        return Float(-atan2(dx, dy))
    }

    /// Converts SL avatar body yaw (`0` facing East `+X`, counter-clockwise positive)
    /// into minimap camera yaw (`0` facing North `+Y`, matching `cameraBearingDegrees`).
    static func cameraYawRadians(fromBodyYaw bodyYawRadians: Float) -> Float {
        bodyYawRadians - (.pi / 2)
    }

    /// Convert a canvas tap point back into clamped region-local `(x, y)`
    /// coordinates (`0...regionSizeMetres`), inverting any active heading
    /// rotation.
    static func regionCoordinates(
        forCanvasPoint canvasPoint: (x: Double, y: Double),
        selfPosition: (x: Double, y: Double),
        spanMetres: Double,
        canvasSize: Double,
        headingDegrees: Double = 0
    ) -> (x: Double, y: Double) {
        guard canvasSize > 0, spanMetres > 0 else {
            return (
                x: min(max(selfPosition.x, 0), regionSizeMetres),
                y: min(max(selfPosition.y, 0), regionSizeMetres)
            )
        }
        let scale = canvasSize / spanMetres
        let centre = canvasSize / 2
        let rotDx = (canvasPoint.x - centre) / scale
        let rotDy = (centre - canvasPoint.y) / scale
        let offset = rotateOffset(dx: rotDx, dy: rotDy, headingDegrees: -headingDegrees)
        return (
            x: min(max(selfPosition.x + offset.dx, 0), regionSizeMetres),
            y: min(max(selfPosition.y + offset.dy, 0), regionSizeMetres)
        )
    }

    /// Heading-up mapping: rotates `(offsetDx, offsetDy)` clockwise by
    /// the camera bearing (derived from `yawRadians`, where forward2d is
    /// `(-sin yaw, cos yaw)` and bearing is `-yaw`) so the facing
    /// direction points straight up on the minimap canvas.
    static func rotatedOffset(
        offsetDx: Double, offsetDy: Double,
        cameraYawRadians: Float
    ) -> (dx: Double, dy: Double) {
        let bearingRad = -Double(cameraYawRadians)
        let c = cos(bearingRad)
        let s = sin(bearingRad)
        // Rotate vector by +bearingRad around Z so bearing points to +Y (north/up).
        return (
            dx: offsetDx * c - offsetDy * s,
            dy: offsetDx * s + offsetDy * c
        )
    }

    /// Derive `cameraYawRadians` (compatible with `cameraBearingDegrees`)
    /// from camera `position` and `focus` in region-local coordinates.
    /// Returns nil when horizontal look vector is degenerate.
    static func cameraYawFromFocus(
        position: (x: Float, y: Float, z: Float),
        focus: (x: Float, y: Float, z: Float)
    ) -> Float? {
        let dx = Double(focus.x - position.x)
        let dy = Double(focus.y - position.y)
        guard hypot(dx, dy) > 1e-4 else { return nil }
        // Bearing clockwise from north (+Y) is atan2(dx, dy); cameraYawRadians = -bearing.
        return Float(-atan2(dx, dy))
    }

    /// Derive `cameraYawRadians` from SL body yaw (0 = east +X, pi/2 = north +Y).
    static func cameraYawFromBodyYaw(_ bodyYawRadians: Float) -> Float {
        let bearing = (Double.pi / 2.0) - Double(bodyYawRadians)
        return Float(-bearing)
    }

    /// Bearing is `atan2(dx, dy)` from north, clockwise, in
    /// degrees [0, 360) (survey T4: (128,128)→(200,200) =
    /// 101.82 m, 45° NE; due-west = 270°).
    static func bearingDegrees(dx: Double, dy: Double) -> Double {
        var degrees = atan2(dx, dy) * 180 / Double.pi
        if degrees < 0 { degrees += 360 }
        return degrees
    }

    /// Straight-line distance in metres.
    static func distanceMetres(dx: Double, dy: Double) -> Double {
        (dx * dx + dy * dy).squareRoot()
    }

    /// Parses and clamps a region-local coordinate (`0...256`) from
    /// keyboard text input. Returns `nil` when the trimmed string is
    /// empty or not a finite number.
    static func parseClampedCoordinate(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite else {
            return nil
        }
        return min(max(value, 0), regionSizeMetres)
    }

    /// The direction word from the bearing (§10): N/NE/E/SE/S/
    /// SW/W/NW, 45° sectors centred on north.
    static func directionWord(bearingDegrees: Double) -> String {
        let sectors = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        var normalized = bearingDegrees.truncatingRemainder(dividingBy: 360)
        if normalized < 0 { normalized += 360 }
        let index = Int(((normalized + 22.5).truncatingRemainder(dividingBy: 360)) / 45)
        return sectors[index]
    }

    /// The altitude mark for a dz in metres (§4.5).
    static func altitudeMark(dz: Double) -> MinimapAltitudeMark {
        if dz >= altitudeThresholdMetres { return .above }
        if dz <= -altitudeThresholdMetres { return .below }
        return .none
    }

    /// Off-map clamping (§5.5, survey T3): a marker outside the
    /// current span clamps to the edge circle (radius =
    /// canvasSize / 2) with the distance in the label. Returns
    /// the clamped point and whether it clamped.
    static func clampedPoint(
        offsetDx: Double, offsetDy: Double,
        spanMetres: Double, canvasSize: Double,
        headingDegrees: Double = 0
    ) -> (x: Double, y: Double, clamped: Bool) {
        let point = point(
            offsetDx: offsetDx,
            offsetDy: offsetDy,
            spanMetres: spanMetres,
            canvasSize: canvasSize,
            headingDegrees: headingDegrees
        )
        let centre = canvasSize / 2
        let radius = canvasSize / 2
        let rx = point.x - centre
        let ry = point.y - centre
        let r = (rx * rx + ry * ry).squareRoot()
        guard r > radius else { return (point.x, point.y, false) }
        let scale = radius / r
        return (centre + rx * scale, centre + ry * scale, true)
    }

    static func clampedPoint(
        offsetDx: Double, offsetDy: Double,
        spanMetres: Double, canvasSize: Double,
        rotateHeadingYawRadians: Float?
    ) -> (x: Double, y: Double, clamped: Bool) {
        let headingDegrees = rotateHeadingYawRadians.map { cameraBearingDegrees(yawRadians: $0) } ?? 0
        return clampedPoint(
            offsetDx: offsetDx,
            offsetDy: offsetDy,
            spanMetres: spanMetres,
            canvasSize: canvasSize,
            headingDegrees: headingDegrees
        )
    }

    /// Grid coords from a region handle (map spec §3):
    /// `(handle ushr 32)/256`, `(handle and 0xFFFFFFFF)/256`.
    static func regionGridXY(handle: Int64) -> (x: Int, y: Int) {
        let unsigned = UInt64(bitPattern: handle)
        let blockX = Int((unsigned >> 32) / 256)
        let blockY = Int((unsigned & 0xFFFF_FFFF) / 256)
        return (blockX, blockY)
    }

    /// A region handle from grid coords (the inverse — spec §12:
    /// the shell computes a handle from a `MapBlockInfo` with
    /// `((x*256L)<<32)|(y*256L)`; no new lookup verb is needed).
    static func regionHandle(gridX: Int, gridY: Int) -> Int64 {
        ((Int64(gridX) * 256) << 32) | (Int64(gridY) * 256)
    }

    /// The cross-region bearing (§6.3): from the two regions'
    /// grid positions — the line is a REGION bearing, not a
    /// position bearing, and the row says so. Nil when the
    /// handles are the same region.
    static func regionBearingDegrees(fromHandle: Int64, toHandle: Int64) -> Double? {
        guard fromHandle != toHandle else { return nil }
        let from = regionGridXY(handle: fromHandle)
        let to = regionGridXY(handle: toHandle)
        let dx = Double(to.x - from.x) * regionSizeMetres
        let dy = Double(to.y - from.y) * regionSizeMetres
        // Cycle 780: distinct handles can share a grid cell; a
        // zero offset has no bearing (never North).
        return SamePositionBearingPolicy
            .knownBearingDegrees(dx: dx, dy: dy)
    }

    /// The region-to-region distance in metres (§6.3) — never
    /// more precise than this for a cross-region waypoint.
    static func regionDistanceMetres(fromHandle: Int64, toHandle: Int64) -> Double? {
        guard fromHandle != toHandle else { return nil }
        let from = regionGridXY(handle: fromHandle)
        let to = regionGridXY(handle: toHandle)
        let dx = Double(to.x - from.x) * regionSizeMetres
        let dy = Double(to.y - from.y) * regionSizeMetres
        return distanceMetres(dx: dx, dy: dy)
    }

    /// Whether the avatar has arrived at the waypoint (§6.1):
    /// live distance below the arrival radius. Same-region only —
    /// a cross-region waypoint never arrives (no position data).
    static func hasArrived(
        selfPosition: (x: Double, y: Double, z: Double),
        waypoint: MinimapWaypoint,
        currentHandle: Int64
    ) -> Bool {
        guard !waypoint.isCrossRegion(currentHandle: currentHandle) else { return false }
        let dx = waypoint.x - selfPosition.x
        let dy = waypoint.y - selfPosition.y
        let dz = waypoint.z - selfPosition.z
        let distance = (dx * dx + dy * dy + dz * dz).squareRoot()
        return distance < arrivalRadiusMetres
    }
}

// MARK: - Range rings + camera wedge (modernization pass 2, mirror cycle 141)

/// One chat-range ring (pc `Minimap.kt:321`, modernization pass 2,
/// Firestorm minimap parity): the SL voice/chat ranges drawn as
/// concentric rings around the self marker so range reads at a
/// glance. Whisper 10 / Chat 20 are the pc slice's pinned values,
/// carried verbatim; Shout is 100 m per Firestorm's source
/// (lfsimfeaturehandler.cpp mShoutRange default 100, ref 847bfc54
/// — mirror cycle 146 corrected the pc's as-shipped 96; see the
/// file header and docs/MINIMAP-RANGE-RINGS-IOS.md D141.1).
struct MinimapRangeRing: Equatable {
    /// The ring's label ("Whisper", "Chat", "Shout").
    var label: String
    /// The range in metres.
    var rangeMetres: Double

    /// The ring's label in `locale` (session 1520), keyed by
    /// the pinned chat ranges; any other ring keeps its
    /// English `label` (also the view's stable ForEach id).
    func localizedLabel(in locale: Locale) -> String {
        switch rangeMetres {
        case 10: return L10n.Shell.Minimap.ringWhisper.localized(in: locale)
        case 20: return L10n.Shell.Minimap.ringChat.localized(in: locale)
        case 100: return L10n.Shell.Minimap.ringShout.localized(in: locale)
        default: return label
        }
    }
}

/// The three rings, in pc order (whisper, chat, shout).
/// Pc `MINIMAP_RANGE_RINGS` (`Minimap.kt:323-327`), verbatim
/// except Shout: 100 m per Firestorm (cycle 146), not the pc's 96.
let minimapRangeRings: [MinimapRangeRing] = [
    MinimapRangeRing(label: "Whisper", rangeMetres: 10),
    MinimapRangeRing(label: "Chat", rangeMetres: 20),
    MinimapRangeRing(label: "Shout", rangeMetres: 100),
]

extension MinimapGeometry {
    /// A ring's radius in canvas points at `spanMetres` (same
    /// scale as `point`: `canvasSize / spanMetres` points per
    /// metre). Pc `minimapRingRadiusPx` (`Minimap.kt:330-331`),
    /// verbatim.
    static func rangeRingRadiusPx(rangeMetres: Double, spanMetres: Double, canvasSize: Double) -> Double {
        rangeMetres * (canvasSize / spanMetres)
    }

    /// The rings that fit inside the edge circle at this zoom (a
    /// ring larger than the span is not drawn, never clipped into
    /// a lie). Pc `visibleRangeRings` (`Minimap.kt:334-335`),
    /// verbatim.
    static func visibleRangeRings(spanMetres: Double, canvasSize: Double) -> [MinimapRangeRing] {
        minimapRangeRings.filter {
            rangeRingRadiusPx(rangeMetres: $0.rangeMetres, spanMetres: spanMetres, canvasSize: canvasSize) <= canvasSize / 2
        }
    }

    /// The camera's bearing on the north-up minimap, from the
    /// orbit camera's yaw: forward2d is (−sin yaw, cos yaw),
    /// whose bearing (atan2(dx, dy), clockwise from north) is
    /// exactly −yaw. Pc `cameraBearingDegrees`
    /// (`Minimap.kt:342-345`), verbatim.
    static func cameraBearingDegrees(yawRadians: Float) -> Double {
        var degrees = (-Double(yawRadians) * 180 / Double.pi).truncatingRemainder(dividingBy: 360)
        if degrees < 0 { degrees += 360 }
        return degrees
    }

    /// Derive the camera yaw in radians from `CameraStateValue.focus` minus
    /// `CameraStateValue.position` using the same convention as
    /// `cameraBearingDegrees(yawRadians:)` (`forward2d = (-sin yaw, cos yaw)`).
    /// Returns `nil` when the camera looks nearly straight up or down
    /// (`hypot(dx, dy) < 1e-4`).
    static func cameraYawRadians(from cameraState: CameraStateValue) -> Float? {
        let dx = Double(cameraState.focus.x - cameraState.position.x)
        let dy = Double(cameraState.focus.y - cameraState.position.y)
        guard hypot(dx, dy) >= 1e-4 else { return nil }
        return Float(atan2(-dx, dy))
    }

    /// A point on the canvas at `bearingDegrees` and `radiusPx`
    /// from the centre (north-up). Pc `minimapBearingPoint`
    /// (`Minimap.kt:348-351`), verbatim.
    static func bearingPoint(centre: Double, bearingDegrees: Double, radiusPx: Double) -> (x: Double, y: Double) {
        let radians = bearingDegrees * Double.pi / 180
        return (centre + radiusPx * sin(radians), centre - radiusPx * cos(radians))
    }

    /// The camera FOV wedge polygon (centre + two edge points at
    /// ±`halfAngleDegrees` around `bearingDegrees`). Pc
    /// `cameraWedgePoints` (`Minimap.kt:354-359`), verbatim
    /// (default half-angle 30°).
    static func cameraWedgePoints(centre: Double, bearingDegrees: Double, radiusPx: Double, halfAngleDegrees: Double = 30) -> [(x: Double, y: Double)] {
        [
            (centre, centre),
            bearingPoint(centre: centre, bearingDegrees: bearingDegrees - halfAngleDegrees, radiusPx: radiusPx),
            bearingPoint(centre: centre, bearingDegrees: bearingDegrees + halfAngleDegrees, radiusPx: radiusPx),
        ]
    }

    /// Projects a region-local `(x, y)` coordinate in metres (`0...256`) onto
    /// the minimap canvas using the active zoom span, self-centered offset,
    /// and map rotation heading.
    static func projectRegionPoint(
        x: Double,
        y: Double,
        selfPosition: (x: Double, y: Double),
        spanMetres: Double,
        canvasSize: Double,
        headingDegrees: Double = 0
    ) -> (x: Double, y: Double) {
        point(
            offsetDx: x - selfPosition.x,
            offsetDy: y - selfPosition.y,
            spanMetres: spanMetres,
            canvasSize: canvasSize,
            headingDegrees: headingDegrees
        )
    }

    /// Projects a parcel boundary line segment in region-local metres onto
    /// the minimap canvas using the active zoom span, self-centered offset,
    /// and map rotation heading.
    static func projectSegment(
        _ segment: MinimapParcelLineSegment,
        selfPosition: (x: Double, y: Double),
        spanMetres: Double,
        canvasSize: Double,
        headingDegrees: Double = 0
    ) -> (start: (x: Double, y: Double), end: (x: Double, y: Double)) {
        (
            start: projectRegionPoint(
                x: segment.startX,
                y: segment.startY,
                selfPosition: selfPosition,
                spanMetres: spanMetres,
                canvasSize: canvasSize,
                headingDegrees: headingDegrees
            ),
            end: projectRegionPoint(
                x: segment.endX,
                y: segment.endY,
                selfPosition: selfPosition,
                spanMetres: spanMetres,
                canvasSize: canvasSize,
                headingDegrees: headingDegrees
            )
        )
    }
}

// MARK: - Parcel Overlay (4m grid bitmask, edge extraction & revision cache)

/// Wire bitmask constants for Second Life `ParcelOverlay` (Low 196) 4-meter
/// grid cells, matching Firestorm `llparcel.h` / `llviewerparceloverlay.cpp`.
enum MinimapParcelOverlayBitmask {
    static let colorMask: UInt8 = 0x0F
    static let hiddenAvatars: UInt8 = 0x10
    static let collision: UInt8 = 0x20
    static let westLine: UInt8 = 0x40
    static let southLine: UInt8 = 0x80
}

/// Ownership category encoded in the low 4 bits (`0x0F`) of a `ParcelOverlay`
/// cell byte (`PARCEL_PUBLIC` .. `PARCEL_AUCTION`).
enum MinimapParcelOwnership: UInt8, Equatable, Hashable, Sendable {
    case publicLand = 0
    case owned = 1
    case groupOwned = 2
    case selfOwned = 3
    case forSale = 4
    case auction = 5
    case unknown = 0x0F

    init(rawBitmask: UInt8) {
        let masked = rawBitmask & MinimapParcelOverlayBitmask.colorMask
        self = MinimapParcelOwnership(rawValue: masked) ?? .unknown
    }
}

/// Decoded flags for a single 4-meter `ParcelOverlay` grid cell.
struct MinimapParcelCellFlags: Equatable, Hashable, Sendable {
    let ownership: MinimapParcelOwnership
    let hasHiddenAvatars: Bool
    let hasCollision: Bool
    let hasWestLine: Bool
    let hasSouthLine: Bool

    var isForSaleOrAuction: Bool {
        ownership == .forSale || ownership == .auction
    }

    init(rawByte: UInt8) {
        self.ownership = MinimapParcelOwnership(rawBitmask: rawByte)
        self.hasHiddenAvatars = (rawByte & MinimapParcelOverlayBitmask.hiddenAvatars) != 0
        self.hasCollision = (rawByte & MinimapParcelOverlayBitmask.collision) != 0
        self.hasWestLine = (rawByte & MinimapParcelOverlayBitmask.westLine) != 0
        self.hasSouthLine = (rawByte & MinimapParcelOverlayBitmask.southLine) != 0
    }
}

/// Immutable 4-meter parcel overlay grid for the active region carried by
/// `MinimapSnapshot`. Cells are stored in row-major order (`row * gridWidth + col`,
/// where `col` increases East and `row` increases North).
struct MinimapParcelOverlay: Equatable, Sendable {
    static let standardGridEdge = 64
    static let standardCellSizeMetres: Double = 4.0
    static let standardChunkCount = 4
    static let standardChunkSize = 1024

    var regionHandle: Int64
    var gridWidth: Int
    var gridHeight: Int
    var cellSizeMetres: Double
    var cells: [UInt8]
    var revision: Int64

    var isValid: Bool {
        gridWidth > 0
            && gridHeight > 0
            && cellSizeMetres > 0
            && cells.count >= gridWidth * gridHeight
    }

    func cellFlags(col: Int, row: Int) -> MinimapParcelCellFlags? {
        guard col >= 0, col < gridWidth, row >= 0, row < gridHeight else {
            return nil
        }
        let index = row * gridWidth + col
        guard index < cells.count else { return nil }
        return MinimapParcelCellFlags(rawByte: cells[index])
    }

    /// Reassembles multi-chunk `ParcelOverlay` payloads into a single grid
    /// matching `LLViewerParcelOverlay::uncompressLandOverlay`.
    static func reassemble(
        regionHandle: Int64,
        chunks: [(sequenceId: Int, data: [UInt8])],
        revision: Int64,
        gridWidth: Int = standardGridEdge,
        gridHeight: Int = standardGridEdge,
        cellSizeMetres: Double = standardCellSizeMetres
    ) -> MinimapParcelOverlay? {
        guard gridWidth > 0, gridHeight > 0, cellSizeMetres > 0 else { return nil }
        let totalCells = gridWidth * gridHeight
        var buffer = [UInt8](repeating: 0, count: totalCells)
        var appliedAny = false
        for chunk in chunks {
            guard chunk.sequenceId >= 0, !chunk.data.isEmpty else { continue }
            let offset = chunk.sequenceId * chunk.data.count
            guard offset >= 0, offset + chunk.data.count <= totalCells else { continue }
            buffer.replaceSubrange(offset ..< (offset + chunk.data.count), with: chunk.data)
            appliedAny = true
        }
        guard appliedAny else { return nil }
        return MinimapParcelOverlay(
            regionHandle: regionHandle,
            gridWidth: gridWidth,
            gridHeight: gridHeight,
            cellSizeMetres: cellSizeMetres,
            cells: buffer,
            revision: revision
        )
    }
}

/// A parcel border line segment in region-local metres (`0...256`).
struct MinimapParcelLineSegment: Equatable, Hashable, Sendable {
    let startX: Double
    let startY: Double
    let endX: Double
    let endY: Double
}

/// A merged rectangular run of parcel cells in region-local metres (`0...256`).
struct MinimapParcelCellRect: Equatable, Hashable, Sendable {
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double
}

/// Pre-extracted, merged parcel overlay geometry for a single revision so the
/// 1-second Mini-Map refresh does not re-parse 4,096 grid cells on every tick.
struct MinimapParcelOverlayGeometry: Equatable, Sendable {
    let regionHandle: Int64
    let revision: Int64
    let regionWidthMetres: Double
    let regionHeightMetres: Double
    let borderSegments: [MinimapParcelLineSegment]
    let forSaleCells: [MinimapParcelCellRect]
    let auctionCells: [MinimapParcelCellRect]
    let restrictedCells: [MinimapParcelCellRect]

    var isEmpty: Bool {
        borderSegments.isEmpty
            && forSaleCells.isEmpty
            && auctionCells.isEmpty
            && restrictedCells.isEmpty
    }

    static func extract(from overlay: MinimapParcelOverlay) -> MinimapParcelOverlayGeometry? {
        guard overlay.isValid else { return nil }
        let width = overlay.gridWidth
        let height = overlay.gridHeight
        let step = overlay.cellSizeMetres
        let cells = overlay.cells

        var borderSegments: [MinimapParcelLineSegment] = []
        var forSaleCells: [MinimapParcelCellRect] = []
        var auctionCells: [MinimapParcelCellRect] = []
        var restrictedCells: [MinimapParcelCellRect] = []

        // Horizontal pass per row: merge contiguous south boundary edges and
        // contiguous for-sale, auction, and restricted/ban-line cell runs.
        for row in 0 ..< height {
            let rowOffset = row * width
            let y0 = Double(row) * step
            let y1 = y0 + step

            var southRunStart: Int?
            var forSaleRunStart: Int?
            var auctionRunStart: Int?
            var restrictedRunStart: Int?

            for col in 0 ..< width {
                let raw = cells[rowOffset + col]
                let flags = MinimapParcelCellFlags(rawByte: raw)

                if flags.hasSouthLine {
                    if southRunStart == nil { southRunStart = col }
                } else if let start = southRunStart {
                    borderSegments.append(MinimapParcelLineSegment(
                        startX: Double(start) * step,
                        startY: y0,
                        endX: Double(col) * step,
                        endY: y0
                    ))
                    southRunStart = nil
                }

                if flags.ownership == .forSale {
                    if forSaleRunStart == nil { forSaleRunStart = col }
                } else if let start = forSaleRunStart {
                    forSaleCells.append(MinimapParcelCellRect(
                        minX: Double(start) * step,
                        minY: y0,
                        maxX: Double(col) * step,
                        maxY: y1
                    ))
                    forSaleRunStart = nil
                }

                if flags.ownership == .auction {
                    if auctionRunStart == nil { auctionRunStart = col }
                } else if let start = auctionRunStart {
                    auctionCells.append(MinimapParcelCellRect(
                        minX: Double(start) * step,
                        minY: y0,
                        maxX: Double(col) * step,
                        maxY: y1
                    ))
                    auctionRunStart = nil
                }

                if flags.hasCollision {
                    if restrictedRunStart == nil { restrictedRunStart = col }
                } else if let start = restrictedRunStart {
                    restrictedCells.append(MinimapParcelCellRect(
                        minX: Double(start) * step,
                        minY: y0,
                        maxX: Double(col) * step,
                        maxY: y1
                    ))
                    restrictedRunStart = nil
                }
            }

            if let start = southRunStart {
                borderSegments.append(MinimapParcelLineSegment(
                    startX: Double(start) * step,
                    startY: y0,
                    endX: Double(width) * step,
                    endY: y0
                ))
            }
            if let start = forSaleRunStart {
                forSaleCells.append(MinimapParcelCellRect(
                    minX: Double(start) * step,
                    minY: y0,
                    maxX: Double(width) * step,
                    maxY: y1
                ))
            }
            if let start = auctionRunStart {
                auctionCells.append(MinimapParcelCellRect(
                    minX: Double(start) * step,
                    minY: y0,
                    maxX: Double(width) * step,
                    maxY: y1
                ))
            }
            if let start = restrictedRunStart {
                restrictedCells.append(MinimapParcelCellRect(
                    minX: Double(start) * step,
                    minY: y0,
                    maxX: Double(width) * step,
                    maxY: y1
                ))
            }
        }

        // Vertical pass per column: merge contiguous west boundary edges.
        for col in 0 ..< width {
            let x0 = Double(col) * step
            var westRunStart: Int?

            for row in 0 ..< height {
                let raw = cells[row * width + col]
                if (raw & MinimapParcelOverlayBitmask.westLine) != 0 {
                    if westRunStart == nil { westRunStart = row }
                } else if let start = westRunStart {
                    borderSegments.append(MinimapParcelLineSegment(
                        startX: x0,
                        startY: Double(start) * step,
                        endX: x0,
                        endY: Double(row) * step
                    ))
                    westRunStart = nil
                }
            }

            if let start = westRunStart {
                borderSegments.append(MinimapParcelLineSegment(
                    startX: x0,
                    startY: Double(start) * step,
                    endX: x0,
                    endY: Double(height) * step
                ))
            }
        }

        return MinimapParcelOverlayGeometry(
            regionHandle: overlay.regionHandle,
            revision: overlay.revision,
            regionWidthMetres: Double(width) * step,
            regionHeightMetres: Double(height) * step,
            borderSegments: borderSegments,
            forSaleCells: forSaleCells,
            auctionCells: auctionCells,
            restrictedCells: restrictedCells
        )
    }
}

/// Per-revision cache for `MinimapParcelOverlayGeometry` so the 1-second
/// Mini-Map refresh cycle does not re-parse 4,096 grid cells on every tick.
final class MinimapParcelOverlayCache {
    private var cachedRegionHandle: Int64?
    private var cachedRevision: Int64?
    private var cachedGeometry: MinimapParcelOverlayGeometry?
    private(set) var rebuildCount: Int = 0

    func geometry(for overlay: MinimapParcelOverlay?) -> MinimapParcelOverlayGeometry? {
        guard let overlay, overlay.isValid else {
            invalidate()
            return nil
        }
        if cachedRegionHandle == overlay.regionHandle,
           cachedRevision == overlay.revision,
           let cachedGeometry {
            return cachedGeometry
        }
        let extracted = MinimapParcelOverlayGeometry.extract(from: overlay)
        cachedRegionHandle = overlay.regionHandle
        cachedRevision = overlay.revision
        cachedGeometry = extracted
        rebuildCount += 1
        return extracted
    }

    func invalidate() {
        cachedRegionHandle = nil
        cachedRevision = nil
        cachedGeometry = nil
    }
}

// MARK: - Snapshot (spec §3/§4.7)

/// The minimap snapshot the bridge publishes (one read per
/// refresh — the shell re-reads `lp_nearby_json` on
/// `LP_EVENT_NEARBY`, `lp_region_json` on `LP_EVENT_REGION`,
/// `lp_ping_json` on `LP_EVENT_PING`, and all three on its 1 s
/// poll; no new event kind is proposed for the minimap's refresh).
/// Nil while disconnected — the view shows the honest
/// `Not connected` state instead (§2).
struct MinimapSnapshot: Equatable {
    /// The current region name, when known.
    var regionName: String?
    /// The current region handle.
    var regionHandle: Int64
    /// The self position in region-local metres, from
    /// `RegionInfo.position`. Nil → the self marker is omitted,
    /// never `128, 128, 26` by default (map spec §3 rule).
    var selfPosition: (x: Double, y: Double, z: Double)?
    /// The markers, excluding self (self is always centred).
    /// Sorted by distance, nearest first; a marker without a
    /// distance sorts last.
    var markers: [MinimapMarker]
    /// The one waypoint slot, when set.
    var waypoint: MinimapWaypoint?
    /// Whether the grid has map tiles. OpenSim grids (osgrid,
    /// kitely, mock, local, the DEBUG-only opensim-local) never do —
    /// the vector fallback is the NORMAL rendering there, not an
    /// error state (§4.6). On SL grids the tile fetch is the
    /// follow-up (O-U79-4, the tile-host decision) — until it
    /// lands the vector fallback shows with the honest line.
    var isVectorGrid: Bool
    /// The orbit camera's yaw in radians, when a verified heading
    /// source exists — the wedge's bearing (mirror cycle 141).
    /// Nil until then: the same heading-source gap as ROTATE
    /// (`bodyYawRadians` exists in base but the compass
    /// convention is unverified), so the view draws no wedge
    /// rather than a guessed one. The bridge does not set this
    /// field — it defaults nil and the feed waits on the
    /// verified heading source.
    var cameraYawRadians: Float?
    /// Active region's 4-meter parcel overlay grid (`ParcelOverlay`, Low 196),
    /// or `nil` when not supplied for the current region.
    var parcelOverlay: MinimapParcelOverlay?

    init(
        regionName: String?,
        regionHandle: Int64,
        selfPosition: (x: Double, y: Double, z: Double)?,
        markers: [MinimapMarker],
        waypoint: MinimapWaypoint?,
        isVectorGrid: Bool,
        cameraYawRadians: Float? = nil,
        parcelOverlay: MinimapParcelOverlay? = nil
    ) {
        self.regionName = regionName
        self.regionHandle = regionHandle
        self.selfPosition = selfPosition
        self.markers = markers
        self.waypoint = waypoint
        self.isVectorGrid = isVectorGrid
        self.cameraYawRadians = cameraYawRadians
        self.parcelOverlay = parcelOverlay
    }

    static func == (lhs: MinimapSnapshot, rhs: MinimapSnapshot) -> Bool {
        let sameSelfPosition: Bool
        switch (lhs.selfPosition, rhs.selfPosition) {
        case (nil, nil):
            sameSelfPosition = true
        case let (l?, r?):
            sameSelfPosition = l.x == r.x && l.y == r.y && l.z == r.z
        default:
            sameSelfPosition = false
        }
        return lhs.regionName == rhs.regionName
            && lhs.regionHandle == rhs.regionHandle
            && sameSelfPosition
            && lhs.markers == rhs.markers
            && lhs.waypoint == rhs.waypoint
            && lhs.isVectorGrid == rhs.isVectorGrid
            && lhs.cameraYawRadians == rhs.cameraYawRadians
            && lhs.parcelOverlay == rhs.parcelOverlay
    }

    /// The status line (§2): real text only. `live minimap ·
    /// span 128 m · north-up` (or `rotated` when map rotation is
    /// active) when live; `vector grid — no map tiles on this grid`
    /// on OpenSim; never a mock count.
    func statusLine(
        zoom: MinimapZoom, rotated: Bool = false,
        hasTiles: Bool = false, locale: Locale? = nil
    ) -> String {
        let span = Int(zoom.spanMetres)
        // Session 1521: localized orientation + format when a
        // locale is threaded in; nil keeps shipped English.
        let orientation = locale.map {
            (rotated
                ? L10n.Shell.Minimap.orientationRotated
                : L10n.Shell.Minimap.orientationNorthUp).localized(in: $0)
        } ?? (rotated ? "rotated" : "north-up")
        if let locale {
            let key = isVectorGrid
                ? L10n.Shell.Minimap.statusLiveVector
                : hasTiles
                ? L10n.Shell.Minimap.statusLive
                : L10n.Shell.Minimap.statusLiveNoTiles
            return key.formatted(
                in: locale,
                values: ["span": "\(span)", "orientation": orientation]
            )
        }
        if isVectorGrid {
            return "live minimap · span \(span) m · \(orientation) · vector grid — no map tiles on this grid"
        }
        if hasTiles {
            return "live minimap · span \(span) m · \(orientation)"
        }
        return "live minimap · span \(span) m · \(orientation) · tile image not fetched yet"
    }

    /// Heading-up status line variant used when reporting explicit
    /// `heading-up` vs `north-up` orientation from `rotateWithHeading`.
    func statusLine(
        zoom: MinimapZoom, rotateWithHeading: Bool,
        locale: Locale? = nil
    ) -> String {
        let span = Int(zoom.spanMetres)
        let headingUp = rotateWithHeading && cameraYawRadians != nil
        let orientation = locale.map {
            (headingUp
                ? L10n.Shell.Minimap.orientationHeadingUp
                : L10n.Shell.Minimap.orientationNorthUp).localized(in: $0)
        } ?? (headingUp ? "heading-up" : "north-up")
        if let locale {
            let key = isVectorGrid
                ? L10n.Shell.Minimap.statusLiveVector
                : L10n.Shell.Minimap.statusLiveNoTiles
            return key.formatted(
                in: locale,
                values: ["span": "\(span)", "orientation": orientation]
            )
        }
        if isVectorGrid {
            return "live minimap · span \(span) m · \(orientation) · vector grid — no map tiles on this grid"
        }
        return "live minimap · span \(span) m · \(orientation) · tile image not fetched yet"
    }

    /// The WAYPOINT row (§2/§6.5): the own-waypoint row, shared
    /// with U-75. Same-region: `WAYPOINT · <x, y, z> · <N> m`
    /// (+ sender + type for a promoted ping); cross-region:
    /// `WAYPOINT · <region> · <N> m · <bearing>°` (§6.3).
    /// Nil when no waypoint is set — the view shows the empty
    /// state text instead (T8).
    func waypointRowText(
        hideResidentNames: Bool = false, locale: Locale? = nil
    ) -> String? {
        guard let waypoint else { return nil }
        let coords = "\(Int(waypoint.x.rounded())), \(Int(waypoint.y.rounded())), \(Int(waypoint.z.rounded()))"
        // Session 1521: localized WAYPOINT word, fallbacks and
        // row formats when a locale is threaded in; nil keeps
        // the shipped English exactly.
        let waypointWord = locale.map {
            L10n.Shell.Minimap.kindWaypoint.localized(in: $0)
        } ?? "WAYPOINT"
        if waypoint.isCrossRegion(currentHandle: regionHandle) {
            let region = waypoint.regionName ?? locale.map {
                L10n.Shell.Minimap.unknownRegion.localized(in: $0)
            } ?? "Unknown region"
            if let bearing = MinimapGeometry.regionBearingDegrees(fromHandle: regionHandle, toHandle: waypoint.regionHandle),
               let distance = MinimapGeometry.regionDistanceMetres(fromHandle: regionHandle, toHandle: waypoint.regionHandle) {
                if let locale {
                    return L10n.Shell.Minimap
                        .waypointRowRegionDistance.formatted(
                            in: locale,
                            values: [
                                "waypoint": waypointWord,
                                "region": region,
                                "distance": "\(Int(distance.rounded()))",
                                "bearing": "\(Int(bearing.rounded()))",
                            ]
                        )
                }
                return "WAYPOINT · \(region) · \(Int(distance.rounded())) m · \(Int(bearing.rounded()))°"
            }
            if let locale {
                return L10n.Shell.Minimap.waypointRowRegion
                    .formatted(
                        in: locale,
                        values: [
                            "waypoint": waypointWord,
                            "region": region,
                        ]
                    )
            }
            return "WAYPOINT · \(region)"
        }
        guard let selfPosition else {
            if let locale {
                return L10n.Shell.Minimap.waypointRowCoords
                    .formatted(
                        in: locale,
                        values: [
                            "waypoint": waypointWord,
                            "coords": coords,
                        ]
                    )
            }
            return "WAYPOINT · \(coords)"
        }
        let dx = waypoint.x - selfPosition.x
        let dy = waypoint.y - selfPosition.y
        let distance = MinimapGeometry.distanceMetres(dx: dx, dy: dy)
        // Cycle 780 (Android 66bcaac7): same-position waypoint —
        // bearing unknown, never a fabricated 0°. The row falls
        // back to the coords form (distance is zero by
        // construction); no new localized copy invented.
        guard let bearing = SamePositionBearingPolicy
            .knownBearingDegrees(dx: dx, dy: dy) else {
            if let locale {
                return L10n.Shell.Minimap.waypointRowCoords
                    .formatted(
                        in: locale,
                        values: [
                            "waypoint": waypointWord,
                            "coords": coords,
                        ]
                    )
            }
            return "WAYPOINT \u{00B7} \(coords) \u{00B7} \(Int(distance.rounded())) m"
        }
        if let sender = waypoint.sender, let type = waypoint.pingType {
            let shownSender = hideResidentNames
                ? locale.map {
                    L10n.Shell.Minimap.residentName
                        .localized(in: $0)
                } ?? "Resident"
                : sender
            if let locale {
                return L10n.Shell.Minimap.waypointRowSender
                    .formatted(
                        in: locale,
                        values: [
                            "waypoint": waypointWord,
                            "sender": shownSender,
                            "type": type,
                            "coords": coords,
                            "distance": "\(Int(distance.rounded()))",
                            "bearing": "\(Int(bearing.rounded()))",
                        ]
                    )
            }
            return "WAYPOINT · \(shownSender) \(type) \(coords) · \(Int(distance.rounded())) m · \(Int(bearing.rounded()))°"
        }
        if let locale {
            return L10n.Shell.Minimap.waypointRowDistance
                .formatted(
                    in: locale,
                    values: [
                        "waypoint": waypointWord,
                        "coords": coords,
                        "distance": "\(Int(distance.rounded()))",
                        "bearing": "\(Int(bearing.rounded()))",
                    ]
                )
        }
        return "WAYPOINT · \(coords) · \(Int(distance.rounded())) m · \(Int(bearing.rounded()))°"
    }

    /// The text-mode marker rows (§10): one row per marker —
    /// the waypoint row first, then the markers. The narrator
    /// announces the nearest marker + the waypoint distance on
    /// change (the VoiceOver shape — the rows carry explicit
    /// accessibility labels; the live-region mapping is the
    /// text-mode spec §16 follow-up).
    func textModeRows(
        hideResidentNames: Bool = false, locale: Locale? = nil
    ) -> [String] {
        var rows: [String] = []
        if let waypointRow = waypointRowText(
            hideResidentNames: hideResidentNames, locale: locale
        ) {
            rows.append(waypointRow)
        }
        for marker in markers {
            if let row = marker.textModeRow(
                hideResidentNames: hideResidentNames, locale: locale
            ) {
                rows.append(row)
            }
        }
        return rows
    }
}

// MARK: - Map MINI readout (session 1859, c990 stage landed)

/// Shared 4-field Map MINI telemetry (Android MapMiniReadout.kt):
/// REGION / POSITION / HEADING / DRAW cells plus a north-up
/// draw-distance footer. Pure values + accessibility identifiers;
/// the SwiftUI card in MinimapView is the touch/safe-area host.
/// Caller supplies localized labels (uppercased here with the
/// caller's locale, as Android does), the compass label, and
/// formats the footer from `drawMeters` with
/// `shell.minimap.mini_footer`. RLVa hideLocation redacts only
/// REGION/POSITION; HEADING/DRAW stay visible (Android verbatim).
enum MapMiniReadoutPolicy {
    static let containerIdentifier = "map_mini_readout"
    static let footerIdentifier = "map_mini_footer"
    static let footerLabelKey = "shell.minimap.mini_footer"
    // Android layout: card padding 10x8, metric label/value
    // gap 1, two rows of two equal cells, divider, footer.
    static let horizontalPadding: CGFloat = 10
    static let verticalPadding: CGFloat = 8
    static let metricGap: CGFloat = 1

    struct Cell: Equatable {
        let labelKey: String
        let label: String
        let value: String
        let identifier: String
    }

    struct Readout: Equatable {
        let cells: [Cell]
        let drawMeters: Int
    }

    static func headingText(
        headingDegrees: Int?, compassLabel: String?
    ) -> String {
        guard let headingDegrees else { return "—" }
        let normalized = ((headingDegrees % 360) + 360) % 360
        guard let compassLabel,
              !compassLabel
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
        else { return "\(normalized)°" }
        return "\(normalized)° \(compassLabel)"
    }

    // Kotlin roundToInt: nearest, ties toward +infinity.
    static func rounded(_ value: Double) -> Int {
        Int((value + 0.5).rounded(.down))
    }

    static func readout(
        regionName: String?,
        agentPosition: (x: Double, y: Double, z: Double)?,
        headingDegrees: Int?,
        compassLabel: String?,
        drawDistanceMeters: Float,
        hideLocation: Bool,
        labels: (
            region: String, position: String,
            heading: String, draw: String
        ),
        locale: Locale
    ) -> Readout {
        let regionText: String
        if hideLocation {
            regionText = "—"
        } else if let regionName,
                  !regionName
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    .isEmpty {
            regionText = regionName
        } else {
            regionText = "—"
        }
        let positionText: String
        if hideLocation {
            positionText = "—"
        } else if let agentPosition {
            positionText = "\(rounded(agentPosition.x)), "
                + "\(rounded(agentPosition.y)), "
                + "\(rounded(agentPosition.z))"
        } else {
            positionText = "—"
        }
        let drawMeters = drawDistanceMeters.isFinite
            ? rounded(Double(drawDistanceMeters)) : 0
        let cells = [
            Cell(
                labelKey: "shell.minimap.mini_region_label",
                label: labels.region.uppercased(with: locale),
                value: regionText,
                identifier: "map_mini_region"),
            Cell(
                labelKey: "shell.minimap.mini_position_label",
                label: labels.position.uppercased(with: locale),
                value: positionText,
                identifier: "map_mini_position"),
            Cell(
                labelKey: "shell.minimap.mini_heading_label",
                label: labels.heading.uppercased(with: locale),
                value: headingText(
                    headingDegrees: headingDegrees,
                    compassLabel: compassLabel),
                identifier: "map_mini_heading"),
            Cell(
                labelKey: "shell.minimap.mini_draw_label",
                label: labels.draw.uppercased(with: locale),
                value: "\(drawMeters) m",
                identifier: "map_mini_draw"),
        ]
        return Readout(cells: cells, drawMeters: drawMeters)
    }
}

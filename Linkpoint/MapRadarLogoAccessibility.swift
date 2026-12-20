// MapRadarLogoAccessibility.swift — PR #7 a11y, iOS shell-side
// piece (mirror cycle 81).
//
// Android reference: Linkpoint-Android merge PR #7
// (ccfab4bf29f1f5ef7c60a421c876864b9e5deb2d, "Fix map tile grid
// semantics, radar spatial summary, and logo 200% font scaling &
// reduced motion", 7 files: MapScreen.kt, PeopleScreens.kt,
// CrystalLoader.kt, LinkpointCrystal.kt, TeleportCrystalHero.kt,
// LinkpointLogo.kt, MapRadarLogoAccessibilityTest.kt).
//
// iOS parameters honoured (translation, never an Android copy):
// - Map grid semantics: `MapTile` and `MapGridAccessibility`
//   provide the 5x5 region tile model, centre badge label, and
//   combined VoiceOver grid description for map surfaces.
// - The radar summary is wired into the LIVE surface:
//   MinimapView's canvas accessibility label appends it
//   (summarizeMinimap, from the snapshot's markers — nearest
//   first, distances + bearings already on the markers).
// - The logo lockup is SwiftUI Text nodes, never Canvas-drawn
//   text: system fonts scale with Dynamic Type (up to the
//   accessibility sizes, 200%+) and the spec NEVER divides by the
//   scale factor — the Android bug this PR fixes (dividing by
//   scale factor) has no iOS analogue. LoginView's brand block uses
//   the lockup colours + Full-variant label.
// - Reduced motion is UIAccessibility.isReduceMotion — the iOS
//   equivalent of Android's animatorDurationScale == 0 gate. The
//   crystal/hero animation gates live here as pure functions;
//   the crystal mark itself is not drawn on iOS yet (no
//   CrystalGeometry port), so the crystal piece is defaults +
//   semantics only, honestly labelled.
// - Friends/Radar rows: Android added role = Role.Button to the
//   clickable resident rows. SwiftUI Button already exposes the
//   button trait, so no iOS change is owed — verified-already,
//   not re-landed.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator
// exists on the Linux VM where this was written. TODO(first-
// Xcode-build) pins: the radar summary announces from the minimap
// canvas, the login lockup holds at 200% Dynamic Type, and
// reduced motion freezes the crystal/hero gates.

import SwiftUI

// MARK: - Map tile grid (Android: MapScreenAccessibility)

/// One region tile in the 5 x 5 map grid, centred on the current
/// region. `center` marks the tile the avatar is standing in.
struct MapTile: Equatable, Identifiable {
    var x: Int
    var y: Int
    var center: Bool

    var id: String { "\(x),\(y)" }
}

/// The Android `MapScreenAccessibility` object, verbatim strings:
/// the grid description and the centre badge label are part of the
/// cross-platform contract, so the words match TalkBack's exactly.
enum MapGridAccessibility {
    static let gridSize = 5
    static let centerBadgeLabel = "YOU"

    /// "5 by 5 region map centered on current region <name>" —
    /// the region name when known, else "<gridX>, <gridY>". A
    /// blank name falls back to the coordinates, exactly as
    /// Android does (a whitespace-only name is not a name).
    static func formatMapGridDescription(regionName: String?, gridX: Int, gridY: Int) -> String {
        let trimmed = regionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let label = trimmed.isEmpty ? "\(gridX), \(gridY)" : trimmed
        return "\(gridSize) by \(gridSize) region map centered on current region \(label)"
    }

    /// The 5 x 5 tiles around (`gridX`, `gridY`), centre first in
    /// row-major order: row 0 is the northernmost row. The centre
    /// tile is the one at (`gridX`, `gridY`).
    static func tilesAround(gridX: Int, gridY: Int) -> [MapTile] {
        (gridY - 2 ... gridY + 2).flatMap { y in
            (gridX - 2 ... gridX + 2).map { x in
                MapTile(x: x, y: y, center: x == gridX && y == gridY)
            }
        }
    }
}

// MARK: - Radar spatial summary (Android: RadarAccessibility)

/// One nearby avatar for the radar summary: region-local metres
/// plus the precomputed distance when the session knows it — the
/// Android `NearbyAvatar` fields the summary actually reads
/// (id/name are not part of the spoken summary).
struct RadarAvatar {
    var x: Double
    var y: Double
    var z: Double
    /// Distance from self in metres, when known. Nil → computed
    /// from `selfPosition` when available, else unknown.
    var distance: Double?
    /// Resident id when the session knows it (mirror cycle 477):
    /// drives the friend/blocked breakdown in the summary. Nil
    /// (minimap markers carry no id) simply never counts.
    var id: UUID?
}

/// Geometric radar marker kind (mirror cycle 477, Android PR
/// #182 `RadarMarkerKind`): status is shape, not colour alone —
/// friend is a diamond, resident a circle, blocked a crossed
/// square (WCAG 2.2 SC 1.4.1). Blocked wins over friend.
enum RadarMarkerKind {
    case friend
    case blocked
    case resident

    /// Shape name spoken in the legend / row descriptions.
    var shapeName: String {
        switch self {
        case .friend: return "Diamond"
        case .blocked: return "Crossed square"
        case .resident: return "Circle"
        }
    }

    var spokenName: String {
        switch self {
        case .friend: return "Friend"
        case .blocked: return "Blocked"
        case .resident: return "Resident"
        }
    }

    /// Session 1522: localized shape / spoken names; a nil
    /// locale keeps the shipped English exactly.
    func shapeName(in locale: Locale?) -> String {
        guard let locale else { return shapeName }
        switch self {
        case .friend:
            return L10n.Shell.Radar.shapeDiamond.localized(in: locale)
        case .blocked:
            return L10n.Shell.Radar.shapeCrossedSquare
                .localized(in: locale)
        case .resident:
            return L10n.Shell.Radar.shapeCircle.localized(in: locale)
        }
    }

    func spokenName(in locale: Locale?) -> String {
        guard let locale else { return spokenName }
        switch self {
        case .friend:
            return L10n.Shell.Radar.spokenFriend.localized(in: locale)
        case .blocked:
            return L10n.Shell.Radar.spokenBlocked.localized(in: locale)
        case .resident:
            return L10n.Shell.Radar.spokenResident
                .localized(in: locale)
        }
    }
}

/// The Android `RadarAccessibility` object, verbatim strings and
/// verbatim math: 8-point compass bearings from Second Life
/// horizontal offsets (dx East, dy North; 0 deg = North, clockwise)
/// and the spatial summary ("Region radar: N avatars nearby,
/// nearest M meters <bearing>"). Never invents a bearing when the
/// self position is unknown.
enum RadarAccessibility {
    static let emptySummary = "Region radar: 0 other avatars nearby"

    /// Rounded metres saturating at Int bounds instead of
    /// trapping (Android saturatingRoundedMeters, b03adaae);
    /// nil only for NaN.
    static func saturatingRoundedMeters(_ meters: Double) -> Int? {
        RadarDistanceRounding.saturatingRoundedMeters(meters)
    }

    /// Rounded metres for a distance chip, or nil (unknown)
    /// for a negative/non-finite wire distance: "-5 m" is a
    /// fabricated measurement, while a genuine 0 renders as 0.
    /// Huge finite distances saturate, never trap.
    static func displayRoundedMeters(distanceMeters: Double) -> Int? {
        RadarDistanceRounding.displayRoundedMeters(
            distanceMeters: distanceMeters
        )
    }

    /// Legend sentence for the geometric markers — Android's
    /// radar_shape_legend content description, verbatim.
    static let shapeLegendLabel =
        "Radar legend: Diamond is Friend, Circle is Resident, Crossed square is Blocked, Crosshair is You"

    /// Session 1522: localized empty summary / shape legend;
    /// a nil locale keeps the shipped English exactly.
    static func emptySummary(in locale: Locale?) -> String {
        guard let locale else { return emptySummary }
        return L10n.Shell.Radar.summaryEmpty.localized(in: locale)
    }

    static func shapeLegendLabel(in locale: Locale?) -> String {
        guard let locale else { return shapeLegendLabel }
        return L10n.Shell.Radar.shapeLegend.localized(in: locale)
    }

    /// Marker classification (Android `resolveMarkerKind`):
    /// blocked (muted) takes precedence over friend.
    static func resolveMarkerKind(
        avatarId: UUID,
        friendIds: Set<UUID>,
        mutedIds: Set<UUID>
    ) -> RadarMarkerKind {
        if mutedIds.contains(avatarId) { return .blocked }
        if friendIds.contains(avatarId) { return .friend }
        return .resident
    }

    private static let compassDirections = [
        "North", "North-East", "East", "South-East",
        "South", "South-West", "West", "North-West",
    ]

    /// Maps a Second Life horizontal offset (dx East, dy North) to
    /// an 8-point compass bearing. 0 deg = North (+Y), 90 deg =
    /// East (+X). Sector boundaries sit at +/-22.5 deg around
    /// each cardinal direction.
    static func compassBearing(
        dx: Double, dy: Double, locale: Locale? = nil
    ) -> String {
        let deg = atan2(dx, dy) * 180 / Double.pi
        let normalized = ((deg.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let sector = Int(floor((normalized + 22.5) / 45.0)) % 8
        // Session 1522: localized compass word when a locale
        // is threaded in; nil keeps the shipped English.
        if let locale {
            let keys: [L10nKey] = [
                L10n.Shell.Radar.compassNorth,
                L10n.Shell.Radar.compassNorthEast,
                L10n.Shell.Radar.compassEast,
                L10n.Shell.Radar.compassSouthEast,
                L10n.Shell.Radar.compassSouth,
                L10n.Shell.Radar.compassSouthWest,
                L10n.Shell.Radar.compassWest,
                L10n.Shell.Radar.compassNorthWest,
            ]
            return keys[sector].localized(in: locale)
        }
        return compassDirections[sector]
    }

    /// The spoken radar summary. `selfPosition` is the avatar's
    /// region-local position in metres (x East, y North, z up),
    /// or nil when unknown — in that case no bearing is ever
    /// spoken and a missing distance leaves the count alone.
    static func summarizeRadar(
        avatars: [RadarAvatar],
        selfPosition: (x: Double, y: Double, z: Double)?,
        friendIds: Set<UUID> = [],
        mutedIds: Set<UUID> = [],
        locale: Locale? = nil
    ) -> String {
        // Session 1522: with a locale the whole spoken summary
        // localizes (count, role breakdown, nearest, compass);
        // nil keeps the shipped English exactly.
        if avatars.isEmpty { return emptySummary(in: locale) }
        let countLabel: String
        if let locale {
            countLabel = avatars.count == 1
                ? L10n.Shell.Radar.summaryCountOne
                .localized(in: locale)
                : L10n.Shell.Radar.summaryCountMany.formatted(
                    in: locale, values: ["count": "\(avatars.count)"]
                )
        } else {
            countLabel = avatars.count == 1
                ? "1 avatar nearby"
                : "\(avatars.count) avatars nearby"
        }
        // Friend/blocked breakdown (mirror cycle 477, Android
        // PR #182 HEAD form): friends exclude muted, blocked
        // includes friend-and-muted; joined with ", " — the
        // feature commit's list interpolation ("[1 friend, …]")
        // is a defect not copied. Nearest NAME is deliberately
        // not spoken (Android HEAD dropped it; hide-names
        // surfaces must not leak it through the summary).
        var roleBreakdown: [String] = []
        if !friendIds.isEmpty {
            let friendCount = avatars.count {
                guard let id = $0.id else { return false }
                return friendIds.contains(id) && !mutedIds.contains(id)
            }
            if friendCount > 0 {
                if let locale {
                    roleBreakdown.append(
                        friendCount == 1
                            ? L10n.Shell.Radar.summaryFriendOne
                            .localized(in: locale)
                            : L10n.Shell.Radar.summaryFriendMany
                            .formatted(
                                in: locale,
                                values: ["count": "\(friendCount)"]
                            )
                    )
                } else {
                    roleBreakdown.append(friendCount == 1 ? "1 friend" : "\(friendCount) friends")
                }
            }
        }
        if !mutedIds.isEmpty {
            let blockedCount = avatars.count {
                guard let id = $0.id else { return false }
                return mutedIds.contains(id)
            }
            if blockedCount > 0 {
                if let locale {
                    roleBreakdown.append(
                        L10n.Shell.Radar.summaryBlocked.formatted(
                            in: locale,
                            values: ["count": "\(blockedCount)"]
                        )
                    )
                } else {
                    roleBreakdown.append("\(blockedCount) blocked")
                }
            }
        }
        let roleSuffix = roleBreakdown.isEmpty
            ? "" : ", " + roleBreakdown.joined(separator: ", ")
        let selfKnown: (x: Double, y: Double, z: Double)? = {
            guard let s = selfPosition, s.x.isFinite, s.y.isFinite else { return nil }
            return s
        }()

        func effectiveDistance(_ avatar: RadarAvatar) -> Double? {
            if let d = avatar.distance, d.isFinite, d >= 0 { return d }
            guard let s = selfKnown else { return nil }
            let dx = avatar.x - s.x
            let dy = avatar.y - s.y
            if s.z.isFinite {
                let dz = avatar.z - s.z
                return hypot(hypot(dx, dy), dz)
            }
            return hypot(dx, dy)
        }

        guard let nearest = avatars.min(
            by: { (effectiveDistance($0) ?? Double.greatestFiniteMagnitude)
                < (effectiveDistance($1) ?? Double.greatestFiniteMagnitude)
            }
        ) else {
            if let locale {
                return L10n.Shell.Radar.summaryPlain.formatted(
                    in: locale,
                    values: ["count": countLabel, "roles": roleSuffix]
                )
            }
            return "Region radar: \(countLabel)\(roleSuffix)"
        }
        let nearestDistance = effectiveDistance(nearest)
        guard let s = selfKnown else {
            guard let d = nearestDistance else {
                if let locale {
                    return L10n.Shell.Radar.summaryPlain.formatted(
                        in: locale,
                        values: ["count": countLabel, "roles": roleSuffix]
                    )
                }
                return "Region radar: \(countLabel)\(roleSuffix)"
            }
            let meters = saturatingRoundedMeters(d) ?? 0
            if let locale {
                let unit = (meters == 1
                    ? L10n.Shell.Radar.meterOne
                    : L10n.Shell.Radar.meterMany
                ).localized(in: locale)
                return L10n.Shell.Radar.summaryNearest.formatted(
                    in: locale,
                    values: [
                        "count": countLabel,
                        "meters": "\(meters)",
                        "unit": unit,
                        "roles": roleSuffix,
                    ]
                )
            }
            return "Region radar: \(countLabel), nearest \(meters) \(meters == 1 ? "meter" : "meters")\(roleSuffix)"
        }
        let dx = nearest.x - s.x
        let dy = nearest.y - s.y
        let meters = saturatingRoundedMeters(
            nearestDistance ?? hypot(dx, dy)
        ) ?? 0
        let unit: String
        if let locale {
            unit = (meters == 1
                ? L10n.Shell.Radar.meterOne
                : L10n.Shell.Radar.meterMany
            ).localized(in: locale)
        } else {
            unit = meters == 1 ? "meter" : "meters"
        }
        if dx == 0 && dy == 0 {
            if let locale {
                return L10n.Shell.Radar.summaryNearestHere.formatted(
                    in: locale,
                    values: [
                        "count": countLabel,
                        "meters": "\(meters)",
                        "unit": unit,
                        "roles": roleSuffix,
                    ]
                )
            }
            return "Region radar: \(countLabel), nearest \(meters) \(unit) at current position\(roleSuffix)"
        }
        if let locale {
            return L10n.Shell.Radar.summaryNearestBearing.formatted(
                in: locale,
                values: [
                    "count": countLabel,
                    "meters": "\(meters)",
                    "unit": unit,
                    "bearing": compassBearing(
                        dx: dx, dy: dy, locale: locale
                    ),
                    "roles": roleSuffix,
                ]
            )
        }
        return "Region radar: \(countLabel), nearest \(meters) \(unit) \(compassBearing(dx: dx, dy: dy))\(roleSuffix)"
    }

    /// Adapter for the live surface: the minimap snapshot's
    /// markers (self excluded already, nearest first) become radar
    /// avatars — avatar kinds only (friend / other / party / self
    /// marker); ping pins and the waypoint flag are NOT avatars
    /// and are filtered out. The snapshot's self position is the
    /// origin. The summary is appended to the minimap canvas label
    /// by MinimapView — it is the same string Android announces
    /// from its radar canvas.
    static func summarizeMinimap(
        _ snapshot: MinimapSnapshot, locale: Locale? = nil
    ) -> String {
        let avatars = snapshot.markers
            .filter { [.selfMarker, .friend, .other, .party].contains($0.kind) }
            .map {
                RadarAvatar(x: $0.x, y: $0.y, z: $0.z, distance: $0.distanceMetres)
            }
        return summarizeRadar(
            avatars: avatars,
            selfPosition: snapshot.selfPosition,
            locale: locale
        )
    }
}

// MARK: - Logo lockup + reduced motion (Android: LinkpointLogoSpec)

/// The Android `LinkpointLogoSpec` pure helpers, in iOS terms:
/// Dynamic Type replaces Android's font scaling, and
/// UIAccessibility.isReduceMotion replaces animatorDurationScale.
/// The lockup text is SwiftUI Text nodes (never Canvas-drawn), so
/// 200% scaling wraps instead of clipping — and the sizes are
/// computed from the container width WITHOUT dividing by the
/// scale factor, which is exactly the bug PR #7 fixes on Android.
enum LinkpointLogoSpec {
    static let defaultContentDescription = "Linkpoint logo"
    static let defaultFullContentDescription = "Linkpoint, SecondLife Communicator"

    /// Session 1523: localized default descriptions; a nil
    /// locale keeps the shipped English exactly. (The older
    /// chrome.linkpoint_logo catalog entry carries picker
    /// "Option:" prefixes in several locales, so the spoken
    /// description gets its own clean shell.logo.* keys.)
    static func defaultContentDescription(
        in locale: Locale?
    ) -> String {
        guard let locale else { return defaultContentDescription }
        return L10n.Shell.Logo.defaultDescription
            .localized(in: locale)
    }

    static func defaultFullContentDescription(
        in locale: Locale?
    ) -> String {
        guard let locale else { return defaultFullContentDescription }
        return L10n.Shell.Logo.fullDescription.localized(in: locale)
    }

    static let lockupTitle = "LINKPOINT"
    static let lockupSubtitle = "SECONDLIFE COMMUNICATOR"

    /// Pure reduced-motion gate: false when `animated` is false or
    /// the system reduced-motion setting is on. The live value is
    /// `UIAccessibility.isReduceMotion`; the parameter keeps the
    /// gate unit-testable without the accessibility runtime.
    static func shouldAnimate(animated: Bool, reduceMotion: Bool) -> Bool {
        animated && !reduceMotion
    }

    /// The live reduced-motion value for the gate above.
    static var reduceMotionEnabled: Bool { PlatformBridge.isReduceMotionEnabled }

    /// Resolves the accessible description for a variant:
    /// - nil stays nil, so a decorative logo beside a "Linkpoint"
    ///   heading emits no duplicate VoiceOver stop.
    /// - The default "Linkpoint logo" upgrades to "Linkpoint,
    ///   SecondLife Communicator" for the Full variant.
    static func resolveContentDescription(
        variant: LinkpointLogoVariant,
        contentDescription: String?,
        locale: Locale? = nil
    ) -> String? {
        guard let contentDescription else { return nil }
        // Session 1523: the shipped English default (or its
        // localized form) resolves in the caller's locale;
        // custom descriptions pass through untouched, and a
        // nil locale keeps the shipped English exactly.
        if contentDescription == defaultContentDescription
            || contentDescription
                == defaultContentDescription(in: locale) {
            return variant == .full
                ? defaultFullContentDescription(in: locale)
                : defaultContentDescription(in: locale)
        }
        return contentDescription
    }

    /// Resolves the lockup title & subtitle colours from the
    /// theme text tokens (ink / ink2), enforcing WCAG AA >= 4.5:1
    /// text contrast against both `bg` and `surf`. The inputs are
    /// the scheme's onSurface / onSurfaceVariant — the same slots
    /// Android's `LinkpointLogoColours` carries as ink / ink2.
    static func resolveLockupTextColours(
        ink: LinkpointRGB, ink2: LinkpointRGB,
        bg: LinkpointRGB, surf: LinkpointRGB
    ) -> (title: LinkpointRGB, subtitle: LinkpointRGB) {
        let title = ColorContrast.ensureMinContrastAgainstBoth(
            ink, bg1: bg, bg2: surf, minRatio: ColorContrast.wcagAAText
        )
        let subtitle = ColorContrast.ensureMinContrastAgainstBoth(
            ink2, bg1: bg, bg2: surf, minRatio: ColorContrast.wcagAAText
        )
        return (title, subtitle)
    }

    /// Lockup base font sizes in points from the container width
    /// in points, WITHOUT dividing by the Dynamic Type scale —
    /// SwiftUI system fonts scale linearly with the user's text
    /// size, so a 200% setting doubles the rendered text exactly
    /// (the Android test pins the same doubling in px).
    /// Title: width * 0.074, clamped to [14, 28]; subtitle:
    /// width * 0.043, clamped to [11, 16]. A non-positive or
    /// unbounded width falls back to 256 pt.
    static func lockupFontSizes(containerWidth: CGFloat) -> (title: CGFloat, subtitle: CGFloat) {
        let effectiveWidth: CGFloat = (containerWidth.isFinite && containerWidth > 0) ? containerWidth : 256
        let title = min(max(effectiveWidth * 0.074, 14), 28)
        let subtitle = min(max(effectiveWidth * 0.043, 11), 16)
        return (title, subtitle)
    }

    /// Effective rendered size of a base size at a Dynamic Type
    /// scale factor (1.0 = 100%, 2.0 = 200%): linear, no division
    /// — the mirror of Android's `scaledTextPx`.
    static func scaledTextSize(_ baseSize: CGFloat, dynamicTypeScale: CGFloat) -> CGFloat {
        baseSize * dynamicTypeScale
    }
}

/// The logo mark variants. The mark itself is not drawn on iOS
/// yet (no CrystalGeometry port); the variant only drives the
/// lockup semantics and layout, exactly as Android's enum does.
enum LinkpointLogoVariant {
    case mark
    case full
}

// MARK: - Crystal defaults + semantics (Android: crystal/*)

/// The Android `CrystalLoaderDefaults`: the converged static
/// frame progress (1.0) used when reduced motion is on, the
/// default "Loading" description, and the reduced-motion gate.
/// The crystal mark is not drawn on iOS yet; these are the
/// semantics + gate the loader will use when it lands.
enum CrystalLoaderDefaults {
    static let defaultContentDescription = "Loading"

    /// Session 1523: localized form; nil keeps English.
    static func defaultContentDescription(
        in locale: Locale?
    ) -> String {
        guard let locale else { return defaultContentDescription }
        return L10n.Shell.Logo.crystalLoading.localized(in: locale)
    }

    static let staticConvergenceProgress: Float = 1

    /// Pure gate: the loader renders the converged static frame
    /// (progress 1.0, no infinite transition) when reduced motion
    /// is on. The live value is `UIAccessibility.isReduceMotion`.
    static func shouldAnimate(reduceMotion: Bool) -> Bool { !reduceMotion }
}

/// The Android `LinkpointCrystalDefaults`: the crystal brand mark
/// description and its animation gate (animated flag AND no
/// reduced motion — either one off freezes the orbiting motes at
/// angle 0).
enum LinkpointCrystalDefaults {
    static let defaultContentDescription = "Linkpoint crystal logo"

    /// Session 1523: localized form; nil keeps English.
    static func defaultContentDescription(
        in locale: Locale?
    ) -> String {
        guard let locale else { return defaultContentDescription }
        return L10n.Shell.Logo.crystalDescription
            .localized(in: locale)
    }

    static func shouldAnimate(animated: Bool, reduceMotion: Bool) -> Bool {
        animated && !reduceMotion
    }
}

/// The Android `TeleportCrystalHeroDefaults` description: the hero
/// is the teleport-progress crystal, so its VoiceOver stop names
/// the transition, not the brand.
enum TeleportCrystalHeroDefaults {
    static let defaultContentDescription = "Teleport transition progress"

    /// Session 1523: localized form; nil keeps English.
    static func defaultContentDescription(
        in locale: Locale?
    ) -> String {
        guard let locale else { return defaultContentDescription }
        return L10n.Shell.Logo.teleportHeroDescription
            .localized(in: locale)
    }
}

extension View {
    /// The Android `crystalImageSemantics` modifier, in SwiftUI
    /// terms: a described crystal is ONE image-role stop; a nil
    /// description hides it entirely (decorative use).
    func crystalImageSemantics(_ contentDescription: String?) -> some View {
        Group {
            if let contentDescription {
                self
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(contentDescription)
                    .accessibilityAddTraits(.isImage)
            } else {
                self.accessibilityHidden(true)
            }
        }
    }
}

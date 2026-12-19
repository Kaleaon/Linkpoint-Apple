import Foundation

/// Mirror cycle 765 (iOS): Android `RadarElevationLogic`
/// (PeopleScreens.kt, localized 16-point bearings in 261c7255).
/// Distinct from the 8-point spoken summary in
/// `RadarAccessibility.compassBearing` — this is the per-avatar
/// badge bearing + elevation delta. iOS parameters: pure policy,
/// VoiceOver label composed by the host row; no macOS window/menu
/// state. UNVERIFIED-ON-APPLE (no Xcode in sandbox).
enum RadarElevationPolicy {
    /// 16 compass points clockwise from North, localized via
    /// L10n.Shell.Radar compass keys (Android
    /// `social_radar_compass_*` values x11 locales; the 8
    /// intercardinal keys landed s1602, the other 8 in s1522).
    // Private: only compassPoint(dx:dy:locale:) reads it; a
    // public symbol trips the unwired-policy ratchet.
    private static let compassKeys: [L10nKey] = [
        L10n.Shell.Radar.compassNorth, L10n.Shell.Radar.compassNorthNorthEast,
        L10n.Shell.Radar.compassNorthEast, L10n.Shell.Radar.compassEastNorthEast,
        L10n.Shell.Radar.compassEast, L10n.Shell.Radar.compassEastSouthEast,
        L10n.Shell.Radar.compassSouthEast, L10n.Shell.Radar.compassSouthSouthEast,
        L10n.Shell.Radar.compassSouth, L10n.Shell.Radar.compassSouthSouthWest,
        L10n.Shell.Radar.compassSouthWest, L10n.Shell.Radar.compassWestSouthWest,
        L10n.Shell.Radar.compassWest, L10n.Shell.Radar.compassWestNorthWest,
        L10n.Shell.Radar.compassNorthWest, L10n.Shell.Radar.compassNorthNorthWest,
    ]

    /// 16-point bearing for an SL horizontal offset (dx East,
    /// dy North; 0 deg = North, clockwise, 22.5 deg sectors,
    /// boundaries at +/-11.25 deg). Nil when non-finite — never a
    /// fabricated North. Zero offset is North (Android contract;
    /// the spoken summary separately says "at current position").
    static func compassPoint(
        dx: Double, dy: Double, locale: Locale = Locale(identifier: "en")
    ) -> String? {
        guard dx.isFinite, dy.isFinite else { return nil }
        if dx == 0 && dy == 0 { return compassKeys[0].localized(in: locale) }
        let deg = (atan2(dx, dy) * 180 / Double.pi + 360)
            .truncatingRemainder(dividingBy: 360)
        let index = Int((deg + 11.25) / 22.5) % compassKeys.count
        return compassKeys[index].localized(in: locale)
    }

    /// Rounded elevation delta (target - self), nil when either
    /// altitude is NaN (unknown, badge hidden). Infinite or
    /// overflowing deltas saturate via the c764
    /// `RadarAccessibility.saturatingRoundedMeters` — wire values
    /// must not trap.
    static func elevationDeltaMeters(targetZ: Double, selfZ: Double) -> Int? {
        RadarAccessibility.saturatingRoundedMeters(targetZ - selfZ)
    }

    /// Badge text: "+Nm" above, "-Nm" below, localized level
    /// word at 0 (Android `radar_elevation_level` x11, s1603),
    /// em dash when hidden by RLVa or unknown.
    static func badgeLabel(
        deltaMeters: Int?, hideLocation: Bool,
        locale: Locale = Locale(identifier: "en")
    ) -> String {
        if hideLocation || deltaMeters == nil { return "—" }
        guard let delta = deltaMeters else { return "—" }
        if delta > 0 { return "+\(delta)m" }
        if delta < 0 { return "\(delta)m" }
        return L10n.Shell.Radar.elevationLevel.localized(in: locale)
    }
}

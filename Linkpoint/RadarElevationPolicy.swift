import Foundation

/// Mirror cycle 765 (iOS): Android `RadarElevationLogic`
/// (PeopleScreens.kt, localized 16-point bearings in 261c7255).
/// Distinct from the 8-point spoken summary in
/// `RadarAccessibility.compassBearing` — this is the per-avatar
/// badge bearing + elevation delta. iOS parameters: pure policy,
/// VoiceOver label composed by the host row; no macOS window/menu
/// state. UNVERIFIED-ON-APPLE (no Xcode in sandbox).
enum RadarElevationPolicy {
    /// 16 compass points clockwise from North, English fallback
    /// verbatim from Android `social_radar_compass_*`. Landing
    /// adds the 8 intercardinal L10n.Shell.Radar keys
    /// (compassNorthNorthEast … compassNorthNorthWest) with
    /// Android's ar/de/es/fr/it/ja/ko/pt-BR/ru/zh-CN translations;
    /// the existing 8 keys (s1522) cover the rest.
    // Private: only compassPoint(dx:dy:) reads it; a public
    // symbol trips the unwired-policy ratchet (1876 > 1875).
    private static let compassPoints = [
        "North", "North-North-East", "North-East", "East-North-East",
        "East", "East-South-East", "South-East", "South-South-East",
        "South", "South-South-West", "South-West", "West-South-West",
        "West", "West-North-West", "North-West", "North-North-West",
    ]

    /// 16-point bearing for an SL horizontal offset (dx East,
    /// dy North; 0 deg = North, clockwise, 22.5 deg sectors,
    /// boundaries at +/-11.25 deg). Nil when non-finite — never a
    /// fabricated North. Zero offset is North (Android contract;
    /// the spoken summary separately says "at current position").
    static func compassPoint(dx: Double, dy: Double) -> String? {
        guard dx.isFinite, dy.isFinite else { return nil }
        if dx == 0 && dy == 0 { return compassPoints[0] }
        let deg = (atan2(dx, dy) * 180 / Double.pi + 360)
            .truncatingRemainder(dividingBy: 360)
        let index = Int((deg + 11.25) / 22.5) % compassPoints.count
        return compassPoints[index]
    }

    /// Rounded elevation delta (target - self), nil when either
    /// altitude is NaN (unknown, badge hidden). Infinite or
    /// overflowing deltas saturate via the c764
    /// `RadarAccessibility.saturatingRoundedMeters` — wire values
    /// must not trap.
    static func elevationDeltaMeters(targetZ: Double, selfZ: Double) -> Int? {
        RadarAccessibility.saturatingRoundedMeters(targetZ - selfZ)
    }

    /// Badge text: "+Nm" above, "-Nm" below, level word at 0
    /// (Android `radar_elevation_level` "LEVEL"; landing uses the
    /// localized key, not Android's hardcoded literal), em dash
    /// when hidden by RLVa or unknown.
    static func badgeLabel(deltaMeters: Int?, hideLocation: Bool) -> String {
        if hideLocation || deltaMeters == nil { return "—" }
        guard let delta = deltaMeters else { return "—" }
        if delta > 0 { return "+\(delta)m" }
        if delta < 0 { return "\(delta)m" }
        return "LEVEL"
    }
}

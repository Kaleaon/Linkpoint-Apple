// Linkpoint for iOS — same-position bearing policy (mirror cycle 772,
// landed wired in cycle 780).
//
// Android 66bcaac7: a target at the reference position has no
// direction; atan2(0, 0) must not fall through to North. Both
// Android bearing helpers now return null for a zero offset, like
// the non-finite case, and call sites omit the bearing.
//
// iOS audit at 5289e648: RadarScreenModel's summary already says
// "at current position" for a zero offset, but
// MinimapGeometry.bearingDegrees(dx:dy:) is non-optional —
// bearingDegrees(0, 0) == 0 (North) — and the waypoint row prints
// that fabricated "0°" when the waypoint is where the avatar
// stands. This pure policy is the optional-bearing decision the
// host adopts at those call sites (iOS parameters: VoiceOver /
// text-mode rows omit the bearing segment, distance still shown;
// no new localized copy is invented).

import Foundation

enum SamePositionBearingPolicy {
    /// Bearing in degrees [0, 360), 0 = North (+Y), clockwise
    /// (atan2(dx, dy), matching MinimapGeometry). Nil when the
    /// offset is zero (same position: direction undefined, never
    /// North) or non-finite (no bearing is known).
    static func knownBearingDegrees(dx: Double, dy: Double) -> Double? {
        guard dx.isFinite, dy.isFinite else { return nil }
        guard dx != 0 || dy != 0 else { return nil }
        var degrees = atan2(dx, dy) * 180 / Double.pi
        if degrees < 0 { degrees += 360 }
        return degrees
    }

    /// Whether a row may show a bearing segment for this offset.
    /// Distance is unaffected: a same-position target still shows
    /// its (zero) distance, just no direction.
    static func showsBearing(dx: Double, dy: Double) -> Bool {
        knownBearingDegrees(dx: dx, dy: dy) != nil
    }
}

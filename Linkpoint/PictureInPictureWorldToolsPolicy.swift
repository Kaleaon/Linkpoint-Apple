// Linkpoint for iOS - PiP toggle placement (mirror cycles
// 777 staged / 781 landed wired).
// Android 03008bcd "PiP toggle moves into World Tools":
// removed from GraphicsSettingsSection, WorldScreen chip
// labels world_tools_pip="PiP" / world_tools_pip_on="PiP - ON"
// (middle dot in source). iOS at f6e63b02: PictureInPicturePolicy
// (c513) exists with settings toggle tag, WorldToolsMenu has
// no PiP item. This policy moves placement only; eligibility,
// setting key/default, caps and sample-buffer gate unchanged.
// iOS parameters: touch chip >=44pt in single-window World
// Tools sheet/drawer, safe areas owned by shell, VoiceOver
// label follows confirmed state, strict lifecycle unchanged.
// Pure Foundation. UNVERIFIED-ON-APPLE.
import Foundation

enum PictureInPictureWorldToolsPolicy {
    enum Placement: Equatable { case worldTools }
    static let placement: Placement = .worldTools
    static let settingKey = PictureInPicturePolicy.settingKey
    static let defaultEnabled = PictureInPicturePolicy.settingDefaultEnabled
    static let minTouchTargetPt: Double = 44
    static let chipTestTag = "world_tools_pip_chip"

    /// Catalog keys for the chip label (Android 6313d525
    /// world_tools_pip / world_tools_pip_on, translated in all
    /// tier-1 locales; en source stays PiP / PiP \u{00B7} ON).
    /// The view resolves these with String(localized:locale:)
    /// so the app bundle's Localizable.xcstrings governs.
    static let labelKey = "shell.world_tools.pip"
    static let labelOnKey = "shell.world_tools.pip_on"

    static func labelKey(enabled: Bool) -> String {
        enabled ? labelOnKey : labelKey
    }

    /// English source label; localized rendering goes through
    /// labelKey(enabled:) + the string catalog.
    static func label(enabled: Bool) -> String {
        enabled ? "PiP \u{00B7} ON" : "PiP"
    }

    /// Tap reports intent; label/state flip only on host confirm
    /// (same rule as WorldToolsMenu quick-touch).
    static func requestedEnabled(current: Bool) -> Bool { !current }

    /// Chip always present in World Tools; unavailable reason is
    /// surfaced, never silently hidden or faked eligible.
    enum Availability: Equatable {
        case available
        case deviceUnsupported
        case sampleBufferSourceMissing
    }

    static func availability(
        deviceSupported: Bool,
        hasSampleBufferSource: Bool
    ) -> Availability {
        if !deviceSupported { return .deviceUnsupported }
        if !hasSampleBufferSource { return .sampleBufferSourceMissing }
        return .available
    }

    static func isEligible(
        connectionState: PictureInPicturePolicy.ConnectionState,
        activeTab: PictureInPicturePolicy.AppTab,
        settingEnabled: Bool,
        deviceSupported: Bool,
        hasSampleBufferSource: Bool
    ) -> Bool {
        PictureInPicturePolicy.isEligible(
            connectionState: connectionState,
            activeTab: activeTab,
            settingEnabled: settingEnabled,
            deviceSupported: deviceSupported,
            hasSampleBufferSource: hasSampleBufferSource)
    }
}

// ParcelStatusBarPolicy.swift — Pure-Swift projection of live parcel identity,
// restriction flags, optional maturity/avatar visibility, RLVa/Privacy Shield
// location masking, and SLURL generation shared across the 3D viewport HUD and
// Desktop Mode chrome.

import Foundation

/// Active parcel restriction or combat status surfaced on the shared parcel
/// status bar (matching Second Life / Firestorm `LLPanelTopInfoBar` seven-icon
/// semantics).
enum ParcelRestrictionKind: String, CaseIterable, Equatable, Hashable, Identifiable, Sendable {
    case noFly = "no_fly"
    case noBuild = "no_build"
    case noScripts = "no_scripts"
    case noPush = "no_push"
    case damage = "damage"
    case noVoice = "no_voice"
    case hiddenAvatars = "hidden_avatars"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .noFly:
            return "nosign"
        case .noBuild:
            return "hammer"
        case .noScripts:
            return "scroll"
        case .noPush:
            return "hand.raised.slash"
        case .damage:
            return "heart.slash"
        case .noVoice:
            return "mic.slash"
        case .hiddenAvatars:
            return "eye.slash"
        }
    }

    var statusRole: LinkpointStatusRole {
        switch self {
        case .damage:
            return .error
        case .noFly, .noBuild, .noScripts, .noPush, .noVoice:
            return .warning
        case .hiddenAvatars:
            return .neutral
        }
    }

    var labelKey: L10nKey {
        switch self {
        case .noFly:
            return L10n.Parcel.statusBarRestrictionNoFly
        case .noBuild:
            return L10n.Parcel.statusBarRestrictionNoBuild
        case .noScripts:
            return L10n.Parcel.statusBarRestrictionNoScripts
        case .noPush:
            return L10n.Parcel.statusBarRestrictionNoPush
        case .damage:
            return L10n.Parcel.statusBarRestrictionDamage
        case .noVoice:
            return L10n.Parcel.statusBarRestrictionNoVoice
        case .hiddenAvatars:
            return L10n.Parcel.statusBarRestrictionHiddenAvatars
        }
    }

    var descriptionKey: L10nKey {
        switch self {
        case .noFly:
            return L10n.Parcel.statusBarRestrictionNoFlyDesc
        case .noBuild:
            return L10n.Parcel.statusBarRestrictionNoBuildDesc
        case .noScripts:
            return L10n.Parcel.statusBarRestrictionNoScriptsDesc
        case .noPush:
            return L10n.Parcel.statusBarRestrictionNoPushDesc
        case .damage:
            return L10n.Parcel.statusBarRestrictionDamageDesc
        case .noVoice:
            return L10n.Parcel.statusBarRestrictionNoVoiceDesc
        case .hiddenAvatars:
            return L10n.Parcel.statusBarRestrictionHiddenAvatarsDesc
        }
    }
}

/// Localized badge model for a single active parcel restriction.
struct ParcelRestrictionBadge: Equatable, Hashable, Identifiable, Sendable {
    let kind: ParcelRestrictionKind
    let systemImage: String
    let shortLabel: String
    let explanation: String
    let accessibilityLabel: String
    let statusRole: LinkpointStatusRole

    var id: String { kind.rawValue }
}

/// Pure-Swift presentation model consumed by both `ViewportParcelStatusPill`
/// (3D viewport HUD) and `DesktopMenuBarView.telemetryStrip` (Desktop Mode).
struct ParcelStatusBarPresentation: Equatable, Sendable {
    let parcelName: String?
    let regionName: String?
    let regionMaturity: String?
    let primaryLocationText: String
    let secondaryRegionText: String?
    let desktopLocationText: String
    let restrictions: [ParcelRestrictionBadge]
    let isLocationHidden: Bool
    let canOpenParcelInfo: Bool
    let schemeSlurl: String?
    let httpsMapSlurl: String?
    let canCopySlurl: Bool
    let accessibilitySummary: String

    /// Preferred SLURL copied by single-tap Copy SLURL actions.
    var primaryCopySlurl: String? {
        schemeSlurl ?? httpsMapSlurl
    }
}

/// Shared policy projecting live parcel, region, position, and privacy gate
/// state into `ParcelStatusBarPresentation`.
enum ParcelStatusBarPolicy {
    static let minTouchTargetPt: Double = 44

    static let viewportPillIdentifier = "viewport_parcel_status_pill"
    static let openParcelButtonIdentifier = "viewport_parcel_status_open_info"
    static let copySlurlButtonIdentifier = "viewport_parcel_status_copy_slurl"
    static let desktopParcelButtonIdentifier = "desktop_status_parcel_info"
    static let desktopCopySlurlIdentifier = "desktop_status_copy_slurl"

    static func restrictionBadgeIdentifier(_ kind: ParcelRestrictionKind) -> String {
        "viewport_parcel_restriction_\(kind.rawValue)"
    }

    static func desktopRestrictionBadgeIdentifier(_ kind: ParcelRestrictionKind) -> String {
        "desktop_parcel_restriction_\(kind.rawValue)"
    }

    /// Visibility gate for `ViewportParcelStatusPill` in `WorldViewportHostView`:
    /// visible only while connected, outside Zen mode, with the top essentials
    /// bar enabled, and not suppressed for clean snapshot capture.
    static func shouldShowViewportPill(
        isConnected: Bool,
        zenMode: Bool,
        showTopEssentialsBar: Bool,
        suppressForSnapshot: Bool
    ) -> Bool {
        isConnected && !zenMode && showTopEssentialsBar && !suppressForSnapshot
    }

    /// Decodes the six `ParcelFlags` restriction badges plus the optional
    /// seventh Hidden Avatars badge (emitted strictly when `seeAvatars == false`).
    private static func decodeRestrictions(
        parcel: ParcelSnapshot?,
        locale: Locale = .current
    ) -> [ParcelRestrictionBadge] {
        guard let parcel else { return [] }
        var activeKinds: [ParcelRestrictionKind] = []

        if let flags = parcel.flags {
            if (flags & ParcelFlags.allowFly) == 0 {
                activeKinds.append(.noFly)
            }
            if (flags & ParcelFlags.createObjects) == 0 {
                activeKinds.append(.noBuild)
            }
            if (flags & ParcelFlags.allowOtherScripts) == 0 {
                activeKinds.append(.noScripts)
            }
            if (flags & ParcelFlags.restrictPushObject) != 0 {
                activeKinds.append(.noPush)
            }
            if (flags & ParcelFlags.allowDamage) != 0 {
                activeKinds.append(.damage)
            }
            if (flags & ParcelFlags.allowVoiceChat) == 0 {
                activeKinds.append(.noVoice)
            }
        }

        if parcel.seeAvatars == false {
            activeKinds.append(.hiddenAvatars)
        }

        return activeKinds.map { kind in
            let label = kind.labelKey.localized(in: locale)
            let explanation = kind.descriptionKey.localized(in: locale)
            return ParcelRestrictionBadge(
                kind: kind,
                systemImage: kind.systemImage,
                shortLabel: label,
                explanation: explanation,
                accessibilityLabel: "\(label). \(explanation)",
                statusRole: kind.statusRole
            )
        }
    }

    /// Projects parcel, region, optional maturity, optional coordinates, and
    /// effective `hideLocation` gate (`RLVa @showloc` OR Privacy Shield) into a
    /// `ParcelStatusBarPresentation`.
    static func presentation(
        parcel: ParcelSnapshot?,
        regionName: String?,
        regionMaturity: String? = nil,
        selfPosition: (x: Double, y: Double, z: Double)? = nil,
        hideLocation: Bool,
        locale: Locale = .current
    ) -> ParcelStatusBarPresentation {
        let restrictions = decodeRestrictions(parcel: parcel, locale: locale)

        if hideLocation {
            let maskedLabel = L10n.Parcel.statusBarLocationHidden.localized(in: locale)
            return ParcelStatusBarPresentation(
                parcelName: nil,
                regionName: nil,
                regionMaturity: nil,
                primaryLocationText: maskedLabel,
                secondaryRegionText: nil,
                desktopLocationText: maskedLabel,
                restrictions: restrictions,
                isLocationHidden: true,
                canOpenParcelInfo: false,
                schemeSlurl: nil,
                httpsMapSlurl: nil,
                canCopySlurl: false,
                accessibilitySummary: maskedLabel
            )
        }

        let trimmedRegion = trimmedNonEmpty(regionName)
        let trimmedMaturity = trimmedNonEmpty(regionMaturity)
        let trimmedParcel = trimmedNonEmpty(parcel?.name)
            ?? parcel.map { L10n.Parcel.parcelFallbackWithId.formatted(in: locale, ["v1": "\($0.localId)"]) }

        let primaryLocationText = trimmedParcel ?? trimmedRegion ?? "\u{2014}"
        let secondaryRegionText: String? = {
            guard let trimmedRegion, trimmedParcel != nil, trimmedRegion != trimmedParcel else {
                return nil
            }
            return trimmedRegion
        }()

        let regionWithMaturity: String? = {
            guard let trimmedRegion else {
                return trimmedMaturity.map { "\u{2014} [\($0)]" }
            }
            return trimmedMaturity.map { "\(trimmedRegion) [\($0)]" } ?? trimmedRegion
        }()

        let desktopLocationText: String = {
            switch (regionWithMaturity, trimmedParcel) {
            case (let regionText?, let parcelText?) where parcelText != trimmedRegion:
                return "\(regionText) \u{2022} \(parcelText)"
            case (let regionText?, _):
                return regionText
            case (nil, let parcelText?):
                return parcelText
            case (nil, nil):
                return "\u{2014}"
            }
        }()

        let slurlX: Int
        let slurlY: Int
        let slurlZ: Int
        if let pos = selfPosition {
            slurlX = Int(pos.x.rounded())
            slurlY = Int(pos.y.rounded())
            slurlZ = Int(pos.z.rounded())
        } else {
            slurlX = EventSlurlBuilder.defaultX
            slurlY = EventSlurlBuilder.defaultY
            slurlZ = EventSlurlBuilder.defaultZ
        }

        let schemeSlurl = trimmedRegion.flatMap {
            EventSlurlBuilder.schemeSlurl(region: $0, x: slurlX, y: slurlY, z: slurlZ)
        }
        let httpsMapSlurl = trimmedRegion.flatMap {
            EventSlurlBuilder.httpsMapSlurl(region: $0, x: slurlX, y: slurlY, z: slurlZ)
        }
        let canCopySlurl = schemeSlurl != nil || httpsMapSlurl != nil
        let canOpenParcelInfo = parcel != nil || trimmedRegion != nil

        let summaryLocation = desktopLocationText
        let accessibilitySummary = L10n.Parcel.statusBarOpenInfoA11y.formatted(
            in: locale,
            ["location": summaryLocation]
        )

        return ParcelStatusBarPresentation(
            parcelName: trimmedParcel,
            regionName: trimmedRegion,
            regionMaturity: trimmedMaturity,
            primaryLocationText: primaryLocationText,
            secondaryRegionText: secondaryRegionText,
            desktopLocationText: desktopLocationText,
            restrictions: restrictions,
            isLocationHidden: false,
            canOpenParcelInfo: canOpenParcelInfo,
            schemeSlurl: schemeSlurl,
            httpsMapSlurl: httpsMapSlurl,
            canCopySlurl: canCopySlurl,
            accessibilitySummary: accessibilitySummary
        )
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

import Foundation
@testable import LinkpointCore
import XCTest

final class ParcelStatusBarPolicyTests: XCTestCase {
    private let english = Locale(identifier: "en")
    private let french = Locale(identifier: "fr")

    /// All permissive bits set and no restrictive bits set (0 active restrictions).
    private let fullyPermissiveFlags: UInt32 =
        ParcelFlags.allowFly
            | ParcelFlags.createObjects
            | ParcelFlags.allowOtherScripts
            | ParcelFlags.allowVoiceChat

    private func decodedRestrictions(
        for parcel: ParcelSnapshot?,
        locale: Locale = Locale(identifier: "en")
    ) -> [ParcelRestrictionBadge] {
        ParcelStatusBarPolicy.presentation(
            parcel: parcel,
            regionName: nil,
            hideLocation: false,
            locale: locale
        ).restrictions
    }

    func testDecodeRestrictionsPermissiveParcelProducesNone() {
        let parcel = ParcelSnapshot(
            localId: 1,
            name: "Sandbox",
            flags: fullyPermissiveFlags,
            seeAvatars: true
        )
        let badges = decodedRestrictions(for: parcel, locale: english)
        XCTAssertTrue(badges.isEmpty)
    }

    func testDecodeRestrictionsNilFlagsDoesNotFabricateRestrictions() {
        let parcel = ParcelSnapshot(
            localId: 2,
            name: "Loading Parcel",
            flags: nil,
            seeAvatars: nil
        )
        let badges = decodedRestrictions(for: parcel, locale: english)
        XCTAssertTrue(badges.isEmpty)
    }

    func testDecodeAllSixFlagRestrictionsIndividually() {
        let cases: [(flags: UInt32, expected: ParcelRestrictionKind)] = [
            (fullyPermissiveFlags & ~ParcelFlags.allowFly, .noFly),
            (fullyPermissiveFlags & ~ParcelFlags.createObjects, .noBuild),
            (fullyPermissiveFlags & ~ParcelFlags.allowOtherScripts, .noScripts),
            (fullyPermissiveFlags | ParcelFlags.restrictPushObject, .noPush),
            (fullyPermissiveFlags | ParcelFlags.allowDamage, .damage),
            (fullyPermissiveFlags & ~ParcelFlags.allowVoiceChat, .noVoice),
        ]

        for entry in cases {
            let parcel = ParcelSnapshot(
                localId: 10,
                name: "Test Parcel",
                flags: entry.flags
            )
            let kinds = decodedRestrictions(for: parcel, locale: english).map(\.kind)
            XCTAssertEqual(kinds, [entry.expected])
        }
    }

    func testDecodeAllSevenRestrictionsSimultaneously() {
        let restrictiveFlags = ParcelFlags.restrictPushObject | ParcelFlags.allowDamage
        let parcel = ParcelSnapshot(
            localId: 42,
            name: "Combat Arena",
            flags: restrictiveFlags,
            seeAvatars: false
        )
        let kinds = decodedRestrictions(for: parcel, locale: english).map(\.kind)
        XCTAssertEqual(
            kinds,
            [.noFly, .noBuild, .noScripts, .noPush, .damage, .noVoice, .hiddenAvatars]
        )
    }

    func testSeeAvatarsOptionalProvenanceHandling() {
        let nilParcel = ParcelSnapshot(
            localId: 3,
            name: "Unknown Visibility",
            flags: fullyPermissiveFlags,
            seeAvatars: nil
        )
        XCTAssertEqual(
            decodedRestrictions(for: nilParcel, locale: english).map(\.kind),
            []
        )

        let trueParcel = ParcelSnapshot(
            localId: 4,
            name: "Visible Avatars",
            flags: fullyPermissiveFlags,
            seeAvatars: true
        )
        XCTAssertEqual(
            decodedRestrictions(for: trueParcel, locale: english).map(\.kind),
            []
        )

        let falseParcel = ParcelSnapshot(
            localId: 5,
            name: "Private Parcel",
            flags: fullyPermissiveFlags,
            seeAvatars: false
        )
        XCTAssertEqual(
            decodedRestrictions(for: falseParcel, locale: english).map(\.kind),
            [.hiddenAvatars]
        )
    }

    func testRegionMaturityIsNeverFabricatedWhenNil() {
        let parcel = ParcelSnapshot(
            localId: 7,
            name: "Harbor Plaza",
            flags: fullyPermissiveFlags
        )
        let withoutMaturity = ParcelStatusBarPolicy.presentation(
            parcel: parcel,
            regionName: "Ahern",
            regionMaturity: nil,
            selfPosition: (x: 120.4, y: 80.6, z: 25.2),
            hideLocation: false,
            locale: english
        )
        XCTAssertNil(withoutMaturity.regionMaturity)
        XCTAssertEqual(withoutMaturity.desktopLocationText, "Ahern \u{2022} Harbor Plaza")

        let withMaturity = ParcelStatusBarPolicy.presentation(
            parcel: parcel,
            regionName: "Ahern",
            regionMaturity: "M",
            selfPosition: (x: 120.4, y: 80.6, z: 25.2),
            hideLocation: false,
            locale: english
        )
        XCTAssertEqual(withMaturity.regionMaturity, "M")
        XCTAssertEqual(withMaturity.desktopLocationText, "Ahern [M] \u{2022} Harbor Plaza")
    }

    func testHideLocationMasksIdentityAndDisablesActionsWhilePreservingRestrictions() {
        let parcel = ParcelSnapshot(
            localId: 9,
            name: "Secret Loft",
            flags: fullyPermissiveFlags & ~ParcelFlags.allowFly,
            seeAvatars: false
        )
        let presentation = ParcelStatusBarPolicy.presentation(
            parcel: parcel,
            regionName: "Private Sim",
            regionMaturity: "A",
            selfPosition: (x: 64, y: 192, z: 400),
            hideLocation: true,
            locale: english
        )

        XCTAssertTrue(presentation.isLocationHidden)
        XCTAssertNil(presentation.parcelName)
        XCTAssertNil(presentation.regionName)
        XCTAssertNil(presentation.regionMaturity)
        XCTAssertNil(presentation.secondaryRegionText)
        XCTAssertFalse(presentation.canOpenParcelInfo)
        XCTAssertFalse(presentation.canCopySlurl)
        XCTAssertNil(presentation.schemeSlurl)
        XCTAssertNil(presentation.httpsMapSlurl)
        XCTAssertNil(presentation.primaryCopySlurl)
        XCTAssertFalse(presentation.primaryLocationText.contains("Secret Loft"))
        XCTAssertFalse(presentation.primaryLocationText.contains("Private Sim"))
        XCTAssertFalse(presentation.desktopLocationText.contains("Secret Loft"))
        XCTAssertFalse(presentation.desktopLocationText.contains("Private Sim"))
        XCTAssertFalse(presentation.desktopLocationText.contains("[A]"))
        XCTAssertEqual(presentation.restrictions.map(\.kind), [.noFly, .hiddenAvatars])
    }

    func testSlurlFormattingWithCoordinatesAndFallback() {
        let parcel = ParcelSnapshot(
            localId: 12,
            name: "Welcome Area",
            flags: fullyPermissiveFlags
        )

        let withPosition = ParcelStatusBarPolicy.presentation(
            parcel: parcel,
            regionName: "Linkpoint Hub",
            regionMaturity: nil,
            selfPosition: (x: 12.6, y: 254.2, z: 45.8),
            hideLocation: false,
            locale: english
        )
        XCTAssertTrue(withPosition.canCopySlurl)
        XCTAssertEqual(withPosition.schemeSlurl, "secondlife://Linkpoint%20Hub/13/254/46")
        XCTAssertEqual(
            withPosition.httpsMapSlurl,
            "https://maps.secondlife.com/secondlife/Linkpoint%20Hub/13/254/46"
        )
        XCTAssertEqual(withPosition.primaryCopySlurl, "secondlife://Linkpoint%20Hub/13/254/46")

        let withoutPosition = ParcelStatusBarPolicy.presentation(
            parcel: parcel,
            regionName: "Linkpoint Hub",
            regionMaturity: nil,
            selfPosition: nil,
            hideLocation: false,
            locale: english
        )
        XCTAssertEqual(
            withoutPosition.schemeSlurl,
            "secondlife://Linkpoint%20Hub/\(EventSlurlBuilder.defaultX)/\(EventSlurlBuilder.defaultY)/\(EventSlurlBuilder.defaultZ)"
        )
        XCTAssertEqual(
            withoutPosition.httpsMapSlurl,
            "https://maps.secondlife.com/secondlife/Linkpoint%20Hub/\(EventSlurlBuilder.defaultX)/\(EventSlurlBuilder.defaultY)/\(EventSlurlBuilder.defaultZ)"
        )

        let blankRegion = ParcelStatusBarPolicy.presentation(
            parcel: parcel,
            regionName: "   ",
            regionMaturity: nil,
            selfPosition: (x: 10, y: 20, z: 30),
            hideLocation: false,
            locale: english
        )
        XCTAssertFalse(blankRegion.canCopySlurl)
        XCTAssertNil(blankRegion.schemeSlurl)
        XCTAssertNil(blankRegion.httpsMapSlurl)
    }

    func testViewportPillVisibilityMatrix() {
        XCTAssertTrue(
            ParcelStatusBarPolicy.shouldShowViewportPill(
                isConnected: true,
                zenMode: false,
                showTopEssentialsBar: true,
                suppressForSnapshot: false
            )
        )
        XCTAssertFalse(
            ParcelStatusBarPolicy.shouldShowViewportPill(
                isConnected: false,
                zenMode: false,
                showTopEssentialsBar: true,
                suppressForSnapshot: false
            )
        )
        XCTAssertFalse(
            ParcelStatusBarPolicy.shouldShowViewportPill(
                isConnected: true,
                zenMode: true,
                showTopEssentialsBar: true,
                suppressForSnapshot: false
            )
        )
        XCTAssertFalse(
            ParcelStatusBarPolicy.shouldShowViewportPill(
                isConnected: true,
                zenMode: false,
                showTopEssentialsBar: false,
                suppressForSnapshot: false
            )
        )
        XCTAssertFalse(
            ParcelStatusBarPolicy.shouldShowViewportPill(
                isConnected: true,
                zenMode: false,
                showTopEssentialsBar: true,
                suppressForSnapshot: true
            )
        )
    }

    func testDesktopTelemetryPresentationCarriesParcelStatusOnlyWhenConnected() {
        let parcel = ParcelSnapshot(
            localId: 15,
            name: "Boardwalk",
            flags: fullyPermissiveFlags & ~ParcelFlags.allowVoiceChat
        )
        let status = ParcelStatusBarPolicy.presentation(
            parcel: parcel,
            regionName: "Bay City",
            regionMaturity: nil,
            selfPosition: (x: 100, y: 100, z: 25),
            hideLocation: false,
            locale: english
        )

        let connected = DesktopTelemetryPresentation(
            balance: "L$ 500",
            isConnected: true,
            regionName: "Bay City",
            regionMaturity: nil,
            fps: 60,
            clockText: "10:00",
            labels: .english,
            parcelStatus: status
        )
        XCTAssertEqual(connected.parcelStatus, status)

        let disconnected = DesktopTelemetryPresentation(
            balance: "L$ 500",
            isConnected: false,
            regionName: "Bay City",
            regionMaturity: nil,
            fps: 60,
            clockText: "10:00",
            labels: .english,
            parcelStatus: status
        )
        XCTAssertNil(disconnected.parcelStatus)
    }

    func testLocalizationResolvesFrenchStrings() {
        let parcel = ParcelSnapshot(
            localId: 21,
            name: "Place Centrale",
            flags: fullyPermissiveFlags & ~ParcelFlags.allowFly
        )
        let hidden = ParcelStatusBarPolicy.presentation(
            parcel: parcel,
            regionName: "Paris",
            hideLocation: true,
            locale: french
        )
        XCTAssertEqual(hidden.primaryLocationText, "Lieu masqué")
        XCTAssertEqual(hidden.restrictions.first?.shortLabel, "Vol interdit")
    }
}

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ParcelFlagsAndPrivacyTests: XCTestCase {
    func testCanonicalParcelFlagsMatchSecondLifeProtocolSpec() {
        XCTAssertEqual(ParcelFlags.allowFly, 0x0000_0001)
        XCTAssertEqual(ParcelFlags.allowOtherScripts, 0x0000_0002)
        XCTAssertEqual(ParcelFlags.forSale, 0x0000_0008)
        XCTAssertEqual(ParcelFlags.allowLandmark, 0x0000_0010)
        XCTAssertEqual(ParcelFlags.allowTerraform, 0x0000_0020)
        XCTAssertEqual(ParcelFlags.allowDamage, 0x0000_0040)
        XCTAssertEqual(ParcelFlags.createObjects, 0x0000_0080)
        XCTAssertEqual(ParcelFlags.useAccessGroup, 0x0000_0100)
        XCTAssertEqual(ParcelFlags.useAccessList, 0x0000_0200)
        XCTAssertEqual(ParcelFlags.useBanList, 0x0000_0400)
        XCTAssertEqual(ParcelFlags.usePassList, 0x0000_0800)
        XCTAssertEqual(ParcelFlags.showDirectory, 0x0000_1000)
        XCTAssertEqual(ParcelFlags.allowDeedToGroup, 0x0000_2000)
        XCTAssertEqual(ParcelFlags.contributeWithDeed, 0x0000_4000)
        XCTAssertEqual(ParcelFlags.soundLocal, 0x0000_8000)
        XCTAssertEqual(ParcelFlags.forSaleObjects, 0x0001_0000)
        XCTAssertEqual(ParcelFlags.restrictPushObject, 0x0020_0000)
        XCTAssertEqual(ParcelFlags.denyAnonymous, 0x0040_0000)
        XCTAssertEqual(ParcelFlags.allowGroupScripts, 0x0200_0000)
        XCTAssertEqual(ParcelFlags.createGroupObjects, 0x0400_0000)
        XCTAssertEqual(ParcelFlags.allowAllObjectEntry, 0x0800_0000)
        XCTAssertEqual(ParcelFlags.allowGroupObjectEntry, 0x1000_0000)
        XCTAssertEqual(ParcelFlags.allowVoiceChat, 0x2000_0000)
        XCTAssertEqual(ParcelFlags.useEstateVoiceChan, 0x4000_0000)
        XCTAssertEqual(ParcelFlags.denyAgeUnverified, 0x8000_0000)
    }

    func testBit31UnsignedSignedRoundTripDoesNotTrap() {
        let combined: UInt32 =
            ParcelFlags.allowFly
                | ParcelFlags.soundLocal
                | ParcelFlags.denyAnonymous
                | ParcelFlags.allowVoiceChat
                | ParcelFlags.denyAgeUnverified

        let signed: Int32 = ParcelFlags.toSignedInt32(combined)
        XCTAssertLessThan(signed, 0)
        XCTAssertEqual(ParcelFlags.fromSignedInt32(signed), combined)

        // Bridge sign-extended Int64 (negative) and zero-extended Int64 (positive > Int32.max) both decode identically.
        XCTAssertEqual(ParcelFlags.fromRawInt64(Int64(signed)), combined)
        XCTAssertEqual(ParcelFlags.fromRawInt64(Int64(combined)), combined)
        XCTAssertEqual(ParcelFlags.fromRawInt64(Int64(Int32.min)), ParcelFlags.denyAgeUnverified)
        XCTAssertEqual(ParcelFlags.fromRawInt64(0x8000_0000), ParcelFlags.denyAgeUnverified)
    }

    func testParcelSnapshotPrivacyAndAccessGateComputedProperties() {
        let restrictedVoiceParcel = ParcelSnapshot(
            localId: 10,
            name: "Private Studio",
            flags: ParcelFlags.allowFly
                | ParcelFlags.soundLocal
                | ParcelFlags.allowVoiceChat
                | ParcelFlags.denyAnonymous
                | ParcelFlags.denyAgeUnverified,
            obscureMusic: true,
            obscureMedia: true
        )

        XCTAssertTrue(restrictedVoiceParcel.obscureMusic)
        XCTAssertTrue(restrictedVoiceParcel.obscureMedia)
        XCTAssertTrue(restrictedVoiceParcel.isSoundLocal)
        XCTAssertTrue(restrictedVoiceParcel.allowsVoiceChat)
        XCTAssertFalse(restrictedVoiceParcel.usesEstateVoiceChannel)
        XCTAssertTrue(restrictedVoiceParcel.isVoiceRestrictedToParcel)
        XCTAssertTrue(restrictedVoiceParcel.deniesAnonymous)
        XCTAssertTrue(restrictedVoiceParcel.deniesAgeUnverified)
        XCTAssertEqual(
            restrictedVoiceParcel.flagLabels,
            [
                "Allow Fly",
                "Restrict Sound to Parcel",
                "Require Payment Info on File",
                "Allow Voice",
                "Require Age Verification",
            ]
        )

        // When estate voice channel is enabled, voice is NOT restricted to the parcel.
        let estateVoiceParcel = ParcelSnapshot(
            localId: 11,
            name: "Estate Commons",
            flags: ParcelFlags.allowVoiceChat | ParcelFlags.useEstateVoiceChan
        )
        XCTAssertTrue(estateVoiceParcel.allowsVoiceChat)
        XCTAssertTrue(estateVoiceParcel.usesEstateVoiceChannel)
        XCTAssertFalse(estateVoiceParcel.isVoiceRestrictedToParcel)

        // When voice is disabled altogether, voice is NOT restricted to the parcel even if estate bit is 0.
        let silentParcel = ParcelSnapshot(
            localId: 12,
            name: "Quiet Library",
            flags: ParcelFlags.soundLocal
        )
        XCTAssertFalse(silentParcel.allowsVoiceChat)
        XCTAssertFalse(silentParcel.isVoiceRestrictedToParcel)
    }

    func testParcelSaleFlagsAndSaleDraftPreservePrivacyAndBit31() {
        XCTAssertEqual(ParcelSaleFlags.forSale, ParcelFlags.forSale)
        XCTAssertEqual(ParcelSaleFlags.forSaleObjects, ParcelFlags.forSaleObjects)

        let originalFlags: UInt32 =
            ParcelFlags.allowFly
                | ParcelFlags.soundLocal
                | ParcelFlags.denyAnonymous
                | ParcelFlags.denyAgeUnverified

        let parcel = ParcelSnapshot(
            localId: 55,
            name: "Skydeck",
            flags: originalFlags,
            obscureMusic: true,
            obscureMedia: true
        )

        let result = ParcelSaleDraftPolicy.makeSaleDraft(
            parcel: parcel,
            isForSale: true,
            salePrice: 2500,
            includeObjects: true,
            authorizedBuyerId: nil
        )
        guard case .success(let draft) = result else {
            return XCTFail("Expected valid sale draft")
        }

        XCTAssertTrue(draft.obscureMusic)
        XCTAssertTrue(draft.obscureMedia)
        XCTAssertEqual(draft.flags & originalFlags, originalFlags)
        XCTAssertNotEqual(draft.flags & ParcelFlags.forSale, 0)
        XCTAssertNotEqual(draft.flags & ParcelFlags.forSaleObjects, 0)
        XCTAssertEqual(draft.flags & ParcelFlags.denyAgeUnverified, ParcelFlags.denyAgeUnverified)
    }

    func testVoiceModerationUsesCanonicalParcelFlags() {
        XCTAssertEqual(VoiceModerationFlags.allowVoiceChat, ParcelFlags.allowVoiceChat)
        XCTAssertEqual(VoiceModerationFlags.useEstateVoiceChan, ParcelFlags.useEstateVoiceChan)

        let parcelView = ModerationParcelView.from(
            parcelFlags: ParcelFlags.allowVoiceChat | ParcelFlags.denyAgeUnverified,
            localId: 3,
            ownerId: nil,
            groupId: nil,
            isGroupOwned: false
        )
        XCTAssertEqual(parcelView?.allowsVoice, true)
        XCTAssertEqual(parcelView?.voiceRestricted, true)

        let estateView = ModerationParcelView.from(
            parcelFlags: ParcelFlags.allowVoiceChat | ParcelFlags.useEstateVoiceChan,
            localId: 4,
            ownerId: nil,
            groupId: nil,
            isGroupOwned: false
        )
        XCTAssertEqual(estateView?.allowsVoice, true)
        XCTAssertEqual(estateView?.voiceRestricted, false)
    }

    func testCapabilitiesProbeRecognizesPrivacySelector() {
        let caps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: {
                $0 == "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:salePrice:authBuyerId:obscureMusic:obscureMedia:"
            },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(caps.updateParcelProperties)
        XCTAssertTrue(caps.sellParcel)
    }
}

final class ParcelFlagLabelsTests: XCTestCase {
    func testEnglishLabelsMatchAndroid() {
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            ParcelFlagLabels.label(
                bit: ParcelFlags.allowFly, locale: en
            ),
            "Allow Flying"
        )
        XCTAssertEqual(
            ParcelFlagLabels.label(
                bit: ParcelFlags.useBanList, locale: en
            ),
            "Enforce Ban List"
        )
        XCTAssertEqual(
            ParcelFlagLabels.label(
                bit: ParcelFlags.allowVoiceChat, locale: en
            ),
            "Enable Parcel Voice"
        )
        XCTAssertNil(
            ParcelFlagLabels.label(
                bit: ParcelFlags.forSale, locale: en
            )
        )
    }

    func testLocalizedFlagLabelsOverrideKnownBits() {
        let parcel = ParcelSnapshot(
            localId: 1, name: "P", descriptionText: "",
            ownerId: nil, groupId: nil, isGroupOwned: false,
            area: nil,
            flags: ParcelFlags.allowFly | ParcelFlags.forSale
        )
        XCTAssertEqual(
            parcel.flagLabels(locale: Locale(identifier: "en")),
            ["Allow Flying", "For Sale"]
        )
        XCTAssertEqual(parcel.flagLabels, ["Allow Fly", "For Sale"])
    }

    func testAccessRequestMessages() {
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            ParcelAccessRequestLabels.message(
                isBan: true, name: "  Ada  ", locale: en
            ),
            "Requested adding Ada to Ban list."
        )
        XCTAssertEqual(
            ParcelAccessRequestLabels.message(
                isBan: true, name: " ", locale: en
            ),
            "Requested adding resident to Ban list."
        )
        XCTAssertEqual(
            ParcelAccessRequestLabels.message(
                isBan: false, name: "Ada", locale: en
            ),
            "Requested adding Ada to Allowed list."
        )
        XCTAssertNil(
            ParcelAccessRequestLabels.message(
                isBan: false, name: "", locale: en
            )
        )
    }

    func testTypedKeysCoverCatalogEntries() {
        let world = Set(L10n.World.allKeys.map(\.rawValue))
        XCTAssertTrue(world.contains("world_parcel_flag_allow_fly"))
        XCTAssertTrue(world.contains("world_parcel_flag_use_ban_list"))
        let parcel = Set(L10n.Parcel.allKeys.map(\.rawValue))
        XCTAssertTrue(
            parcel.contains("settings_parcel_admin_ban_requested")
        )
        XCTAssertTrue(
            parcel.contains(
                "settings_parcel_admin_allowed_requested_named"
            )
        )
    }
}

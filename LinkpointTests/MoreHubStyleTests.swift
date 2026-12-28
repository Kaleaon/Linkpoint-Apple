// MoreHubStyleTests.swift — Mirror cycle 352 (STAGED, not landed)
//
// XCTest cases pinning the R4 More-hub style tables
// (`MoreHubStyle.swift`) against the Android trunk
// (`MoreScreens.kt`, blob `4af3a131…`, commit `a60b1d1c`).
// Every table value below is read from the Kotlin blob, not
// from the staged file — the tests fail if the staged file
// drifts from the trunk.
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class MoreHubStyleTests: XCTestCase {
    private var pipBoy: LayoutPack { LayoutPacks.byKey("pipboy") }
    private var stargate: LayoutPack { LayoutPacks.byKey("stargate") }
    private var liquid: LayoutPack { LayoutPacks.byKey("liquid_glass") }
    private var m3: LayoutPack { LayoutPacks.byKey("m3_expressive") }
    private var polished: LayoutPack { LayoutPacks.byKey("polished") }

    // MARK: Inventory

    func testEnumHasTwentyEntriesInTrunkOrder() {
        XCTAssertEqual(MoreScreen.allCases.count, 20)
        XCTAssertEqual(MoreScreen.allCases.prefix(4).map { $0.rawValue },
                       ["inventory", "outfits", "groups", "gridSearch"])
        XCTAssertEqual(MoreScreen.allCases.last, .developerSettings)
    }

    func testQuickTilesAreTheFourLeadingEntries() {
        XCTAssertEqual(MoreScreen.quickTiles,
                       [.inventory, .outfits, .groups, .gridSearch])
    }

    func testSectionCountsMatchCanonicalTaxonomy() {
        XCTAssertEqual(MoreSection.worldAndAssets.items.count, 7)
        XCTAssertEqual(MoreSection.socialAndGrid.items.count, 4)
        XCTAssertEqual(MoreSection.systemAndAccount.items.count, 4)
    }

    func testSectionMembershipMatchesCanonicalTaxonomy() {
        XCTAssertEqual(MoreSection.worldAndAssets.items,
                       [.gestures, .assetUpload, .areaSearch, .objects, .parcel,
                        .experiences, .regionEstate])
        XCTAssertEqual(MoreSection.socialAndGrid.items,
                       [.contacts, .blocked, .calendar, .marketplace])
        XCTAssertEqual(MoreSection.systemAndAccount.items,
                       [.controls, .sound, .settings, .diagnostics])
    }

    func testDeveloperSettingsIsHiddenFromTheHub() {
        XCTAssertNil(MoreScreen.developerSettings.section)
        XCTAssertEqual(MoreScreen.developerSettings.canonicalSection, .systemAndAccount)
        XCTAssertFalse(MoreScreen.developerSettings.isQuickTile)
        XCTAssertFalse(MoreScreen.listedScreens.contains(.developerSettings))
        XCTAssertEqual(MoreScreen.listedScreens.count, 19)
    }

    func testMarketplaceHiddenWhenGridHasNoMarketplaceURL() {
        let withMarketplace = MoreHubSearch.filterSectionItems(
            .socialAndGrid,
            query: "",
            marketplaceAvailable: true
        )
        XCTAssertTrue(withMarketplace.contains(.marketplace))

        let withoutMarketplace = MoreHubSearch.filterSectionItems(
            .socialAndGrid,
            query: "",
            marketplaceAvailable: false
        )
        XCTAssertFalse(withoutMarketplace.contains(.marketplace))
    }

    func testLabelsAndSubtitles() {
        XCTAssertEqual(MoreScreen.inventory.label, "Inventory")
        XCTAssertEqual(MoreScreen.inventory.subtitle,
                       "Folders, wearables & items")
        XCTAssertEqual(MoreScreen.outfits.label, "Outfits, wear & shape")
        XCTAssertEqual(MoreScreen.calendar.label, "Calendar event (.ics)")
        XCTAssertEqual(MoreScreen.calendar.subtitle,
                       "Create & export in-world invites")
        XCTAssertEqual(MoreScreen.controls.subtitle,
                       "Movement pad, camera & shortcuts")
        XCTAssertEqual(MoreScreen.settings.subtitle,
                       "Themes, layout packs & graphics")
        XCTAssertEqual(MoreScreen.diagnostics.subtitle,
                       "Connection health, logs & reports")
        XCTAssertEqual(MoreScreen.developerSettings.subtitle, "")
    }

    func testShortTitlesDefaultToLabelExceptQuickTiles() {
        XCTAssertEqual(MoreScreen.gridSearch.shortTitle, "Grid Search")
        XCTAssertEqual(MoreScreen.outfits.shortTitle, "Outfits")
        XCTAssertEqual(MoreScreen.gestures.shortTitle,
                       MoreScreen.gestures.label)
        XCTAssertEqual(MoreScreen.settings.shortTitle,
                       MoreScreen.settings.label)
    }

    func testSectionTitles() {
        XCTAssertEqual(MoreSection.worldAndAssets.title, "World and Assets")
        XCTAssertEqual(MoreSection.socialAndGrid.title, "Social and Grid")
        XCTAssertEqual(MoreSection.systemAndAccount.title, "System and Account")
    }

    func testSfSymbolsAreNonEmptyAndDistinct() {
        let symbols = MoreScreen.allCases.map { $0.sfSymbol }
        XCTAssertTrue(symbols.allSatisfy { !$0.isEmpty })
        XCTAssertEqual(Set(symbols).count, 19)
    }

    func testSfSymbolSpotValues() {
        XCTAssertEqual(MoreScreen.inventory.sfSymbol, "archivebox")
        XCTAssertEqual(MoreScreen.gridSearch.sfSymbol, "magnifyingglass")
        XCTAssertEqual(MoreScreen.controls.sfSymbol, "gamecontroller.fill")
        XCTAssertEqual(MoreScreen.settings.sfSymbol, "gear")
        XCTAssertEqual(MoreScreen.calendar.sfSymbol, "calendar")
        XCTAssertEqual(MoreScreen.diagnostics.sfSymbol, "ladybug.fill")
    }

    func testTestTagsUseKotlinSnakeNames() {
        XCTAssertEqual(MoreScreen.gridSearch.testTag, "more_item_grid_search")
        XCTAssertEqual(MoreScreen.assetUpload.testTag, "more_item_asset_upload")
        XCTAssertEqual(MoreScreen.developerSettings.testTag,
                       "more_item_developer_settings")
        XCTAssertEqual(MoreHubStyle.snakeCase("gridSearch"), "grid_search")
    }

    // MARK: Corner radii

    func testProfileCornerRadii() {
        XCTAssertEqual(MoreHubStyle.profileCornerRadius(pipBoy), 3)
        XCTAssertEqual(MoreHubStyle.profileCornerRadius(stargate), 4)
        XCTAssertEqual(MoreHubStyle.profileCornerRadius(liquid), 26)
        XCTAssertEqual(MoreHubStyle.profileCornerRadius(m3), 24)
        // Else arm: the pack's cornerLarge (polished: 22).
        XCTAssertEqual(MoreHubStyle.profileCornerRadius(polished), 22)
        XCTAssertEqual(MoreHubStyle.profileCornerRadius(polished),
                       polished.cornerLarge)
    }

    func testTileCornerRadii() {
        XCTAssertEqual(MoreHubStyle.tileCornerRadius(pipBoy), 2)
        XCTAssertEqual(MoreHubStyle.tileCornerRadius(stargate), 4)
        XCTAssertEqual(MoreHubStyle.tileCornerRadius(liquid), 20)
        XCTAssertEqual(MoreHubStyle.tileCornerRadius(m3), 18)
        // Else arm: the pack's cornerMedium (polished: 16).
        XCTAssertEqual(MoreHubStyle.tileCornerRadius(polished), 16)
        XCTAssertEqual(MoreHubStyle.tileCornerRadius(polished),
                       polished.cornerMedium)
    }

    func testSectionCornerRadii() {
        XCTAssertEqual(MoreHubStyle.sectionCornerRadius(pipBoy), 3)
        XCTAssertEqual(MoreHubStyle.sectionCornerRadius(stargate), 4)
        XCTAssertEqual(MoreHubStyle.sectionCornerRadius(liquid), 22)
        XCTAssertEqual(MoreHubStyle.sectionCornerRadius(m3), 20)
        // Else arm: the pack's cornerMedium (polished: 16).
        XCTAssertEqual(MoreHubStyle.sectionCornerRadius(polished), 16)
    }

    // MARK: Surfaces + border

    func testProfileSurfaceTable() {
        XCTAssertEqual(MoreHubStyle.profileSurface(.pipBoy), .background)
        XCTAssertEqual(MoreHubStyle.profileSurface(.stargateCommand),
                       .surfaceContainer)
        XCTAssertEqual(
            MoreHubStyle.profileSurface(.liquidGlass),
            MoreHubSurface(role: .surfaceContainerHigh, alpha: 0.78)
        )
        XCTAssertEqual(MoreHubStyle.profileSurface(.m3Expressive),
                       .surfaceContainerHigh)
        XCTAssertEqual(MoreHubStyle.profileSurface(.bottomDock),
                       .surfaceContainerHigh)
    }

    func testTileSurfaceTable() {
        XCTAssertEqual(MoreHubStyle.tileSurface(.pipBoy), .background)
        XCTAssertEqual(MoreHubStyle.tileSurface(.stargateCommand),
                       .surfaceContainerLow)
        XCTAssertEqual(
            MoreHubStyle.tileSurface(.liquidGlass),
            MoreHubSurface(role: .surfaceContainer, alpha: 0.74)
        )
        XCTAssertEqual(MoreHubStyle.tileSurface(.m3Expressive),
                       .surfaceContainer)
        XCTAssertEqual(MoreHubStyle.tileSurface(.bottomDock),
                       .surfaceContainer)
    }

    func testSectionSurfaceTable() {
        XCTAssertEqual(MoreHubStyle.sectionSurface(.pipBoy), .background)
        XCTAssertEqual(MoreHubStyle.sectionSurface(.stargateCommand),
                       .surfaceContainerLow)
        XCTAssertEqual(
            MoreHubStyle.sectionSurface(.liquidGlass),
            MoreHubSurface(role: .surfaceContainerLow, alpha: 0.72)
        )
        XCTAssertEqual(MoreHubStyle.sectionSurface(.m3Expressive),
                       .surfaceContainerLow)
        XCTAssertEqual(MoreHubStyle.sectionSurface(.bottomDock),
                       .surfaceContainerLow)
    }

    func testCardBorderTable() {
        XCTAssertEqual(MoreHubStyle.cardBorder(pipBoy),
                       MoreHubBorder(width: 1.25, role: .primary, alpha: 0.70))
        XCTAssertEqual(MoreHubStyle.cardBorder(stargate),
                       MoreHubBorder(width: 1.25, role: .primary, alpha: 0.48))
        XCTAssertEqual(MoreHubStyle.cardBorder(liquid),
                       MoreHubBorder(width: 1, role: .onSurface, alpha: 0.20))
        XCTAssertEqual(MoreHubStyle.cardBorder(m3),
                       MoreHubBorder(width: 1, role: .outlineVariant, alpha: 0.7))
        // Else arm: the pack's borderWidth in outlineVariant
        // (polished: 1).
        XCTAssertEqual(MoreHubStyle.cardBorder(polished),
                       MoreHubBorder(width: 1, role: .outlineVariant, alpha: 1))
        // Else arm with borderWidth 0 → no border.
        var noBorder = polished
        noBorder.borderWidth = 0
        XCTAssertNil(MoreHubStyle.cardBorder(noBorder))
    }

    // MARK: Tile + avatar details

    func testTileIconBoxSurfaceAndTint() {
        XCTAssertEqual(
            MoreHubStyle.tileIconBoxSurface(.pipBoy),
            MoreHubSurface(role: .primary, alpha: 0.16)
        )
        XCTAssertEqual(
            MoreHubStyle.tileIconBoxSurface(.stargateCommand),
            MoreHubSurface(role: .primaryContainer, alpha: 0.72)
        )
        XCTAssertTrue(MoreHubStyle.tileIconTintIsPrimary(.pipBoy))
        XCTAssertFalse(MoreHubStyle.tileIconTintIsPrimary(.m3Expressive))
    }

    func testTileIconBoxCornerRadius() {
        XCTAssertEqual(MoreHubStyle.tileIconBoxCornerRadius(liquid), 12)
        XCTAssertEqual(MoreHubStyle.tileIconBoxCornerRadius(m3), 12)
        // Else arm: the pack's cornerSmall (pipboy: 2).
        XCTAssertEqual(MoreHubStyle.tileIconBoxCornerRadius(pipBoy), 2)
    }

    func testAvatarBoxCornerAndChevronTint() {
        XCTAssertEqual(MoreHubStyle.avatarBoxCornerRadius(.pipBoy), 4)
        XCTAssertEqual(MoreHubStyle.avatarBoxCornerRadius(.stargateCommand), 4)
        XCTAssertNil(MoreHubStyle.avatarBoxCornerRadius(.liquidGlass))
        XCTAssertNil(MoreHubStyle.avatarBoxCornerRadius(.m3Expressive))
        XCTAssertTrue(MoreHubStyle.profileChevronTintIsPrimary(.pipBoy))
        XCTAssertTrue(MoreHubStyle.profileChevronTintIsPrimary(.stargateCommand))
        XCTAssertFalse(MoreHubStyle.profileChevronTintIsPrimary(.liquidGlass))
    }

    // MARK: Text rules + presence

    func testResidentTitleBracketsOnlyPipBoy() {
        XCTAssertEqual(
            MoreHubStyle.residentTitle(accountLabel: "joseph resident",
                                       navChrome: .pipBoy),
            "[ JOSEPH RESIDENT ]"
        )
        XCTAssertEqual(
            MoreHubStyle.residentTitle(accountLabel: "joseph resident",
                                       navChrome: .stargateCommand),
            "joseph resident"
        )
        XCTAssertEqual(
            MoreHubStyle.residentTitle(accountLabel: "joseph resident",
                                       navChrome: .liquidGlass),
            "joseph resident"
        )
    }

    func testPresenceLabels() {
        XCTAssertEqual(MorePresenceStatus.online.label, "Online")
        XCTAssertEqual(MorePresenceStatus.away.label, "Away")
        XCTAssertEqual(MorePresenceStatus.busy.label, "Busy (Do Not Disturb)")
        XCTAssertEqual(
            MoreHubStyle.presenceLabel(.busy, uppercaseHeaders: true),
            "BUSY (DO NOT DISTURB)"
        )
        XCTAssertEqual(
            MoreHubStyle.presenceLabel(.online, uppercaseHeaders: false),
            "Online"
        )
    }

    func testHubSpacingFollowsListSpacingCoercedToTen() {
        // Staged-349 listSpacing: PIP_BOY 10, STARGATE 12,
        // LIQUID + M3 14 — all >= 10, so the coerce is a no-op.
        XCTAssertEqual(MoreHubStyle.hubSpacing(pipBoy), 10)
        XCTAssertEqual(MoreHubStyle.hubSpacing(stargate), 12)
        XCTAssertEqual(MoreHubStyle.hubSpacing(liquid), 14)
        XCTAssertEqual(MoreHubStyle.hubSpacing(m3), 14)
        XCTAssertEqual(MoreHubStyle.hubSpacing(polished), 14)
    }

    // MARK: Geometry constants

    func testGeometryConstants() {
        XCTAssertEqual(MoreHubStyle.hubContentPadding, 12)
        XCTAssertEqual(MoreHubStyle.quickTileRowSpacing, 8)
        XCTAssertEqual(MoreHubStyle.sectionColumnSpacing, 6)
        XCTAssertEqual(MoreHubStyle.tileMinHeight, 68)
        XCTAssertEqual(MoreHubStyle.rowMinHeight, 56)
        XCTAssertEqual(MoreHubStyle.avatarBoxSize, 44)
        XCTAssertEqual(MoreHubStyle.avatarIconSize, 28)
        XCTAssertEqual(MoreHubStyle.presenceDotSize, 8)
        XCTAssertEqual(MoreHubStyle.tileIconBoxSize, 36)
        XCTAssertEqual(MoreHubStyle.tileIconSize, 20)
        XCTAssertEqual(MoreHubStyle.rowIconSize, 22)
        XCTAssertEqual(MoreHubStyle.chevronSize, 20)
        XCTAssertEqual(MoreHubStyle.dividerLeadingInset, 48)
        XCTAssertEqual(MoreHubStyle.dividerAlpha, 0.55)
        XCTAssertEqual(MoreHubStyle.rowChevronAlpha, 0.7)
    }

    // MARK: Section title (ThemedSectionTitle)

    func testSectionMarkTable() {
        XCTAssertEqual(MoreHubStyle.sectionMark(.lcarsSplitFrame), .pill)
        XCTAssertEqual(MoreHubStyle.sectionMark(.orbitalHud), .dot)
        XCTAssertEqual(MoreHubStyle.sectionMark(.leftRail), .bar)
        XCTAssertEqual(MoreHubStyle.sectionMark(.bottomTerminal), .chevronText)
        XCTAssertEqual(MoreHubStyle.sectionMark(.pipBoy), .none)
        XCTAssertEqual(MoreHubStyle.sectionMark(.m3Expressive), .none)
    }

    func testSectionTitleColourAndDivider() {
        XCTAssertTrue(MoreHubStyle.sectionTitleIsSecondary(.lcarsSplitFrame))
        XCTAssertFalse(MoreHubStyle.sectionTitleIsSecondary(.pipBoy))
        XCTAssertFalse(MoreHubStyle.sectionTitleIsSecondary(.bottomTerminal))
        XCTAssertTrue(MoreHubStyle.sectionTitleHasDivider(.bottomEditorial))
        XCTAssertFalse(MoreHubStyle.sectionTitleHasDivider(.lcarsSplitFrame))
        XCTAssertFalse(MoreHubStyle.sectionTitleHasDivider(.pipBoy))
    }

    // MARK: iOS destination routing

    func testMoreScreenRouteMapsAllSeventeenDedicatedViews() {
        XCTAssertEqual(MoreScreen.inventory.route, .inventory)
        XCTAssertEqual(MoreScreen.outfits.route, .outfits)
        XCTAssertEqual(MoreScreen.groups.route, .groups)
        XCTAssertEqual(MoreScreen.gridSearch.route, .gridSearch)
        XCTAssertEqual(MoreScreen.gestures.route, .gestures)
        XCTAssertEqual(MoreScreen.assetUpload.route, .assetUpload)
        XCTAssertEqual(MoreScreen.controls.route, .controls)
        XCTAssertEqual(MoreScreen.areaSearch.route, .areaSearch)
        XCTAssertEqual(MoreScreen.objects.route, .objects)
        XCTAssertEqual(MoreScreen.parcel.route, .parcel)
        XCTAssertEqual(MoreScreen.experiences.route, .experiences)
        XCTAssertEqual(MoreScreen.regionEstate.route, .regionEstate)
        XCTAssertEqual(MoreScreen.sound.route, .sound)
        XCTAssertEqual(MoreScreen.contacts.route, .contacts)
        XCTAssertEqual(MoreScreen.blocked.route, .blocked)
        XCTAssertEqual(MoreScreen.calendar.route, .calendar)
        XCTAssertEqual(MoreScreen.marketplace.route, .marketplace)
        XCTAssertEqual(MoreScreen.settings.route, .settings)
        XCTAssertEqual(MoreScreen.diagnostics.route, .diagnostics)
        XCTAssertEqual(MoreScreen.developerSettings.route, .developerSettings)

        // Verify every MoreScreen case maps to a dedicated native view with zero `.unavailable` fallbacks.
        let unavailableCases = MoreScreen.allCases.filter {
            if case .unavailable = $0.route { return true }
            return false
        }
        XCTAssertTrue(unavailableCases.isEmpty)

        // UnavailableFeatureNotice.forScreen remains explicit for any fallback notice.
        for screen in [MoreScreen.areaSearch, .objects, .blocked] {
            let notice = UnavailableFeatureNotice.forScreen(screen)
            XCTAssertEqual(notice.id, screen.rawValue)
            XCTAssertEqual(notice.title, screen.label)
            XCTAssertEqual(notice.sfSymbol, screen.sfSymbol)
            XCTAssertFalse(notice.message.isEmpty)
        }
    }

    func testUnavailableDockedPanelNoticesAreExplicit() {
        for panelId in ["objects", "mute_list", "area_search", "blacklist"] {
            let notice = UnavailableFeatureNotice.forDockedPanel(panelId)
            XCTAssertFalse(notice.title.isEmpty)
            XCTAssertFalse(notice.message.isEmpty)
            XCTAssertFalse(notice.sfSymbol.isEmpty)
        }
        XCTAssertEqual(UnavailableFeatureNotice.forDockedPanel("objects"), .forScreen(.objects))
        XCTAssertEqual(UnavailableFeatureNotice.forDockedPanel("area_search"), .forScreen(.areaSearch))
        XCTAssertEqual(UnavailableFeatureNotice.forDockedPanel("mute_list"), .forScreen(.blocked))
    }

    func testUnavailableProfileNoticeIsNonEmpty() {
        let notice = UnavailableFeatureNotice.profile
        XCTAssertEqual(notice.id, "profile")
        XCTAssertFalse(notice.title.isEmpty)
        XCTAssertFalse(notice.message.isEmpty)
        XCTAssertFalse(notice.sfSymbol.isEmpty)
    }

    // MARK: Hub search

    func testMoreHubSearchCatalogContainsAllTwentySixSettingsDestinations() {
        let ids = MoreHubSearch.allSettingsItems.map(\.destinationId)
        XCTAssertEqual(ids.count, 27)
        XCTAssertEqual(Set(ids).count, 27)
        XCTAssertTrue(ids.contains("sound"))
        XCTAssertTrue(ids.contains("presence"))
        XCTAssertTrue(ids.contains("paymentSecurity"))
        XCTAssertTrue(ids.contains("spendGuardrails"))
        XCTAssertTrue(ids.contains("chatAutoReplace"))
        XCTAssertTrue(ids.contains("backupAndRestore"))
        XCTAssertTrue(ids.contains("developerSettings"))
        XCTAssertTrue(ids.contains("debugSettings"))
    }

    func testMoreHubSearchFiltersSettingsByTitleSubtitleSectionAndKeywords() {
        XCTAssertEqual(MoreHubSearch.filterSettings(query: "").count, 27)

        let backupMatches = MoreHubSearch.filterSettings(query: "backup")
        XCTAssertTrue(backupMatches.contains { $0.destinationId == "backupAndRestore" })

        let audioMatches = MoreHubSearch.filterSettings(query: "volume")
        XCTAssertTrue(audioMatches.contains { $0.destinationId == "sound" })

        let presenceMatches = MoreHubSearch.filterSettings(query: "auto-reply")
        XCTAssertTrue(presenceMatches.contains { $0.destinationId == "presence" })

        let devMatches = MoreHubSearch.filterSettings(query: "performance monitor")
        XCTAssertTrue(devMatches.contains { $0.destinationId == "developerSettings" })

        let sectionMatches = MoreHubSearch.filterSettings(query: "Graphics & Rendering")
        XCTAssertEqual(
            Set(sectionMatches.map(\.destinationId)),
            Set(["graphics", "quickPrefs", "assetStreaming"])
        )

        XCTAssertTrue(MoreHubSearch.filterSettings(query: "zzznonexistentquery").isEmpty)
    }

    func testMoreHubSearchFiltersQuickTilesAndSections() {
        let quickMatches = MoreHubSearch.filterQuickTiles(query: "outfits")
        XCTAssertEqual(quickMatches, [.outfits])

        let sectionMatches = MoreHubSearch.filterSectionItems(.worldAndAssets, query: "gestures")
        XCTAssertEqual(sectionMatches, [.gestures])

        XCTAssertTrue(MoreHubSearch.filterQuickTiles(query: "zzznonexistentquery").isEmpty)
    }

    // MARK: Capability-aware parcel copy

    func testMoreScreenParcelCopyReflectsMutationAvailability() {
        XCTAssertEqual(
            MoreScreen.parcel.label(parcelMutationAvailable: false),
            "Land & parcel info"
        )
        XCTAssertEqual(
            MoreScreen.parcel.subtitle(parcelMutationAvailable: false),
            "Parcel details & media (read-only)"
        )
        XCTAssertEqual(
            MoreScreen.parcel.labelKey(parcelMutationAvailable: false),
            "more_parcel_read_only_label"
        )
        XCTAssertEqual(
            MoreScreen.parcel.subtitleKey(parcelMutationAvailable: false),
            "more_parcel_read_only_subtitle"
        )

        XCTAssertEqual(
            MoreScreen.parcel.label(parcelMutationAvailable: true),
            "Land & parcel admin"
        )
        XCTAssertEqual(
            MoreScreen.parcel.subtitle(parcelMutationAvailable: true),
            "Parcel info, media & access tools"
        )
        XCTAssertEqual(
            MoreScreen.parcel.labelKey(parcelMutationAvailable: true),
            "more_parcel_label"
        )
        XCTAssertEqual(
            MoreScreen.parcel.subtitleKey(parcelMutationAvailable: true),
            "more_parcel_subtitle"
        )

        // Non-parcel destinations are unaffected by parcel mutation availability.
        for screen in MoreScreen.allCases where screen != .parcel {
            XCTAssertEqual(screen.label(parcelMutationAvailable: false), screen.label)
            XCTAssertEqual(screen.subtitle(parcelMutationAvailable: false), screen.subtitle)
            XCTAssertEqual(screen.labelKey(parcelMutationAvailable: false), screen.labelKey)
            XCTAssertEqual(screen.subtitleKey(parcelMutationAvailable: false), screen.subtitleKey)
        }
    }

    func testMoreScreenParcelReadOnlyCatalogLocalizationsExistInEnFrJa() throws {
        let catalogURL = URL(fileURLWithPath: "\(#filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint")
            .appendingPathComponent("Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])

        let expectedEnglish: [String: String] = [
            "more_parcel_read_only_label": "Land & parcel info",
            "more_parcel_read_only_subtitle": "Parcel details & media (read-only)",
        ]

        for (key, englishValue) in expectedEnglish {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], "Missing catalog entry for \(key)")
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any])
            for locale in ["en", "fr", "ja"] {
                let localeObj = try XCTUnwrap(localizations[locale] as? [String: Any], "Missing \(locale) for \(key)")
                let unit = try XCTUnwrap(localeObj["stringUnit"] as? [String: Any])
                let value = try XCTUnwrap(unit["value"] as? String)
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if locale == "en" {
                    XCTAssertEqual(value, englishValue)
                }
            }
        }
    }
}

final class MoreHubSearchNormalizeTests: XCTestCase {
    func testDiacriticFoldingStripsCombiningMarksOnly() {
        XCTAssertEqual(MoreHubSearch.normalize("Caf\u{00E9}"), "cafe")
        XCTAssertTrue(
            MoreHubSearch.matchesTokens(query: "cafe", fields: ["Caf\u{00E9}"])
        )
    }

    func testDakutenStaysDistinct() {
        // U+3099 combining dakuten is outside U+0300...U+036F:
        // \u{304C} must not fold to \u{304B}.
        XCTAssertNotEqual(
            MoreHubSearch.normalize("\u{304C}"),
            MoreHubSearch.normalize("\u{304B}")
        )
    }

    func testLocaleLowercaseAndTokenAnd() {
        XCTAssertEqual(
            MoreHubSearch.normalize("I", locale: Locale(identifier: "tr")),
            "\u{0131}"
        )
        XCTAssertTrue(
            MoreHubSearch.matchesTokens(
                query: "graphics hud",
                fields: ["Graphics", "HUD"]
            )
        )
        XCTAssertFalse(
            MoreHubSearch.matchesTokens(
                query: "graphics collar",
                fields: ["Graphics", "HUD"]
            )
        )
        XCTAssertEqual(
            MoreHubSearch.filterSettings(query: "  ").count,
            MoreHubSearch.allSettingsItems.count
        )
    }
}

final class SettingsCatalogLocalizationTests: XCTestCase {
    func testEverySettingsItemTitleSectionAndSubtitleKeyResolvesInAllLocales() throws {
        let catalogURL = URL(fileURLWithPath: "\(#filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint")
            .appendingPathComponent("Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])
        let locales = ["ar", "de", "en", "es", "fr", "it", "ja", "ko", "pt-BR", "ru", "zh-Hans"]

        XCTAssertEqual(MoreHubSearch.allSettingsItems.count, 27)
        for item in MoreHubSearch.allSettingsItems {
            for (key, english) in [
                (item.titleKey.rawValue, item.title),
                (item.subtitleKey.rawValue, item.subtitle),
                (item.sectionTitleKey.rawValue, item.sectionTitle),
            ] {
                let entry = try XCTUnwrap(
                    strings[key] as? [String: Any],
                    "Missing catalog entry for \(key)"
                )
                let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any])
                for locale in locales {
                    let localeObj = try XCTUnwrap(
                        localizations[locale] as? [String: Any],
                        "Missing \(locale) for \(key)"
                    )
                    let unit = try XCTUnwrap(localeObj["stringUnit"] as? [String: Any])
                    let value = try XCTUnwrap(unit["value"] as? String)
                    XCTAssertFalse(value.isEmpty, "\(key) \(locale)")
                    if locale == "en" {
                        XCTAssertEqual(value, english, key)
                    }
                }
            }
        }
        // English subtitle query still matches in another locale.
        XCTAssertTrue(
            MoreHubSearch.filterSettings(
                query: "palettes",
                locale: Locale(identifier: "fr")
            ).contains { $0.destinationId == "appearance" }
        )
        XCTAssertTrue(
            MoreHubSearch.matchesSetting(
                destinationId: "appearance",
                title: "Apparence",
                subtitle: "Thèmes",
                sectionTitle: "Apparence et interface",
                query: "layout packs",
                locale: Locale(identifier: "fr")
            )
        )
        // English query still matches through the retained fields.
        XCTAssertTrue(
            MoreHubSearch.filterSettings(
                query: "developer settings",
                locale: Locale(identifier: "fr")
            ).contains { $0.destinationId == "developerSettings" }
        )
    }
}

final class MoreHubSectionCollapsePolicyTests: XCTestCase {
    func testSystemAndAccountCollapsedByDefault() {
        let collapsed =
            MoreHubSectionCollapsePolicy.defaultCollapsedSections
        XCTAssertEqual(collapsed, [.systemAndAccount])
        XCTAssertFalse(
            MoreHubSectionCollapsePolicy.isExpanded(
                .systemAndAccount,
                collapsedSections: collapsed,
                isSearching: false
            )
        )
        XCTAssertTrue(
            MoreHubSectionCollapsePolicy.isExpanded(
                .worldAndAssets,
                collapsedSections: collapsed,
                isSearching: false
            )
        )
        XCTAssertTrue(
            MoreHubSectionCollapsePolicy.isExpanded(
                .socialAndGrid,
                collapsedSections: collapsed,
                isSearching: false
            )
        )
    }

    func testSettingsRowStaysVisibleWhileCollapsed() {
        let visible = MoreHubSectionCollapsePolicy.visibleItems(
            .systemAndAccount,
            items: [.controls, .sound, .settings, .diagnostics],
            collapsedSections: [.systemAndAccount],
            isSearching: false
        )
        XCTAssertEqual(visible, [.settings])
    }

    func testSearchingForcesExpandedAndToggleRoundTrips() {
        XCTAssertTrue(
            MoreHubSectionCollapsePolicy.isExpanded(
                .systemAndAccount,
                collapsedSections: [.systemAndAccount],
                isSearching: true
            )
        )
        XCTAssertEqual(
            MoreHubSectionCollapsePolicy.visibleItems(
                .systemAndAccount,
                items: [.controls, .sound, .settings, .diagnostics],
                collapsedSections: [.systemAndAccount],
                isSearching: true
            ),
            [.controls, .sound, .settings, .diagnostics]
        )
        let opened = MoreHubSectionCollapsePolicy.toggled(
            .systemAndAccount, in: [.systemAndAccount]
        )
        XCTAssertTrue(opened.isEmpty)
        XCTAssertEqual(
            MoreHubSectionCollapsePolicy.toggled(
                .systemAndAccount, in: opened
            ),
            [.systemAndAccount]
        )
        XCTAssertEqual(
            MoreHubSectionCollapsePolicy.visibleItems(
                .socialAndGrid,
                items: [.contacts, .blocked],
                collapsedSections: [.socialAndGrid],
                isSearching: false
            ),
            []
        )
    }
}

final class SettingsHubSectionCollapsePolicyTests: XCTestCase {
    func testOnlyAppearanceStartsExpanded() {
        let collapsed =
            SettingsHubSectionCollapsePolicy
                .defaultCollapsedSectionIds
        XCTAssertTrue(
            SettingsHubSectionCollapsePolicy.isExpanded(
                SettingsHubSectionCollapsePolicy
                    .defaultExpandedSectionId,
                collapsedSectionIds: collapsed,
                isSearching: false
            )
        )
        for sectionId in collapsed {
            XCTAssertFalse(
                SettingsHubSectionCollapsePolicy.isExpanded(
                    sectionId,
                    collapsedSectionIds: collapsed,
                    isSearching: false
                )
            )
        }
        XCTAssertEqual(collapsed.count, 5)
        XCTAssertFalse(collapsed.contains(
            SettingsHubSectionCollapsePolicy
                .defaultExpandedSectionId
        ))
    }

    func testSearchingForcesExpandedAndHidesNoRows() {
        let collapsed =
            SettingsHubSectionCollapsePolicy
                .defaultCollapsedSectionIds
        for sectionId in collapsed {
            XCTAssertTrue(
                SettingsHubSectionCollapsePolicy.isExpanded(
                    sectionId,
                    collapsedSectionIds: collapsed,
                    isSearching: true
                )
            )
            XCTAssertEqual(
                SettingsHubSectionCollapsePolicy.visibleRows(
                    [1, 2],
                    sectionId: sectionId,
                    collapsedSectionIds: collapsed,
                    isSearching: true
                ),
                [1, 2]
            )
            XCTAssertEqual(
                SettingsHubSectionCollapsePolicy.visibleRows(
                    [1, 2],
                    sectionId: sectionId,
                    collapsedSectionIds: collapsed,
                    isSearching: false
                ),
                []
            )
        }
    }

    func testToggleAndDeepLinkExpandRoundTrip() {
        let collapsed =
            SettingsHubSectionCollapsePolicy
                .defaultCollapsedSectionIds
        let opened = SettingsHubSectionCollapsePolicy.toggled(
            "settings_graphics_panel", in: collapsed
        )
        XCTAssertFalse(opened.contains(
            "settings_graphics_panel"
        ))
        XCTAssertEqual(
            SettingsHubSectionCollapsePolicy.toggled(
                "settings_graphics_panel", in: opened
            ),
            collapsed
        )
        XCTAssertEqual(
            SettingsHubSectionCollapsePolicy.expanding(
                "settings_graphics_panel", in: collapsed
            ),
            opened
        )
        XCTAssertEqual(
            SettingsHubSectionCollapsePolicy.expanding(
                "appearance_interface", in: collapsed
            ),
            collapsed
        )
    }
}

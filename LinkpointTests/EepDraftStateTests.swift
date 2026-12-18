// EepDraftStateTests.swift — Unit tests for the pure-Swift EEP Environment Studio
// model (`EepDraftState`, `EepEditorSessionState`) and world HUD wiring
// (`WorldCockpitState`, `WorldToolsMenu`, `WorldDrawerGeometry`).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class EepDraftStateTests: XCTestCase {
    // MARK: - Initialization & Day Length Conversion

    func testFromEnvironmentInitializesAllSlidersAndDayLength() {
        let sky = EepSkyParameters(
            sunAzimuth: 214,
            sunElevation: 28,
            sunlightR: 1.15,
            sunlightG: 0.85,
            sunlightB: 0.55,
            ambientLevel: 0.42,
            blueHorizonR: 0.60,
            blueHorizonG: 0.50,
            blueHorizonB: 0.70,
            hazeHorizon: 0.85,
            hazeDensity: 1.40,
            cloudShadow: 0.65,
            cloudScale: 1.25,
            starBrightness: 120,
            moonBrightness: 1.10,
            gamma: 1.35,
            probeAmbiance: 0.90
        )
        let water = EepWaterParameters(
            fogR: 0.12,
            fogG: 0.34,
            fogB: 0.56,
            waterFogDensity: 6.5,
            underwaterFogMod: 0.75,
            fresnelScale: 0.60,
            fresnelOffset: 0.30,
            blurMultiplier: 0.15,
            waveSpeed: -1.25
        )
        let env = EepEnvironmentSnapshot(
            sky: sky,
            water: water,
            dayLengthSeconds: 21_600.0, // 6 hours
            regionName: "Sandbox Island",
            parcelLocalId: 42,
            parcelName: "Sunset Pier"
        )

        let draft = EepDraftState.fromEnvironment(env)
        XCTAssertEqual(draft.dayLengthHours, 6.0, accuracy: 1e-4)
        XCTAssertEqual(draft.dayLengthSeconds, 21_600.0, accuracy: 1e-2)
        XCTAssertEqual(draft.sunAzimuth, 214, accuracy: 1e-4)
        XCTAssertEqual(draft.sunElevation, 28, accuracy: 1e-4)
        XCTAssertEqual(draft.sunlightR, 1.15, accuracy: 1e-4)
        XCTAssertEqual(draft.sunlightG, 0.85, accuracy: 1e-4)
        XCTAssertEqual(draft.sunlightB, 0.55, accuracy: 1e-4)
        XCTAssertEqual(draft.ambientLevel, 0.42, accuracy: 1e-4)
        XCTAssertEqual(draft.starBrightness, 120, accuracy: 1e-4)
        XCTAssertEqual(draft.waterFogDensity, 6.5, accuracy: 1e-4)
        XCTAssertEqual(draft.waveSpeed, -1.25, accuracy: 1e-4)
        XCTAssertFalse(draft.useFourPhaseCycle)
        XCTAssertFalse(draft.isDirty)
    }

    func testFromEnvironmentClampsOutOfRangeValuesAndNonPositiveDayLength() {
        let env = EepEnvironmentSnapshot(
            sky: EepSkyParameters(
                sunAzimuth: 999,
                sunElevation: -120,
                sunlightR: 9.0,
                starBrightness: -10,
                gamma: 0.01
            ),
            water: EepWaterParameters(
                waterFogDensity: 99,
                blurMultiplier: 5.0,
                waveSpeed: -50
            ),
            dayLengthSeconds: 0
        )

        let draft = EepDraftState.fromEnvironment(env)
        XCTAssertEqual(draft.sunAzimuth, 360, accuracy: 1e-4)
        XCTAssertEqual(draft.sunElevation, -45, accuracy: 1e-4)
        XCTAssertEqual(draft.sunlightR, 1.5, accuracy: 1e-4)
        XCTAssertEqual(draft.starBrightness, 0, accuracy: 1e-4)
        XCTAssertEqual(draft.gamma, 0.4, accuracy: 1e-4)
        XCTAssertEqual(draft.waterFogDensity, 10, accuracy: 1e-4)
        XCTAssertEqual(draft.blurMultiplier, 0.25, accuracy: 1e-4)
        XCTAssertEqual(draft.waveSpeed, -3, accuracy: 1e-4)
        XCTAssertEqual(draft.dayLengthHours, 4.0, accuracy: 1e-4)
    }

    func testFromEnvironmentFallsBackToFourHoursForNonFiniteDayLength() {
        let env = EepEnvironmentSnapshot(dayLengthSeconds: .nan)
        let draft = EepDraftState.fromEnvironment(env)
        XCTAssertEqual(draft.dayLengthHours, 4.0, accuracy: 1e-4)
    }

    // MARK: - Dirty Tracking & Day Length Live Preview

    func testDayLengthChangePreviewsImmediatelyOnlyInFourPhaseMode() {
        var session = EepEditorSessionState(
            environment: EepEnvironmentSnapshot(dayLengthSeconds: 14_400.0),
            isConnected: true
        )

        // In fixed mode, changing dayLengthHours updates draft without triggering local preview.
        XCTAssertFalse(session.draft.useFourPhaseCycle)
        let fixedPayload = session.updateDayLengthHours(8.0)
        XCTAssertNil(fixedPayload)
        XCTAssertEqual(session.draft.dayLengthHours, 8.0, accuracy: 1e-4)
        XCTAssertTrue(session.draft.isDirty)
        XCTAssertFalse(session.hasLocalOverride)

        // Enable 4-phase day cycle mode.
        _ = session.updateDraftAndPreview { $0.useFourPhaseCycle = true }
        XCTAssertTrue(session.draft.useFourPhaseCycle)

        // Now changing dayLengthHours triggers an immediate live local preview payload.
        let livePayload = session.updateDayLengthHours(12.0)
        XCTAssertNotNil(livePayload)
        XCTAssertEqual(livePayload?.useFourPhaseCycle, true)
        XCTAssertEqual(livePayload?.dayLengthSeconds ?? 0, 43_200.0, accuracy: 1e-2)
        XCTAssertTrue(session.hasLocalOverride)
    }

    func testTimeOfDayScrubAutomaticallyActivatesFourPhaseMode() {
        var draft = EepDraftState.fromEnvironment(.fallback)
        XCTAssertFalse(draft.useFourPhaseCycle)
        draft.updateTimeOfDayFraction(0.75)
        XCTAssertTrue(draft.useFourPhaseCycle)
        XCTAssertEqual(draft.timeOfDayFraction, 0.75, accuracy: 1e-4)
        XCTAssertEqual(EepDraftState.formatCycleHour(0.75), "18:00")
        XCTAssertEqual(EepDraftState.formatCycleHour(0.5), "12:00")
    }

    // MARK: - Revert Behavior

    func testRevertRebuildsDraftFromRegionBaselineWithoutLeakingPreviousEdits() {
        let regionEnv = EepEnvironmentSnapshot(
            sky: EepSkyParameters(sunlightR: 0.90, starBrightness: 15),
            water: EepWaterParameters(waterFogDensity: 3.5),
            dayLengthSeconds: 14_400.0,
            regionName: "Caldera",
            parcelLocalId: 7,
            parcelName: "Vista Deck"
        )
        var session = EepEditorSessionState(environment: regionEnv, isConnected: true)
        XCTAssertFalse(session.draft.isDirty)

        // User drags sunlightR, waterFogDensity, and enables 4-phase mode.
        _ = session.updateDraftAndPreview {
            $0.sunlightR = 1.45
            $0.waterFogDensity = 8.5
            $0.useFourPhaseCycle = true
        }
        XCTAssertTrue(session.draft.isDirty)
        XCTAssertTrue(session.hasLocalOverride)
        XCTAssertEqual(session.draft.buildSky().sunlightR, 1.45, accuracy: 1e-4)
        XCTAssertEqual(session.draft.buildWater().waterFogDensity, 8.5, accuracy: 1e-4)

        // User taps Revert -> rebuilt cleanly from region baseline.
        session.revert(to: regionEnv)
        XCTAssertFalse(session.hasLocalOverride)
        XCTAssertFalse(session.draft.isDirty)
        XCTAssertFalse(session.draft.useFourPhaseCycle)
        XCTAssertEqual(session.statusMessage, "Reverted to region/parcel sky")
        XCTAssertNil(session.errorMessage)

        // Dragging a different slider afterwards must not leak previous sunlightR/fogDensity edits.
        _ = session.updateDraftAndPreview { $0.starBrightness = 320 }
        XCTAssertEqual(session.draft.buildSky().sunlightR, 0.90, accuracy: 1e-4)
        XCTAssertEqual(session.draft.buildWater().waterFogDensity, 3.5, accuracy: 1e-4)
        XCTAssertEqual(session.draft.buildSky().starBrightness, 320, accuracy: 1e-4)
        XCTAssertFalse(session.draft.useFourPhaseCycle)
    }

    // MARK: - Parcel / Region Apply Gating & Confirmation Copy

    func testParcelAndRegionApplyGatingAndConfirmationMessages() {
        let envWithParcel = EepEnvironmentSnapshot(
            regionName: "Aurelia",
            parcelLocalId: 12,
            parcelName: "Sky Garden"
        )
        var session = EepEditorSessionState(
            environment: envWithParcel,
            isConnected: true,
            supportsParcelGridApply: true,
            supportsRegionGridApply: true
        )

        XCTAssertTrue(session.canApplyToParcel)
        XCTAssertTrue(session.canApplyToRegion)
        XCTAssertEqual(session.subtitle, "Parcel: Sky Garden")

        let parcelConfirm = session.requestGridApply(.parcel)
        XCTAssertEqual(parcelConfirm?.scope, .parcel)
        XCTAssertEqual(parcelConfirm?.targetName, "Sky Garden")
        XCTAssertTrue(parcelConfirm?.message.contains("Sky Garden") == true)
        XCTAssertTrue(parcelConfirm?.message.contains("Other residents") == true)

        let regionConfirm = session.requestGridApply(.region)
        XCTAssertEqual(regionConfirm?.scope, .region)
        XCTAssertEqual(regionConfirm?.targetName, "Aurelia")
        XCTAssertTrue(regionConfirm?.message.contains("Aurelia") == true)
        XCTAssertTrue(regionConfirm?.message.contains("Other residents") == true)

        // Busy state disables both Apply actions and Revert.
        session.isWorking = true
        XCTAssertFalse(session.canApplyToParcel)
        XCTAssertFalse(session.canApplyToRegion)
        XCTAssertFalse(session.canRevert)
        XCTAssertNil(session.requestGridApply(.parcel))
        XCTAssertNil(session.requestGridApply(.region))

        // Unavailable parcel disables only Parcel apply.
        session.isWorking = false
        session.parcelLocalId = nil
        session.parcelName = nil
        XCTAssertFalse(session.canApplyToParcel)
        XCTAssertTrue(session.canApplyToRegion)
        XCTAssertNil(session.requestGridApply(.parcel))
        XCTAssertEqual(session.subtitle, "Local / Region Environment")
    }

    func testCompleteGridApplyClearsLocalOverrideAndUpdatesBaseline() {
        var session = EepEditorSessionState(
            environment: EepEnvironmentSnapshot(regionName: "Aurelia", parcelLocalId: 5, parcelName: "Pier"),
            isConnected: true
        )
        _ = session.updateDraftAndPreview { $0.sunElevation = 12 }
        XCTAssertTrue(session.hasLocalOverride)
        XCTAssertTrue(session.draft.isDirty)

        let updated = EepEnvironmentSnapshot(
            sky: session.draft.buildSky(),
            water: session.draft.buildWater(),
            dayLengthSeconds: session.draft.dayLengthSeconds,
            regionName: "Aurelia",
            parcelLocalId: 5,
            parcelName: "Pier"
        )
        session.completeGridApply(scope: .parcel, updatedRegionEnvironment: updated)
        XCTAssertFalse(session.hasLocalOverride)
        XCTAssertFalse(session.draft.isDirty)
        XCTAssertEqual(session.statusMessage, "Applied EEP to parcel")
    }

    // MARK: - Peek Collapse State Preservation

    func testPeekTogglePreservesUnsavedDraftAndActiveTab() {
        var session = EepEditorSessionState(environment: .fallback, isConnected: true)
        session.activeTab = .water
        _ = session.updateDraftAndPreview {
            $0.fogB = 0.88
            $0.waterFogDensity = 7.25
        }

        XCTAssertFalse(session.isCollapsed)
        session.togglePeek()
        XCTAssertTrue(session.isCollapsed)
        XCTAssertEqual(session.activeTab, .water)
        XCTAssertEqual(session.draft.fogB, 0.88, accuracy: 1e-4)
        XCTAssertEqual(session.draft.waterFogDensity, 7.25, accuracy: 1e-4)
        XCTAssertTrue(session.draft.isDirty)

        session.togglePeek()
        XCTAssertFalse(session.isCollapsed)
        XCTAssertEqual(session.activeTab, .water)
        XCTAssertEqual(session.draft.fogB, 0.88, accuracy: 1e-4)
    }

    // MARK: - RLVa / Connection Gating & Disconnect Reset

    func testCanOpenEepEditorGatingAndDisconnectReset() {
        XCTAssertFalse(EepEditorSessionState.canOpenEepEditor(
            isConnected: false, rlvaEnabled: false, rlvaCanSetEnvironment: true
        ))
        XCTAssertTrue(EepEditorSessionState.canOpenEepEditor(
            isConnected: true, rlvaEnabled: false, rlvaCanSetEnvironment: false
        ))
        XCTAssertFalse(EepEditorSessionState.canOpenEepEditor(
            isConnected: true, rlvaEnabled: true, rlvaCanSetEnvironment: false
        ))
        XCTAssertTrue(EepEditorSessionState.canOpenEepEditor(
            isConnected: true, rlvaEnabled: true, rlvaCanSetEnvironment: true
        ))

        var session = EepEditorSessionState(
            environment: EepEnvironmentSnapshot(regionName: "Solstice", parcelLocalId: 9, parcelName: "Bay"),
            isConnected: true
        )
        session.activeTab = .dayCycle
        session.togglePeek()
        _ = session.updateDraftAndPreview { $0.sunAzimuth = 42 }

        session.resetForDisconnectOrLogout()
        XCTAssertFalse(session.isConnected)
        XCTAssertFalse(session.isCollapsed)
        XCTAssertEqual(session.activeTab, .sky)
        XCTAssertFalse(session.hasLocalOverride)
        XCTAssertFalse(session.draft.isDirty)
        XCTAssertNil(session.parcelLocalId)
        XCTAssertNil(session.regionName)
    }

    func testWorldCockpitAndToolsMenuIntegration() {
        var cockpit = WorldCockpitState()
        // Disconnected at rest: Environment item is hidden.
        XCTAssertFalse(cockpit.canOpenEepEditor)
        XCTAssertFalse(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.eepEditor))

        // Connected without RLVa restriction: Environment item appears and tools chip highlights when open.
        cockpit.isConnected = true
        XCTAssertTrue(cockpit.canOpenEepEditor)
        XCTAssertTrue(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.eepEditor))

        cockpit.toggleTool(.eepEditor)
        XCTAssertEqual(cockpit.activeTool, .eepEditor)
        XCTAssertTrue(cockpit.toolsChipActive)

        // RLVa restriction closes the EEP drawer cleanly.
        cockpit.rlvaEnabled = true
        cockpit.rlvaCanSetEnvironment = false
        XCTAssertFalse(cockpit.canOpenEepEditor)
        cockpit.closeEepEditorIfRestricted()
        XCTAssertEqual(cockpit.activeTool, .none)
    }

    func testAssetNameClampedToSixtyThreeCharacters() {
        var draft = EepDraftState.fromEnvironment(.fallback)
        draft.setAssetName(String(repeating: "A", count: 90))
        XCTAssertEqual(draft.assetName.count, 63)
    }

    func testEepDrawerGeometryConstants() {
        XCTAssertEqual(WorldDrawerGeometry.eepDrawerTopOffset, 60)
        XCTAssertEqual(WorldDrawerGeometry.eepDrawerMaxWidth, 400)
    }

    // MARK: - Capability-Gated Grid Apply

    func testGridApplyDisabledByDefaultWhenCapabilitiesUnsupported() {
        let envWithParcel = EepEnvironmentSnapshot(
            regionName: "Aurelia",
            parcelLocalId: 12,
            parcelName: "Sky Garden"
        )
        var session = EepEditorSessionState(environment: envWithParcel, isConnected: true)

        XCTAssertFalse(session.supportsParcelGridApply)
        XCTAssertFalse(session.supportsRegionGridApply)
        XCTAssertFalse(session.canApplyToParcel)
        XCTAssertFalse(session.canApplyToRegion)
        XCTAssertNil(session.requestGridApply(.parcel))
        XCTAssertNil(session.requestGridApply(.region))
        XCTAssertNil(session.pendingGridApply)

        // Enabling only parcel capability leaves region disabled.
        session.supportsParcelGridApply = true
        XCTAssertTrue(session.canApplyToParcel)
        XCTAssertFalse(session.canApplyToRegion)
        XCTAssertNotNil(session.requestGridApply(.parcel))
        XCTAssertNil(session.requestGridApply(.region))

        // Enabling only region capability leaves parcel disabled.
        session.cancelPendingGridApply()
        session.supportsParcelGridApply = false
        session.supportsRegionGridApply = true
        XCTAssertFalse(session.canApplyToParcel)
        XCTAssertTrue(session.canApplyToRegion)
        XCTAssertNil(session.requestGridApply(.parcel))
        XCTAssertNotNil(session.requestGridApply(.region))
    }

    // MARK: - Local EEP Preset Persistence

    func testEepPresetStoreRoundTripPersistenceAndClamping() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("eep-presets-roundtrip-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = EepPresetStore(rootDirectory: tempRoot)
        XCTAssertTrue(store.load(gridKey: "secondlife", name: "Alice Resident").isEmpty)

        var skyDraft = EepDraftState.fromEnvironment(.fallback, assetName: "  Golden Hour  ", saveTarget: .sky)
        skyDraft.sunAzimuth = 500 // clamped to 360
        skyDraft.sunElevation = -90 // clamped to -45
        skyDraft.starBrightness = 250

        var waterDraft = EepDraftState.fromEnvironment(.fallback, assetName: "Deep Reef", saveTarget: .water)
        waterDraft.fogR = 0.05
        waterDraft.fogB = 0.92
        waterDraft.waterFogDensity = 20 // clamped to 10
        waterDraft.waveSpeed = -1.5

        var dayDraft = EepDraftState.fromEnvironment(.fallback, assetName: "Solstice Cycle", saveTarget: .dayCycle)
        dayDraft.useFourPhaseCycle = true
        dayDraft.dayLengthHours = 8
        dayDraft.timeOfDayFraction = 0.75

        let skyRecord = EepPresetRecord.fromDraft(skyDraft, id: "preset-sky", updatedAtEpochSeconds: 100)
        let waterRecord = EepPresetRecord.fromDraft(waterDraft, id: "preset-water", updatedAtEpochSeconds: 200)
        let dayRecord = EepPresetRecord.fromDraft(dayDraft, id: "preset-day", updatedAtEpochSeconds: 300)

        try store.upsert(skyRecord, gridKey: "secondlife", name: "Alice Resident")
        try store.upsert(waterRecord, gridKey: "secondlife", name: "Alice Resident")
        try store.upsert(dayRecord, gridKey: "secondlife", name: "Alice Resident")

        // Reload via a fresh store instance simulating app restart.
        let reloadedStore = EepPresetStore(rootDirectory: tempRoot)
        let loaded = reloadedStore.load(gridKey: "secondlife", name: "Alice Resident")
        XCTAssertEqual(loaded.count, 3)
        XCTAssertEqual(loaded[0].name, "Solstice Cycle")
        XCTAssertEqual(loaded[0].target, .dayCycle)
        XCTAssertTrue(loaded[0].useFourPhaseCycle)
        XCTAssertEqual(loaded[0].dayLengthHours, 8, accuracy: 1e-4)
        XCTAssertEqual(loaded[0].timeOfDayFraction, 0.75, accuracy: 1e-4)

        XCTAssertEqual(loaded[1].name, "Deep Reef")
        XCTAssertEqual(loaded[1].target, .water)
        XCTAssertEqual(loaded[1].water.waterFogDensity, 10, accuracy: 1e-4)
        XCTAssertEqual(loaded[1].water.waveSpeed, -1.5, accuracy: 1e-4)

        XCTAssertEqual(loaded[2].name, "Golden Hour")
        XCTAssertEqual(loaded[2].target, .sky)
        XCTAssertEqual(loaded[2].sky.sunAzimuth, 360, accuracy: 1e-4)
        XCTAssertEqual(loaded[2].sky.sunElevation, -45, accuracy: 1e-4)
        XCTAssertEqual(loaded[2].sky.starBrightness, 250, accuracy: 1e-4)

        // Updating by matching name + target replaces existing record without duplicating.
        var updatedSkyDraft = skyDraft
        updatedSkyDraft.starBrightness = 410
        let updatedSky = EepPresetRecord.fromDraft(updatedSkyDraft, id: "different-id", updatedAtEpochSeconds: 400)
        let afterUpsert = try reloadedStore.upsert(updatedSky, gridKey: "secondlife", name: "Alice Resident")
        XCTAssertEqual(afterUpsert.count, 3)
        XCTAssertEqual(afterUpsert[0].id, "preset-sky")
        XCTAssertEqual(afterUpsert[0].sky.starBrightness, 410, accuracy: 1e-4)

        // Deleting a preset removes it from disk.
        let afterDelete = try reloadedStore.delete(id: "preset-water", gridKey: "secondlife", name: "Alice Resident")
        XCTAssertEqual(afterDelete.count, 2)
        XCTAssertFalse(reloadedStore.load(gridKey: "secondlife", name: "Alice Resident").contains { $0.id == "preset-water" })
    }

    func testApplyPresetUpdatesDraftAccordingToTarget() {
        var session = EepEditorSessionState(environment: .fallback, isConnected: true)
        session.draft.fogB = 0.66

        let skyPreset = EepPresetRecord(
            id: "sky-1",
            name: "Amber Dusk",
            target: .sky,
            sky: EepSkyParameters(sunAzimuth: 245, sunElevation: 12),
            water: EepWaterParameters(fogB: 0.11),
            useFourPhaseCycle: true,
            dayLengthHours: 10,
            timeOfDayFraction: 0.8
        )
        let skyPayload = session.applyPreset(skyPreset)
        XCTAssertEqual(skyPayload.sky.sunAzimuth, 245, accuracy: 1e-4)
        XCTAssertEqual(skyPayload.sky.sunElevation, 12, accuracy: 1e-4)
        // Sky preset leaves existing water fogB untouched.
        XCTAssertEqual(skyPayload.water.fogB, 0.66, accuracy: 1e-4)
        XCTAssertEqual(session.draft.assetName, "Amber Dusk")
        XCTAssertEqual(session.draft.saveTarget, .sky)
        XCTAssertTrue(session.hasLocalOverride)
        XCTAssertNil(session.errorMessage)

        let waterPreset = EepPresetRecord(
            id: "water-1",
            name: "Lagoon",
            target: .water,
            sky: EepSkyParameters(sunAzimuth: 10),
            water: EepWaterParameters(fogB: 0.91, waveSpeed: 1.8),
            useFourPhaseCycle: false,
            dayLengthHours: 4,
            timeOfDayFraction: 0.5
        )
        let waterPayload = session.applyPreset(waterPreset)
        // Water preset updates water while preserving current sky azimuth.
        XCTAssertEqual(waterPayload.sky.sunAzimuth, 245, accuracy: 1e-4)
        XCTAssertEqual(waterPayload.water.fogB, 0.91, accuracy: 1e-4)
        XCTAssertEqual(waterPayload.water.waveSpeed, 1.8, accuracy: 1e-4)
        XCTAssertEqual(session.draft.saveTarget, .water)

        let dayPreset = EepPresetRecord(
            id: "day-1",
            name: "Full Cycle",
            target: .dayCycle,
            sky: EepSkyParameters(sunAzimuth: 90),
            water: EepWaterParameters(fogB: 0.44),
            useFourPhaseCycle: true,
            dayLengthHours: 6,
            timeOfDayFraction: 0.25
        )
        let dayPayload = session.applyPreset(dayPreset)
        XCTAssertEqual(dayPayload.sky.sunAzimuth, 90, accuracy: 1e-4)
        XCTAssertEqual(dayPayload.water.fogB, 0.44, accuracy: 1e-4)
        XCTAssertTrue(dayPayload.useFourPhaseCycle)
        XCTAssertEqual(dayPayload.dayLengthSeconds, 21_600, accuracy: 1e-2)
        XCTAssertEqual(dayPayload.timeOfDayFraction, 0.25, accuracy: 1e-4)
    }

    func testEepPresetStoreCorruptFileRecovery() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("eep-presets-corrupt-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let rawFileStore = AccountFileStore(category: EepPresetStore.category, rootDirectory: tempRoot)
        try rawFileStore.saveStringThrowing(
            "{ not valid json !!!",
            fileName: EepPresetStore.fileName,
            gridKey: "secondlife",
            name: "Bob Resident"
        )

        let store = EepPresetStore(rootDirectory: tempRoot)
        XCTAssertTrue(store.load(gridKey: "secondlife", name: "Bob Resident").isEmpty)

        // Subsequent save overwrites corrupt file cleanly.
        let draft = EepDraftState.fromEnvironment(.fallback, assetName: "Recovered Sky", saveTarget: .sky)
        let saved = try store.upsert(
            EepPresetRecord.fromDraft(draft),
            gridKey: "secondlife",
            name: "Bob Resident"
        )
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(store.load(gridKey: "secondlife", name: "Bob Resident").first?.name, "Recovered Sky")
    }

    func testEepPresetStoreWriteFailureThrows() throws {
        let blockingFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("eep-presets-blocker-\(UUID().uuidString)")
        try "blocker".write(to: blockingFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: blockingFile) }

        let store = EepPresetStore(rootDirectory: blockingFile)
        let draft = EepDraftState.fromEnvironment(.fallback, assetName: "Blocked", saveTarget: .sky)
        XCTAssertThrowsError(
            try store.upsert(
                EepPresetRecord.fromDraft(draft),
                gridKey: "secondlife",
                name: "Blocked Resident"
            )
        )
    }

    @MainActor
    func testRenderingSettingsStorePresetLifecycleAndApplyPreview() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("eep-store-lifecycle-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let presetStore = EepPresetStore(rootDirectory: tempRoot)
        let settingsStore = RenderingSettingsStore(eepPresetStore: presetStore)
        settingsStore.bindSession(gridKey: "secondlife", name: "Clara Resident")
        XCTAssertTrue(settingsStore.eepPresets.isEmpty)

        var session = EepEditorSessionState(environment: .fallback, isConnected: true)
        _ = session.updateDraftAndPreview {
            $0.sunAzimuth = 275
            $0.fogB = 0.77
            $0.assetName = "Twilight Bay"
            $0.saveTarget = .sky
        }

        let saved = try settingsStore.saveEepPreset(from: session.draft)
        XCTAssertEqual(saved.name, "Twilight Bay")
        XCTAssertEqual(settingsStore.eepPresets.count, 1)

        // Revert session and re-apply saved preset; verify immediate local preview update.
        session.revert(to: .fallback)
        XCTAssertEqual(session.draft.sunAzimuth, EepSkyParameters.default.sunAzimuth, accuracy: 1e-4)

        let preview = settingsStore.applyEepPreset(saved, to: &session)
        XCTAssertEqual(preview.sky.sunAzimuth, 275, accuracy: 1e-4)
        XCTAssertEqual(settingsStore.eepLocalPreview, preview)
        XCTAssertTrue(session.hasLocalOverride)
        XCTAssertEqual(session.draft.sunAzimuth, 275, accuracy: 1e-4)

        // Fresh store simulates app restart and reloads persisted preset on bindSession.
        let restartedStore = RenderingSettingsStore(eepPresetStore: presetStore)
        restartedStore.bindSession(gridKey: "secondlife", name: "Clara Resident")
        XCTAssertEqual(restartedStore.eepPresets.count, 1)
        XCTAssertEqual(restartedStore.eepPresets.first?.name, "Twilight Bay")

        // Delete preset and verify removal and logout reset.
        let removed = try restartedStore.deleteEepPreset(id: saved.id)
        XCTAssertEqual(removed.id, saved.id)
        XCTAssertTrue(restartedStore.eepPresets.isEmpty)

        restartedStore.resetForLogout()
        XCTAssertTrue(restartedStore.eepPresets.isEmpty)
        XCTAssertNil(restartedStore.eepLocalPreview)
    }

    // MARK: - Live EEP Grid Apply & Inventory Settings Upload

    func testEepDraftToExtEnvironmentLlsdXmlAndBeginGridApply() {
        var draft = EepDraftState.fromEnvironment(.fallback, assetName: "Sunset & Glow", saveTarget: .sky)
        draft.sunAzimuth = 215
        draft.sunElevation = 18
        draft.dayLengthHours = 6

        let xml = draft.toExtEnvironmentLlsdXml(scope: .parcel)
        XCTAssertTrue(xml.contains("<llsd><map>"))
        XCTAssertTrue(xml.contains("<key>scope</key><string>parcel</string>"))
        XCTAssertTrue(xml.contains("<key>name</key><string>Sunset &amp; Glow</string>"))
        XCTAssertTrue(xml.contains("<key>sun_azimuth</key>"))

        var session = EepEditorSessionState(
            environment: EepEnvironmentSnapshot(regionName: "Solstice", parcelLocalId: 4, parcelName: "Pier"),
            isConnected: true,
            supportsParcelGridApply: true,
            supportsRegionGridApply: true,
            supportsInventoryAssetUpload: true
        )
        XCTAssertTrue(session.supportsInventoryAssetUpload)
        session.beginGridApply(.parcel)
        XCTAssertTrue(session.isWorking)
        XCTAssertNil(session.errorMessage)
        XCTAssertNil(session.pendingGridApply)
    }

    @MainActor
    func testRenderingSettingsStoreLiveEepGridApplyAndInventoryUpload() async {
        let store = RenderingSettingsStore()
        store.bindSession(gridKey: "sl", name: "Test Resident")
        let draft = EepDraftState.fromEnvironment(.fallback, assetName: "Live Dusk", saveTarget: .sky)

        // Default capabilities are fail-closed.
        let unsupportedResult = await store.applyEepToGrid(scope: .region, parcelLocalId: nil, draft: draft)
        if case .failure(let error as EepGridWriteError) = unsupportedResult {
            XCTAssertEqual(error, .unsupportedOnBuild(.region))
        } else {
            XCTFail("Expected unsupportedOnBuild(.region) when eepGridApply capability is false")
        }

        store.applyBaseCapabilities(.allLive)
        var capturedScope: EepGridApplyScope?
        var capturedParcelId: Int?
        let expectedSnapshot = EepEnvironmentSnapshot(regionName: "Test Region", parcelLocalId: 12, parcelName: "Pier")
        store.onApplyEepToGrid = { scope, parcelLocalId, _ in
            capturedScope = scope
            capturedParcelId = parcelLocalId
            return .success(expectedSnapshot)
        }
        let applyResult = await store.applyEepToGrid(scope: .parcel, parcelLocalId: 12, draft: draft)
        if case .success(let snapshot) = applyResult {
            XCTAssertEqual(snapshot, expectedSnapshot)
        } else {
            XCTFail("Expected successful EEP grid apply")
        }
        XCTAssertEqual(capturedScope, .parcel)
        XCTAssertEqual(capturedParcelId, 12)

        var uploadedName: String?
        let expectedAssetId = UUID()
        store.onSaveEepInventoryAsset = { savedDraft in
            uploadedName = savedDraft.assetName
            return .success(expectedAssetId)
        }
        let uploadResult = await store.saveEepInventoryAsset(from: draft)
        if case .success(let assetId) = uploadResult {
            XCTAssertEqual(assetId, expectedAssetId)
        } else {
            XCTFail("Expected successful EEP inventory asset upload")
        }
        XCTAssertEqual(uploadedName, "Live Dusk")

        store.resetForLogout()
        XCTAssertEqual(store.baseCapabilities, .none)
    }

    @MainActor
    func testRenderingSettingsStoreSkyPrecedenceAndQuickPresetClearsPreview() {
        let store = RenderingSettingsStore()
        let baseline = store.resolvedEepSkyState
        XCTAssertEqual(store.quickPrefsSkyPreset, .region)
        XCTAssertNil(store.eepLocalPreview)
        XCTAssertEqual(baseline.presetLabel, "Region")

        // Selecting a QuickSkyPreset updates resolved sky state and WorldSkyConfig.
        store.applyQuickSkyPreset(.sunset)
        let sunsetState = store.resolvedEepSkyState
        XCTAssertEqual(store.quickPrefsSkyPreset, .sunset)
        XCTAssertEqual(sunsetState.presetLabel, "Sunset")
        XCTAssertNotEqual(sunsetState.worldSkyConfig, baseline.worldSkyConfig)

        // Active eepLocalPreview overrides quickPrefsSkyPreset.
        var customSky = EepSkyParameters.default
        customSky.sunAzimuth = 310.0
        customSky.sunElevation = 18.0
        customSky.sunlightR = 0.96
        customSky.sunlightG = 0.62
        customSky.sunlightB = 0.30
        customSky.ambientLevel = 0.42
        var customWater = EepWaterParameters.default
        customWater.fogR = 0.20
        customWater.fogG = 0.40
        customWater.fogB = 0.60
        let preview = EepLocalPreviewPayload(
            sky: customSky,
            water: customWater,
            useFourPhaseCycle: false,
            dayLengthSeconds: 14_400,
            timeOfDayFraction: 0.5,
            assetName: "Amber Cove"
        )
        let prePreviewWater = store.currentWaterFogSettings
        store.applyEepLocalPreview(preview)
        XCTAssertEqual(store.eepLocalPreview, preview)
        XCTAssertEqual(store.resolvedEepSkyState.presetLabel, "Amber Cove")
        XCTAssertEqual(store.resolvedEepSkyState.sunAzimuthDegrees, 310.0, accuracy: 1e-4)

        // Clearing local preview falls back to the active quickPrefsSkyPreset (.sunset).
        store.clearEepLocalPreview()
        XCTAssertNil(store.eepLocalPreview)
        XCTAssertEqual(store.currentWaterFogSettings, prePreviewWater)
        XCTAssertEqual(store.resolvedEepSkyState, sunsetState)

        // Re-applying preview, then selecting another QuickSkyPreset clears the preview.
        store.applyEepLocalPreview(preview)
        XCTAssertNotNil(store.eepLocalPreview)
        store.applyQuickSkyPreset(.midday)
        XCTAssertNil(store.eepLocalPreview)
        XCTAssertEqual(store.quickPrefsSkyPreset, .midday)
        XCTAssertEqual(store.resolvedEepSkyState.presetLabel, "Midday")

        // Selecting .region also clears any active preview and restores the region baseline.
        store.applyEepLocalPreview(preview)
        XCTAssertNotNil(store.eepLocalPreview)
        store.applyQuickSkyPreset(.region)
        XCTAssertNil(store.eepLocalPreview)
        XCTAssertEqual(store.quickPrefsSkyPreset, .region)
        XCTAssertEqual(store.currentWaterFogSettings, prePreviewWater)
        XCTAssertEqual(store.resolvedEepSkyState, baseline)
    }
}

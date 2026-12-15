import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CheckedChipFlowErrorPolicyTests: XCTestCase {
    // MARK: Beacon / chip semantics (Android checked=isBeaconActive)

    func testBeaconActiveIsCheckedAndSelected() {
        let chip = CheckedChipFlowErrorPolicy.beaconChip(isBeaconActive: true)
        XCTAssertEqual(chip.kind, .toggle)
        XCTAssertTrue(chip.isChecked)
        XCTAssertTrue(chip.showsSelectedTrait)
        XCTAssertTrue(chip.isVisuallyActive)
    }

    func testBeaconInactiveIsUnchecked() {
        let chip = CheckedChipFlowErrorPolicy.beaconChip(isBeaconActive: false)
        XCTAssertFalse(chip.isChecked)
        XCTAssertFalse(chip.showsSelectedTrait)
        XCTAssertFalse(chip.isVisuallyActive)
    }

    func testActionChipNeverCarriesCheckedState() {
        let chip = CheckedChipFlowErrorPolicy.chipSemantics(
            kind: .action, checked: true, visuallyActive: true
        )
        XCTAssertFalse(chip.isChecked)
        XCTAssertFalse(chip.showsSelectedTrait)
        // Visual styling stays independent of checked semantics.
        XCTAssertTrue(chip.isVisuallyActive)
    }

    func testToggleCheckedWithoutVisualActiveStillSelected() {
        let chip = CheckedChipFlowErrorPolicy.chipSemantics(
            kind: .toggle, checked: true, visuallyActive: false
        )
        XCTAssertTrue(chip.showsSelectedTrait)
        XCTAssertFalse(chip.isVisuallyActive)
    }

    // MARK: Radar header (stacked census + flow chips, no h-scroll)

    func testCompactWidthStacksAndWraps() {
        let plan = CheckedChipFlowErrorPolicy.radarHeaderPlan(
            availableWidth: 390, textScale: 1.0, isObjectMode: false
        )
        XCTAssertEqual(plan.layout, .stacked)
        XCTAssertTrue(plan.showsChips)
        XCTAssertTrue(plan.chipsWrapInFlowRow)
        XCTAssertEqual(plan.horizontalSpacing, 6)
        XCTAssertEqual(plan.verticalSpacing, 4)
        XCTAssertEqual(plan.minTouchTarget, 44)
    }

    func testRegularWidthMayInline() {
        let plan = CheckedChipFlowErrorPolicy.radarHeaderPlan(
            availableWidth: 820, textScale: 1.0, isObjectMode: false
        )
        XCTAssertEqual(plan.layout, .inline)
        XCTAssertTrue(plan.chipsWrapInFlowRow)
    }

    func testLargeTextStacksEvenAtRegularWidth() {
        let plan = CheckedChipFlowErrorPolicy.radarHeaderPlan(
            availableWidth: 820, textScale: 1.6, isObjectMode: false
        )
        XCTAssertEqual(plan.layout, .stacked)
    }

    func testUnmeasuredWidthStacksFailSafe() {
        for width in [0.0, -10.0, Double.nan, Double.infinity] {
            let plan = CheckedChipFlowErrorPolicy.radarHeaderPlan(
                availableWidth: width, textScale: 1.0, isObjectMode: false
            )
            XCTAssertEqual(plan.layout, .stacked)
        }
    }

    func testObjectModeHidesChips() {
        let plan = CheckedChipFlowErrorPolicy.radarHeaderPlan(
            availableWidth: 390, textScale: 1.0, isObjectMode: true
        )
        XCTAssertFalse(plan.showsChips)
    }

    func testNonFiniteTextScaleTreatedAsDefault() {
        let plan = CheckedChipFlowErrorPolicy.radarHeaderPlan(
            availableWidth: 820, textScale: .nan, isObjectMode: false
        )
        XCTAssertEqual(plan.layout, .inline)
    }

    // MARK: Script textbox byte error (inline errorMessage)

    func testEmptyTextCannotSubmitAndHasNoError() {
        let state = CheckedChipFlowErrorPolicy.textBoxByteState(text: "")
        XCTAssertEqual(state.byteCount, 0)
        XCTAssertFalse(state.canSubmit)
        XCTAssertFalse(state.isOverLimit)
        XCTAssertNil(state.errorMessageKey)
    }

    func testTextAtLimitCanSubmit() {
        let text = String(repeating: "a", count: 254)
        let state = CheckedChipFlowErrorPolicy.textBoxByteState(text: text)
        XCTAssertEqual(state.byteCount, 254)
        XCTAssertTrue(state.canSubmit)
        XCTAssertNil(state.errorMessageKey)
        XCTAssertEqual(state.counterText, "254 / 254")
    }

    func testTextOverLimitShowsSingleErrorKey() {
        let text = String(repeating: "a", count: 255)
        let state = CheckedChipFlowErrorPolicy.textBoxByteState(text: text)
        XCTAssertTrue(state.isOverLimit)
        XCTAssertFalse(state.canSubmit)
        XCTAssertEqual(
            state.errorMessageKey,
            CheckedChipFlowErrorPolicy.overLimitMessageKey
        )
    }

    func testByteCountIsUtf8NotCharacterCount() {
        // "é" is 2 UTF-8 bytes; 128 of them exceed 254 bytes.
        let text = String(repeating: "é", count: 128)
        let state = CheckedChipFlowErrorPolicy.textBoxByteState(text: text)
        XCTAssertEqual(state.byteCount, 256)
        XCTAssertTrue(state.isOverLimit)
    }

    func testNonPositiveMaxBytesClamped() {
        let state = CheckedChipFlowErrorPolicy.textBoxByteState(
            text: "ab", maxBytes: 0
        )
        XCTAssertEqual(state.maxBytes, 1)
        XCTAssertTrue(state.isOverLimit)
    }
}

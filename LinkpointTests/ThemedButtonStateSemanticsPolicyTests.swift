// Mirror cycle 690: themed button state semantics vectors,
// mirroring Android AccessibleControlsTest /
// ThemedButtonStateSemanticsComposeRobolectricTest (PR #1263)
// in iOS parameters.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ThemedButtonStateSemanticsPolicyTests: XCTestCase {
    func testStatelessBuildsNothing() {
        XCTAssertNil(ThemedButtonStateSemantics.make())
        XCTAssertNil(ThemedButtonStateSemantics.menuItem())
    }

    func testCheckedToggleCarriesNoSelection() {
        let on = ThemedButtonStateSemantics.make(checked: true)
        XCTAssertEqual(on?.isToggle, true)
        XCTAssertEqual(on?.addsSelectedTrait, false)
        XCTAssertNil(on?.selected)
        XCTAssertEqual(on?.accessibilityValue, "On")
        let off = ThemedButtonStateSemantics.make(checked: false)
        XCTAssertEqual(off?.isToggle, true)
        XCTAssertEqual(off?.accessibilityValue, "Off")
    }

    func testSelectedRadioCarriesNoToggle() {
        let radio = ThemedButtonStateSemantics.make(selected: true, role: .radioButton)
        XCTAssertEqual(radio?.addsSelectedTrait, true)
        XCTAssertEqual(radio?.isToggle, false)
        XCTAssertNil(radio?.checked)
        XCTAssertNil(radio?.accessibilityValue)
        let unselected = ThemedButtonStateSemantics.make(selected: false, role: .radioButton)
        XCTAssertEqual(unselected?.addsSelectedTrait, false)
    }

    func testStateDescriptionWinsOverToggleValue() {
        let disclosure = ThemedButtonStateSemantics.make(stateDescription: "Expanded")
        XCTAssertEqual(disclosure?.accessibilityValue, "Expanded")
        XCTAssertEqual(disclosure?.isToggle, false)
        let filter = ThemedButtonStateSemantics.make(checked: true, stateDescription: "Filtered by Officers")
        XCTAssertEqual(filter?.accessibilityValue, "Filtered by Officers")
    }

    func testCheckedAndSelectedTogetherRejected() {
        XCTAssertTrue(ThemedButtonStateSemantics.isConflicting(checked: true, selected: true))
        XCTAssertNil(ThemedButtonStateSemantics.make(checked: true, selected: true))
        XCTAssertFalse(ThemedButtonStateSemantics.isConflicting(checked: true, selected: nil))
    }

    func testMenuItemSelectionAndState() {
        let active = ThemedButtonStateSemantics.menuItem(selected: true, stateDescription: "Active sort")
        XCTAssertEqual(active?.addsSelectedTrait, true)
        XCTAssertEqual(active?.accessibilityValue, "Active sort")
        XCTAssertNil(active?.checked)
        let inactive = ThemedButtonStateSemantics.menuItem(selected: false)
        XCTAssertEqual(inactive?.addsSelectedTrait, false)
        XCTAssertNil(inactive?.accessibilityValue)
    }

    func testIconActiveContainerDefaultsAndOverride() {
        XCTAssertEqual(ThemedIconButtonActiveContainer.make(checked: true).isActive, true)
        XCTAssertEqual(ThemedIconButtonActiveContainer.make(checked: false).isActive, false)
        XCTAssertEqual(ThemedIconButtonActiveContainer.make().isActive, false)
        // Non-boolean filter trigger: explicit active without checked.
        XCTAssertEqual(ThemedIconButtonActiveContainer.make(activeContainer: true).isActive, true)
        // Explicit override also suppresses a checked toggle.
        XCTAssertEqual(
            ThemedIconButtonActiveContainer.make(checked: true, activeContainer: false).isActive,
            false
        )
    }

    func testRadioGroupAdoptionSemantics() {
        // G-690-1: QuickPrefs presence/movement/axis/camera/sky
        // groups adopt .make(selected:role:.radioButton).
        let chosen = ThemedButtonStateSemantics.make(selected: true, role: .radioButton)
        XCTAssertEqual(chosen?.addsSelectedTrait, true)
        XCTAssertEqual(chosen?.isToggle, false)
        XCTAssertNil(chosen?.accessibilityValue)
        let unchosen = ThemedButtonStateSemantics.make(selected: false, role: .radioButton)
        XCTAssertEqual(unchosen?.addsSelectedTrait, false)
        XCTAssertEqual(unchosen?.isToggle, false)
        XCTAssertNil(unchosen?.accessibilityValue)
    }

    func testMenuItemAdoptionSemantics() {
        // G-690-1: LanguagePickerSheet rows adopt
        // .menuItem(selected:) — selection/state only, no toggle.
        let chosen = ThemedButtonStateSemantics.menuItem(selected: true)
        XCTAssertEqual(chosen?.addsSelectedTrait, true)
        XCTAssertEqual(chosen?.isToggle, false)
        XCTAssertNil(chosen?.accessibilityValue)
        let unchosen = ThemedButtonStateSemantics.menuItem(selected: false)
        XCTAssertEqual(unchosen?.addsSelectedTrait, false)
        XCTAssertEqual(unchosen?.isToggle, false)
        XCTAssertNil(unchosen?.accessibilityValue)
    }

    func testIconActiveContainerFillOpacity() {
        // G-690-1 rendering: tonal fill only while active, the
        // outline carries the disabled dimming.
        let active = ThemedIconButtonActiveContainer.make(checked: true)
        XCTAssertEqual(active.fillOpacity, 0.14)
        XCTAssertEqual(active.borderOpacity, 1.0)
        let inactive = ThemedIconButtonActiveContainer.make(checked: false)
        XCTAssertEqual(inactive.fillOpacity, 0)
        XCTAssertEqual(inactive.borderOpacity, 0)
        let disabled = ThemedIconButtonActiveContainer.make(
            checked: true,
            enabled: false
        )
        XCTAssertEqual(disabled.fillOpacity, 0.14)
        XCTAssertEqual(disabled.borderOpacity, 0.38)
        XCTAssertEqual(disabled.minimumTarget, 44)
    }

    func testIconActiveContainerBorderAndTarget() {
        XCTAssertEqual(ThemedIconButtonActiveContainer.make(checked: true).borderOpacity, 1.0)
        XCTAssertEqual(
            ThemedIconButtonActiveContainer.make(checked: true, enabled: false).borderOpacity,
            0.38,
            accuracy: 0.001
        )
        XCTAssertEqual(ThemedIconButtonActiveContainer.make(checked: false).borderOpacity, 0)
        XCTAssertEqual(ThemedIconButtonActiveContainer.make(checked: true).minimumTarget, 44)
    }
}

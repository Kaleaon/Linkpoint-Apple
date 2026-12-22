# Mirror cycle 924 (iOS): studio-plan wizard gating

Apple 73441847..2ace961c is s1772 appearance decode (iOS-origin, contract out); Android cb5d2797..78917dd9 is two verbatim extractions, no iOS contract. Advanced the queued wizard/picker/rez gating seam: StudioPlanRezPhase/Progress/Outcome + StudioPlanWizardPolicy + StudioPlanPickerPolicy in LocalizedStrings.swift, translated from RezStudioPlanWizardDialog.kt:116-343,596-688 and StudioPlanRezzer.kt:651-718 @78917dd9. Pure gating only: no sheet, document picker, coordinator, or rez packet path invented. iOS parameters: single-window sheet, interactiveDismissDisabled while running, touch targets are the sheet's to honour. 3 XCTest.

UNVERIFIED-ON-APPLE (no Xcode): swift_balance + python replica only; XCTest added for CI.

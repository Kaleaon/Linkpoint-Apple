// HudMacroAppIntent.swift — Native Apple AppIntents action allowing Siri and
// Shortcuts to invoke a saved HUD tap macro while enforcing all RLVa guards.

import Foundation
#if canImport(AppIntents)
    import AppIntents

    @available(iOS 17.0, macOS 14.0, visionOS 2.0, *)
    struct TriggerHudMacroIntent: AppIntent {
        static var title: LocalizedStringResource = "Tap HUD Macro"
        static var description = IntentDescription(
            "Replays a saved Linkpoint worn HUD tap macro while respecting RLVa restrictions."
        )
        static var openAppWhenRun: Bool = false

        @Parameter(title: "Macro Name")
        var macroLabel: String

        @Parameter(title: "Macro ID")
        var macroId: String?

        init() {
            self.macroLabel = ""
            self.macroId = nil
        }

        init(macroLabel: String, macroId: String? = nil) {
            self.macroLabel = macroLabel
            self.macroId = macroId
        }

        @MainActor
        func perform() async throws -> some IntentResult & ProvidesDialog {
            let result = HudTapMacroRuntimeRegistry.shared.trigger(
                macroId: macroId,
                macroLabel: macroLabel
            )
            return .result(dialog: IntentDialog(stringLiteral: result.message))
        }
    }
#endif

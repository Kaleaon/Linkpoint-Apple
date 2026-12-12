// Linkpoint for iOS — macro preferences (U-59, design §14).
//
// Swift-side mirror of the base `MacroSettings` data class
// (core/macro/MacroEngine.kt): the automation-script settings. The
// core owns the shape, the defaults, and the `# linkpoint-macro-settings
// v1` file format (`serialize()` / `parse()`); the shell persists them
// (the D56.5 pattern — shell owns the store, core owns the format)
// and enforces them (LSL channel, command prefix, step budget).
//
// Viewer defaults, verbatim from the base:
// - automationScriptName = "automation.macro" (a macro script, NOT
//   Lua — so not `automation.lua`)
// - commandPrefix        = "/lua" (Cool VL's prefix, kept for familiarity)
// - acceptLslCommands    = false (OFF by default, D59.3: another
//   resident's object must not be able to drive the user's viewer
//   without an explicit opt-in)
// - lslCommandPrefix     = "/lua" (the LSL "password", as in Cool VL)
// - maxStepsPerRun       = 1000 (deterministic watchdog budget, D59.4;
//   `wait` costs 1 step, not its seconds)
//
// Persistence is per account (the base KDoc: "per-account preference,
// NOT cleared on connect/disconnect"): one JSON blob per grid + avatar
// name in UserDefaults — the same pattern as AnimeshPreferences and
// the login work. No password or token ever lives here. The
// automation script file itself lives in Application Support (see
// MacroScriptStore); these settings name it and gate it.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the base data class exports its constructor
// with all five parameters explicit (Kotlin default arguments do not
// cross into Swift), so `toBase()` passes every field. Kotlin Int
// maps to Swift Int32, so maxStepsPerRun crosses as Int32 and is
// converted at the boundary. `MacroSettings.serialize()` is a member
// function and is the single source of truth for the v1 text format —
// the shell never re-implements it. The companion `MacroSettings.parse`
// is NOT called from Swift (companion export spelling unpinned);
// the shell persists JSON, and the v1 text is export/inspection only.

import Foundation

// TODO(first-Xcode-build): confirm the framework module name
// against the linkpoint-base XCFramework produced from
// iosArm64 / iosSimulatorArm64 (see SessionBridge.swift).
import linkpoint_base

/// The shell's macro preferences: the same five fields as the base
/// `MacroSettings`, in Swift types, persisted per account.
struct MacroPreferences: Codable, Equatable {
    var automationScriptName: String
    var commandPrefix: String
    var acceptLslCommands: Bool
    var lslCommandPrefix: String
    var maxStepsPerRun: Int

    /// The viewer defaults — identical to `MacroSettings.DEFAULT`.
    static let `default` = MacroPreferences(
        automationScriptName: "automation.macro",
        commandPrefix: "/lua",
        acceptLslCommands: false,
        lslCommandPrefix: "/lua",
        maxStepsPerRun: 1000
    )

    /// The step budget is clamped to the core's range (1...100000,
    /// `MacroSettings.parse`): a corrupt or hand-edited store must
    /// never hand the engine a zero or runaway budget.
    static let maxStepsRange = 1 ... 100_000

    /// The base value to push with `ViewerSession.updateMacroSettings`.
    func toBase() -> MacroSettings {
        MacroSettings(
            automationScriptName: automationScriptName,
            commandPrefix: commandPrefix,
            acceptLslCommands: acceptLslCommands,
            lslCommandPrefix: lslCommandPrefix,
            maxStepsPerRun: Int32(maxStepsPerRun)
        )
    }

    /// Read a base value back (e.g. after the core replaces its
    /// settings flow): the field mapping is one-to-one.
    init(base: MacroSettings) {
        self.automationScriptName = base.automationScriptName
        self.commandPrefix = base.commandPrefix
        self.acceptLslCommands = base.acceptLslCommands
        self.lslCommandPrefix = base.lslCommandPrefix
        self.maxStepsPerRun = Int(base.maxStepsPerRun)
    }

    init(
        automationScriptName: String,
        commandPrefix: String,
        acceptLslCommands: Bool,
        lslCommandPrefix: String,
        maxStepsPerRun: Int
    ) {
        self.automationScriptName = automationScriptName
        self.commandPrefix = commandPrefix
        self.acceptLslCommands = acceptLslCommands
        self.lslCommandPrefix = lslCommandPrefix
        self.maxStepsPerRun = maxStepsPerRun
    }

    /// The settings as the core's v1 file text (`# linkpoint-macro-settings
    /// v1` + key=value lines), produced by the core's own `serialize()` —
    /// the interchange format if the user ever copies the settings to
    /// another shell. The shell's own store is the JSON below; this text
    /// is export/inspection only and is never parsed back on iOS.
    var coreFormatText: String {
        toBase().serialize()
    }

    /// A clamped copy: the budget inside the core's range, the two
    /// prefixes and the script name never empty (an empty prefix
    /// would make every chat line a macro line).
    func clamped() -> MacroPreferences {
        var copy = self
        copy.maxStepsPerRun = Self.maxStepsRange.clamp(maxStepsPerRun)
        if copy.commandPrefix.isEmpty { copy.commandPrefix = Self.default.commandPrefix }
        if copy.lslCommandPrefix.isEmpty { copy.lslCommandPrefix = Self.default.lslCommandPrefix }
        if copy.automationScriptName.isEmpty {
            copy.automationScriptName = Self.default.automationScriptName
        }
        return copy
    }

    // MARK: - Per-account persistence (UserDefaults)

    private static let prefsDomain = "macros"

    /// One key per account: the grid key and the avatar name the
    /// bridge logged in with. No password or token ever lives here.
    static func prefsKey(gridKey: String, name: String) -> String {
        AccountUserDefaults.key(domain: prefsDomain, gridKey: gridKey, name: name)
    }

    /// Load the stored preferences for an account, or the viewer
    /// defaults when nothing was ever stored. A stored value outside
    /// the budget range is clamped, never trusted as-is.
    static func load(gridKey: String, name: String, defaults: UserDefaults = .standard) -> MacroPreferences {
        AccountUserDefaults.loadJSON(
            MacroPreferences.self,
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaultValue: .default,
            defaults: defaults
        ).clamped()
    }

    /// Store these preferences for an account.
    func save(gridKey: String, name: String, defaults: UserDefaults = .standard) {
        AccountUserDefaults.saveJSON(
            clamped(),
            domain: Self.prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
    }
}

private extension ClosedRange<Int> {
    /// Clamp a value into this range.
    func clamp(_ value: Int) -> Int {
        Swift.min(Swift.max(value, lowerBound), upperBound)
    }
}

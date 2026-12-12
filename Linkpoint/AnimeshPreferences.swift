// Linkpoint for iOS — animesh preferences (U-58, design §14).
//
// Swift-side mirror of the base `AnimeshSettings` data class
// (core/scene/Animesh.kt): the official viewer's `AnimatedObjects*`
// settings. The core owns the shape and the defaults; the shell
// persists them (the D57.9 pattern — shell owns the file, core owns
// the format) and enforces them (click-through, offset/size clamps).
//
// Viewer defaults, verbatim from the base:
// - allowLeftClick = false  (`AnimatedObjectsAllowLeftClick`, default 0)
// - maxLegalOffset = 3.0    (`AnimatedObjectsMaxLegalOffset` — "Max visual
//                            offset between object position and rendered
//                            position")
// - maxLegalSize   = 64.0   (`AnimatedObjectsMaxLegalSize` — "Max bounding
//                            box size for animated object's rendered
//                            position")
// - debug          = false  (`DebugAnimatedObjects`)
//
// Persistence is per account (the base KDoc: "per-account preference,
// NOT cleared on connect/disconnect"): one JSON blob per grid + avatar
// name in UserDefaults. The settings UI that edits these values is a
// later chunk; this file is the model + the mapping only.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the base data class exports its constructor
// with all four parameters explicit (Kotlin default arguments do not
// cross into Swift), so `toBase()` passes every field. Kotlin Float
// maps to Swift Float; Boolean to Bool.

import Foundation

// TODO(first-Xcode-build): confirm the framework module name
// against the linkpoint-base XCFramework produced from
// iosArm64 / iosSimulatorArm64 (see SessionBridge.swift).
import linkpoint_base

/// The shell's animesh preferences: the same four fields as the
/// base `AnimeshSettings`, in Swift types, persisted per account.
struct AnimeshPreferences: Codable, Equatable {
    var allowLeftClick: Bool
    var maxLegalOffset: Float
    var maxLegalSize: Float
    var debug: Bool

    /// The viewer defaults — identical to `AnimeshSettings.DEFAULT`.
    static let `default` = AnimeshPreferences(
        allowLeftClick: false,
        maxLegalOffset: 3.0,
        maxLegalSize: 64.0,
        debug: false
    )

    /// The base value to push with `ViewerSession.setAnimeshSettings`.
    func toBase() -> AnimeshSettings {
        AnimeshSettings(
            allowLeftClick: allowLeftClick,
            maxLegalOffset: maxLegalOffset,
            maxLegalSize: maxLegalSize,
            debug: debug
        )
    }

    /// Read a base value back (e.g. after the core replaces its
    /// settings flow): the field mapping is one-to-one.
    init(base: AnimeshSettings) {
        self.allowLeftClick = base.allowLeftClick
        self.maxLegalOffset = base.maxLegalOffset
        self.maxLegalSize = base.maxLegalSize
        self.debug = base.debug
    }

    init(
        allowLeftClick: Bool,
        maxLegalOffset: Float,
        maxLegalSize: Float,
        debug: Bool
    ) {
        self.allowLeftClick = allowLeftClick
        self.maxLegalOffset = maxLegalOffset
        self.maxLegalSize = maxLegalSize
        self.debug = debug
    }

    // MARK: - Per-account persistence (UserDefaults)

    private static let prefsDomain = "animesh"

    /// One key per account: the grid key and the avatar name the
    /// bridge logged in with. No password or token ever lives here.
    static func prefsKey(gridKey: String, name: String) -> String {
        AccountUserDefaults.key(domain: prefsDomain, gridKey: gridKey, name: name)
    }

    /// Load the stored preferences for an account, or the viewer
    /// defaults when nothing was ever stored.
    static func load(gridKey: String, name: String, defaults: UserDefaults = .standard) -> AnimeshPreferences {
        AccountUserDefaults.loadJSON(
            AnimeshPreferences.self,
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaultValue: .default,
            defaults: defaults
        )
    }

    /// Store these preferences for an account.
    func save(gridKey: String, name: String, defaults: UserDefaults = .standard) {
        AccountUserDefaults.saveJSON(
            self,
            domain: Self.prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
    }
}

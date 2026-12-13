// Linkpoint for iOS — text-only client mode preferences (U-60,
// design §14).
//
// Swift-side mirror of the base `TextModeSettings` data class
// (core/mode/TextModeSettings.kt): the one session option a text
// shell needs — skip every scene-asset download (textures, meshes,
// materials, animations, sounds, gestures) — plus the per-account
// file format the shell persists (the D56.5 pattern: shell owns the
// file, core owns the format).
//
// The core owns the shape, the defaults, AND the file format: the
// v1 text (`# linkpoint-text-mode-settings v1` +
// `no_asset_fetch=<bool>`) is the same on every shell, so a setting
// saved here reads back identically on the Kotlin/JVM CLI shell and
// vice versa. This file therefore persists the core's v1 TEXT in
// UserDefaults (one string per grid + avatar name), NOT a second
// JSON encoding — a deliberate divergence from AnimeshPreferences'
// JSON, because the core defines this format and the shell must not
// invent a parallel one. `parse` below is the verbatim Swift mirror
// of the core's fail-safe parse: blank lines, `#` comments and
// unknown keys are ignored; a missing or unparseable value fails
// safe to its default — `no_asset_fetch` fails safe to FALSE, so a
// corrupt file can never silently blind the client (assets fetch
// again instead).
//
// The option gates DOWNLOADS only (D60.4): ObjectUpdate still flows
// into the SceneStore and the `nearby` list, so the text shell keeps
// its world model; nothing is replaced with a placeholder asset.
// Turning it on mid-session takes effect at once (the fetchers read
// the live setting on every request) — no restart, no reconnect.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the base data class exports its
// constructor with its single parameter explicit (Kotlin default
// arguments do not cross into Swift), so `toBase()` passes the
// field. Kotlin Boolean maps to Swift Bool.

import Foundation

// TODO(first-Xcode-build): confirm the framework module name
// against the linkpoint-base XCFramework produced from
// iosArm64 / iosSimulatorArm64 (see SessionBridge.swift).
import linkpoint_base

/// The shell's text-mode preferences: the same single field as the
/// base `TextModeSettings`, in Swift types, persisted per account
/// as the core's v1 text format.
struct TextModePreferences: Equatable {
    /// Skip every scene-asset download while on. False is the
    /// viewer default — identical to `TextModeSettings.DEFAULT`.
    var noAssetFetch: Bool

    /// The viewer default — identical to `TextModeSettings.DEFAULT`.
    static let `default` = TextModePreferences(noAssetFetch: false)

    /// The base value to push with
    /// `ViewerSession.updateTextModeSettings`.
    func toBase() -> TextModeSettings {
        TextModeSettings(noAssetFetch: noAssetFetch)
    }

    /// Read a base value back (e.g. after the core replaces its
    /// settings flow): the field mapping is one-to-one.
    init(base: TextModeSettings) {
        self.noAssetFetch = base.noAssetFetch
    }

    init(noAssetFetch: Bool) {
        self.noAssetFetch = noAssetFetch
    }

    // MARK: - The core's v1 file format (mirrored, not re-invented)

    /// The exact text the core's `TextModeSettings.serialize()`
    /// writes — the shell persists this string, so the file is the
    /// same bytes on every platform.
    func serialize() -> String {
        "# linkpoint-text-mode-settings v1\nno_asset_fetch=\(noAssetFetch)\n"
    }

    /// The verbatim Swift mirror of the core's `TextModeSettings.parse`:
    /// tolerant by design. A missing `no_asset_fetch` line, a value
    /// that is neither `true` nor `1`, or a wholly corrupt file all
    /// fail safe to `false` (assets fetch — the client is never
    /// silently blinded). Unknown keys are ignored, so a future v1
    /// extension does not break this shell.
    static func parse(_ text: String) -> TextModePreferences {
        var noAssetFetch = TextModePreferences.default.noAssetFetch
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[line.startIndex ..< eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if key == "no_asset_fetch" {
                noAssetFetch = value.lowercased() == "true" || value == "1"
            }
        }
        return TextModePreferences(noAssetFetch: noAssetFetch)
    }

    // MARK: - Per-account persistence (UserDefaults, v1 text)

    private static let prefsDomain = "textmode"

    /// One key per account: the grid key and the avatar name the
    /// bridge logged in with. No password or token ever lives here.
    static func prefsKey(gridKey: String, name: String) -> String {
        AccountUserDefaults.key(domain: prefsDomain, gridKey: gridKey, name: name)
    }

    /// Load the stored preferences for an account, or the viewer
    /// defaults when nothing was ever stored. A corrupt stored
    /// string parses fail-safe to the defaults — the same guarantee
    /// as the core's parse, applied on this side too.
    static func load(gridKey: String, name: String, defaults: UserDefaults = .standard) -> TextModePreferences {
        guard let text = AccountUserDefaults.loadString(
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        ) else {
            return .default
        }
        return parse(text)
    }

    /// Store these preferences for an account, as the core's v1 text.
    func save(gridKey: String, name: String, defaults: UserDefaults = .standard) {
        AccountUserDefaults.saveString(
            serialize(),
            domain: Self.prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
    }
}

// Linkpoint for iOS — automation-script file store (U-59, design §14).
//
// The automation script is the user's own macro text (the DSL of
// core/macro/MacroDsl.kt — NOT Lua; scripts are NOT portable to/from
// Cool VL Lua). Cool VL loads `automation.lua` at startup from
// `user_settings/`; on iOS the script lives in the app's private
// Application Support directory, one file per account, named by the
// macro settings (`automationScriptName`, default `automation.macro`).
// The bridge loads it at login and runs it once as LOCAL_FILE; the
// `/lua` console (MacroConsoleView) edits, saves, and re-runs it.
//
// iOS parameters honoured:
// - Sandbox: Application Support is app-private storage — no file
//   provider, no shared container, no iCloud sync. A script is the
//   user's own file on this device; it never leaves the sandbox
//   except through the user's own explicit export (not built here).
// - No background execution: the file is read at login while the app
//   is foregrounded. A `wait` inside the script uses the core's real
//   delay — if iOS suspends the app mid-run, the run pauses with it.
// - File names are sanitized: the script name comes from settings
//   the user can edit, so a hostile or mistaken value (path
//   separators, `..`) must never escape the account directory. An
//   empty or fully-stripped name falls back to `automation.macro`.

import Foundation

/// The per-account automation-script file. Pure file I/O — no base
/// calls, no session needed, so the console can load and save the
/// script before any login (the run itself needs a session).
enum MacroScriptStore {

    /// The starter script written when an account has no file yet:
    /// a commented tour of the v1 DSL. Nothing in it acts on the
    /// world except a `print` — the first run is safe to watch.
    /// The grammar it demonstrates is verbatim from MacroDsl.kt:
    /// one command per line, `#` comments, double-quoted strings
    /// with `\"` / `\\` escapes, `on chat` / `on im` with an
    /// optional `from <uuid>` filter. There are no variables,
    /// conditionals, or loops in v1 — the template does not invent
    /// any.
    static let starterScript = """
        # Linkpoint automation script — the macro DSL (U-59).
        # One command per line. Runs once at login, as LOCAL_FILE.
        # Commands: say / whisper / shout "text", im <uuid> "text",
        # teleport <region> [x y z], home, sit, stand,
        # moveitem <item-uuid> <folder-uuid> ["name"],
        # wait <seconds>, print "text", stop.
        # Callbacks: on chat [from <uuid>] <command>
        #            on im [from <uuid>] <command>
        # No variables, conditionals, or loops in v1.
        print "Automation script loaded."
        # on chat say "Hello!"
        """

    /// The account's script directory:
    /// Application Support/linkpoint/macros/<grid>_<name>/.
    /// The name is sanitized the same way as the file name.
    static func scriptDirectory(gridKey: String, name: String) -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        let account = "\(sanitize(gridKey))_\(sanitize(name))"
        return support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("macros", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// The account's script file URL for this settings' script name.
    static func scriptURL(gridKey: String, name: String, scriptName: String) -> URL? {
        scriptDirectory(gridKey: gridKey, name: name)?
            .appendingPathComponent(sanitizedScriptName(scriptName), isDirectory: false)
    }

    /// True when the account has a script file on disk.
    static func exists(gridKey: String, name: String, scriptName: String) -> Bool {
        guard let url = scriptURL(gridKey: gridKey, name: name, scriptName: scriptName) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Load the account's script text, or nil when there is no file
    /// (the console then offers the starter script instead). A file
    /// that cannot be decoded as UTF-8 is treated as absent — the
    /// core parser works on text, and a binary file is never a script.
    static func load(gridKey: String, name: String, scriptName: String) -> String? {
        guard let url = scriptURL(gridKey: gridKey, name: name, scriptName: scriptName) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Save script text as the account's script file, creating the
    /// account directory when needed. Returns false when the save
    /// failed (no Application Support directory, or the write threw)
    /// — the console reports it instead of pretending the save landed.
    @discardableResult
    static func save(_ text: String, gridKey: String, name: String, scriptName: String) -> Bool {
        guard let url = scriptURL(gridKey: gridKey, name: name, scriptName: scriptName),
              let directory = scriptDirectory(gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// Keep only filename-safe characters: letters, digits, `-`,
    /// `_`, `.`. Everything else becomes `_`; a result of only dots
    /// or an empty string falls back to the default script name.
    /// This is what stops a settings value like `../../x` from
    /// escaping the account directory.
    static func sanitizedScriptName(_ raw: String) -> String {
        let cleaned = sanitize(raw)
        let stripped = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return stripped.isEmpty ? "automation.macro" : cleaned
    }

    /// The shared sanitizer: letters/digits/`-_.` survive, anything
    /// else (including `/` and `\`) becomes `_`; runs of `_`
    /// collapse to one (mirror cycle 151, Android b5d51ec9
    /// `sanitizeFileToken` — so `a  b` files as `a_b`, never
    /// `a__b`). This is the file-token surface the bug-report
    /// store uses (DiagnosticsStore.fileURL), so report file
    /// names match Android's.
    static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        var out = ""
        var lastWasUnderscore = false
        for scalar in raw.unicodeScalars {
            let ch: Character = allowed.contains(scalar) ? Character(scalar) : "_"
            if ch == "_" {
                if lastWasUnderscore { continue }
                lastWasUnderscore = true
            } else {
                lastWasUnderscore = false
            }
            out.append(ch)
        }
        return out
    }
}

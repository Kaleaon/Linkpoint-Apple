// Linkpoint for iOS — U-74 input remapping (design §14).
//
// The keyboard remap table + hold↔toggle column + conflict
// banner, in iOS parameters. Mirror cycle 43.
//
// Grounded (read-only):
// - Windows reference spec §4 (u74-accessibility-spec.md):
//   the KEYBOARD table beside the per-mode controller
//   tables, the hold↔toggle column, the conflict banner
//   (Swap / Replace / Cancel — never a silent steal), the
//   `keyboard` + `hold_toggle` mappings-file sections
//   (diffs only), the B8.5 settlement (the core never reads
//   or writes the mappings file — K-U74-1).
// - Base GameControl.kt (read-only): the action labels are
//   the viewer's exact strings (`GameControlAction` — "they
//   are the keys of the ModeMappings tables; do not rename
//   them"); `translateKeyboard` maps action flags to axes at
//   half deflection (walk, ±16383) / full (run, ±32767).
// - Windows game-controller spec §9: the fixture is WASD +
//   QE — the exact key→flag map is the shell's keyboard
//   handler.
//
// iOS parameters honoured:
// - No GameController / UIKeyCommand surface exists in this
//   shell yet (zero hits in the tree) — there is no input
//   path for a remap to drive. The table + hold↔toggle
//   column + conflict banner are LIVE as editor (they
//   persist); key rebind CAPTURE waits on the
//   GameController + UIKeyCommand input path (O-U74-IOS-3).
//   No capture button is shipped that cannot capture —
//   the editor shows the honest line instead of a dead
//   control.
// - Touch has no remap surface on iOS (survey F347.7); the
//   touch equivalent (on-screen joystick/button layout) is
//   a follow-up, not v1.
// - The mappings file is shell-owned JSON (the
//   AnimeshPreferences precedent — shell-owned data is
//   JSON; the core's v1 text format is used only where the
//   core owns the format). Diffs only, per account,
//   fail-safe parse: an unknown action label is dropped, a
//   missing section is exactly the defaults.
//
// Decisions:
// - D-A11Y-8: the table rows are the Windows §4.2 Avatar-mode
//   verbs with the exact GameControlAction labels. Default
//   keys are the WASD + QE fixture only — W/S/A/D/Q/E for
//   the six movement actions; every other action starts
//   Unbound. No other default key is invented: the fixture
//   pins six keys and no more.
// - Toggleable actions (Windows §4.3): Advance forward/back
//   (walk), Fly up/down, Toggle mouselook, Toggle speak
//   (push-to-talk), Toggle flycam (camera orbit). Everything
//   else is Hold only — a toggle on Jump would latch the
//   avatar into the air. Sprint has no GameControlAction
//   label (it is the `isRunning` modifier in
//   `translateKeyboard`) — not a remappable row
//   (O-U74-IOS-4).
// - The latch lives in the shell adapter: TOGGLE latches the
//   action state on press and releases it on the next press;
//   the core sees only the resulting control flags through
//   the existing movement call — no new core surface, no new
//   C-ABI name. The latch is a pure value type here, tested
//   by vectors (T8 model: press once → moves; press again
//   → stops). The broken-toggles caution (F347.3) is a test
//   rule: toggles are verified on device, never trusted from
//   the settings screen.
// - Conflicts (Windows §4.4, K-U74-7 corrected): CmdLine
//   has NO keybindings — no phantom "CmdLine bindings"
//   list is shown. The real conflicts are action-vs-action
//   (one key, two actions — the banner names both actions
//   with Swap / Replace / Cancel) and the composer-focus
//   rule (keys type text while a text field has focus;
//   push-to-talk is exempt by design).
//
// UNVERIFIED-ON-APPLE: no Xcode compile here; the capture
// path and the latch end-to-end proof are first-device
// items (T8).

import Foundation

/// Hold or Toggle for one action (Windows spec §4.3).
enum AccessibilityHoldToggle: String, Equatable, Hashable {
    case hold
    case toggle

    /// The default for every action — state follows the
    /// physical key/button.
    static let `default`: AccessibilityHoldToggle = .hold
}

/// One row of the keyboard remap table (Windows spec
/// §4.2): an Avatar-mode verb with its exact viewer
/// label, its default key (if the WASD + QE fixture pins
/// one), and whether a toggle is meaningful for it.
struct AccessibilityRemapAction: Equatable {
    /// The viewer's exact action label
    /// (`GameControlAction`) — never renamed.
    var label: String
    /// The fixture default key name (`KeyW` …), or nil
    /// when the fixture pins no key (the row starts
    /// Unbound — never blank, never an invented key).
    var defaultKey: String?
    /// Whether this action offers Hold/Toggle at all.
    var toggleable: Bool

    /// The Avatar-mode keyboard table (Windows spec §4.2
    /// verbs, GameControlAction labels, WASD + QE fixture
    /// defaults). Order is the spec's order.
    static let avatarActions: [AccessibilityRemapAction] = [
        AccessibilityRemapAction(label: "Advance forward", defaultKey: "KeyW", toggleable: true),
        AccessibilityRemapAction(label: "Advance back", defaultKey: "KeyS", toggleable: true),
        AccessibilityRemapAction(label: "Strafe left", defaultKey: "KeyA", toggleable: false),
        AccessibilityRemapAction(label: "Strafe right", defaultKey: "KeyD", toggleable: false),
        AccessibilityRemapAction(label: "Turn left", defaultKey: "KeyQ", toggleable: false),
        AccessibilityRemapAction(label: "Turn right", defaultKey: "KeyE", toggleable: false),
        AccessibilityRemapAction(label: "Jump", defaultKey: nil, toggleable: false),
        AccessibilityRemapAction(label: "Fly up", defaultKey: nil, toggleable: true),
        AccessibilityRemapAction(label: "Fly down", defaultKey: nil, toggleable: true),
        AccessibilityRemapAction(label: "Toggle mouselook", defaultKey: nil, toggleable: true),
        AccessibilityRemapAction(label: "Toggle speak", defaultKey: nil, toggleable: true),
        AccessibilityRemapAction(label: "Toggle sit", defaultKey: nil, toggleable: false),
        AccessibilityRemapAction(label: "Toggle flycam", defaultKey: nil, toggleable: true),
    ]
}

/// The keyboard remap table: diffs only against
/// `AccessibilityRemapAction.avatarActions`. An action
/// absent from `keyboard` uses its fixture default (or
/// Unbound); an action absent from `holdToggle` is HOLD.
/// The core never reads or writes this table (B8.5
/// settlement) — it is shell-side persistent user data.
struct AccessibilityRemapTable: Equatable {
    /// Action label → key name (diffs only).
    var keyboard: [String: String]
    /// Action label → "hold" | "toggle" (diffs only).
    var holdToggle: [String: String]

    /// The viewer defaults: the fixture keys, all HOLD.
    static let `default` = AccessibilityRemapTable(keyboard: [:], holdToggle: [:])

    init(keyboard: [String: String] = [:], holdToggle: [String: String] = [:]) {
        self.keyboard = keyboard
        self.holdToggle = holdToggle
    }

    /// The key bound to an action: its stored diff, its
    /// fixture default, or nil (Unbound).
    func key(for action: AccessibilityRemapAction) -> String? {
        keyboard[action.label] ?? action.defaultKey
    }

    /// The hold/toggle choice for an action: its stored
    /// diff, or HOLD. A stored value that is neither
    /// "hold" nor "toggle" fails safe to HOLD.
    func holdToggle(for action: AccessibilityRemapAction) -> AccessibilityHoldToggle {
        guard let raw = holdToggle[action.label] else { return .hold }
        return AccessibilityHoldToggle(rawValue: raw) ?? .hold
    }

    /// A table with `action` bound to `key` (nil unbinds
    /// it — the row shows "Unbound"). Binding to the
    /// fixture default removes the diff instead of
    /// storing it back (diffs only).
    func withKey(_ key: String?, for action: AccessibilityRemapAction) -> AccessibilityRemapTable {
        var next = self
        if key == action.defaultKey {
            next.keyboard.removeValue(forKey: action.label)
        } else if let key {
            next.keyboard[action.label] = key
        } else {
            // Unbind: only a diff is stored when the
            // fixture HAS a default to override; an action
            // with no default is already unbound.
            if action.defaultKey != nil {
                next.keyboard[action.label] = ""
            } else {
                next.keyboard.removeValue(forKey: action.label)
            }
        }
        return next
    }

    /// A table with `action`'s hold/toggle choice set.
    /// HOLD is the default — storing it back would not be
    /// a diff, so it removes the entry.
    func withHoldToggle(_ choice: AccessibilityHoldToggle, for action: AccessibilityRemapAction) -> AccessibilityRemapTable {
        var next = self
        if choice == .hold {
            next.holdToggle.removeValue(forKey: action.label)
        } else {
            next.holdToggle[action.label] = choice.rawValue
        }
        return next
    }

    /// Action-vs-action conflicts: every key bound to two
    /// or more actions, with the actions named (the banner
    /// shows these; never a silent steal). An empty-string
    /// binding (Unbound) is not a key and never conflicts.
    /// The result is sorted by key name so the banner is
    /// stable.
    func conflicts() -> [(key: String, labels: [String])] {
        var byKey: [String: [String]] = [:]
        for action in AccessibilityRemapAction.avatarActions {
            guard let key = key(for: action), !key.isEmpty else { continue }
            byKey[key, default: []].append(action.label)
        }
        return byKey
            .filter { $0.value.count > 1 }
            .map { (key: $0.key, labels: $0.value) }
            .sorted { $0.key < $1.key }
    }

    /// True when the table has any conflict — the Apply
    /// path refuses to write a conflicting table (the file
    /// is never written with a conflict in it, Windows
    /// spec §4.4).
    var hasConflict: Bool { !conflicts().isEmpty }
}

/// The hold↔toggle latch (Windows spec §4.3): the
/// shell-side latch the core never sees. TOGGLE latches
/// the action state on press and releases it on the next
/// press; HOLD follows the physical key (active while
/// pressed). Pure value type — the T8 model: press once
/// → the avatar moves; press again → it stops.
struct AccessibilityRemapLatch {
    /// Labels currently latched active (toggle actions
    /// only) or held (hold actions while pressed).
    private(set) var active: Set<String> = []

    /// Press an action: a toggleable action flips its
    /// latched state; a hold action becomes active until
    /// released. Returns the new active state.
    @discardableResult
    mutating func press(label: String, toggleable: Bool) -> Bool {
        if toggleable {
            if active.contains(label) {
                active.remove(label)
                return false
            }
            active.insert(label)
            return true
        }
        active.insert(label)
        return true
    }

    /// Release an action: a hold action goes inactive; a
    /// toggle action is unaffected (only the next press
    /// releases it).
    mutating func release(label: String, toggleable: Bool) {
        if !toggleable {
            active.remove(label)
        }
    }

    /// Whether the action is currently active (latched or
    /// held).
    func isActive(label: String) -> Bool {
        active.contains(label)
    }
}

// MARK: - Per-account persistence (JSON, shell-owned)

/// The per-account input mappings file. Pure file I/O —
/// no base calls, no session needed. JSON, diffs only:
/// `{"keyboard": {label: key}, "hold_toggle": {label:
/// "hold"|"toggle"}}`. Follows the AnimeshPreferences
/// precedent (shell-owned data is JSON; the core's v1 text
/// format is used only where the core owns the format).
/// Fail-safe parse: an unknown action label is dropped
/// (a stale label must not resurrect a dead binding);
/// a missing section is exactly the defaults.
enum AccessibilityRemapStore {

    /// The file name inside the account directory.
    static let fileName = "input-mappings.json"

    /// The account's input directory:
    /// Application Support/linkpoint/input/<grid>_<name>/.
    static func mappingsDirectory(gridKey: String, name: String) -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        let account = "\(sanitize(gridKey))_\(sanitize(name))"
        return support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("input", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// The account's mappings file URL.
    static func mappingsURL(gridKey: String, name: String) -> URL? {
        mappingsDirectory(gridKey: gridKey, name: name)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// True when the account has a mappings file on disk.
    static func exists(gridKey: String, name: String) -> Bool {
        guard let url = mappingsURL(gridKey: gridKey, name: name) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Load the account's remap table, or the viewer
    /// defaults when there is no file. A file that cannot
    /// be decoded as UTF-8, or is not the expected JSON
    /// shape, is treated as absent — the defaults stand.
    /// Unknown labels are dropped on read.
    static func load(gridKey: String, name: String) -> AccessibilityRemapTable {
        guard let url = mappingsURL(gridKey: gridKey, name: name),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return .default
        }
        let known = Set(AccessibilityRemapAction.avatarActions.map(\.label))
        var keyboard: [String: String] = [:]
        if let stored = json["keyboard"] as? [String: String] {
            for (label, key) in stored where known.contains(label) {
                keyboard[label] = key
            }
        }
        var holdToggle: [String: String] = [:]
        if let stored = json["hold_toggle"] as? [String: String] {
            for (label, choice) in stored where known.contains(label) {
                if AccessibilityHoldToggle(rawValue: choice) != nil {
                    holdToggle[label] = choice
                }
            }
        }
        return AccessibilityRemapTable(keyboard: keyboard, holdToggle: holdToggle)
    }

    /// Save a remap table as the account's mappings file,
    /// creating the account directory when needed. Diffs
    /// only — a default table writes the two empty maps.
    /// Returns false when the save failed.
    @discardableResult
    static func save(_ table: AccessibilityRemapTable, gridKey: String, name: String) -> Bool {
        guard let url = mappingsURL(gridKey: gridKey, name: name),
              let directory = mappingsDirectory(gridKey: gridKey, name: name) else {
            return false
        }
        let json: [String: Any] = [
            "keyboard": table.keyboard,
            "hold_toggle": table.holdToggle,
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: json, options: [.sortedKeys]
        ) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            try data.write(to: url, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    /// The shared sanitizer: letters/digits/`-_.` survive,
    /// anything else (including `/` and `\`) becomes `_`.
    static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
    }
}

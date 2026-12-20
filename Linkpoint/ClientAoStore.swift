import Foundation
import Observation
import SwiftUI

// MARK: - Client-side AO store (D261) — iOS shell side

//
// Persistence for the D261 client-side AO profile, per
// account, in the app's Application Support container:
//
//     Application Support/Linkpoint/ClientAo/<account>/ao_profile.txt
//
// iOS precedent (verified in the landed tree): the
// per-account file stores (`CameraPresetStore`,
// `MacroScriptStore`, `DirectorStore`, …) all keep one
// file per account under Application Support with a
// sanitized account directory, app-private, no file
// provider, no shared container, no iCloud sync. This
// store follows that precedent exactly — same
// `FileManager.default.urls(for: .applicationSupportDirectory,
// in: .userDomainMask)` root, same `Linkpoint/`
// container, same atomic write.
//
// FORMAT MAPPING (pinned — D-D261-2): the file bytes ARE
// the trunk's AoCodec line records, byte-for-byte the
// same format Android keeps in SharedPreferences under
// `ao_profile_<sanitized-account>` (`v=1`, `enabled=`,
// `active=`, `set|…`, `anim|…` — see
// `ClientAoCodec`). A profile file copied from Android
// decodes as-is; a file written here decodes on Android.
//
// SANITISER (iOS adaptation, stated explicitly): the
// macOS leg used `MacAoSetFile.sanitizedAccount` — that
// type does NOT exist on iOS (0 hits in the landed
// tree). This port uses the iOS precedent's rule
// instead: `CameraPresetStore.sanitize` — letters /
// digits / `-_.` survive, anything else (including `/`
// and `\`) becomes `_`. The account string is the
// signed-in display name (`SessionBridge.
// signedInDisplayName`, "First Last"); the same rule
// stops a hostile or mistaken name (path separators,
// `..`) from escaping the account directory. Two
// accounts with the same display name on different
// grids would share a file — a grid-qualified key is a
// follow-up, not invented here.
//
// The store owns the profile for one account: it loads
// the stored profile (or the viewer defaults when
// nothing is stored), persists every mutation at once
// (the trunk's `ViewerHost` save-on-mutation rule), and
// hands the current profile to the session adapter when
// the world view evaluates. Signed out it holds the
// viewer defaults and writes nothing.

// MARK: - Per-account file layout

/// The per-account client-side AO profile file: one
/// AoCodec line-record file per account, in the core's
/// serial form (the format owner is the trunk's
/// `AoCodec`; this enum owns only the file location).
enum ClientAoFile {
    /// Canonical lowercase category under `Application Support/linkpoint/`.
    static let category = "client-ao"
    /// Legacy uppercase folder name under `Application Support/Linkpoint/`.
    static let folderName = "ClientAo"
    static let fileName = "ao_profile.txt"

    static func makeStore(
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) -> AccountFileStore {
        AccountFileStore(
            category: category,
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: rootDirectory,
            fileManager: fileManager
        )
    }

    /// The account's canonical client-ao directory:
    /// `Application Support/linkpoint/client-ao/<sanitizedAccount>/`.
    /// Nil when the account is nil or empty (signed out) — the shell
    /// writes nothing then.
    static func directory(for account: String?) -> URL? {
        directory(for: account, rootDirectory: nil)
    }

    /// Canonical client-ao directory with an optional injected root directory
    /// (used by unit tests instead of `Application Support`).
    static func directory(
        for account: String?,
        rootDirectory: URL?,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let account, !account.isEmpty else { return nil }
        return makeStore(rootDirectory: rootDirectory, fileManager: fileManager)
            .directory(account: account)
    }

    /// The canonical profile file for an account. Nil when signed out.
    static func fileURL(for account: String?) -> URL? {
        fileURL(for: account, rootDirectory: nil)
    }

    /// Canonical profile file URL with an optional injected root directory.
    static func fileURL(
        for account: String?,
        rootDirectory: URL?,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let account, !account.isEmpty else { return nil }
        return makeStore(rootDirectory: rootDirectory, fileManager: fileManager)
            .fileURL(fileName: fileName, account: account)
    }

    /// Legacy uppercase directory (`Linkpoint/ClientAo/<sanitizedAccount>/`)
    /// checked as a read fallback so existing user profiles survive migration.
    static func legacyDirectory(
        for account: String?,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let account, !account.isEmpty else { return nil }
        let base = rootDirectory ?? fileManager.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first
        guard let base else { return nil }
        let baseDir = base
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
        let candidate = baseDir
            .appendingPathComponent(sanitizeAccount(account), isDirectory: true)
        guard AccountFileStore.isContained(candidate, within: baseDir) else {
            return nil
        }
        return candidate
    }

    /// Legacy uppercase profile file URL (`Linkpoint/ClientAo/<sanitizedAccount>/ao_profile.txt`).
    static func legacyFileURL(
        for account: String?,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) -> URL? {
        legacyDirectory(for: account, rootDirectory: rootDirectory, fileManager: fileManager)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// The shared sanitizer via `AccountFileStore`: letters / digits /
    /// `-_.` survive, anything else becomes `_`, and dot-only or empty
    /// values fall back to `"default"`. This stops an account name like
    /// `..` or `../../x` from escaping the account directory.
    static func sanitizeAccount(_ raw: String) -> String {
        AccountFileStore.sanitize(raw, policy: .preserveUnderscoreRuns)
    }
}

// MARK: - Store

/// Owns the client-side AO profile for one account.
/// The account follows the login (see `setAccount`);
/// signed out it holds the viewer defaults and writes
/// nothing. Every mutation saves immediately.
@MainActor
@Observable
final class ClientAoStore {
    private(set) var profile: ClientAoProfile

    /// The account this profile belongs to (full display
    /// name) — the file directory, so two accounts on
    /// one device keep separate AO profiles. Tracked
    /// (mirror cycle 617, G-616-1 audit): it is the
    /// identity of the profile the sheet shows, it
    /// changes only on login (`setAccount` already
    /// guards equality), and a reader of `account`
    /// alone must not go stale across an account
    /// switch whose loaded profile happens to match.
    private(set) var account: String?

    /// The last load / save failure, in plain words, or
    /// nil when the last action succeeded. The sheet
    /// shows this; it never shows a stack trace. A
    /// missing file is not a failure — it means a fresh
    /// account.
    private(set) var lastError: String?

    @ObservationIgnored private let store: AccountFileStore
    @ObservationIgnored private let fileManager: FileManager

    init(
        account: String? = nil,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        let store = ClientAoFile.makeStore(rootDirectory: rootDirectory, fileManager: fileManager)
        self.store = store
        self.fileManager = fileManager
        self.account = account
        self.profile = Self.loadProfile(account: account, store: store, fileManager: fileManager)
    }

    /// Point the store at another account (called when
    /// the login changes): reloads that account's
    /// profile, or the viewer defaults when it has none.
    /// A nil account clears back to the defaults —
    /// another account's profile must never leak into
    /// this sheet.
    func setAccount(_ account: String?) {
        guard account != self.account else { return }
        self.account = account
        profile = Self.loadProfile(account: account, store: store, fileManager: fileManager)
        lastError = nil
    }

    /// Replace the whole profile and persist it at once.
    /// With no account (signed out) the value still
    /// updates in memory but is not written anywhere —
    /// there is no account to file it under.
    func update(_ newValue: ClientAoProfile) {
        profile = newValue
        save()
    }

    /// Turn the AO on or off (the master toggle).
    func setEnabled(_ enabled: Bool) {
        var next = profile
        next.enabled = enabled
        update(next)
    }

    /// Make a set active. Unknown ids are ignored.
    func selectSet(id: String) {
        guard profile.sets.contains(where: { $0.id == id }) else { return }
        var next = profile
        next.activeSetId = id
        update(next)
    }

    /// Create a set with a trimmed non-blank name and
    /// make it active. Returns the new id, or nil when
    /// the name is blank (the sheet disables Create
    /// then, mirroring the trunk's dialog).
    @discardableResult
    func createSet(name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let set = ClientAoSet(name: trimmed)
        var next = profile
        next.sets.append(set)
        next.activeSetId = set.id
        update(next)
        return set.id
    }

    /// Import a pre-populated AO set (for example from a ZHAO II notecard)
    /// in a single atomic save and make it active. Returns the new set id,
    /// or nil when the trimmed name is blank.
    @discardableResult
    func importSet(
        name: String,
        slots: [ClientAoSlot: [ClientAoAnimEntry]],
        standCycleSeconds: Int = 30,
        randomizeStands: Bool = false,
        overrideSits: Bool = false
    ) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var sanitizedSlots: [ClientAoSlot: [ClientAoAnimEntry]] = [:]
        for slot in ClientAoSlot.allCases {
            guard let entries = slots[slot], !entries.isEmpty else { continue }
            var seenAssetIds = Set<UUID>()
            let unique = entries.filter { seenAssetIds.insert($0.assetId).inserted }
            if !unique.isEmpty {
                sanitizedSlots[slot] = unique
            }
        }
        let set = ClientAoSet(
            name: trimmed,
            slots: sanitizedSlots,
            standCycleSeconds: max(5, min(180, standCycleSeconds)),
            randomizeStands: randomizeStands,
            overrideSits: overrideSits
        )
        var next = profile
        next.sets.append(set)
        next.activeSetId = set.id
        update(next)
        return set.id
    }

    /// Delete a set. The last set cannot be deleted (the
    /// sheet hides the button then, mirroring the trunk).
    /// Deleting the active set falls back to the first
    /// remaining set.
    func deleteSet(id: String) {
        guard profile.sets.count > 1 else { return }
        var next = profile
        next.sets.removeAll { $0.id == id }
        if next.activeSetId == id {
            next.activeSetId = next.sets.first?.id ?? ClientAoProfile.defaultSetId
        }
        update(next)
    }

    /// Rename a set (the drawer rename dialog). The
    /// trimmed name must be non-blank and the id known;
    /// returns whether the rename landed.
    @discardableResult
    func renameSet(id: String, name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = profile.sets.firstIndex(where: { $0.id == id })
        else { return false }
        var next = profile
        next.sets[idx].name = trimmed
        update(next)
        return true
    }

    /// Replace the active set's stand-cycle / shuffle /
    /// sit-override options. The cycle clamps to the
    /// sheet's 5–180 s range (the trunk drawer's slider);
    /// the codec still accepts 5–600 s from files
    /// written elsewhere.
    func updateActiveSetOptions(
        standCycleSeconds: Int? = nil,
        randomizeStands: Bool? = nil,
        overrideSits: Bool? = nil,
        yieldToHudAo: Bool? = nil,
        mouselookStandDisable: Bool? = nil,
        sitOverrideMode: ClientAoSitOverrideMode? = nil
    ) {
        var next = profile
        guard let idx = next.sets.firstIndex(where: { $0.id == next.activeSetId }) else { return }
        if let standCycleSeconds {
            next.sets[idx].standCycleSeconds = max(5, min(180, standCycleSeconds))
        }
        if let randomizeStands {
            next.sets[idx].randomizeStands = randomizeStands
        }
        if let overrideSits {
            next.sets[idx].overrideSits = overrideSits
        }
        if let yieldToHudAo {
            next.sets[idx].yieldToHudAo = yieldToHudAo
        }
        if let mouselookStandDisable {
            next.sets[idx].mouselookStandDisable = mouselookStandDisable
        }
        if let sitOverrideMode {
            // Keeps the legacy flag in sync (always only).
            next.sets[idx] = next.sets[idx].withSitOverrideMode(sitOverrideMode)
        }
        update(next)
    }

    /// Replace one slot's cycling config on the active
    /// set (the drawer cycle/shuffle/interval controls).
    /// The interval clamps to the sheet's 5-180 s range;
    /// STAND mirrors into the legacy stand fields via
    /// `withSlotConfig`.
    func updateActiveSetSlotConfig(slot: ClientAoSlot, config: ClientAoSlotConfig) {
        var next = profile
        guard let idx = next.sets.firstIndex(where: { $0.id == next.activeSetId }) else { return }
        var clamped = config
        clamped.cycleSeconds = max(5, min(180, config.cycleSeconds))
        next.sets[idx] = next.sets[idx].withSlotConfig(slot: slot, config: clamped)
        update(next)
    }

    /// Add an animation to a slot of the active set.
    /// Duplicates by asset id are ignored (the set's
    /// own rule). `itemId` defaults to the asset id
    /// when no inventory item is in hand (the sheet's
    /// UUID path).
    func addAnimation(slot: ClientAoSlot, itemId: UUID?, assetId: UUID, name: String) {
        var next = profile
        guard let idx = next.sets.firstIndex(where: { $0.id == next.activeSetId }) else { return }
        let entry = ClientAoAnimEntry(itemId: itemId ?? assetId, assetId: assetId, name: name)
        next.sets[idx] = next.sets[idx].withAnimationAdded(slot: slot, entry: entry)
        update(next)
    }

    /// Remove an animation from a slot of the active set.
    func removeAnimation(slot: ClientAoSlot, assetId: UUID) {
        var next = profile
        guard let idx = next.sets.firstIndex(where: { $0.id == next.activeSetId }) else { return }
        next.sets[idx] = next.sets[idx].withAnimationRemoved(slot: slot, assetId: assetId)
        update(next)
    }

    /// Reorder an animation within a slot of the active
    /// set (the drawer move up/down buttons).
    /// Out-of-range or same-index is a no-op.
    func moveAnimation(slot: ClientAoSlot, fromIndex: Int, toIndex: Int) {
        var next = profile
        guard let idx = next.sets.firstIndex(where: { $0.id == next.activeSetId }) else { return }
        next.sets[idx] = next.sets[idx].withAnimationMoved(
            slot: slot, fromIndex: fromIndex, toIndex: toIndex
        )
        update(next)
    }

    /// Back to the viewer defaults, persisted.
    func resetToViewerDefaults() {
        update(.viewerDefaults)
    }

    private static func loadProfile(
        account: String?,
        store: AccountFileStore,
        fileManager: FileManager
    ) -> ClientAoProfile {
        guard let account, !account.isEmpty else {
            return .viewerDefaults
        }
        if let raw = store.loadString(fileName: ClientAoFile.fileName, account: account) {
            return ClientAoCodec.decode(raw)
        }
        if let legacyURL = ClientAoFile.legacyFileURL(
            for: account,
            rootDirectory: store.rootDirectory,
            fileManager: fileManager
        ), let raw = try? String(contentsOf: legacyURL, encoding: .utf8) {
            return ClientAoCodec.decode(raw)
        }
        return .viewerDefaults
    }

    private func save() {
        guard let account, !account.isEmpty else { return }
        do {
            try store.saveStringThrowing(
                ClientAoCodec.encode(profile),
                fileName: ClientAoFile.fileName,
                account: account
            )
            lastError = nil
        } catch {
            lastError = "Could not save the AO profile (\(error.localizedDescription))."
        }
    }
}

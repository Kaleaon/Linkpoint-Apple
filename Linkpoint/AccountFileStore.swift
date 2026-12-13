// Linkpoint for iOS — shared per-account Application Support file store.
//
// Centralises per-account directory resolution, path sanitization, and
// atomic file I/O under `Application Support/linkpoint/<category>/<grid>_<name>/`
// for all per-account stores in Linkpoint. Pure Foundation — no UIKit,
// SwiftUI, or `linkpoint_base` imports — so both the Xcode app target and
// SwiftPM `LinkpointCore` / `LinkpointTests` compile it cleanly.

import Foundation

/// Reusable per-account file store rooted at
/// `<root>/linkpoint/<category>/<sanitizedGrid>_<sanitizedName>/`.
struct AccountFileStore {

    /// Sanitization policy for path tokens (grid key, avatar name, file stem).
    enum SanitizationPolicy: Equatable {
        /// Keeps consecutive `_` characters intact (legacy behaviour of the
        /// twelve non-macro per-account stores).
        case preserveUnderscoreRuns
        /// Collapses consecutive `_` characters into a single `_` (matches
        /// Android `sanitizeFileToken`; used by `MacroScriptStore` and
        /// `DiagnosticsStore`).
        case collapseUnderscoreRuns
    }

    private static let allowedScalars = CharacterSet.alphanumerics
        .union(CharacterSet(charactersIn: "-_."))

    /// Subdirectory under `linkpoint/` (e.g. `"camera"`, `"macros"`, `"map"`).
    let category: String

    /// Policy controlling whether consecutive `_` characters are preserved or collapsed.
    let sanitizationPolicy: SanitizationPolicy

    /// Optional injected root directory (used by unit tests instead of
    /// `Application Support`). When `nil`, resolves `.applicationSupportDirectory`.
    let rootDirectory: URL?

    private let fileManager: FileManager

    init(
        category: String,
        sanitizationPolicy: SanitizationPolicy = .preserveUnderscoreRuns,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.category = category
        self.sanitizationPolicy = sanitizationPolicy
        self.rootDirectory = rootDirectory
        self.fileManager = fileManager
    }

    /// Sanitize a path token using an explicit policy.
    /// Letters, digits, `-`, `_`, and `.` survive; anything else (including
    /// `/` and `\`) becomes `_`.
    static func sanitize(_ raw: String, policy: SanitizationPolicy) -> String {
        switch policy {
        case .preserveUnderscoreRuns:
            return String(raw.unicodeScalars.map {
                allowedScalars.contains($0) ? Character($0) : "_"
            })
        case .collapseUnderscoreRuns:
            var out = ""
            var lastWasUnderscore = false
            for scalar in raw.unicodeScalars {
                let ch: Character = allowedScalars.contains(scalar) ? Character(scalar) : "_"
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

    /// Sanitize a path token using this store's configured policy.
    func sanitize(_ raw: String) -> String {
        Self.sanitize(raw, policy: sanitizationPolicy)
    }

    /// Errors thrown by throwing write operations on `AccountFileStore`.
    enum StoreError: LocalizedError {
        case rootDirectoryUnavailable

        var errorDescription: String? {
            switch self {
            case .rootDirectoryUnavailable:
                return "Application Support directory is unavailable."
            }
        }
    }

    /// Resolve `<root>/linkpoint/<category>/<sanitizedGrid>_<sanitizedName>/`.
    func directory(gridKey: String, name: String) -> URL? {
        guard let root = resolvedRootDirectory() else {
            return nil
        }
        let account = "\(sanitize(gridKey))_\(sanitize(name))"
        return root
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent(category, isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// Resolve `<root>/linkpoint/<category>/<sanitizedAccount>/` for stores
    /// keyed by a single account segment rather than `<grid>_<name>`.
    func directory(account: String) -> URL? {
        guard let root = resolvedRootDirectory() else {
            return nil
        }
        return root
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent(category, isDirectory: true)
            .appendingPathComponent(sanitize(account), isDirectory: true)
    }

    /// Resolve a file URL inside the account's directory.
    func fileURL(fileName: String, gridKey: String, name: String) -> URL? {
        directory(gridKey: gridKey, name: name)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// Resolve a file URL inside a single-segment account's directory.
    func fileURL(fileName: String, account: String) -> URL? {
        directory(account: account)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// True when the account's file exists on disk.
    func exists(fileName: String, gridKey: String, name: String) -> Bool {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return false
        }
        return fileManager.fileExists(atPath: url.path)
    }

    /// Load a UTF-8 text file, or `nil` when absent or undecodable as UTF-8.
    func loadString(fileName: String, gridKey: String, name: String) -> String? {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Load a UTF-8 text file from a single-segment account directory,
    /// or `nil` when absent or undecodable as UTF-8.
    func loadString(fileName: String, account: String) -> String? {
        guard let url = fileURL(fileName: fileName, account: account) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Atomically write a UTF-8 text file to an explicit URL, creating parent
    /// directories as needed and throwing any filesystem error.
    func writeString(_ text: String, to url: URL) throws {
        try ensureDirectory(url.deletingLastPathComponent())
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Create a directory component by component, tolerating an
    /// intermediate that already exists under a different case.
    /// The legacy per-account layout lived under `Linkpoint/…`
    /// while the canonical layout is `linkpoint/…`; on the
    /// case-insensitive filesystems iOS ships, a single
    /// `createDirectory(withIntermediateDirectories:)` for the
    /// canonical path fails with EEXIST at the `linkpoint`
    /// component even though the directory is right there
    /// (Appetize run 49081408152, ClientAoTests legacy
    /// migration). Walking the components and accepting an
    /// existing directory at each step — however its case is
    /// spelled on disk — lets the migration save land beside
    /// the legacy folder it replaces.
    func ensureDirectory(_ directory: URL) throws {
        var current = URL(fileURLWithPath: "/", isDirectory: true)
        for component in directory.pathComponents where component != "/" {
            let parent = current
            current.appendPathComponent(component, isDirectory: true)
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: current.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                continue
            }
            // fileExists does not reliably see a case-differing
            // twin on the simulator filesystem (Appetize run
            // 49083437416: the check missed the existing
            // `Linkpoint` folder, then createDirectory for
            // `linkpoint` threw EEXIST). Ask the parent what is
            // actually on disk and adopt its spelling, so the
            // rest of the walk descends into the real folder.
            if let actual = caseDifferingDirectory(named: component, in: parent) {
                current = parent.appendingPathComponent(actual, isDirectory: true)
                continue
            }
            do {
                try fileManager.createDirectory(
                    at: current,
                    withIntermediateDirectories: false
                )
            } catch {
                // Another writer (or a case-differing twin) may
                // have created it between the check and the
                // create; accept that, rethrow anything else.
                var retryIsDirectory: ObjCBool = false
                if fileManager.fileExists(atPath: current.path, isDirectory: &retryIsDirectory),
                   retryIsDirectory.boolValue {
                    continue
                }
                // EEXIST here means something with this name is
                // on disk under some spelling even though both
                // checks above missed it. Descending further
                // (or the write itself) still surfaces a real
                // error if it is not a usable directory.
                let nsError = error as NSError
                if nsError.code == CocoaError.fileWriteFileExists.rawValue
                    || (nsError.domain == NSPOSIXErrorDomain
                        && nsError.code == Int(EEXIST)) {
                    continue
                }
                throw error
            }
        }
    }

    /// Name of an existing directory in `parent` whose name
    /// differs from `component` only by case, if any.
    private func caseDifferingDirectory(named component: String, in parent: URL) -> String? {
        guard let names = try? fileManager.contentsOfDirectory(atPath: parent.path) else {
            return nil
        }
        for name in names where name != component
            && name.caseInsensitiveCompare(component) == .orderedSame {
            var isDirectory: ObjCBool = false
            let candidate = parent.appendingPathComponent(name, isDirectory: true)
            if fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                return name
            }
        }
        return nil
    }

    /// Atomically write a UTF-8 text file for a `<grid>_<name>` account,
    /// creating parent directories as needed and throwing on failure.
    func saveStringThrowing(_ text: String, fileName: String, gridKey: String, name: String) throws {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            throw StoreError.rootDirectoryUnavailable
        }
        try writeString(text, to: url)
    }

    /// Atomically write a UTF-8 text file for a single-segment account,
    /// creating parent directories as needed and throwing on failure.
    func saveStringThrowing(_ text: String, fileName: String, account: String) throws {
        guard let url = fileURL(fileName: fileName, account: account) else {
            throw StoreError.rootDirectoryUnavailable
        }
        try writeString(text, to: url)
    }

    /// Atomically write a UTF-8 text file, creating parent directories as needed.
    @discardableResult
    func saveString(_ text: String, fileName: String, gridKey: String, name: String) -> Bool {
        do {
            try saveStringThrowing(text, fileName: fileName, gridKey: gridKey, name: name)
            return true
        } catch {
            return false
        }
    }

    /// Load a binary file, or `nil` when absent or unreadable.
    func loadData(fileName: String, gridKey: String, name: String) -> Data? {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return nil
        }
        return try? Data(contentsOf: url)
    }

    /// Atomically write binary data, creating parent directories as needed.
    @discardableResult
    func saveData(_ data: Data, fileName: String, gridKey: String, name: String) -> Bool {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try ensureDirectory(url.deletingLastPathComponent())
            try data.write(to: url, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    /// List file names inside the account's directory. Returns `[]` when the
    /// directory does not exist (never creates the directory).
    func listFileNames(gridKey: String, name: String) -> [String] {
        guard let directory = directory(gridKey: gridKey, name: name),
              let files = try? fileManager.contentsOfDirectory(
                  at: directory, includingPropertiesForKeys: nil
              ) else {
            return []
        }
        return files.map { $0.lastPathComponent }
    }

    /// Remove a file from the account's directory. When `missingSucceeds` is
    /// `true`, returns `true` if the file already does not exist.
    @discardableResult
    func remove(
        fileName: String,
        gridKey: String,
        name: String,
        missingSucceeds: Bool = false
    ) -> Bool {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return false
        }
        if missingSucceeds && !fileManager.fileExists(atPath: url.path) {
            return true
        }
        do {
            try fileManager.removeItem(at: url)
            return true
        } catch {
            return false
        }
    }

    private func resolvedRootDirectory() -> URL? {
        if let rootDirectory {
            return rootDirectory
        }
        return fileManager.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first
    }
}

/// Protocol for per-account stores that persist a single file inside
/// `<root>/linkpoint/<category>/<sanitizedGrid>_<sanitizedName>/<fileName>`.
protocol AccountSingleFileStore {
    /// Subdirectory under `linkpoint/` (e.g. `"camera"`, `"privacy"`, `"map"`).
    static var category: String { get }

    /// File name inside the account directory (e.g. `"camera-presets.txt"`).
    static var fileName: String { get }

    /// Sanitization policy for path tokens. Defaults to `.preserveUnderscoreRuns`.
    static var sanitizationPolicy: AccountFileStore.SanitizationPolicy { get }
}

extension AccountSingleFileStore {
    static var sanitizationPolicy: AccountFileStore.SanitizationPolicy {
        .preserveUnderscoreRuns
    }

    static var fileStore: AccountFileStore {
        AccountFileStore(category: category, sanitizationPolicy: sanitizationPolicy)
    }

    /// Resolve the account's directory under Application Support.
    static func settingsDirectory(gridKey: String, name: String) -> URL? {
        fileStore.directory(gridKey: gridKey, name: name)
    }

    /// Resolve the account's settings file URL.
    static func settingsURL(gridKey: String, name: String) -> URL? {
        fileStore.fileURL(fileName: fileName, gridKey: gridKey, name: name)
    }

    /// True when the account has a settings file on disk.
    static func exists(gridKey: String, name: String) -> Bool {
        fileStore.exists(fileName: fileName, gridKey: gridKey, name: name)
    }

    /// Sanitize a path token using this store's configured policy.
    static func sanitize(_ raw: String) -> String {
        fileStore.sanitize(raw)
    }
}

/// Protocol for per-account stores that persist a single raw UTF-8 text file.
protocol AccountTextFileStore: AccountSingleFileStore {}

extension AccountTextFileStore {
    /// Load the account's settings file text, or `nil` when absent or
    /// undecodable as UTF-8.
    static func load(gridKey: String, name: String) -> String? {
        fileStore.loadString(fileName: fileName, gridKey: gridKey, name: name)
    }

    /// Atomically save UTF-8 text as the account's settings file, creating
    /// parent directories as needed.
    @discardableResult
    static func save(_ text: String, gridKey: String, name: String) -> Bool {
        fileStore.saveString(text, fileName: fileName, gridKey: gridKey, name: name)
    }
}

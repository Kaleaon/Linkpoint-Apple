// Linkpoint for iOS — Account-scoped notecard draft persistence.
//
// Stores unsaved notecard edits atomically per `(gridKey, accountName)` under
// `Application Support/linkpoint/notecard_drafts/<grid>_<name>/` via
// `AccountFileStore`. Pure Foundation — zero UIKit or `linkpoint_base`
// imports — so `swift test` runs all draft persistence unit tests on macOS
// and Linux without a simulator.
//
// Security & memory invariant:
// `NotecardEmbeddedItemsPolicy.blockPersistedToDisk` is `false`. Raw
// `LLEmbeddedItems` bytes are NEVER serialized or written to disk here;
// embedded item blocks remain strictly in memory for the active edit session.

import Foundation

/// Identifies the notecard target a persisted draft belongs to.
enum NotecardDraftKey: Equatable, Hashable, Sendable {
    case edit(itemId: UUID)
    case create(folderId: UUID)

    /// Stable, filesystem-safe storage stem identifying this target.
    var storageKey: String {
        switch self {
        case .edit(let itemId):
            return "edit-\(itemId.uuidString.lowercased())"
        case .create(let folderId):
            return "create-\(folderId.uuidString.lowercased())"
        }
    }
}

/// Serializable unsaved notecard draft persisted per account.
/// Intentionally omits `embeddedItemsBlock` so raw embedded asset blocks stay
/// in memory only (`NotecardEmbeddedItemsPolicy.blockPersistedToDisk == false`).
struct NotecardDraft: Equatable, Codable, Sendable {
    let targetKey: String
    let title: String
    let bodyText: String
    let updatedAt: Date

    init(
        targetKey: String,
        title: String,
        bodyText: String,
        updatedAt: Date = Date()
    ) {
        self.targetKey = targetKey
        self.title = title
        self.bodyText = bodyText
        self.updatedAt = updatedAt
    }

    init(
        key: NotecardDraftKey,
        title: String,
        bodyText: String,
        updatedAt: Date = Date()
    ) {
        self.init(
            targetKey: key.storageKey,
            title: title,
            bodyText: bodyText,
            updatedAt: updatedAt
        )
    }

    /// True when the draft contains user edits beyond the initial editor state.
    func hasMeaningfulChanges(
        isCreate: Bool,
        defaultTitle: String,
        initialBody: String
    ) -> Bool {
        if isCreate {
            return !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || title != defaultTitle
        }
        return bodyText != initialBody
    }
}

/// Account-scoped atomic disk store for unsaved notecard drafts.
struct NotecardDraftStore {
    static let category = "notecard_drafts"
    static let fileSuffix = ".draft.json"
    static let shared = NotecardDraftStore()

    private let fileStore: AccountFileStore

    init(
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        fileStore = AccountFileStore(
            category: Self.category,
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: rootDirectory,
            fileManager: fileManager
        )
    }

    /// Resolve the file URL for a draft key under `(gridKey, accountName)`.
    func fileURL(
        for key: NotecardDraftKey,
        gridKey: String,
        accountName: String
    ) -> URL? {
        fileStore.fileURL(
            fileName: fileName(for: key),
            gridKey: gridKey,
            name: accountName
        )
    }

    /// True when a draft file currently exists on disk for this key and account.
    func exists(
        for key: NotecardDraftKey,
        gridKey: String,
        accountName: String
    ) -> Bool {
        fileStore.exists(
            fileName: fileName(for: key),
            gridKey: gridKey,
            name: accountName
        )
    }

    /// Load a persisted draft for `(key, gridKey, accountName)`.
    /// Returns `nil` when absent, unreadable, corrupt JSON, or mismatched
    /// against `key.storageKey` (fail-closed, never crashes).
    func load(
        for key: NotecardDraftKey,
        gridKey: String,
        accountName: String
    ) -> NotecardDraft? {
        guard let json = fileStore.loadString(
            fileName: fileName(for: key),
            gridKey: gridKey,
            name: accountName
        ), let data = json.data(using: .utf8) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let draft = try? decoder.decode(NotecardDraft.self, from: data),
              draft.targetKey == key.storageKey
        else {
            return nil
        }
        return draft
    }

    /// Atomically persist a draft to disk for `(key, gridKey, accountName)`.
    @discardableResult
    func save(
        _ draft: NotecardDraft,
        for key: NotecardDraftKey,
        gridKey: String,
        accountName: String
    ) -> Bool {
        precondition(
            !NotecardEmbeddedItemsPolicy.blockPersistedToDisk,
            "Embedded item blocks must never be persisted to disk."
        )
        let normalized = NotecardDraft(
            targetKey: key.storageKey,
            title: draft.title,
            bodyText: draft.bodyText,
            updatedAt: draft.updatedAt
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(normalized),
              let json = String(data: data, encoding: .utf8)
        else {
            return false
        }
        return fileStore.saveString(
            json,
            fileName: fileName(for: key),
            gridKey: gridKey,
            name: accountName
        )
    }

    /// Delete any persisted draft for `(key, gridKey, accountName)`.
    @discardableResult
    func clear(
        for key: NotecardDraftKey,
        gridKey: String,
        accountName: String
    ) -> Bool {
        fileStore.remove(
            fileName: fileName(for: key),
            gridKey: gridKey,
            name: accountName,
            missingSucceeds: true
        )
    }

    private func fileName(for key: NotecardDraftKey) -> String {
        "\(fileStore.sanitize(key.storageKey))\(Self.fileSuffix)"
    }
}

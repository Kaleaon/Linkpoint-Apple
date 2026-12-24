// LSLEditorRules.swift — Pure-Swift models, dirty/discard tracking,
// permission checks, and SimulatorConnectionGatePolicy gating for
// the native iOS LSL script editor (`Surface.lslEditor`).

import Foundation

/// Identifies the script opened in `LSLEditorSheetView`: either a standalone
/// script item in Inventory or a script contained inside a rezzed object.
enum LSLEditorTarget: Identifiable, Equatable {
    case inventoryScript(item: InventoryItemInfo)
    case objectScript(localId: Int64, objectName: String, item: ShoppingTaskItem, objectId: UUID? = nil)

    var id: String {
        switch self {
        case .inventoryScript(let item):
            return "inventory-script-\(item.id.uuidString)"
        case .objectScript(let localId, _, let item, _):
            return "object-script-\(localId)-\(item.itemId.uuidString)"
        }
    }

    var itemId: UUID {
        switch self {
        case .inventoryScript(let item):
            return item.id
        case .objectScript(_, _, let item, _):
            return item.itemId
        }
    }

    var assetId: UUID? {
        switch self {
        case .inventoryScript(let item):
            return item.assetId
        case .objectScript(_, _, let item, _):
            return item.assetId
        }
    }

    var localId: Int64? {
        switch self {
        case .inventoryScript:
            return nil
        case .objectScript(let localId, _, _, _):
            return localId
        }
    }

    var objectId: UUID? {
        switch self {
        case .inventoryScript:
            return nil
        case .objectScript(_, _, _, let objectId):
            return objectId
        }
    }

    var scriptName: String {
        switch self {
        case .inventoryScript(let item):
            return item.name
        case .objectScript(_, _, let item, _):
            return item.name
        }
    }

    var containerLabel: String {
        switch self {
        case .inventoryScript:
            return "Inventory"
        case .objectScript(_, let objectName, _, _):
            return objectName
        }
    }

    var isObjectScript: Bool {
        if case .objectScript = self { return true }
        return false
    }

    var isModifiable: Bool {
        switch self {
        case .inventoryScript(let item):
            return (Int64(item.ownerMask) & LSLEditorRules.permModifyMask) != 0
        case .objectScript(_, _, let item, _):
            return item.canModify
        }
    }

    var permissionSummary: String {
        switch self {
        case .inventoryScript(let item):
            let ownerEditable = isModifiable ? "Modifiable" : "Read-Only"
            let nextPerms = ObjectBuySheetLogic.formatNextOwnerPerms(mask: Int64(item.nextOwnerMask))
            return "\(ownerEditable) · Next owner: \(nextPerms)"
        case .objectScript(_, _, let item, _):
            let ownerEditable = item.canModify ? "Modifiable" : "Read-Only"
            let nextPerms = ObjectBuySheetLogic.formatNextOwnerPerms(mask: item.nextOwnerMask)
            return "\(ownerEditable) · Next owner: \(nextPerms)"
        }
    }
}

/// Result returned after uploading and compiling an LSL script on the simulator.
enum LSLCompileResult: Equatable, Sendable {
    case succeeded(logLines: [String], running: Bool, mono: Bool)
    case compileErrors(logLines: [String])
    case unavailable(String)
    case failed(String)

    var didSucceed: Bool {
        if case .succeeded = self { return true }
        return false
    }

    var displayLines: [String] {
        switch self {
        case .succeeded(let lines, _, _):
            return lines.isEmpty ? ["Compile successful."] : lines
        case .compileErrors(let lines):
            return lines.isEmpty ? ["Compile failed with simulator errors."] : lines
        case .unavailable(let reason), .failed(let reason):
            return [reason]
        }
    }
}

/// Result of resolving one LSL `#include "name"` directive
/// (Android `LslIncludeResult`): found content with the
/// label it resolved from, not-found with the locations
/// actually searched, or a fail-closed error message.
enum LSLIncludeResult: Equatable, Sendable {
    case found(content: String, resolvedLabel: String)
    case notFound(searchedLocations: [String])
    case error(String)
}

/// Mirror cycle 1007 iOS leg: the LSL include-resolver
/// consumer for the cycle-1004 `lslIncludeRefusal` seam,
/// mirroring Android `InventoryLslIncludeResolver`
/// (core/lsl) in iOS parameters. Resolution order is
/// Android's verbatim: an optional caller-supplied local
/// reader first (on iOS that is a Files security-scoped
/// reader the sheet supplies per run -- there is no SAF
/// folder and no background access under iOS lifecycle
/// limits), then agent inventory (`assetType == 10`,
/// skipping Trash, following `AT_LINK` via
/// `InventorySnapshot.resolveLinkedItem`). A matched
/// script with a missing/sentinel asset id fails closed
/// through `CapabilityAssetSentinelPolicy
/// .lslIncludeRefusal` -- never fetched, never cached
/// under the sentinel key. Fetched text is cached per
/// resolver instance (one preprocessor run), keyed by
/// the readable asset id only. Android also skips
/// Library folders; the iOS snapshot has no
/// library-folder helper (see `canReceivePaste`), so
/// none is invented here. Android decodes the
/// unprocessed-source block on both legs; iOS has no
/// `LslUnprocessedBlockCodec` yet, so content passes
/// through verbatim and that decode stays owed with the
/// preprocessor port -- no half-codec is faked here.
/// An actor, so the per-run cache is race-free when the
/// future preprocessor resolves includes concurrently;
/// cancellation propagates as `CancellationError`,
/// matching Android's rethrown `CancellationException`.
actor InventoryLSLIncludeResolver {
    private let inventoryProvider:
        @Sendable () -> InventorySnapshot
    private let fetchAssetText:
        @Sendable (UUID) async throws -> String
    private let localIncludeReader:
        (@Sendable (String) async throws -> String?)?
    private var fetchedAssetCache: [UUID: String] = [:]

    init(
        inventoryProvider:
            @escaping @Sendable () -> InventorySnapshot,
        fetchAssetText:
            @escaping @Sendable (UUID) async throws -> String,
        localIncludeReader:
            (@Sendable (String) async throws -> String?)? = nil
    ) {
        self.inventoryProvider = inventoryProvider
        self.fetchAssetText = fetchAssetText
        self.localIncludeReader = localIncludeReader
    }

    func resolveInclude(
        name: String
    ) async throws -> LSLIncludeResult {
        let cleanName = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
        if cleanName.isEmpty {
            return .notFound(searchedLocations: [])
        }

        var searched: [String] = []

        // 1. Optional local reader (Files, caller-owned).
        if let localIncludeReader {
            searched.append("Local folder")
            do {
                if let localText =
                    try await localIncludeReader(cleanName) {
                    return .found(
                        content: localText,
                        resolvedLabel: "Local: \(cleanName)"
                    )
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let message =
                    (error as NSError).localizedDescription
                return .error(
                    message.isEmpty
                        ? "Local include read failed"
                        : message
                )
            }
        }

        // 2. Agent inventory scripts.
        searched.append("Inventory")
        let inventory = inventoryProvider()
        guard let matched = Self.findInventoryScript(
            in: inventory, rawQuery: cleanName
        ) else {
            return .notFound(searchedLocations: searched)
        }
        if let refusal = CapabilityAssetSentinelPolicy
            .lslIncludeRefusal(
                itemName: matched.name,
                assetId: matched.assetId
            ) {
            return .error(refusal)
        }
        guard let assetId = matched.assetId else {
            // Unreachable: the refusal above covers nil.
            return .error(
                "Inventory script \"\(matched.name)\""
                    + " has no readable asset ID"
            )
        }

        let rawText: String
        if let cached = fetchedAssetCache[assetId] {
            rawText = cached
        } else {
            do {
                rawText = try await fetchAssetText(assetId)
                fetchedAssetCache[assetId] = rawText
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let message =
                    (error as NSError).localizedDescription
                return .error(
                    message.isEmpty
                        ? "Failed to fetch inventory asset "
                            + "\(assetId)"
                        : message
                )
            }
        }
        return .found(
            content: rawText,
            resolvedLabel: "Inventory: \(matched.name)"
        )
    }

    /// Android `findInventoryScript`, verbatim precedence:
    /// exact leaf name wins immediately, then an exact
    /// candidate (`.lsl` added/stripped), then a
    /// case-insensitive candidate. Folder segments in
    /// the query must match the item's ancestor chain
    /// (case-insensitive). Folder iteration is sorted by
    /// id so iOS resolution is deterministic where
    /// Android's map order is not.
    nonisolated static func findInventoryScript(
        in inventory: InventorySnapshot,
        rawQuery: String
    ) -> InventoryItemInfo? {
        let normalized = rawQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
            .drop(while: { $0 == "/" })
        if normalized.isEmpty { return nil }

        let pathSegments = normalized
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty }
        guard let leafName = pathSegments.last else {
            return nil
        }
        let requiredFolderSegments = pathSegments.count > 1
            ? Array(pathSegments.dropLast())
            : []
        let candidateNames = buildCandidateNames(leafName)

        var exactMatch: InventoryItemInfo?
        var caseInsensitiveMatch: InventoryItemInfo?

        let folderIds = inventory.items.keys.sorted {
            $0.uuidString < $1.uuidString
        }
        for folderId in folderIds {
            for rawItem in inventory.items[folderId] ?? [] {
                if inventory.isItemInTrash(rawItem) {
                    continue
                }
                let resolved =
                    inventory.resolveLinkedItem(rawItem)
                if resolved.assetType != 10 { continue }
                if inventory.isItemInTrash(resolved) {
                    continue
                }
                if !requiredFolderSegments.isEmpty
                    && !matchesFolderPath(
                        inventory: inventory,
                        startFolderId: rawItem.parentId,
                        requiredSegments:
                            requiredFolderSegments
                    ) {
                    continue
                }

                if candidateNames.contains(rawItem.name)
                    || candidateNames.contains(resolved.name) {
                    if rawItem.name == leafName
                        || resolved.name == leafName {
                        return resolved
                    }
                    if exactMatch == nil {
                        exactMatch = resolved
                    }
                } else if candidateNames.contains(where: {
                    $0.caseInsensitiveCompare(rawItem.name)
                        == .orderedSame
                        || $0.caseInsensitiveCompare(
                            resolved.name
                        ) == .orderedSame
                }) {
                    if caseInsensitiveMatch == nil {
                        caseInsensitiveMatch = resolved
                    }
                }
            }
        }
        return exactMatch ?? caseInsensitiveMatch
    }

    nonisolated static func buildCandidateNames(
        _ leafName: String
    ) -> [String] {
        var candidates = [leafName]
        if leafName.lowercased().hasSuffix(".lsl") {
            candidates.append(String(leafName.dropLast(4)))
        } else {
            candidates.append("\(leafName).lsl")
        }
        return candidates
    }

    nonisolated static func matchesFolderPath(
        inventory: InventorySnapshot,
        startFolderId: UUID,
        requiredSegments: [String]
    ) -> Bool {
        var currentId: UUID? = startFolderId
        var visited = Set<UUID>()
        for expected in requiredSegments.reversed() {
            guard let folderId = currentId,
                  let folder = inventory.folders[folderId],
                  visited.insert(folderId).inserted
            else { return false }
            if folder.name.caseInsensitiveCompare(expected)
                != .orderedSame {
                return false
            }
            currentId = folder.parentId
        }
        return true
    }
}

/// Pure, unit-testable rules for `LSLEditorSheetView`: UTF-8 byte count,
/// dirty/discard guards, permission checks, and `SimulatorConnectionGatePolicy`
/// gating on `Surface.lslEditor`.
enum LSLEditorRules {
    static let permModifyMask: Int64 = ObjectBuySheetLogic.permModify

    static let defaultNewScriptName = "New Script"

    static let defaultNewScriptSource = """
    default
    {
        state_entry()
        {
            llSay(0, "Hello, Avatar!");
        }

        touch_start(integer total_number)
        {
            llSay(0, "Touched.");
        }
    }
    """

    static func byteCount(_ source: String) -> Int {
        source.utf8.count
    }

    static func isDirty(source: String, initialSource: String) -> Bool {
        source != initialSource
    }

    static func shouldConfirmDiscard(source: String, initialSource: String) -> Bool {
        isDirty(source: source, initialSource: initialSource)
    }

    static func shouldPreventInteractiveDismiss(
        source: String,
        initialSource: String,
        compiling: Bool
    ) -> Bool {
        compiling || isDirty(source: source, initialSource: initialSource)
    }

    static func canEditLocalText(
        isModifiable: Bool,
        loading: Bool,
        connectionState: SimulatorConnectionGatePolicy.ConnectionState,
        scene: SimulatorConnectionGatePolicy.SceneActivity
    ) -> Bool {
        guard isModifiable, !loading else { return false }
        return SimulatorConnectionGatePolicy.isEnabled(
            surface: .lslEditor,
            kind: .localInput,
            state: connectionState,
            scene: scene
        )
    }

    static func canCloseSheet(
        compiling: Bool,
        connectionState: SimulatorConnectionGatePolicy.ConnectionState,
        scene: SimulatorConnectionGatePolicy.SceneActivity
    ) -> Bool {
        guard !compiling else { return false }
        return SimulatorConnectionGatePolicy.isEnabled(
            surface: .lslEditor,
            kind: .dismissal,
            state: connectionState,
            scene: scene
        )
    }

    static func canSaveAndCompile(
        isModifiable: Bool,
        loading: Bool,
        compiling: Bool,
        capabilityAvailable: Bool,
        connectionState: SimulatorConnectionGatePolicy.ConnectionState,
        scene: SimulatorConnectionGatePolicy.SceneActivity
    ) -> Bool {
        guard isModifiable, !loading, !compiling, capabilityAvailable else { return false }
        return SimulatorConnectionGatePolicy.isEnabled(
            surface: .lslEditor,
            kind: .simulatorMutating,
            state: connectionState,
            scene: scene
        )
    }

    static func canToggleRunning(
        isObjectScript: Bool,
        isModifiable: Bool,
        loading: Bool,
        busy: Bool,
        capabilityAvailable: Bool,
        connectionState: SimulatorConnectionGatePolicy.ConnectionState,
        scene: SimulatorConnectionGatePolicy.SceneActivity
    ) -> Bool {
        guard isObjectScript, isModifiable, !loading, !busy, capabilityAvailable else { return false }
        return SimulatorConnectionGatePolicy.isEnabled(
            surface: .lslEditor,
            kind: .simulatorMutating,
            state: connectionState,
            scene: scene
        )
    }

    static func canToggleMono(
        isModifiable: Bool,
        loading: Bool,
        busy: Bool,
        capabilityAvailable: Bool,
        connectionState: SimulatorConnectionGatePolicy.ConnectionState,
        scene: SimulatorConnectionGatePolicy.SceneActivity
    ) -> Bool {
        guard isModifiable, !loading, !busy, capabilityAvailable else { return false }
        return SimulatorConnectionGatePolicy.isEnabled(
            surface: .lslEditor,
            kind: .simulatorMutating,
            state: connectionState,
            scene: scene
        )
    }

    static func canResetScript(
        isObjectScript: Bool,
        isModifiable: Bool,
        loading: Bool,
        busy: Bool,
        capabilityAvailable: Bool,
        connectionState: SimulatorConnectionGatePolicy.ConnectionState,
        scene: SimulatorConnectionGatePolicy.SceneActivity
    ) -> Bool {
        guard isObjectScript, isModifiable, !loading, !busy, capabilityAvailable else { return false }
        return SimulatorConnectionGatePolicy.isEnabled(
            surface: .lslEditor,
            kind: .simulatorMutating,
            state: connectionState,
            scene: scene
        )
    }

    static func connectionState(from loginState: LoginState) -> SimulatorConnectionGatePolicy.ConnectionState {
        switch loginState {
        case .connected:
            return .connected
        case .working:
            return .connecting
        case .disconnected(let session):
            return (session.isReconnecting || session.isAutoReconnecting) ? .reconnecting : .disconnected
        case .idle, .needsMfa, .failed:
            return .disconnected
        }
    }

    static func sceneActivity(isForegroundActive: Bool) -> SimulatorConnectionGatePolicy.SceneActivity {
        isForegroundActive ? .active : .background
    }

    /// Mirror cycle 1006 editor-sheet consumer mapping
    /// for the cycle-1004 load-mode policy: an object
    /// (task) script is read-only exactly when it is not
    /// modifiable, so the Android precedence (new
    /// template, read-only task restriction, readable
    /// ViewerAsset id, task transfer, missing-asset
    /// error) is applied with the sheet target's own
    /// parameters. Inventory scripts are never task
    /// scripts, so a read-only inventory script with a
    /// readable asset still loads for viewing.
    static func loadMode(
        isObjectScript: Bool,
        assetId: UUID?,
        isModifiable: Bool
    ) -> CapabilityAssetSentinelPolicy.ScriptEditorLoadMode {
        CapabilityAssetSentinelPolicy.scriptEditorLoadMode(
            isTaskScript: isObjectScript,
            assetId: assetId,
            readOnly: !isModifiable
        )
    }

    static func loadMode(
        for target: LSLEditorTarget
    ) -> CapabilityAssetSentinelPolicy.ScriptEditorLoadMode {
        loadMode(
            isObjectScript: target.isObjectScript,
            assetId: target.assetId,
            isModifiable: target.isModifiable
        )
    }

    static func capabilityNotice(
        isObjectScript: Bool,
        supportsScriptCompile: Bool,
        supportsScriptControl: Bool
    ) -> String? {
        if !supportsScriptCompile && isObjectScript && !supportsScriptControl {
            return "Saving, compiling, and controlling scripts are not available in this build yet."
        }
        if !supportsScriptCompile {
            return "Save & Compile is not available in this build yet."
        }
        if isObjectScript && !supportsScriptControl {
            return "Running toggle and Reset are not available in this build yet."
        }
        return nil
    }
}

// MARK: - LSL Syntax Tokenization

/// Semantic token category produced by `LSLEditorRules.tokenizeLSL(_:)`.
enum LSLTokenKind: String, CaseIterable, Equatable, Sendable {
    case type
    case keyword
    case event
    case builtinFunction
    case constant
    case number
    case string
    case comment
}

/// A single syntax-highlighted token in UTF-16 `NSRange` coordinates for direct
/// use with `NSAttributedString`, `UITextView`, and `NSTextView`.
struct LSLSyntaxToken: Equatable, Sendable {
    let kind: LSLTokenKind
    let range: NSRange
}

// MARK: - Cursor & Diagnostic Models

/// 1-based line and column cursor position inside an LSL script.
struct LSLCursorPosition: Equatable, Sendable {
    let line: Int
    let column: Int

    static let start = LSLCursorPosition(line: 1, column: 1)
}

/// Parsed 1-based `(line, col)` coordinate from a simulator compile diagnostic.
struct LSLDiagnosticLocation: Equatable, Sendable {
    let line: Int
    let column: Int
}

/// Structured representation of a single line from `LSLCompileResult.compileErrors(logLines:)`.
struct LSLCompileDiagnostic: Equatable, Sendable {
    let rawLine: String
    let location: LSLDiagnosticLocation?
    let message: String

    var isNavigable: Bool {
        location != nil
    }
}

// MARK: - Pure-Swift Tokenizer, Offset Mapping, Search & Diagnostics

extension LSLEditorRules {
    /// Built-in LSL primitive and collection types.
    static let lslTypes: Set<String> = [
        "integer",
        "float",
        "string",
        "key",
        "vector",
        "rotation",
        "quaternion",
        "list",
    ]

    /// LSL control-flow and state declaration keywords.
    static let lslFlowKeywords: Set<String> = [
        "default",
        "state",
        "if",
        "else",
        "for",
        "do",
        "while",
        "jump",
        "return",
        "print",
    ]

    /// Standard Second Life / OpenSimulator LSL event handler names.
    static let lslEventHandlers: Set<String> = [
        "at_rot_target",
        "at_target",
        "attach",
        "changed",
        "collision",
        "collision_end",
        "collision_start",
        "control",
        "dataserver",
        "email",
        "experience_permissions",
        "experience_permissions_denied",
        "final_damage",
        "game_control",
        "http_request",
        "http_response",
        "land_collision",
        "land_collision_end",
        "land_collision_start",
        "link_message",
        "linkset_data",
        "listen",
        "money",
        "moving_end",
        "moving_start",
        "no_sensor",
        "not_at_rot_target",
        "not_at_target",
        "object_rez",
        "on_damage",
        "on_death",
        "on_rez",
        "path_update",
        "remote_data",
        "run_time_permissions",
        "sensor",
        "state_entry",
        "state_exit",
        "timer",
        "touch",
        "touch_end",
        "touch_start",
        "transaction_result",
    ]

    /// Tokenizes an LSL source string in a single O(N) UTF-16 pass.
    /// Returned ranges are non-overlapping, sorted by `location`, and use UTF-16
    /// offsets directly compatible with `NSAttributedString`.
    static func tokenizeLSL(_ source: String) -> [LSLSyntaxToken] {
        let units = Array(source.utf16)
        let count = units.count
        guard count > 0 else { return [] }

        var tokens: [LSLSyntaxToken] = []
        tokens.reserveCapacity(min(count / 6, 4_096))

        var i = 0
        while i < count {
            let ch = units[i]

            // Single-line comment: // ...
            if ch == 0x2F, i + 1 < count, units[i + 1] == 0x2F {
                let start = i
                i += 2
                while i < count, units[i] != 0x0A, units[i] != 0x0D {
                    i += 1
                }
                tokens.append(LSLSyntaxToken(kind: .comment, range: NSRange(location: start, length: i - start)))
                continue
            }

            // Block comment: /* ... */
            if ch == 0x2F, i + 1 < count, units[i + 1] == 0x2A {
                let start = i
                i += 2
                while i < count {
                    if units[i] == 0x2A, i + 1 < count, units[i + 1] == 0x2F {
                        i += 2
                        break
                    }
                    i += 1
                }
                tokens.append(LSLSyntaxToken(kind: .comment, range: NSRange(location: start, length: i - start)))
                continue
            }

            // String literal: "..." with \" and \\ escapes
            if ch == 0x22 {
                let start = i
                i += 1
                while i < count {
                    let cur = units[i]
                    if cur == 0x5C, i + 1 < count {
                        i += 2
                        continue
                    }
                    i += 1
                    if cur == 0x22 {
                        break
                    }
                }
                tokens.append(LSLSyntaxToken(kind: .string, range: NSRange(location: start, length: i - start)))
                continue
            }

            // Numeric literal: integer, hex (0x...), or float (1.5, .5, 1e-3)
            if isASCIIDigit(ch) || (ch == 0x2E && i + 1 < count && isASCIIDigit(units[i + 1])) {
                let start = i
                if ch == 0x30, i + 1 < count, units[i + 1] == 0x78 || units[i + 1] == 0x58 {
                    i += 2
                    while i < count, isASCIIHexDigit(units[i]) {
                        i += 1
                    }
                } else {
                    while i < count, isASCIIDigit(units[i]) {
                        i += 1
                    }
                    if i < count, units[i] == 0x2E {
                        i += 1
                        while i < count, isASCIIDigit(units[i]) {
                            i += 1
                        }
                    }
                    if i < count, units[i] == 0x65 || units[i] == 0x45 {
                        var exp = i + 1
                        if exp < count, units[exp] == 0x2B || units[exp] == 0x2D {
                            exp += 1
                        }
                        if exp < count, isASCIIDigit(units[exp]) {
                            i = exp + 1
                            while i < count, isASCIIDigit(units[i]) {
                                i += 1
                            }
                        }
                    }
                }
                tokens.append(LSLSyntaxToken(kind: .number, range: NSRange(location: start, length: i - start)))
                continue
            }

            // Identifier: classify type, flow keyword, event, ll* builtin, or uppercase constant
            if isIdentifierStart(ch) {
                let start = i
                i += 1
                while i < count, isIdentifierContinue(units[i]) {
                    i += 1
                }
                let length = i - start
                if let kind = classifyIdentifier(units: units, start: start, length: length) {
                    tokens.append(LSLSyntaxToken(kind: kind, range: NSRange(location: start, length: length)))
                }
                continue
            }

            i += 1
        }

        return tokens
    }

    private static func isASCIIDigit(_ unit: UInt16) -> Bool {
        unit >= 0x30 && unit <= 0x39
    }

    private static func isASCIIHexDigit(_ unit: UInt16) -> Bool {
        isASCIIDigit(unit)
            || (unit >= 0x41 && unit <= 0x46)
            || (unit >= 0x61 && unit <= 0x66)
    }

    private static func isASCIIUpper(_ unit: UInt16) -> Bool {
        unit >= 0x41 && unit <= 0x5A
    }

    private static func isASCIILower(_ unit: UInt16) -> Bool {
        unit >= 0x61 && unit <= 0x7A
    }

    private static func isIdentifierStart(_ unit: UInt16) -> Bool {
        isASCIIUpper(unit) || isASCIILower(unit) || unit == 0x5F
    }

    private static func isIdentifierContinue(_ unit: UInt16) -> Bool {
        isIdentifierStart(unit) || isASCIIDigit(unit)
    }

    private static func classifyIdentifier(
        units: [UInt16],
        start: Int,
        length: Int
    ) -> LSLTokenKind? {
        // Fast-path ll* built-in functions (e.g. llSay, llGetPos, llList2String)
        if length >= 3,
           units[start] == 0x6C,
           units[start + 1] == 0x6C,
           isASCIIUpper(units[start + 2]) {
            return .builtinFunction
        }

        // Fast-path uppercase LSL constants (e.g. TRUE, FALSE, ZERO_VECTOR, PRIM_SIZE, PI)
        if length >= 2, isASCIIUpper(units[start]) {
            var allUpperOrDigitOrUnderscore = true
            for idx in (start + 1) ..< (start + length) {
                let u = units[idx]
                if !(isASCIIUpper(u) || isASCIIDigit(u) || u == 0x5F) {
                    allUpperOrDigitOrUnderscore = false
                    break
                }
            }
            if allUpperOrDigitOrUnderscore {
                return .constant
            }
        }

        // Lowercase keywords, types, and event handlers
        guard isASCIILower(units[start]) else { return nil }
        let word = String(decoding: units[start ..< (start + length)], as: UTF16.self)
        if lslTypes.contains(word) {
            return .type
        }
        if lslFlowKeywords.contains(word) {
            return .keyword
        }
        if lslEventHandlers.contains(word) {
            return .event
        }
        return nil
    }

    // MARK: - Line / Column <-> UTF-16 Offset Mapping

    /// Returns the UTF-16 offset of the start of every 1-based line in `source`.
    /// Always contains at least `[0]` for line 1.
    static func lineStartUTF16Offsets(in source: String) -> [Int] {
        var starts: [Int] = [0]
        let units = Array(source.utf16)
        let count = units.count
        var i = 0
        while i < count {
            if units[i] == 0x0A {
                starts.append(i + 1)
                i += 1
            } else if units[i] == 0x0D {
                if i + 1 < count, units[i + 1] == 0x0A {
                    starts.append(i + 2)
                    i += 2
                } else {
                    starts.append(i + 1)
                    i += 1
                }
            } else {
                i += 1
            }
        }
        return starts
    }

    /// Total number of lines in `source` (minimum 1).
    static func lineCount(in source: String) -> Int {
        lineStartUTF16Offsets(in: source).count
    }

    /// Converts a UTF-16 offset into a 1-based `(line, column)` cursor position.
    static func cursorPosition(atUTF16Offset offset: Int, in source: String) -> LSLCursorPosition {
        let totalLength = source.utf16.count
        let clampedOffset = min(max(offset, 0), totalLength)
        let starts = lineStartUTF16Offsets(in: source)

        // Binary search for the last line start <= clampedOffset
        var lo = 0
        var hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= clampedOffset {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        let lineNumber = lo + 1
        let columnNumber = (clampedOffset - starts[lo]) + 1
        return LSLCursorPosition(line: lineNumber, column: columnNumber)
    }

    /// Converts a 1-based `(line, column)` coordinate into a clamped UTF-16 offset in `source`.
    static func utf16Offset(line: Int, column: Int = 1, in source: String) -> Int {
        let units = Array(source.utf16)
        let starts = lineStartUTF16Offsets(in: source)
        let lineIndex = min(max(line - 1, 0), starts.count - 1)
        let lineStart = starts[lineIndex]

        var lineEnd: Int
        if lineIndex + 1 < starts.count {
            lineEnd = starts[lineIndex + 1]
            // Exclude trailing \n and preceding \r from the line content span
            if lineEnd > lineStart, units[lineEnd - 1] == 0x0A {
                lineEnd -= 1
            }
            if lineEnd > lineStart, units[lineEnd - 1] == 0x0D {
                lineEnd -= 1
            }
        } else {
            lineEnd = units.count
        }

        let colOffset = max(column - 1, 0)
        return min(lineStart + colOffset, lineEnd)
    }

    // MARK: - Find & Replace

    /// Finds all non-overlapping UTF-16 `NSRange` matches of `query` in `source`.
    static func findMatches(
        query: String,
        in source: String,
        caseSensitive: Bool
    ) -> [NSRange] {
        guard !query.isEmpty, !source.isEmpty else { return [] }
        let nsSource = source as NSString
        let totalLength = nsSource.length
        let options: NSString.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        var matches: [NSRange] = []
        var searchLocation = 0

        while searchLocation < totalLength {
            let searchRange = NSRange(location: searchLocation, length: totalLength - searchLocation)
            let found = nsSource.range(of: query, options: options, range: searchRange)
            if found.location == NSNotFound || found.length == 0 {
                break
            }
            matches.append(found)
            searchLocation = found.location + found.length
        }
        return matches
    }

    /// Computes the next or previous match index with wrap-around, or `nil` when `count <= 0`.
    static func nextMatchIndex(current: Int?, count: Int, forward: Bool) -> Int? {
        guard count > 0 else { return nil }
        guard let current else {
            return forward ? 0 : count - 1
        }
        if forward {
            return (current + 1) % count
        }
        return (current - 1 + count) % count
    }

    /// Replaces a single UTF-16 `NSRange` match in `source`, returning the updated source
    /// and the UTF-16 range of the inserted replacement text.
    static func replaceMatch(
        at range: NSRange,
        with replacement: String,
        in source: String
    ) -> (updatedSource: String, insertedRange: NSRange)? {
        let nsSource = source as NSString
        guard range.location >= 0,
              range.length >= 0,
              range.location + range.length <= nsSource.length else {
            return nil
        }
        let updated = nsSource.replacingCharacters(in: range, with: replacement)
        let insertedRange = NSRange(location: range.location, length: (replacement as NSString).length)
        return (updated, insertedRange)
    }

    /// Replaces every non-overlapping match of `query` in `source` with `replacement`.
    static func replaceAll(
        query: String,
        with replacement: String,
        in source: String,
        caseSensitive: Bool
    ) -> (updatedSource: String, count: Int) {
        let matches = findMatches(query: query, in: source, caseSensitive: caseSensitive)
        guard !matches.isEmpty else { return (source, 0) }
        let mutable = NSMutableString(string: source)
        for match in matches.reversed() {
            mutable.replaceCharacters(in: match, with: replacement)
        }
        return (mutable as String, matches.count)
    }

    // MARK: - Compiler Diagnostic Parsing

    /// Parses a simulator compiler log line (such as `(12, 5) : ERROR : Syntax error`,
    /// `ERROR: (12, 5): Syntax error`, or `Line 12, Col 5: Syntax error`)
    /// into a structured `LSLCompileDiagnostic`. Lines without valid coordinates
    /// return `location == nil` and remain non-interactive plain text.
    static func parseCompileDiagnostic(_ rawLine: String) -> LSLCompileDiagnostic {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return LSLCompileDiagnostic(rawLine: rawLine, location: nil, message: trimmed)
        }

        // 1. Standard Second Life / OpenSim format: "(line, col) : ERROR : message"
        //    or prefixed variant like "ERROR: (line, col): message".
        if let openIndex = trimmed.firstIndex(of: "("),
           let closeIndex = trimmed[trimmed.index(after: openIndex)...].firstIndex(of: ")") {
            let coordContent = trimmed[trimmed.index(after: openIndex) ..< closeIndex]
            let parts = coordContent.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count == 2 {
                let lineStr = parts[0].trimmingCharacters(in: .whitespaces)
                let colStr = parts[1].trimmingCharacters(in: .whitespaces)
                if !lineStr.isEmpty,
                   !colStr.isEmpty,
                   lineStr.allSatisfy(\.isASCII),
                   colStr.allSatisfy(\.isASCII),
                   let rawLineNumber = Int(lineStr),
                   let rawColNumber = Int(colStr),
                   rawLineNumber >= 0,
                   rawColNumber >= 0 {
                    var remainder = String(trimmed[trimmed.index(after: closeIndex)...])
                        .trimmingCharacters(in: .whitespaces)
                    if remainder.hasPrefix(":") {
                        remainder = String(remainder.dropFirst()).trimmingCharacters(in: .whitespaces)
                    }
                    let location = LSLDiagnosticLocation(
                        line: max(1, rawLineNumber),
                        column: max(1, rawColNumber)
                    )
                    return LSLCompileDiagnostic(
                        rawLine: rawLine,
                        location: location,
                        message: remainder.isEmpty ? trimmed : remainder
                    )
                }
            }
        }

        // 2. Human-readable fallback format: "Line 12, Col 5: message" or "line 12, column 5 - message".
        if let labeled = matchLabeledDiagnosticCoordinate(in: trimmed) {
            let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":-"))
            let message = labeled.remainder.trimmingCharacters(in: trimSet)
            let location = LSLDiagnosticLocation(
                line: max(1, labeled.line),
                column: max(1, labeled.column)
            )
            return LSLCompileDiagnostic(
                rawLine: rawLine,
                location: location,
                message: message.isEmpty ? trimmed : message
            )
        }

        return LSLCompileDiagnostic(rawLine: rawLine, location: nil, message: trimmed)
    }

    private static func matchLabeledDiagnosticCoordinate(
        in text: String
    ) -> (line: Int, column: Int, remainder: String)? {
        guard let regex = try? NSRegularExpression(
            pattern: #"\bline\s+(\d+)\s*,\s*col(?:umn)?\s+(\d+)\b"#,
            options: [.caseInsensitive]
        ) else {
            return nil
        }
        let nsRange = NSRange(text.startIndex ..< text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              match.numberOfRanges >= 3,
              let lineRange = Range(match.range(at: 1), in: text),
              let colRange = Range(match.range(at: 2), in: text),
              let fullRange = Range(match.range(at: 0), in: text),
              let line = Int(text[lineRange]),
              let column = Int(text[colRange]) else {
            return nil
        }
        let remainder = String(text[fullRange.upperBound...])
        return (line, column, remainder)
    }

    /// Extracts all 1-based line numbers referenced by compiler diagnostics in `logLines`.
    static func errorLineNumbers(from logLines: [String]) -> Set<Int> {
        var result: Set<Int> = []
        for line in logLines {
            if let loc = parseCompileDiagnostic(line).location {
                result.insert(loc.line)
            }
        }
        return result
    }
}

#if canImport(SwiftUI)
    /// Contrast-verified semantic syntax highlighting and gutter colors derived from
    /// `LinkpointTheme` so Light, Dark, and High Contrast appearances remain legible.
    struct LSLSyntaxPalette: Equatable {
        let background: LinkpointRGB
        let plainText: LinkpointRGB
        let gutterBackground: LinkpointRGB
        let gutterText: LinkpointRGB
        let gutterActiveLineText: LinkpointRGB
        let gutterActiveLineBackground: LinkpointRGB
        let gutterErrorText: LinkpointRGB
        let gutterErrorBackground: LinkpointRGB
        let gutterSeparator: LinkpointRGB
        let searchMatchBackground: LinkpointRGB
        let activeSearchMatchBackground: LinkpointRGB

        let typeColor: LinkpointRGB
        let keywordColor: LinkpointRGB
        let eventColor: LinkpointRGB
        let builtinColor: LinkpointRGB
        let constantColor: LinkpointRGB
        let numberColor: LinkpointRGB
        let stringColor: LinkpointRGB
        let commentColor: LinkpointRGB

        static func resolve(theme: LinkpointTheme) -> LSLSyntaxPalette {
            let bg = theme.scheme.surface
            let gutterBg = theme.scheme.surfaceContainerLow
            let minRatio = theme.highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText

            let plain = ColorContrast.ensureMinContrast(
                fg: theme.scheme.onSurface,
                bg: bg,
                minRatio: minRatio
            )
            let keyword = ColorContrast.ensureMinContrast(
                fg: theme.scheme.primary,
                bg: bg,
                minRatio: minRatio
            )
            let type = ColorContrast.ensureMinContrast(
                fg: theme.scheme.tertiary,
                bg: bg,
                minRatio: minRatio
            )
            let event = ColorContrast.ensureMinContrast(
                fg: theme.extra.info,
                bg: bg,
                minRatio: minRatio
            )
            let builtin = ColorContrast.ensureMinContrast(
                fg: theme.scheme.secondary,
                bg: bg,
                minRatio: minRatio
            )
            let constant = ColorContrast.ensureMinContrast(
                fg: theme.extra.warn,
                bg: bg,
                minRatio: minRatio
            )
            let number = ColorContrast.ensureMinContrast(
                fg: theme.extra.badge,
                bg: bg,
                minRatio: minRatio
            )
            let string = ColorContrast.ensureMinContrast(
                fg: theme.extra.ok,
                bg: bg,
                minRatio: minRatio
            )
            let comment = ColorContrast.ensureMinContrast(
                fg: theme.extra.mutedOnSurface,
                bg: bg,
                minRatio: minRatio
            )

            let gutterText = ColorContrast.ensureMinContrast(
                fg: theme.scheme.onSurfaceVariant,
                bg: gutterBg,
                minRatio: minRatio
            )
            let gutterActiveBg = ColorContrast.blend(gutterBg, theme.scheme.primary, fraction: 0.16)
            let gutterActiveText = ColorContrast.ensureMinContrast(
                fg: theme.scheme.onSurface,
                bg: gutterActiveBg,
                minRatio: minRatio
            )
            let gutterErrorBg = ColorContrast.blend(gutterBg, theme.scheme.error, fraction: 0.22)
            let gutterErrorText = ColorContrast.ensureMinContrast(
                fg: theme.scheme.error,
                bg: gutterErrorBg,
                minRatio: minRatio
            )

            let searchMatchBg = ColorContrast.blend(bg, theme.extra.warn, fraction: 0.25)
            let activeSearchMatchBg = ColorContrast.blend(bg, theme.scheme.primary, fraction: 0.35)

            return LSLSyntaxPalette(
                background: bg,
                plainText: plain,
                gutterBackground: gutterBg,
                gutterText: gutterText,
                gutterActiveLineText: gutterActiveText,
                gutterActiveLineBackground: gutterActiveBg,
                gutterErrorText: gutterErrorText,
                gutterErrorBackground: gutterErrorBg,
                gutterSeparator: theme.scheme.outlineVariant,
                searchMatchBackground: searchMatchBg,
                activeSearchMatchBackground: activeSearchMatchBg,
                typeColor: type,
                keywordColor: keyword,
                eventColor: event,
                builtinColor: builtin,
                constantColor: constant,
                numberColor: number,
                stringColor: string,
                commentColor: comment
            )
        }

        func color(for kind: LSLTokenKind) -> LinkpointRGB {
            switch kind {
            case .type: return typeColor
            case .keyword: return keywordColor
            case .event: return eventColor
            case .builtinFunction: return builtinColor
            case .constant: return constantColor
            case .number: return numberColor
            case .string: return stringColor
            case .comment: return commentColor
            }
        }
    }
#endif

// Mirror cycle 1008 stage, landed cycle 1010 (iOS).
//
// Firestorm-compatible LSL preprocessor foundation: configuration, context,
// typed diagnostics, result, and the lossless `//start_unprocessed_text`
// round-trip codec. Translated from Android core
// `LslPreprocessorModels.kt` + `LslUnprocessedBlockCodec.kt` @fa01a9f7.
// The macro/include expansion engine, lazy-list and switch lowerers, and
// editor-sheet adoption are NOT in this chunk and are not faked here;
// the c1007 InventoryLSLIncludeResolver is the include leg they will use.
//
// iOS parameters: pure Foundation value types, no file access. A local
// include folder on iOS is a caller-owned Files security-scoped reference
// (see c1007); this layer never opens it, so no entitlement or sandbox
// widening is implied by carrying the reference string.

/// Configuration flags for the Firestorm-compatible LSL preprocessor pipeline.
struct LSLPreprocessorConfig: Equatable, Sendable {
    var enabled: Bool = false
    var optimizerEnabled: Bool = false
    var switchStatementEnabled: Bool = false
    var lazyListsEnabled: Bool = false
    /// Caller-owned local include folder reference; nil when unset.
    var localIncludeFolderUri: String? = nil
    var maxIncludeDepth: Int = LSLPreprocessorConfig.defaultMaxIncludeDepth
    var maxOutputBytes: Int = LSLPreprocessorConfig.defaultMaxOutputBytes

    static let defaultMaxIncludeDepth: Int = 16
    /// Second Life script upload budget: 64 KiB UTF-8.
    static let defaultMaxOutputBytes: Int = 65_536

    func sanitized() -> LSLPreprocessorConfig {
        var copy = self
        let trimmed = localIncludeFolderUri?.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.localIncludeFolderUri = (trimmed?.isEmpty == false) ? trimmed : nil
        copy.maxIncludeDepth = min(max(maxIncludeDepth, 1), 64)
        copy.maxOutputBytes = max(maxOutputBytes, 1024)
        return copy
    }
}

/// Metadata context injected into Firestorm predefined macros (`__AGENTID__`,
/// `__AGENTNAME__`, `__ASSETID__`, `__SHORTFILE__`, `__UNIXTIME__`,
/// `__FILE__`, `__LINE__`).
struct LSLPreprocessorContext: Equatable, Sendable {
    var scriptName: String = "script.lsl"
    var assetId: UUID? = nil
    var agentId: UUID? = nil
    var agentName: String? = nil
    var unixTimeSeconds: Int64 = Int64(Date().timeIntervalSince1970)
}

enum LSLPreprocessorDiagnosticSeverity: Equatable, Sendable {
    case warning
    case error
}

/// Typed diagnostic code emitted by the LSL preprocessor so UI layers can
/// localize messages while this layer stays pure. Raw values are the
/// Android enum names verbatim.
enum LSLPreprocessorDiagnosticCode: String, Equatable, Sendable {
    case unterminatedConditional = "UNTERMINATED_CONDITIONAL"
    case expectedMacroNameAfterIfdef = "EXPECTED_MACRO_NAME_AFTER_IFDEF"
    case expectedMacroNameAfterIfndef = "EXPECTED_MACRO_NAME_AFTER_IFNDEF"
    case unexpectedElif = "UNEXPECTED_ELIF"
    case elifAfterElse = "ELIF_AFTER_ELSE"
    case unexpectedElse = "UNEXPECTED_ELSE"
    case duplicateElse = "DUPLICATE_ELSE"
    case unexpectedEndif = "UNEXPECTED_ENDIF"
    case expectedMacroNameAfterUndef = "EXPECTED_MACRO_NAME_AFTER_UNDEF"
    case warningDirective = "WARNING_DIRECTIVE"
    case errorDirective = "ERROR_DIRECTIVE"
    case unknownDirective = "UNKNOWN_DIRECTIVE"
    case invalidDefineDirective = "INVALID_DEFINE_DIRECTIVE"
    case unterminatedMacroParamList = "UNTERMINATED_MACRO_PARAM_LIST"
    case invalidMacroParam = "INVALID_MACRO_PARAM"
    case invalidIncludeSyntax = "INVALID_INCLUDE_SYNTAX"
    case circularInclude = "CIRCULAR_INCLUDE"
    case maxIncludeDepthExceeded = "MAX_INCLUDE_DEPTH_EXCEEDED"
    case includeNotFound = "INCLUDE_NOT_FOUND"
    case includeNotFoundWithLocations = "INCLUDE_NOT_FOUND_WITH_LOCATIONS"
    case includeLoadFailed = "INCLUDE_LOAD_FAILED"
    case macroArgCountMismatch = "MACRO_ARG_COUNT_MISMATCH"
    case emptyIfExpression = "EMPTY_IF_EXPRESSION"
    case ifExprUnexpectedToken = "IF_EXPR_UNEXPECTED_TOKEN"
    case ifExprExpectedTernaryColon = "IF_EXPR_EXPECTED_TERNARY_COLON"
    case ifExprDivisionByZero = "IF_EXPR_DIVISION_BY_ZERO"
    case ifExprModuloByZero = "IF_EXPR_MODULO_BY_ZERO"
    case ifExprMissingClosingParen = "IF_EXPR_MISSING_CLOSING_PAREN"
    case ifExprInvalidHexLiteral = "IF_EXPR_INVALID_HEX_LITERAL"
    case ifExprInvalidIntLiteral = "IF_EXPR_INVALID_INT_LITERAL"
    case ifExprExpectedExpression = "IF_EXPR_EXPECTED_EXPRESSION"
    case expansionCharBudgetExceeded = "EXPANSION_CHAR_BUDGET_EXCEEDED"
    case maxMacroExpansionsExceeded = "MAX_MACRO_EXPANSIONS_EXCEEDED"
    case maxIncludeExpansionsExceeded = "MAX_INCLUDE_EXPANSIONS_EXCEEDED"
    case switchUnterminatedExpression = "SWITCH_UNTERMINATED_EXPRESSION"
    case switchExpectedOpenBrace = "SWITCH_EXPECTED_OPEN_BRACE"
    case switchUnterminatedBlock = "SWITCH_UNTERMINATED_BLOCK"
    case switchDuplicateDefault = "SWITCH_DUPLICATE_DEFAULT"
    case outputSizeLimitExceeded = "OUTPUT_SIZE_LIMIT_EXCEEDED"
}

/// Diagnostic emitted during preprocessing, mapped to a 1-based source
/// line when available.
struct LSLPreprocessorDiagnostic: Equatable, Sendable {
    var severity: LSLPreprocessorDiagnosticSeverity
    var message: String
    var line: Int? = nil
    var col: Int? = nil
    var file: String? = nil
    var code: LSLPreprocessorDiagnosticCode
    var args: [String] = []

    /// Format as `(line, col) : ...` when line metadata is present so the
    /// editor can parse and jump directly to the offending source line.
    func formatForCompilerBanner() -> String {
        let prefix: String
        switch severity {
        case .error:
            prefix = "Preprocessor error"
        case .warning:
            prefix = "Preprocessor warning"
        }
        let fileSuffix: String
        if let file, !file.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fileSuffix = " [\(file)]"
        } else {
            fileSuffix = ""
        }
        if let line, line > 0 {
            let safeCol = max(col ?? 1, 1)
            return "(\(line), \(safeCol)) : \(prefix)\(fileSuffix): \(message)"
        }
        return "\(prefix)\(fileSuffix): \(message)"
    }
}

/// Result of decoding a Firestorm `//start_unprocessed_text` wrapper.
struct DecodedLSLScript: Equatable, Sendable {
    var unprocessedSource: String
    var hasUnprocessedBlock: Bool
}

/// Full output of a single preprocessor invocation.
struct LSLPreprocessorResult: Equatable, Sendable {
    var unprocessedSource: String
    var preprocessedCode: String
    var encodedOutput: String
    var diagnostics: [LSLPreprocessorDiagnostic]
    var resolvedIncludes: [String]
    var strippedDeclarationsCount: Int
    var outputBytes: Int
    var maxOutputBytes: Int

    var errors: [LSLPreprocessorDiagnostic] {
        diagnostics.filter { $0.severity == .error }
    }

    var warnings: [LSLPreprocessorDiagnostic] {
        diagnostics.filter { $0.severity == .warning }
    }

    var hasErrors: Bool {
        diagnostics.contains { $0.severity == .error }
    }
}

/// Lossless Firestorm-compatible `//start_unprocessed_text` /
/// `//end_unprocessed_text` round-trip codec.
///
/// When a script is preprocessed and saved, Firestorm embeds the original
/// unprocessed source inside a commented header block so reopening the
/// script restores the original directives, macros, `switch()` statements,
/// and lazy lists without loss.
enum LSLUnprocessedBlockCodec {
    static let startMarker = "//start_unprocessed_text"
    static let endMarker = "//end_unprocessed_text"
    static let versionMarker = "//nfo_preprocessor_version 0"
    static let programStartMarker = "//program_start"

    private static let commentOpen = "/*"
    private static let commentClose = "*/"
    private static let lineCommentPrefix = "//*"

    /// Extract the embedded unprocessed source if `rawScript` starts with
    /// or contains a Firestorm unprocessed-text block. Supports both the
    /// block-comment format (escaped star-slash sequences) and the
    /// per-line Firestorm format (lines prefixed with slash-slash-star).
    /// With no complete block, the raw script is returned untouched.
    static func decode(_ rawScript: String) -> DecodedLSLScript {
        let normalized = normalizeNewlines(rawScript)
        guard let startIdx = findMarkerLineIndex(normalized, marker: startMarker),
              let afterStartLineEnd = normalized[startIdx...].firstIndex(of: "\n") else {
            return DecodedLSLScript(unprocessedSource: rawScript, hasUnprocessedBlock: false)
        }
        let bodyStart = normalized.index(after: afterStartLineEnd)
        guard let endIdx = findMarkerLineIndex(normalized, marker: endMarker, from: bodyStart) else {
            return DecodedLSLScript(unprocessedSource: rawScript, hasUnprocessedBlock: false)
        }
        var rawBlock = String(normalized[bodyStart..<endIdx])
        if rawBlock.hasSuffix("\n") {
            rawBlock.removeLast()
        }
        return DecodedLSLScript(
            unprocessedSource: decodeBlockPayload(rawBlock),
            hasUnprocessedBlock: true
        )
    }

    /// Wrap `unprocessedSource` and `preprocessedCode` in Firestorm's
    /// envelope so the simulator compiles `preprocessedCode` while
    /// preserving `unprocessedSource` inside a valid LSL block comment.
    static func encode(unprocessedSource: String, preprocessedCode: String) -> String {
        let normalizedSource = normalizeNewlines(unprocessedSource)
        let normalizedCode = normalizeNewlines(preprocessedCode)
        let escaped = escapeBlockCommentBody(normalizedSource)
        return startMarker + "\n"
            + commentOpen + escaped + commentClose + "\n"
            + endMarker + "\n"
            + versionMarker + "\n"
            + programStartMarker + "\n"
            + normalizedCode
    }

    /// True when `rawScript` contains both Firestorm unprocessed-text markers.
    static func hasUnprocessedBlock(_ rawScript: String) -> Bool {
        let normalized = normalizeNewlines(rawScript)
        guard let startIdx = findMarkerLineIndex(normalized, marker: startMarker),
              let afterStartLineEnd = normalized[startIdx...].firstIndex(of: "\n") else {
            return false
        }
        let bodyStart = normalized.index(after: afterStartLineEnd)
        return findMarkerLineIndex(normalized, marker: endMarker, from: bodyStart) != nil
    }

    private static func normalizeNewlines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func findMarkerLineIndex(
        _ text: String,
        marker: String,
        from: String.Index? = nil
    ) -> String.Index? {
        var idx = from ?? text.startIndex
        while idx <= text.endIndex {
            let lineEnd = text[idx...].firstIndex(of: "\n") ?? text.endIndex
            var line = String(text[idx..<lineEnd])
            while let last = line.last, last.isWhitespace {
                line.removeLast()
            }
            if line == marker {
                return idx
            }
            if lineEnd >= text.endIndex {
                break
            }
            idx = text.index(after: lineEnd)
        }
        return nil
    }

    private static func decodeBlockPayload(_ rawBlock: String) -> String {
        if rawBlock.hasPrefix(commentOpen), rawBlock.hasSuffix(commentClose), rawBlock.count >= 4 {
            let inner = String(rawBlock.dropFirst(commentOpen.count).dropLast(commentClose.count))
            return unescapeBlockCommentBody(inner)
        }
        let lines = rawBlock.components(separatedBy: "\n")
        if lines.allSatisfy({ $0.hasPrefix(lineCommentPrefix) || $0.isEmpty }) {
            return lines.map { line in
                line.hasPrefix(lineCommentPrefix)
                    ? String(line.dropFirst(lineCommentPrefix.count))
                    : line
            }.joined(separator: "\n")
        }
        return rawBlock
    }

    /// Escape block-comment close sequences reversibly: `*` followed by
    /// `k` backslashes (`k >= 0`) and `/` becomes `*` + `k + 1`
    /// backslashes + `/`, so no literal terminator appears in the output
    /// while remaining lossless on decode.
    private static func escapeBlockCommentBody(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            if chars[i] == "*" {
                var j = i + 1
                while j < chars.count, chars[j] == "\\" {
                    j += 1
                }
                if j < chars.count, chars[j] == "/" {
                    out.append("*")
                    out.append(String(repeating: "\\", count: j - i))
                    out.append("/")
                    i = j + 1
                    continue
                }
            }
            out.append(chars[i])
            i += 1
        }
        return out
    }

    /// Reverse `escapeBlockCommentBody` by removing one backslash from
    /// star-backslash-slash sequences.
    private static func unescapeBlockCommentBody(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            if chars[i] == "*" {
                var j = i + 1
                while j < chars.count, chars[j] == "\\" {
                    j += 1
                }
                let slashCount = j - (i + 1)
                if slashCount > 0, j < chars.count, chars[j] == "/" {
                    out.append("*")
                    out.append(String(repeating: "\\", count: slashCount - 1))
                    out.append("/")
                    i = j + 1
                    continue
                }
            }
            out.append(chars[i])
            i += 1
        }
        return out
    }
}

// Mirror cycle 1011 (landing the c1010 staged policy): editor
// adoption decision for Save & Compile, pure composition of the
// c1008 config/result/codec semantics landed eb25d458. No protocol
// behaviour is invented here -- the upload payload is either the
// untouched editor source (preprocessor off) or the engine's encoded
// output (unprocessed block + preprocessed code, Firestorm envelope
// from c1008). The macro/include expansion engine itself is NOT in
// this chunk and is not faked: when the preprocessor is enabled but
// no engine result exists, the decision fails closed instead of
// uploading raw directives the simulator cannot compile.
//
// iOS parameters: pure Foundation value types, no file access, no
// window or touch behaviour. The editor sheet (single-window,
// safe-area) presents `blocked` diagnostics in-sheet and only calls
// its existing save/compile path on `passthrough` / `ready`; a local
// include folder stays a caller-owned Files security-scoped
// reference, never opened here.

/// What the editor sheet may do with the current source on Save & Compile.
enum LSLPreprocessorEditorDecision: Equatable, Sendable {
    /// Preprocessor disabled: upload the editor source untouched.
    case passthrough(uploadSource: String)
    /// Preprocessor ran clean (warnings allowed): upload the encoded
    /// output; surface any warnings without blocking.
    case ready(uploadSource: String, warnings: [LSLPreprocessorDiagnostic])
    /// Do not save/compile. Diagnostics are shown in-sheet; the editor
    /// source is left exactly as the user wrote it.
    case blocked(diagnostics: [LSLPreprocessorDiagnostic])
}

enum LSLPreprocessorEditorPolicy {

    /// Decide the Save & Compile payload.
    ///
    /// - `config` is sanitized first (c1008 clamps), so a hand-edited
    ///   depth/byte budget cannot widen the gate.
    /// - Enabled with no `result` (engine not run / unavailable) blocks:
    ///   raw `#include` / macro source must never reach the simulator.
    /// - Any error diagnostic blocks; warnings never block.
    /// - An over-budget result blocks even if the engine forgot the
    ///   `OUTPUT_SIZE_LIMIT_EXCEEDED` diagnostic (defence in depth,
    ///   using the result's own byte accounting).
    /// - A clean result with an empty `encodedOutput` is re-encoded via
    ///   the c1008 codec so the unprocessed source is never lost.
    static func decision(
        editorSource: String,
        config: LSLPreprocessorConfig,
        result: LSLPreprocessorResult?
    ) -> LSLPreprocessorEditorDecision {
        let config = config.sanitized()
        guard config.enabled else {
            return .passthrough(uploadSource: editorSource)
        }
        guard let result else {
            return .blocked(diagnostics: [])
        }
        if result.hasErrors {
            return .blocked(diagnostics: result.diagnostics)
        }
        let byteCap = min(result.maxOutputBytes, config.maxOutputBytes)
        if result.outputBytes > byteCap {
            return .blocked(diagnostics: result.diagnostics)
        }
        let upload = result.encodedOutput.isEmpty
            ? LSLUnprocessedBlockCodec.encode(
                unprocessedSource: result.unprocessedSource,
                preprocessedCode: result.preprocessedCode)
            : result.encodedOutput
        return .ready(uploadSource: upload, warnings: result.warnings)
    }

    /// Source to show when reopening a saved script: the embedded
    /// unprocessed original when a Firestorm block is present, otherwise
    /// the stored text untouched (c1008 decode semantics verbatim).
    static func editorSourceOnOpen(storedSource: String) -> DecodedLSLScript {
        LSLUnprocessedBlockCodec.decode(storedSource)
    }
}

// LSLEditorRules.swift — Pure-Swift models, dirty/discard tracking,
// permission checks, and SimulatorConnectionGatePolicy gating for
// the native iOS LSL script editor (`Surface.lslEditor`).

import Foundation

/// Identifies the script opened in `LSLEditorSheetView`: either a standalone
/// script item in Inventory or a script contained inside a rezzed object.
enum LSLEditorTarget: Identifiable, Equatable {
    case inventoryScript(item: InventoryItemInfo)
    case objectScript(localId: Int64, objectName: String, item: ShoppingTaskItem)

    var id: String {
        switch self {
        case .inventoryScript(let item):
            return "inventory-script-\(item.id.uuidString)"
        case .objectScript(let localId, _, let item):
            return "object-script-\(localId)-\(item.itemId.uuidString)"
        }
    }

    var itemId: UUID {
        switch self {
        case .inventoryScript(let item):
            return item.id
        case .objectScript(_, _, let item):
            return item.itemId
        }
    }

    var assetId: UUID? {
        switch self {
        case .inventoryScript(let item):
            return item.assetId
        case .objectScript(_, _, let item):
            return item.assetId
        }
    }

    var localId: Int64? {
        switch self {
        case .inventoryScript:
            return nil
        case .objectScript(let localId, _, _):
            return localId
        }
    }

    var scriptName: String {
        switch self {
        case .inventoryScript(let item):
            return item.name
        case .objectScript(_, _, let item):
            return item.name
        }
    }

    var containerLabel: String {
        switch self {
        case .inventoryScript:
            return "Inventory"
        case .objectScript(_, let objectName, _):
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
        case .objectScript(_, _, let item):
            return item.canModify
        }
    }

    var permissionSummary: String {
        switch self {
        case .inventoryScript(let item):
            let ownerEditable = isModifiable ? "Modifiable" : "Read-Only"
            let nextPerms = ObjectBuySheetLogic.formatNextOwnerPerms(mask: Int64(item.nextOwnerMask))
            return "\(ownerEditable) · Next owner: \(nextPerms)"
        case .objectScript(_, _, let item):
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

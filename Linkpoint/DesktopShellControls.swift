// DesktopShellControls.swift — Pure-Swift macOS multi-window identifiers,
// expanded desktop menu command routing (`ShellCommandRouter`), desktop
// docked viewport defaults, and AppKit pointer gesture disambiguation.

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import Observation

/// Stable SwiftUI `Window` scene identifiers for detachable macOS tool windows.
enum LinkpointDesktopWindow: String, CaseIterable, Equatable, Hashable, Sendable {
    case localChat = "linkpoint.window.local-chat"
    case inventory = "linkpoint.window.inventory"
    case worldMap = "linkpoint.window.world-map"
    case buildStudio = "linkpoint.window.build-studio"

    var id: String { rawValue }
}

/// Platform-appropriate provisional viewport seed for `DockedSessionHost`.
enum DockedViewportDefaults {
    static var initialViewport: LpViewport {
        #if os(macOS)
            return LpViewport(widthPx: 1280, heightPx: 800)
        #else
            return LpViewport(widthPx: 390, heightPx: 844)
        #endif
    }
}

/// Pure-Swift Build Studio target selection shared between the 3D world
/// viewport context menu and the detachable macOS Build Studio window.
struct DesktopBuildStudioSelection: Equatable, Hashable, Sendable {
    let localId: Int64
    let objectId: UUID?
    let label: String
    let initialFaceIndex: Int

    init(
        localId: Int64,
        objectId: UUID? = nil,
        label: String,
        initialFaceIndex: Int = -1
    ) {
        self.localId = localId
        self.objectId = objectId
        self.label = label
        self.initialFaceIndex = initialFaceIndex
    }
}

/// Routes macOS menu bar commands to the active session shell
/// (`SessionShellHost` or `DockedSessionHost`), 3D viewport (`WorldViewportHostView`),
/// and detachable macOS `Window` scenes.
@MainActor
@Observable
final class ShellCommandRouter {
    enum Command: Equatable {
        case openSettings
        case openLocalChat
        case openInventory
        case openWorldMap
        case openBuildStudio
        case toggleHud
        case toggleWornHuds
        case openDiagnostics
        case openParcelInfo
        case openNearbyObjects
        case openPeople
        case openGroups
        case openRadar
        case openOutfits
        case openAppearance
        case openAnimationOverrider
        case captureSnapshot
        case sitOnGround
        case standUp
        case cycleCameraMode
        case setCameraMode(CameraRigMode)
        case snapCamera(CameraSnapPreset)
        case resetCamera
    }

    private(set) var lastCommand: Command?
    private(set) var sequence: Int = 0
    private(set) var activeBuildStudioSelection: DesktopBuildStudioSelection?

    /// Optional macOS `openWindow(id:)` hook installed by the active scene host.
    @ObservationIgnored var openWindowHandler: ((LinkpointDesktopWindow) -> Void)?

    func send(_ command: Command) {
        lastCommand = command
        sequence &+= 1
        if let window = Self.desktopWindow(for: command) {
            openWindowHandler?(window)
        }
    }

    func selectBuildStudioTarget(_ selection: DesktopBuildStudioSelection?) {
        activeBuildStudioSelection = selection
    }

    func openBuildStudio(for selection: DesktopBuildStudioSelection) {
        activeBuildStudioSelection = selection
        send(.openBuildStudio)
    }

    /// Maps detachable desktop tool commands to their dedicated macOS `Window` scene ID.
    static func desktopWindow(for command: Command) -> LinkpointDesktopWindow? {
        switch command {
        case .openLocalChat:
            return .localChat
        case .openInventory:
            return .inventory
        case .openWorldMap:
            return .worldMap
        case .openBuildStudio:
            return .buildStudio
        case .openSettings,
             .toggleHud,
             .toggleWornHuds,
             .openDiagnostics,
             .openParcelInfo,
             .openNearbyObjects,
             .openPeople,
             .openGroups,
             .openRadar,
             .openOutfits,
             .openAppearance,
             .openAnimationOverrider,
             .captureSnapshot,
             .sitOnGround,
             .standUp,
             .cycleCameraMode,
             .setCameraMode,
             .snapCamera,
             .resetCamera:
            return nil
        }
    }
}

/// Mouse button category for desktop 3D viewport pointer routing.
enum DesktopPointerButton: Equatable, Sendable {
    case left
    case right
    case other
}

/// Platform-neutral keyboard modifier flags for desktop pointer routing.
struct DesktopModifierFlags: OptionSet, Equatable, Sendable {
    let rawValue: UInt

    static let option = DesktopModifierFlags(rawValue: 1 << 0)
    static let command = DesktopModifierFlags(rawValue: 1 << 1)
    static let shift = DesktopModifierFlags(rawValue: 1 << 2)
    static let control = DesktopModifierFlags(rawValue: 1 << 3)
}

/// Resolved drag behavior for a desktop 3D viewport pointer drag.
enum DesktopDragMode: Equatable, Sendable {
    case worldDrag
    case cameraOrbit
    case cameraPan
}

/// Pure-Swift pointer gesture disambiguation for macOS `WorldSurfaceView`.
/// Separates right-click context menu picks from right-drag camera orbits,
/// middle-click or Command-Option-drag camera pans, and Option-drag camera orbits.
enum DesktopPointerGestureClassifier {
    /// Tight mouse movement threshold (Manhattan distance in points) separating
    /// a right-click context menu pick from a right-button camera orbit drag.
    static let secondaryDragThresholdPt: CGFloat = 6

    /// Tight mouse movement threshold (Manhattan distance in points) for
    /// middle-button camera pan drags.
    static let middleDragThresholdPt: CGFloat = 4

    /// Classify how an active pointer drag should route camera/world input.
    /// - Left-drag + Command-Option -> camera pan
    /// - Left-drag + Option -> camera orbit
    /// - Left-drag (unmodified) -> standard world drag
    /// - Right-drag -> camera orbit
    /// - Middle/other-drag -> camera pan
    static func classifyDragMode(
        button: DesktopPointerButton,
        modifiers: DesktopModifierFlags
    ) -> DesktopDragMode {
        switch button {
        case .left:
            if modifiers.contains(.command) && modifiers.contains(.option) {
                return .cameraPan
            }
            if modifiers.contains(.option) {
                return .cameraOrbit
            }
            return .worldDrag
        case .right:
            return .cameraOrbit
        case .other:
            return .cameraPan
        }
    }

    /// Manhattan travel distance in points between pointer down and current point.
    static func manhattanTravel(from downPoint: CGPoint, to currentPoint: CGPoint) -> CGFloat {
        abs(currentPoint.x - downPoint.x) + abs(currentPoint.y - downPoint.y)
    }

    /// True once pointer travel strictly exceeds `thresholdPt`.
    static func exceedsDragThreshold(
        downPoint: CGPoint,
        currentPoint: CGPoint,
        thresholdPt: CGFloat
    ) -> Bool {
        manhattanTravel(from: downPoint, to: currentPoint) > thresholdPt
    }

    /// Determines whether a pointer release should be treated as a click/tap
    /// rather than a completed drag.
    static func shouldTreatAsClick(
        downPoint: CGPoint,
        upPoint: CGPoint,
        didDrag: Bool,
        elapsedMs: TimeInterval,
        maxClickMs: TimeInterval,
        thresholdPt: CGFloat,
        isVoiceOverRunning: Bool = false
    ) -> Bool {
        guard !didDrag else { return false }
        guard !exceedsDragThreshold(downPoint: downPoint, currentPoint: upPoint, thresholdPt: thresholdPt) else {
            return false
        }
        return isVoiceOverRunning || elapsedMs < maxClickMs
    }
}


// MARK: - Desktop menu action routing (session 1783)

/// Maps desktop menu/dock actions (s1781 menu bar,
/// c930 taskbar, s1782 host) onto the existing
/// `ShellCommandRouter` commands the session shell
/// already consumes, so app-root adoption dispatches
/// into real surfaces instead of dead closures.
/// Only exact counterparts map: actions with no
/// router command (upload, logout, undo/redo,
/// profile, gestures, teleport home, mini-map,
/// places, fly, environment, build modes, area
/// search, avatar health, cache, about) return nil
/// and stay unrouted -- disclosed, never
/// approximated onto a nearby surface.
/// .showKeyboardShortcuts also returns nil here:
/// DesktopChromeRootView presents the c948
/// DesktopShortcutSheetView for it (s1805), so it
/// is answered, just not by the router. `toggleSit`
/// needs the live sitting state: unknown state
/// fails closed (nil) rather than guessing sit vs
/// stand. Floater ids map only where the router
/// has the same surface (inventory, radar).
enum DesktopMenuActionRoutingPolicy {
    static func command(
        for action: DesktopMenuAction,
        isSitting: Bool? = nil
    ) -> ShellCommandRouter.Command? {
        switch action {
        case .takeSnapshot:
            return .captureSnapshot
        case .openPreferences:
            return .openSettings
        case .openAppearance:
            return .openAppearance
        case .openOutfits:
            return .openOutfits
        case .openAo:
            return .openAnimationOverrider
        case .toggleWorldMap:
            return .openWorldMap
        case .toggleBuildTools:
            return .openBuildStudio
        case .openParcel:
            return .openParcelInfo
        case .openDiagnostics:
            return .openDiagnostics
        case .toggleSit:
            guard let isSitting else { return nil }
            return isSitting ? .standUp : .sitOnGround
        case .toggleFloater(let id):
            return command(forFloaterId: id)
        case .uploadAsset, .logout, .undo, .redo,
             .openMyProfile, .openGestures,
             .teleportHome, .toggleMiniMap,
             .openPlaces, .toggleFly,
             .openEnvironment, .buildModeFocus,
             .buildModeMove, .buildModeRotate,
             .buildModeStretch, .openAreaSearch,
             .showKeyboardShortcuts,
             .openAvatarHealth, .openCache,
             .openAbout:
            return nil
        }
    }

    static func command(
        forFloaterId id: String
    ) -> ShellCommandRouter.Command? {
        switch id {
        case "inventory": return .openInventory
        case "radar": return .openRadar
        default: return nil
        }
    }
}

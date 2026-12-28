// Linkpoint for Apple — Pure-Swift Stylus Stroke Engine & Hot-Reload Throttler.
//
// Mirror of Android `StylusStrokeEngine.kt` (PR #3070 + PR #5284 + PR #5979):
// - Pure Swift (Foundation only, no UIKit/AppKit/linkpoint_base) so all stroke math,
//   pressure/tilt modulation, palm rejection, bounded undo/redo, and debounce/throttle
//   logic compile and run under `swift test` in `LinkpointCore`.

import Foundation

/// Input device kind reported by UIKit (`UITouch.TouchType`), AppKit (`NSEvent.PointingDeviceType`),
/// or SwiftUI spatial/drag gestures on visionOS.
enum StylusPointerToolType: Equatable, Hashable, Sendable {
    case finger
    case stylus
    case eraser
    case mouse
}

/// Lifecycle phase of an incoming pointer event.
enum StylusPointerPhase: Equatable, Hashable, Sendable {
    case began
    case moved
    case ended
    case cancelled
}

/// Raw pointer sample normalized from Apple Pencil (`UITouch`), macOS tablet/trackpad (`NSEvent`),
/// or visionOS drag gestures into canvas pixel coordinates.
struct StylusPointerSample: Equatable, Sendable {
    let x: Float
    let y: Float
    let pressure: Float
    let tilt: Float
    let orientation: Float
    let toolType: StylusPointerToolType
    let isPrimaryButtonPressed: Bool
    let eventTimeMs: Int64

    init(
        x: Float,
        y: Float,
        pressure: Float = 0.65,
        tilt: Float = 0,
        orientation: Float = 0,
        toolType: StylusPointerToolType = .finger,
        isPrimaryButtonPressed: Bool = false,
        eventTimeMs: Int64 = 0
    ) {
        self.x = x
        self.y = y
        self.pressure = pressure
        self.tilt = tilt
        self.orientation = orientation
        self.toolType = toolType
        self.isPrimaryButtonPressed = isPrimaryButtonPressed
        self.eventTimeMs = eventTimeMs
    }
}

/// Active brush parameters controlled by the sketchpad toolbar.
struct SketchBrushConfig: Equatable, Sendable {
    let colorArgb: UInt32
    let baseRadiusPx: Float
    let baseOpacity: Float
    let isEraser: Bool

    init(
        colorArgb: UInt32 = 0xFFE6_3946,
        baseRadiusPx: Float = 8,
        baseOpacity: Float = 1,
        isEraser: Bool = false
    ) {
        self.colorArgb = colorArgb
        self.baseRadiusPx = baseRadiusPx
        self.baseOpacity = baseOpacity
        self.isEraser = isEraser
    }
}

/// Resolved, pressure- and tilt-modulated dab point along a `SketchStrokePath`.
struct SketchStrokePoint: Equatable, Sendable {
    let x: Float
    let y: Float
    let radiusPx: Float
    let opacity: Float
    let tilt: Float
    let orientation: Float
}

/// Immutable committed or active stroke path stored in bounded undo/redo history.
struct SketchStrokePath: Equatable, Sendable {
    let points: [SketchStrokePoint]
    let colorArgb: UInt32
    let isEraser: Bool
}

/// High-level routing decision for an incoming touch/stylus gesture.
enum SketchPointerRoute: Equatable, Sendable {
    case draw
    case panZoom
    case rejectPalm
}

/// Compute the default power-of-two sketchpad canvas resolution bounded by `maxDimension`.
/// Constrained tiers (`maxDimension == 256`) stay at 256 px; standard/high-end tiers default
/// to 512 px (capped at `maxDimension`, never exceeding `LocalTextureRegistry.maxDimensionCeiling`).
func resolveSketchpadCanvasDimension(maxDimension: Int) -> Int {
    let capped = min(max(maxDimension, 64), LocalTextureRegistry.maxDimensionCeiling)
    let preferred = min(512, capped)
    var pot = 64
    while pot * 2 <= preferred {
        pot *= 2
    }
    return pot
}

/// Pure-Swift stylus stroke, pressure/tilt modulation, palm rejection, and bounded
/// undo/redo engine for the in-viewer 2D UV sketchpad.
final class StylusStrokeEngine {
    static let constrainedMaxHistorySteps: Int = 15
    static let defaultMaxHistorySteps: Int = 40
    private static let minPointDistancePx: Float = 0.5
    private static let halfPi: Float = Float.pi / 2.0

    private enum HistoryCommand {
        case addStroke(SketchStrokePath)
        case clearCanvas([SketchStrokePath])
    }

    let maxHistorySteps: Int

    private var currentStrokes: [SketchStrokePath] = []
    private var undoStack: [HistoryCommand] = []
    private var redoStack: [HistoryCommand] = []
    private var activePoints: [SketchStrokePoint]?
    private var activeColorArgb: UInt32 = 0xFFFF_FFFF
    private var activeIsEraser: Bool = false

    /// True once any `.stylus` or `.eraser` event is observed in this session.
    private(set) var stylusDetected: Bool = false

    /// True while a stylus/eraser tip is currently down on the canvas.
    private(set) var stylusDown: Bool = false

    /// Allows manual override of finger-drawing fallback (enabled by default on non-stylus devices).
    var fingerDrawFallbackEnabled: Bool = true

    init(maxHistorySteps: Int = StylusStrokeEngine.defaultMaxHistorySteps) {
        self.maxHistorySteps = max(maxHistorySteps, 1)
    }

    var committedStrokes: [SketchStrokePath] {
        currentStrokes
    }

    var hasCommittedStrokes: Bool {
        !currentStrokes.isEmpty
    }

    var activeStroke: SketchStrokePath? {
        guard let pts = activePoints, !pts.isEmpty else { return nil }
        return SketchStrokePath(points: pts, colorArgb: activeColorArgb, isEraser: activeIsEraser)
    }

    var canUndo: Bool {
        !undoStack.isEmpty
    }

    var canRedo: Bool {
        !redoStack.isEmpty
    }

    var isStrokeInProgress: Bool {
        activePoints != nil
    }

    /// Decide whether an incoming pointer event should draw, pan/zoom, or be rejected as palm contact.
    func routePointer(
        phase: StylusPointerPhase,
        toolType: StylusPointerToolType,
        pointerCount: Int
    ) -> SketchPointerRoute {
        if Self.isStylusOrEraser(toolType) {
            stylusDetected = true
            switch phase {
            case .began, .moved:
                stylusDown = true
            case .ended, .cancelled:
                stylusDown = false
            }
            return .draw
        }

        // Non-stylus pointer (finger / mouse):
        if stylusDown {
            return .rejectPalm
        }
        if pointerCount >= 2 {
            return .panZoom
        }
        if toolType == .mouse {
            return .draw
        }
        if stylusDetected {
            // Once a stylus is active in this session, single-finger gestures pan/zoom cleanly.
            return .panZoom
        }
        return fingerDrawFallbackEnabled ? .draw : .panZoom
    }

    /// Begin a new stroke from `sample` using `config`.
    @discardableResult
    func beginStroke(
        sample: StylusPointerSample,
        config: SketchBrushConfig
    ) -> SketchStrokePoint {
        if Self.isStylusOrEraser(sample.toolType) {
            stylusDetected = true
            stylusDown = true
        }
        let eraser = Self.isEffectiveEraser(
            toolType: sample.toolType,
            isPrimaryButtonPressed: sample.isPrimaryButtonPressed,
            config: config
        )
        let point = Self.computeStrokePoint(sample: sample, config: config)
        activeColorArgb = config.colorArgb
        activeIsEraser = eraser
        activePoints = [point]
        return point
    }

    /// Append one or more samples to the active stroke, filtering sub-pixel jitter.
    @discardableResult
    func appendSamples(
        _ samples: [StylusPointerSample],
        config: SketchBrushConfig
    ) -> Bool {
        guard var pts = activePoints else { return false }
        var added = false
        for sample in samples {
            let next = Self.computeStrokePoint(sample: sample, config: config)
            if let prev = pts.last {
                let dist = hypot(Double(next.x - prev.x), Double(next.y - prev.y))
                if dist < Double(Self.minPointDistancePx) {
                    continue
                }
            }
            pts.append(next)
            added = true
        }
        activePoints = pts
        return added
    }

    /// Commit the active stroke into bounded undo history and clear redo stack.
    @discardableResult
    func endStroke() -> SketchStrokePath? {
        stylusDown = false
        guard let pts = activePoints else { return nil }
        activePoints = nil
        guard !pts.isEmpty else { return nil }
        let path = SketchStrokePath(
            points: pts,
            colorArgb: activeColorArgb,
            isEraser: activeIsEraser
        )
        currentStrokes.append(path)
        while currentStrokes.count > maxHistorySteps {
            currentStrokes.removeFirst()
        }
        pushUndoCommand(.addStroke(path))
        redoStack.removeAll()
        return path
    }

    /// Discard an in-progress stroke (e.g. when a second finger initiates pinch-zoom).
    func cancelStroke() {
        stylusDown = false
        activePoints = nil
    }

    /// Undo the most recent committed stroke or canvas clear. Returns true if state changed.
    @discardableResult
    func undo() -> Bool {
        guard let command = undoStack.popLast() else { return false }
        switch command {
        case .addStroke:
            if !currentStrokes.isEmpty {
                currentStrokes.removeLast()
            }
        case .clearCanvas(let clearedStrokes):
            currentStrokes = clearedStrokes
        }
        redoStack.append(command)
        return true
    }

    /// Redo the most recently undone stroke or canvas clear. Returns true if state changed.
    @discardableResult
    func redo() -> Bool {
        guard let command = redoStack.popLast() else { return false }
        switch command {
        case .addStroke(let stroke):
            currentStrokes.append(stroke)
            while currentStrokes.count > maxHistorySteps {
                currentStrokes.removeFirst()
            }
        case .clearCanvas:
            currentStrokes.removeAll()
        }
        pushUndoCommand(command)
        return true
    }

    /// Clear all committed strokes as a reversible undo history step.
    /// Returns true if committed strokes were cleared, or false if the canvas was already empty.
    @discardableResult
    func clearAll() -> Bool {
        activePoints = nil
        stylusDown = false
        guard !currentStrokes.isEmpty else { return false }
        let cleared = currentStrokes
        currentStrokes.removeAll()
        pushUndoCommand(.clearCanvas(cleared))
        redoStack.removeAll()
        return true
    }

    /// Release expendable undo/redo history under OS memory pressure while preserving
    /// `currentStrokes` so the user does not lose active canvas edits.
    func trimMemory(aggressive: Bool) {
        redoStack.removeAll()
        if aggressive, undoStack.count > 1 {
            var lastOlderClearIndex = -1
            for idx in 0 ..< (undoStack.count - 1) {
                if case .clearCanvas = undoStack[idx] {
                    lastOlderClearIndex = idx
                }
            }
            if lastOlderClearIndex >= 0 {
                undoStack.removeSubrange(0 ... lastOlderClearIndex)
            }
        }
    }

    private func pushUndoCommand(_ command: HistoryCommand) {
        undoStack.append(command)
        while undoStack.count > maxHistorySteps {
            undoStack.removeFirst()
        }
    }

    // MARK: - Pure Static Stroke Math

    static func isStylusOrEraser(_ toolType: StylusPointerToolType) -> Bool {
        toolType == .stylus || toolType == .eraser
    }

    /// True when the active input should erase to transparent alpha: either toolbar eraser
    /// is toggled, the stylus hardware eraser end is touching, or the primary side button is held.
    static func isEffectiveEraser(
        toolType: StylusPointerToolType,
        isPrimaryButtonPressed: Bool,
        config: SketchBrushConfig
    ) -> Bool {
        config.isEraser || toolType == .eraser || isPrimaryButtonPressed
    }

    /// Map raw stylus pressure `[0, 1]` and tilt `[0, pi/2]` into smooth brush width and opacity modulation.
    static func computeStrokePoint(
        sample: StylusPointerSample,
        config: SketchBrushConfig
    ) -> SketchStrokePoint {
        let rawPressure: Float
        if !isStylusOrEraser(sample.toolType) && sample.pressure <= 0 {
            rawPressure = 0.65
        } else {
            rawPressure = min(max(sample.pressure, 0), 1)
        }
        let tiltClamped = min(max(sample.tilt, 0), halfPi)
        let tiltNorm = tiltClamped / halfPi

        // Smooth pressure curve: gentle light-touch taper up to full width, widened by tilt.
        let pressureWidthFactor: Float = 0.25 + 0.75 * rawPressure
        let tiltWidthFactor: Float = 1.0 + 0.65 * tiltNorm
        let radiusPx = max(0.75, max(config.baseRadiusPx, 1.0) * pressureWidthFactor * tiltWidthFactor)

        // Pressure builds opacity smoothly; tilting softens opacity slightly like pencil shading.
        let pressureOpacityFactor: Float = 0.30 + 0.70 * rawPressure
        let tiltOpacityFactor: Float = 1.0 - 0.25 * tiltNorm
        let clampedBaseOpacity = min(max(config.baseOpacity, 0.05), 1.0)
        let opacity = min(max(clampedBaseOpacity * pressureOpacityFactor * tiltOpacityFactor, 0.05), 1.0)

        return SketchStrokePoint(
            x: sample.x,
            y: sample.y,
            radiusPx: radiusPx,
            opacity: opacity,
            tilt: tiltClamped,
            orientation: sample.orientation
        )
    }

    /// Compute the unit direction vector of a stylus tilt orientation (useful for tests/overlays).
    static func orientationUnitVector(orientationRad: Float) -> (x: Float, y: Float) {
        (Float(sin(Double(orientationRad))), Float(-cos(Double(orientationRad))))
    }
}

/// Throttles/debounces live GPU hot-reload commits during active strokes so Filament, Metal,
/// and RealityKit frame pacing stays smooth, while guaranteeing an immediate flush on stroke-end.
final class LocalTextureHotReloadThrottler {
    /// Default 250 ms debounce/throttle window for live sketchpad hot-reload commits.
    static let defaultMinIntervalMs: Int64 = 250
    /// Reduced refresh rate under normal memory pressure.
    static let memoryPressureMinIntervalMs: Int64 = 400
    /// Reduced refresh rate under aggressive memory pressure.
    static let aggressiveMemoryPressureMinIntervalMs: Int64 = 750

    private var minIntervalMs: Int64
    private let clockMs: () -> Int64
    private var dirty: Bool = false
    private var lastFlushMs: Int64 = Int64.min

    init(
        minIntervalMs: Int64 = LocalTextureHotReloadThrottler.defaultMinIntervalMs,
        clockMs: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000.0) }
    ) {
        self.minIntervalMs = max(minIntervalMs, 1)
        self.clockMs = clockMs
    }

    var currentMinIntervalMs: Int64 {
        minIntervalMs
    }

    func setMinIntervalMs(_ intervalMs: Int64) {
        minIntervalMs = max(intervalMs, Self.defaultMinIntervalMs)
    }

    func markDirty() {
        dirty = true
    }

    /// True if the canvas is dirty and at least `minIntervalMs` have elapsed since the last flush.
    func shouldFlushMidStroke(nowMs: Int64? = nil) -> Bool {
        guard dirty else { return false }
        let now = nowMs ?? clockMs()
        if lastFlushMs == Int64.min {
            return true
        }
        return (now - lastFlushMs) >= minIntervalMs
    }

    /// True whenever any uncommitted stroke edits are pending at stroke-end.
    func shouldFlushOnStrokeEnd() -> Bool {
        dirty
    }

    func recordFlushed(nowMs: Int64? = nil) {
        dirty = false
        lastFlushMs = nowMs ?? clockMs()
    }

    /// Restore pending dirty state after a failed reload so subsequent retries or Promote flush latest pixels.
    func recordFlushFailed() {
        dirty = true
    }

    func reset() {
        dirty = false
        lastFlushMs = Int64.min
    }
}

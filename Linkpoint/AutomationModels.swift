// AutomationModels.swift — Pure-Swift models, step builders, tool policy,
// starter rules, and versioned JSON persistence codec for Linkpoint's
// event-driven Automation Engine and Custom Routine Builder.
//
// Mirrors and extends Kaleaon/Linkpoint-Android PR #1062
// ("feat(automation): event-driven automation engine and custom routine builder")
// with native Apple Low Power Mode & ThermalState triggers and per-account
// UserDefaults persistence (`automation_custom_routines_v1` / `automation_rules_v1`).

import Foundation

// MARK: - Trigger types

/// Trigger event categories supported by `AutomationRuleEngine`.
enum AutomationTriggerType: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case regionEnter = "REGION_ENTER"
    case parcelEnter = "PARCEL_ENTER"
    case lowPowerMode = "LOW_POWER_MODE"
    case thermalThrottle = "THERMAL_THROTTLE"
    case lowPowerOrThermal = "LOW_POWER_OR_THERMAL"
    case appBackground = "APP_BACKGROUND"

    static let defaultLocationDebounceMs: Int64 = 3_000
    static let defaultPowerDebounceMs: Int64 = 5_000
    static let defaultBackgroundDebounceMs: Int64 = 15_000
    static let defaultCooldownMs: Int64 = 60_000
    static let minDebounceMs: Int64 = 0
    static let maxDebounceMs: Int64 = 120_000
    static let minCooldownMs: Int64 = 5_000
    static let maxCooldownMs: Int64 = 3_600_000

    /// True when the trigger matches a region or parcel name filter.
    var requiresLocationMatch: Bool {
        self == .regionEnter || self == .parcelEnter
    }

    /// True when binding a routine containing `teleport_to_slurl` must be blocked
    /// to prevent infinite teleport loops.
    var blocksTeleportSteps: Bool {
        self == .regionEnter || self == .parcelEnter
    }

    /// Default debounce window in milliseconds for this trigger type.
    var defaultDebounceMs: Int64 {
        switch self {
        case .regionEnter, .parcelEnter:
            return Self.defaultLocationDebounceMs
        case .lowPowerMode, .thermalThrottle, .lowPowerOrThermal:
            return Self.defaultPowerDebounceMs
        case .appBackground:
            return Self.defaultBackgroundDebounceMs
        }
    }

    /// Human-readable label shown in the Routines & Auto Rules Studio.
    var displayName: String {
        switch self {
        case .regionEnter: return "Enter Region"
        case .parcelEnter: return "Enter Parcel"
        case .lowPowerMode: return "Low Power Mode"
        case .thermalThrottle: return "Thermal Throttling"
        case .lowPowerOrThermal: return "Low Power or Thermal"
        case .appBackground: return "App Backgrounded"
        }
    }

    /// SF Symbol representing this trigger category.
    var systemImage: String {
        switch self {
        case .regionEnter: return "map.fill"
        case .parcelEnter: return "mappin.and.ellipse"
        case .lowPowerMode: return "battery.25percent"
        case .thermalThrottle: return "thermometer.high"
        case .lowPowerOrThermal: return "bolt.shield.fill"
        case .appBackground: return "moon.fill"
        }
    }

    /// Decode from either Apple raw values or Android PR #1062 wire names
    /// (e.g. `BATTERY_SAVER` / `BATTERY_OR_THERMAL`) for cross-platform backup parity.
    static func fromWireValue(_ raw: String) -> AutomationTriggerType? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let exact = AutomationTriggerType(rawValue: normalized) {
            return exact
        }
        switch normalized {
        case "BATTERY_SAVER":
            return .lowPowerMode
        case "BATTERY_OR_THERMAL":
            return .lowPowerOrThermal
        default:
            return nil
        }
    }
}

// MARK: - Routine icons, step values, steps, and routines

/// Semantic icon identifier for curated and custom Quick Routines.
enum QuickRoutineIcon: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case photoCamera = "PHOTO_CAMERA"
    case musicNote = "MUSIC_NOTE"
    case batterySaver = "BATTERY_SAVER"
    case darkMode = "DARK_MODE"
    case shield = "SHIELD"
    case checkroom = "CHECKROOM"
    case accessibility = "ACCESSIBILITY"
    case wbSunny = "WB_SUNNY"
    case place = "PLACE"
    case tune = "TUNE"
    case autoAwesome = "AUTO_AWESOME"

    /// Native SF Symbol name for Apple UI surfaces.
    var systemImage: String {
        switch self {
        case .photoCamera: return "camera.fill"
        case .musicNote: return "music.note"
        case .batterySaver: return "battery.50percent"
        case .darkMode: return "moon.stars.fill"
        case .shield: return "shield.fill"
        case .checkroom: return "tshirt.fill"
        case .accessibility: return "figure.walk"
        case .wbSunny: return "sun.max.fill"
        case .place: return "mappin.circle.fill"
        case .tune: return "slider.horizontal.3"
        case .autoAwesome: return "sparkles"
        }
    }

    /// Concise VoiceOver / picker label for the icon.
    var displayName: String {
        switch self {
        case .photoCamera: return "Photo"
        case .musicNote: return "Club"
        case .batterySaver: return "Power"
        case .darkMode: return "Stealth"
        case .shield: return "Comfort"
        case .checkroom: return "Outfit"
        case .accessibility: return "AO"
        case .wbSunny: return "Sky"
        case .place: return "Landmark"
        case .tune: return "Graphics"
        case .autoAwesome: return "Custom"
        }
    }
}

/// Typed JSON-compatible scalar value for `QuickRoutineStep` arguments.
enum AutomationStepValue: Codable, Equatable, Hashable, Sendable {
    case string(String)
    case bool(Bool)
    case int(Int)
    case double(Double)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            throw DecodingError.typeMismatch(
                AutomationStepValue.self,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Unsupported step argument value type"
                )
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value):
            try container.encode(value)
        case .bool(let value):
            try container.encode(value)
        case .int(let value):
            try container.encode(value)
        case .double(let value):
            try container.encode(value)
        }
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var intValue: Int? {
        switch self {
        case .int(let value): return value
        case .double(let value): return Int(value)
        default: return nil
        }
    }
}

/// Single ordered tool invocation within a `QuickRoutine`.
struct QuickRoutineStep: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String
    var label: String
    var toolName: String
    var arguments: [String: AutomationStepValue]

    init(
        id: String = UUID().uuidString,
        label: String,
        toolName: String,
        arguments: [String: AutomationStepValue] = [:]
    ) {
        self.id = id
        self.label = label
        self.toolName = toolName
        self.arguments = arguments
    }

    func stringArg(_ key: String) -> String {
        arguments[key]?.stringValue ?? ""
    }

    func boolArg(_ key: String, default defaultValue: Bool = false) -> Bool {
        arguments[key]?.boolValue ?? defaultValue
    }

    func intArg(_ key: String) -> Int? {
        arguments[key]?.intValue
    }
}

/// Curated or user-authored multi-step on-device automation routine built from safe tools.
struct QuickRoutine: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String
    var name: String
    var summary: String
    var icon: QuickRoutineIcon
    var steps: [QuickRoutineStep]
    var isBuiltIn: Bool

    init(
        id: String,
        name: String,
        summary: String,
        icon: QuickRoutineIcon,
        steps: [QuickRoutineStep],
        isBuiltIn: Bool = true
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.icon = icon
        self.steps = steps
        self.isBuiltIn = isBuiltIn
    }
}

/// Observable lifecycle state of routine execution inside `AutomationRuleEngine`.
enum QuickRoutineStatus: Equatable, Sendable {
    case idle
    case running(
        routineId: String,
        routineName: String,
        stepIndex: Int,
        totalSteps: Int,
        stepLabel: String,
        stepToolName: String,
        triggerSource: String?
    )
    case completed(
        routineId: String,
        routineName: String,
        stepsExecuted: Int,
        summary: String,
        triggerSource: String?
    )
    case cancelled(
        routineId: String,
        routineName: String,
        stepsExecuted: Int,
        reason: String
    )
    case failed(
        routineId: String,
        routineName: String,
        stepIndex: Int,
        totalSteps: Int,
        failedStepLabel: String,
        failedToolName: String,
        errorMessage: String
    )

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var runningRoutineId: String? {
        if case .running(let routineId, _, _, _, _, _, _) = self {
            return routineId
        }
        return nil
    }
}

// MARK: - Tool safety policy

/// Safety allowlist and destructive/build blocklist enforced unconditionally on
/// both persisted JSON decoding and runtime rule/routine execution.
enum AutomationToolPolicy {
    static let teleportToolName = "teleport_to_slurl"

    /// Safe non-destructive tools permitted in manual and automated routines.
    static let allowedRoutineTools: Set<String> = [
        "wear_or_detach_inventory",
        "select_ao_set",
        "set_eep_environment",
        "teleport_to_slurl",
        "send_social_message",
        "set_camera_preset",
        "set_weather",
        "configure_viewer_settings",
        "stop_movement",
        "apply_avatar_pose",
        "set_cinematic_look",
        "trigger_hud_macro",
    ]

    /// Explicitly blocked destructive, financial, and world-build tools
    /// (mirrors Android `McpToolCategory.WORLD_BUILD` and `requireConfirmationFloor`).
    static let forbiddenTools: Set<String> = [
        "rez_object",
        "delete_object",
        "link_objects",
        "unlink_objects",
        "set_object_position",
        "set_object_rotation",
        "set_object_scale",
        "edit_prim_texture",
        "pay_resident",
        "pay_object",
        "buy_land",
        "abandon_land",
        "delete_inventory_item",
        "empty_trash",
        "give_inventory",
        "terraform_land",
    ]

    /// Returns `true` iff `toolName` is a known non-destructive tool permitted inside
    /// manual and automated routines (fail-closed for unknown or forbidden tools).
    static func isToolAllowedInRoutine(_ toolName: String) -> Bool {
        let trimmed = toolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if forbiddenTools.contains(trimmed) { return false }
        return allowedRoutineTools.contains(trimmed)
    }
}

// MARK: - Step kinds & typed builders

/// Supported typed step templates for the Routine Builder UI.
enum AutomationStepKind: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case outfit = "wear_or_detach_inventory"
    case aoSet = "select_ao_set"
    case eepEnvironment = "set_eep_environment"
    case landmark = "teleport_to_slurl"
    case presence = "send_social_message"
    case camera = "set_camera_preset"
    case weather = "set_weather"
    case graphics = "configure_viewer_settings"
    case stopMovement = "stop_movement"
    case avatarPose = "apply_avatar_pose"
    case cinematicLook = "set_cinematic_look"
    case hudTap = "trigger_hud_macro"

    var toolName: String { rawValue }

    var displayName: String {
        switch self {
        case .outfit: return "Wear Outfit"
        case .aoSet: return "Select AO Set"
        case .eepEnvironment: return "EEP Environment"
        case .landmark: return "Teleport / Landmark"
        case .presence: return "Presence Status"
        case .camera: return "Camera Preset"
        case .weather: return "Weather Preset"
        case .graphics: return "Graphics & Draw"
        case .stopMovement: return "Stop Movement"
        case .avatarPose: return "Avatar Pose"
        case .cinematicLook: return "Cinematic Look"
        case .hudTap: return "Tap HUD Macro"
        }
    }

    var systemImage: String {
        switch self {
        case .outfit: return "tshirt.fill"
        case .aoSet: return "figure.walk"
        case .eepEnvironment: return "sun.max.fill"
        case .landmark: return "mappin.and.ellipse"
        case .presence: return "person.crop.circle.badge.checkmark"
        case .camera: return "camera.viewfinder"
        case .weather: return "cloud.sun.fill"
        case .graphics: return "slider.horizontal.3"
        case .stopMovement: return "hand.raised.fill"
        case .avatarPose: return "figure.stand"
        case .cinematicLook: return "wand.and.stars"
        case .hudTap: return "hand.tap.fill"
        }
    }

    static func fromToolName(_ toolName: String) -> AutomationStepKind? {
        AutomationStepKind(rawValue: toolName)
    }
}

/// Typed step builders ensuring every user-created routine step uses valid,
/// non-destructive arguments.
enum AutomationStepBuilders {
    static let teleportToolName = AutomationToolPolicy.teleportToolName

    static func outfitStep(
        outfitQuery: String,
        replaceOutfit: Bool = true
    ) -> QuickRoutineStep {
        let clean = String(outfitQuery.trimmingCharacters(in: .whitespacesAndNewlines).prefix(96))
        return QuickRoutineStep(
            label: clean.isEmpty ? "Wear Outfit" : "Outfit: \(clean)",
            toolName: AutomationStepKind.outfit.toolName,
            arguments: [
                "action": .string("wear_outfit"),
                "query": .string(clean),
                "replaceOutfit": .bool(replaceOutfit),
            ]
        )
    }

    static func aoSetStep(
        setName: String,
        setId: String? = nil,
        enabled: Bool = true
    ) -> QuickRoutineStep {
        let cleanName = String(setName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        var args: [String: AutomationStepValue] = ["enabled": .bool(enabled)]
        if let setId {
            let trimmedId = setId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedId.isEmpty {
                args["setId"] = .string(trimmedId)
            }
        }
        if !cleanName.isEmpty {
            args["setName"] = .string(cleanName)
        }
        return QuickRoutineStep(
            label: cleanName.isEmpty ? "Select AO Set" : "AO: \(cleanName)",
            toolName: AutomationStepKind.aoSet.toolName,
            arguments: args
        )
    }

    static func eepEnvironmentStep(
        mode: String = "preset",
        preset: String = "Midday"
    ) -> QuickRoutineStep {
        let trimmedMode = mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanMode = trimmedMode.isEmpty ? "preset" : trimmedMode
        let cleanPreset = String(preset.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        let label: String
        if cleanMode == "shared" || cleanMode == "region" {
            label = "EEP: Shared Region"
        } else if !cleanPreset.isEmpty {
            label = "EEP: \(cleanPreset)"
        } else {
            label = "EEP Environment"
        }
        var args: [String: AutomationStepValue] = ["mode": .string(cleanMode)]
        if !cleanPreset.isEmpty {
            args["preset"] = .string(cleanPreset)
        }
        return QuickRoutineStep(
            label: label,
            toolName: AutomationStepKind.eepEnvironment.toolName,
            arguments: args
        )
    }

    static func landmarkStep(destination: String) -> QuickRoutineStep {
        let clean = String(destination.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        return QuickRoutineStep(
            label: clean.isEmpty ? "Teleport" : "Teleport: \(clean)",
            toolName: teleportToolName,
            arguments: [
                "destination": .string(clean),
            ]
        )
    }

    static func presenceStep(presence: String) -> QuickRoutineStep {
        let normalized: String
        switch presence.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "away": normalized = "away"
        case "busy": normalized = "busy"
        default: normalized = "online"
        }
        let title = normalized.prefix(1).uppercased() + normalized.dropFirst()
        return QuickRoutineStep(
            label: "Presence: \(title)",
            toolName: AutomationStepKind.presence.toolName,
            arguments: [
                "mode": .string("presence"),
                "presence": .string(normalized),
            ]
        )
    }

    static func cameraStep(preset: String) -> QuickRoutineStep {
        let trimmed = preset.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalized = trimmed.isEmpty ? "rear" : trimmed
        let title = normalized.prefix(1).uppercased() + normalized.dropFirst()
        return QuickRoutineStep(
            label: "Camera: \(title)",
            toolName: AutomationStepKind.camera.toolName,
            arguments: [
                "preset": .string(normalized),
            ]
        )
    }

    static func weatherStep(preset: String) -> QuickRoutineStep {
        let trimmed = preset.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalized = trimmed.isEmpty ? "clear" : trimmed
        let title = normalized
            .split(separator: "_")
            .map { part in part.prefix(1).uppercased() + part.dropFirst() }
            .joined(separator: " ")
        return QuickRoutineStep(
            label: "Weather: \(title)",
            toolName: AutomationStepKind.weather.toolName,
            arguments: [
                "preset": .string(normalized),
            ]
        )
    }

    static func graphicsStep(
        graphicsPreset: String = "medium",
        drawDistanceMeters: Int? = nil,
        batterySaverEnabled: Bool? = nil,
        glowEnabled: Bool? = nil
    ) -> QuickRoutineStep {
        let trimmed = graphicsPreset.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedPreset = trimmed.isEmpty ? "medium" : trimmed
        var parts: [String] = ["\(normalizedPreset.prefix(1).uppercased() + normalizedPreset.dropFirst()) Graphics"]
        var args: [String: AutomationStepValue] = ["graphicsPreset": .string(normalizedPreset)]
        if let drawDistanceMeters {
            let clamped = min(max(drawDistanceMeters, 32), 512)
            args["drawDistanceMeters"] = .int(clamped)
            parts.append("\(clamped) m Draw")
        }
        if let batterySaverEnabled {
            args["batterySaverEnabled"] = .bool(batterySaverEnabled)
            if batterySaverEnabled {
                parts.append("Battery Saver")
            }
        }
        if let glowEnabled {
            args["glowEnabled"] = .bool(glowEnabled)
            parts.append(glowEnabled ? "Glow On" : "Glow Off")
        }
        return QuickRoutineStep(
            label: parts.joined(separator: " · "),
            toolName: AutomationStepKind.graphics.toolName,
            arguments: args
        )
    }

    static func stopMovementStep() -> QuickRoutineStep {
        QuickRoutineStep(
            label: "Stop Movement",
            toolName: AutomationStepKind.stopMovement.toolName
        )
    }

    static func hudTapStep(
        macroId: String? = nil,
        macroLabel: String
    ) -> QuickRoutineStep {
        let cleanLabel = String(macroLabel.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        var args: [String: AutomationStepValue] = [:]
        if let macroId {
            let cleanId = macroId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanId.isEmpty {
                args["macroId"] = .string(cleanId)
            }
        }
        if !cleanLabel.isEmpty {
            args["macroLabel"] = .string(cleanLabel)
        }
        return QuickRoutineStep(
            label: cleanLabel.isEmpty ? "Tap HUD Macro" : "HUD: \(cleanLabel)",
            toolName: AutomationStepKind.hudTap.toolName,
            arguments: args
        )
    }

    /// Returns `true` if `routine` contains a `teleport_to_slurl` step.
    static func containsTeleportStep(_ routine: QuickRoutine) -> Bool {
        routine.steps.contains { $0.toolName == teleportToolName }
    }

    /// Returns `true` if `routine` is safe to bind to an automatic rule of `triggerType`.
    static func isRoutineSafeForTrigger(
        _ routine: QuickRoutine,
        triggerType: AutomationTriggerType
    ) -> Bool {
        guard !routine.steps.isEmpty else { return false }
        if routine.steps.contains(where: { !AutomationToolPolicy.isToolAllowedInRoutine($0.toolName) }) {
            return false
        }
        if triggerType.blocksTeleportSteps && containsTeleportStep(routine) {
            return false
        }
        return true
    }

    /// Formats a concise single-line summary of `steps` for routine and rule cards.
    static func summarizeSteps(_ steps: [QuickRoutineStep]) -> String {
        steps.prefix(3).map(\.label).joined(separator: " · ")
    }

    /// Moves the step matching `stepId` by `delta` positions, clamping to valid bounds.
    /// Returns `steps` unchanged when `stepId` is not found or the clamped target matches its current index.
    static func moveStep(
        _ steps: [QuickRoutineStep],
        id stepId: String,
        delta: Int
    ) -> [QuickRoutineStep] {
        guard let index = steps.firstIndex(where: { $0.id == stepId }) else { return steps }
        let target = min(max(index + delta, 0), steps.count - 1)
        guard target != index else { return steps }
        var updated = steps
        let item = updated.remove(at: index)
        updated.insert(item, at: target)
        return updated
    }

    /// Removes the step matching `stepId`, leaving `steps` unchanged if no step matches.
    static func deleteStep(
        _ steps: [QuickRoutineStep],
        id stepId: String
    ) -> [QuickRoutineStep] {
        steps.filter { $0.id != stepId }
    }
}

// MARK: - Built-in routines

/// Curated out-of-the-box Quick Routines mirroring Android `BuiltInRoutines.ALL`.
enum BuiltInRoutines {
    static let photoMode = QuickRoutine(
        id: "builtin_photo_mode",
        name: "Photo Mode",
        summary: "Portrait sky · Front camera · High graphics",
        icon: .photoCamera,
        steps: [
            AutomationStepBuilders.eepEnvironmentStep(mode: "preset", preset: "Portrait"),
            AutomationStepBuilders.cameraStep(preset: "front"),
            AutomationStepBuilders.graphicsStep(graphicsPreset: "high", drawDistanceMeters: 192, batterySaverEnabled: false, glowEnabled: true),
        ],
        isBuiltIn: true
    )

    static let clubMode = QuickRoutine(
        id: "builtin_club_mode",
        name: "Club Mode",
        summary: "Midnight sky · 96 m draw · Online",
        icon: .musicNote,
        steps: [
            AutomationStepBuilders.eepEnvironmentStep(mode: "preset", preset: "Midnight"),
            AutomationStepBuilders.graphicsStep(graphicsPreset: "medium", drawDistanceMeters: 96, batterySaverEnabled: false),
            AutomationStepBuilders.presenceStep(presence: "online"),
        ],
        isBuiltIn: true
    )

    static let batterySaver = QuickRoutine(
        id: "builtin_battery_saver",
        name: "Battery Saver",
        summary: "Low graphics · 64 m draw · 30 FPS cap",
        icon: .batterySaver,
        steps: [
            AutomationStepBuilders.graphicsStep(graphicsPreset: "low", drawDistanceMeters: 64, batterySaverEnabled: true, glowEnabled: false),
        ],
        isBuiltIn: true
    )

    static let stealthAway = QuickRoutine(
        id: "builtin_stealth_away",
        name: "Stealth Away",
        summary: "Stop movement · Away presence · Battery Saver",
        icon: .darkMode,
        steps: [
            AutomationStepBuilders.stopMovementStep(),
            AutomationStepBuilders.presenceStep(presence: "away"),
            AutomationStepBuilders.graphicsStep(graphicsPreset: "low", drawDistanceMeters: 64, batterySaverEnabled: true),
        ],
        isBuiltIn: true
    )

    static let comfortSafe = QuickRoutine(
        id: "builtin_comfort_safe",
        name: "Comfort & Safe",
        summary: "Stop movement · Rear camera · Shared region sky",
        icon: .shield,
        steps: [
            AutomationStepBuilders.stopMovementStep(),
            AutomationStepBuilders.cameraStep(preset: "rear"),
            AutomationStepBuilders.eepEnvironmentStep(mode: "shared", preset: "Region"),
        ],
        isBuiltIn: true
    )

    static let all: [QuickRoutine] = [
        photoMode,
        clubMode,
        batterySaver,
        stealthAway,
        comfortSafe,
    ]
}

// MARK: - Automation rule, context snapshot, undo snapshot, banner state

/// User-configured binding connecting a live `AutomationTriggerType` transition
/// to a `QuickRoutine`.
struct AutomationRule: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String
    var name: String
    var routineId: String
    var triggerType: AutomationTriggerType
    var matchValue: String
    var enabled: Bool
    var debounceMs: Int64
    var cooldownMs: Int64

    init(
        id: String,
        name: String,
        routineId: String,
        triggerType: AutomationTriggerType,
        matchValue: String = "",
        enabled: Bool = true,
        debounceMs: Int64? = nil,
        cooldownMs: Int64 = AutomationTriggerType.defaultCooldownMs
    ) {
        self.id = id
        self.name = name
        self.routineId = routineId
        self.triggerType = triggerType
        self.matchValue = matchValue
        self.enabled = enabled
        self.debounceMs = debounceMs ?? triggerType.defaultDebounceMs
        self.cooldownMs = cooldownMs
    }

    func sanitized(nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)) -> AutomationRule {
        let trimmedId = String(id.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        let trimmedName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        let trimmedRoutineId = String(routineId.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        let trimmedMatch = String(matchValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(96))
        return AutomationRule(
            id: trimmedId.isEmpty ? "rule_\(nowMs)" : trimmedId,
            name: trimmedName.isEmpty ? "Automation Rule" : trimmedName,
            routineId: trimmedRoutineId,
            triggerType: triggerType,
            matchValue: trimmedMatch,
            enabled: enabled,
            debounceMs: min(max(debounceMs, AutomationTriggerType.minDebounceMs), AutomationTriggerType.maxDebounceMs),
            cooldownMs: min(max(cooldownMs, AutomationTriggerType.minCooldownMs), AutomationTriggerType.maxCooldownMs)
        )
    }
}

/// Curated starter automatic rules (disabled by default until the resident opts in).
enum DefaultAutomationRules {
    static let thermalBatteryGuard = AutomationRule(
        id: "rule_thermal_battery_guard",
        name: "Thermal & Low Power Guard",
        routineId: BuiltInRoutines.batterySaver.id,
        triggerType: .lowPowerOrThermal,
        enabled: false,
        debounceMs: AutomationTriggerType.defaultPowerDebounceMs,
        cooldownMs: AutomationTriggerType.defaultCooldownMs
    )

    static let stealthBackground = AutomationRule(
        id: "rule_stealth_background",
        name: "Stealth Background",
        routineId: BuiltInRoutines.stealthAway.id,
        triggerType: .appBackground,
        enabled: false,
        debounceMs: AutomationTriggerType.defaultBackgroundDebounceMs,
        cooldownMs: AutomationTriggerType.defaultCooldownMs
    )

    static let starterRules: [AutomationRule] = [
        thermalBatteryGuard,
        stealthBackground,
    ]
}

/// Immutable snapshot of live session, parcel, Apple power/thermal, and lifecycle
/// context fed into `AutomationRuleEngine`.
struct AutomationContextSnapshot: Equatable, Sendable {
    var regionName: String?
    var regionHandle: Int64?
    var parcelLocalId: Int?
    var parcelName: String?
    var lowPowerModeActive: Bool
    var thermalThrottlingActive: Bool
    var appInForeground: Bool

    init(
        regionName: String? = nil,
        regionHandle: Int64? = nil,
        parcelLocalId: Int? = nil,
        parcelName: String? = nil,
        lowPowerModeActive: Bool = false,
        thermalThrottlingActive: Bool = false,
        appInForeground: Bool = true
    ) {
        self.regionName = regionName
        self.regionHandle = regionHandle
        self.parcelLocalId = parcelLocalId
        self.parcelName = parcelName
        self.lowPowerModeActive = lowPowerModeActive
        self.thermalThrottlingActive = thermalThrottlingActive
        self.appInForeground = appInForeground
    }
}

/// Snapshot of restorable local viewer settings captured immediately before an
/// automatic rule executes.
struct AutomationUndoSnapshot: Equatable, Sendable {
    var drawDistance: Int
    var glowOn: Bool
    var batterySaverEnabled: Bool
    var maxAvatarComplexity: Int
    var cameraPresetRaw: String
    var skyPresetRaw: String
    var presenceStatusRaw: String
    var aoEnabled: Bool
    var aoActiveSetId: String
    var capturedAtMs: Int64

    init(
        drawDistance: Int = 128,
        glowOn: Bool = true,
        batterySaverEnabled: Bool = false,
        maxAvatarComplexity: Int = 120_000,
        cameraPresetRaw: String = "rear",
        skyPresetRaw: String = "region",
        presenceStatusRaw: String = "ONLINE",
        aoEnabled: Bool = false,
        aoActiveSetId: String = "",
        capturedAtMs: Int64 = 0
    ) {
        self.drawDistance = drawDistance
        self.glowOn = glowOn
        self.batterySaverEnabled = batterySaverEnabled
        self.maxAvatarComplexity = maxAvatarComplexity
        self.cameraPresetRaw = cameraPresetRaw
        self.skyPresetRaw = skyPresetRaw
        self.presenceStatusRaw = presenceStatusRaw
        self.aoEnabled = aoEnabled
        self.aoActiveSetId = aoActiveSetId
        self.capturedAtMs = capturedAtMs
    }
}

/// Non-blocking banner state surfaced when an automatic rule runs or completes with Undo.
struct AutomationBannerState: Equatable, Sendable {
    var executionId: UInt64
    var ruleName: String
    var routineName: String
    var message: String
    var canUndo: Bool
    var isRunning: Bool
}

// MARK: - Versioned JSON persistence codec (schemaVersion = 1)

/// Versioned JSON serializer/deserializer for custom `QuickRoutine` definitions
/// and `AutomationRule` bindings.
///
/// Fail-closed invariants:
/// - Unknown/corrupt JSON payloads or unsupported `schemaVersion` decode to empty lists without throwing.
/// - Any step referencing a forbidden (`WORLD_BUILD`/confirmation-floor) or unknown tool is
///   stripped during both encode and decode.
enum AutomationStorageCodec {
    static let schemaVersion: Int = 1

    private struct RoutinesPayload: Codable {
        let schemaVersion: Int
        let routines: [EncodedRoutine]
    }

    private struct EncodedRoutine: Codable {
        let id: String
        let name: String
        let summary: String?
        let icon: String?
        let steps: [EncodedStep]
    }

    private struct EncodedStep: Codable {
        let label: String?
        let toolName: String
        let arguments: [String: AutomationStepValue]?
    }

    private struct RulesPayload: Codable {
        let schemaVersion: Int
        let rules: [EncodedRule]
    }

    private struct EncodedRule: Codable {
        let id: String
        let name: String
        let routineId: String
        let triggerType: String
        let matchValue: String?
        let enabled: Bool?
        let debounceMs: Int64?
        let cooldownMs: Int64?
    }

    /// Sanitizes a custom routine, stripping any disallowed tools and enforcing safe limits.
    static func sanitizeRoutine(
        _ routine: QuickRoutine,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) -> QuickRoutine? {
        let safeSteps = routine.steps.filter { AutomationToolPolicy.isToolAllowedInRoutine($0.toolName) }
        guard !safeSteps.isEmpty else { return nil }
        let trimmedName = String(routine.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        let trimmedId = String(routine.id.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        let trimmedSummary = routine.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSummary = String(
            (trimmedSummary.isEmpty ? AutomationStepBuilders.summarizeSteps(safeSteps) : trimmedSummary).prefix(160)
        )
        return QuickRoutine(
            id: trimmedId.isEmpty ? "custom_\(nowMs)" : trimmedId,
            name: trimmedName.isEmpty ? "Custom Routine" : trimmedName,
            summary: cleanSummary,
            icon: routine.icon,
            steps: safeSteps.map { step in
                let trimmedLabel = String(step.label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                return QuickRoutineStep(
                    id: step.id,
                    label: trimmedLabel.isEmpty ? (AutomationStepKind.fromToolName(step.toolName)?.displayName ?? step.toolName) : trimmedLabel,
                    toolName: step.toolName.trimmingCharacters(in: .whitespacesAndNewlines),
                    arguments: step.arguments
                )
            },
            isBuiltIn: false
        )
    }

    static func encodeCustomRoutines(_ routines: [QuickRoutine]) -> String {
        let sanitized = routines.compactMap { sanitizeRoutine($0) }
        let payload = RoutinesPayload(
            schemaVersion: schemaVersion,
            routines: sanitized.map { routine in
                EncodedRoutine(
                    id: routine.id,
                    name: routine.name,
                    summary: routine.summary,
                    icon: routine.icon.rawValue,
                    steps: routine.steps.map { step in
                        EncodedStep(
                            label: step.label,
                            toolName: step.toolName,
                            arguments: step.arguments
                        )
                    }
                )
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(payload),
              let text = String(data: data, encoding: .utf8)
        else {
            return "{\"routines\":[],\"schemaVersion\":\(schemaVersion)}"
        }
        return text
    }

    static func decodeCustomRoutines(_ raw: String?) -> [QuickRoutine] {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = raw.data(using: .utf8),
              let payload = try? JSONDecoder().decode(RoutinesPayload.self, from: data),
              payload.schemaVersion == schemaVersion
        else {
            return []
        }

        return payload.routines.compactMap { encoded in
            let id = encoded.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = encoded.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !name.isEmpty else { return nil }
            let icon = encoded.icon.flatMap(QuickRoutineIcon.init(rawValue:)) ?? .autoAwesome
            let safeSteps: [QuickRoutineStep] = encoded.steps.compactMap { step in
                let tool = step.toolName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard AutomationToolPolicy.isToolAllowedInRoutine(tool) else { return nil }
                let rawLabel = step.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let fallback = AutomationStepKind.fromToolName(tool)?.displayName ?? tool
                let label = String((rawLabel.isEmpty ? fallback : rawLabel).prefix(80))
                return QuickRoutineStep(
                    label: label,
                    toolName: tool,
                    arguments: step.arguments ?? [:]
                )
            }
            guard !safeSteps.isEmpty else { return nil }
            let rawSummary = encoded.summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let summary = String(
                (rawSummary.isEmpty ? AutomationStepBuilders.summarizeSteps(safeSteps) : rawSummary).prefix(160)
            )
            return QuickRoutine(
                id: String(id.prefix(64)),
                name: String(name.prefix(64)),
                summary: summary,
                icon: icon,
                steps: safeSteps,
                isBuiltIn: false
            )
        }
    }

    static func encodeRules(_ rules: [AutomationRule]) -> String {
        let sanitized = rules.map { $0.sanitized() }.filter { !$0.routineId.isEmpty }
        let payload = RulesPayload(
            schemaVersion: schemaVersion,
            rules: sanitized.map { rule in
                EncodedRule(
                    id: rule.id,
                    name: rule.name,
                    routineId: rule.routineId,
                    triggerType: rule.triggerType.rawValue,
                    matchValue: rule.matchValue,
                    enabled: rule.enabled,
                    debounceMs: rule.debounceMs,
                    cooldownMs: rule.cooldownMs
                )
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(payload),
              let text = String(data: data, encoding: .utf8)
        else {
            return "{\"rules\":[],\"schemaVersion\":\(schemaVersion)}"
        }
        return text
    }

    /// Decodes persisted rules, or returns `nil` when `raw` is nil/blank (signaling
    /// "not yet initialized" so the host can seed `DefaultAutomationRules.starterRules`).
    /// Malformed JSON or unsupported schemaVersion fails closed to `[]`.
    static func decodeRules(_ raw: String?) -> [AutomationRule]? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        guard let data = raw.data(using: .utf8),
              let payload = try? JSONDecoder().decode(RulesPayload.self, from: data),
              payload.schemaVersion == schemaVersion
        else {
            return []
        }

        return payload.rules.compactMap { encoded in
            let id = encoded.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = encoded.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let routineId = encoded.routineId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !name.isEmpty, !routineId.isEmpty,
                  let triggerType = AutomationTriggerType.fromWireValue(encoded.triggerType)
            else {
                return nil
            }
            return AutomationRule(
                id: id,
                name: name,
                routineId: routineId,
                triggerType: triggerType,
                matchValue: encoded.matchValue ?? "",
                enabled: encoded.enabled ?? true,
                debounceMs: encoded.debounceMs ?? triggerType.defaultDebounceMs,
                cooldownMs: encoded.cooldownMs ?? AutomationTriggerType.defaultCooldownMs
            ).sanitized()
        }
    }
}

// MARK: - Per-account / workspace persistence store

/// Persists custom routines (`automation_custom_routines_v1`) and automation rules
/// (`automation_rules_v1`) per account/workspace via `AccountUserDefaults`.
struct AutomationPersistenceStore {
    static let customRoutinesDomain = "automation_custom_routines_v1"
    static let rulesDomain = "automation_rules_v1"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadCustomRoutines(gridKey: String, accountName: String) -> [QuickRoutine] {
        let raw = AccountUserDefaults.loadString(
            domain: Self.customRoutinesDomain,
            gridKey: gridKey,
            name: accountName,
            defaults: defaults
        )
        return AutomationStorageCodec.decodeCustomRoutines(raw)
    }

    func saveCustomRoutines(_ routines: [QuickRoutine], gridKey: String, accountName: String) {
        let encoded = AutomationStorageCodec.encodeCustomRoutines(routines)
        AccountUserDefaults.saveString(
            encoded,
            domain: Self.customRoutinesDomain,
            gridKey: gridKey,
            name: accountName,
            defaults: defaults
        )
    }

    func loadRules(gridKey: String, accountName: String) -> [AutomationRule]? {
        let raw = AccountUserDefaults.loadString(
            domain: Self.rulesDomain,
            gridKey: gridKey,
            name: accountName,
            defaults: defaults
        )
        return AutomationStorageCodec.decodeRules(raw)
    }

    func saveRules(_ rules: [AutomationRule], gridKey: String, accountName: String) {
        let encoded = AutomationStorageCodec.encodeRules(rules)
        AccountUserDefaults.saveString(
            encoded,
            domain: Self.rulesDomain,
            gridKey: gridKey,
            name: accountName,
            defaults: defaults
        )
    }
}

/// Routine-builder save-name decisions (Android 03b0573e):
/// a blank routine name saves under the localized
/// automation_custom_routine_default_name instead of
/// blocking Save, so Save needs only at least one step.
/// A blank/raw-key/placeholder default degrades to the
/// English "Custom Routine" (byte-identical English).
enum RoutineBuilderNamePolicy {
    static func canSave(stepCount: Int) -> Bool {
        stepCount > 0
    }

    static func resolvedName(
        _ name: String, defaultName: String
    ) -> String {
        let trimmed = name.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !trimmed.isEmpty { return trimmed }
        let fallback = defaultName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !fallback.isEmpty,
              fallback
              != "automation_custom_routine_default_name",
              !fallback.contains("%")
        else { return "Custom Routine" }
        return fallback
    }
}

// MARK: - QuickRoutineStatusLabels (mirror cycle 885)

/// Android c82f4050 (PR #2622): routine trigger-source
/// and status copy resolves through localized resources
/// instead of hardcoded English. The five plain keys and
/// the completed plural are verbatim Android x11 (the
/// plural specifiers swap to count-first %1$lld / name
/// %2$@ for AppLocalization.plural, rendered text
/// identical). English defaults reproduce the iOS
/// engine literals (defaultStopReason /
/// killSwitchReason / completed summary); the blocked
/// template matches both the Android wording and the
/// iOS engine's "restricted or build tool" wording.
/// Blank, raw-key, placeholder-bearing, or
/// control-character catalog values degrade per-field
/// to English. No iOS surface renders cancelled/failed
/// status copy yet (the banner shows the trigger
/// reason), so this is the seam that surface binds;
/// Wear snapshots have no iOS analogue and are not
/// copied.
struct QuickRoutineStatusLabels: Equatable {
    var stoppedByUser = "Stopped by user"
    var haltedByKillSwitch =
        "Halted by Emergency Kill Switch"
    var triggerSourceUri = "URI link"
    var triggerSourceNfc = "NFC tag"
    var blockedToolTemplate =
        "Blocked: Quick Routines cannot execute "
            + "world-building or restricted tool '%1$@'."

    static let english = QuickRoutineStatusLabels()

    static func localized(
        in locale: Locale
    ) -> QuickRoutineStatusLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> QuickRoutineStatusLabels {
        QuickRoutineStatusLabels(
            stoppedByUser: plain(
                localized(
                    L10n.Shell.Automation.quickRoutineStatusStoppedByUser
                ),
                key: L10n.Shell.Automation.quickRoutineStatusStoppedByUser,
                androidKey: "quick_routine_status_stopped_by_user"
            ) ?? english.stoppedByUser,
            haltedByKillSwitch: plain(
                localized(
                    L10n.Shell.Automation.quickRoutineStatusHaltedByKillSwitch
                ),
                key: L10n.Shell.Automation.quickRoutineStatusHaltedByKillSwitch,
                androidKey: "quick_routine_status_halted_by_kill_switch"
            ) ?? english.haltedByKillSwitch,
            triggerSourceUri: plain(
                localized(
                    L10n.Shell.Automation.quickRoutineTriggerSourceUri
                ),
                key: L10n.Shell.Automation.quickRoutineTriggerSourceUri,
                androidKey: "quick_routine_trigger_source_uri"
            ) ?? english.triggerSourceUri,
            triggerSourceNfc: plain(
                localized(
                    L10n.Shell.Automation.quickRoutineTriggerSourceNfc
                ),
                key: L10n.Shell.Automation.quickRoutineTriggerSourceNfc,
                androidKey: "quick_routine_trigger_source_nfc"
            ) ?? english.triggerSourceNfc,
            blockedToolTemplate: template(
                localized(
                    L10n.Shell.Automation.quickRoutineStatusBlockedTool
                ),
                key: L10n.Shell.Automation.quickRoutineStatusBlockedTool,
                androidKey: "quick_routine_status_blocked_tool"
            ) ?? english.blockedToolTemplate
        )
    }

    /// Android localizedCancelledReason: only the two
    /// engine literals localize; anything else is kept.
    func cancelledReason(_ reason: String) -> String {
        switch reason {
        case Self.english.stoppedByUser:
            return stoppedByUser
        case Self.english.haltedByKillSwitch:
            return haltedByKillSwitch
        default:
            return reason
        }
    }

    /// Android localizedFailedErrorMessage, extended to
    /// the iOS engine's blocked wording; other errors
    /// pass through verbatim.
    func failedMessage(
        errorMessage: String, failedToolName: String
    ) -> String {
        let androidEnglish =
            "Blocked: Quick Routines cannot execute "
                + "world-building or restricted tool "
                + "'\(failedToolName)'."
        let iosEnglish =
            "Blocked: Quick Routines cannot execute "
                + "restricted or build tool "
                + "'\(failedToolName)'."
        guard errorMessage == androidEnglish
            || errorMessage == iosEnglish
        else { return errorMessage }
        return blockedToolTemplate.replacingOccurrences(
            of: "%1$@", with: failedToolName
        )
    }

    /// Android TriggerSource.Custom: a trimmed custom
    /// label, blank falls back to the URI label.
    func customTriggerSourceLabel(
        _ label: String
    ) -> String {
        let trimmed = label.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return trimmed.isEmpty
            ? triggerSourceUri : trimmed
    }

    /// Android localizedCompletedSummary plural; a
    /// blank/raw-key/placeholder result degrades to the
    /// English summary (one/other).
    func completedSummary(
        routineName: String, stepsExecuted: Int,
        locale: Locale
    ) -> String {
        let rendered = AppLocalization.plural(
            L10n.Shell.Automation.quickRoutineStatusCompleted.rawValue,
            count: stepsExecuted, locale: locale,
            stringArguments: [routineName]
        )
        let trimmed = rendered.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              !trimmed.contains("%"),
              trimmed != L10n.Shell.Automation.quickRoutineStatusCompleted.rawValue
        else {
            return stepsExecuted == 1
                ? "\(routineName) complete (1 step)"
                : "\(routineName) complete "
                + "(\(stepsExecuted) steps)"
        }
        return rendered
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              trimmed.components(separatedBy: "%1$@").count
              == 2,
              !trimmed.replacingOccurrences(
                  of: "%1$@", with: ""
              ).contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// Linkpoint for iOS — Curated typed Debug Settings registry and live storage adapters.
//
// Pure-Foundation registry cataloging high-value global `UserDefaults` flags and
// per-account `AccountUserDefaults` / `AccountJSONPreferences` fields with typed
// read, write, default-comparison, reset, live substring search, and changed-only
// filtering. Strictly excludes all secret/Keychain prefixes listed in
// `SettingsBackupStore.forbiddenSecretKeyPrefixes` and preserves every existing
// on-disk key and JSON format verbatim.

import Foundation

/// Scope indicating whether a debug setting applies across all accounts or only
/// to the currently signed-in account.
enum DebugSettingScope: String, CaseIterable, Equatable, Hashable, Sendable {
    case global
    case perAccount
}

/// Functional grouping for filtering curated debug settings.
enum DebugSettingCategory: String, CaseIterable, Equatable, Hashable, Sendable {
    case rendering
    case hud
    case cameraAndInput
    case cacheAndStreaming
    case privacyAndSafety
    case workspace
}

/// Fixed choice option for `.choice` debug settings.
struct DebugSettingChoice: Equatable, Hashable, Sendable {
    let value: String
    let label: String
}

/// Typed value stored in or read from a debug setting adapter.
enum DebugSettingValue: Equatable, Hashable, Sendable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case choice(String)

    /// Human-readable display representation for inspector rows and accessibility values.
    var formattedValue: String {
        switch self {
        case .bool(let flag):
            return flag ? "true" : "false"
        case .int(let number):
            return "\(number)"
        case .double(let number):
            return String(format: "%.2f", number)
        case .string(let text):
            return text
        case .choice(let option):
            return option
        }
    }

    /// Compares two debug setting values using a small epsilon for floating-point
    /// values so `Float`/`Double` JSON round-trips do not trigger false positives.
    func isEquivalent(to other: DebugSettingValue) -> Bool {
        switch (self, other) {
        case (.bool(let lhs), .bool(let rhs)):
            return lhs == rhs
        case (.int(let lhs), .int(let rhs)):
            return lhs == rhs
        case (.double(let lhs), .double(let rhs)):
            return abs(lhs - rhs) <= 1e-4
        case (.string(let lhs), .string(let rhs)):
            return lhs == rhs
        case (.choice(let lhs), .choice(let rhs)):
            return lhs == rhs
        default:
            return false
        }
    }
}

/// Value schema describing how the inspector edits and validates a debug setting.
enum DebugSettingValueType: Equatable, Hashable, Sendable {
    case bool
    case int(min: Int?, max: Int?, step: Int)
    case double(min: Double?, max: Double?, step: Double)
    case string
    case choice([DebugSettingChoice])

    /// Validates and clamps a candidate value to this value type's bounds.
    /// Returns `nil` if the value's case does not match the schema or if a
    /// `.choice` option is not in the allowed list or a `.double` is non-finite.
    func validated(_ value: DebugSettingValue) -> DebugSettingValue? {
        switch (self, value) {
        case (.bool, .bool(let flag)):
            return .bool(flag)
        case (.int(let minVal, let maxVal, _), .int(let number)):
            var clamped = number
            if let minVal { clamped = max(clamped, minVal) }
            if let maxVal { clamped = min(clamped, maxVal) }
            return .int(clamped)
        case (.double(let minVal, let maxVal, _), .double(let number)):
            guard number.isFinite else { return nil }
            var clamped = number
            if let minVal { clamped = max(clamped, minVal) }
            if let maxVal { clamped = min(clamped, maxVal) }
            return .double(clamped)
        case (.string, .string(let text)):
            return .string(text)
        case (.choice(let options), .choice(let selected)):
            guard options.contains(where: { $0.value == selected }) else {
                return nil
            }
            return .choice(selected)
        default:
            return nil
        }
    }
}

/// Active account identity required to read or mutate `.perAccount` settings.
struct DebugSettingAccountContext: Equatable, Hashable, Sendable {
    let gridKey: String
    let accountName: String

    init?(gridKey: String, accountName: String) {
        let trimmedGrid = gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAccount = accountName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedGrid.isEmpty, !trimmedAccount.isEmpty else { return nil }
        self.gridKey = trimmedGrid
        self.accountName = trimmedAccount
    }
}

/// Curated debug setting descriptor with typed persistence adapters.
struct DebugSettingDefinition: Identifiable, Sendable {
    typealias Reader = @Sendable (UserDefaults, DebugSettingAccountContext?) -> DebugSettingValue
    typealias Writer = @Sendable (DebugSettingValue, UserDefaults, DebugSettingAccountContext?) -> Bool
    typealias Resetter = @Sendable (UserDefaults, DebugSettingAccountContext?) -> Void

    let key: String
    let scope: DebugSettingScope
    let category: DebugSettingCategory
    let valueType: DebugSettingValueType
    let defaultValue: DebugSettingValue
    let description: String
    let storageDomain: String?

    private let reader: Reader
    private let writer: Writer
    private let resetter: Resetter

    var id: String { key }

    init(
        key: String,
        scope: DebugSettingScope,
        category: DebugSettingCategory,
        valueType: DebugSettingValueType,
        defaultValue: DebugSettingValue,
        description: String,
        storageDomain: String? = nil,
        reader: @escaping Reader,
        writer: @escaping Writer,
        resetter: @escaping Resetter
    ) {
        self.key = key
        self.scope = scope
        self.category = category
        self.valueType = valueType
        self.defaultValue = defaultValue
        self.description = description
        self.storageDomain = storageDomain
        self.reader = reader
        self.writer = writer
        self.resetter = resetter
    }

    /// Reads the current typed value from the backing store, falling back to `defaultValue`.
    func read(
        defaults: UserDefaults = .standard,
        account: DebugSettingAccountContext? = nil
    ) -> DebugSettingValue {
        guard !DebugSettingsRegistry.isForbiddenKey(key) else {
            return defaultValue
        }
        return reader(defaults, account)
    }

    /// Validates, clamps, and persists a typed value immediately to the backing store.
    /// Returns `false` if the key is forbidden, the type is invalid, or a per-account
    /// setting is written without an active account context.
    @discardableResult
    func write(
        _ value: DebugSettingValue,
        defaults: UserDefaults = .standard,
        account: DebugSettingAccountContext? = nil
    ) -> Bool {
        guard !DebugSettingsRegistry.isForbiddenKey(key) else {
            return false
        }
        guard let validated = valueType.validated(value) else {
            return false
        }
        return writer(validated, defaults, account)
    }

    /// Restores the setting to its registered default value in the backing store.
    func reset(
        defaults: UserDefaults = .standard,
        account: DebugSettingAccountContext? = nil
    ) {
        guard !DebugSettingsRegistry.isForbiddenKey(key) else {
            return
        }
        resetter(defaults, account)
    }

    /// Returns `true` when the currently persisted value differs from `defaultValue`.
    func isModified(
        defaults: UserDefaults = .standard,
        account: DebugSettingAccountContext? = nil
    ) -> Bool {
        if scope == .perAccount, account == nil {
            return false
        }
        return !read(defaults: defaults, account: account).isEquivalent(to: defaultValue)
    }
}

/// Central pure-Foundation registry of curated global and per-account debug settings.
enum DebugSettingsRegistry {
    /// Additional sensitive key tokens rejected as defense-in-depth alongside
    /// `SettingsBackupStore.forbiddenSecretKeyPrefixes`.
    private static let forbiddenSecretTokens: [String] = [
        "saved-password",
        "device-id",
        "mfa-hash",
        "local-region-invite-code",
        "keychain",
        "password",
        "secret",
    ]

    /// Returns `true` if `key` matches any forbidden secret/Keychain prefix or token.
    /// Forbidden keys must never appear in the registry or be read/written by the inspector.
    static func isForbiddenKey(_ key: String) -> Bool {
        let normalized = key
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !normalized.isEmpty else { return true }
        for prefix in SettingsBackupStore.forbiddenSecretKeyPrefixes where normalized.hasPrefix(prefix.lowercased()) {
            return true
        }
        for token in forbiddenSecretTokens where normalized.contains(token) {
            return true
        }
        return false
    }

    /// All curated global and per-account debug settings, filtered to guarantee no
    /// forbidden secret key can ever be exposed.
    static let allSettings: [DebugSettingDefinition] = (
        globalSettings
            + graphicsPerAccountSettings
            + lodAndCachePerAccountSettings
            + privacyAndSpendPerAccountSettings
    ).filter { !isForbiddenKey($0.key) }

    /// Looks up a curated debug setting by exact key name. Returns `nil` for unknown
    /// or forbidden keys.
    static func setting(forKey key: String) -> DebugSettingDefinition? {
        guard !isForbiddenKey(key) else { return nil }
        return allSettings.first { $0.key == key }
    }

    /// Filters settings in real time by case-insensitive substring match against
    /// key name, description, and storage domain, plus optional changed-only,
    /// category, and scope filters.
    static func filteredSettings(
        query: String,
        showChangedOnly: Bool,
        category: DebugSettingCategory? = nil,
        scope: DebugSettingScope? = nil,
        defaults: UserDefaults = .standard,
        account: DebugSettingAccountContext? = nil
    ) -> [DebugSettingDefinition] {
        let trimmedQuery = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        return allSettings.filter { setting in
            if let category, setting.category != category {
                return false
            }
            if let scope, setting.scope != scope {
                return false
            }
            if showChangedOnly, !setting.isModified(defaults: defaults, account: account) {
                return false
            }
            guard !trimmedQuery.isEmpty else {
                return true
            }
            if setting.key.lowercased().contains(trimmedQuery) {
                return true
            }
            if setting.description.lowercased().contains(trimmedQuery) {
                return true
            }
            if let domain = setting.storageDomain, domain.lowercased().contains(trimmedQuery) {
                return true
            }
            return false
        }
    }

    /// Returns the number of curated settings currently differing from their defaults.
    static func modifiedCount(
        defaults: UserDefaults = .standard,
        account: DebugSettingAccountContext? = nil
    ) -> Int {
        allSettings.reduce(0) { count, setting in
            count + (setting.isModified(defaults: defaults, account: account) ? 1 : 0)
        }
    }

    // MARK: - Global UserDefaults Adapters

    private static func globalBool(
        key: String,
        category: DebugSettingCategory,
        defaultValue: Bool,
        description: String
    ) -> DebugSettingDefinition {
        DebugSettingDefinition(
            key: key,
            scope: .global,
            category: category,
            valueType: .bool,
            defaultValue: .bool(defaultValue),
            description: description,
            reader: { defaults, _ in
                guard defaults.object(forKey: key) != nil else {
                    return .bool(defaultValue)
                }
                return .bool(defaults.bool(forKey: key))
            },
            writer: { value, defaults, _ in
                guard case .bool(let flag) = value else { return false }
                defaults.set(flag, forKey: key)
                return true
            },
            resetter: { defaults, _ in
                defaults.removeObject(forKey: key)
            }
        )
    }

    private static func globalDouble(
        key: String,
        category: DebugSettingCategory,
        min minVal: Double?,
        max maxVal: Double?,
        step: Double,
        defaultValue: Double,
        description: String
    ) -> DebugSettingDefinition {
        DebugSettingDefinition(
            key: key,
            scope: .global,
            category: category,
            valueType: .double(min: minVal, max: maxVal, step: step),
            defaultValue: .double(defaultValue),
            description: description,
            reader: { defaults, _ in
                guard defaults.object(forKey: key) != nil else {
                    return .double(defaultValue)
                }
                let raw = defaults.double(forKey: key)
                return .double(raw.isFinite ? raw : defaultValue)
            },
            writer: { value, defaults, _ in
                guard case .double(let number) = value else { return false }
                defaults.set(number, forKey: key)
                return true
            },
            resetter: { defaults, _ in
                defaults.removeObject(forKey: key)
            }
        )
    }

    private static func globalString(
        key: String,
        category: DebugSettingCategory,
        defaultValue: String,
        description: String
    ) -> DebugSettingDefinition {
        DebugSettingDefinition(
            key: key,
            scope: .global,
            category: category,
            valueType: .string,
            defaultValue: .string(defaultValue),
            description: description,
            reader: { defaults, _ in
                guard let stored = defaults.string(forKey: key) else {
                    return .string(defaultValue)
                }
                return .string(stored)
            },
            writer: { value, defaults, _ in
                guard case .string(let text) = value else { return false }
                defaults.set(text, forKey: key)
                return true
            },
            resetter: { defaults, _ in
                defaults.removeObject(forKey: key)
            }
        )
    }

    // MARK: - Per-Account JSON Helpers

    private static func graphicsSetting(
        key: String,
        category: DebugSettingCategory,
        valueType: DebugSettingValueType,
        defaultValue: DebugSettingValue,
        description: String,
        extract: @escaping @Sendable (GraphicsRenderPreferences) -> DebugSettingValue,
        apply: @escaping @Sendable (inout GraphicsRenderPreferences, DebugSettingValue) -> Bool
    ) -> DebugSettingDefinition {
        DebugSettingDefinition(
            key: key,
            scope: .perAccount,
            category: category,
            valueType: valueType,
            defaultValue: defaultValue,
            description: description,
            storageDomain: GraphicsRenderPreferences.prefsDomain,
            reader: { defaults, account in
                guard let account else { return defaultValue }
                let prefs = GraphicsRenderPreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return extract(prefs)
            },
            writer: { value, defaults, account in
                guard let account else { return false }
                var prefs = GraphicsRenderPreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                guard apply(&prefs, value) else { return false }
                prefs.save(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return true
            },
            resetter: { defaults, account in
                guard let account else { return }
                var prefs = GraphicsRenderPreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                _ = apply(&prefs, defaultValue)
                prefs.save(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
            }
        )
    }

    // MARK: - Curated Global Settings

    private static let globalSettings: [DebugSettingDefinition] = [
        globalBool(
            key: RenderStatsHudPolicy.defaultsKey,
            category: .hud,
            defaultValue: RenderStatsHudPolicy.defaultShowRenderStats,
            description: "Show the compact render stats strip over the 3D world viewport."
        ),
        globalBool(
            key: RenderStatsHudPolicy.performanceMonitorDefaultsKey,
            category: .hud,
            defaultValue: RenderStatsHudPolicy.defaultPerformanceMonitorEnabled,
            description: "Enable the full Performance Monitor HUD overlay with live frame and region telemetry."
        ),
        globalBool(
            key: "linkpoint.world.hideWornHuds",
            category: .hud,
            defaultValue: false,
            description: "Hide worn in-world HUD attachments without detaching them."
        ),
        globalDouble(
            key: HudOverlayLayoutPolicy.scaleKey,
            category: .hud,
            min: HudOverlayLayoutSettings.minGlobalScale,
            max: HudOverlayLayoutSettings.maxGlobalScale,
            step: 0.05,
            defaultValue: HudOverlayLayoutSettings.defaultGlobalScale,
            description: "Global scale multiplier applied to worn HUD attachments."
        ),
        globalDouble(
            key: HudOverlayLayoutPolicy.horizontalPaddingKey,
            category: .hud,
            min: 0.0,
            max: HudOverlayLayoutSettings.maxPadding,
            step: 0.02,
            defaultValue: HudOverlayLayoutSettings.defaultPadding,
            description: "Horizontal inset fraction applied to the HUD attachment safe zone."
        ),
        globalDouble(
            key: HudOverlayLayoutPolicy.topPaddingKey,
            category: .hud,
            min: 0.0,
            max: HudOverlayLayoutSettings.maxPadding,
            step: 0.02,
            defaultValue: HudOverlayLayoutSettings.defaultPadding,
            description: "Top edge inset fraction applied to the HUD attachment safe zone."
        ),
        globalDouble(
            key: HudOverlayLayoutPolicy.bottomPaddingKey,
            category: .hud,
            min: 0.0,
            max: HudOverlayLayoutSettings.maxPadding,
            step: 0.02,
            defaultValue: HudOverlayLayoutSettings.defaultPadding,
            description: "Bottom edge inset fraction applied to the HUD attachment safe zone."
        ),
        globalBool(
            key: HudClusterVisibilityPolicy.topEssentialsBarKey,
            category: .hud,
            defaultValue: true,
            description: "Display the top essentials bar on the 3D world viewport."
        ),
        globalBool(
            key: HudClusterVisibilityPolicy.movementPadKey,
            category: .hud,
            defaultValue: true,
            description: "Display the on-screen movement joystick cluster in the 3D world viewport."
        ),
        globalBool(
            key: HudClusterVisibilityPolicy.actionClusterKey,
            category: .hud,
            defaultValue: true,
            description: "Display the quick action button cluster in the 3D world viewport."
        ),
        globalBool(
            key: HudClusterVisibilityPolicy.bottomChatBarKey,
            category: .hud,
            defaultValue: true,
            description: "Display the bottom local chat input bar in the 3D world viewport."
        ),
        globalBool(
            key: HudClusterVisibilityPolicy.miniMapKey,
            category: .hud,
            defaultValue: true,
            description: "Show the floating minimap widget in the 3D world viewport."
        ),
        globalBool(
            key: HudClusterVisibilityPolicy.lagMeterKey,
            category: .hud,
            defaultValue: true,
            description: "Show the client/network/server lag meter badge in the 3D world viewport."
        ),
        globalBool(
            key: "always_show_friends",
            category: .rendering,
            defaultValue: false,
            description: "Render friends in full detail even when their avatar complexity exceeds the ARC limit."
        ),
        globalBool(
            key: GyroCameraPreferences.enabledKey,
            category: .cameraAndInput,
            defaultValue: false,
            description: "Enable handheld gyroscope camera look while viewing the 3D world."
        ),
        globalDouble(
            key: GyroCameraPreferences.sensitivityKey,
            category: .cameraAndInput,
            min: GyroCameraPolicy.minSensitivity,
            max: GyroCameraPolicy.maxSensitivity,
            step: 0.1,
            defaultValue: GyroCameraPolicy.defaultSensitivity,
            description: "Sensitivity multiplier for handheld gyroscope camera look."
        ),
        globalBool(
            key: "gestures_enabled",
            category: .cameraAndInput,
            defaultValue: true,
            description: "Allow active avatar gestures to trigger from chat commands and shortcuts."
        ),
        globalBool(
            key: PictureInPicturePolicy.settingKey,
            category: .workspace,
            defaultValue: PictureInPicturePolicy.settingDefaultEnabled,
            description: "Keep the 3D world viewport visible in Picture-in-Picture when backgrounded."
        ),
        globalBool(
            key: "desktop_floaters_enabled",
            category: .workspace,
            defaultValue: false,
            description: "Enable desktop-style floating docked workspace panels on supported layouts."
        ),
        globalBool(
            key: "privacy_shield_manual_enabled",
            category: .privacyAndSafety,
            defaultValue: false,
            description: "Manually obscure sensitive chat and account details with the privacy shield."
        ),
        globalString(
            key: "linkpoint.gridKey",
            category: .workspace,
            defaultValue: "agni",
            description: "Default grid identifier selected on login (for example, agni or aditi)."
        ),
    ]

    // MARK: - Curated Per-Account Settings (`graphicsRender`)

    private static let graphicsPerAccountSettings: [DebugSettingDefinition] = [
        graphicsSetting(
            key: "draw_distance_meters",
            category: .rendering,
            valueType: .double(
                min: Double(WorldRenderOptimization.minDrawDistanceMeters),
                max: Double(WorldRenderOptimization.maxDrawDistanceMeters),
                step: 16
            ),
            defaultValue: .double(Double(GraphicsRenderPreferences.default.drawDistanceMeters)),
            description: "3D viewport draw distance in meters (32–512 m).",
            extract: { .double(Double($0.drawDistanceMeters)) },
            apply: { prefs, value in
                guard case .double(let meters) = value else { return false }
                prefs.drawDistanceMeters = Float(meters)
                return true
            }
        ),
        graphicsSetting(
            key: "max_drawn_objects",
            category: .rendering,
            valueType: .int(
                min: WorldRenderOptimization.minDrawnObjects,
                max: WorldRenderOptimization.maxDrawnObjects,
                step: 100
            ),
            defaultValue: .int(GraphicsRenderPreferences.default.maxDrawnObjects),
            description: "Maximum number of prims and mesh objects drawn in a single 3D frame.",
            extract: { .int($0.maxDrawnObjects) },
            apply: { prefs, value in
                guard case .int(let count) = value else { return false }
                prefs.maxDrawnObjects = count
                return true
            }
        ),
        graphicsSetting(
            key: "mesh_lod_factor",
            category: .rendering,
            valueType: .double(
                min: Double(WorldRenderOptimization.minLodFactor),
                max: Double(WorldRenderOptimization.maxLodFactor),
                step: 0.25
            ),
            defaultValue: .double(Double(GraphicsRenderPreferences.default.lodFactor)),
            description: "Mesh level-of-detail bias factor (RenderVolumeLODFactor, 0.5x–4.0x).",
            extract: { .double(Double($0.lodFactor)) },
            apply: { prefs, value in
                guard case .double(let factor) = value else { return false }
                prefs.lodFactor = Float(factor)
                return true
            }
        ),
        graphicsSetting(
            key: "dynamic_resolution_enabled",
            category: .rendering,
            valueType: .bool,
            defaultValue: .bool(GraphicsRenderPreferences.default.dynamicResolutionEnabled),
            description: "Scale 3D render resolution dynamically based on GPU frame timing.",
            extract: { .bool($0.dynamicResolutionEnabled) },
            apply: { prefs, value in
                guard case .bool(let flag) = value else { return false }
                prefs.dynamicResolutionEnabled = flag
                return true
            }
        ),
        graphicsSetting(
            key: "battery_saver_enabled",
            category: .rendering,
            valueType: .bool,
            defaultValue: .bool(GraphicsRenderPreferences.default.batterySaverEnabled),
            description: "Cap frame rate to 30 FPS and lower render scale to extend battery life.",
            extract: { .bool($0.batterySaverEnabled) },
            apply: { prefs, value in
                guard case .bool(let flag) = value else { return false }
                prefs.batterySaverEnabled = flag
                return true
            }
        ),
        graphicsSetting(
            key: "adaptive_quality_enabled",
            category: .rendering,
            valueType: .bool,
            defaultValue: .bool(GraphicsRenderPreferences.default.adaptiveQualityEnabled),
            description: "Automatically step graphics preset down under sustained low FPS and recover when headroom returns.",
            extract: { .bool($0.adaptiveQualityEnabled) },
            apply: { prefs, value in
                guard case .bool(let flag) = value else { return false }
                prefs.adaptiveQualityEnabled = flag
                return true
            }
        ),
        graphicsSetting(
            key: "vsync_mode",
            category: .rendering,
            valueType: .choice(
                VSyncMode.allCases.map { DebugSettingChoice(value: $0.key, label: $0.label) }
            ),
            defaultValue: .choice(GraphicsRenderPreferences.default.vsyncModeKey),
            description: "Frame pacing and V-Sync policy (adaptive, strict, or low_latency).",
            extract: { .choice($0.vsyncMode.key) },
            apply: { prefs, value in
                guard case .choice(let key) = value else { return false }
                prefs.vsyncModeKey = key
                return true
            }
        ),
        graphicsSetting(
            key: "render_engine_backend",
            category: .rendering,
            valueType: .choice(
                RenderBackend.allCases.map { DebugSettingChoice(value: $0.key, label: $0.label) }
            ),
            defaultValue: .choice(GraphicsRenderPreferences.default.renderBackendKey),
            description: "Active 3D rendering backend selection.",
            extract: { .choice(RenderBackend.byKey($0.renderBackendKey).key) },
            apply: { prefs, value in
                guard case .choice(let key) = value else { return false }
                prefs.renderBackendKey = key
                return true
            }
        ),
        graphicsSetting(
            key: "ssao_quality",
            category: .rendering,
            valueType: .choice(
                SsaoQuality.allCases.map { DebugSettingChoice(value: $0.key, label: $0.label) }
            ),
            defaultValue: .choice(GraphicsRenderPreferences.default.ssaoQuality.key),
            description: "Screen-space ambient occlusion quality tier (off, low, medium, high).",
            extract: { .choice($0.ssaoQuality.key) },
            apply: { prefs, value in
                guard case .choice(let key) = value else { return false }
                prefs.ssaoQualityKey = key
                return true
            }
        ),
        graphicsSetting(
            key: "anti_aliasing_mode",
            category: .rendering,
            valueType: .choice(
                AntiAliasingMode.allCases.map { DebugSettingChoice(value: $0.key, label: $0.label) }
            ),
            defaultValue: .choice(GraphicsRenderPreferences.default.antiAliasingMode.key),
            description: "Post-process and multisample anti-aliasing mode (none, fxaa, taa, msaa_4x).",
            extract: { .choice($0.antiAliasingMode.key) },
            apply: { prefs, value in
                guard case .choice(let key) = value else { return false }
                prefs.antiAliasingModeKey = key
                return true
            }
        ),
        graphicsSetting(
            key: "ssr_enabled",
            category: .rendering,
            valueType: .bool,
            defaultValue: .bool(GraphicsRenderPreferences.default.resolvedSsrEnabled),
            description: "Enable screen-space reflections on glossy PBR and water surfaces.",
            extract: { .bool($0.resolvedSsrEnabled) },
            apply: { prefs, value in
                guard case .bool(let flag) = value else { return false }
                prefs.ssrEnabled = flag
                return true
            }
        ),
        graphicsSetting(
            key: "predictive_texture_preloading",
            category: .cacheAndStreaming,
            valueType: .bool,
            defaultValue: .bool(GraphicsRenderPreferences.default.predictiveTexturePreloading),
            description: "Preload frustum texture mipmaps ahead of camera movement.",
            extract: { .bool($0.predictiveTexturePreloading) },
            apply: { prefs, value in
                guard case .bool(let flag) = value else { return false }
                prefs.predictiveTexturePreloading = flag
                return true
            }
        ),
        graphicsSetting(
            key: "haptic_feedback_enabled",
            category: .cameraAndInput,
            valueType: .bool,
            defaultValue: .bool(GraphicsRenderPreferences.default.hapticFeedbackEnabled),
            description: "Enable tactile haptic feedback across world controls and UI interactions.",
            extract: { .bool($0.hapticFeedbackEnabled) },
            apply: { prefs, value in
                guard case .bool(let flag) = value else { return false }
                prefs.hapticFeedbackEnabled = flag
                return true
            }
        ),
        graphicsSetting(
            key: "aurora_god_rays_enabled",
            category: .rendering,
            valueType: .bool,
            defaultValue: .bool(GraphicsRenderPreferences.default.auroraGodRaysEnabled),
            description: "Enable sun and moon radial atmospheric god rays.",
            extract: { .bool($0.auroraGodRaysEnabled) },
            apply: { prefs, value in
                guard case .bool(let flag) = value else { return false }
                prefs.auroraGodRaysEnabled = flag
                return true
            }
        ),
        graphicsSetting(
            key: "aurora_god_rays_intensity",
            category: .rendering,
            valueType: .double(min: 0.0, max: 1.0, step: 0.05),
            defaultValue: .double(Double(GraphicsRenderPreferences.default.auroraGodRaysIntensity)),
            description: "Intensity multiplier for crepuscular god rays (0.0–1.0).",
            extract: { .double(Double($0.auroraGodRaysIntensity)) },
            apply: { prefs, value in
                guard case .double(let intensity) = value else { return false }
                prefs.auroraGodRaysIntensity = Float(intensity)
                return true
            }
        ),
        graphicsSetting(
            key: "aurora_bloom_strength",
            category: .rendering,
            valueType: .double(min: 0.0, max: 1.5, step: 0.05),
            defaultValue: .double(Double(GraphicsRenderPreferences.default.auroraBloomStrength)),
            description: "Bloom glow strength multiplier when glow is enabled (0.0–1.5).",
            extract: { .double(Double($0.auroraBloomStrength)) },
            apply: { prefs, value in
                guard case .double(let strength) = value else { return false }
                prefs.auroraBloomStrength = Float(strength)
                return true
            }
        ),
    ]

    // MARK: - Curated Per-Account Settings (`lod`, `cache`)

    private static let lodAndCachePerAccountSettings: [DebugSettingDefinition] = [
        DebugSettingDefinition(
            key: "show_lod_debug",
            scope: .perAccount,
            category: .hud,
            valueType: .bool,
            defaultValue: .bool(LodPreferences.default.showLodDebug),
            description: "Show the mesh LOD debug histogram and selected-object readout overlay.",
            storageDomain: LodPreferences.prefsDomain,
            reader: { defaults, account in
                guard let account else { return .bool(LodPreferences.default.showLodDebug) }
                let prefs = LodPreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return .bool(prefs.showLodDebug)
            },
            writer: { value, defaults, account in
                guard let account, case .bool(let flag) = value else { return false }
                var prefs = LodPreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                prefs.showLodDebug = flag
                prefs.save(gridKey: account.gridKey, name: account.accountName, defaults: defaults)
                return true
            },
            resetter: { defaults, account in
                guard let account else { return }
                var prefs = LodPreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                prefs.showLodDebug = LodPreferences.default.showLodDebug
                prefs.save(gridKey: account.gridKey, name: account.accountName, defaults: defaults)
            }
        ),
        DebugSettingDefinition(
            key: "cache_enabled",
            scope: .perAccount,
            category: .cacheAndStreaming,
            valueType: .bool,
            defaultValue: .bool(CachePreferences.default.isEnabled),
            description: "Enable on-disk asset caching for textures, meshes, and sounds.",
            storageDomain: CachePreferences.prefsDomain,
            reader: { defaults, account in
                guard let account else { return .bool(CachePreferences.default.isEnabled) }
                let prefs = CachePreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return .bool(prefs.isEnabled)
            },
            writer: { value, defaults, account in
                guard let account, case .bool(let flag) = value else { return false }
                var prefs = CachePreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                prefs.isEnabled = flag
                prefs.save(gridKey: account.gridKey, name: account.accountName, defaults: defaults)
                return true
            },
            resetter: { defaults, account in
                guard let account else { return }
                var prefs = CachePreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                prefs.isEnabled = CachePreferences.default.isEnabled
                prefs.save(gridKey: account.gridKey, name: account.accountName, defaults: defaults)
            }
        ),
        DebugSettingDefinition(
            key: "cache_total_limit_mb",
            scope: .perAccount,
            category: .cacheAndStreaming,
            valueType: .int(
                min: AssetCacheManager.minTotalCacheMb,
                max: AssetCacheManager.maxTotalCacheMb,
                step: 256
            ),
            defaultValue: .int(CachePreferences.default.totalLimitMb),
            description: "Maximum on-disk asset cache size in MiB for this account.",
            storageDomain: CachePreferences.prefsDomain,
            reader: { defaults, account in
                guard let account else { return .int(CachePreferences.default.totalLimitMb) }
                let prefs = CachePreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return .int(prefs.totalLimitMb)
            },
            writer: { value, defaults, account in
                guard let account, case .int(let limitMb) = value else { return false }
                var prefs = CachePreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                prefs.totalLimitMb = limitMb
                prefs.save(gridKey: account.gridKey, name: account.accountName, defaults: defaults)
                return true
            },
            resetter: { defaults, account in
                guard let account else { return }
                var prefs = CachePreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                prefs.totalLimitMb = CachePreferences.default.totalLimitMb
                prefs.save(gridKey: account.gridKey, name: account.accountName, defaults: defaults)
            }
        ),
    ]

    // MARK: - Curated Per-Account Settings (`login.destination_privacy`, `linden_spend_guardrails_v1`)

    private static let privacyAndSpendPerAccountSettings: [DebugSettingDefinition] = [
        DebugSettingDefinition(
            key: "login_show_destinations",
            scope: .perAccount,
            category: .privacyAndSafety,
            valueType: .bool,
            defaultValue: .bool(LoginDestinationPrivacyPreferences.default.showDestinationsAtLogin),
            description: "Show saved favorite landmarks and recent regions in the login Start at menu.",
            storageDomain: LoginDestinationPrivacyPreferences.prefsDomain,
            reader: { defaults, account in
                guard let account else {
                    return .bool(LoginDestinationPrivacyPreferences.default.showDestinationsAtLogin)
                }
                let prefs = LoginDestinationPrivacyPreferences.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return .bool(prefs.showDestinationsAtLogin)
            },
            writer: { value, defaults, account in
                guard let account, case .bool(let flag) = value else { return false }
                let prefs = LoginDestinationPrivacyPreferences(showDestinationsAtLogin: flag)
                prefs.save(gridKey: account.gridKey, name: account.accountName, defaults: defaults)
                return true
            },
            resetter: { defaults, account in
                guard let account else { return }
                LoginDestinationPrivacyPreferences.default.save(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
            }
        ),
        DebugSettingDefinition(
            key: "spend_guardrail_mode",
            scope: .perAccount,
            category: .privacyAndSafety,
            valueType: .choice([
                DebugSettingChoice(value: SpendGuardrailMode.softWarning.wireName, label: "Soft warning"),
                DebugSettingChoice(value: SpendGuardrailMode.hardBlock.wireName, label: "Hard block"),
            ]),
            defaultValue: .choice(SpendGuardrailMode.softWarning.wireName),
            description: "Enforcement mode when a proposed L$ payment exceeds a configured spend guardrail.",
            storageDomain: LindenSpendGuardrailStore.prefsDomain,
            reader: { defaults, account in
                guard let account else { return .choice(SpendGuardrailMode.softWarning.wireName) }
                let config = LindenSpendGuardrailStore.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return .choice(config.mode.wireName)
            },
            writer: { value, defaults, account in
                guard let account, case .choice(let wire) = value else { return false }
                var config = LindenSpendGuardrailStore.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                config.mode = SpendGuardrailMode.fromWireName(wire)
                LindenSpendGuardrailStore.save(
                    config,
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return true
            },
            resetter: { defaults, account in
                guard let account else { return }
                var config = LindenSpendGuardrailStore.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                config.mode = .softWarning
                LindenSpendGuardrailStore.save(
                    config,
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
            }
        ),
        DebugSettingDefinition(
            key: "spend_guardrail_daily_cap",
            scope: .perAccount,
            category: .privacyAndSafety,
            valueType: .int(min: 0, max: LindenSpendGuardrailConfig.maxLindenLimit, step: 100),
            defaultValue: .int(0),
            description: "Per-account daily L$ spend cap (0 disables the daily cap).",
            storageDomain: LindenSpendGuardrailStore.prefsDomain,
            reader: { defaults, account in
                guard let account else { return .int(0) }
                let config = LindenSpendGuardrailStore.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return .int(config.dailyCapLinden)
            },
            writer: { value, defaults, account in
                guard let account, case .int(let cap) = value else { return false }
                var config = LindenSpendGuardrailStore.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                config.dailyCapLinden = cap
                LindenSpendGuardrailStore.save(
                    config,
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return true
            },
            resetter: { defaults, account in
                guard let account else { return }
                var config = LindenSpendGuardrailStore.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                config.dailyCapLinden = 0
                LindenSpendGuardrailStore.save(
                    config,
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
            }
        ),
        DebugSettingDefinition(
            key: "spend_guardrail_duplicate_window_s",
            scope: .perAccount,
            category: .privacyAndSafety,
            valueType: .int(min: 0, max: LindenSpendGuardrailConfig.maxDuplicateWindowSeconds, step: 10),
            defaultValue: .int(LindenSpendGuardrailConfig.defaultDuplicateWindowSeconds),
            description: "Duplicate L$ payment warning window in seconds (0 disables duplicate detection).",
            storageDomain: LindenSpendGuardrailStore.prefsDomain,
            reader: { defaults, account in
                guard let account else {
                    return .int(LindenSpendGuardrailConfig.defaultDuplicateWindowSeconds)
                }
                let config = LindenSpendGuardrailStore.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return .int(config.duplicateWindowSeconds)
            },
            writer: { value, defaults, account in
                guard let account, case .int(let seconds) = value else { return false }
                var config = LindenSpendGuardrailStore.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                config.duplicateWindowSeconds = seconds
                LindenSpendGuardrailStore.save(
                    config,
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                return true
            },
            resetter: { defaults, account in
                guard let account else { return }
                var config = LindenSpendGuardrailStore.load(
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
                config.duplicateWindowSeconds = LindenSpendGuardrailConfig.defaultDuplicateWindowSeconds
                LindenSpendGuardrailStore.save(
                    config,
                    gridKey: account.gridKey,
                    name: account.accountName,
                    defaults: defaults
                )
            }
        ),
    ]
}

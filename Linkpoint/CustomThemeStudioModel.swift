// Linkpoint for iOS — Custom Theme Studio pure-Swift engine.
//
// Pure-Swift implementation of the upstream `linkpoint-design` v1 custom theme
// schema (`themeValidator.js`, `customTheme.js`), 27-pair WCAG AA (4.5:1)
// contrast auditor, unpadded base64url share-link encoder/decoder, and
// `PaletteDef` override merger. Included in `LinkpointCore` so `swift test`
// verifies every rule cross-platform without UIKit or a simulator.

#if canImport(CoreFoundation)
    import CoreFoundation
#endif
import Foundation

/// Editable custom theme token definition matching upstream
/// `EDITABLE_THEME_TOKENS` in `linkpoint-design/docs/react/src/theme/customTheme.js`.
struct EditableThemeToken: Equatable, Hashable, Identifiable, Sendable {
    let key: String
    let label: String
    let optional: Bool

    var id: String { key }

    init(key: String, label: String, optional: Bool = false) {
        self.key = key
        self.label = label
        self.optional = optional
    }
}

/// Audited foreground/background pair matching upstream
/// `CUSTOM_THEME_CONTRAST_PAIRS`.
struct ThemeContrastPair: Equatable, Hashable, Identifiable, Sendable {
    let label: String
    let foregroundKey: String
    let backgroundKey: String

    var id: String { "\(foregroundKey)_on_\(backgroundKey)" }
}

/// Live contrast warning emitted when a raw token pair falls below WCAG AA (4.5:1).
struct ThemeContrastWarning: Equatable, Hashable, Identifiable, Sendable {
    let label: String
    let foregroundKey: String
    let backgroundKey: String
    let ratio: Double

    var id: String { "\(foregroundKey)_on_\(backgroundKey)" }

    /// Formatted ratio string (e.g. "2.4:1").
    var formattedRatio: String {
        String(format: "%.1f:1", locale: Locale(identifier: "en_US_POSIX"), ratio)
    }
}

/// Version 1 custom theme payload compatible with upstream `linkpoint-design`
/// and `Linkpoint-Android`.
struct CustomTheme: Equatable, Hashable, Sendable {
    var version: Int
    var active: Bool
    var name: String
    var colors: [String: String]

    init(
        version: Int = CustomThemeCodec.schemaVersion,
        active: Bool = true,
        name: String = CustomThemeCodec.defaultThemeName,
        colors: [String: String] = [:]
    ) {
        self.version = version
        self.active = active
        self.name = name
        self.colors = colors
    }
}

/// Hoisted draft and dirty-state tracker for Custom Theme Studio so tab
/// switches inside `AppearanceView` preserve unsaved color/name edits and
/// sheet dismissal can prompt before discarding unsaved changes.
struct CustomThemeDraftState: Equatable, Sendable {
    var draftTheme: CustomTheme = CustomTheme()
    var baselineTheme: CustomTheme = CustomTheme()
    var initializedPaletteKey: String?
    var hasUnsavedEdits: Bool = false

    /// Seeds the draft from persisted custom theme (if any) or the active
    /// palette when first initialized or when forced (for example after
    /// selecting a new preset palette).
    mutating func syncFromStore(
        palette: PaletteDef,
        persistedCustomTheme: CustomTheme?,
        force: Bool
    ) {
        guard force || initializedPaletteKey != palette.key else { return }
        initializedPaletteKey = palette.key
        let seed: CustomTheme
        if let saved = persistedCustomTheme {
            seed = saved
        } else {
            seed = CustomThemeCodec.themeFromPalette(
                palette,
                name: palette.name,
                active: false
            )
        }
        draftTheme = seed
        baselineTheme = seed
        hasUnsavedEdits = false
    }

    /// Applies an in-progress edit (color swatch or theme name) and updates
    /// dirty state relative to the persisted baseline.
    mutating func applyEdit(_ updated: CustomTheme) {
        draftTheme = updated
        hasUnsavedEdits = updated != baselineTheme
    }

    /// Records a saved or imported custom theme as the clean baseline.
    mutating func markSaved(_ saved: CustomTheme) {
        draftTheme = saved
        baselineTheme = saved
        hasUnsavedEdits = false
    }

    /// Resets the draft to the active base palette and clears dirty state.
    mutating func markReset(palette: PaletteDef) {
        let base = CustomThemeCodec.themeFromPalette(
            palette,
            name: palette.name,
            active: false
        )
        draftTheme = base
        baselineTheme = base
        initializedPaletteKey = palette.key
        hasUnsavedEdits = false
    }

    /// Reverts unsaved edits back to the last persisted baseline.
    mutating func discardUnsavedEdits() {
        draftTheme = baselineTheme
        hasUnsavedEdits = false
    }

    /// Reconciles external changes to `persistedCustomTheme` without
    /// clobbering active unsaved edits.
    mutating func reconcilePersistedChange(
        _ nextPersisted: CustomTheme?,
        palette: PaletteDef
    ) {
        guard !hasUnsavedEdits else { return }
        if let nextPersisted, nextPersisted != draftTheme {
            draftTheme = nextPersisted
            baselineTheme = nextPersisted
        } else if nextPersisted == nil && draftTheme.active {
            markReset(palette: palette)
        }
    }
}

/// Typed validation error produced by `CustomThemeCodec.validateThemeJson`.
enum ThemeValidationError: Error, Equatable, Hashable, Sendable {
    case emptyPayload
    case payloadTooLarge(actualKB: Int, maxKB: Int)
    case invalidJSONSyntax(detail: String)
    case nonObjectRoot(got: String)
    case unsupportedVersion(got: String)
    case missingColorsObject
    case missingRequiredToken(key: String, label: String)
    case nonStringTokenValue(key: String)
    case invalidHexColor(key: String, value: String)

    var message: String {
        switch self {
        case .emptyPayload:
            return "File is empty or invalid content."
        case let .payloadTooLarge(actualKB, maxKB):
            return "File size (\(actualKB)KB) exceeds the maximum limit of \(maxKB)KB."
        case let .invalidJSONSyntax(detail):
            return "Invalid JSON syntax: \(detail)"
        case let .nonObjectRoot(got):
            return "Theme JSON payload must be a JSON object, got \(got)."
        case let .unsupportedVersion(got):
            return "Unsupported theme version: \(got). Only version \(CustomThemeCodec.schemaVersion) is supported."
        case .missingColorsObject:
            return "Theme payload is missing a valid 'colors' object."
        case let .missingRequiredToken(key, label):
            return "Missing required color token \"\(key)\" (\(label))."
        case let .nonStringTokenValue(key):
            return "Color token \"\(key)\" must be a string."
        case let .invalidHexColor(key, value):
            return "Invalid hex color format for token \"\(key)\": \"\(value)\". Expected #RGB or #RRGGBB."
        }
    }
}

/// Diagnostic result returned by `CustomThemeCodec.validateThemeJson`.
struct ThemeValidationResult: Equatable, Sendable {
    let valid: Bool
    let errors: [String]
    let validationErrors: [ThemeValidationError]
    let theme: CustomTheme?

    static func failure(_ errors: [ThemeValidationError]) -> ThemeValidationResult {
        ThemeValidationResult(
            valid: false,
            errors: errors.map(\.message),
            validationErrors: errors,
            theme: nil
        )
    }

    static func success(_ theme: CustomTheme) -> ThemeValidationResult {
        ThemeValidationResult(
            valid: true,
            errors: [],
            validationErrors: [],
            theme: theme
        )
    }
}

/// Pure-Swift codec, validator, 18-pair WCAG AA contrast auditor, base64url
/// share-link encoder/decoder, and `PaletteDef` override merger.
enum CustomThemeCodec {
    static let schemaVersion: Int = 1
    static let maxThemeFileSize: Int = 500 * 1024 // 500 KB
    static let maxThemeNameLength: Int = 48
    static let defaultThemeName: String = "My Linkpoint theme"
    static let contrastAAMin: Double = ColorContrast.wcagAAText
    static let shareLinkPrefix: String = "https://linkpoint.app/?theme="

    static let optionalThemeTokens: Set<String> = [
        "onerr",
        "onok",
        "onwarn",
        "muted",
    ]

    static let editableThemeTokens: [EditableThemeToken] = [
        EditableThemeToken(key: "pri", label: "Primary"),
        EditableThemeToken(key: "sec", label: "Secondary"),
        EditableThemeToken(key: "sec2", label: "Accent"),
        EditableThemeToken(key: "bg", label: "Background"),
        EditableThemeToken(key: "surf", label: "Surface"),
        EditableThemeToken(key: "surf2", label: "Raised surface"),
        EditableThemeToken(key: "ink", label: "Text"),
        EditableThemeToken(key: "ink2", label: "Muted text"),
        EditableThemeToken(key: "ok", label: "Success"),
        EditableThemeToken(key: "warn", label: "Warning"),
        EditableThemeToken(key: "err", label: "Danger"),
        EditableThemeToken(key: "onerr", label: "Danger text", optional: true),
        EditableThemeToken(key: "onok", label: "Success text", optional: true),
        EditableThemeToken(key: "onwarn", label: "Warning text", optional: true),
        EditableThemeToken(key: "muted", label: "Timestamp text", optional: true),
    ]

    static let customThemeContrastPairs: [ThemeContrastPair] = [
        ThemeContrastPair(label: "Text on background", foregroundKey: "ink", backgroundKey: "bg"),
        ThemeContrastPair(label: "Text on surface", foregroundKey: "ink", backgroundKey: "surf"),
        ThemeContrastPair(label: "Text on raised surface", foregroundKey: "ink", backgroundKey: "surf2"),
        ThemeContrastPair(label: "Muted text on background", foregroundKey: "ink2", backgroundKey: "bg"),
        ThemeContrastPair(label: "Muted text on surface", foregroundKey: "ink2", backgroundKey: "surf"),
        ThemeContrastPair(label: "Muted text on raised surface", foregroundKey: "ink2", backgroundKey: "surf2"),
        ThemeContrastPair(label: "Timestamp text on background", foregroundKey: "muted", backgroundKey: "bg"),
        ThemeContrastPair(label: "Timestamp text on surface", foregroundKey: "muted", backgroundKey: "surf"),
        ThemeContrastPair(label: "Timestamp text on raised surface", foregroundKey: "muted", backgroundKey: "surf2"),
        ThemeContrastPair(label: "Primary on background", foregroundKey: "pri", backgroundKey: "bg"),
        ThemeContrastPair(label: "Primary on surface", foregroundKey: "pri", backgroundKey: "surf"),
        ThemeContrastPair(label: "Secondary on background", foregroundKey: "sec", backgroundKey: "bg"),
        ThemeContrastPair(label: "Secondary on surface", foregroundKey: "sec", backgroundKey: "surf"),
        ThemeContrastPair(label: "Accent on background", foregroundKey: "sec2", backgroundKey: "bg"),
        ThemeContrastPair(label: "Accent on surface", foregroundKey: "sec2", backgroundKey: "surf"),
        ThemeContrastPair(label: "Success on background", foregroundKey: "ok", backgroundKey: "bg"),
        ThemeContrastPair(label: "Success on surface", foregroundKey: "ok", backgroundKey: "surf"),
        ThemeContrastPair(label: "Success on raised surface", foregroundKey: "ok", backgroundKey: "surf2"),
        ThemeContrastPair(label: "Warning on background", foregroundKey: "warn", backgroundKey: "bg"),
        ThemeContrastPair(label: "Warning on surface", foregroundKey: "warn", backgroundKey: "surf"),
        ThemeContrastPair(label: "Warning on raised surface", foregroundKey: "warn", backgroundKey: "surf2"),
        ThemeContrastPair(label: "Danger on background", foregroundKey: "err", backgroundKey: "bg"),
        ThemeContrastPair(label: "Danger on surface", foregroundKey: "err", backgroundKey: "surf"),
        ThemeContrastPair(label: "Danger on raised surface", foregroundKey: "err", backgroundKey: "surf2"),
        ThemeContrastPair(label: "Success text on success", foregroundKey: "onok", backgroundKey: "ok"),
        ThemeContrastPair(label: "Warning text on warning", foregroundKey: "onwarn", backgroundKey: "warn"),
        ThemeContrastPair(label: "Danger text on danger", foregroundKey: "onerr", backgroundKey: "err"),
    ]

    // MARK: - Hex & Color Conversion

    /// Returns true when `hex` is a valid ASCII `#RGB` or `#RRGGBB` hex string.
    static func isValidHexColor(_ hex: String) -> Bool {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "#" else { return false }
        let digits = trimmed.dropFirst()
        guard digits.count == 3 || digits.count == 6 else { return false }
        return digits.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    /// Normalizes a 3-digit or 6-digit ASCII hex color (`#RGB` -> `#RRGGBB`, uppercase).
    static func normalizeHexColor(_ hex: String) -> String {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "#" else { return trimmed.uppercased() }
        let digits = Array(trimmed.dropFirst())
        if digits.count == 3 && digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) {
            let expanded = "#\(digits[0])\(digits[0])\(digits[1])\(digits[1])\(digits[2])\(digits[2])"
            return expanded.uppercased()
        }
        return trimmed.uppercased()
    }

    /// Parses `#RGB` or `#RRGGBB` into an opaque ARGB `UInt32` (`0xFFRRGGBB`), or nil if invalid.
    static func parseHexToARGB(_ hex: String) -> UInt32? {
        guard isValidHexColor(hex) else { return nil }
        let normalized = normalizeHexColor(hex)
        guard let rgb = UInt32(normalized.dropFirst(), radix: 16) else { return nil }
        return 0xFF00_0000 | (rgb & 0x00FF_FFFF)
    }

    /// Parses `#RGB` or `#RRGGBB` into a `LinkpointRGB`, or nil if invalid.
    static func parseHexToRGB(_ hex: String) -> LinkpointRGB? {
        parseHexToARGB(hex).map(LinkpointRGB.init(hex:))
    }

    /// Formats an opaque ARGB `UInt32` (`0xFFRRGGBB`) as uppercase `#RRGGBB`.
    static func argbToHex(_ argb: UInt32) -> String {
        String(format: "#%06X", locale: Locale(identifier: "en_US_POSIX"), argb & 0x00FF_FFFF)
    }

    /// Formats a `LinkpointRGB` as uppercase `#RRGGBB`.
    static func rgbToHex(_ color: LinkpointRGB) -> String {
        let r = Int((min(max(color.red, 0), 1) * 255.0).rounded())
        let g = Int((min(max(color.green, 0), 1) * 255.0).rounded())
        let b = Int((min(max(color.blue, 0), 1) * 255.0).rounded())
        let clampedR = min(max(r, 0), 255)
        let clampedG = min(max(g, 0), 255)
        let clampedB = min(max(b, 0), 255)
        return String(
            format: "#%02X%02X%02X",
            locale: Locale(identifier: "en_US_POSIX"),
            clampedR,
            clampedG,
            clampedB
        )
    }

    /// Trims and caps a custom theme name to `maxThemeNameLength` characters,
    /// falling back to `localizedDefaultName` when blank. The English
    /// `defaultThemeName` default keeps tests and previews stable; hosts
    /// pass the localized theme-studio placeholder so a blank name is
    /// saved and displayed in the user's language (Android ea79fa70).
    static func normalizeThemeName(
        _ raw: String?,
        localizedDefaultName: String = defaultThemeName
    ) -> String {
        let fallbackTrimmed = localizedDefaultName
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackCapped = String(
            fallbackTrimmed.prefix(maxThemeNameLength)
        )
        let fallback = fallbackCapped.isEmpty
            ? defaultThemeName : fallbackCapped
        guard let raw else { return fallback }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let capped = String(trimmed.prefix(maxThemeNameLength))
        return capped.isEmpty ? fallback : capped
    }

    // MARK: - JSON Validation & Serialization

    private static func isJSONBoolean(_ value: Any) -> Bool {
        #if canImport(CoreFoundation)
            if let number = value as? NSNumber {
                return CFGetTypeID(number) == CFBooleanGetTypeID()
            }
        #endif
        return value is Bool
    }

    /// Validates a version 1 theme JSON payload fail-closed, matching upstream
    /// `linkpoint-design` `validateThemeJson`.
    static func validateThemeJson(
        _ jsonInput: String?,
        maxBytes: Int = maxThemeFileSize,
        localizedDefaultName: String = defaultThemeName
    ) -> ThemeValidationResult {
        guard let jsonInput, !jsonInput.isEmpty else {
            return .failure([.emptyPayload])
        }

        let utf8Data = Data(jsonInput.utf8)
        let byteLength = max(jsonInput.count, utf8Data.count)
        if byteLength > maxBytes {
            let sizeKB = Int((Double(byteLength) / 1024.0).rounded())
            let maxKB = Int((Double(maxBytes) / 1024.0).rounded())
            return .failure([.payloadTooLarge(actualKB: sizeKB, maxKB: maxKB)])
        }

        let parsedAny: Any
        do {
            parsedAny = try JSONSerialization.jsonObject(with: utf8Data, options: [.fragmentsAllowed])
        } catch {
            return .failure([.invalidJSONSyntax(detail: error.localizedDescription)])
        }

        guard let root = parsedAny as? [String: Any] else {
            let got: String
            if parsedAny is NSNull {
                got = "null"
            } else if parsedAny is [Any] {
                got = "Array"
            } else {
                got = String(describing: type(of: parsedAny))
            }
            return .failure([.nonObjectRoot(got: got)])
        }

        var errors: [ThemeValidationError] = []

        if let versionVal = root["version"] {
            let isVersionOne: Bool
            if isJSONBoolean(versionVal) || versionVal is NSNull {
                isVersionOne = false
            } else if let intVal = versionVal as? Int {
                isVersionOne = intVal == schemaVersion
            } else if let doubleVal = versionVal as? Double {
                isVersionOne = doubleVal == Double(schemaVersion)
            } else {
                isVersionOne = false
            }
            if !isVersionOne {
                let got = (versionVal is NSNull) ? "null" : String(describing: versionVal)
                errors.append(.unsupportedVersion(got: got))
            }
        }

        guard let colorsObj = root["colors"] as? [String: Any] else {
            errors.append(.missingColorsObject)
            return .failure(errors)
        }

        for token in editableThemeTokens {
            guard let rawVal = colorsObj[token.key], !(rawVal is NSNull) else {
                if !token.optional {
                    errors.append(.missingRequiredToken(key: token.key, label: token.label))
                }
                continue
            }
            guard let strVal = rawVal as? String else {
                errors.append(.nonStringTokenValue(key: token.key))
                continue
            }
            if !isValidHexColor(strVal) {
                errors.append(.invalidHexColor(key: token.key, value: strVal))
            }
        }

        if !errors.isEmpty {
            return .failure(errors)
        }

        var normalizedColors: [String: String] = [:]
        normalizedColors.reserveCapacity(editableThemeTokens.count)
        for token in editableThemeTokens {
            if let strVal = colorsObj[token.key] as? String {
                normalizedColors[token.key] = normalizeHexColor(strVal)
            }
        }

        let rawName: String?
        if let nameVal = root["name"], !(nameVal is NSNull) {
            rawName = (nameVal as? String) ?? String(describing: nameVal)
        } else {
            rawName = nil
        }
        let themeName = normalizeThemeName(
            rawName, localizedDefaultName: localizedDefaultName
        )

        return .success(
            CustomTheme(
                version: schemaVersion,
                active: true,
                name: themeName,
                colors: normalizedColors
            )
        )
    }

    /// Serializes `theme` into version 1 JSON compatible with upstream `validateThemeJson`.
    static func toJsonString(
        _ theme: CustomTheme,
        pretty: Bool = true,
        localizedDefaultName: String = defaultThemeName
    ) -> String {
        var colorsDict: [String: String] = [:]
        for token in editableThemeTokens {
            guard let hex = theme.colors[token.key], isValidHexColor(hex) else { continue }
            colorsDict[token.key] = normalizeHexColor(hex)
        }
        let payload: [String: Any] = [
            "version": schemaVersion,
            "active": theme.active,
            "name": normalizeThemeName(
                theme.name,
                localizedDefaultName: localizedDefaultName
            ),
            "colors": colorsDict,
        ]
        var options: JSONSerialization.WritingOptions = [.sortedKeys]
        if pretty {
            options.insert(.prettyPrinted)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: options),
              let string = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return string
    }

    /// Safely parses persisted v1 JSON, returning nil if absent or invalid.
    static func parsePersistedOrNull(
        _ rawJson: String?,
        localizedDefaultName: String = defaultThemeName
    ) -> CustomTheme? {
        guard let rawJson else { return nil }
        let trimmed = rawJson.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let result = validateThemeJson(
            trimmed, localizedDefaultName: localizedDefaultName
        )
        return result.valid ? result.theme : nil
    }

    // MARK: - Unpadded Base64url Share Codec

    /// Encodes `theme` as an unpadded base64url string matching upstream `encodeSharedTheme`.
    static func encodeSharedTheme(
        _ theme: CustomTheme,
        localizedDefaultName: String = defaultThemeName
    ) -> String {
        let compactJson = toJsonString(
            theme, pretty: false,
            localizedDefaultName: localizedDefaultName
        )
        let base64 = Data(compactJson.utf8).base64EncodedString()
        return base64
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Formats a shareable URL containing the unpadded base64url theme payload.
    static func encodeShareLink(
        _ theme: CustomTheme,
        localizedDefaultName: String = defaultThemeName
    ) -> String {
        "\(shareLinkPrefix)\(encodeSharedTheme(theme, localizedDefaultName: localizedDefaultName))"
    }

    /// Decodes a raw base64url payload or a share link (`?theme=...` / `#theme=...`)
    /// into a validated `CustomTheme`, or returns nil on any error.
    static func decodeSharedTheme(
        _ value: String?,
        localizedDefaultName: String = defaultThemeName
    ) -> CustomTheme? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let token = extractSharePayload(trimmed)
        guard !token.isEmpty else { return nil }

        // Reject characters outside the base64url alphabet (and optional '=' padding).
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_=")
        guard token.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }

        var base64 = token
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder == 1 {
            return nil
        } else if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }

        guard let data = Data(base64Encoded: base64),
              let json = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        let result = validateThemeJson(
            json, localizedDefaultName: localizedDefaultName
        )
        return result.valid ? result.theme : nil
    }

    private static func extractSharePayload(_ input: String) -> String {
        if let components = URLComponents(string: input) {
            if let queryValue = components.queryItems?.first(where: { $0.name == "theme" })?.value {
                return queryValue.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let fragment = components.fragment,
               let fragmentValue = extractThemeParameter(from: fragment) {
                return fragmentValue
            }
        }
        if let directValue = extractThemeParameter(from: input) {
            return directValue
        }
        return input
    }

    private static func extractThemeParameter(from parameterList: String) -> String? {
        let stripped = parameterList.hasPrefix("?") || parameterList.hasPrefix("#")
            ? String(parameterList.dropFirst())
            : parameterList
        for part in stripped.split(separator: "&", omittingEmptySubsequences: true) where part.hasPrefix("theme=") {
            return String(part.dropFirst("theme=".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    // MARK: - Palette Derivation, Auditing & Merging

    /// Resolves all 15 editable token `#RRGGBB` hex values from a base `PaletteDef`,
    /// deriving AA-compliant defaults for optional tokens (`onerr`, `onok`, `onwarn`,
    /// `muted`) when not explicitly stored in `palette.tokens`.
    static func fallbackColorsForPalette(_ palette: PaletteDef) -> [String: String] {
        let bg = palette.color("bg")
        let surf = palette.color("surf")
        let surf2 = palette.color("surf2")
        let ink = palette.color("ink")
        let ink2 = palette.color("ink2")
        let ok = palette.color("ok")
        let warn = palette.color("warn")
        let err = palette.color("err")

        let derivedOnErr = palette.optionalColor("onerr") ?? ColorContrast.bestOnColor(
            container: err,
            preferred: palette.light ? .white : bg,
            alternate: ink,
            minRatio: ColorContrast.wcagAAText
        )
        let derivedOnOk = palette.optionalColor("onok") ?? ColorContrast.bestOnColor(
            container: ok,
            preferred: bg,
            alternate: ink,
            minRatio: ColorContrast.wcagAAText
        )
        let derivedOnWarn = palette.optionalColor("onwarn") ?? ColorContrast.bestOnColor(
            container: warn,
            preferred: bg,
            alternate: ink,
            minRatio: ColorContrast.wcagAAText
        )
        let derivedMuted = palette.optionalColor("muted") ?? ColorContrast.ensureMinContrastAgainstAll(
            ColorContrast.blend(ink2, surf, fraction: 0.20),
            backgrounds: [bg, surf, surf2],
            minRatio: ColorContrast.wcagAAText
        )

        var result: [String: String] = [:]
        result.reserveCapacity(editableThemeTokens.count)
        for token in editableThemeTokens {
            switch token.key {
            case "onerr":
                result[token.key] = rgbToHex(derivedOnErr)
            case "onok":
                result[token.key] = rgbToHex(derivedOnOk)
            case "onwarn":
                result[token.key] = rgbToHex(derivedOnWarn)
            case "muted":
                result[token.key] = rgbToHex(derivedMuted)
            default:
                if let argb = palette.tokens[token.key] {
                    result[token.key] = argbToHex(argb)
                } else {
                    result[token.key] = rgbToHex(ink)
                }
            }
        }
        return result
    }

    /// Resolves fallback `#RRGGBB` hex values by merging `draftTheme` onto `base` whenever
    /// `draftTheme.colors` is non-empty, ensuring omitted optional tokens (`onerr`, `onok`,
    /// `onwarn`, `muted`) derive from the merged theme's colors and polarity.
    static func fallbackColors(
        for base: PaletteDef,
        draftTheme: CustomTheme
    ) -> [String: String] {
        guard !draftTheme.colors.isEmpty else {
            return fallbackColorsForPalette(base)
        }
        let activeDraft = CustomTheme(
            version: draftTheme.version,
            active: true,
            name: draftTheme.name,
            colors: draftTheme.colors
        )
        let merged = mergeWithPalette(base: base, customTheme: activeDraft)
        return fallbackColorsForPalette(merged)
    }

    /// Seeds a `CustomTheme` from a built-in `PaletteDef`.
    static func themeFromPalette(
        _ palette: PaletteDef,
        name: String? = nil,
        active: Bool = false
    ) -> CustomTheme {
        CustomTheme(
            version: schemaVersion,
            active: active,
            name: normalizeThemeName(name ?? palette.name),
            colors: fallbackColorsForPalette(palette)
        )
    }

    /// Audits raw token values across all 27 WCAG AA contrast pairs
    /// using `ColorContrast.contrastRatio`. Returns warnings for every pair below `minRatio`.
    static func auditCustomThemeContrast(
        colors: [String: String]?,
        fallbackColors: [String: String] = [:],
        minRatio: Double = contrastAAMin
    ) -> [ThemeContrastWarning] {
        guard let colors else { return [] }
        var warnings: [ThemeContrastWarning] = []
        for pair in customThemeContrastPairs {
            guard let fgHex = colors[pair.foregroundKey] ?? fallbackColors[pair.foregroundKey],
                  let bgHex = colors[pair.backgroundKey] ?? fallbackColors[pair.backgroundKey],
                  let fg = parseHexToRGB(fgHex),
                  let bg = parseHexToRGB(bgHex)
            else {
                continue
            }
            let ratio = ColorContrast.contrastRatio(fg, bg)
            if ratio < minRatio {
                warnings.append(
                    ThemeContrastWarning(
                        label: pair.label,
                        foregroundKey: pair.foregroundKey,
                        backgroundKey: pair.backgroundKey,
                        ratio: ratio
                    )
                )
            }
        }
        return warnings
    }

    /// Infers light polarity by comparing foreground `ink` luminance against
    /// `surf` and `bg` luminance, falling back to `fallbackLight` when
    /// ink/surface polarity is ambiguous or `ink` is unavailable
    /// (mirror of Android `inferLightPolarity`, 376c1e5f). A mid-tone
    /// background with dark text is a light theme even when the background
    /// luminance alone sits below the old fixed threshold.
    static func inferLightPolarity(
        bg: LinkpointRGB,
        surf: LinkpointRGB,
        ink: LinkpointRGB?,
        fallbackLight: Bool? = nil
    ) -> Bool {
        let bgLum = ColorContrast.relativeLuminance(bg)
        let surfLum = ColorContrast.relativeLuminance(surf)
        if let ink {
            let inkLum = ColorContrast.relativeLuminance(ink)
            if inkLum < surfLum && inkLum < bgLum { return true }
            if inkLum > surfLum && inkLum > bgLum { return false }
            if let fallbackLight { return fallbackLight }
            let surfaceMidLum = (bgLum + surfLum) / 2.0
            if inkLum != surfaceMidLum { return inkLum < surfaceMidLum }
        }
        return fallbackLight ?? (surfLum >= 0.5)
    }

    /// Merges active `customTheme` token overrides onto `base`.
    /// Light/dark polarity is inferred from the merged ink against the
    /// merged surfaces (`inferLightPolarity`), with `base.light` as the
    /// fallback for ambiguous or missing ink.
    static func mergeWithPalette(
        base: PaletteDef,
        customTheme: CustomTheme?
    ) -> PaletteDef {
        guard let customTheme, customTheme.active, !customTheme.colors.isEmpty else {
            return base
        }

        var mergedTokens = base.tokens
        for (key, hex) in customTheme.colors {
            guard let argb = parseHexToARGB(hex) else { continue }
            mergedTokens[key] = argb
        }

        let mergedBg = mergedTokens["bg"].map(LinkpointRGB.init(hex:))
            ?? LinkpointRGB(hex: base.tokens["bg"] ?? 0xFF000000)
        let mergedSurf = mergedTokens["surf"].map(LinkpointRGB.init(hex:)) ?? mergedBg
        let mergedInk = mergedTokens["ink"].map(LinkpointRGB.init(hex:))
        let effectiveLight = inferLightPolarity(
            bg: mergedBg,
            surf: mergedSurf,
            ink: mergedInk,
            fallbackLight: base.light
        )

        return PaletteDef(
            key: base.key,
            name: normalizeThemeName(customTheme.name),
            light: effectiveLight,
            note: base.note,
            tokens: mergedTokens
        )
    }

    /// Produces a safe filename slug for JSON export.
    static func exportFileName(for theme: CustomTheme) -> String {
        let normalized = normalizeThemeName(theme.name).lowercased()
        var slug = ""
        var lastWasDash = false
        for scalar in normalized.unicodeScalars {
            let isAlnum = (scalar.value >= 97 && scalar.value <= 122)
                || (scalar.value >= 48 && scalar.value <= 57)
            if isAlnum {
                slug.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash && !slug.isEmpty {
                slug.append("-")
                lastWasDash = true
            }
        }
        while slug.hasSuffix("-") {
            slug.removeLast()
        }
        let stem = slug.isEmpty ? "linkpoint-theme" : slug
        return "\(stem).linkpoint-theme.json"
    }
}

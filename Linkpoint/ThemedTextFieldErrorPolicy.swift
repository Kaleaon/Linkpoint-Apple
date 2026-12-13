// Linkpoint for iOS — ThemedTextField errorMessage semantics
// policy (mirror cycle 524).
//
// Swift translation of Android PR #359 "Add errorMessage to
// ThemedTextField and enforce error semantics", merge
// 0f22728e2e18968f51ffc98b3bbe05e2b630a98f (parents
// 1adc38c3ebf3a47c5223740012cf4d35113b436c +
// ed5033764d0f984c0a0815eb844c86f1c0acadc3, 13 files
// +272/-32), read exactly via PAT gh.py (GH_LIMIT=1000000);
// shipped Android v2.0.0.433. The stray NativeBufferPool
// nanoClock slice in the same merge is NOT part of this leg
// (queued separately, cycle 524 other legs).
//
// Android semantics mirrored: ThemedTextField gains
// errorMessage (default nil); effectiveIsError =
// isError || errorMessage non-blank; a non-blank message
// attaches accessibility error semantics
// (linkpointFieldError / SemanticsProperties.Error, both
// pre-existing) and, when the caller gave no supportingText,
// renders the message as a polite live-region supporting
// text; caller supportingText always wins over the default.
// 11 call sites in 7 files wired: bug-report endpoint,
// Build Studio legacy-texture / PBR base-material /
// PBR texture-slot UUIDs, cache limit, MCP URL x2, contact
// editor, RLVa trusted-owner UUID, display-name (server
// error preferred over validation error), custom stream
// URL. Cache-limit errors moved to localized strings
// settings_cache_limit_error_gb / _mb (0.25-100 GB /
// 256-102400 MB). A guardrail requires every validated
// (dynamic or true) isError call site to also carry
// errorMessage or the field-error modifier; literal
// isError=false sites are exempt.
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament on Metal, base iosArm64 /
// iosSimulatorArm64 XCFramework; touch-first single-window
// phone/tablet, safe areas owned by the shell (supporting
// text sits under the field inside the safe area), strict
// lifecycle (no announcement posts into a dismissed sheet).
// Error state is icon + text, never colour-only; Dynamic
// Type friendly; 44pt touch floor. UNVERIFIED-ON-APPLE
// (no Xcode; Appetize owed on landing).
//
// Defects in the origin not copied: (1) colour-only error —
// Android still allows isError=true with no message at
// runtime (guardrail is test-time only); here that state is
// an explicit missingErrorMessage flag and still shows the
// error icon, so the shell can assert/log it instead of
// silently painting red. (2) Regex source scanner — the
// guardrail here audits typed call-site descriptors, not
// source text, so strings/comments/nesting cannot fool it.
// (3) Double-announce — Android renders a polite live-region
// supporting text AND attaches SemanticsProperties.Error,
// so TalkBack can announce twice, and several sites keep
// their own polite supporting text on top; here exactly one
// polite announcement per distinct message (deduped against
// the previously announced message), while the field's
// accessibility error value remains for focus revisit.
// (4) English cache strings — Android kept the hardcoded
// English range hint; here the hint is a localized key
// like the two error keys, no English literal ships.
//
// Credited prior work, not duplicated: existing iOS themed
// controls / Localizable.xcstrings (no ThemedTextField
// errorMessage policy existed — grep found none). This is
// the pure decision surface the SwiftUI field binds to;
// live wiring is catch-up G-524-1.

import Foundation

public enum ThemedTextFieldErrorPolicy {
    // MARK: - Constants

    /// iOS touch floor for the field (points).
    public static let fieldMinHeightPt = 44.0
    /// Error affordance is icon + text, never colour-only.
    public static let errorIconSystemName =
        "exclamationmark.circle.fill"
    public static let errorIsColourOnly = false
    public static let supportingInsideSafeArea = true

    // Localized cache-limit keys (Android names verbatim so
    // the shells share one string table entry per message),
    // plus the range hint Android left as English literal.
    public static let cacheLimitErrorGbKey =
        "settings_cache_limit_error_gb"
    public static let cacheLimitErrorMbKey =
        "settings_cache_limit_error_mb"
    public static let cacheLimitRangeHintKey =
        "settings_cache_limit_range_hint"
    public static let cacheLimitMinGb = 0.25
    public static let cacheLimitMaxGb = 100.0
    public static let cacheLimitMinMb = 256
    public static let cacheLimitMaxMb = 102_400

    public static func cacheLimitErrorKey(inputInGb: Bool)
        -> String {
        inputInGb ? cacheLimitErrorGbKey : cacheLimitErrorMbKey
    }

    // MARK: - The 11 wired call sites (7 Android files)

    public enum FieldSite: String, CaseIterable, Equatable {
        case bugReportEndpoint
        case buildStudioLegacyTextureUuid
        case buildStudioPbrBaseMaterialUuid
        case buildStudioPbrTextureSlotUuid
        case cacheLimit
        case mcpUrlPrimary
        case mcpUrlSecondary
        case contactEditor
        case rlvaTrustedOwnerUuid
        case displayName
        case customStreamUrl
    }

    // MARK: - Message resolution helpers (site rules)

    /// Trimmed message, or nil when nil/blank (Android
    /// isNullOrBlank gate, applied once here).
    public static func normalizedMessage(_ message: String?)
        -> String? {
        guard let message else { return nil }
        let trimmed = message.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Display-name site: server error wins over validation.
    public static func preferredMessage(
        serverError: String?, validationError: String?
    ) -> String? {
        normalizedMessage(serverError)
            ?? normalizedMessage(validationError)
    }

    /// MCP sites: validation reason only while isError.
    public static func gatedMessage(
        reason: String?, isError: Bool
    ) -> String? {
        isError ? normalizedMessage(reason) : nil
    }

    // MARK: - Field decision

    public enum SupportingSource: Equatable {
        case none
        case caller
        case defaultError
    }

    public enum Announcement: Equatable {
        case none
        /// One polite VoiceOver post for this message.
        case politeOnce
    }

    public struct Decision: Equatable {
        /// isError || non-blank errorMessage.
        public let effectiveIsError: Bool
        /// Normalized message; nil hides error semantics.
        public let errorMessage: String?
        /// Accessibility error value for focus revisit.
        public let accessibilityErrorValue: String?
        public let supportingSource: SupportingSource
        /// Text for the default supporting slot, if any.
        public let defaultSupportingText: String?
        public let announcement: Announcement
        /// Icon shows whenever effectiveIsError, message
        /// or not — never colour-only.
        public let showsErrorIcon: Bool
        /// isError with no message: guardrail violation
        /// surfaced at runtime, not silently colour-only.
        public let missingErrorMessage: Bool
    }

    public static func decide(
        isError: Bool,
        errorMessage: String?,
        hasCallerSupportingText: Bool,
        previouslyAnnouncedMessage: String? = nil
    ) -> Decision {
        let message = normalizedMessage(errorMessage)
        let effective = isError || message != nil
        let source: SupportingSource =
            hasCallerSupportingText ? .caller
                : (message != nil ? .defaultError : .none)
        // Exactly one polite announcement per distinct
        // message; re-renders and caller supporting text
        // never re-announce (double-announce defect).
        let announce: Announcement =
            (message != nil
                && message != normalizedMessage(
                    previouslyAnnouncedMessage
                ))
            ? .politeOnce : .none
        return Decision(
            effectiveIsError: effective,
            errorMessage: message,
            accessibilityErrorValue: message,
            supportingSource: source,
            defaultSupportingText: source == .defaultError ? message : nil,
            announcement: announce,
            showsErrorIcon: effective,
            missingErrorMessage: effective && message == nil
        )
    }

    // MARK: - Guardrail (typed descriptors, no regex scan)

    public enum IsErrorArgument: Equatable {
        case absent
        case literalFalse
        case validated
    }

    public struct CallSite: Equatable {
        public let site: FieldSite
        public let isError: IsErrorArgument
        public let hasErrorMessage: Bool
        public let hasFieldErrorModifier: Bool

        public init(
            site: FieldSite,
            isError: IsErrorArgument,
            hasErrorMessage: Bool,
            hasFieldErrorModifier: Bool
        ) {
            self.site = site
            self.isError = isError
            self.hasErrorMessage = hasErrorMessage
            self.hasFieldErrorModifier = hasFieldErrorModifier
        }
    }

    /// Sites setting a validated isError without error
    /// semantics. Literal-false and absent are exempt
    /// (Android guardrail rule, typed).
    public static func guardrailViolations(
        _ sites: [CallSite]
    ) -> [FieldSite] {
        sites.filter {
            $0.isError == .validated
                && !$0.hasErrorMessage
                && !$0.hasFieldErrorModifier
        }.map(\.site)
    }
}

// Linkpoint for iOS — canonical password-redaction form
// (mirror cycle 451, STAGED behind s896; do not push).
//
// REALIGNMENT 2026-12-11: Android landed ffc5db73 harmonising
// MCP redaction to the house form password=[REDACTED]. That
// supersedes this staged leg's earlier "***" canonical (and
// the E-test "<redacted>" form). Canonical is now exactly
// "[REDACTED]"; both earlier spellings are legacy-only,
// recognised for detection/normalisation, never emitted.
// Historical evidence below is retained as superseded context.
//
// Evidence (PAT route, 2026-12-11): Android
// core/.../mcp/McpPolicyController.kt summarizeArguments at
// 5959400e1f409846bf418f3b11eb1c38b9743f84 AND at head
// c5f6d57bc7794e069a1eb58ea63ac13fbbfa57db (identical blob
// 4c437488af89e98a69d81c10f4e476225fdd103e) emits "***" for any
// key containing "password" or "token" (case-insensitive), so a
// shipped audit summary reads password=*** (three asterisks).
// The sub-chunk E test in the same commit
// (McpServerAndPolicyTest.kt line 436, blob
// 40270fa8893b8b24df3ba5143d2122e85b515f5e, also unchanged at
// head) asserts the summary contains "password=<redacted>" —
// that assertion cannot pass against the shipped producer.
// Staged cycle 445's policy and test already use "***";
// staged cycle 449 pins both forms as gap G-449-1. Canonical form is therefore the shipped-log
// form "***"; the <redacted> form is a stale test expectation,
// recognised here only so staged assertions / imported summaries
// can be detected and normalised, never emitted.
//
// iOS parameters only: this is a pure policy for an iOS audit
// surface (touch, single window, safe areas, Dynamic Type,
// strict background lifecycle — summaries are produced once,
// redacted at production, and never re-derived from secrets on
// foregrounding). No macOS shell code or settings copied.
// No Xcode here — Apple proof pending, UNVERIFIED-ON-APPLE.

public enum PasswordRedactionCanonicalPolicy {
    /// The one canonical redacted value: house form, Android
    /// ffc5db73. Exact spelling "[REDACTED]".
    public static let canonicalValue = "[REDACTED]"
    /// Stale E-test expectation. Never emit.
    public static let legacyTestValue = "<redacted>"
    /// Superseded staged-451/445 shipped-log form. Never emit.
    public static let supersededAsteriskValue = "***"
    public static let legacyValues = [legacyTestValue,
                                      supersededAsteriskValue]
    public static let emptySummary = "(no arguments)"
    public static let valueLimit = 48 // Android: v.toString().take(48)
    public static let summaryLimit = 160 // Android: .take(160)

    public static func isSensitiveKey(_ key: String) -> Bool {
        let lowered = key.lowercased()
        return lowered.contains("password") || lowered.contains("token")
    }

    /// Canonical "key=value" pair: sensitive keys always render
    /// the canonical value regardless of the supplied secret.
    public static func pair(key: String, renderedValue: String) -> String {
        let value = isSensitiveKey(key)
            ? canonicalValue
            : String(renderedValue.prefix(valueLimit))
        return "\(key)=\(value)"
    }

    /// iOS translation of Android summarizeArguments: empty ->
    /// "(no arguments)", else pairs joined ", ", whole summary
    /// truncated to 160 chars (recordAudit truncates again to
    /// the same bound, so 160 is the shipped ceiling).
    public static func summarize(
        _ args: [(key: String, renderedValue: String)]
    ) -> String {
        if args.isEmpty { return emptySummary }
        let joined = args.map { pair(key: $0.key, renderedValue: $0.renderedValue) }
            .joined(separator: ", ")
        return String(joined.prefix(summaryLimit))
    }

    /// True iff a summary uses the canonical form and carries no
    /// legacy test-form redaction.
    public static func isCanonical(_ summary: String) -> Bool {
        !legacyValues.contains { summary.contains("=\($0)") }
    }

    /// Detect the stale test form for a sensitive key, e.g. an
    /// imported summary or a staged assertion string.
    public static func containsLegacyTestForm(_ summary: String) -> Bool {
        legacyValues.contains { legacy in
            summary.contains("password=\(legacy)")
                || summary.contains("token=\(legacy)")
        }
    }

    /// Normalise an imported/legacy summary to canonical form.
    /// Only the exact sensitive-key legacy pairs are rewritten;
    /// all other text is untouched. Returns the rewritten
    /// summary and whether anything changed. This never
    /// un-redacts: both forms carry no secret.
    public static func normalizeLegacy(
        _ summary: String
    ) -> (summary: String, changed: Bool) {
        var out = summary
        for legacy in legacyValues {
            out = out.replacingOccurrences(
                of: "password=\(legacy)",
                with: "password=\(canonicalValue)"
            )
            out = out.replacingOccurrences(
                of: "token=\(legacy)",
                with: "token=\(canonicalValue)"
            )
        }
        return (out, out != summary)
    }
}

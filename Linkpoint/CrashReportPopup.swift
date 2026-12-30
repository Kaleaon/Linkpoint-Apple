// Linkpoint for iOS — post-crash "Send bug report" popup on the
// login screen (mirror cycle 84; Android PR #20, merge
// 474f28cf8bf8b2d7f3ad2e35f20d81b4ebbe272a, Dec 2, 2026).
//
// The Swift mirror of the Android trunk's post-crash GitHub popup
// surface — `LoginScreen.kt` (LoginCrashPromptLogic + the "Send
// bug report (N saved)" button), `BugReportUi.kt`
// (CrashDetectedDialog + the per-report / manual GitHub sends),
// `AutoBugReporter.kt` (dismissCrashPrompt / reopenCrashPrompt /
// sendBugReportToGitHub / createAndSendManualBugReportToGitHub /
// the synchronous unacknowledged-crash id), and the core
// `GitHubBugReportBuilder` / `GitHubIssuePayload` added in
// `BugReportModels.kt` — re-expressed in iOS parameters, never a
// copy of the Android code.
//
// WHAT ALREADY EXISTED (cycle 73 + the base mirror): the schema-v1
// reporter (`Diagnostics.swift`), the AutoBugReporter surface with
// `pendingCrashPrompt`, the in-memory dedup + fingerprint, the
// "Bug reports" sheet, and `markdown(for:)`. This file adds ONLY
// the PR #20 delta:
//   1. the GitHub issue-URL builder with the truncation ladder
//      (the core builder, mirrored shell-local — the trunk-core
//      delta is a BASE follow-up, BF-84-1, not landed here);
//   2. the pure login-popup decision helper;
//   3. the CrashDetectedDialog SwiftUI view + the share-sheet
//      fallback;
//   4. the "Send bug report" entry point on the login screen
//      (in LoginView.swift, not here).
//
// iOS parameters honoured (translation, never a copy):
// - Touch input, single-window phone/tablet: the popup is a
//   SwiftUI `.sheet` over LoginView (there is no modal Dialog
//   composable); every control carries a 44 pt minimum touch
//   target (the iOS floor — Android's 48 dp is the Android
//   floor, not ours); safe areas / notch are the sheet's own.
// - Sandbox: the report never leaves the sandbox except through
//   the browser-opened GitHub issue URL (a GET to
//   github.com/<owner>/<repo>/issues/new — no POST, no token,
//   no account needed) or the user's own share sheet; the full
//   Markdown goes to UIPasteboard only when the user taps Send.
// - Strict app lifecycle: the popup decision is PURE (no I/O at
//   presentation time); the unacknowledged-crash id is read from
//   the queue scan at launch, exactly as cycle 73's prompt.
// - The GitHub target is THIS repo, `Kaleaon/Linkpoint-Apple`
//   (Android files against `Kaleaon/Linkpoint-Android`); an iOS
//   crash filed against the Android repo would be misrouted.
// - Share/copy: `UIActivityViewController` via the representable
//   below, `UIPasteboard` for the copy — the Android
//   FileProvider / ClipboardManager pair, in iOS form.
//
// DIVERGENCES (Android app-side vs staged base vs iOS — read
// before changing any of them):
// - D84.1 REPORT SCHEMA: unchanged from D73.1 — the iOS report
//   stays schema v1 (kind / detail / logTail / context). The
//   Android app-side `BugReport` gained `sanitizeReport`,
//   `GitHubIssuePayload` and the builder in this merge; the
//   builder is mirrored HERE, shell-local, because the shell
//   needs it now and the base package has not landed. When the
//   base absorbs the builder (BF-84-1), this file follows the
//   base and the mirror goes away — the two builders must never
//   drift apart silently.
// - D84.2 REVIEWED / STATUS: schema v1 has no `reviewed` or
//   `status` field (D73.1). Android's `dismissCrashPrompt`
//   persists reviewed=true + DISMISSED in the report file; the
//   iOS form is the PERSISTED reviewed/sent id sets in
//   `AutoBugReporter` (UserDefaults, capped at 50) — a dismissed
//   or sent crash never re-prompts, across relaunch, without
//   touching the schema-v1 file. `reopenCrashPrompt` removes the
//   id from the reviewed set (a SENT id stays sent, as on
//   Android: DISMISSED reopens to PENDING, SENT stays SENT).
// - D84.3 UNACKNOWLEDGED ID: Android writes
//   `bug_unacknowledged_crash_id` with SharedPreferences
//   `commit=true` inside the uncaught handler. iOS has no
//   synchronous UserDefaults flush API — the translation is a
//   tiny file in the bug-reports dir, written with
//   `FileHandle.synchronize()` (fsync) in `DiagnosticsStore`
//   (D84.3). The queue scan is the durable fallback: a crash
//   report file is fsynced at capture, so even if the id file
//   were lost the prompt still finds the crash.
// - D84.4 SEVERITY: Android gates the popup on FATAL_CRASH or
//   NATIVE_OR_ANR. Schema v1 has one crash kind, `.crash`, so
//   the iOS gate is kind == .crash (a native SIGSEGV and a Swift
//   fatal error are the same kind here — D73.3/D73.4). A
//   non-crash report never prompts, as on Android.
// - D84.5 STACK CAP: Android raised the app-side stack cap to
//   64,000 chars in this merge. The iOS detail cap stays 24,000
//   (the staged-base mirror, D73.1) — the builder's truncation
//   ladder handles long traces for the URL either way, and the
//   full Markdown on the clipboard is never truncated.
// - D84.6 ENCODING: Android uses `URLEncoder` (+ becomes %20,
//   `*` stays bare, `~` becomes %7E). Swift has no URLEncoder;
//   the builder percent-encodes with the RFC 3986 unreserved
//   set only (letters, digits, `-._~`) — `*` becomes %2A and
//   `~` stays bare. Both decode to the identical title/body and
//   both produce a valid RFC 3986 URI; the vectors pin the
//   decoded round-trip, not the byte-identical encoding.
// - D84.7 ROOT: Android's `Root.kt` mounts CrashDetectedDialog
//   whenever the state is not DISCONNECTED (the login screen
//   owns it while DISCONNECTED, so it never shows twice). On
//   iOS, automatic post-crash prompt presentation lives at the
//   root on `ContentView` via `.crashPromptGate(coordinator:)`,
//   following the `.appUpdateGate` pattern and serialized with
//   update alerts through `LaunchModalCoordinator`. Explicit
//   "Details" taps in `BugReportsView` present `CrashDetectedDialog`
//   in a local child sheet so inspection works reliably during
//   both login and connected sessions without colliding with the
//   root coordinator.
// - D84.8 THEMED CHROME: the merge's `ThemedToolChrome.kt`
//   change is a 48 dp minimum on the panel close buttons only.
//   The iOS floor is 44 pt (established shell-wide); the dialog
//   and sheet buttons below all carry `.frame(minHeight: 44)`.
//   No themed-chrome file exists on iOS to change.
// - D84.9 SHEET LIFETIME: Android's dialog is a composable
//   mounted while the prompt state holds — clearing the prompt
//   unmounts it. A SwiftUI `.sheet` driven directly by the
//   prompt binding would yank a nested share sheet out from
//   under the user the moment the prompt clears. The iOS form
//   drives the dialog from modifier-local state
//   (`crashDialogReport` in `CrashPromptGateModifier`, or
//   `detailCrashReport` in `BugReportsView`), set when the
//   prompt logic holds and cleared by the dialog's own `onClose`.
//   The prompt can clear underneath without tearing the share
//   sheet down mid-share.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator
// exists on the Linux VM where this was written.
// TODO(first-Xcode-build) pins: the sheet renders over the login
// form, the GitHub URL opens in Safari (and the share fallback
// appears when it cannot), the truncation notice shows for a
// long trace, "Not now" suppresses the popup across relaunch,
// the "Send bug report (N saved)" count matches the queue.

import Foundation
#if canImport(SwiftUI)
    import SwiftUI
#endif
#if canImport(UIKit)
    import UIKit
#endif
#if canImport(AppKit)
    import AppKit
#endif

/// One pre-filled GitHub issue — the Swift mirror of the core
/// `GitHubIssuePayload` (BugReportModels.kt, PR #20). `body` is
/// what the URL carries (possibly truncated); `fullMarkdown` is
/// the complete sanitized report, copied to the clipboard so
/// nothing is lost to truncation.
struct GitHubIssuePayload: Sendable {
    var issueUrl: String
    var title: String
    var body: String
    var fullMarkdown: String
    var isTruncated: Bool
}

/// Builds pre-filled GitHub issue URLs against
/// `Kaleaon/Linkpoint-Apple` with strict sanitization, RFC 3986
/// percent-encoding, and safe encoded-URL truncation so mobile
/// Safari and GitHub's `issues/new` router never reject long
/// stack traces with HTTP 414 — the Swift mirror of the core
/// `GitHubBugReportBuilder` (BugReportModels.kt, PR #20).
/// The truncation ladder is the core's, step for step:
/// full body → drop breadcrumbs → binary-search the stack slice
/// → binary-search the body prefix → minimal fallback. The
/// report fields are already redacted at capture
/// (`ReportRedactor`); `additionalNotes` is redacted here.
enum GitHubBugReportBuilder {
    static let githubOwnerRepo = "Kaleaon/Linkpoint-Apple"
    static let githubIssuesNewURL = "https://github.com/Kaleaon/Linkpoint-Apple/issues/new"
    static let defaultMaxEncodedURLLength = 6_500

    private static let stackTruncationNote =
        "… [Stack trace truncated to fit GitHub URL limit — full sanitized report copied to clipboard]"
    private static let bodyTruncationNote =
        "\n\n… [Report truncated to fit GitHub URL limit — full sanitized report copied to clipboard]"

    private static let iso8601FormatterLock = NSLock()
    private static let iso8601Formatter = ISO8601DateFormatter()

    static func iso8601String(from date: Date) -> String {
        iso8601FormatterLock.lock()
        defer { iso8601FormatterLock.unlock() }
        return iso8601Formatter.string(from: date)
    }

    static func currentDeviceDescription() -> String {
        #if canImport(UIKit)
            let device = UIDevice.current
            return "\(device.model) (\(device.systemName) \(device.systemVersion))"
        #elseif os(macOS)
            return "Mac (macOS \(ProcessInfo.processInfo.operatingSystemVersionString))"
        #else
            return "Headless (\(ProcessInfo.processInfo.operatingSystemVersionString))"
        #endif
    }

    /// RFC 3986 percent-encoding for a URL query component:
    /// only the unreserved set stays bare; everything else
    /// (space, `&`, `#`, `<`, `>`, quotes, newlines, `+`, …)
    /// becomes %XX over its UTF-8 bytes. See D84.6 for the
    /// deliberate `*` / `~` difference from Android's
    /// URLEncoder form.
    static func encodeQueryComponent(_ raw: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    static func composeIssueURL(title: String, body: String) -> String {
        "\(githubIssuesNewURL)?title=\(encodeQueryComponent(title))&body=\(encodeQueryComponent(body))"
    }

    /// A grapheme-cluster-safe slice: `prefix` counts Swift
    /// Characters, so a multi-byte emoji / surrogate pair is
    /// never split (the core's `safeSlice` guards the same
    /// boundary in UTF-16 units).
    static func safeSlice(_ text: String, _ maxChars: Int) -> String {
        if maxChars <= 0 || text.isEmpty { return "" }
        if text.count <= maxChars { return text }
        return String(text.prefix(maxChars))
    }

    /// The issue title, capped at 110 chars like the core's.
    /// Schema v1 has no severity enum (D73.1): the kind stands
    /// in — CRASH → "[Crash]", ERROR → "[Error]", MANUAL →
    /// "[Bug report]".
    static func issueTitle(for report: BugReport) -> String {
        let label: String
        switch report.kind {
        case .crash: label = "Crash"
        case .error: label = "Error"
        case .manual: label = "Bug report"
        }
        let rawSummary = report.title.isEmpty ? "Bug report" : report.title
        return safeSlice("[\(label)] \(rawSummary)", 110)
    }

    static func build(
        report: BugReport,
        fingerprint: String? = nil,
        occurrenceCount: Int = 1,
        breadcrumbs: [AutoBugBreadcrumb] = [],
        additionalNotes: String = "",
        fullMarkdown: String,
        maxEncodedURLLength: Int = defaultMaxEncodedURLLength,
        deviceDescription: String? = nil
    ) -> GitHubIssuePayload {
        let safeBudget = max(maxEncodedURLLength, 320)
        let resolvedDevice = deviceDescription ?? currentDeviceDescription()
        var clean = report
        // Re-redact every field (the core's `sanitizeReport`
        // step): the report SHOULD already be redacted at
        // capture, but the builder guarantees it — a report
        // handed to the builder unredacted still cannot leak a
        // secret into the URL, the body, or the clipboard copy.
        // Redaction is idempotent, so double-redacting a clean
        // report changes nothing.
        clean.title = ReportRedactor.redact(clean.title)
        clean.detail = ReportRedactor.redact(clean.detail)
        clean.context = ReportRedactor.redactMap(clean.context)
        let cleanMarkdown = ReportRedactor.redact(fullMarkdown)
        if !additionalNotes.isEmpty {
            var context = clean.context
            context["userNotes"] = String(
                ReportRedactor.redact(additionalNotes)
                    .prefix(AutoBugReporter.userNotesMaxLength)
            )
            clean.context = context
        }
        let title = issueTitle(for: clean)

        let fullBody = renderIssueBody(
            report: clean, fingerprint: fingerprint,
            occurrenceCount: occurrenceCount, breadcrumbs: breadcrumbs,
            stackSlice: clean.detail, stackTruncated: false,
            includeBreadcrumbs: true, deviceDescription: resolvedDevice
        )
        let fullURL = composeIssueURL(title: title, body: fullBody)
        if fullURL.count <= safeBudget {
            return GitHubIssuePayload(
                issueUrl: fullURL, title: title, body: fullBody,
                fullMarkdown: cleanMarkdown, isTruncated: false
            )
        }

        // First drop breadcrumbs to preserve as much stack trace
        // as possible.
        let noCrumbsFullStack = renderIssueBody(
            report: clean, fingerprint: fingerprint,
            occurrenceCount: occurrenceCount, breadcrumbs: breadcrumbs,
            stackSlice: clean.detail, stackTruncated: false,
            includeBreadcrumbs: false, deviceDescription: resolvedDevice
        )
        let noCrumbsURL = composeIssueURL(title: title, body: noCrumbsFullStack)
        if noCrumbsURL.count <= safeBudget {
            return GitHubIssuePayload(
                issueUrl: noCrumbsURL, title: title, body: noCrumbsFullStack,
                fullMarkdown: cleanMarkdown,
                isTruncated: !breadcrumbs.isEmpty
            )
        }

        // Binary-search the stack-trace length so the final
        // percent-encoded URL fits strictly within safeBudget.
        if !clean.detail.isEmpty {
            let emptyStackBody = renderIssueBody(
                report: clean, fingerprint: fingerprint,
                occurrenceCount: occurrenceCount, breadcrumbs: breadcrumbs,
                stackSlice: "", stackTruncated: true,
                includeBreadcrumbs: false, deviceDescription: resolvedDevice
            )
            if composeIssueURL(title: title, body: emptyStackBody).count <= safeBudget {
                var low = 0
                var high = clean.detail.count
                var bestLen = 0
                while low <= high {
                    let mid = (low + high) / 2
                    let candidateSlice = safeSlice(clean.detail, mid)
                    let candidateBody = renderIssueBody(
                        report: clean, fingerprint: fingerprint,
                        occurrenceCount: occurrenceCount, breadcrumbs: breadcrumbs,
                        stackSlice: candidateSlice, stackTruncated: true,
                        includeBreadcrumbs: false, deviceDescription: resolvedDevice
                    )
                    if composeIssueURL(title: title, body: candidateBody).count <= safeBudget {
                        bestLen = candidateSlice.count
                        low = mid + 1
                    } else {
                        high = mid - 1
                    }
                }
                let rawSlice = safeSlice(clean.detail, bestLen)
                // Prefer ending on a clean stack-frame newline
                // if one is close by.
                let lastNewline = rawSlice.lastIndex(of: "\n")
                let alignedSlice: String
                if let lastNewline,
                   rawSlice.distance(from: rawSlice.startIndex, to: lastNewline)
                   >= (rawSlice.count - 120) {
                    alignedSlice = String(rawSlice[..<lastNewline])
                } else {
                    alignedSlice = rawSlice
                }
                let truncatedBody = renderIssueBody(
                    report: clean, fingerprint: fingerprint,
                    occurrenceCount: occurrenceCount, breadcrumbs: breadcrumbs,
                    stackSlice: alignedSlice, stackTruncated: true,
                    includeBreadcrumbs: false, deviceDescription: resolvedDevice
                )
                return GitHubIssuePayload(
                    issueUrl: composeIssueURL(title: title, body: truncatedBody),
                    title: title, body: truncatedBody,
                    fullMarkdown: cleanMarkdown, isTruncated: true
                )
            }
        }

        // Fallback when metadata/message alone exceeds a very
        // tight budget: binary-search the body prefix directly.
        let baseBody = renderIssueBody(
            report: clean, fingerprint: fingerprint,
            occurrenceCount: occurrenceCount, breadcrumbs: breadcrumbs,
            stackSlice: "", stackTruncated: false,
            includeBreadcrumbs: false, deviceDescription: resolvedDevice
        )
        var low = 0
        var high = baseBody.count
        var bestBody = bodyTruncationNote.trimmingCharacters(in: .whitespacesAndNewlines)
        while low <= high {
            let mid = (low + high) / 2
            let candidate = safeSlice(baseBody, mid) + bodyTruncationNote
            if composeIssueURL(title: title, body: candidate).count <= safeBudget {
                bestBody = candidate
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        var finalURL = composeIssueURL(title: title, body: bestBody)
        var finalTitle = title
        if finalURL.count > safeBudget {
            finalTitle = safeSlice(title, 40)
            bestBody = "Sanitized crash report copied to clipboard."
            finalURL = composeIssueURL(title: finalTitle, body: bestBody)
        }
        return GitHubIssuePayload(
            issueUrl: finalURL, title: finalTitle, body: bestBody,
            fullMarkdown: cleanMarkdown, isTruncated: true
        )
    }

    private static func renderIssueBody(
        report: BugReport,
        fingerprint: String?,
        occurrenceCount: Int,
        breadcrumbs: [AutoBugBreadcrumb],
        stackSlice: String,
        stackTruncated: Bool,
        includeBreadcrumbs: Bool,
        deviceDescription: String
    ) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(report.epochMs) / 1000.0)
        let timestamp = iso8601String(from: date)
        var out = "## Crash / Bug Summary\n"
        out += "- **Kind:** \(report.kind.rawValue)\n"
        out += "- **Title:** \(report.title.isEmpty ? "—" : report.title)\n"
        if let fingerprint {
            out += "- **Fingerprint:** `\(fingerprint)` (occurrences: \(occurrenceCount))\n"
        }
        out += "- **Timestamp:** \(timestamp)\n"
        out += "\n## Environment\n"
        out += "- **App Version:** \(report.appVersion.isEmpty ? "—" : report.appVersion) (Filament \(FilamentVersion.target))\n"
        out += "- **Device:** \(deviceDescription)\n"
        let context = report.context
        let connection = context["connectionState"] ?? "—"
        let region = context["region"] ?? "—"
        let layout = context["layoutPack"] ?? "—"
        let palette = context["palette"] ?? "—"
        out += "- **Session:** \(connection) · Region `\(region)` · Theme `\(layout)/\(palette)`\n"
        if let notes = context["userNotes"], !notes.isEmpty {
            out += "\n## User Notes\n"
            out += "\(notes)\n"
        }
        out += "\n## Error Message\n"
        out += "\(report.title.isEmpty ? "—" : report.title)\n"
        if !stackSlice.isEmpty || stackTruncated {
            out += "\n## Stack Trace\n```text\n"
            if !stackSlice.isEmpty {
                out += "\(stackSlice.trimmingCharacters(in: .whitespacesAndNewlines))\n"
            }
            if stackTruncated {
                out += "\(stackTruncationNote)\n"
            }
            out += "```\n"
        }
        if includeBreadcrumbs && !breadcrumbs.isEmpty {
            out += "\n## Recent Breadcrumbs\n"
            for crumb in breadcrumbs.suffix(10) {
                let when = iso8601String(
                    from: Date(timeIntervalSince1970: TimeInterval(crumb.timestampMs) / 1000.0)
                )
                out += "- `\(when)` [\(crumb.category)] \(crumb.message)\n"
            }
        }
        out += "\n_Sanitized automatically by Linkpoint — passwords, auth tokens, session IDs, and capability URLs redacted._\n"
        return out
    }
}

/// Pure decision helper governing when the post-crash GitHub bug
/// report popup should be automatically presented on LoginView —
/// the Swift mirror of Android's `LoginCrashPromptLogic`
/// (LoginScreen.kt, PR #20). `isUnacknowledged` comes from
/// `AutoBugReporter.isUnacknowledgedCrash(_:)`: schema v1 has no
/// reviewed/status fields (D84.2), so the reporter — not the
/// report — knows whether this crash still awaits review.
enum LoginCrashPromptLogic {
    static func shouldShowPostCrashPopup(
        pendingCrash: BugReport?,
        isLoginWorking: Bool = false,
        isOverlayOpen: Bool = false,
        isUnacknowledged: Bool = true
    ) -> Bool {
        guard pendingCrash != nil else { return false }
        if isLoginWorking || isOverlayOpen { return false }
        if !isUnacknowledged { return false }
        return true
    }
}

extension GitHubIssuePayload: Identifiable {
    var id: String { issueUrl }
}

#if canImport(SwiftUI) && canImport(linkpoint_base) && (canImport(UIKit) || canImport(AppKit))
    /// The post-crash "Send bug report" popup — the SwiftUI mirror of
    /// Android's `CrashDetectedDialog` (BugReportUi.kt, PR #20). A
    /// sheet over LoginView, shown when
    /// `LoginCrashPromptLogic.shouldShowPostCrashPopup` holds. The
    /// primary action builds the GitHub payload, copies the FULL
    /// sanitized Markdown to the pasteboard, and opens the pre-filled
    /// issue URL; when the URL cannot be opened the share sheet is
    /// offered instead (the Android `shareReport` fallback, in iOS
    /// form). "Not now" dismisses the prompt for good — the report
    /// stays queued, reviewed, and never re-prompts.
    struct CrashDetectedDialog: View {
        let report: BugReport
        /// Called when the dialog should close (Send succeeded,
        /// "Not now", Close, or the share sheet finished) — the
        /// owning LoginView sheet is driven by local state, not by
        /// the prompt binding, so a cleared prompt cannot yank a
        /// share sheet out from under the user (D84.9).
        let onClose: () -> Void
        /// The notes the user typed in this dialog (prefilled from
        /// the report's stored user notes, if any).
        @State private var notes: String
        @State private var showTrace = false
        @State private var previewPayload: GitHubIssuePayload?
        @State private var previewNotes: String?
        @State private var sharePayload: GitHubIssuePayload?
        @State private var launchFailed = false
        @State private var sendNotice: String?
        @State private var hasDismissedPrompt = false
        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @Environment(\.openURL) private var openURL
        @Environment(\.locale) private var locale
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointHighContrast) private var highContrast
        @Environment(\.linkpointColourblindPreset) private var colourblindPreset

        init(report: BugReport, onClose: @escaping () -> Void = {}) {
            self.report = report
            self.onClose = onClose
            _notes = State(initialValue: report.context["userNotes"] ?? "")
        }

        /// Returns the cached preview payload when it already reflects
        /// the latest `notes`, or builds it on demand when the user taps
        /// Share or Copy before the debounced preview task finishes.
        private func currentPayload() -> GitHubIssuePayload {
            if let previewPayload, previewNotes == notes {
                return previewPayload
            }
            let built = AutoBugReporter.shared.githubPayload(
                for: report,
                additionalNotes: notes,
                deviceDescription: GitHubBugReportBuilder.currentDeviceDescription()
            )
            previewPayload = built
            previewNotes = notes
            return built
        }

        private var noticeLabels: BugReportNoticeLabels {
            BugReportNoticeLabels.localized(in: locale)
        }

        private var isCollectorConfigured: Bool {
            let override = lifecycleStore.diagnosticsEndpointOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            let endpoint = override.isEmpty ? DiagnosticsSettings.defaultEndpoint : override
            return DiagnosticsSettings.isCollectorConfigured(
                endpoint: endpoint,
                authKey: DiagnosticsSettings.authKey
            )
        }

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L10n.Shell.Crash.linkpointCrashedDuringYourPrevious.key)
                        .linkpointFont(.subheadline)
                    Text(report.title)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                    Text("\(report.kind.labelKey.localized(in: locale)) · \(Self.dateString(epochMs: report.epochMs))")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    AccessibleLabeledField(
                        L10n.Shell.Crash.whatWereYouDoingWhen.key,
                        accessibilityIdentifier: "crash_dialog_notes"
                    ) {
                        TextField(L10n.Shell.Crash.whatWereYouDoingWhen.key, text: $notes, axis: .vertical)
                            .lineLimit(1 ... 4)
                            .disabled(sendNotice != nil)
                            .padding(.horizontal, 12)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                            // Bevel per-field
                            // adoption (s2245): the
                            // crash-report notes
                            // field takes the
                            // s2066 text-field
                            // bevel host (sunken,
                            // rimless), applied on
                            // the field control.
                            // Fifth plain-TextField
                            // census gap after the
                            // labeled census
                            // completed at 144
                            // opt-in call sites
                            // (c1266 abuse
                            // coordinate, s2243
                            // radar IM, c1267 local
                            // chat input, s2244
                            // custom channel
                            // first; the AO rename
                            // alert field is
                            // deferred, system
                            // alert chrome).
                            // Enabled forwarded
                            // from the field's own
                            // disabled gate
                            // (sendNotice == nil);
                            // theme env already
                            // present. The s2063
                            // gate keeps
                            // non-skeuomorph packs
                            // unchanged (host nil
                            // on shipped packs,
                            // G-544-1); the overlay
                            // is decorative and
                            // hit-test-transparent,
                            // label, binding, axis,
                            // line limit, disabled
                            // gate, padding, frame,
                            // background and
                            // accessibility
                            // untouched.
                            .textFieldWellBevelHost(
                                enabled: sendNotice == nil,
                                isRectangular: theme.layout.cornerSmall == 0,
                                cornerSmallPt: theme.layout.cornerSmall)
                    }
                    Button(showTrace ? "Hide Sanitized Stack Trace" : "Inspect Sanitized Stack Trace") {
                        showTrace.toggle()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("crash_dialog_toggle_trace")
                    if showTrace {
                        Text(noticeLabels.detailStackTraceText)
                            .linkpointFont(.subheadline)
                            .linkpointHeading(.h3)
                        Text(report.detail.isEmpty ? "No stack trace captured." : report.detail)
                            .linkpointFont(.caption, design: .monospaced)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    }
                    if previewPayload?.isTruncated == true {
                        // Mirror cycle 1155: ThemedInline
                        // adoption, crash-report truncation
                        // notice (first of the CrashReport
                        // trio, one per slice). Status maps
                        // to neutral, never positive, per
                        // the adoption table -- polite with
                        // no announcement override, no
                        // bottom action; incumbent default
                        // font .footnote made explicit
                        // (host default is .subheadline);
                        // the crash_dialog_truncation_notice
                        // identifier below is preserved.
                        let truncationPlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .status,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message:
                                L10n.Shell.Crash.longStackTraceWillBe.localized(in: locale),
                            tone: truncationPlan.tone,
                            announcementOverride:
                                truncationPlan
                                .announcementOverride,
                            font: .footnote
                        )
                        .accessibilityIdentifier("crash_dialog_truncation_notice")
                    }
                    if let sendNotice {
                        // Session 2081: ThemedInline
                        // adoption, crash-report send
                        // notice (second of the
                        // CrashReport trio, one per
                        // slice). Status maps to neutral,
                        // never positive, per the
                        // adoption table -- polite with
                        // no announcement override, no
                        // bottom action (Done stays a
                        // sibling); incumbent default
                        // font .footnote made explicit
                        // (host default is
                        // .subheadline); the
                        // crash_dialog_send_notice
                        // identifier below is preserved.
                        let sendNoticePlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .status,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message: sendNotice,
                            tone: sendNoticePlan.tone,
                            announcementOverride:
                                sendNoticePlan
                                .announcementOverride,
                            font: .footnote
                        )
                        .accessibilityIdentifier("crash_dialog_send_notice")
                        Button {
                            onClose()
                        } label: {
                            Text(L10n.Shell.Common.done.key)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("crash_dialog_done")
                    } else {
                        Button {
                            sendToGitHub()
                        } label: {
                            Label(L10n.Shell.Crash.sendBugReport.key, systemImage: "ladybug")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        .accessibilityLabel(L10n.Shell.Ui.sendBugReportToGithub.key)
                        .accessibilityIdentifier("crash_dialog_send_github")
                        HStack(spacing: 8) {
                            Button {
                                sharePayload = currentPayload()
                            } label: {
                                Label(L10n.Shell.Common.share.key, systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("crash_dialog_share")
                            Button {
                                AutoBugReporter.shared.uploadReportNow(reportId: report.id)
                                dismissPromptOnce()
                                onClose()
                            } label: {
                                Label(L10n.Shell.Crash.upload.key, systemImage: "icloud.and.arrow.up")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!isCollectorConfigured)
                            .accessibilityIdentifier("crash_dialog_upload")
                        }
                        if !isCollectorConfigured {
                            Text(L10n.Shell.Crash.collectorNotConfiguredGuidance.key)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("crash_dialog_collector_guidance")
                        }
                        HStack(spacing: 8) {
                            Button(L10n.Shell.Crash.copyMarkdown.key) {
                                #if canImport(UIKit)
                                    UIPasteboard.general.string = currentPayload().fullMarkdown
                                #elseif canImport(AppKit)
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(
                                        currentPayload().fullMarkdown,
                                        forType: .string
                                    )
                                #endif
                                dismissPromptOnce()
                                onClose()
                            }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("crash_dialog_copy")
                            Spacer()
                            Button(L10n.Shell.Common.notNow.key) {
                                dismissPromptOnce()
                                onClose()
                            }
                            .frame(minHeight: 44)
                            .accessibilityLabel(L10n.Shell.Ui.dismissCrashReportPrompt.key)
                            .accessibilityIdentifier("crash_dialog_dismiss")
                        }
                    }
                    if launchFailed {
                        // Mirror cycle 1156: ThemedInline
                        // adoption, crash-report
                        // launch-failed error (last of
                        // the CrashReport trio, one per
                        // slice). Error stays assertive
                        // via the adoption plan, no
                        // bottom action (Copy / Not now
                        // stay siblings above);
                        // incumbent default font
                        // .footnote made explicit (host
                        // default is .subheadline); no
                        // banner identifier existed.
                        let launchFailedPlan =
                            ThemedInlineStatusBannerPolicy
                            .adoptionPlan(
                                for: .error,
                                hasBottomAction: false)
                        ThemedInlineStatusBanner(
                            message:
                                L10n.Shell.Crash.couldnTOpenGithubThe.localized(in: locale),
                            tone: launchFailedPlan.tone,
                            announcementOverride:
                                launchFailedPlan
                                .announcementOverride,
                            font: .footnote
                        )
                    }
                }
                .padding(16)
            }
            .linkpointScreenSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.Ui.previousCrashDetected.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) {
                        dismissPromptOnce()
                        onClose()
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("tool_panel_close")
                }
            }
            // The share sheet dismisses the prompt when it closes
            // (the Android share button dismisses too); the dialog
            // closes with it, so the prompt can never resurface.
            .sheet(
                item: $sharePayload,
                onDismiss: {
                    dismissPromptOnce()
                    onClose()
                },
                content: { payload in
                    CrashReportShareSheet(text: payload.fullMarkdown)
                }
            )
            .linkpointSheetChrome(
                title: L10n.Shell.Ui.previousCrashDetected,
                showsDismissButton: false
            )
            .onAppear {
                // c811: polite VoiceOver announcement of the
                // previous-session crash, title included.
                LinkpointAccessibilityAnnouncer.announcePolite(
                    noticeLabels.crashAnnouncementText(
                        title: report.title
                    )
                )
            }
            .task(id: notes) {
                let currentNotes = notes
                let currentReport = report
                let deviceDescription = GitHubBugReportBuilder.currentDeviceDescription()
                if previewPayload != nil {
                    do {
                        try await Task.sleep(for: .milliseconds(150))
                    } catch {
                        return
                    }
                }
                guard !Task.isCancelled else { return }
                let built = await Task.detached(priority: .userInitiated) {
                    AutoBugReporter.shared.githubPayload(
                        for: currentReport,
                        additionalNotes: currentNotes,
                        deviceDescription: deviceDescription
                    )
                }.value
                guard !Task.isCancelled else { return }
                previewPayload = built
                previewNotes = currentNotes
            }
            .accessibilityIdentifier("crash_detected_dialog")
        }

        private func dismissPromptOnce() {
            guard !hasDismissedPrompt else { return }
            hasDismissedPrompt = true
            lifecycleStore.dismissCrashPrompt(reportId: report.id)
        }

        /// Send flow (Android `sendBugReportToGitHub`, in iOS
        /// form): the reporter builds the payload, copies the full
        /// Markdown to the pasteboard and marks the report SENT; the
        /// view opens the URL. A nil opener (or a URL that cannot
        /// be formed) surfaces the share fallback instead of
        /// silently dropping the report.
        private func sendToGitHub() {
            hasDismissedPrompt = true
            let (payload, launched) = lifecycleStore.sendCrashReportToGitHub(
                report: report, additionalNotes: notes,
                urlOpener: { url in openURL(url) }
            )
            if launched {
                previewPayload = payload
                previewNotes = notes
                sendNotice = payload.isTruncated
                    ? "Opened GitHub issue on Kaleaon/Linkpoint-Apple (full report copied to clipboard)."
                    : "Opened pre-filled GitHub issue on Kaleaon/Linkpoint-Apple."
            } else {
                launchFailed = true
                sharePayload = payload
            }
        }

        private static func dateString(epochMs: Int64) -> String {
            let date = Date(timeIntervalSince1970: TimeInterval(epochMs) / 1000)
            return date.formatted(date: .abbreviated, time: .shortened)
        }
    }

    /// Root-level post-crash prompt gate: mirrors `AppUpdateGateModifier`
    /// so automatic post-crash prompts present at `ContentView` across both
    /// login and connected sessions, serialized with update alerts via
    /// `LaunchModalCoordinator` without colliding with open secondary sheets.
    struct CrashPromptGateModifier: ViewModifier {
        var coordinator: LaunchModalCoordinator
        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @State private var crashDialogReport: BugReport?
        @State private var presentedCrashReportId: String?

        private var isLoginWorking: Bool {
            lifecycleStore.state == .working || lifecycleStore.isAutoReconnecting
        }

        func body(content: Content) -> some View {
            content
                .sheet(item: $crashDialogReport, onDismiss: handleCrashSheetDismissed) { report in
                    CrashDetectedDialog(report: report) { crashDialogReport = nil }
                        .linkpointScreenSurface()
                }
                .onAppear {
                    lifecycleStore.refreshDiagnosticsState()
                    syncCrashPrompt()
                }
                .onChange(of: lifecycleStore.diagnosticsPendingCrashPrompt) { _, _ in
                    syncCrashPrompt()
                }
                .onChange(of: lifecycleStore.state) { _, _ in
                    syncCrashPrompt()
                    presentActiveCrashModalIfReady()
                }
                .onChange(of: lifecycleStore.isAutoReconnecting) { _, _ in
                    syncCrashPrompt()
                    presentActiveCrashModalIfReady()
                }
                .onChange(of: coordinator.activeModal) { _, _ in
                    presentActiveCrashModalIfReady()
                }
                .onChange(of: coordinator.isExternalOverlayOpen) { _, open in
                    if !open {
                        syncCrashPrompt()
                        presentActiveCrashModalIfReady()
                    }
                }
        }

        private func syncCrashPrompt() {
            guard crashDialogReport == nil else { return }
            guard let prompt = lifecycleStore.diagnosticsPendingCrashPrompt else {
                coordinator.cancelAll { modal in
                    if case .crashReport = modal { return true }
                    return false
                }
                return
            }
            guard LoginCrashPromptLogic.shouldShowPostCrashPopup(
                pendingCrash: prompt,
                isLoginWorking: isLoginWorking,
                isOverlayOpen: coordinator.isExternalOverlayOpen,
                isUnacknowledged: AutoBugReporter.shared.isUnacknowledgedCrash(prompt)
            ) else { return }
            coordinator.enqueue(.crashReport(prompt))
            presentActiveCrashModalIfReady()
        }

        private func presentActiveCrashModalIfReady() {
            guard crashDialogReport == nil else { return }
            guard let activeReport = coordinator.activeCrashReport else { return }
            guard LoginCrashPromptLogic.shouldShowPostCrashPopup(
                pendingCrash: activeReport,
                isLoginWorking: isLoginWorking,
                isOverlayOpen: coordinator.isExternalOverlayOpen,
                isUnacknowledged: AutoBugReporter.shared.isUnacknowledgedCrash(activeReport)
            ) else { return }
            presentedCrashReportId = activeReport.id
            crashDialogReport = activeReport
        }

        private func handleCrashSheetDismissed() {
            let dismissedId = presentedCrashReportId
            presentedCrashReportId = nil
            if let dismissedId {
                if !AutoBugReporter.shared.isReportReviewed(dismissedId)
                    || lifecycleStore.diagnosticsPendingCrashPrompt?.id == dismissedId {
                    lifecycleStore.dismissCrashPrompt(reportId: dismissedId)
                }
                coordinator.cancelAll { modal in
                    if case .crashReport(let report) = modal {
                        return report.id == dismissedId
                    }
                    return false
                }
            } else {
                coordinator.cancelAll { modal in
                    if case .crashReport = modal { return true }
                    return false
                }
            }
        }
    }

    extension View {
        /// Attach the root post-crash prompt gate, serialized with
        /// `.appUpdateGate` through `coordinator`.
        func crashPromptGate(coordinator: LaunchModalCoordinator) -> some View {
            modifier(CrashPromptGateModifier(coordinator: coordinator))
        }
    }

    /// The share-sheet fallback — `UIActivityViewController` over
    /// the full sanitized Markdown (the Android `shareReport`
    /// FileProvider sheet, in iOS form). Presented when the GitHub
    /// URL cannot be opened, and from the dialog's Share button.
    #if canImport(UIKit)
        struct CrashReportShareSheet: UIViewControllerRepresentable {
            let text: String

            func makeUIViewController(context: Context) -> UIActivityViewController {
                UIActivityViewController(activityItems: [text], applicationActivities: nil)
            }

            func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
        }
    #else
        /// macOS form: no UIActivityViewController — the full text
        /// stays visible/copyable and ShareLink offers the native
        /// macOS share services. Nothing is sent automatically.
        struct CrashReportShareSheet: View {
            let text: String

            var body: some View {
                VStack(alignment: .leading, spacing: 12) {
                    TextEditor(text: .constant(text))
                        .linkpointFont(.caption)
                        .frame(minWidth: 420, minHeight: 260)
                    ShareLink(item: text) {
                        Label(L10n.Shell.Common.share.key, systemImage: "square.and.arrow.up")
                    }
                    .frame(minHeight: 44)
                }
                .padding(16)
            }
        }
    #endif
#endif

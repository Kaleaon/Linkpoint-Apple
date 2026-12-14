// Linkpoint for iOS — Diagnostics summary surface (G-D1,
// mirror cycle 137, linkpoint-pc e044a841).
//
// Swift-side mirror of the PC `diagnosticsSummaryLines`
// (Main.kt): the header Diagnostics dialog's lines, re-expressed
// in iOS parameters. Everything shown is a real value read from
// the running app, and the one surface the base does not have
// yet — simulator statistics — is named NOT CONNECTED rather
// than estimated (the honest-state rule; base B3.13 owns the
// decoder).
//
// iOS translations of the PC lines:
// - Version/grid/region/queued-reports: the same values the
//   shell already publishes (installedAppVersion,
//   bridge.lastGridKey, the session's region name,
//   bridge.diagnosticsPendingCount / diagnosticsCrashCount).
// - Cache limit: the streaming cache's total limit
//   (bridge.cachePreferences.totalLimitMb) — the PC
//   `cacheTotalLimitMb` half, same number, same unit.
// - Log file: iOS has no on-disk log file — the log is the
//   in-memory DiagnosticsLogBuffer (capacity 300 lines), so
//   the line reports the buffer's line count honestly instead
//   of inventing a file name.
// - Renderer: Filament on Metal (the native shell); the
//   LWJGL/OpenGL bridge line belongs to the PC shell.
// - The surface itself is a sheet off ConnectedView's button
//   list (the same sheet-per-section pattern as Camera / Text
//   Mode / Bug reports), refreshed on every open — not a
//   desktop dialog, which iOS has no analogue for.
//
// UNVERIFIED-ON-APPLE: no Xcode exists on this VM. Shape and
// wiring were checked by careful review against SwiftUI
// documentation only.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// The Diagnostics surface's lines (modernization 2026-12-04,
/// closes bridge gap G-D1 at the surface level): everything
/// shown is a real value read from the running app. Pure, so
/// the vectors pin the wording without a session.
func diagnosticsSummaryLines(
    version: String,
    gridKey: String,
    regionName: String,
    pendingReports: Int,
    pendingCrashes: Int,
    cacheLimitMb: Int,
    logLineCount: Int,
    logCapacity: Int
) -> [String] {
    [
        "Linkpoint iOS v\(version) — Diagnostics · 5020",
        "Grid: \(gridKey)",
        "Region: \(regionName.isEmpty ? "not connected" : regionName)",
        "Queued bug reports: \(pendingReports) (crash reports: \(pendingCrashes))",
        "Asset cache limit: \(cacheLimitMb) MB",
        "Log: in-memory buffer (\(logLineCount) / \(logCapacity) lines)",
        "Simulator statistics (ping / packet loss / frame time): NOT CONNECTED — " +
            "the shared core has no SimStats surface yet, so nothing here is estimated.",
        "3D renderer: Filament on Metal (native shell). The LWJGL/OpenGL bridge belongs to the PC shell.",
    ]
}

/// Joins diagnostics summary lines and scrubs any sensitive tokens
/// via `ReportRedactor` before clipboard copy or share-sheet export.
func diagnosticsSummaryExportText(lines: [String]) -> String {
    ReportRedactor.redact(lines.joined(separator: "\n"))
}

/// The Diagnostics sheet: the summary lines for the live
/// session, refreshed on every open. The region name comes
/// from the presenting ConnectedView (the session's region);
/// every other value is read from the bridge at open time.
struct DiagnosticsSummaryView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.locale) private var locale
    let regionName: String
    var embeddedInNavigationStack: Bool = false
    @State private var showingShareSheet = false
    @State private var copyConfirmation: String?

    private var lines: [String] {
        diagnosticsSummaryLines(
            version: installedAppVersion(),
            gridKey: lifecycleStore.lastGridKey,
            regionName: regionName,
            pendingReports: lifecycleStore.diagnosticsPendingCount,
            pendingCrashes: lifecycleStore.diagnosticsCrashCount,
            cacheLimitMb: renderingSettingsStore.cachePreferences.totalLimitMb,
            logLineCount: DiagnosticsLog.buffer.size,
            logCapacity: DiagnosticsLogBuffer.capacity
        )
            // Mirror cycle 177 (trunk `24c0ee3d`): the active render
            // backend + detected GPU, from the live probe status —
            // the trunk's stats strip shows `[engineLabel]` first.
            + ["3D render engine: \(renderingSettingsStore.renderBackendStatus.statusLine)"]
            + (renderingSettingsStore.sceneDiagnostics.map { snap in
                [
                    "Live scene stats: \(snap.statsStrip)",
                    "Scene objects: \(snap.drawn) drawn / \(snap.objectsInRegion) in region (\(snap.culled) culled, \(snap.avatars) avatars)",
                ]
            } ?? [])
    }

    private var exportText: String {
        diagnosticsSummaryExportText(lines: lines)
    }

    var body: some View {
        List {
            Section {
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .linkpointFont(.body)
                }
            } header: {
                Text(L10n.Shell.Diagnostics.sessionDiagnostics.key)
                    .accessibilityAddTraits(.isHeader)
            }
            Section {
                Button {
                    #if canImport(UIKit)
                        UIPasteboard.general.string = exportText
                    #endif
                    copyConfirmation = L10n.Shell.Diagnostics.summaryCopied.localized(in: locale)
                } label: {
                    Label(L10n.Shell.Diagnostics.copySummary.key, systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(L10n.Shell.Diagnostics.copySummary.key)
                .accessibilityIdentifier("diagnostics_copy_summary_button")

                Button {
                    showingShareSheet = true
                } label: {
                    Label(L10n.Shell.Diagnostics.shareSummary.key, systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.Diagnostics.shareSummary.key)
                .accessibilityIdentifier("diagnostics_share_summary_button")

                if let copyConfirmation {
                    Text(copyConfirmation)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("diagnostics_copy_confirmation")
                }
            } header: {
                Text(L10n.Shell.Diagnostics.exportActions.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointPoliteStatus("Diagnostics summary loaded, \(lines.count) items")
        .onAppear {
            lifecycleStore.refreshDiagnosticsState()
        }
        .sheet(isPresented: $showingShareSheet) {
            CrashReportShareSheet(text: exportText)
        }
        .linkpointSheetChrome(
            title: L10n.Screen.diagnostics,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
    }
}

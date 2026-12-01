// Linkpoint for iOS — "Bug reports" sheet (automated bug/log
// reporting, Joe's order Dec 1, 2026; see Diagnostics.swift and
// docs/BUG-REPORTING-IOS.md).
//
// The MANUAL-button home: there is no About/Help view anywhere
// in the shell, so this sheet — off the ConnectedView button list,
// the same sheet-per-section pattern as Camera / Text Mode / LOD —
// is the equivalent. It lists the queued reports, sends one
// manually, sends the queue now, and holds the auto-send toggle +
// endpoint override.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. TODO(first-Xcode-build)
// pins: the sheet renders, the toggle + field persist, the manual
// composer sends, the list refreshes after a flush.

import SwiftUI

struct BugReportsView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @State private var manualTitle = ""
    @State private var manualDetail = ""
    @State private var manualSentMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Status") {
                    Text("\(bridge.diagnosticsPendingCount) report(s) queued on this device")
                    Text(bridge.diagnosticsLastFlush)
                        .foregroundStyle(.secondary)
                    // Transport honesty: the Vercel endpoint is not
                    // deployed yet, so sends fail and reports stay
                    // queued on this device — nothing has been sent
                    // yet. This line stays until the deploy lands.
                    Text("Reports are sent to Tinker only when the collector is reachable. The Vercel endpoint is not deployed yet, so sends fail and reports stay queued on this device — nothing has been sent yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Automatic sending") {
                    Toggle(DiagnosticsSettings.toggleLabel, isOn: Binding(
                        get: { bridge.diagnosticsAutoSend },
                        set: { bridge.setDiagnosticsAutoSend($0) }
                    ))
                    Text("Default ON (Joe's order). Off means reports queue on this device until you send them from here.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField("Endpoint override (empty = default)", text: Binding(
                        get: { bridge.diagnosticsEndpointOverride },
                        set: { bridge.setDiagnosticsEndpointOverride($0) }
                    ))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                }
                Section("Queued reports") {
                    if bridge.diagnosticsPendingReports.isEmpty {
                        Text("No reports queued.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(bridge.diagnosticsPendingReports) { report in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(report.title)
                                    .font(.body)
                                Text("\(report.kind.rawValue) · \(Self.dateString(epochMs: report.epochMs))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button("Send now") {
                        bridge.flushBugReports()
                    }
                    .disabled(bridge.diagnosticsPendingCount == 0)
                }
                Section("Report a problem manually") {
                    TextField("Title", text: $manualTitle)
                    TextEditor(text: $manualDetail)
                        .frame(minHeight: 120)
                    if let message = manualSentMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button("Send report") {
                        guard !manualTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            manualSentMessage = "Give the report a title first."
                            return
                        }
                        bridge.captureManualBugReport(title: manualTitle, detail: manualDetail)
                        manualSentMessage = "Report queued — it sends with the next flush."
                        manualTitle = ""
                        manualDetail = ""
                    }
                }
            }
            .navigationTitle("Bug reports")
            .onAppear {
                bridge.refreshDiagnosticsState()
            }
        }
    }

    private static func dateString(epochMs: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(epochMs) / 1000)
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

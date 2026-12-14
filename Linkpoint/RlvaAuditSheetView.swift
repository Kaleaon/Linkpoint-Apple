// RlvaAuditSheetView.swift — Read-only RLVa restriction audit sheet backed by
// `RlvaRestrictionStore` and `WorldViewportActionCoordinator`.

#if canImport(UIKit)
    import SwiftUI

    /// Read-only sheet presenting active RLVa restrictions from `RlvaRestrictionStore`.
    struct RlvaAuditSheetView: View {
        let store: RlvaRestrictionStore
        @Environment(\.dismiss) private var dismiss

        private var snapshot: RlvaAuditSnapshot {
            WorldViewportActionCoordinator.rlvaAuditSnapshot(from: store)
        }

        var body: some View {
            NavigationStack {
                List {
                    Section {
                        LabeledContent("RLVa Status", value: snapshot.enabled ? "Enabled" : "Disabled")
                            .accessibilityIdentifier("rlva_audit_status_row")
                        LabeledContent("Active Restrictions", value: "\(snapshot.totalRestrictionCount)")
                            .accessibilityIdentifier("rlva_audit_count_row")
                        LabeledContent("Controlling Objects", value: "\(snapshot.objects.count)")
                            .accessibilityIdentifier("rlva_audit_object_count_row")
                        if snapshot.activeVisionSphereCount > 0 {
                            LabeledContent("Vision Spheres", value: "\(snapshot.activeVisionSphereCount)")
                                .accessibilityIdentifier("rlva_audit_sphere_count_row")
                        }
                    } header: {
                        Text("Summary")
                            .linkpointHeading(.h2)
                    }

                    if snapshot.objects.isEmpty {
                        Section {
                            Text(
                                snapshot.enabled
                                    ? "No active RLVa restrictions are currently applied."
                                    : "RLVa is disabled. All viewer actions are unrestricted."
                            )
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("rlva_audit_empty_state")
                        } header: {
                            Text("Restrictions")
                                .linkpointHeading(.h2)
                        }
                    } else {
                        ForEach(snapshot.objects) { entry in
                            Section {
                                if entry.visionSphereActive {
                                    Text("Vision sphere active")
                                        .linkpointFont(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                ForEach(entry.restrictions, id: \.self) { restriction in
                                    Text(restriction)
                                        .linkpointMonospacedFont(.footnote)
                                }
                            } header: {
                                Text(entry.objectId.uuidString)
                                    .linkpointMonospacedFont(.caption)
                                    .accessibilityAddTraits(.isHeader)
                            }
                        }
                    }
                }
                .linkpointFormSurface()
                .linkpointFont(.body)
                .navigationTitle("RLVa Audit")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                            .frame(minHeight: 44)
                            .accessibilityLabel("Close RLVa audit")
                            .accessibilityIdentifier("rlva_audit_close_button")
                    }
                }
            }
            .accessibilityIdentifier("rlva_audit_sheet")
        }
    }
#endif

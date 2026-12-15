// RlvaAuditSheetView.swift — Dedicated RLVa restriction audit sheet backed by
// `CommerceInventoryStore.rlvaRestrictions` and `WorldViewportActionCoordinator`,
// presented from `WorldToolsMenu`.

#if canImport(SwiftUI)
    import SwiftUI

    /// Displays the live RLVa enabled state, capability gates, and active
    /// per-object restrictions from `CommerceInventoryStore.rlvaRestrictions`.
    struct RlvaAuditSheetView: View {
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(\.dismiss) private var dismiss

        private var snapshot: RlvaAuditSnapshot {
            WorldViewportActionCoordinator.rlvaAuditSnapshot(
                from: commerceInventoryStore.rlvaRestrictions
            )
        }

        var body: some View {
            NavigationStack {
                List {
                    Section {
                        LabeledContent("RLVa Status", value: snapshot.enabled ? "Enabled" : "Disabled")
                            .accessibilityIdentifier("rlva_audit_status_row")
                        LabeledContent("Active Restrictions", value: "\(snapshot.totalRestrictionCount)")
                            .accessibilityIdentifier("rlva_audit_count_row")
                        LabeledContent("Issuing Objects", value: "\(snapshot.objectGroups.count)")
                            .accessibilityIdentifier("rlva_audit_object_count_row")
                        if snapshot.visionSphereActive {
                            LabeledContent("Vision Sphere", value: "Active")
                                .accessibilityIdentifier("rlva_audit_sphere_count_row")
                        }
                    } header: {
                        Text(LocalizedStringKey("rlva.audit.overview"))
                            .accessibilityAddTraits(.isHeader)
                    }

                    Section {
                        ForEach(snapshot.gates) { gate in
                            LabeledContent(gate.label, value: gate.allowed ? "Allowed" : "Restricted")
                        }
                    } header: {
                        Text(LocalizedStringKey("rlva.audit.capability_gates"))
                            .accessibilityAddTraits(.isHeader)
                    }

                    Section {
                        if snapshot.objectGroups.isEmpty {
                            Text(LocalizedStringKey("rlva.audit.no_active_restrictions"))
                                .linkpointFont(.subheadline)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("rlva_audit_empty_state")
                        } else {
                            ForEach(snapshot.objectGroups) { group in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(group.id.uuidString)
                                        .linkpointMonospacedFont(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    ForEach(group.restrictions, id: \.self) { rule in
                                        Text("@\(rule)")
                                            .linkpointMonospacedFont(.body)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    } header: {
                        Text(LocalizedStringKey("rlva.audit.active_restrictions_by_object"))
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                .linkpointFormSurface()
                .linkpointFont(.body)
                .navigationTitle("RLVa Audit")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                            .frame(minHeight: 48)
                            .accessibilityLabel("Close RLVa audit")
                            .accessibilityIdentifier("rlva_audit_close_button")
                    }
                }
            }
            .accessibilityIdentifier("rlva_audit_sheet")
        }
    }
#endif

// RlvaAuditSheetView.swift — Dedicated RLVa restriction audit sheet backed by
// `CommerceInventoryStore.rlvaRestrictions`, presented from `WorldToolsMenu`.

#if canImport(UIKit)
    import SwiftUI

    /// Displays the live RLVa enabled state, capability gates, and active
    /// per-object restrictions from `CommerceInventoryStore.rlvaRestrictions`.
    struct RlvaAuditSheetView: View {
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(\.dismiss) private var dismiss
        @Environment(\.locale) private var locale

        private var snapshot: RlvaAuditSnapshot {
            RlvaAuditPolicy.snapshot(from: commerceInventoryStore.rlvaRestrictions)
        }

        var body: some View {
            NavigationStack {
                List {
                    Section {
                        LabeledContent(
                            L10n.Shell.Rlva.rlvaStatus.key,
                            value: snapshot.enabled
                                ? L10n.Shell.Common.enabled.localized(in: locale)
                                : L10n.Shell.Common.disabled.localized(in: locale)
                        )
                        LabeledContent(L10n.Shell.Rlva.activeRestrictions.key, value: "\(snapshot.totalRestrictionCount)")
                        LabeledContent(L10n.Shell.Rlva.issuingObjects.key, value: "\(snapshot.objectGroups.count)")
                        if snapshot.visionSphereActive {
                            LabeledContent(
                                L10n.Shell.Rlva.visionSphere.key,
                                value: L10n.Shell.Common.active.localized(in: locale)
                            )
                        }
                    } header: {
                        Text(L10n.Shell.Rlva.overview.key)
                            .accessibilityAddTraits(.isHeader)
                    }

                    Section {
                        ForEach(snapshot.gates) { gate in
                            LabeledContent(
                                gate.label,
                                value: gate.allowed
                                    ? L10n.Shell.Rlva.allowed.localized(in: locale)
                                    : L10n.Shell.Rlva.restricted.localized(in: locale)
                            )
                        }
                    } header: {
                        Text(L10n.Shell.Rlva.capabilityGates.key)
                            .accessibilityAddTraits(.isHeader)
                    }

                    Section {
                        if snapshot.objectGroups.isEmpty {
                            Text(L10n.Shell.Rlva.noActiveRestrictions.key)
                                .linkpointFont(.subheadline)
                                .foregroundStyle(.secondary)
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
                        Text(L10n.Shell.Rlva.activeRestrictionsByObject.key)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                .linkpointFormSurface()
                .linkpointFont(.body)
                .navigationTitle(L10n.Shell.Rlva.auditTitle.key)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Common.close.key) { dismiss() }
                            .frame(minHeight: 48)
                            .accessibilityIdentifier("rlva_audit_close_button")
                    }
                }
            }
            .accessibilityIdentifier("rlva_audit_sheet")
        }
    }
#endif

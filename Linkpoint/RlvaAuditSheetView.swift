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
        @Environment(\.locale) private var locale

        private var snapshot: RlvaAuditSnapshot {
            WorldViewportActionCoordinator.rlvaAuditSnapshot(
                from: commerceInventoryStore.rlvaRestrictions
            )
        }

        private var rlvaEnabledBinding: Binding<Bool> {
            Binding(
                get: { commerceInventoryStore.rlvaRestrictions.enabled },
                set: { commerceInventoryStore.setRlvaEnabled($0) }
            )
        }

        var body: some View {
            NavigationStack {
                List {
                    Section {
                        HStack(alignment: .center, spacing: 12) {
                            Image(systemName: snapshot.enabled ? "lock.shield.fill" : "lock.open")
                                .foregroundStyle(snapshot.enabled ? .orange : .secondary)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(
                                    snapshot.enabled
                                        ? L10n.Shell.Common.enabled.localized(in: locale)
                                        : L10n.Shell.Common.disabled.localized(in: locale)
                                )
                                .linkpointFont(.headline)
                                .accessibilityIdentifier("rlva_audit_live_status_header")
                                Text(L10n.Shell.Rlva.enableRlvaDescription.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)

                        Toggle(isOn: rlvaEnabledBinding) {
                            Text(L10n.Shell.Rlva.enableRlva.key)
                                .linkpointFont(.body)
                        }
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("rlva_audit_enable_toggle")

                        Button(role: .destructive) {
                            commerceInventoryStore.clearAllRlvaRestrictions()
                        } label: {
                            Label(L10n.Shell.Rlva.emergencyClearAll.key, systemImage: "xmark.shield.fill")
                                .linkpointFont(.body)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        }
                        .accessibilityIdentifier("rlva_audit_emergency_clear_button")

                        if snapshot.enabled {
                            Button(role: .destructive) {
                                commerceInventoryStore.setRlvaEnabled(false)
                            } label: {
                                Label(L10n.Shell.Rlva.disableAndClear.key, systemImage: "power")
                                    .linkpointFont(.body)
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            }
                            .accessibilityIdentifier("rlva_audit_disable_and_clear_button")
                        }
                    } header: {
                        Text(L10n.Shell.Rlva.controls.key)
                            .accessibilityAddTraits(.isHeader)
                    }

                    Section {
                        LabeledContent(
                            L10n.Shell.Rlva.rlvaStatus.key,
                            value: snapshot.enabled
                                ? L10n.Shell.Common.enabled.localized(in: locale)
                                : L10n.Shell.Common.disabled.localized(in: locale)
                        )
                        .accessibilityIdentifier("rlva_audit_status_row")
                        LabeledContent(L10n.Shell.Rlva.activeRestrictions.key, value: "\(snapshot.totalRestrictionCount)")
                            .accessibilityIdentifier("rlva_audit_count_row")
                        LabeledContent(L10n.Shell.Rlva.issuingObjects.key, value: "\(snapshot.objectGroups.count)")
                            .accessibilityIdentifier("rlva_audit_object_count_row")
                        if snapshot.visionSphereActive {
                            LabeledContent(
                                L10n.Shell.Rlva.visionSphere.key,
                                value: L10n.Shell.Common.active.localized(in: locale)
                            )
                            .accessibilityIdentifier("rlva_audit_sphere_count_row")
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
                            .accessibilityLabel(L10n.Shell.Rlva.closeAuditA11y.key)
                            .accessibilityIdentifier("rlva_audit_close_button")
                    }
                }
            }
            .accessibilityIdentifier("rlva_audit_sheet")
        }
    }
#endif

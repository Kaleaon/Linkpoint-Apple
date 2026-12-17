// ViewerUriSheets.swift — App-only SwiftUI sheets for hydrated group
// profiles (`secondlife:///app/group/...`) and informational parcel /
// objectim detail views (`secondlife:///app/parcel/...`,
// `secondlife:///app/objectim/...`).

import SwiftUI

struct ViewerUriGroupProfileSheet: View {
    @Environment(\.locale) private var locale
    @Environment(ViewerUriRouter.self) private var viewerUriRouter
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.dismiss) private var dismiss

    let initialPresentation: ViewerUriGroupProfilePresentation

    private var activePresentation: ViewerUriGroupProfilePresentation {
        if let active = viewerUriRouter.presentedGroupProfile,
           active.id == initialPresentation.id {
            return active
        }
        return initialPresentation
    }

    var body: some View {
        let presentation = activePresentation
        let group = presentation.group
        let titleText = group.name.isEmpty ? group.id.uuidString : group.name
        let memberCountText = "\(group.memberCount)"
        let roleCountText = "\(group.roleCount)"
        let feeText = group.membershipFee > 0 ? "L$\(group.membershipFee)" : "Free"
        let enrollmentText = group.openEnrollment ? "Open" : "Closed"
        let memberLabel = "Members"
        let roleLabel = "Roles"
        let enrollmentLabel = "Enrollment"
        let feeLabel = "Fee"
        let uuidLabel = "UUID"
        let founderLabel = "Founder"

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(titleText)
                        .linkpointFont(.title2, weight: .semibold)
                        .linkpointHeading(.h2)

                    if presentation.isLoading {
                        AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
                            .padding(.vertical, 8)
                    } else if let errorMessage = presentation.errorMessage, !errorMessage.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(errorMessage)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                            Button(L10n.Common.retry.key) {
                                viewerUriRouter.retryGroupProfileHydration(using: teleportStore)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: CGFloat(InlineChatLinkParser.minimumTapTargetPoints))
                            .accessibilityIdentifier("viewer_uri_group_retry")
                        }
                    }

                    if !group.charter.isEmpty {
                        Text(group.charter)
                            .linkpointFont(.body)
                    }

                    LabeledContent(uuidLabel, value: group.id.uuidString)
                        .linkpointFont(.footnote)
                    LabeledContent(memberLabel, value: memberCountText)
                        .linkpointFont(.body)
                    LabeledContent(roleLabel, value: roleCountText)
                        .linkpointFont(.body)
                    LabeledContent(enrollmentLabel, value: enrollmentText)
                        .linkpointFont(.body)
                    LabeledContent(feeLabel, value: feeText)
                        .linkpointFont(.body)
                    if let founderName = group.founderName, !founderName.isEmpty {
                        LabeledContent(founderLabel, value: founderName)
                            .linkpointFont(.body)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(titleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) {
                        viewerUriRouter.dismissPresentedGroupProfile()
                        dismiss()
                    }
                    .frame(minHeight: CGFloat(InlineChatLinkParser.minimumTapTargetPoints))
                }
            }
        }
        .accessibilityIdentifier("viewer_uri_group_profile_sheet")
    }
}

struct ViewerUriDetailSheet: View {
    @Environment(\.locale) private var locale
    @Environment(ViewerUriRouter.self) private var viewerUriRouter
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.dismiss) private var dismiss

    let initialDetail: ViewerUriDetailPresentation

    private var activeDetail: ViewerUriDetailPresentation {
        if let active = viewerUriRouter.presentedDetail,
           active.id == initialDetail.id {
            return active
        }
        return initialDetail
    }

    var body: some View {
        let detail = activeDetail
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch detail {
                    case .parcel(let parcel):
                        parcelBody(parcel)
                    case .objectIm(let object):
                        objectBody(object)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(sheetTitle(for: detail))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) {
                        viewerUriRouter.dismissPresentedDetail()
                        dismiss()
                    }
                    .frame(minHeight: CGFloat(InlineChatLinkParser.minimumTapTargetPoints))
                }
            }
        }
        .accessibilityIdentifier("viewer_uri_detail_sheet")
    }

    private func sheetTitle(for detail: ViewerUriDetailPresentation) -> String {
        switch detail {
        case .parcel(let parcel):
            return parcel.name ?? "Parcel"
        case .objectIm(let object):
            return object.name ?? "Object"
        }
    }

    @ViewBuilder
    private func parcelBody(_ parcel: ViewerUriParcelDetails) -> some View {
        let headingText = parcel.name ?? "Parcel"
        let uuidLabel = "Parcel UUID"
        let regionLabel = "Region"
        let locationLabel = "Location"

        Text(headingText)
            .linkpointFont(.title2, weight: .semibold)
            .linkpointHeading(.h2)

        if parcel.isLoading {
            AccessibleLoadingRow(L10n.Common.loading.localized(in: locale))
                .padding(.vertical, 8)
        }

        if let descriptionText = parcel.descriptionText, !descriptionText.isEmpty {
            Text(descriptionText)
                .linkpointFont(.body)
        }

        LabeledContent(uuidLabel, value: parcel.parcelId.uuidString)
            .linkpointFont(.footnote)

        if let regionName = parcel.regionName, !regionName.isEmpty {
            LabeledContent(regionLabel, value: regionName)
                .linkpointFont(.body)
        }

        if let slurl = parcel.slurl {
            LabeledContent(locationLabel, value: slurl.toDisplayLabel())
                .linkpointFont(.body)
            Button(L10n.Shell.AppShell.teleportAction.key) {
                viewerUriRouter.dismissPresentedDetail()
                dismiss()
                _ = lifecycleStore.handleExternalSlurl("secondlife:///app/teleport/\(slurl.toCoordinatePath())")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(minHeight: CGFloat(InlineChatLinkParser.minimumTapTargetPoints))
            .accessibilityIdentifier("viewer_uri_parcel_teleport")
        }

        if let fallback = parcel.fallbackMessage, !fallback.isEmpty {
            Text(fallback)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func objectBody(_ object: ViewerUriObjectDetails) -> some View {
        let headingText = object.name ?? "Object"
        let uuidLabel = "Object UUID"
        let ownerLabel = object.groupOwned ? "Group Owner" : "Owner"
        let locationLabel = "Location"

        Text(headingText)
            .linkpointFont(.title2, weight: .semibold)
            .linkpointHeading(.h2)

        LabeledContent(uuidLabel, value: object.objectId.uuidString)
            .linkpointFont(.footnote)

        if let ownerDisplay = object.ownerName ?? object.ownerId?.uuidString {
            LabeledContent(ownerLabel, value: ownerDisplay)
                .linkpointFont(.body)
        }

        if let slurlText = object.slurl, !slurlText.isEmpty {
            LabeledContent(locationLabel, value: object.destination?.toDisplayLabel() ?? slurlText)
                .linkpointFont(.body)
        }

        if let destination = object.destination {
            Button(L10n.Shell.AppShell.teleportAction.key) {
                viewerUriRouter.dismissPresentedDetail()
                dismiss()
                _ = lifecycleStore.handleExternalSlurl("secondlife:///app/teleport/\(destination.toCoordinatePath())")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(minHeight: CGFloat(InlineChatLinkParser.minimumTapTargetPoints))
            .accessibilityIdentifier("viewer_uri_object_teleport")
        }

        Text(object.fallbackMessage)
            .linkpointFont(.footnote)
            .foregroundStyle(.secondary)
    }
}

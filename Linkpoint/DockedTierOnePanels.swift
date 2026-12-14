// Linkpoint for iOS — Tier-1 native docked panels & wrappers.
//
// Wires the 6 Tier-1 panels into `DockedSessionHost.panelBuilders(session:)`:
// - `animation_override`: `DockedAnimationOverridePanelView` wrapping `ClientAoSettingsView`
// - `profile`: `DockedProfilePanelView` wrapping `ResidentProfileSheet`
// - `notices`: `NoticesPanelView` combining `lifecycleStore.viewerNotices` and `socialChatStore.groupNotices`
// - `teleport`: `TeleportPanelView` backed by `TeleportStore` and `CommerceInventoryStore.landmarks()`
// - `objects`: `ObjectsPanelView` backed by `CommerceInventoryStore.nearbyObjects()`
// - `parcel`: `ParcelPanelView` backed by current region/minimap state and `LocalRegionRuntime`

import SwiftUI

// MARK: - Animation Override Docked Wrapper

struct DockedAnimationOverridePanelView: View {
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter

    var body: some View {
        ClientAoSettingsView(
            store: clientAoStore,
            adapter: clientAoAdapter,
            embeddedInNavigationStack: true
        )
    }
}

// MARK: - Profile Docked Wrapper

struct DockedProfilePanelView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let session: ConnectedSession

    private var resolvedTarget: ResidentProfileTarget? {
        if let target = socialChatStore.profileTarget {
            return target
        }
        if let selfId = lifecycleStore.selfId {
            let name = lifecycleStore.signedInDisplayName ?? session.displayName
            return ResidentProfileTarget(id: selfId, name: name)
        }
        if let sessionAgentId = UUID(uuidString: session.agentId) {
            return ResidentProfileTarget(id: sessionAgentId, name: session.displayName)
        }
        return nil
    }

    var body: some View {
        if let target = resolvedTarget {
            ResidentProfileSheet(target: target)
        } else {
            NavigationStack {
                List {
                    Section(L10n.Shell.Docked.profileTitle.key) {
                        UnavailableCapabilityRow(
                            title: L10n.Shell.Docked.profileUnavailableTitle.localized(in: locale),
                            detail: L10n.Shell.Docked.profileUnavailableDetail.localized(in: locale),
                            systemImage: "person.crop.circle",
                            statusLabel: L10n.Shell.Docked.unavailable.localized(in: locale)
                        )
                    }
                }
                .linkpointFormSurface()
                .linkpointFont(.body)
                .navigationTitle(L10n.Shell.Docked.profileTitle.key)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Shell.Common.done.key) { dismiss() }
                            .frame(minHeight: 44)
                    }
                }
            }
            .accessibilityIdentifier("docked_profile_empty_state")
        }
    }
}

// MARK: - Notices Panel

struct NoticesPanelView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale

    var body: some View {
        List {
            Section {
                if lifecycleStore.viewerNotices.isEmpty {
                    Text(L10n.Shell.Docked.noViewerNotices.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(lifecycleStore.viewerNotices) { notice in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: notice.isDisconnect
                                    ? "wifi.slash"
                                    : "exclamationmark.triangle.fill")
                                    .foregroundStyle(notice.isDisconnect ? .red : .orange)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(LocalizedStringKey(
                                        notice.isDisconnect
                                            ? "shell.notice.disconnected_title"
                                            : "shell.notice.banner_title"
                                    ))
                                    .linkpointFont(.subheadline)
                                    .fontWeight(.semibold)
                                    Text(notice.message)
                                        .linkpointFont(.body)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(notice.receivedAt, format: .dateTime.hour().minute())
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            HStack {
                                Spacer()
                                Button(LocalizedStringKey("common.dismiss")) {
                                    lifecycleStore.dismissViewerNotice(id: notice.id)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                                .accessibilityLabel(Text(LocalizedStringKey("notices.dismiss")))
                                .accessibilityIdentifier("notices_panel_dismiss_\(notice.id.uuidString)")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text(
                    L10n.Shell.Docked.viewerNoticesCount.formatted(
                        in: locale,
                        values: ["count": "\(lifecycleStore.viewerNotices.count)"]
                    )
                )
                .accessibilityAddTraits(.isHeader)
            }

            Section {
                if socialChatStore.groupNotices.isEmpty {
                    Text(L10n.Shell.Docked.noGroupNotices.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(socialChatStore.groupNotices) { notice in
                        GroupNoticeCardView(notice: notice, showGroupName: true)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                            .listRowSeparator(.hidden)
                    }
                }
            } header: {
                Text(
                    L10n.Shell.Docked.groupNoticesCount.formatted(
                        in: locale,
                        values: ["count": "\(socialChatStore.groupNotices.count)"]
                    )
                )
                .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .accessibilityIdentifier("docked_notices_panel")
    }
}

// MARK: - Teleport Panel

struct TeleportPanelView: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @EnvironmentObject private var navigationCoordinator: NavigationCoordinator
    @Environment(\.locale) private var locale

    let session: ConnectedSession

    @State private var destinationInput: String = ""
    @State private var coordX: Int = 128
    @State private var coordY: Int = 128
    @State private var coordZ: Int = 30
    @State private var landmarks: [TextModeLandmark] = []
    @State private var statusMessage: String?

    private var currentRegionLabel: String {
        if let name = teleportStore.minimapSnapshot?.regionName, !name.isEmpty {
            return name
        }
        if let name = lifecycleStore.activeShellSession?.regionName, !name.isEmpty {
            return name
        }
        if let name = session.regionName, !name.isEmpty {
            return name
        }
        return L10n.Shell.Docked.unknownRegion.localized(in: locale)
    }

    private var currentPositionLabel: String {
        guard let pos = teleportStore.minimapSnapshot?.selfPosition else {
            return L10n.Shell.Docked.unavailable.localized(in: locale)
        }
        return "\(Int(pos.x.rounded())), \(Int(pos.y.rounded())), \(Int(pos.z.rounded()))"
    }

    private var canSubmitDestination: Bool {
        !destinationInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && teleportStore.isSessionConnected
    }

    var body: some View {
        List {
            if let activeTeleport = navigationCoordinator.teleportSession ?? teleportStore.teleportSession {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(activeTeleport.destination)
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                            Spacer()
                            if activeTeleport.phase != .completed && activeTeleport.phase != .failed {
                                ProgressView()
                                    .accessibilityHidden(true)
                            }
                        }
                        Text(activeTeleport.statusText)
                            .linkpointFont(.footnote)
                            .foregroundStyle(activeTeleport.phase == .failed ? .red : .secondary)
                            .linkpointPoliteStatus("\(activeTeleport.destination): \(activeTeleport.statusText)")
                        HStack(spacing: 8) {
                            if activeTeleport.phase == .failed {
                                Button(L10n.Common.retry.key) {
                                    if navigationCoordinator.teleportSession != nil {
                                        navigationCoordinator.retryTeleport()
                                    } else {
                                        teleportStore.retryTeleport(isConnected: teleportStore.isSessionConnected)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .frame(minHeight: 44)
                            }
                            Button(L10n.Common.cancel.key) {
                                navigationCoordinator.cancelTeleport()
                                teleportStore.cancelTeleportSession()
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(L10n.Shell.Docked.teleportProgress.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }

            Section {
                LabeledContent(L10n.Shell.Docked.region.key, value: currentRegionLabel)
                LabeledContent(L10n.Shell.Docked.coordinates.key, value: currentPositionLabel)
                HStack(spacing: 8) {
                    Button {
                        if teleportStore.isSessionConnected {
                            navigationCoordinator.teleportHome()
                            statusMessage = L10n.Shell.Docked.teleportingHome.localized(in: locale)
                        } else {
                            statusMessage = L10n.Shell.Docked.notConnected.localized(in: locale)
                        }
                    } label: {
                        Label(L10n.Shell.Docked.home.key, systemImage: "house.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!teleportStore.isSessionConnected)
                    .accessibilityLabel(L10n.Shell.Docked.teleportHomeA11y.key)

                    Button {
                        navigationCoordinator.teleportBack()
                    } label: {
                        Label(L10n.Shell.Docked.back.key, systemImage: "chevron.backward")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!navigationCoordinator.canGoBack)
                    .accessibilityLabel(L10n.Shell.Docked.teleportBackHistoryA11y.key)

                    Button {
                        navigationCoordinator.teleportForward()
                    } label: {
                        Label(L10n.Shell.Docked.forward.key, systemImage: "chevron.forward")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!navigationCoordinator.canGoForward)
                    .accessibilityLabel(L10n.Shell.Docked.teleportForwardHistoryA11y.key)
                }
            } header: {
                Text(L10n.Shell.Docked.currentLocationHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                TextField(L10n.Shell.Docked.regionOrSlurl.key, text: $destinationInput)
                    .frame(minHeight: 44)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel(L10n.Shell.Docked.destinationSlurlA11y.key)
                    .onSubmit { submitDestination() }

                Stepper(
                    L10n.Shell.Docked.coordX.formatted(in: locale, values: ["value": "\(coordX)"]),
                    value: $coordX,
                    in: 0 ... 255
                )
                .frame(minHeight: 44)
                Stepper(
                    L10n.Shell.Docked.coordY.formatted(in: locale, values: ["value": "\(coordY)"]),
                    value: $coordY,
                    in: 0 ... 255
                )
                .frame(minHeight: 44)
                Stepper(
                    L10n.Shell.Docked.coordZ.formatted(in: locale, values: ["value": "\(coordZ)"]),
                    value: $coordZ,
                    in: 0 ... 4096
                )
                .frame(minHeight: 44)

                Button {
                    submitDestination()
                } label: {
                    Label(L10n.Shell.Docked.teleport.key, systemImage: "location.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSubmitDestination)
                .accessibilityLabel(L10n.Shell.Docked.teleportToDestinationA11y.key)
            } header: {
                Text(L10n.Shell.Docked.teleportToRegionHeader.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if landmarks.isEmpty {
                    Text(L10n.Shell.Docked.noLandmarksLoaded.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(landmarks) { landmark in
                        Button {
                            navigationCoordinator.teleportToLandmark(id: landmark.id, name: landmark.name)
                            statusMessage = L10n.Shell.Docked.teleportingTo.formatted(
                                in: locale,
                                values: ["name": landmark.name]
                            )
                        } label: {
                            HStack {
                                Image(systemName: "mappin.and.ellipse")
                                    .accessibilityHidden(true)
                                Text(landmark.name)
                                    .linkpointFont(.body)
                                Spacer()
                            }
                            .frame(minHeight: 44)
                        }
                        .disabled(!teleportStore.isSessionConnected)
                        .accessibilityLabel(
                            L10n.Shell.Docked.teleportToLandmarkA11y.formatted(
                                in: locale,
                                values: ["name": landmark.name]
                            )
                        )
                    }
                }
                Button {
                    refreshLandmarks()
                } label: {
                    Label(L10n.Shell.Docked.refreshLandmarks.key, systemImage: "arrow.clockwise")
                        .frame(minHeight: 44)
                }
                .accessibilityLabel(L10n.Shell.Docked.refreshLandmarksA11y.key)
            } header: {
                Text(L10n.Shell.Docked.landmarksCount.formatted(in: locale, values: ["count": "\(landmarks.count)"]))
                    .accessibilityAddTraits(.isHeader)
            }

            let historyEntries = Array(navigationCoordinator.teleportHistory.backStack.reversed())
            if !historyEntries.isEmpty {
                Section {
                    ForEach(Array(historyEntries.enumerated()), id: \.offset) { _, record in
                        Button {
                            if !record.regionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                navigationCoordinator.teleport(to: .namedRegion(
                                    regionName: record.regionName,
                                    x: record.x,
                                    y: record.y,
                                    z: record.z,
                                    gridHost: nil
                                ))
                            } else if record.regionHandle != 0 {
                                navigationCoordinator.teleport(to: .regionHandle(
                                    handle: UInt64(bitPattern: record.regionHandle),
                                    x: record.x,
                                    y: record.y,
                                    z: record.z,
                                    label: record.displayLabel
                                ))
                            }
                            statusMessage = L10n.Shell.Docked.teleportingTo.formatted(
                                in: locale,
                                values: ["name": record.displayLabel]
                            )
                        } label: {
                            HStack {
                                Text(record.displayLabel)
                                    .linkpointFont(.body)
                                Spacer()
                            }
                            .frame(minHeight: 44)
                        }
                        .disabled(!teleportStore.isSessionConnected)
                        .accessibilityLabel(
                            L10n.Shell.Docked.teleportToNameA11y.formatted(
                                in: locale,
                                values: ["name": record.displayLabel]
                            )
                        )
                    }
                } header: {
                    Text(
                        L10n.Shell.Docked.recentHistoryCount.formatted(
                            in: locale,
                            values: ["count": "\(historyEntries.count)"]
                        )
                    )
                    .accessibilityAddTraits(.isHeader)
                }
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(statusMessage)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear { refreshLandmarks() }
        .accessibilityIdentifier("docked_teleport_panel")
    }

    private func refreshLandmarks() {
        landmarks = commerceInventoryStore.landmarks()
    }

    private func submitDestination() {
        let trimmed = destinationInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let parsedSlurl = SlurlParser.parse(trimmed) {
            navigationCoordinator.teleportToSlurl(parsedSlurl)
            statusMessage = L10n.Shell.Docked.teleportingToCoords.formatted(
                in: locale,
                values: [
                    "region": parsedSlurl.region,
                    "x": "\(parsedSlurl.x)",
                    "y": "\(parsedSlurl.y)",
                    "z": "\(parsedSlurl.z)",
                ]
            )
        } else {
            navigationCoordinator.teleport(to: .namedRegion(
                regionName: trimmed,
                x: Float(coordX),
                y: Float(coordY),
                z: Float(coordZ),
                gridHost: nil
            ))
            statusMessage = L10n.Shell.Docked.teleportingToCoords.formatted(
                in: locale,
                values: [
                    "region": trimmed,
                    "x": "\(coordX)",
                    "y": "\(coordY)",
                    "z": "\(coordZ)",
                ]
            )
        }
    }
}

// MARK: - Objects Panel

private enum ObjectsPanelFilter: String, CaseIterable, Identifiable {
    case all
    case objects
    case avatars
    case animesh

    var id: String { rawValue }

    var titleKey: L10nKey {
        switch self {
        case .all: return L10n.Shell.Docked.filterAll
        case .objects: return L10n.Shell.Docked.filterObjects
        case .avatars: return L10n.Shell.Docked.filterAvatars
        case .animesh: return L10n.Shell.Docked.filterAnimesh
        }
    }
}

struct ObjectsPanelView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale

    @State private var objects: [TextModeObject] = []
    @State private var filter: ObjectsPanelFilter = .all
    @State private var statusMessage: String?

    private var filteredObjects: [TextModeObject] {
        switch filter {
        case .all:
            return objects
        case .objects:
            return objects.filter { !$0.isAvatar }
        case .avatars:
            return objects.filter(\.isAvatar)
        case .animesh:
            return objects.filter(\.isAnimeshRoot)
        }
    }

    var body: some View {
        List {
            Section {
                Picker(L10n.Shell.Docked.filter.key, selection: $filter) {
                    ForEach(ObjectsPanelFilter.allCases) { choice in
                        Text(choice.titleKey.key).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityLabel(L10n.Shell.Docked.filterNearbyObjectsA11y.key)

                Button {
                    refreshObjects()
                } label: {
                    Label(L10n.Shell.Docked.refreshNearbyObjects.key, systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.Docked.refreshNearbyObjectsA11y.key)
            }

            Section {
                if filteredObjects.isEmpty {
                    Text(
                        objects.isEmpty
                            ? L10n.Shell.Docked.noNearbyObjects.localized(in: locale)
                            : L10n.Shell.Docked.noObjectsMatchFilter.formatted(
                                in: locale,
                                values: ["filter": filter.titleKey.localized(in: locale).lowercased()]
                            )
                    )
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
                } else {
                    ForEach(filteredObjects) { object in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(
                                    L10n.Shell.Docked.objectWithId.formatted(
                                        in: locale,
                                        values: ["id": "\(object.localId)"]
                                    )
                                )
                                .linkpointFont(.body)
                                .fontWeight(.medium)
                                Spacer()
                                if object.isAvatar {
                                    Text(L10n.Shell.Docked.avatar.key)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if object.isAnimeshRoot {
                                    Text(L10n.Shell.Docked.filterAnimesh.key)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if let fullId = object.fullId, !fullId.isEmpty {
                                Text(fullId)
                                    .linkpointFont(.caption, design: .monospaced)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            HStack(spacing: 8) {
                                Button(L10n.Shell.Docked.touch.key) {
                                    commerceInventoryStore.touchObject(localId: object.localId)
                                    statusMessage = L10n.Shell.Docked.touchedObject.formatted(
                                        in: locale,
                                        values: ["id": "\(object.localId)"]
                                    )
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                                .accessibilityLabel(
                                    L10n.Shell.Docked.touchObjectA11y.formatted(
                                        in: locale,
                                        values: ["id": "\(object.localId)"]
                                    )
                                )

                                Button(L10n.Shell.Docked.grab.key) {
                                    commerceInventoryStore.grabObject(localId: object.localId)
                                    statusMessage = L10n.Shell.Docked.grabbedObject.formatted(
                                        in: locale,
                                        values: ["id": "\(object.localId)"]
                                    )
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                                .accessibilityLabel(
                                    L10n.Shell.Docked.grabObjectA11y.formatted(
                                        in: locale,
                                        values: ["id": "\(object.localId)"]
                                    )
                                )

                                Button(L10n.Shell.Docked.release.key) {
                                    commerceInventoryStore.releaseGrab(localId: object.localId)
                                    statusMessage = L10n.Shell.Docked.releasedObject.formatted(
                                        in: locale,
                                        values: ["id": "\(object.localId)"]
                                    )
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                                .accessibilityLabel(
                                    L10n.Shell.Docked.releaseObjectA11y.formatted(
                                        in: locale,
                                        values: ["id": "\(object.localId)"]
                                    )
                                )
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text(
                    L10n.Shell.Docked.nearbyObjectsCount.formatted(
                        in: locale,
                        values: ["count": "\(filteredObjects.count)"]
                    )
                )
                .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(L10n.Shell.Docked.nearbyObjectsFooter.key)
                    .linkpointFont(.footnote)
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(statusMessage)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear { refreshObjects() }
        .accessibilityIdentifier("docked_objects_panel")
    }

    private func refreshObjects() {
        objects = commerceInventoryStore.nearbyObjects()
        statusMessage = L10n.Shell.Docked.loadedNearbyObjects.formatted(
            in: locale,
            values: ["count": "\(objects.count)"]
        )
    }
}

// MARK: - Parcel Panel

struct ParcelPanelView: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.locale) private var locale
    @StateObject private var localRegionRuntime = LocalRegionRuntime()

    let session: ConnectedSession

    private var regionName: String {
        if let name = teleportStore.minimapSnapshot?.regionName, !name.isEmpty {
            return name
        }
        if let name = lifecycleStore.activeShellSession?.regionName, !name.isEmpty {
            return name
        }
        if let name = session.regionName, !name.isEmpty {
            return name
        }
        return L10n.Shell.Docked.unknownRegion.localized(in: locale)
    }

    private var positionText: String {
        guard let pos = teleportStore.minimapSnapshot?.selfPosition else {
            return L10n.Shell.Docked.unavailable.localized(in: locale)
        }
        return "(\(Int(pos.x.rounded())), \(Int(pos.y.rounded())), \(Int(pos.z.rounded())))"
    }

    private var localRegionStatusText: String {
        switch localRegionRuntime.status {
        case .stopped:
            return L10n.Shell.Docked.localRegionStopped.localized(in: locale)
        case .starting:
            return L10n.Shell.Docked.localRegionStarting.localized(in: locale)
        case .hosting(_, let shareable, _):
            return shareable
                ? L10n.Shell.Docked.localRegionHostingLan.localized(in: locale)
                : L10n.Shell.Docked.localRegionHostingDevice.localized(in: locale)
        case .failed(let message):
            return L10n.Shell.Docked.localRegionFailed.formatted(in: locale, values: ["message": message])
        }
    }

    var body: some View {
        List {
            Section {
                LabeledContent(L10n.Shell.Docked.region.key, value: regionName)
                if let snapshot = teleportStore.minimapSnapshot {
                    if snapshot.regionHandle != 0 {
                        LabeledContent(L10n.Shell.Docked.regionHandle.key, value: "\(snapshot.regionHandle)")
                    }
                    LabeledContent(L10n.Shell.Docked.avatarPosition.key, value: positionText)
                    LabeledContent(L10n.Shell.Docked.nearbyAvatars.key, value: "\(snapshot.markers.count)")
                    LabeledContent(
                        L10n.Shell.Docked.mapMode.key,
                        value: snapshot.isVectorGrid
                            ? L10n.Shell.Docked.vectorGrid.localized(in: locale)
                            : L10n.Shell.Docked.tileCapableGrid.localized(in: locale)
                    )
                } else {
                    LabeledContent(L10n.Shell.Docked.avatarPosition.key, value: positionText)
                }
            } header: {
                Text(L10n.Shell.Docked.currentRegion.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                UnavailableCapabilityRow(
                    title: L10n.Shell.Docked.parcelProperties.localized(in: locale),
                    detail: L10n.Shell.Docked.parcelPropertiesDetail.localized(in: locale),
                    systemImage: "map",
                    statusLabel: L10n.Shell.Docked.unavailable.localized(in: locale)
                )
            } header: {
                Text(L10n.Shell.Docked.parcelDetails.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                LabeledContent(L10n.Shell.Docked.localRegion.key, value: localRegionStatusText)
                LabeledContent(
                    L10n.Shell.Docked.accessMode.key,
                    value: localRegionRuntime.settings.shareable
                        ? L10n.Shell.Docked.shareOnLan.localized(in: locale)
                        : L10n.Shell.Docked.deviceOnly.localized(in: locale)
                )
            } header: {
                Text(L10n.Shell.Docked.onDeviceLocalRegion.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(L10n.Shell.Docked.onDeviceLocalRegionFooter.key)
                    .linkpointFont(.footnote)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .accessibilityIdentifier("docked_parcel_panel")
    }
}

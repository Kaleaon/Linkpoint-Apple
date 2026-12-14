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
                    Section("Profile") {
                        UnavailableCapabilityRow(
                            title: "Resident profile unavailable",
                            detail: "Sign in to a live session or select a resident from chat, friends, or groups to inspect a profile.",
                            systemImage: "person.crop.circle"
                        )
                    }
                }
                .linkpointFormSurface()
                .linkpointFont(.body)
                .navigationTitle("Profile")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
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

    @Environment(\.locale) private var locale
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore

    var body: some View {
        List {
            Section {
                if lifecycleStore.viewerNotices.isEmpty {
                    Text(LocalizedStringKey("docked.notices.empty"))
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
                Text(AppLocalization.string("docked.notices.viewer_header_count", locale: locale, placeholders: ["count": "\(lifecycleStore.viewerNotices.count)"]))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if socialChatStore.groupNotices.isEmpty {
                    Text(LocalizedStringKey("social_info_no_group_notices_received_during"))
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
                Text(AppLocalization.string("docked.notices.group_header_count", locale: locale, placeholders: ["count": "\(socialChatStore.groupNotices.count)"]))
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

    @Environment(\.locale) private var locale
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @EnvironmentObject private var navigationCoordinator: NavigationCoordinator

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
        return "Unknown region"
    }

    private var currentPositionLabel: String {
        guard let pos = teleportStore.minimapSnapshot?.selfPosition else {
            return "Unavailable"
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
                                Button("Retry") {
                                    if navigationCoordinator.teleportSession != nil {
                                        navigationCoordinator.retryTeleport()
                                    } else {
                                        teleportStore.retryTeleport(isConnected: teleportStore.isSessionConnected)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .frame(minHeight: 44)
                            }
                            Button("Cancel") {
                                navigationCoordinator.cancelTeleport()
                                teleportStore.cancelTeleportSession()
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(LocalizedStringKey("docked.teleport_progress"))
                        .accessibilityAddTraits(.isHeader)
                }
            }

            Section {
                LabeledContent("Region", value: currentRegionLabel)
                LabeledContent("Coordinates", value: currentPositionLabel)
                HStack(spacing: 8) {
                    Button {
                        if teleportStore.isSessionConnected {
                            navigationCoordinator.teleportHome()
                            statusMessage = "Teleporting Home…"
                        } else {
                            statusMessage = "Not connected to Second Life."
                        }
                    } label: {
                        Label("Home", systemImage: "house.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!teleportStore.isSessionConnected)
                    .accessibilityLabel("Teleport Home")

                    Button {
                        navigationCoordinator.teleportBack()
                    } label: {
                        Label("Back", systemImage: "chevron.backward")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!navigationCoordinator.canGoBack)
                    .accessibilityLabel("Teleport back in history")

                    Button {
                        navigationCoordinator.teleportForward()
                    } label: {
                        Label("Forward", systemImage: "chevron.forward")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!navigationCoordinator.canGoForward)
                    .accessibilityLabel("Teleport forward in history")
                }
            } header: {
                Text(LocalizedStringKey("docked.current_location_quick_actions"))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                TextField("Region name or SLurl", text: $destinationInput)
                    .frame(minHeight: 44)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Destination region name or SLurl")
                    .onSubmit { submitDestination() }

                Stepper("X: \(coordX)", value: $coordX, in: 0 ... 255)
                    .frame(minHeight: 44)
                Stepper("Y: \(coordY)", value: $coordY, in: 0 ... 255)
                    .frame(minHeight: 44)
                Stepper("Z: \(coordZ)", value: $coordZ, in: 0 ... 4096)
                    .frame(minHeight: 44)

                Button {
                    submitDestination()
                } label: {
                    Label("Teleport", systemImage: "location.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSubmitDestination)
                .accessibilityLabel("Teleport to entered destination")
            } header: {
                Text(LocalizedStringKey("docked.teleport_to_region_slurl"))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if landmarks.isEmpty {
                    Text(LocalizedStringKey("docked.landmarks.empty"))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(landmarks) { landmark in
                        Button {
                            navigationCoordinator.teleportToLandmark(id: landmark.id, name: landmark.name)
                            statusMessage = "Teleporting to \(landmark.name)…"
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
                        .accessibilityLabel("Teleport to landmark \(landmark.name)")
                    }
                }
                Button {
                    refreshLandmarks()
                } label: {
                    Label("Refresh Landmarks", systemImage: "arrow.clockwise")
                        .frame(minHeight: 44)
                }
                .accessibilityLabel("Refresh inventory landmarks")
            } header: {
                Text(AppLocalization.string("docked.teleport.landmarks_count", locale: locale, placeholders: ["count": "\(landmarks.count)"]))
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
                            statusMessage = "Teleporting to \(record.displayLabel)…"
                        } label: {
                            HStack {
                                Text(record.displayLabel)
                                    .linkpointFont(.body)
                                Spacer()
                            }
                            .frame(minHeight: 44)
                        }
                        .disabled(!teleportStore.isSessionConnected)
                        .accessibilityLabel("Teleport to \(record.displayLabel)")
                    }
                } header: {
                    Text(AppLocalization.string("docked.teleport.recent_history_count", locale: locale, placeholders: ["count": "\(historyEntries.count)"]))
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
            statusMessage = "Teleporting to \(parsedSlurl.region) (\(parsedSlurl.x), \(parsedSlurl.y), \(parsedSlurl.z))…"
        } else {
            navigationCoordinator.teleport(to: .namedRegion(
                regionName: trimmed,
                x: Float(coordX),
                y: Float(coordY),
                z: Float(coordZ),
                gridHost: nil
            ))
            statusMessage = "Teleporting to \(trimmed) (\(coordX), \(coordY), \(coordZ))…"
        }
    }
}

// MARK: - Objects Panel

private enum ObjectsPanelFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case objects = "Objects"
    case avatars = "Avatars"
    case animesh = "Animesh"

    var id: String { rawValue }
}

struct ObjectsPanelView: View {

    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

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
                Picker("Filter", selection: $filter) {
                    ForEach(ObjectsPanelFilter.allCases) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityLabel("Filter nearby objects")

                Button {
                    refreshObjects()
                } label: {
                    Label("Refresh Nearby Objects", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Refresh nearby objects list")
            }

            Section {
                if filteredObjects.isEmpty {
                    Text(objects.isEmpty
                        ? "No nearby objects reported yet. Objects appear as region updates arrive."
                        : "No objects match the \(filter.rawValue.lowercased()) filter.")
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(filteredObjects) { object in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(AppLocalization.string("docked.objects.item_id", locale: locale, placeholders: ["id": "\(object.localId)"]))
                                    .linkpointFont(.body)
                                    .fontWeight(.medium)
                                Spacer()
                                if object.isAvatar {
                                    Text(LocalizedStringKey("docked.avatar"))
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if object.isAnimeshRoot {
                                    Text(LocalizedStringKey("docked.animesh"))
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
                                Button("Touch") {
                                    commerceInventoryStore.touchObject(localId: object.localId)
                                    statusMessage = "Touched object \(object.localId)."
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                                .accessibilityLabel("Touch object \(object.localId)")

                                Button("Grab") {
                                    commerceInventoryStore.grabObject(localId: object.localId)
                                    statusMessage = "Grabbed object \(object.localId)."
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                                .accessibilityLabel("Grab object \(object.localId)")

                                Button("Release") {
                                    commerceInventoryStore.releaseGrab(localId: object.localId)
                                    statusMessage = "Released object \(object.localId)."
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)
                                .accessibilityLabel("Release object \(object.localId)")
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text(AppLocalization.string("docked.objects.nearby_count", locale: locale, placeholders: ["count": "\(filteredObjects.count)"]))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(LocalizedStringKey("docked.objects.local_id_note"))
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
        statusMessage = "Loaded \(objects.count) nearby object(s)."
    }
}

// MARK: - Parcel Panel

struct ParcelPanelView: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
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
        return "Unknown region"
    }

    private var positionText: String {
        guard let pos = teleportStore.minimapSnapshot?.selfPosition else {
            return "Unavailable"
        }
        return "(\(Int(pos.x.rounded())), \(Int(pos.y.rounded())), \(Int(pos.z.rounded())))"
    }

    private var localRegionStatusText: String {
        switch localRegionRuntime.status {
        case .stopped:
            return "Stopped"
        case .starting:
            return "Starting"
        case .hosting(_, let shareable, _):
            return shareable ? "Hosting (Wi-Fi/LAN)" : "Hosting (Device only)"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Region", value: regionName)
                if let snapshot = teleportStore.minimapSnapshot {
                    if snapshot.regionHandle != 0 {
                        LabeledContent("Region Handle", value: "\(snapshot.regionHandle)")
                    }
                    LabeledContent("Avatar Position", value: positionText)
                    LabeledContent("Nearby Avatars", value: "\(snapshot.markers.count)")
                    LabeledContent(
                        "Map Mode",
                        value: snapshot.isVectorGrid ? "Vector grid" : "Tile-capable grid"
                    )
                } else {
                    LabeledContent("Avatar Position", value: positionText)
                }
            } header: {
                Text(LocalizedStringKey("docked.current_region"))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                UnavailableCapabilityRow(
                    title: "Parcel Properties",
                    detail: "Detailed parcel metadata (parcel name, owner, land flags, media URL, and access lists) is not available on iOS yet.",
                    systemImage: "map"
                )
            } header: {
                Text(LocalizedStringKey("docked.parcel_details"))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                LabeledContent("Local Region", value: localRegionStatusText)
                LabeledContent(
                    "Access Mode",
                    value: localRegionRuntime.settings.shareable ? "Share on Wi-Fi/LAN" : "Device only"
                )
            } header: {
                Text(LocalizedStringKey("docked.local_region.title"))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(LocalizedStringKey("docked.local_region.hint"))
                    .linkpointFont(.footnote)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .accessibilityIdentifier("docked_parcel_panel")
    }
}

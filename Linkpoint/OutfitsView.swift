// Linkpoint for iOS — dedicated Avatar Outfits & Wearables screen.
//
// Distinct from `AppearanceView` (the app theme & palette picker in
// `AppearanceViews.swift`). Displays live worn wearables from
// `SessionBridge.wornWearables` grouped into Body Parts and Clothing & Layers,
// deduplicated attachments from the Current Outfit Folder, and saved outfit
// folders from My Outfits (`typeDefault == 48`).

import SwiftUI

struct OutfitsView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.dismiss) private var dismiss

    @State private var loadingFolders = false

    private var bodyParts: [WornWearableInfo] {
        OutfitsPresentationLogic.bodyParts(from: bridge.wornWearables)
    }

    private var clothingLayers: [WornWearableInfo] {
        OutfitsPresentationLogic.clothingAndLayers(from: bridge.wornWearables)
    }

    private var attachments: [OutfitAttachmentInfo] {
        OutfitsPresentationLogic.wornAttachments(in: bridge.inventorySnapshot)
    }

    private var savedOutfits: [InventoryFolderInfo] {
        OutfitsPresentationLogic.savedOutfits(in: bridge.inventorySnapshot)
    }

    private var currentlyWornTotal: Int {
        OutfitsPresentationLogic.currentlyWornTotal(
            wornWearables: bridge.wornWearables,
            attachments: attachments
        )
    }

    var body: some View {
        NavigationStack {
            List {
                if let status = bridge.outfitStatusMessage, !status.isEmpty {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "info.circle")
                                .foregroundStyle(.secondary)
                            Text(status)
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button {
                                bridge.clearOutfitStatusMessage()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Dismiss outfit status")
                        }
                        .accessibilityIdentifier("outfits_status_banner")
                    }
                }

                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Currently Worn")
                                .font(.headline)
                            Text("\(currentlyWornTotal) items (\(bodyParts.count) body parts, \(clothingLayers.count) clothing, \(attachments.count) attachments)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if loadingFolders {
                            ProgressView()
                                .accessibilityLabel("Refreshing outfits")
                        }
                    }
                    .frame(minHeight: 44)
                }

                Section("Body Parts") {
                    if bodyParts.isEmpty {
                        Text("No body parts synced yet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(bodyParts) { wearable in
                            wearableRow(wearable)
                        }
                    }
                }
                .accessibilityIdentifier("outfits_body_parts_section")

                Section("Clothing & Layers") {
                    if clothingLayers.isEmpty {
                        Text("No clothing or layers currently worn.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(clothingLayers) { wearable in
                            wearableRow(wearable)
                        }
                    }
                }
                .accessibilityIdentifier("outfits_clothing_section")

                Section("Attachments") {
                    if attachments.isEmpty {
                        Text("No attachments found in Current Outfit.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(attachments) { attachment in
                            HStack(spacing: 12) {
                                Image(systemName: "cube")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(attachment.name)
                                        .font(.body)
                                        .lineLimit(1)
                                    Text(InventoryActionLogic.assetTypeLabel(attachment.assetType))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Detach") {
                                    _ = bridge.detachInventoryItem(itemId: attachment.itemId)
                                }
                                .buttonStyle(.bordered)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Detach \(attachment.name)")
                            }
                            .frame(minHeight: 44)
                        }
                    }
                }
                .accessibilityIdentifier("outfits_attachments_section")

                Section("Saved Outfits") {
                    if savedOutfits.isEmpty {
                        Text("No saved outfits found in My Outfits.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(savedOutfits) { folder in
                            HStack(spacing: 8) {
                                Image(systemName: "tshirt")
                                    .foregroundStyle(.secondary)
                                Text(folder.name)
                                    .font(.body)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button("Add") {
                                    _ = bridge.wearOutfitFolder(folderId: folder.id, replace: false)
                                }
                                .buttonStyle(.bordered)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Add outfit \(folder.name)")
                                Button("Wear") {
                                    _ = bridge.wearOutfitFolder(folderId: folder.id, replace: true)
                                }
                                .buttonStyle(.borderedProminent)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Wear outfit \(folder.name) replacing current outfit")
                            }
                            .frame(minHeight: 44)
                        }
                    }
                }
                .accessibilityIdentifier("outfits_saved_section")
            }
            .navigationTitle("Outfits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        refreshOutfitData()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Refresh outfits")
                    .accessibilityIdentifier("outfits_refresh_button")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .accessibilityIdentifier("outfits_view")
            .onAppear {
                refreshOutfitData()
            }
        }
    }

    @ViewBuilder
    private func wearableRow(_ wearable: WornWearableInfo) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(wearable.displayName)
                    .font(.body)
                    .lineLimit(1)
                if wearable.isMandatoryBodyPart {
                    Text("\(wearable.slotLabel) · Required body part")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(wearable.slotLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Take Off") {
                _ = bridge.takeOffWearable(slotCode: wearable.slotCode)
            }
            .buttonStyle(.bordered)
            .disabled(!wearable.canTakeOff)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel(
                wearable.canTakeOff
                    ? "Take off \(wearable.displayName)"
                    : "\(wearable.slotLabel) cannot be taken off"
            )
            .accessibilityHint(
                wearable.canTakeOff
                    ? "Removes this wearable from your avatar."
                    : OutfitsPresentationLogic.mandatoryRemovalMessage(for: wearable)
            )
        }
        .frame(minHeight: 44)
    }

    private func refreshOutfitData() {
        bridge.refreshWornWearables()
        bridge.refreshInventorySnapshot()
        let snapshot = bridge.inventorySnapshot
        var foldersToFetch: [UUID] = []
        if let cofId = OutfitsPresentationLogic.currentOutfitFolderId(in: snapshot) {
            foldersToFetch.append(cofId)
        }
        if let myOutfitsId = OutfitsPresentationLogic.myOutfitsFolderId(in: snapshot) {
            foldersToFetch.append(myOutfitsId)
        }
        guard !foldersToFetch.isEmpty else { return }
        loadingFolders = true
        let group = DispatchGroup()
        for folderId in foldersToFetch {
            group.enter()
            bridge.fetchInventoryFolder(id: folderId) { _ in
                group.leave()
            }
        }
        group.notify(queue: .main) {
            loadingFolders = false
            bridge.refreshInventorySnapshot()
            bridge.refreshWornWearables()
        }
    }
}

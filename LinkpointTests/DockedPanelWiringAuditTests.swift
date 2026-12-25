// DockedPanelWiringAuditTests.swift — Static coverage tests verifying that
// every panel in `LpLayoutModel.registry` plus `"chat.im"` has a live builder
// in `DockedSessionHost.panelBuilders(session:)`, that previously unmounted
// SwiftUI views have live mount sites, and that duplicate/dead chat and shell
// views stay removed.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class DockedPanelWiringAuditTests: XCTestCase {
    private func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func readLinkpointFile(_ name: String) throws -> String {
        let url = repoRoot().appendingPathComponent("Linkpoint/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Extracts every dictionary key (`"panel_id": DockedPanelBuilder`) inside
    /// `DockedSessionHost.panelBuilders(session:)`.
    private func extractPanelBuilderIds(from source: String) throws -> Set<String> {
        guard let startRange = source.range(of: "static func panelBuilders(") else {
            XCTFail("Could not find DockedSessionHost.panelBuilders in LinkpointApp.swift")
            return []
        }
        let tail = String(source[startRange.lowerBound...])
        // Stop at the end of DockedSessionHost (next top-level `private struct` or `struct`).
        let section: String
        if let endRange = tail.range(of: "private struct KeyedWorldViewportHost") {
            section = String(tail[..<endRange.lowerBound])
        } else {
            section = tail
        }

        let pattern = #""([a-z0-9_.]+)"\s*:\s*DockedPanelBuilder"#
        let regex = try NSRegularExpression(pattern: pattern)
        let nsSection = section as NSString
        let matches = regex.matches(in: section, range: NSRange(location: 0, length: nsSection.length))
        var ids = Set<String>()
        for match in matches where match.numberOfRanges >= 2 {
            ids.insert(nsSection.substring(with: match.range(at: 1)))
        }
        return ids
    }

    /// Extracts every string literal inside `DockedSessionWindow.migratedIds`.
    private func extractMigratedIds(from source: String) throws -> Set<String> {
        guard let startRange = source.range(of: "public static let migratedIds: Set<String> = [") else {
            XCTFail("Could not find DockedSessionWindow.migratedIds in DockedSessionWindow.swift")
            return []
        }
        let tail = String(source[startRange.upperBound...])
        guard let endRange = tail.range(of: "]") else {
            XCTFail("Unterminated migratedIds array in DockedSessionWindow.swift")
            return []
        }
        let arrayBody = String(tail[..<endRange.lowerBound])
        let pattern = #""([a-z0-9_.]+)""#
        let regex = try NSRegularExpression(pattern: pattern)
        let nsBody = arrayBody as NSString
        let matches = regex.matches(in: arrayBody, range: NSRange(location: 0, length: nsBody.length))
        var ids = Set<String>()
        for match in matches where match.numberOfRanges >= 2 {
            ids.insert(nsBody.substring(with: match.range(at: 1)))
        }
        return ids
    }

    func testAllRegistryPanelsAndChatImHaveBuilders() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        let wiredIds = try extractPanelBuilderIds(from: appSource)

        let registryIds = Set(LpLayoutModel.registry.map(\.id))
        let requiredIds = registryIds.union(["chat.im"])
        let missingIds = requiredIds.subtracting(wiredIds).sorted()

        XCTAssertEqual(LpLayoutModel.registry.count, 34, "Expected 34 panels in LpLayoutModel.registry")
        XCTAssertTrue(
            missingIds.isEmpty,
            "DockedSessionHost.panelBuilders(session:) is missing builders for registered panels: \(missingIds)"
        )
    }

    func testAllMigratedAndLegacyPanelsAreWired() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        let windowSource = try readLinkpointFile("DockedSessionWindow.swift")
        let wiredIds = try extractPanelBuilderIds(from: appSource)
        let migratedIds = try extractMigratedIds(from: windowSource)

        let unwiredMigrated = migratedIds.subtracting(wiredIds).sorted()
        XCTAssertTrue(
            unwiredMigrated.isEmpty,
            "DockedSessionWindow.panelLauncherEntries() would drop unwired migrated panels: \(unwiredMigrated)"
        )

        let unmigratedRegistry = Set(LpLayoutModel.registry.map(\.id)).subtracting(migratedIds)
        let unwiredLegacy = unmigratedRegistry.subtracting(wiredIds).sorted()
        XCTAssertTrue(
            unwiredLegacy.isEmpty,
            "DockedSessionView.legacyListView() would show 'Not wired' rows for: \(unwiredLegacy)"
        )
    }

    func testGridSearchMountsGroupModalActionButtonAndSegmentedBar() throws {
        let source = try readLinkpointFile("GridSearchView.swift")
        XCTAssertTrue(
            source.contains("GridSearchGroupModalView("),
            "GridSearchView.swift must mount GridSearchGroupModalView"
        )
        XCTAssertTrue(
            source.contains("SearchResultActionButton("),
            "GridSearchView.swift must mount SearchResultActionButton"
        )
        XCTAssertTrue(
            source.contains("ThemedSegmentedSubViewBar("),
            "GridSearchView.swift must mount ThemedSegmentedSubViewBar"
        )
    }

    func testShoppingAndContentsViewsAreMountedInLiveFlows() throws {
        let hostSource = try readLinkpointFile("DockedPanelHostViews.swift")
        let textModeSource = try readLinkpointFile("TextModeView.swift")

        XCTAssertTrue(
            hostSource.contains("ObjectBuySheetView("),
            "DockedPanelHostViews.swift must mount ObjectBuySheetView"
        )
        XCTAssertTrue(
            hostSource.contains("ObjectContentsWorkspaceView("),
            "DockedPanelHostViews.swift must mount ObjectContentsWorkspaceView"
        )
        XCTAssertTrue(
            textModeSource.contains("ObjectInteractionSheetView("),
            "TextModeView.swift must present ObjectInteractionSheetView"
        )
    }

    func testLocalChatCoalescerMergedAndDuplicatePanelsRemoved() throws {
        let chatScreenSource = try readLinkpointFile("ChatScreenView.swift")
        XCTAssertTrue(
            chatScreenSource.contains("ChatAnnouncementCoalescer()"),
            "ChatScreenView.swift must announce new messages through ChatAnnouncementCoalescer"
        )
        XCTAssertTrue(
            chatScreenSource.contains("parseInlineChatLinks"),
            "ChatScreenView.swift must parse inline chat links for local chat rows"
        )
        XCTAssertTrue(
            chatScreenSource.contains("markLocalChatRead()"),
            "ChatScreenView.swift must clear local chat read state via markLocalChatRead()"
        )

        let fm = FileManager.default
        let root = repoRoot()
        let retiredFiles = [
            "LocalChatPanelView.swift",
            "MessagesPanelView.swift",
            "LocalChatView.swift",
            "FriendsView.swift",
            "ResidentProfileView.swift",
        ]
        for fileName in retiredFiles {
            XCTAssertFalse(
                fm.fileExists(atPath: root.appendingPathComponent("Linkpoint/\(fileName)").path),
                "Retired duplicate \(fileName) must be removed"
            )
        }

        let pbxproj = try String(
            contentsOf: root.appendingPathComponent("Linkpoint/Linkpoint.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )
        for fileName in retiredFiles {
            XCTAssertFalse(
                pbxproj.contains(fileName),
                "project.pbxproj must not reference \(fileName)"
            )
        }

        let packageSwift = try String(
            contentsOf: root.appendingPathComponent("Package.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(packageSwift.contains("LocalChatView.swift"), "Package.swift must not reference LocalChatView.swift")
        XCTAssertFalse(packageSwift.contains("FriendsView.swift"), "Package.swift must not reference FriendsView.swift")
    }

    func testUnifiedSettingsHubAndCycle545PanelsWired() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        let bgSource = try readLinkpointFile("BackgroundSessionSettingsView.swift")
        let notifSource = try readLinkpointFile("NotificationCenterViews.swift")
        let storeSource = try readLinkpointFile("SocialChatStore.swift")

        XCTAssertTrue(appSource.contains("struct UnifiedSettingsHubView:"))
        XCTAssertTrue(appSource.contains("enum SettingsDestination:"))
        XCTAssertTrue(appSource.contains("NavigationLink(value: destination)"))
        XCTAssertTrue(appSource.contains(".navigationDestination(for: SettingsDestination.self)"))
        XCTAssertTrue(appSource.contains("FriendsScreenView("))
        XCTAssertFalse(appSource.contains("struct DockedSettingsHubView:"))
        XCTAssertFalse(appSource.contains("enum DockedSettingsSheet:"))
        XCTAssertFalse(appSource.contains("struct SettingsHubView:"))
        XCTAssertFalse(appSource.contains("enum SettingsHubSheet:"))

        XCTAssertTrue(bgSource.contains("struct NotificationsSettingsView:"))
        XCTAssertTrue(bgSource.contains("struct ConnectionBackgroundSettingsView:"))
        XCTAssertTrue(bgSource.contains("NotificationsConnectionSettingsPolicy"))

        XCTAssertTrue(notifSource.contains("NotificationsConnectionSettingsPolicy.drawerGearVisible"))
        XCTAssertTrue(notifSource.contains("NotificationsConnectionSettingsPolicy.drawerGearIdentifier"))

        XCTAssertTrue(storeSource.contains("var profileTarget: ResidentProfileTarget?"))
        XCTAssertFalse(storeSource.contains("var residentProfileTarget: ResidentProfile?"))
    }

    func testDeadConnectedViewRemovedAndRoutingPreserved() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        XCTAssertFalse(
            appSource.contains("struct ConnectedView:"),
            "Dead ConnectedView must be removed from LinkpointApp.swift"
        )
        XCTAssertTrue(
            appSource.contains("DockedSessionHost("),
            "ContentView.connectedShell(for:) must preserve DockedSessionHost routing"
        )
        XCTAssertTrue(
            appSource.contains("SessionShellHost("),
            "ContentView.connectedShell(for:) must preserve SessionShellHost routing"
        )
    }

    func testMoreHubLiveRoutesAndUpgradedDockedCreatorHostsAreWired() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        let hostSource = try readLinkpointFile("DockedPanelHostViews.swift")

        // More Hub live tool sheet routing in SessionShellHost
        XCTAssertTrue(
            appSource.contains("DockedAreaSearchPanelHost(showCloseButton: true)"),
            "SessionShellHost must route .areaSearch to DockedAreaSearchPanelHost"
        )
        XCTAssertTrue(
            appSource.contains("DockedObjectsPanelHost(showCloseButton: true)"),
            "SessionShellHost must route .objects to DockedObjectsPanelHost"
        )
        XCTAssertTrue(
            appSource.contains("MuteAndBlacklistView(initialTab: .muted, showsDoneButton: true)"),
            "SessionShellHost must route .blocked to MuteAndBlacklistView"
        )

        // Capability-gated ObjectInteractionSheetView
        XCTAssertTrue(
            hostSource.contains("commerceInventoryStore.canPreviewObjectPurchase"),
            "ObjectInteractionSheetView must gate Purchase Preview via ObjectCommerceGateway"
        )
        XCTAssertTrue(
            hostSource.contains("commerceInventoryStore.canMutateTaskInventory"),
            "ObjectInteractionSheetView must gate Contents mutations via TaskInventoryGateway"
        )

        // Upgraded DockedPhotoToolsPanelHost & DockedMaterialEditorPanelHost
        XCTAssertTrue(
            hostSource.contains("CameraView()"),
            "DockedPhotoToolsPanelHost must launch CameraView"
        )
        XCTAssertTrue(
            hostSource.contains("DirectorView()"),
            "DockedPhotoToolsPanelHost must launch DirectorView"
        )
        XCTAssertTrue(
            hostSource.contains("renderingSettingsStore.applyEepLocalPreview("),
            "DockedPhotoToolsPanelHost must drive local EEP preview via RenderingSettingsStore.applyEepLocalPreview"
        )
        XCTAssertTrue(
            hostSource.contains("SnapshotPreviewSheetView("),
            "DockedPhotoToolsPanelHost must launch SnapshotPreviewSheetView"
        )
        XCTAssertTrue(
            hostSource.contains("BuildStudioSheetView(target: target)"),
            "DockedMaterialEditorPanelHost must launch BuildStudioSheetView for nearby objects"
        )
    }

    func testViewportsConsolidatedOnWorldViewportHostView() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        let dispatcherSource = try readLinkpointFile("AppContentDispatcher.swift")
        let viewportHostSource = try readLinkpointFile("WorldViewportHostView.swift")
        let bridgeHeader = try readLinkpointFile("FilamentMetalBridge.h")

        XCTAssertTrue(
            appSource.contains("WorldViewportHostView("),
            "LinkpointApp.swift must mount WorldViewportHostView"
        )
        let keyedStart = try XCTUnwrap(
            appSource.range(of: "private struct KeyedWorldViewportHost: View"),
            "LinkpointApp.swift must declare KeyedWorldViewportHost"
        )
        let keyedTail = appSource[keyedStart.lowerBound...]
        let keyedEnd = try XCTUnwrap(
            keyedTail.range(of: "\n}"),
            "KeyedWorldViewportHost declaration must be properly closed"
        )
        let keyedHostSection = String(keyedTail[..<keyedEnd.upperBound])
        XCTAssertTrue(
            keyedHostSection.contains("WorldViewportHostView("),
            "KeyedWorldViewportHost must mount WorldViewportHostView"
        )
        XCTAssertTrue(
            keyedHostSection.contains(".id(renderingSettingsStore.renderBackend)"),
            "KeyedWorldViewportHost must key WorldViewportHostView by renderBackend"
        )
        XCTAssertFalse(
            keyedHostSection.contains("EmptyView()"),
            "KeyedWorldViewportHost must not fall back to EmptyView() on macOS"
        )
        XCTAssertFalse(
            keyedHostSection.contains("#if canImport(UIKit)"),
            "KeyedWorldViewportHost must not guard WorldViewportHostView behind UIKit"
        )
        XCTAssertEqual(
            viewportHostSource.components(separatedBy: "struct WorldViewportHostView").count - 1,
            1,
            "WorldViewportHostView.swift must declare struct WorldViewportHostView exactly once"
        )
        XCTAssertTrue(
            dispatcherSource.contains("WorldViewportHostView("),
            "AppContentDispatcher.swift must mount WorldViewportHostView"
        )
        XCTAssertFalse(
            appSource.contains("WorldViewportView("),
            "LinkpointApp.swift must not reference retired WorldViewportView"
        )
        XCTAssertFalse(
            appSource.contains("FilamentWorldViewportView("),
            "LinkpointApp.swift must not reference retired FilamentWorldViewportView"
        )
        for retiredSymbol in ["WorldViewportView(", "WorldControlHostView"] {
            XCTAssertFalse(
                dispatcherSource.contains(retiredSymbol),
                "AppContentDispatcher.swift must not reference retired \(retiredSymbol)"
            )
        }
        XCTAssertTrue(
            bridgeHeader.contains("@interface LPFilamentMetalBridge"),
            "FilamentMetalBridge.h must keep LPFilamentMetalBridge"
        )
        XCTAssertFalse(
            bridgeHeader.contains("@interface FilamentMetalBridge"),
            "FilamentMetalBridge.h must not declare retired FilamentMetalBridge"
        )
        XCTAssertFalse(
            bridgeHeader.contains("@interface LPFilamentMetalHostBridge"),
            "FilamentMetalBridge.h must not declare retired LPFilamentMetalHostBridge"
        )

        let fm = FileManager.default
        let root = repoRoot()
        let retiredFiles = [
            "WorldViewportView.swift",
            "FilamentMetalRenderEngine.swift",
            "FilamentMetalView.swift",
        ]
        let pbxproj = try String(
            contentsOf: root.appendingPathComponent("Linkpoint/Linkpoint.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )
        for file in retiredFiles {
            XCTAssertFalse(
                fm.fileExists(atPath: root.appendingPathComponent("Linkpoint/\(file)").path),
                "Retired viewport file \(file) must be removed"
            )
            XCTAssertFalse(
                pbxproj.contains(file),
                "project.pbxproj must not reference retired \(file)"
            )
        }

        let appetizeWorkflow = try String(
            contentsOf: root.appendingPathComponent(".github/workflows/appetize.yml"),
            encoding: .utf8
        )
        XCTAssertFalse(
            appetizeWorkflow.contains("fetch-filament-ios-xcframeworks.sh"),
            "appetize.yml must not call redundant fetch-filament-ios-xcframeworks.sh"
        )
        XCTAssertFalse(
            appetizeWorkflow.contains("fetch-filament-ios.sh"),
            "appetize.yml must not call redundant fetch-filament-ios.sh"
        )

        let releaseWorkflow = try String(
            contentsOf: root.appendingPathComponent(".github/workflows/release.yml"),
            encoding: .utf8
        )
        XCTAssertFalse(
            releaseWorkflow.contains("fetch-filament-ios-xcframeworks.sh"),
            "release.yml must not call redundant fetch-filament-ios-xcframeworks.sh"
        )
        XCTAssertFalse(
            releaseWorkflow.contains("fetch-filament-ios.sh"),
            "release.yml must not call redundant fetch-filament-ios.sh"
        )

        let retiredFilamentScripts = [
            "scripts/fetch-filament-ios-xcframeworks.sh",
            "scripts/fetch-filament-ios.sh",
        ]
        for script in retiredFilamentScripts {
            XCTAssertFalse(
                fm.fileExists(atPath: root.appendingPathComponent(script).path),
                "Retired Filament fetch script \(script) must be removed"
            )
        }
    }

    func testWorldToolsAndModerationPanelsMountDedicatedViews() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        XCTAssertTrue(
            appSource.contains("MuteAndBlacklistView(initialTab: .muted)"),
            "Docked mute_list panel must mount MuteAndBlacklistView(.muted)"
        )
        XCTAssertTrue(
            appSource.contains("MuteAndBlacklistView(initialTab: .blacklist)"),
            "Docked blacklist panel must mount MuteAndBlacklistView(.blacklist)"
        )
        XCTAssertTrue(
            appSource.contains("case .areaSearch:\n            DockedAreaSearchPanelHost("),
            "MoreScreen.areaSearch must mount DockedAreaSearchPanelHost"
        )
        XCTAssertTrue(
            appSource.contains("case .objects:\n            DockedObjectsPanelHost("),
            "MoreScreen.objects must mount DockedObjectsPanelHost"
        )
        XCTAssertTrue(
            appSource.contains("case .blocked:\n            MuteAndBlacklistView("),
            "MoreScreen.blocked must mount MuteAndBlacklistView"
        )
    }

    func testDuplicateFriendsAndProfileViewsStayRemovedAndUnified() throws {
        let fm = FileManager.default
        let root = repoRoot()
        XCTAssertFalse(
            fm.fileExists(atPath: root.appendingPathComponent("Linkpoint/FriendsView.swift").path),
            "Duplicate FriendsView.swift must be removed"
        )
        XCTAssertFalse(
            fm.fileExists(atPath: root.appendingPathComponent("Linkpoint/ResidentProfileView.swift").path),
            "Duplicate ResidentProfileView.swift must be removed"
        )

        let pbxproj = try String(
            contentsOf: root.appendingPathComponent("Linkpoint/Linkpoint.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )
        XCTAssertFalse(pbxproj.contains("FriendsView.swift"), "project.pbxproj must not reference FriendsView.swift")
        XCTAssertFalse(pbxproj.contains("ResidentProfileView.swift"), "project.pbxproj must not reference ResidentProfileView.swift")

        let packageSwift = try String(
            contentsOf: root.appendingPathComponent("Package.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(packageSwift.contains("FriendsView.swift"), "Package.swift must not reference FriendsView.swift")
        XCTAssertFalse(packageSwift.contains("ResidentProfileView.swift"), "Package.swift must not reference ResidentProfileView.swift")

        let appSource = try readLinkpointFile("LinkpointApp.swift")
        XCTAssertFalse(appSource.contains("FriendsView("), "LinkpointApp.swift must not mount deleted FriendsView")
        XCTAssertFalse(appSource.contains("ResidentProfileView("), "LinkpointApp.swift must not mount deleted ResidentProfileView")
        XCTAssertEqual(
            appSource.components(separatedBy: "ResidentProfileSheet(target:").count - 1,
            1,
            "SessionShellContainer in LinkpointApp.swift must be the sole modal ResidentProfileSheet host"
        )

        let dispatcherSource = try readLinkpointFile("AppContentDispatcher.swift")
        XCTAssertFalse(
            dispatcherSource.contains("ResidentProfileSheet("),
            "AppContentDispatcher.swift must not duplicate the ResidentProfileSheet modal sheet"
        )

        let storeSource = try readLinkpointFile("SocialChatStore.swift")
        XCTAssertFalse(storeSource.contains("friendEntries"), "SocialChatStore.swift must not keep duplicate friendEntries")
        XCTAssertFalse(storeSource.contains("nearbyAvatars"), "SocialChatStore.swift must not keep duplicate nearbyAvatars")
        XCTAssertFalse(storeSource.contains("residentProfileTarget"), "SocialChatStore.swift must not keep duplicate residentProfileTarget")
        XCTAssertFalse(storeSource.contains("openResidentProfile("), "SocialChatStore.swift must not keep duplicate openResidentProfile")
        XCTAssertFalse(storeSource.contains("dismissResidentProfile("), "SocialChatStore.swift must not keep duplicate dismissResidentProfile")
        XCTAssertFalse(storeSource.contains("openImConversation("), "SocialChatStore.swift must not keep duplicate openImConversation")
    }

    func testDeadSettingsHubAndDuplicateSheetEnumsRemoved() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        XCTAssertNil(
            appSource.range(of: #"\bSettingsHubView\b"#, options: .regularExpression),
            "Unmounted SettingsHubView must stay removed from LinkpointApp.swift"
        )
        XCTAssertFalse(
            appSource.contains("SettingsHubSheet"),
            "Unmounted SettingsHubSheet must stay removed from LinkpointApp.swift"
        )
        XCTAssertFalse(
            appSource.contains("DockedSettingsSheet"),
            "Duplicate DockedSettingsSheet must stay removed from LinkpointApp.swift"
        )
        XCTAssertTrue(
            appSource.contains("private struct SessionToolSheetDestinationView: View"),
            "LinkpointApp.swift must define shared SessionToolSheetDestinationView"
        )
        XCTAssertTrue(
            appSource.contains("UnifiedSettingsHubView(session: session)"),
            "SessionShellHost and DockedSessionHost must route Settings through UnifiedSettingsHubView"
        )
        XCTAssertTrue(
            appSource.contains("SessionToolSheetDestinationView(tool: tool, session: session)"),
            "SessionShellHost and SessionToolHubSheetView must route sheets through SessionToolSheetDestinationView"
        )
    }

    func testUnifiedSettingsHubSearchAndPushToolHubWiring() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        let moreSource = try readLinkpointFile("MoreHubStyle.swift")
        let cameraSource = try readLinkpointFile("CameraView.swift")
        let directorSource = try readLinkpointFile("DirectorViews.swift")
        let macroSource = try readLinkpointFile("MacroConsoleView.swift")

        // UnifiedSettingsHubView exposes all 22 destinations including sound, presence, and developerSettings
        XCTAssertTrue(appSource.contains("case sound"))
        XCTAssertTrue(appSource.contains("case presence"))
        XCTAssertTrue(appSource.contains("case developerSettings"))
        XCTAssertTrue(appSource.contains("SoundSettingsView(embeddedInNavigationStack: true)"))
        XCTAssertTrue(appSource.contains("DeveloperSettingsView(embeddedInNavigationStack: true)"))
        XCTAssertTrue(appSource.contains(".searchable(text: $searchQuery"))

        // MoreHubView includes inline search and settings deep-link callback
        XCTAssertTrue(moreSource.contains("more_hub_search_field"))
        XCTAssertTrue(moreSource.contains("onOpenSettingsDestination"))

        // SessionToolHubSheetView uses push navigation with zero nested .sheet(item:) calls
        guard let hubStart = appSource.range(of: "private struct SessionToolHubSheetView: View") else {
            XCTFail("SessionToolHubSheetView not found in LinkpointApp.swift")
            return
        }
        let hubTail = String(appSource[hubStart.lowerBound...])
        let hubEnd = hubTail.range(of: "private struct NotificationCenterSheetView:")?.lowerBound ?? hubTail.endIndex
        let hubBody = String(hubTail[..<hubEnd])
        XCTAssertFalse(hubBody.contains(".sheet("), "SessionToolHubSheetView must not present nested modal sheets")
        XCTAssertTrue(hubBody.contains("NavigationLink(value: row.tool)"))
        XCTAssertTrue(hubBody.contains(".navigationDestination(for: SessionToolSheet.self)"))
        XCTAssertTrue(hubBody.contains("modalCoordinator.transition(to: .hub(.settings))"))
        XCTAssertFalse(hubBody.contains("tool: .controls"))
        XCTAssertFalse(hubBody.contains("tool: .quickPrefs"))
        XCTAssertFalse(hubBody.contains("tool: .diagnostics"))
        XCTAssertFalse(hubBody.contains("tool: .bugReports"))
        XCTAssertFalse(hubBody.contains("tool: .helpAndAbout"))
        XCTAssertFalse(hubBody.contains("tool: .updates"))

        // Live tools support embeddedInNavigationStack
        XCTAssertTrue(cameraSource.contains("var embeddedInNavigationStack: Bool = false"))
        XCTAssertTrue(directorSource.contains("var embeddedInNavigationStack: Bool = false"))
        XCTAssertTrue(macroSource.contains("var embeddedInNavigationStack: Bool = false"))
    }

    func testPresentationChromeRespectsSheetContextInSettingsAndVoice() throws {
        // Verify SheetChromeModifier.shouldShowDismissButton for docked vs modal contexts.
        XCTAssertFalse(SheetChromeModifier.shouldShowDismissButton(
            override: nil,
            environment: .dockedPanel
        ))
        XCTAssertTrue(SheetChromeModifier.shouldShowDismissButton(
            override: nil,
            environment: .modalSheet
        ))
        XCTAssertFalse(SheetChromeModifier.shouldShowDismissButton(
            override: .dockedPanel,
            environment: .modalSheet
        ))
        XCTAssertTrue(SheetChromeModifier.shouldShowDismissButton(
            override: .modalSheet,
            environment: .dockedPanel
        ))

        let appSource = try readLinkpointFile("LinkpointApp.swift")
        let settingsStart = try XCTUnwrap(
            appSource.range(of: "struct UnifiedSettingsHubView: View"),
            "UnifiedSettingsHubView not found in LinkpointApp.swift"
        )
        let settingsTail = appSource[settingsStart.lowerBound...]
        let settingsEnd = try XCTUnwrap(
            settingsTail.range(of: "private func consumeScrollTargetIfNeeded"),
            "UnifiedSettingsHubView body end not found in LinkpointApp.swift"
        )
        let settingsSection = String(settingsTail[..<settingsEnd.lowerBound])
        XCTAssertTrue(
            settingsSection.contains("@Environment(\\.linkpointSheetPresentationContext)"),
            "UnifiedSettingsHubView must read linkpointSheetPresentationContext"
        )
        XCTAssertTrue(
            settingsSection.contains("SheetChromeModifier.shouldShowDismissButton("),
            "UnifiedSettingsHubView must gate its Done button via SheetChromeModifier.shouldShowDismissButton"
        )
        XCTAssertTrue(
            settingsSection.contains("settings_hub_done_button"),
            "UnifiedSettingsHubView must preserve the settings_hub_done_button accessibility identifier"
        )

        let voiceSource = try readLinkpointFile("VoiceMixerView.swift")
        XCTAssertTrue(
            voiceSource.contains("@Environment(\\.linkpointSheetPresentationContext)"),
            "VoiceMixerView must read linkpointSheetPresentationContext"
        )
        XCTAssertTrue(
            voiceSource.contains("SheetChromeModifier.shouldShowDismissButton("),
            "VoiceMixerView must gate its Done button via SheetChromeModifier.shouldShowDismissButton"
        )
    }

    func testMacOSVoiceModalRoutingHasNoEmptyViewFallback() throws {
        let appSource = try readLinkpointFile("LinkpointApp.swift")
        let voiceStart = try XCTUnwrap(
            appSource.range(of: "case .voiceControls(let plan):"),
            "SessionShellContainer.modalView(for: .voiceControls) not found in LinkpointApp.swift"
        )
        let voiceTail = appSource[voiceStart.lowerBound...]
        let voiceEnd = try XCTUnwrap(
            voiceTail.range(of: "case .tool(let tool):"),
            "End of .voiceControls branch not found in LinkpointApp.swift"
        )
        let voiceBranch = String(voiceTail[..<voiceEnd.lowerBound])

        XCTAssertTrue(
            voiceBranch.contains("VoiceMixerView()"),
            ".voiceControls must render VoiceMixerView()"
        )
        XCTAssertTrue(
            voiceBranch.contains(".accessibilityIdentifier(plan.sheetIdentifier)"),
            ".voiceControls must preserve plan.sheetIdentifier on all platforms"
        )
        XCTAssertFalse(
            voiceBranch.contains("EmptyView()"),
            ".voiceControls must not fall back to EmptyView() on macOS"
        )

        let mixerRange = try XCTUnwrap(voiceBranch.range(of: "VoiceMixerView()"))
        let uiKitGuardRange = try XCTUnwrap(voiceBranch.range(of: "#if canImport(UIKit)"))
        XCTAssertLessThan(
            mixerRange.lowerBound,
            uiKitGuardRange.lowerBound,
            "VoiceMixerView() must be mounted outside #if canImport(UIKit) so macOS renders live voice controls"
        )
    }

    func testPlatformSystemSettingsRoutingForNotificationsAndConnection() throws {
        let bridgeSource = try readLinkpointFile("PlatformBridge.swift")
        XCTAssertTrue(
            bridgeSource.contains("static func openNotificationSettings()"),
            "PlatformBridge must define openNotificationSettings()"
        )
        XCTAssertTrue(
            bridgeSource.contains("UIApplication.openNotificationSettingsURLString"),
            "PlatformBridge.openNotificationSettings() must open iOS notification settings on UIKit"
        )
        XCTAssertTrue(
            bridgeSource.contains("x-apple.systempreferences:com.apple.Notifications-Settings.extension"),
            "PlatformBridge.openNotificationSettings() must open macOS System Settings Notifications on AppKit"
        )

        let bgSource = try readLinkpointFile("BackgroundSessionSettingsView.swift")
        let notifStart = try XCTUnwrap(
            bgSource.range(of: "struct NotificationsSettingsView: View"),
            "NotificationsSettingsView not found in BackgroundSessionSettingsView.swift"
        )
        let connStart = try XCTUnwrap(
            bgSource.range(of: "struct ConnectionBackgroundSettingsView: View"),
            "ConnectionBackgroundSettingsView not found in BackgroundSessionSettingsView.swift"
        )
        let notifSection = String(bgSource[notifStart.lowerBound ..< connStart.lowerBound])
        let connSection = String(bgSource[connStart.lowerBound...])

        XCTAssertTrue(
            notifSection.contains("PlatformBridge.openNotificationSettings()"),
            "NotificationsSettingsView must delegate to PlatformBridge.openNotificationSettings()"
        )
        XCTAssertTrue(
            notifSection.contains("#if os(macOS)"),
            "NotificationsSettingsView must provide macOS-appropriate copy"
        )
        XCTAssertTrue(
            notifSection.contains("NotificationsConnectionSettingsPolicy.systemNotificationSettingsIdentifier"),
            "NotificationsSettingsView must preserve systemNotificationSettingsIdentifier"
        )

        XCTAssertTrue(
            connSection.contains("#if os(iOS)"),
            "ConnectionBackgroundSettingsView must gate iOS-only background power status behind #if os(iOS)"
        )
        let iosGuardRange = try XCTUnwrap(connSection.range(of: "dataSaverSection"))
        let postDataSaver = String(connSection[iosGuardRange.upperBound...])
        let powerGuardRange = try XCTUnwrap(postDataSaver.range(of: "#if os(iOS)"))
        let powerButtonRange = try XCTUnwrap(postDataSaver.range(of: "L10n.Shell.Notifications.iosBackgroundPowerStatus.key"))
        XCTAssertLessThan(
            powerGuardRange.lowerBound,
            powerButtonRange.lowerBound,
            "iOS Background Power Status button must be gated behind #if os(iOS)"
        )
    }
}

// Session 1764: c917 SheetChromeAdaptationPolicy caller
// active-state mapping (modal sheet active, docked or
// embedded inactive) and canonical-look badge gating.
final class SheetChromeCaller1764Tests: XCTestCase {
    func testModalSheetIsChromeActive() {
        XCTAssertTrue(SheetChromeModifier.isChromeActive(
            override: nil, environment: .modalSheet
        ))
        XCTAssertTrue(SheetChromeModifier.isChromeActive(
            override: .modalSheet,
            environment: .dockedPanel
        ))
    }

    func testDockedAndEmbeddedAreInactive() {
        XCTAssertFalse(SheetChromeModifier.isChromeActive(
            override: nil, environment: .dockedPanel
        ))
        XCTAssertFalse(SheetChromeModifier.isChromeActive(
            override: .dockedPanel,
            environment: .modalSheet
        ))
        XCTAssertFalse(SheetChromeModifier.isChromeActive(
            override: .modalSheet,
            environment: .modalSheet,
            embeddedInNavigationStack: true
        ))
    }

    func testCanonicalLooksGateElbowBadge() {
        let lcars = SemanticLookPrimitivesPolicy
            .canonicalLook(forKey: "lcars")!
        let cyber = SemanticLookPrimitivesPolicy
            .canonicalLook(forKey: "cyberpunk")!
        let press = SemanticLookPrimitivesPolicy
            .canonicalLook(forKey: "press")!
        XCTAssertEqual(
            SheetChromeAdaptationPolicy.plan(
                look: lcars, isActive: true,
                navChrome: .lcarsSplitFrame
            )
            .elbowBadgeLabel, "LCARS"
        )
        XCTAssertTrue(
            SheetChromeAdaptationPolicy.plan(
                look: lcars, isActive: false,
                navChrome: .lcarsSplitFrame
            )
            .elbowBadgeVisible
        )
        XCTAssertEqual(
            SheetChromeAdaptationPolicy.plan(
                look: lcars, isActive: false,
                navChrome: .lcarsSplitFrame
            )
            .elbowBadgeLabel, "SYS"
        )
        XCTAssertFalse(
            SheetChromeAdaptationPolicy.plan(
                look: cyber, isActive: true
            )
            .elbowBadgeVisible
        )
        XCTAssertEqual(
            SheetChromeAdaptationPolicy.plan(
                look: press, isActive: true
            )
            .actionButtonStyle, .outlined
        )
    }
}

// Session 1926: shaded floater clamp by visible
// title-bar height (Android b84744a4; iOS header
// is the 44 pt touch floor, not Android 26 dp).
final class ShadedFloaterClamp1926Tests: XCTestCase {
    private let viewport = LpViewport(width: 800, height: 600)

    func testShadedClampUsesHeaderHeightPreservesStored() {
        let rect = LpRect(
            xDp: 10, yDp: 590, widthDp: 340, heightDp: 420
        )
        let shaded = DesktopFloaterHostPolicy
            .enforceFloaterRect(
                rect, viewport: viewport, shaded: true
            )
        XCTAssertEqual(shaded.yDp, 600 - 44)
        XCTAssertEqual(shaded.heightDp, 420)
        let unshaded = DesktopFloaterHostPolicy
            .enforceFloaterRect(
                shaded, viewport: viewport, shaded: false
            )
        XCTAssertEqual(unshaded.yDp, 600 - 420)
        XCTAssertEqual(unshaded.heightDp, 420)
    }

    func testClampEffectiveHeightBounds() {
        let rect = LpRect(
            xDp: -5, yDp: 590, widthDp: 340, heightDp: 420
        )
        let clamped = LpLayoutModel.clampFloatRect(
            rect, viewport, effectiveHeightDp: 44
        )
        XCTAssertEqual(clamped.xDp, 0)
        XCTAssertEqual(clamped.yDp, 556)
        XCTAssertEqual(clamped.heightDp, 420)
        // Effective height floors at 1 and caps at
        // the viewport height.
        XCTAssertEqual(
            LpLayoutModel.clampFloatRect(
                LpRect(xDp: 0, yDp: 599, widthDp: 340,
                       heightDp: 420),
                viewport, effectiveHeightDp: 0
            ).yDp, 599)
        XCTAssertEqual(
            LpLayoutModel.clampFloatRect(
                rect, viewport, effectiveHeightDp: 9999
            ).yDp, 0)
        // Default (nil) keeps the full-height clamp.
        XCTAssertEqual(
            LpLayoutModel.clampFloatRect(rect, viewport).yDp,
            180)
    }

    func testResolvePersistedShadedRect() {
        let rect = LpRect(
            xDp: 10, yDp: 590, widthDp: 340, heightDp: 420
        )
        let resolved = DesktopFloaterHostPolicy
            .resolveFloaterRect(
                panelId: "friends",
                persistedRect: rect,
                viewport: viewport,
                packKey: "press",
                shaded: true
            )
        XCTAssertEqual(resolved.yDp, 556)
        XCTAssertEqual(resolved.heightDp, 420)
        XCTAssertEqual(
            DesktopFloaterHostPolicy
                .defaultShadedHeaderHeightDp, 44)
    }
}

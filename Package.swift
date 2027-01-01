// swift-tools-version: 5.9
// Package.swift — Swift Package Manager manifest for Linkpoint's pure-Swift
// shell/core modules and unit test suite.
//
// The full iOS app target (`Linkpoint.app`, SwiftUI + `linkpoint_base.xcframework`)
// builds via `Linkpoint/Linkpoint.xcodeproj` (including app-hosted simulator
// tests in `LinkpointTests`). This SwiftPM manifest compiles all pure-Swift
// model, geometry, rendering-policy, camera, XR, voice, SLurl, cache, update,
// payment, and diagnostics sources directly from `Linkpoint/` as `LinkpointCore`
// (excluding only bundle metadata and app-only SwiftUI/UIKit/`linkpoint_base`
// view/bridge files so newly mirrored pure-Swift files are discovered automatically),
// enabling fast `swift build` and `swift test` verification without booting a simulator.
//
// NOTE (run 123, session 646): Theme.swift and Palettes.swift are deliberately
// INCLUDED, not excluded — LayoutModel, ChatModernisation and others depend on
// LayoutPacks / AppearanceStore / NavChrome / Palettes, and both files are pure
// SwiftUI/Foundation with no UIKit or linkpoint_base references. The six view
// files added to `exclude` below are app-only UIKit/SwiftUI views whose types no
// included file or test references; they cannot compile under `swift test` on
// macOS (no UIKit there).
//
// NOTE (run 124, session 647): DiagnosticsSummary.swift and ChatModernisation.swift
// are excluded for the same reason — both are SwiftUI views over
// `@EnvironmentObject SessionBridge`, and SessionBridge.swift itself is excluded
// (it imports UIKit + linkpoint_base, neither available to `swift test` on macOS).
// Audit before excluding: every type either file defines is referenced only by
// itself or by files that are themselves excluded (LinkpointApp, ChatComposer,
// GroupChatView, SessionBridge); no included file and no test references them.
// Both files stay in the Xcode project, where SessionBridge exists.
//
// NOTE (iOS queue landing, cycles 338-457): the queue added app-only
// files that cannot compile under `swift test` on macOS. Excluded below:
// ChatLogHistoryView / SavedAccountsSheet (SessionBridge +
// navigationBarTitleDisplayMode), ClientAoSettings
// (navigationBarTitleDisplayMode + textInputAutocapitalization),
// InventoryShoppingToolsViews (import UIKit), Materials/ (Metal .filamat
// bundles, cycle 466; canonical .mat sources live in materials/). Audit: no SwiftPM-included file or test
// references their types (only excluded app files do). Files whose
// types ARE referenced by included files/tests were guarded in-source
// with #if canImport(UIKit) instead of excluded: ClientAoSessionAdapter,
// PresenceViews, QuickPrefsViews, WorldDrawerMounts, WorldMovementPad.
//
// NOTE (Build Studio & Inventory Asset Picker): BuildStudioTextureLogic.swift
// stays INCLUDED in LinkpointCore for `swift test`, while BuildStudioSheetView.swift
// and InventoryAssetPickerSheetView.swift are excluded because they use
// `#if canImport(UIKit)`-gated accessibility modifiers from AccessibleControls.swift
// (`.linkpointPoliteStatus`, `.linkpointHeading`). Both SwiftUI view files remain
// registered in `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` for the iOS app target.

// NOTE (session 1551): MapRadarLogoAccessibility.swift is INCLUDED, not
// excluded — SlurlAndMinimapTests / EntityStatusAccessibilityTests reference
// RadarAvatar / RadarAccessibility / RadarMarkerKind / LinkpointLogoSpec /
// Crystal*Defaults, so excluding it broke the SwiftPM test target (41 unique
// errors). The file imports only SwiftUI (UIAccessibility appears in comments
// only) and every type it references (L10n, LinkpointRGB, ColorContrast,
// linkpointFont, RadarDistanceRounding, linkpointTheme) already lives in an
// included file.

import PackageDescription

let package = Package(
    name: "LinkpointApple",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .visionOS("2.0"),
    ],
    products: [
        .library(
            name: "LinkpointCore",
            targets: ["LinkpointCore"]
        ),
    ],
    targets: [
        .target(
            name: "CLinkpointVorbis",
            path: "Linkpoint/Vorbis",
            publicHeadersPath: "include"
        ),
        .target(
            name: "LinkpointCore",
            dependencies: ["CLinkpointVorbis"],
            path: "Linkpoint",
            exclude: [
                "Frameworks",
                "Info.plist",
                "Info-Debug.plist",
                "Info-macOS.plist",
                "Info-macOS-Debug.plist",
                "Info-visionOS.plist",
                "Info-visionOS-Debug.plist",
                "Linkpoint-Bridging-Header.h",
                "Linkpoint.xcodeproj",
                "AbuseReportSheetView.swift",
                "AccessibilitySettingsView.swift",
                "AccountCreation.swift",
                "AccountCreationView.swift",
                "AnimationExplorerDrawerView.swift",
                "AnimeshPreferences.swift",
                "AppearanceViews.swift",
                "AppUpdateViews.swift",
                "AssetStreamingView.swift",
                "AssetUploadViews.swift",
                "AttachmentPointPickerSheet.swift",
                "AvAudioSessionCoordinator.swift",
                "AvatarHealthSheetView.swift",
                "BackgroundSessionSettingsView.swift",
                "BeaconsPanelView.swift",
                "BuildStudioSheetView.swift",
                "CalendarEventComposerView.swift",
                "CameraTextureCaptureSheetView.swift",
                "ChangeThumbnailSheetView.swift",
                "ChatAutoReplaceSettingsView.swift",
                "ChatAutoReplaceUndoBanner.swift",
                "ChatComposer.swift",
                "ChatIntelligenceViews.swift",
                "ChatScreenView.swift",
                "ClientAoSettings.swift",
                "CmdLinePreferences.swift",
                "ContactSetsViews.swift",
                "ContactsView.swift",
                "CustomThemeStudioView.swift",
                "DeveloperSettingsView.swift",
                "DiagnosticsViews.swift",
                "DiagnosticsSummary.swift",
                "DirectorViews.swift",
                "DockedLayoutSettingsView.swift",
                "DockedPanelHostViews.swift",
                "DockedSessionWindow.swift",
                "EepEditorDrawerView.swift",
                "ExperiencesViews.swift",
                "FaceCaptureBridge.swift",
                "FilamentLegacyBumpCache.swift",
                "FilamentMetalBridge.h",
                "FilamentMetalBridge.mm",
                "FilamentTextureUploads.swift",
                "FilamentWorldRenderEngine.swift",
                "FriendsScreenView.swift",
                "GamepadMappingView.swift",
                "GestureEditorSheetView.swift",
                "GesturesSheet.swift",
                "GlowSettingsView.swift",
                "GraphicsSettingsView.swift",
                "GroupChatView.swift",
                "GroupInfoHubView.swift",
                "HelpAndAboutView.swift",
                "HudMacroStripOverlayView.swift",
                "HudPrecisionLoupeOverlayView.swift",
                "InWorldAudioEngine.swift",
                "InventoryAssetPickerSheetView.swift",
                "InventoryItemPropertiesSheetView.swift",
                "InventoryLandmarkInspectorSheet.swift",
                "InventoryLinkManagerSheetView.swift",
                "InventorySharePickerSheetView.swift",
                "InventoryView.swift",
                "IosSpeechVoiceCaptionRecognizer.swift",
                "IosWebRtcVoiceEngine.swift",
                "LanguagePickerSheet.swift",
                "LanguagePreference.swift",
                "LanguageSettingsView.swift",
                "LinkpointApp.swift",
                "LinkpointBaseGateways.swift",
                "LocalRegionView.swift",
                "LocalTexturePickerSheetView.swift",
                "LocalTextureSketchpadSheetView.swift",
                "LodDebugOverlay.swift",
                "LodSettingsView.swift",
                "LoginView.swift",
                "LSLCodeTextView.swift",
                "LSLEditorSheetView.swift",
                "MacroConsoleView.swift",
                "MacroPreferences.swift",
                "MarketplaceListingsSheetView.swift",
                "McpControlCenterView.swift",
                "MediaSettingsSheetView.swift",
                "MessagesView.swift",
                "MetalHudOverlayRenderer.swift",
                "MetalWorldRenderer.swift",
                "MicSoundRecorderSheetView.swift",
                "MinimapView.swift",
                "MuteAndBlacklistView.swift",
                "NotificationCenterViews.swift",
                "NotificationPresentationViews.swift",
                "ObjectContentsWorkspaceView.swift",
                "OfflineCompanionHubView.swift",
                "OfflineOutboxReviewSheet.swift",
                "OmnifilterPreferences.swift",
                "OmnifilterViews.swift",
                "OnboardingViews.swift",
                "OutfitLookbookSheetView.swift",
                "OutfitsView.swift",
                "OxpBackupSheetViews.swift",
                "PaidGroupInviteConfirmationSheet.swift",
                "ParcelAudioHudControl.swift",
                "ParcelAudioPlayerController.swift",
                "ParcelInfoView.swift",
                "ParcelMediaFilterViews.swift",
                "ParcelVideoPlayerSheetView.swift",
                "PhotoToolsLookControlsView.swift",
                "PlacesDrawerView.swift",
                "RecentPeopleView.swift",
                "RegionEstateView.swift",
                "ResidentProfileSheet.swift",
                "ResidentSocialActionsSection.swift",
                "RlvaAuditSheetView.swift",
                "RoutinesAndRulesView.swift",
                "SavedAccountsSheet.swift",
                "ShapeStudioSheet.swift",
                "ScriptDebugConsoleView.swift",
                "ScriptDialog.swift",
                "ScriptDialogView.swift",
                "ScriptInfoView.swift",
                "SessionBridge.swift",
                "SessionRecoveryBannerView646.swift",
                "SettingsBackupView.swift",
                "SharedMediaSheetView.swift",
                "SnapshotPreviewSheetView.swift",
                "SoundExplorerView.swift",
                "SoundSettingsView.swift",
                "SpokenReadoutCoordinator.swift",
                "SpotShadowView.swift",
                "TeleportProgressView.swift",
                "TextModePreferences.swift",
                "TextModeView.swift",
                "UiInteractionCuePlayer.swift",
                "ViewerNoticeBannerView.swift",
                "ViewerUriSheets.swift",
                "ViewportParcelStatusPill.swift",
                "ViewportVideoRecorder.swift",
                "VisualLensCropOverlayView.swift",
                "VisualLensSheetView.swift",
                "VoiceCallKitCoordinator.swift",
                "VoiceControlsView.swift",
                "VoiceLiveCaptionOverlayView.swift",
                "VoiceMixerView.swift",
                "VoiceModerationView.swift",
                "VoiceSharedComponents.swift",
                "Vorbis",
                "WorldAccessibility.swift",
                "WorldChatBar.swift",
                "WorldInputFocus.swift",
                "WorldInputSettings.swift",
                "WorldKeyCommandAdapter.swift",
                "WorldMapView.swift",
                "WorldViewportHostView.swift",
                "Materials",
            ],
            // Session 1569: ship the raw string catalog as a
            // copied resource so SwiftPM tests can resolve
            // localized strings (Bundle.main has no catalog
            // under `swift test`; AppLocalization falls back
            // to parsing this file via Bundle.module).
            resources: [.copy("Localizable.xcstrings")]
        ),
        .target(
            name: "LinkpointTestContracts",
            path: "LinkpointTestContracts"
        ),
        .testTarget(
            name: "LinkpointTests",
            dependencies: ["LinkpointCore", "LinkpointTestContracts"],
            path: "LinkpointTests",
            resources: [
                .copy("Resources/navigation-taxonomy.v1.json"),
                .copy("Resources/declutter-contracts.v1.json"),
                .copy("Resources/icon-registry.v1.json"),
                .copy("Resources/screen-catalog.json"),
                .copy("Resources/canonical-tokens.json"),
                .copy("Resources/skin-contracts.v2.json"),
            ]
        ),
    ]
)

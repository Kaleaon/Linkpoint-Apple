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

import PackageDescription

let package = Package(
    name: "LinkpointApple",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "LinkpointCore",
            targets: ["LinkpointCore"]
        ),
    ],
    targets: [
        .target(
            name: "LinkpointCore",
            path: "Linkpoint",
            exclude: [
                "Frameworks",
                "Info.plist",
                "Localizable.xcstrings",
                "Linkpoint.xcodeproj",
                "AccessibilitySettings.swift",
                "AccessibilitySettingsView.swift",
                "AccountCreation.swift",
                "AccountCreationView.swift",
                "AnimeshPreferences.swift",
                "AppUpdateController.swift",
                "AppUpdateViews.swift",
                "AppearanceViews.swift",
                "AssetStreamingView.swift",
                "AssetUploadViews.swift",
                "CameraView.swift",
                "ChatComposer.swift",
                "CmdLinePreferences.swift",
                "DiagnosticsViews.swift",
                "DirectorViews.swift",
                "DockedLayoutSettingsView.swift",
                "DockedSessionWindow.swift",
                "GamepadMappingView.swift",
                "GesturesSheet.swift",
                "GlowSettingsView.swift",
                "GraphicsSettingsView.swift",
                "GroupChatView.swift",
                "InventoryView.swift",
                "LanguagePreference.swift",
                "LanguageSettingsView.swift",
                "LinkpointApp.swift",
                "LodDebugOverlay.swift",
                "LodSettingsView.swift",
                "LoginView.swift",
                "MacroConsoleView.swift",
                "MacroPreferences.swift",
                "MapRadarLogoAccessibility.swift",
                "MinimapView.swift",
                "MotionInterpolationView.swift",
                "OmnifilterPreferences.swift",
                "OmnifilterViews.swift",
                "RecordingConsentView.swift",
                "ScriptDialog.swift",
                "ScriptDialogView.swift",
                "SessionBridge.swift",
                "SpotShadowView.swift",
                "TeleportProgressView.swift",
                "TextModePreferences.swift",
                "TextModeView.swift",
                "UiFontScale.swift",
                "VoiceModerationView.swift",
                "WorldAccessibility.swift",
                "WorldInputFocus.swift",
                "WorldInputSettings.swift",
            ]
        ),
        .testTarget(
            name: "LinkpointTests",
            dependencies: ["LinkpointCore"],
            path: "LinkpointTests"
        ),
    ]
)

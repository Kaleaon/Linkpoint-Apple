// swift-tools-version: 5.9
// Package.swift — Swift Package Manager manifest for Linkpoint's pure-Swift
// shell/core modules and unit test suite.
//
// The full iOS app target (`Linkpoint.app`, SwiftUI + `linkpoint_base.xcframework`)
// builds via `Linkpoint/Linkpoint.xcodeproj` (including app-hosted simulator
// tests in `LinkpointTests`). This SwiftPM manifest compiles all pure-Swift
// model, geometry, rendering-policy, camera, XR, voice, SLurl, cache, update,
// payment, and diagnostics sources directly from `Linkpoint/` as `LinkpointCore`,
// enabling fast `swift build` and `swift test` verification without booting a simulator.

import PackageDescription

let pureSwiftSources: [String] = [
    "AccessibilityRemap.swift",
    "AppUpdateChecker.swift",
    "AppUpdateInfo.swift",
    "AssetStreaming.swift",
    "AutoBugReporter.swift",
    "CacheSettingsView.swift",
    "CachingHttp.swift",
    "CameraPresetStore.swift",
    "CameraPresets.swift",
    "Diagnostics.swift",
    "Director.swift",
    "DirectorPersistence.swift",
    "DirectorPlayback.swift",
    "DirectorSampler.swift",
    "DirectorStore.swift",
    "EnvironmentLight.swift",
    "FilamentLights.swift",
    "FilamentVersion.swift",
    "Glow.swift",
    "LanguagePreferenceStore.swift",
    "LightFade.swift",
    "LindenPaymentModal.swift",
    "LodPreferences.swift",
    "MacroScriptStore.swift",
    "MeshLod.swift",
    "Minimap.swift",
    "MotionInterpolation.swift",
    "PunctualLight.swift",
    "RecordingConsent.swift",
    "SlurlParser.swift",
    "SpotProjector.swift",
    "SpotShadow.swift",
    "StreamingCache.swift",
    "StreamingCacheController.swift",
    "SunShadow.swift",
    "TeleportSession.swift",
    "TextureEviction.swift",
    "VoiceApmConfig.swift",
    "VoiceEngine.swift",
    "VoiceGate.swift",
    "VoiceModeration.swift",
    "VoiceProcessingSettingsStore.swift",
    "WaterFog.swift",
    "WaterGlint.swift",
    "WaypointStore.swift",
    "WebRtcVoiceAdapter.swift",
    "WorldInput.swift",
    "XrCameraRig.swift",
    "XrRuntimeProbe.swift",
    "XrSessionController.swift",
]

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
                "CameraView.swift",
                "ChatComposer.swift",
                "CmdLinePreferences.swift",
                "DiagnosticsViews.swift",
                "DirectorViews.swift",
                "GlowSettingsView.swift",
                "LanguagePreference.swift",
                "LanguageSettingsView.swift",
                "LinkpointApp.swift",
                "LodDebugOverlay.swift",
                "LodSettingsView.swift",
                "LoginView.swift",
                "MacroConsoleView.swift",
                "MacroPreferences.swift",
                "MinimapView.swift",
                "MotionInterpolationView.swift",
                "OmnifilterPreferences.swift",
                "OmnifilterViews.swift",
                "Palettes.swift",
                "RecordingConsentView.swift",
                "ScriptDialog.swift",
                "ScriptDialogView.swift",
                "SessionBridge.swift",
                "SpotShadowView.swift",
                "TeleportProgressView.swift",
                "TextModePreferences.swift",
                "TextModeView.swift",
                "Theme.swift",
                "VoiceModerationView.swift",
                "WorldAccessibility.swift",
                "WorldInputFocus.swift",
                "WorldInputSettings.swift",
            ],
            sources: pureSwiftSources
        ),
        .testTarget(
            name: "LinkpointTests",
            dependencies: ["LinkpointCore"],
            path: "LinkpointTests"
        ),
    ]
)

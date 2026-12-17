// Linkpoint — cross-platform Apple abstraction layer (iOS, macOS, visionOS).
//
// Isolates UIKit / AppKit platform differences (clipboard, external URLs,
// app settings, first-responder resignation, accessibility queries, screen
// backing scale, platform identity, and macOS SwiftUI compatibility shims)
// so shared SwiftUI views and domain stores compile cleanly across iOS 17+,
// macOS 14+, visionOS 2.0+, and pure-Swift `LinkpointCore` unit tests.

import Foundation
#if canImport(CoreGraphics)
    import CoreGraphics
#endif
#if canImport(SwiftUI)
    import SwiftUI
#endif
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// The platform image type (`UIImage` on iOS/visionOS, `NSImage` on
/// macOS) so shared views never name a UIKit-only type directly.
#if canImport(UIKit)
    typealias PlatformImage = UIImage
#elseif canImport(AppKit)
    typealias PlatformImage = NSImage
#endif

#if canImport(SwiftUI) && (canImport(UIKit) || canImport(AppKit))
    extension Image {
        init(platformImage: PlatformImage) {
            #if canImport(UIKit)
                self.init(uiImage: platformImage)
            #else
                self.init(nsImage: platformImage)
            #endif
        }
    }
#endif

/// Platform-native services for clipboard, URL opening, focus, accessibility,
/// display scale, and runtime identity across iOS, macOS, and visionOS.
enum PlatformBridge {
    /// Short platform identifier sent in Second Life / OpenSimulator login requests.
    static var platformName: String {
        #if os(visionOS)
            return "visionOS"
        #elseif os(iOS)
            return "iOS"
        #elseif os(macOS)
            return "macOS"
        #else
            return "Apple"
        #endif
    }

    /// Human-readable OS version string sent in login requests.
    @MainActor
    static var platformVersionString: String {
        #if os(visionOS)
            return "visionOS \(UIDevice.current.systemVersion)"
        #elseif os(iOS)
            return "iOS \(UIDevice.current.systemVersion)"
        #elseif os(macOS)
            let version = ProcessInfo.processInfo.operatingSystemVersion
            return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        #else
            return ProcessInfo.processInfo.operatingSystemVersionString
        #endif
    }

    /// Current primary display backing scale factor.
    /// Note: `UIScreen` is unavailable on visionOS, where 2.0 is the standard point scale.
    @MainActor
    static var displayScale: CGFloat {
        #if os(iOS)
            let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let activeScene = windowScenes.first { $0.activationState == .foregroundActive }
                ?? windowScenes.first { $0.activationState == .foregroundInactive }
                ?? windowScenes.first
            if let sceneScale = activeScene?.screen.scale, sceneScale > 0 {
                return sceneScale
            }
            return 2.0
        #elseif os(visionOS)
            return 2.0
        #elseif os(macOS)
            return NSScreen.main?.backingScaleFactor ?? 2.0
        #else
            return 2.0
        #endif
    }

    /// Whether the system Reduce Motion accessibility setting is currently enabled.
    static var isReduceMotionEnabled: Bool {
        #if canImport(UIKit)
            return UIAccessibility.isReduceMotionEnabled
        #elseif canImport(AppKit)
            return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
            return false
        #endif
    }

    /// Whether VoiceOver is currently running.
    static var isVoiceOverRunning: Bool {
        #if canImport(UIKit)
            return UIAccessibility.isVoiceOverRunning
        #elseif canImport(AppKit)
            return NSWorkspace.shared.isVoiceOverEnabled
        #else
            return false
        #endif
    }

    /// Copies a plain string to the system pasteboard.
    static func copyToClipboard(_ text: String) {
        #if canImport(UIKit)
            UIPasteboard.general.string = text
        #elseif canImport(AppKit)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        #else
            _ = text
        #endif
    }

    /// Opens an external URL using the platform application / workspace handler.
    @MainActor
    static func openExternalURL(_ url: URL) {
        #if canImport(UIKit)
            UIApplication.shared.open(url)
        #elseif canImport(AppKit)
            NSWorkspace.shared.open(url)
        #else
            _ = url
        #endif
    }

    /// Opens the system Settings / Privacy pane for this application.
    @MainActor
    static func openAppSettings() {
        #if canImport(UIKit)
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        #elseif canImport(AppKit)
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
        #endif
    }

    /// Opens the system Notifications settings pane for this application.
    @MainActor
    static func openNotificationSettings() {
        #if canImport(UIKit)
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                UIApplication.shared.open(url)
            } else if let fallback = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(fallback)
            }
        #elseif canImport(AppKit)
            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        #endif
    }

    /// Dismisses the active software keyboard or resigns the current first responder.
    @MainActor
    static func resignFirstResponder() {
        #if canImport(UIKit)
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
        #elseif canImport(AppKit)
            NSApp?.keyWindow?.makeFirstResponder(nil)
        #endif
    }

    #if canImport(SwiftUI) && canImport(CoreGraphics)
        /// Converts a `CGImage` into a SwiftUI `Image` without requiring `UIImage` or `NSImage`.
        static func swiftUIImage(cgImage: CGImage) -> Image {
            Image(decorative: cgImage, scale: 1.0)
        }
    #endif
}

// MARK: - macOS SwiftUI compatibility shims

#if os(macOS) && canImport(SwiftUI)
    /// macOS no-op mirror of iOS `NavigationBarItem.TitleDisplayMode`.
    enum PlatformNavigationBarTitleDisplayMode {
        case automatic
        case inline
        case large
    }

    /// macOS no-op mirror of iOS `TextInputAutocapitalization`.
    enum PlatformTextInputAutocapitalization {
        case never
        case words
        case sentences
        case characters
    }

    /// macOS no-op mirror of iOS `UIKeyboardType`.
    enum PlatformKeyboardType {
        case `default`
        case asciiCapable
        case numbersAndPunctuation
        case URL
        case numberPad
        case phonePad
        case namePhonePad
        case emailAddress
        case decimalPad
        case twitter
        case webSearch
        case asciiCapableNumberPad
    }

    extension View {
        func navigationBarTitleDisplayMode(_ displayMode: PlatformNavigationBarTitleDisplayMode) -> some View {
            _ = displayMode
            return self
        }

        func textInputAutocapitalization(_ autocapitalization: PlatformTextInputAutocapitalization?) -> some View {
            _ = autocapitalization
            return self
        }

        func keyboardType(_ type: PlatformKeyboardType) -> some View {
            _ = type
            return self
        }

        func fullScreenCover<Item: Identifiable, Content: View>(
            item: Binding<Item?>,
            onDismiss: (() -> Void)? = nil,
            @ViewBuilder content: @escaping (Item) -> Content
        ) -> some View {
            self.sheet(item: item, onDismiss: onDismiss, content: content)
        }

        func fullScreenCover<Content: View>(
            isPresented: Binding<Bool>,
            onDismiss: (() -> Void)? = nil,
            @ViewBuilder content: @escaping () -> Content
        ) -> some View {
            self.sheet(isPresented: isPresented, onDismiss: onDismiss, content: content)
        }
    }

    extension ToolbarItemPlacement {
        static var topBarLeading: ToolbarItemPlacement { .navigation }
        static var topBarTrailing: ToolbarItemPlacement { .automatic }
    }

    extension ListStyle where Self == InsetListStyle {
        static var insetGrouped: InsetListStyle { .inset }
    }
#endif

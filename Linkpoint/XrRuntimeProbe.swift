// Linkpoint for iOS — XR runtime probe (U-33, mirror cycle 71;
// design §9, session 274).
//
// The pure-Swift mirror of the probe half of the Android trunk's
// `core/.../xr/XrSession.kt` (Linkpoint-Android session 274,
// Dec 2, 2026 — UNCOMMITTED on the trunk at mirror time: local
// working tree only, blob SHA pinned in the cycle-71 vectors;
// cycle 72 re-verifies against the landed trunk). Design §9 is
// the authority; the trunk file is the cross-check, not the pin.
//
// `probe()` returns `Present(runtimeName)`, `Absent(reason,
// xrResult)` or `LoaderMissing(reason)`; `xrResult` is nullable —
// null means no native probe ran, so no code is invented. The
// shipped stub is the honest degrade: `NoRuntimeXrProbe` returns
// `Absent("No XR runtime found on this device", null)`, the Swift
// form of the oracle's probe behaviour (XR-NOTES.md: on non-XR
// devices the probe returns a non-zero `XrResult` and the activity
// shows "No XR runtime found" with a Back button, never a crash).
// The real probe is the native bridge's `nativeProbeRuntime`
// (`xrCreateInstance` → `xrGetSystem` head-mounted-display →
// `xrGetSystemProperties` → `xrDestroyInstance`) — bridge step 2,
// device-gated, NOT this step.
//
// iOS parameters: the probe is runtime-agnostic and returns Absent
// honestly on this machine — no XR runtime exists here. Do NOT read
// this file as picking an iOS XR runtime: the ARKit/RealityKit
// question is NOT decided, and no ARKit code lives anywhere in
// this leg. A future native probe plugs in behind this protocol;
// nothing else in the app changes.
//
// NAME COLLISION PIN — read before the first Xcode build: if this
// seam ever lands in linkpoint-base commonMain, the core's Kotlin
// `XrProbeResult` / `XrRuntimeProbe` / `NoRuntimeXrProbe` WILL be
// exported into Swift under exactly these names when the base
// XCFramework is linked, and these shell types must be renamed or
// prefixed first. The seam is trunk-only today (no base XR surface
// exists), so the trunk names stand here — the same pin the
// cycle-70 VoiceEngine file carries for the voice engine.
//
// TRANSLATION NOTE (Kotlin → Swift): Kotlin's `fun interface
// XrRuntimeProbe` (a SAM whose implementations may throw — the
// controller latches a throwing probe as ERROR) becomes a Swift
// protocol with a `throws` probe method. A non-throwing
// implementation satisfies a throwing protocol requirement, so
// `NoRuntimeXrProbe` stays non-throwing exactly as in Kotlin.

import Foundation
#if os(visionOS) && canImport(ARKit)
    import ARKit
#endif

/// What a runtime probe found. Mirrors the trunk's sealed
/// `XrProbeResult`.
enum XrProbeResult {
    /// A runtime answered; `runtimeName` is the cached system name.
    case present(runtimeName: String)

    /// No runtime answered. `xrResult` is the native probe's
    /// `XrResult` code when one ran, nil when no native probe ran —
    /// nil means "no code reported", never an invented one.
    case absent(reason: String, xrResult: Int?)

    /// The loader itself could not be loaded.
    case loaderMissing(reason: String)
}

/// The probe surface the native bridge implements
/// (`nativeProbeRuntime`). Throwing: a probe that throws is latched
/// as `ERROR` by `XrSessionController` instead of propagating.
protocol XrRuntimeProbe {
    func probe() throws -> XrProbeResult
}

/// The honest degrade: no loader, no runtime — the Swift form of
/// the oracle's probe behaviour. On this machine (and any iOS
/// device without an XR runtime) this is what the controller sees:
/// Absent, with no invented result code.
struct NoRuntimeXrProbe: XrRuntimeProbe {
    func probe() -> XrProbeResult {
        .absent(reason: "No XR runtime found on this device", xrResult: nil)
    }
}

#if os(visionOS)
    /// Concrete visionOS XR runtime probe backed by ARKit's `WorldTrackingProvider`.
    struct VisionOsXrRuntimeProbe: XrRuntimeProbe {
        static let runtimeDisplayName = "Apple visionOS ARKit/RealityKit"

        func probe() -> XrProbeResult {
            #if canImport(ARKit)
                if WorldTrackingProvider.isSupported {
                    return .present(runtimeName: Self.runtimeDisplayName)
                }
                return .absent(
                    reason: "ARKit WorldTrackingProvider is not supported on this device",
                    xrResult: nil
                )
            #else
                return .loaderMissing(reason: "ARKit framework is unavailable in this visionOS build")
            #endif
        }
    }
#endif

/// Selects the honest platform-appropriate `XrRuntimeProbe`:
/// `VisionOsXrRuntimeProbe` on visionOS, `NoRuntimeXrProbe` everywhere else.
enum XrRuntimeProbeFactory {
    static func makeDefault() -> XrRuntimeProbe {
        #if os(visionOS)
            return VisionOsXrRuntimeProbe()
        #else
            return NoRuntimeXrProbe()
        #endif
    }
}

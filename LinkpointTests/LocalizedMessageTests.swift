import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 683: base `LocalizedMessage` (1d7b1ed6) descriptor
/// parity — key + named args, template rendering across the
/// shipped en/fr/ja copy, and the protocol-jargon guard.
final class LocalizedMessageTests: XCTestCase {
    func testOfBuildsKeyAndArgs() {
        let msg = LocalizedMessage.of(
            "inventory.offer_received",
            ("name", "Ada Resident")
        )
        XCTAssertEqual(msg.key, "inventory.offer_received")
        XCTAssertEqual(msg.args, ["name": "Ada Resident"])
        XCTAssertEqual(
            msg,
            LocalizedMessage(
                key: "inventory.offer_received",
                args: ["name": "Ada Resident"]
            )
        )
        XCTAssertEqual(LocalizedMessage.of("common.done").args, [:])
    }

    func testRenderedMatchesBaseVectorsAcrossLanguages() {
        // Templates are the base StringsTable copy asserted by
        // base LocalizedMessageTest for INVENTORY_OFFER_RECEIVED.
        let msg = LocalizedMessage.of(
            "inventory.offer_received",
            ("name", "Ada Resident")
        )
        XCTAssertEqual(
            msg.rendered(template: "Inventory offer \u{00B7} {name}"),
            "Inventory offer \u{00B7} Ada Resident"
        )
        XCTAssertEqual(
            msg.rendered(template: "Offre d'inventaire \u{00B7} {name}"),
            "Offre d'inventaire \u{00B7} Ada Resident"
        )
        XCTAssertEqual(
            msg.rendered(
                template: "\u{30A4}\u{30F3}\u{30D9}\u{30F3}"
                    + "\u{30C8}\u{30EA}\u{30AA}\u{30D5}"
                    + "\u{30A1}\u{30FC} \u{00B7} {name}"
            ),
            "\u{30A4}\u{30F3}\u{30D9}\u{30F3}\u{30C8}"
                + "\u{30EA}\u{30AA}\u{30D5}\u{30A1}\u{30FC}"
                + " \u{00B7} Ada Resident"
        )
    }

    func testRenderedKeepsUnknownAndDoesNotRescanArgs() {
        let msg = LocalizedMessage.of(
            "inventory.offer_received",
            ("name", "{status}")
        )
        XCTAssertEqual(
            msg.rendered(template: "{name} / {missing}"),
            "{status} / {missing}"
        )
    }

    func testProtocolJargonGuard() {
        XCTAssertTrue(
            LocalizedMessage.containsProtocolJargon(
                "EventQueueGet failed"
            )
        )
        XCTAssertTrue(
            LocalizedMessage.containsProtocolJargon("WebRTC error")
        )
        XCTAssertFalse(
            LocalizedMessage.containsProtocolJargon(
                "Inventory offer \u{00B7} Ada Resident"
            )
        )
        XCTAssertFalse(
            LocalizedMessage.containsProtocolJargon(
                "Voice chat is unavailable right now."
            )
        )
    }
}


/// Session 2016: Android `classifyRawErrorMessageResId` /
/// `toUserFacingError` (10fd2b2e) category parity — order,
/// capability arms, HTTP-status pattern, and fallback rules.
final class UserFacingErrorClassifierTests: XCTestCase {
    private func category(
        _ raw: String?
    ) -> UserFacingErrorCategory {
        UserFacingErrorClassifier.category(rawMessage: raw)
    }

    func testTimeoutArms() {
        XCTAssertEqual(category("Request timed out"), .timeout)
        XCTAssertEqual(category("TIMEOUT after 30s"), .timeout)
    }

    func testNotConnectedArms() {
        XCTAssertEqual(category("Not connected"), .notConnected)
        XCTAssertEqual(category("session disconnected"), .notConnected)
    }

    func testCapabilityArms() {
        XCTAssertEqual(
            category("no capability for FetchInventoryDescendents2"),
            .capabilityUnavailable
        )
        XCTAssertEqual(
            category("Capability unavailable"), .capabilityUnavailable
        )
        XCTAssertEqual(
            category("capability not available"),
            .capabilityUnavailable
        )
        XCTAssertEqual(
            category("missing capability"), .capabilityUnavailable
        )
        XCTAssertEqual(
            category("Missing ScriptResourceSummary"),
            .capabilityUnavailable
        )
        XCTAssertEqual(
            category("ScriptResourceDetails failed"),
            .capabilityUnavailable
        )
        XCTAssertEqual(
            category("FetchLibDescendents2 error"),
            .capabilityUnavailable
        )
        // Bare "capability" without an availability arm falls back.
        XCTAssertEqual(category("capability granted"), .fallback)
    }

    func testServerArms() {
        XCTAssertEqual(
            category("HTTP 503 from grid"), .serverRequestFailed
        )
        XCTAssertEqual(
            category("status: 404"), .serverRequestFailed
        )
        XCTAssertEqual(
            category("status=500"), .serverRequestFailed
        )
        XCTAssertEqual(
            category("byte limit exceeded"), .serverRequestFailed
        )
        XCTAssertEqual(
            category("empty response"), .serverRequestFailed
        )
        XCTAssertEqual(
            category("unrecognized reply"), .serverRequestFailed
        )
        // 2xx/3xx and bare numbers are not status errors.
        XCTAssertEqual(category("HTTP 200 ok"), .fallback)
        XCTAssertEqual(category("error 503"), .fallback)
    }

    func testOfflineArms() {
        XCTAssertEqual(
            category("Unable to resolve host"), .offline
        )
        XCTAssertEqual(
            category("Network is unreachable"), .offline
        )
        XCTAssertEqual(category("Connection refused"), .offline)
        XCTAssertEqual(category("connection reset by peer"), .offline)
        XCTAssertEqual(category("No route to host"), .offline)
    }

    func testCategoryOrderMatchesAndroid() {
        // Timeout is checked before offline/server arms.
        XCTAssertEqual(
            category("timeout: connection refused"), .timeout
        )
        // Not-connected before capability.
        XCTAssertEqual(
            category("disconnected, capability unavailable"),
            .notConnected
        )
    }

    func testFallbackForNilBlankAndUnknown() {
        XCTAssertEqual(category(nil), .fallback)
        XCTAssertEqual(category("   "), .fallback)
        XCTAssertEqual(category("something else broke"), .fallback)
        XCTAssertEqual(
            UserFacingErrorClassifier.messageKey(
                rawMessage: nil, fallbackKey: "material_editor_load_failed"
            ),
            "material_editor_load_failed"
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.messageKey(
                rawMessage: "HTTP 502",
                fallbackKey: "material_editor_load_failed"
            ),
            "core_error_server_request_failed"
        )
    }

    func testResolveLiteralFallbackRules() {
        XCTAssertEqual(
            UserFacingErrorClassifier.resolve(
                rawMessage: "timed out", fallbackMessage: "Load failed"
            ),
            .catalogKey("core_error_timeout")
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.resolve(
                rawMessage: "???", fallbackMessage: "Load failed"
            ),
            .literal("Load failed")
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.resolve(
                rawMessage: "???", fallbackMessage: "  "
            ),
            .catalogKey("core_error_generic")
        )
    }

    func testMessageKeysMatchAndroidResourceNames() {
        XCTAssertEqual(
            UserFacingErrorCategory.timeout.messageKey,
            "core_error_timeout"
        )
        XCTAssertEqual(
            UserFacingErrorCategory.notConnected.messageKey,
            "core_notice_not_connected"
        )
        XCTAssertEqual(
            UserFacingErrorCategory.capabilityUnavailable.messageKey,
            "core_error_capability_unavailable"
        )
        XCTAssertEqual(
            UserFacingErrorCategory.serverRequestFailed.messageKey,
            "core_error_server_request_failed"
        )
        XCTAssertEqual(
            UserFacingErrorCategory.offline.messageKey,
            "core_error_offline"
        )
        XCTAssertNil(UserFacingErrorCategory.fallback.messageKey)
    }
}


/// Mirror cycle 1109: URLError arm, cancellation suppression,
/// material save/load fallback guard, invariant formatting.
final class UserFacingErrorURLErrorTests1109: XCTestCase {
    func testURLErrorCategoryArms() {
        XCTAssertEqual(
            UserFacingErrorClassifier.category(urlErrorCode: .timedOut),
            .timeout
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.category(
                urlErrorCode: .notConnectedToInternet
            ), .notConnected
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.category(
                urlErrorCode: .cannotFindHost
            ), .offline
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.category(
                urlErrorCode: .secureConnectionFailed
            ), .offline
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.category(
                urlErrorCode: .badURL
            ), .fallback
        )
    }

    func testCancellationSurfacesNothing() {
        XCTAssertNil(
            UserFacingErrorClassifier.category(urlErrorCode: .cancelled)
        )
        XCTAssertNil(
            UserFacingErrorClassifier.messageKey(
                urlErrorCode: .cancelled,
                fallbackKey: "material_editor_load_failed"
            )
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.messageKey(
                urlErrorCode: .timedOut,
                fallbackKey: "material_editor_load_failed"
            ), "core_error_timeout"
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.messageKey(
                urlErrorCode: .badURL,
                fallbackKey: "material_editor_load_failed"
            ), "material_editor_load_failed"
        )
    }

    func testMaterialSaveLoadFallbackGuard() {
        XCTAssertEqual(
            UserFacingErrorClassifier.materialFallbackKey(
                isSave: false, loadKey: "mat.load_failed",
                saveKey: "mat.save_failed"
            ), "mat.load_failed"
        )
        XCTAssertEqual(
            UserFacingErrorClassifier.materialFallbackKey(
                isSave: true, loadKey: "mat.load_failed",
                saveKey: "mat.save_failed"
            ), "mat.save_failed"
        )
        // Android defect: save reusing the load string refused.
        XCTAssertNil(
            UserFacingErrorClassifier.materialFallbackKey(
                isSave: true, loadKey: "mat.load_failed",
                saveKey: "mat.load_failed"
            )
        )
        XCTAssertNil(
            UserFacingErrorClassifier.materialFallbackKey(
                isSave: true, loadKey: "mat.load_failed", saveKey: ""
            )
        )
    }

    func testInvariantMaterialFormatting() {
        XCTAssertEqual(
            MaterialInvariantFormat.hexColor(
                red: 1, green: 0.5, blue: 0
            ), "#FF8000"
        )
        XCTAssertEqual(
            MaterialInvariantFormat.hexColor(
                red: -1, green: 2, blue: .nan
            ), "#00FF00"
        )
        XCTAssertEqual(
            MaterialInvariantFormat.uvNumber(value: 1.5), "1.50"
        )
        XCTAssertEqual(
            MaterialInvariantFormat.uvNumber(
                value: .infinity, decimals: 99
            ), "0.000000"
        )
        XCTAssertEqual(
            MaterialInvariantFormat.uvNumber(
                value: 0.25, decimals: -3
            ), "0"
        )
    }
}

/// Mirror cycle 1110: every key the classifier can emit
/// exists in Localizable.xcstrings (all 11 locales, values
/// from Android strings at f016491c); pin the emitted set
/// so a new category cannot ship without catalog entries.
final class UserFacingErrorCatalogKeysTests1110: XCTestCase {
    func testCoreErrorCatalogKeys1110() {
        let emitted: Set<String> = [
            UserFacingErrorCategory.timeout.messageKey,
            UserFacingErrorCategory.notConnected.messageKey,
            UserFacingErrorCategory.capabilityUnavailable.messageKey,
            UserFacingErrorCategory.serverRequestFailed.messageKey,
            UserFacingErrorCategory.offline.messageKey,
            UserFacingErrorClassifier.genericKey,
        ].compactMap { $0 }.reduce(into: Set<String>()) {
            $0.insert($1)
        }
        XCTAssertEqual(emitted, [
            "core_error_timeout",
            "core_notice_not_connected",
            "core_error_capability_unavailable",
            "core_error_server_request_failed",
            "core_error_offline",
            "core_error_generic",
        ])
        XCTAssertNil(UserFacingErrorCategory.fallback.messageKey)
    }
}

/// Session s2016: typed material/pathfinding/region-debug
/// error specs (Android d7141451) - branch rules and the
/// emitted catalog-key set.
final class AuthoringEstateErrorSpecTests2016: XCTestCase {
    func testMaterialNamedAndPlainVariants() {
        XCTAssertEqual(
            MaterialAuthoringErrorKind.notAMaterial
                .spec(itemName: "  Oak  ").key,
            "material_editor_error_not_a_material_named"
        )
        XCTAssertEqual(
            MaterialAuthoringErrorKind.notAMaterial
                .spec(itemName: "  Oak  ").args,
            ["name": "Oak"]
        )
        XCTAssertEqual(
            MaterialAuthoringErrorKind.notAMaterial
                .spec(itemName: "   ").key,
            "material_editor_error_not_a_material"
        )
        XCTAssertEqual(
            MaterialAuthoringErrorKind.createTimeout.spec().key,
            "material_editor_error_create_timeout"
        )
    }

    func testMaterialStatusAndDetailVariants() {
        XCTAssertEqual(
            MaterialAuthoringErrorKind.uploadHttpError
                .spec(httpStatus: 503).args,
            ["status": "503"]
        )
        XCTAssertEqual(
            MaterialAuthoringErrorKind.uploadHttpError.spec().key,
            "material_editor_error_upload_http"
        )
        XCTAssertEqual(
            MaterialAuthoringErrorKind.saveFailedState
                .spec(detail: " quota ").args,
            ["detail": "quota"]
        )
        XCTAssertEqual(
            MaterialAuthoringErrorKind.saveFailedState
                .spec(detail: "").key,
            "material_editor_error_save_failed_state"
        )
        XCTAssertEqual(
            MaterialAuthoringErrorKind.fallbackKey,
            "material_editor_save_failed"
        )
        XCTAssertEqual(MaterialAuthoringErrorKind.logTag, "MaterialEditor")
    }

    func testPathfindingSpecsAndBuildStudioResolution() {
        XCTAssertEqual(
            PathfindingErrorKind.httpError(
                capabilityName: "NavMesh", statusCode: 404
            ).spec.args,
            ["capability": "NavMesh", "status": "404"]
        )
        XCTAssertEqual(
            PathfindingErrorKind.buildStudioResolution(
                message: " kept ", lastError: .rebakeFailed
            ),
            .literal(" kept ")
        )
        XCTAssertEqual(
            PathfindingErrorKind.buildStudioResolution(
                message: " ", lastError: .rebakeFailed
            ),
            .catalogKey(
                "settings_estate_pathfinding_error_rebake_failed"
            )
        )
        XCTAssertEqual(
            PathfindingErrorKind.buildStudioResolution(
                message: "", lastError: nil
            ),
            .catalogKey(
                "settings_estate_pathfinding_linkset_update_failed"
            )
        )
        XCTAssertEqual(PathfindingErrorKind.logTag, "Pathfinding")
    }

    func testRegionDebugSpecs() {
        XCTAssertEqual(
            RegionDebugConsoleErrorKind.requestFailed(
                detail: " denied "
            ).spec.args,
            ["detail": "denied"]
        )
        XCTAssertEqual(
            RegionDebugConsoleErrorKind.requestFailed(
                detail: nil
            ).spec.key,
            "region_debug_console_error_request_failed"
        )
        XCTAssertEqual(
            RegionDebugConsoleErrorKind.unknown.spec.key,
            "region_debug_console_error_unknown"
        )
    }
}

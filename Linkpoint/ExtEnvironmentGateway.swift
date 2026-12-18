// ExtEnvironmentGateway.swift — Pure-Swift HTTP/LLSD client for Second Life's
// `ExtEnvironment` capability (compiled in LinkpointCore for direct `swift test`
// verification without `linkpoint_base`).
//
// Follows `AgentProfileLlsdCodec` (`CapabilityGateways.swift`) and
// `InventoryCapabilityUploadClient` (`InventoryCapabilityUploadClient.swift`):
//  - Validates capability URLs through `EndpointSecurityPolicy.filterCapabilityUrls`
//    and never sends requests to untrusted hosts.
//  - Verifies parcel/estate authority through `EepEditorSessionState.computeGridApplySupport`
//    (`ParcelAdminGatingPolicy`) before sending any HTTP request.
//  - Classifies HTTP responses through `CapsGonePolicy.classifyEnvironmentFetch(status:)`
//    and `EnvironmentGonePolicy.decide(...)` so HTTP 404/410 disables grid apply for
//    the current session without disconnecting or breaking local previews.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(FoundationXML)
    import FoundationXML
#endif

// MARK: - LLSD XML Codec

/// Pure-Swift LLSD XML encoder and response parser for the Second Life
/// `ExtEnvironment` capability.
enum ExtEnvironmentLlsdCodec {
    static let capabilityKey = "ExtEnvironment"
    static let contentType = "application/llsd+xml"
    static let acceptHeader = "application/llsd+xml"

    /// Classifies an incoming EEP LLSD settings payload through `EepSettingsPolicy`.
    static func classifySettingsPayload(_ descriptor: EepPayloadDescriptor) -> EepParseDecision {
        EepSettingsPolicy.classify(descriptor)
    }

    /// Evaluates whether applying an EEP setting to a local, parcel, or region
    /// target is permitted under RLVa, connectivity, and confirmation rules.
    static func evaluateApplyDecision(
        kind: EepSettingsKind,
        target: EepApplyTarget,
        rlvaCanSetBeforeFetch: Bool,
        rlvaCanSetAfterFetch: Bool,
        connected: Bool,
        confirmed: Bool
    ) -> EepApplyDecision {
        EepSettingsPolicy.applyDecision(
            kind: kind,
            target: target,
            rlvaCanSetEnvironmentBeforeFetch: rlvaCanSetBeforeFetch,
            rlvaCanSetEnvironmentAfterFetch: rlvaCanSetAfterFetch,
            connected: connected,
            confirmed: confirmed
        )
    }

    /// Validates and extracts the `ExtEnvironment` capability URL from
    /// `capabilities` using `EndpointSecurityPolicy.filterCapabilityUrls`.
    /// Returns `nil` when missing, empty, or blocked by security policy.
    static func validatedCapabilityURL(
        from capabilities: [String: String],
        policy: EndpointSecurityPolicy
    ) -> String? {
        let filtered = policy.filterCapabilityUrls(capabilities)
        guard let raw = filtered[capabilityKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    /// Builds the target `ExtEnvironment` URL for a Parcel or Region write.
    /// Parcel updates append `parcelid=<localId>` as a query parameter; region
    /// updates target the base capability URL directly.
    static func buildRequestURL(
        capabilityUrl: String,
        scope: EepGridApplyScope,
        parcelLocalId: Int?
    ) -> URL? {
        let trimmed = capabilityUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed) else {
            return nil
        }
        switch scope {
        case .region:
            return components.url
        case .parcel:
            guard let parcelLocalId, parcelLocalId >= 0 else { return nil }
            var items = components.queryItems ?? []
            items.removeAll { $0.name.lowercased() == "parcelid" }
            items.append(URLQueryItem(name: "parcelid", value: "\(parcelLocalId)"))
            components.queryItems = items
            return components.url
        }
    }

    /// Encodes `EepDraftState` sky, water, and day-cycle settings into a
    /// canonical LLSD XML payload for `ExtEnvironment`.
    static func encodeApplyPayload(
        draft: EepDraftState,
        scope: EepGridApplyScope,
        parcelLocalId: Int?
    ) -> Data {
        let sky = draft.buildSky()
        let water = draft.buildWater()
        let dayLengthSec = max(3600, Int(draft.dayLengthSeconds.rounded()))
        let clampedFraction = Double(EepRanges.clamp(draft.timeOfDayFraction, to: EepRanges.unit))
        let dayOffsetSec = draft.useFourPhaseCycle
            ? Int((clampedFraction * Double(dayLengthSec)).rounded())
            : 0
        let resolvedName = draft.assetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let escapedName = xmlEscape(resolvedName.isEmpty ? "Linkpoint Environment" : resolvedName)
        let targetParcelId = (scope == .parcel) ? (parcelLocalId ?? -1) : -1

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        <key>scope</key><string>\(scope.rawValue)</string>\
        <key>parcel_id</key><integer>\(targetParcelId)</integer>\
        <key>environment</key><map>\
        <key>day_name</key><string>\(escapedName)</string>\
        <key>day_length</key><integer>\(dayLengthSec)</integer>\
        <key>day_offset</key><integer>\(dayOffsetSec)</integer>\
        <key>use_four_phase_cycle</key><boolean>\(draft.useFourPhaseCycle ? "true" : "false")</boolean>\
        <key>time_of_day</key><real>\(formatReal(clampedFraction))</real>\
        <key>sky</key><map>\
        <key>sun_azimuth</key><real>\(formatReal(Double(sky.sunAzimuth)))</real>\
        <key>sun_elevation</key><real>\(formatReal(Double(sky.sunElevation)))</real>\
        <key>sunlight_color</key><array>\
        <real>\(formatReal(Double(sky.sunlightR)))</real>\
        <real>\(formatReal(Double(sky.sunlightG)))</real>\
        <real>\(formatReal(Double(sky.sunlightB)))</real>\
        <real>1.0</real>\
        </array>\
        <key>ambient</key><array>\
        <real>\(formatReal(Double(sky.ambientLevel)))</real>\
        <real>\(formatReal(Double(sky.ambientLevel)))</real>\
        <real>\(formatReal(Double(sky.ambientLevel)))</real>\
        <real>1.0</real>\
        </array>\
        <key>blue_horizon</key><array>\
        <real>\(formatReal(Double(sky.blueHorizonR)))</real>\
        <real>\(formatReal(Double(sky.blueHorizonG)))</real>\
        <real>\(formatReal(Double(sky.blueHorizonB)))</real>\
        <real>1.0</real>\
        </array>\
        <key>haze_horizon</key><real>\(formatReal(Double(sky.hazeHorizon)))</real>\
        <key>haze_density</key><real>\(formatReal(Double(sky.hazeDensity)))</real>\
        <key>cloud_shadow</key><real>\(formatReal(Double(sky.cloudShadow)))</real>\
        <key>cloud_scale</key><real>\(formatReal(Double(sky.cloudScale)))</real>\
        <key>star_brightness</key><real>\(formatReal(Double(sky.starBrightness)))</real>\
        <key>moon_brightness</key><real>\(formatReal(Double(sky.moonBrightness)))</real>\
        <key>gamma</key><real>\(formatReal(Double(sky.gamma)))</real>\
        <key>probe_ambiance</key><real>\(formatReal(Double(sky.probeAmbiance)))</real>\
        </map>\
        <key>water</key><map>\
        <key>water_fog_color</key><array>\
        <real>\(formatReal(Double(water.fogR)))</real>\
        <real>\(formatReal(Double(water.fogG)))</real>\
        <real>\(formatReal(Double(water.fogB)))</real>\
        <real>1.0</real>\
        </array>\
        <key>water_fog_density</key><real>\(formatReal(Double(water.waterFogDensity)))</real>\
        <key>underwater_fog_mod</key><real>\(formatReal(Double(water.underwaterFogMod)))</real>\
        <key>fresnel_scale</key><real>\(formatReal(Double(water.fresnelScale)))</real>\
        <key>fresnel_offset</key><real>\(formatReal(Double(water.fresnelOffset)))</real>\
        <key>blur_multiplier</key><real>\(formatReal(Double(water.blurMultiplier)))</real>\
        <key>wave1_direction</key><array>\
        <real>\(formatReal(Double(water.waveSpeed)))</real>\
        <real>0.0</real>\
        </array>\
        <key>wave2_direction</key><array>\
        <real>0.0</real>\
        <real>\(formatReal(Double(water.waveSpeed)))</real>\
        </array>\
        </map>\
        </map>\
        </map></llsd>
        """
        return Data(xml.utf8)
    }

    /// Parses an optional LLSD XML response from `ExtEnvironment`.
    /// Returns a server error message if the simulator explicitly responded
    /// with `success == false` (or `0`); returns `nil` when accepted or empty.
    static func parseServerRejectionMessage(from data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        let delegate = ExtEnvironmentResponseParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.foundRootMap else { return nil }
        if let rawSuccess = delegate.topLevel["success"]?.lowercased(),
           rawSuccess == "false" || rawSuccess == "0" {
            let message = delegate.topLevel["message"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let message, !message.isEmpty {
                return message
            }
            return "Simulator rejected the ExtEnvironment update."
        }
        return nil
    }

    static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func formatReal(_ value: Double) -> String {
        guard value.isFinite else { return "0.0" }
        return String(format: "%.6g", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

private final class ExtEnvironmentResponseParserDelegate: NSObject, XMLParserDelegate {
    private static let scalarTags: Set<String> = [
        "string", "integer", "real", "uuid", "uri", "boolean", "date",
    ]

    var foundRootMap = false
    var topLevel: [String: String] = [:]

    private var mapDepth = 0
    private var currentKey: String?
    private var capturingKey = false
    private var capturingValue = false
    private var buffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.lowercased()
        if tag == "map" {
            mapDepth += 1
            if mapDepth == 1 {
                foundRootMap = true
            }
            return
        }
        guard mapDepth == 1 else { return }
        if tag == "key" {
            capturingKey = true
            buffer = ""
        } else if Self.scalarTags.contains(tag), currentKey != nil {
            capturingValue = true
            buffer = ""
        } else if tag == "undef", let key = currentKey {
            topLevel[key] = ""
            currentKey = nil
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if capturingKey || capturingValue {
            buffer.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = elementName.lowercased()
        if tag == "map" {
            mapDepth = max(0, mapDepth - 1)
            return
        }
        guard mapDepth == 1 else { return }
        if tag == "key", capturingKey {
            currentKey = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            capturingKey = false
            buffer = ""
        } else if Self.scalarTags.contains(tag), capturingValue {
            if let key = currentKey {
                topLevel[key] = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            capturingValue = false
            currentKey = nil
            buffer = ""
        }
    }
}

// MARK: - ExtEnvironment Gateway

/// Outcome returned by `ExtEnvironmentGateway.applyEnvironment`.
enum ExtEnvironmentApplyOutcome: Equatable, Sendable {
    case applied(EepEnvironmentSnapshot)
    case notAuthorized
    case capabilityGone(CapabilityGoneError)
    case unavailable(String)
    case failed(String)
}

/// Protocol-typed gateway for publishing EEP environments via the HTTP/LLSD
/// `ExtEnvironment` capability.
protocol ExtEnvironmentGateway {
    func applyEnvironment(
        draft: EepDraftState,
        scope: EepGridApplyScope,
        parcelLocalId: Int?,
        parcelName: String?,
        regionName: String?,
        authority: ParcelAdminAuthorityContext,
        isEstateManager: Bool,
        hasSession: Bool
    ) async -> ExtEnvironmentApplyOutcome
}

/// Pure-Swift `ExtEnvironmentGateway` backed by `URLSession` (or an injectable
/// `DataLoader` for unit tests), `EndpointSecurityPolicy.filterCapabilityUrls`,
/// `ParcelAdminGatingPolicy`, and `CapsGonePolicy`.
final class LiveExtEnvironmentGateway: ExtEnvironmentGateway {
    typealias DataLoader = (URLRequest) async throws -> (Data, Int)

    private let capabilitiesProvider: @MainActor () -> [String: String]
    private let endpointPolicyProvider: @MainActor () -> EndpointSecurityPolicy
    private let onCapabilityGone: (@MainActor (String) -> Void)?
    private let dataLoader: DataLoader

    private static func makeEphemeralSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        #if !os(Linux)
            config.waitsForConnectivity = false
        #endif
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }

    init(
        capabilitiesProvider: @escaping @MainActor () -> [String: String],
        endpointPolicyProvider: @escaping @MainActor () -> EndpointSecurityPolicy = { .publicOnly },
        onCapabilityGone: (@MainActor (String) -> Void)? = nil,
        dataLoader: DataLoader? = nil
    ) {
        self.capabilitiesProvider = capabilitiesProvider
        self.endpointPolicyProvider = endpointPolicyProvider
        self.onCapabilityGone = onCapabilityGone
        if let dataLoader {
            self.dataLoader = dataLoader
        } else {
            let session = Self.makeEphemeralSession()
            self.dataLoader = { request in
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (data, status)
            }
        }
    }

    func applyEnvironment(
        draft: EepDraftState,
        scope: EepGridApplyScope,
        parcelLocalId: Int?,
        parcelName: String?,
        regionName: String?,
        authority: ParcelAdminAuthorityContext,
        isEstateManager: Bool,
        hasSession: Bool
    ) async -> ExtEnvironmentApplyOutcome {
        guard hasSession else {
            return .unavailable("Not connected to grid.")
        }

        let capabilities = await capabilitiesProvider()
        let policy = await endpointPolicyProvider()
        guard let capUrl = ExtEnvironmentLlsdCodec.validatedCapabilityURL(
            from: capabilities,
            policy: policy
        ) else {
            return .unavailable("ExtEnvironment capability is unavailable on this region.")
        }

        let support = EepEditorSessionState.computeGridApplySupport(
            hasExtEnvironmentCapability: true,
            parcel: authority.parcel,
            selfId: authority.selfId,
            groups: authority.groups,
            estateOwnerId: authority.estateOwnerId,
            isEstateManager: isEstateManager,
            isGodlike: authority.isGodlike
        )
        switch scope {
        case .parcel:
            guard support.parcel else { return .notAuthorized }
        case .region:
            guard support.region else { return .notAuthorized }
        }

        guard let requestURL = ExtEnvironmentLlsdCodec.buildRequestURL(
            capabilityUrl: capUrl,
            scope: scope,
            parcelLocalId: parcelLocalId
        ) else {
            return .failed(
                scope == .parcel
                    ? "Active parcel ID is unavailable for EEP publish."
                    : "ExtEnvironment capability URL is invalid."
            )
        }

        var request = URLRequest(url: requestURL)
        request.httpMethod = "PUT"
        request.setValue(ExtEnvironmentLlsdCodec.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(ExtEnvironmentLlsdCodec.acceptHeader, forHTTPHeaderField: "Accept")
        request.httpBody = ExtEnvironmentLlsdCodec.encodeApplyPayload(
            draft: draft,
            scope: scope,
            parcelLocalId: parcelLocalId
        )

        do {
            let (data, status) = try await dataLoader(request)
            switch CapsGonePolicy.classifyEnvironmentFetch(status: status) {
            case .ok:
                if let rejection = ExtEnvironmentLlsdCodec.parseServerRejectionMessage(from: data) {
                    return .failed(rejection)
                }
                let updated = EepEnvironmentSnapshot(
                    sky: draft.buildSky(),
                    water: draft.buildWater(),
                    dayLengthSeconds: draft.dayLengthSeconds,
                    regionName: regionName,
                    parcelLocalId: parcelLocalId,
                    parcelName: parcelName
                )
                return .applied(updated)
            case .gone(let error):
                let decision = EnvironmentGonePolicy.decide(
                    currentEnvironmentBase: capUrl,
                    goneBase: capUrl
                )
                if decision.forgetEnvironmentBase {
                    await onCapabilityGone?(capUrl)
                }
                return .capabilityGone(error)
            case .httpFailure(let code, _):
                return .failed("ExtEnvironment update failed (HTTP \(code)).")
            }
        } catch {
            return .failed("ExtEnvironment request failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - EEP Grid Apply Coordinator

/// Pure-Swift `@MainActor` coordinator shared by `DockedPanelHostViews` and
/// `WorldViewportHostView` to synchronize `EepEditorSessionState` and
/// orchestrate grid-apply publishing through `RenderingSettingsStore` fallback
/// or `ExtEnvironmentGateway`.
@MainActor
enum EepGridApplyCoordinator {
    /// Synchronizes connection, region, parcel, RLVa, capability, and
    /// parcel/estate authority fields onto an `EepEditorSessionState`.
    static func syncSessionState(
        _ session: inout EepEditorSessionState,
        isConnected: Bool,
        regionName: String?,
        parcel: ParcelSnapshot?,
        rlvaEnabled: Bool,
        rlvaCanSetEnvironment: Bool,
        supportsInventoryAssetUpload: Bool,
        supportsBaseEepGridApply: Bool,
        sessionCapabilities: [String: String],
        endpointSecurityPolicy: EndpointSecurityPolicy,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        estateOwnerId: UUID?,
        isEstateManager: Bool,
        isGodlike: Bool
    ) {
        session.isConnected = isConnected
        session.regionName = regionName
        session.parcelLocalId = parcel?.localId
        session.parcelName = parcel?.displayName
        session.rlvaEnabled = rlvaEnabled
        session.rlvaCanSetEnvironment = rlvaCanSetEnvironment
        session.supportsInventoryAssetUpload = supportsInventoryAssetUpload
        let hasExtEnvCap = isConnected && (
            ExtEnvironmentLlsdCodec.validatedCapabilityURL(
                from: sessionCapabilities,
                policy: endpointSecurityPolicy
            ) != nil || supportsBaseEepGridApply
        )
        session.updateGridApplySupport(
            hasExtEnvironmentCapability: hasExtEnvCap,
            parcel: parcel?.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId,
            isEstateManager: isEstateManager,
            isGodlike: isGodlike
        )
    }

    /// Orchestrates an EEP grid apply for either parcel or region scope:
    /// guards `isWorking`, transitions via `beginGridApply`, falls back to
    /// `renderingSettingsStore.applyEepToGrid` when direct `ExtEnvironment`
    /// capability is absent, otherwise assembles `ParcelAdminAuthorityContext`
    /// and invokes `gateway` (defaulting to `LiveExtEnvironmentGateway`).
    static func applyToGrid(
        scope: EepGridApplyScope,
        draft: EepDraftState,
        readSession: @MainActor () -> EepEditorSessionState,
        updateSession: @MainActor ((inout EepEditorSessionState) -> Void) -> Void,
        hasSession: Bool,
        fallbackRegionName: String?,
        parcel: ParcelSnapshot?,
        lifecycleStore: SessionLifecycleStore,
        renderingSettingsStore: RenderingSettingsStore,
        selfId: UUID?,
        groups: [ParcelAdminGroup],
        estateOwnerId: UUID?,
        isEstateManager: Bool,
        isGodlike: Bool,
        onCapabilityGoneResync: @MainActor () -> Void,
        gateway: (any ExtEnvironmentGateway)? = nil
    ) async {
        let initialSession = readSession()
        guard !initialSession.isWorking else { return }
        updateSession { $0.beginGridApply(scope) }

        let parcelLocalId = initialSession.parcelLocalId ?? parcel?.localId
        let hasDirectExtEnvCap = ExtEnvironmentLlsdCodec.validatedCapabilityURL(
            from: lifecycleStore.sessionCapabilities,
            policy: lifecycleStore.endpointSecurityPolicy
        ) != nil
        if !hasDirectExtEnvCap && renderingSettingsStore.baseCapabilities.eepGridApply {
            let result = await renderingSettingsStore.applyEepToGrid(
                scope: scope,
                parcelLocalId: parcelLocalId,
                draft: draft
            )
            switch result {
            case .success(let updated):
                renderingSettingsStore.clearEepLocalPreview()
                updateSession {
                    $0.completeGridApply(
                        scope: scope,
                        updatedRegionEnvironment: updated
                    )
                }
            case .failure(let error):
                updateSession {
                    $0.failGridApply(
                        scope: scope,
                        message: error.localizedDescription
                    )
                }
            }
            return
        }

        let authority = ParcelAdminAuthorityContext(
            parcel: parcel?.adminParcel,
            selfId: selfId,
            groups: groups,
            estateOwnerId: estateOwnerId,
            isGodlike: isGodlike
        )
        let parcelName = initialSession.parcelName ?? parcel?.displayName
        let regionName = initialSession.regionName ?? fallbackRegionName
        let activeGateway: any ExtEnvironmentGateway = gateway ?? LiveExtEnvironmentGateway(
            capabilitiesProvider: { lifecycleStore.sessionCapabilities },
            endpointPolicyProvider: { lifecycleStore.endpointSecurityPolicy },
            onCapabilityGone: { goneUrl in
                lifecycleStore.forgetGoneCapability(
                    ExtEnvironmentLlsdCodec.capabilityKey,
                    matching: goneUrl
                )
            }
        )

        let outcome = await activeGateway.applyEnvironment(
            draft: draft,
            scope: scope,
            parcelLocalId: parcelLocalId,
            parcelName: parcelName,
            regionName: regionName,
            authority: authority,
            isEstateManager: isEstateManager,
            hasSession: hasSession
        )
        switch outcome {
        case .applied(let updated):
            renderingSettingsStore.clearEepLocalPreview()
            updateSession {
                $0.completeGridApply(
                    scope: scope,
                    updatedRegionEnvironment: updated
                )
            }
        case .capabilityGone(let error):
            onCapabilityGoneResync()
            updateSession {
                $0.failGridApply(
                    scope: scope,
                    message: "ExtEnvironment capability is unavailable on this region (HTTP \(error.status)). Local preview and saved presets remain active."
                )
            }
        case .notAuthorized:
            updateSession {
                $0.failGridApply(scope: scope, message: nil)
            }
        case .unavailable(let message), .failed(let message):
            updateSession {
                $0.failGridApply(scope: scope, message: message)
            }
        }
    }
}

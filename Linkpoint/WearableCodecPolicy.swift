// Mirror cycle 530 (iOS): Android PR #332 merge
// 629029d6982ecadc342408e9bb54691a5625531b "Unify wearable
// codecs and avatar_lad.xml slider bounds" (9 files
// +682/-470) — one canonical LLWearable v22 codec, typed
// permissions/sale info, true avatar_lad.xml valueMin/
// valueMax conversion, type-aware slider lookup with
// editable (shape) precedence on shared IDs.
//
// iOS gap this closes: cycle-479 SsaWearableAssetCodec is
// shape-only — description dropped, permissions/sale kept
// as raw blocks, any version accepted, no BOM/NUL strip,
// parameters/textures sorted on serialize at %.4f, blank
// line after the name, existing version re-emitted.
// Cycle-487 BodyShapeEditorPolicy already carries
// valueMin/valueMax + normalized conversion and the
// 83-slider ShapeSliderCatalog; credited, reused below,
// not duplicated. Non-shape slider catalogs (skin/hair/
// eyes/clothing bounds hydration) are base-table work
// (U-67) — specs arrive as input, never invented here.
//
// iOS PARAMETERS (translation, never Android/macOS copy):
// pure policy for the single-window touch shell; slider
// values feed the 44pt-floor sheet controls, safe areas
// and strict lifecycle stay with the live wiring
// (G-530-1). No Xcode here: UNVERIFIED-ON-APPLE,
// Appetize owed (G-530-2).
//
// Android defects recorded, NOT copied:
//  - applyToVisualParams truncates normalized*255 to Int;
//    here the byte rounds (catalog precedent).
//  - Deprecated LLWearableCodec/Asset/Permissions/SaleInfo
//    and LegacyBaking wrappers kept for compatibility;
//    iOS has no such binary surface, so no wrappers —
//    the Ssa codec is superseded by this contract at
//    wiring time, not wrapped.
//  - Serialize silently writes non-finite floats as "0";
//    kept wire-safe here but pinned by test + this note,
//    never treated as a valid edited value upstream.
//  - Duplicate parameter/texture IDs: last value wins at
//    first insertion position (LinkedHashMap); pinned
//    explicitly below instead of left implicit.
//  - PR body names sliderById(paramId, wearableType);
//    landed code is sliderFor(type, id) + SLIDER_BY_ID
//    putIfAbsent. Both semantics are pinned as landed.

import Foundation

/// Typed permissions block (LLPermissions legacy stream).
struct CanonicalWearablePermissions: Equatable {
    var version: Int = 0
    var baseMask: UInt32 = WearableCodecPolicy.permAll
    var ownerMask: UInt32 = WearableCodecPolicy.permAll
    var groupMask: UInt32 = 0
    var everyoneMask: UInt32 = 0
    var nextOwnerMask: UInt32 = WearableCodecPolicy.permDefaultNextOwner
    var creatorId: String = WearableCodecPolicy.nullUUID
    var ownerId: String = WearableCodecPolicy.nullUUID
    var lastOwnerId: String = WearableCodecPolicy.nullUUID
    var groupId: String = WearableCodecPolicy.nullUUID

    /// Owner modify needs baseMask too (intersection).
    var isModifiable: Bool {
        (ownerMask & WearableCodecPolicy.permModify) != 0
            && (baseMask & WearableCodecPolicy.permModify) != 0
    }
}

/// Typed sale-info block (LLSaleInfo legacy stream).
struct CanonicalWearableSaleInfo: Equatable {
    var version: Int = 0
    var saleType: String = "not"
    var salePrice: Int = 10
}

struct CanonicalWearableParameter: Equatable {
    var id: Int
    var value: Float
}

struct CanonicalWearableTexture: Equatable {
    var teIndex: Int
    var textureId: String
}

/// One slider spec tagged with its wearable type code
/// (Shape 0, Skin 1, Hair 2, Eyes 3, clothing above).
/// ShapeSliderSpec itself carries no type on iOS yet.
struct WearableSliderSpec: Equatable {
    var spec: ShapeSliderSpec
    var wearableTypeCode: Int = 0
}

/// Canonical LLWearable asset: header, description, typed
/// permissions/sale, type code, and parameter/texture
/// entries in insertion order (NULL texture retained).
struct CanonicalWearable: Equatable {
    var version: Int = WearableCodecPolicy.formatVersion
    var name: String = ""
    var description: String = ""
    var permissions = CanonicalWearablePermissions()
    var saleInfo = CanonicalWearableSaleInfo()
    var typeCode: Int = 0
    var parameters: [CanonicalWearableParameter] = []
    var textures: [CanonicalWearableTexture] = []

    func parameterValue(_ paramId: Int) -> Float? {
        parameters.first { $0.id == paramId }?.value
    }

    func textureId(_ teIndex: Int) -> String? {
        textures.first { $0.teIndex == teIndex }?.textureId
    }

    /// Replace in place (order kept) or append.
    func withParameter(_ paramId: Int, _ value: Float) -> CanonicalWearable {
        var copy = self
        if let i = copy.parameters.firstIndex(where: { $0.id == paramId }) {
            copy.parameters[i].value = value
        } else {
            copy.parameters.append(
                CanonicalWearableParameter(id: paramId, value: value)
            )
        }
        return copy
    }

    func withTexture(_ teIndex: Int, _ textureId: String) -> CanonicalWearable {
        var copy = self
        let normalized = textureId.lowercased()
        if let i = copy.textures.firstIndex(where: { $0.teIndex == teIndex }) {
            copy.textures[i].textureId = normalized
        } else {
            copy.textures.append(CanonicalWearableTexture(
                teIndex: teIndex, textureId: normalized
            ))
        }
        return copy
    }

    /// Normalized 0...1 read via true avatar_lad bounds;
    /// absent parameter falls back to the spec default.
    func readSliderNormalized(_ spec: ShapeSliderSpec) -> Double {
        guard let raw = parameterValue(spec.resolvedWearableParamId) else {
            return spec.defaultNormalized
        }
        return BodyShapeEditorPolicy.wearableFloatToNormalized(
            spec: spec, value: Double(raw)
        )
    }

    func withSliderNormalized(
        _ spec: ShapeSliderSpec, _ normalized: Double
    ) -> CanonicalWearable {
        withParameter(
            spec.resolvedWearableParamId,
            Float(BodyShapeEditorPolicy.normalizedToWearableFloat(
                spec: spec, normalized: normalized
            ))
        )
    }

    /// Overlay slider bytes onto this wearable, preserving
    /// unedited parameters, metadata and textures.
    func withVisualParams(
        _ visualParams: [UInt8], specs: [WearableSliderSpec]
    ) -> CanonicalWearable {
        var result = self
        result.version = WearableCodecPolicy.formatVersion
        for entry in specs where visualParams.indices.contains(entry.spec.paramIndex) {
            let normalized = BodyShapeEditorPolicy.readSlider(
                visualParams: visualParams, spec: entry.spec
            )
            result = result.withSliderNormalized(entry.spec, normalized)
        }
        return result
    }

    /// Project this wearable's known parameters (specs of
    /// its own type only) onto a 249-byte visual-param
    /// array; unknown type/params leave bytes untouched.
    func applyToVisualParams(
        base: [UInt8], specs: [WearableSliderSpec]
    ) -> [UInt8] {
        var out = WearableCodecPolicy.ensureStandardParamArray(base)
        for entry in specs where entry.wearableTypeCode == typeCode {
            guard let raw = parameterValue(entry.spec.resolvedWearableParamId),
                  out.indices.contains(entry.spec.paramIndex) else { continue }
            let normalized = BodyShapeEditorPolicy.wearableFloatToNormalized(
                spec: entry.spec, value: Double(raw)
            )
            out[entry.spec.paramIndex] =
                ShapeSliderCatalog.normalizedToByte(normalized)
        }
        return out
    }

    /// Canonical v22 text: name line, description line
    /// (possibly empty), then permissions — no extra
    /// blank separator line.
    func serialize() -> String {
        var out = "LLWearable version \(WearableCodecPolicy.formatVersion)\n"
        out += WearableCodecPolicy.sanitizeSingleLine(name) + "\n"
        out += WearableCodecPolicy.sanitizeSingleLine(description) + "\n"
        out += "\tpermissions \(permissions.version)\n\t{\n"
        out += "\t\tbase_mask\t\(WearableCodecPolicy.formatMask(permissions.baseMask))\n"
        out += "\t\towner_mask\t\(WearableCodecPolicy.formatMask(permissions.ownerMask))\n"
        out += "\t\tgroup_mask\t\(WearableCodecPolicy.formatMask(permissions.groupMask))\n"
        out += "\t\teveryone_mask\t\(WearableCodecPolicy.formatMask(permissions.everyoneMask))\n"
        out += "\t\tnext_owner_mask\t\(WearableCodecPolicy.formatMask(permissions.nextOwnerMask))\n"
        out += "\t\tcreator_id\t\(permissions.creatorId)\n"
        out += "\t\towner_id\t\(permissions.ownerId)\n"
        out += "\t\tlast_owner_id\t\(permissions.lastOwnerId)\n"
        out += "\t\tgroup_id\t\(permissions.groupId)\n"
        out += "\t}\n"
        out += "\tsale_info\t\(saleInfo.version)\n"
        out += "\t{\n"
        let saleType = saleInfo.saleType.trimmingCharacters(
            in: .whitespaces
        ).isEmpty ? "not" : saleInfo.saleType
        out += "\t\tsale_type\t\(saleType)\n"
        out += "\t\tsale_price\t\(saleInfo.salePrice)\n"
        out += "\t}\n"
        out += "type \(typeCode)\n"
        out += "parameters \(parameters.count)\n"
        for entry in parameters {
            out += "\(entry.id) \(WearableCodecPolicy.formatParamFloat(entry.value))\n"
        }
        out += "textures \(textures.count)\n"
        for entry in textures {
            out += "\(entry.teIndex) \(entry.textureId)\n"
        }
        return out
    }

    func serializeData() -> Data { Data(serialize().utf8) }
}

enum WearableCodecError: Error, Equatable {
    case emptyPayload
    case blank
    case invalidHeader(String)
    case unsupportedVersion(Int)
    case invalidTypeLine(String)
}

enum WearableCodecPolicy {
    static let formatVersion = 22
    static let minSupportedVersion = 16
    static let nullUUID = "00000000-0000-0000-0000-000000000000"
    static let permTransfer: UInt32 = 0x0000_2000
    static let permModify: UInt32 = 0x0000_4000
    static let permCopy: UInt32 = 0x0000_8000
    static let permMove: UInt32 = 0x0008_0000
    static let permAll: UInt32 = 0x7FFF_FFFF
    static let permDefaultNextOwner: UInt32 = 0x0008_2000

    // MARK: Slider lookup (type-aware, shape precedence)

    static func slidersFor(
        typeCode: Int, in specs: [WearableSliderSpec]
    ) -> [WearableSliderSpec] {
        specs.filter { $0.wearableTypeCode == typeCode }
    }

    /// Curated slider for one wearable type + parameter ID.
    static func sliderFor(
        typeCode: Int, paramId: Int, in specs: [WearableSliderSpec]
    ) -> WearableSliderSpec? {
        specs.first {
            $0.wearableTypeCode == typeCode && $0.spec.id == paramId
        }
    }

    /// Cross-type lookup: editable (shape) specs win on
    /// shared IDs (656/675/676/678), then first other.
    static func sliderById(
        _ paramId: Int,
        editable: [WearableSliderSpec],
        others: [WearableSliderSpec]
    ) -> WearableSliderSpec? {
        editable.first { $0.spec.id == paramId }
            ?? others.first { $0.spec.id == paramId }
    }

    // MARK: Default construction

    static func createDefault(
        typeCode: Int,
        name: String,
        description: String = "",
        creatorId: String = nullUUID,
        ownerId: String = nullUUID,
        specs: [WearableSliderSpec],
        seedVisualParams: [UInt8]? = nil
    ) -> CanonicalWearable {
        var wearable = CanonicalWearable(
            name: name,
            description: description,
            permissions: CanonicalWearablePermissions(
                creatorId: creatorId.lowercased(),
                ownerId: ownerId.lowercased(),
                lastOwnerId: ownerId.lowercased()
            ),
            typeCode: typeCode
        )
        for entry in slidersFor(typeCode: typeCode, in: specs) {
            let normalized: Double
            if let seed = seedVisualParams, !seed.isEmpty {
                normalized = BodyShapeEditorPolicy.readSlider(
                    visualParams: seed, spec: entry.spec
                )
            } else {
                normalized = entry.spec.defaultNormalized
            }
            wearable = wearable.withSliderNormalized(entry.spec, normalized)
        }
        return wearable
    }

    // MARK: Parsing

    static func parse(_ data: Data) throws -> CanonicalWearable {
        guard !data.isEmpty else { throw WearableCodecError.emptyPayload }
        var bytes = [UInt8](data)
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            bytes.removeFirst(3)
        }
        while bytes.last == 0 { bytes.removeLast() }
        return try parse(String(decoding: bytes, as: UTF8.self))
    }

    static func parse(_ text: String) throws -> CanonicalWearable {
        var cleaned = text
        if cleaned.hasPrefix("\u{FEFF}") { cleaned.removeFirst() }
        while cleaned.hasSuffix("\0") { cleaned.removeLast() }
        let lines = cleaned
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var idx = 0
        while idx < lines.count,
              lines[idx].trimmingCharacters(in: .whitespaces).isEmpty {
            idx += 1
        }
        guard idx < lines.count else { throw WearableCodecError.blank }
        let header = lines[idx].trimmingCharacters(in: .whitespaces)
        let prefix = "LLWearable version "
        guard header.hasPrefix(prefix) else {
            throw WearableCodecError.invalidHeader(header)
        }
        let versionText = header.dropFirst(prefix.count)
            .trimmingCharacters(in: .whitespaces)
        guard let version = Int(versionText) else {
            throw WearableCodecError.invalidHeader(header)
        }
        guard (minSupportedVersion ... formatVersion).contains(version) else {
            throw WearableCodecError.unsupportedVersion(version)
        }
        idx += 1

        func nextContentLine() -> String {
            guard idx < lines.count, !isSectionHeader(lines[idx]) else {
                return ""
            }
            defer { idx += 1 }
            return trimTrailingWhitespace(lines[idx])
        }
        let name = nextContentLine()
        let description = nextContentLine()

        var permissions = CanonicalWearablePermissions()
        var saleInfo = CanonicalWearableSaleInfo()
        var typeCode = 0
        var wearable = CanonicalWearable(
            version: version, name: name, description: description
        )

        while idx < lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            idx += 1
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("permissions") {
                let permVersion = Int(trimmed.dropFirst("permissions".count)
                    .trimmingCharacters(in: .whitespaces)) ?? 0
                let (block, next) = readBracedBlock(lines, idx)
                idx = next
                permissions = parsePermissions(version: permVersion, block: block)
            } else if trimmed.hasPrefix("sale_info") {
                let saleVersion = Int(trimmed.dropFirst("sale_info".count)
                    .trimmingCharacters(in: .whitespaces)) ?? 0
                let (block, next) = readBracedBlock(lines, idx)
                idx = next
                saleInfo = parseSaleInfo(version: saleVersion, block: block)
            } else if trimmed.hasPrefix("type ") || trimmed.hasPrefix("type\t") {
                let raw = trimmed.dropFirst("type".count)
                    .trimmingCharacters(in: .whitespaces)
                guard let parsed = Int(raw) else {
                    throw WearableCodecError.invalidTypeLine(trimmed)
                }
                typeCode = parsed
            } else if trimmed.hasPrefix("parameters") {
                let declared = Int(trimmed.dropFirst("parameters".count)
                    .trimmingCharacters(in: .whitespaces)) ?? 0
                var read = 0
                while idx < lines.count, read < declared {
                    let line = lines[idx].trimmingCharacters(in: .whitespaces)
                    if line.isEmpty { idx += 1; continue }
                    if line.hasPrefix("textures") { break }
                    let tokens = line.split(whereSeparator: { $0.isWhitespace })
                    if tokens.count >= 2, let paramId = Int(tokens[0]),
                       let value = Float(tokens[1]), value.isFinite {
                        wearable = wearable.withParameter(paramId, value)
                    }
                    idx += 1
                    read += 1
                }
            } else if trimmed.hasPrefix("textures") {
                let declared = Int(trimmed.dropFirst("textures".count)
                    .trimmingCharacters(in: .whitespaces)) ?? 0
                var read = 0
                while idx < lines.count, read < declared {
                    let line = lines[idx].trimmingCharacters(in: .whitespaces)
                    if line.isEmpty { idx += 1; continue }
                    let tokens = line.split(whereSeparator: { $0.isWhitespace })
                    if tokens.count >= 2, let teIndex = Int(tokens[0]),
                       let uuid = normalizedUUID(String(tokens[1])) {
                        wearable = wearable.withTexture(teIndex, uuid)
                    }
                    idx += 1
                    read += 1
                }
            }
        }
        wearable.permissions = permissions
        wearable.saleInfo = saleInfo
        wearable.typeCode = typeCode
        return wearable
    }

    // MARK: Formatting helpers

    static func formatMask(_ mask: UInt32) -> String {
        String(format: "%08x", mask)
    }

    static func formatParamFloat(_ value: Float) -> String {
        guard value.isFinite, value != 0 else { return "0" }
        if abs(value) < 1e-6 { return "\(value)" }
        var formatted = String(
            format: "%.6f", locale: Locale(identifier: "en_US"),
            Double(value)
        )
        while formatted.hasSuffix("0") { formatted.removeLast() }
        if formatted.hasSuffix(".") { formatted.removeLast() }
        return formatted == "-0" || formatted.isEmpty ? "0" : formatted
    }

    static func sanitizeSingleLine(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }

    static func ensureStandardParamArray(_ base: [UInt8]) -> [UInt8] {
        if base.count >= BodyShapeEditorPolicy.standardParamCount {
            return base
        }
        var out = ShapeSliderCatalog.neutralVisualParams()
        for i in base.indices where out.indices.contains(i) {
            out[i] = base[i]
        }
        return out
    }

    // MARK: Private parse helpers

    private static func isSectionHeader(_ rawLine: String) -> Bool {
        let t = rawLine.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("permissions") || t.hasPrefix("sale_info")
            || t.hasPrefix("type ") || t.hasPrefix("type\t")
            || t.hasPrefix("parameters") || t.hasPrefix("textures")
    }

    private static func trimTrailingWhitespace(_ raw: String) -> String {
        var result = raw
        while let last = result.last, last == " " || last == "\t" {
            result.removeLast()
        }
        return result
    }

    private static func readBracedBlock(
        _ lines: [String], _ start: Int
    ) -> ([String], Int) {
        var idx = start
        while idx < lines.count,
              lines[idx].trimmingCharacters(in: .whitespaces).isEmpty {
            idx += 1
        }
        if idx < lines.count,
           lines[idx].trimmingCharacters(in: .whitespaces) == "{" {
            idx += 1
        }
        var content: [String] = []
        while idx < lines.count {
            let t = lines[idx].trimmingCharacters(in: .whitespaces)
            idx += 1
            if t == "}" { break }
            if !t.isEmpty { content.append(t) }
        }
        return (content, idx)
    }

    private static func normalizedUUID(_ raw: String) -> String? {
        UUID(uuidString: raw)?.uuidString.lowercased()
    }

    private static func parsePermissions(
        version: Int, block: [String]
    ) -> CanonicalWearablePermissions {
        var result = CanonicalWearablePermissions(version: version)
        for line in block {
            let tokens = line.split(
                maxSplits: 1, whereSeparator: { $0.isWhitespace }
            )
            guard tokens.count == 2 else { continue }
            let key = String(tokens[0])
            let raw = String(tokens[1]).trimmingCharacters(in: .whitespaces)
            switch key {
            case "base_mask":
                if let v = UInt32(raw, radix: 16) { result.baseMask = v }
            case "owner_mask":
                if let v = UInt32(raw, radix: 16) { result.ownerMask = v }
            case "group_mask":
                if let v = UInt32(raw, radix: 16) { result.groupMask = v }
            case "everyone_mask":
                if let v = UInt32(raw, radix: 16) { result.everyoneMask = v }
            case "next_owner_mask":
                if let v = UInt32(raw, radix: 16) { result.nextOwnerMask = v }
            case "creator_id":
                if let v = normalizedUUID(raw) { result.creatorId = v }
            case "owner_id":
                if let v = normalizedUUID(raw) { result.ownerId = v }
            case "last_owner_id":
                if let v = normalizedUUID(raw) { result.lastOwnerId = v }
            case "group_id":
                if let v = normalizedUUID(raw) { result.groupId = v }
            default:
                break
            }
        }
        return result
    }

    private static func parseSaleInfo(
        version: Int, block: [String]
    ) -> CanonicalWearableSaleInfo {
        var result = CanonicalWearableSaleInfo(version: version)
        for line in block {
            let tokens = line.split(
                maxSplits: 1, whereSeparator: { $0.isWhitespace }
            )
            guard tokens.count == 2 else { continue }
            let raw = String(tokens[1]).trimmingCharacters(in: .whitespaces)
            switch String(tokens[0]) {
            case "sale_type": result.saleType = raw
            case "sale_price":
                if let v = Int(raw) { result.salePrice = v }
            default: break
            }
        }
        return result
    }
}

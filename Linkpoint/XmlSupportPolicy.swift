// Linkpoint for iOS — XXE-hardened XML support contract
// (mirror cycle 453, STAGED behind s896; do not push).
//
// Source: Android PR #90, merge f089254e, commit
// 90d3ee76d7a34545a2f6ca1fe463cf3372dbcfc0 "Consolidate
// XXE-hardened DOM parsers into internal XmlSupport"
// (7 files +341/-172, read exactly via PAT gh.py). New
// core util/XmlSupport.kt (77 lines): disallow-doctype-decl
// =true, external-general/parameter-entities=false,
// expandEntityReferences=false; childElements /
// firstChildByTag / childElementsByTag are DIRECT children
// only (null parent -> empty/nil); escapeXml escapes & < >
// always and " ' only when escapeQuotes=true. Rewired:
// Llsd, Login (grid-info), XmlRpc, ColladaToGltfConverter,
// MeshUploadEncoder. XmlSupportTest (+221, 7 tests) pins
// XXE rejection per surface, grid-info null fallback on
// XXE and on non-XML HTML, Collada error wrapping, direct-
// children traversal, and both escape modes.
//
// iOS translation (touch, single-window phone/tablet, safe
// areas, strict lifecycle; never a macOS copy). Foundation
// XMLParser has no disallow-doctype switch, so the closed
// door is: (1) pre-scan for <!DOCTYPE / <!ENTITY and reject
// before parsing, (2) shouldResolveExternalEntities=false
// pinned explicitly, (3) unresolved entity = failure.
// Audit 2026-12-11, local ~/workspace/linkpoint-apple
// (remote head 22510a82 per coordinator):
//  * CREDITED, not re-mirrored: ColladaToGltfConverter.swift
//    :94-99 DOCTYPE/ENTITY pre-scan (first 8192 bytes,
//    uppercased) throwing conversionFailed("Invalid
//    Collada (.dae) XML: ..."), XmlElement.parse :657-661
//    pins shouldResolveExternalEntities=false, unresolved
//    entity recorded as error :698-700. MeshUploadEncoder
//    .swift:167-168 same pre-scan throwing malformedMesh,
//    parsing via the same XmlElement.parse. XmlElement
//    firstChild/children(named:) :642-648 are already
//    direct-children-only (descendants(named:) is the
//    separate, explicit recursive walk).
//  * GAP FIXED BY THIS STAGE (patch in LANDING-NOTE):
//    Poser.swift:600 PoserRecordReader.readJoints creates
//    XMLParser(data:) with NO shouldResolveExternalEntities
//    pin and NO DOCTYPE/ENTITY pre-scan. It is the shell's
//    one LLSD-XML reader (linkpoint-pose records, incl.
//    per-account .llsd.xml files on disk), so untrusted
//    pose files reach it. Patch routes it through
//    hardenedParser(data:) below and returns nil (its
//    existing malformed-record result) on a forbidden
//    declaration — the iOS analogue of Android Llsd
//    rejecting the XXE payload (there: SAXParseException;
//    here the reader's contract is nil, never a half pose).
//  * NO SHELL SURFACE, contract only: XML-RPC and grid-info
//    parsing live in the shared core/base, not this shell
//    (grep: no Swift XmlRpc/gridinfo parser; CachingHttp
//    .swift:128 only excludes get_grid_info from caching).
//    Their Android pins are recorded below so any future
//    shell writer/parser adopts them verbatim: XML-RPC
//    XXE -> IllegalArgumentException "...not valid XML";
//    grid-info XXE or non-XML HTML -> null fallback, valid
//    gridinfo -> fields; escapeXml default mode for method
//    names, struct keys, string values, LLSD keys/strings/
//    dates. Base untouched this cycle (U-67 in flight).
//  * No Swift XML writer exists in the shell today (no
//    &amp;/&lt; escaping site), so escapeXml below is the
//    pinned contract for the first one, not a rewiring.
//
// Honest limits: the Collada 8192-byte pre-scan prefix can
// in principle be outrun by a >8 KiB prolog comment/PI
// before a DOCTYPE; hardenedParser scans the WHOLE data
// (pose records are small). Widening the Collada scan is a
// landing-time decision, noted in LANDING-NOTE, not silently
// changed here. No Xcode here — Apple proof pending,
// UNVERIFIED-ON-APPLE, honestly unwired until landing.

import Foundation
#if canImport(FoundationXML)
    import FoundationXML
#endif

public enum XmlSupportPolicy {
    /// Declarations that must never reach the parser
    /// (Android: disallow-doctype-decl=true). Matched
    /// case-insensitively, as at the credited Collada site.
    public static let forbiddenDeclarations =
        ["<!DOCTYPE", "<!ENTITY"]

    /// True when `data` carries a DOCTYPE or ENTITY
    /// declaration anywhere in it. Whole-data scan: callers
    /// with large payloads (Collada) keep their credited
    /// 8192-byte prefix scan until landing decides otherwise.
    public static func containsForbiddenDeclaration(
        _ data: Data
    ) -> Bool {
        let text = String(decoding: data, as: UTF8.self)
            .uppercased()
        return forbiddenDeclarations.contains {
            text.contains($0)
        }
    }

    /// The one way shell code creates an XMLParser:
    /// nil on a forbidden declaration, otherwise a parser
    /// with external entities explicitly unresolved
    /// (Android: external-general/parameter-entities=false,
    /// expandEntityReferences=false). Delegate wiring stays
    /// with the caller; an unresolved-entity callback must
    /// be treated as parse failure (Collada precedent).
    public static func hardenedParser(
        data: Data
    ) -> XMLParser? {
        guard !containsForbiddenDeclaration(data) else {
            return nil
        }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        return parser
    }

    /// Exact XmlSupport.escapeXml: & < > always; " and '
    /// only when `escapeQuotes` is true (attribute context).
    /// Default mode is what LLSD/XML-RPC writers use.
    public static func escapeXml(
        _ text: String, escapeQuotes: Bool = false
    ) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for c in text {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += escapeQuotes ? "&quot;" : "\""
            case "'": out += escapeQuotes ? "&apos;" : "'"
            default: out.append(c)
            }
        }
        return out
    }

    /// Per-surface disposition of the PR #90 pins on iOS.
    public enum Surface: String, Equatable {
        /// ColladaToGltfConverter + MeshUploadEncoder:
        /// pre-scan + pin already present; credited.
        case colladaCredited
        /// PoserRecordReader LLSD-XML: gap; staged patch
        /// routes through hardenedParser, nil on XXE.
        case poserLlsdStagedFix
        /// No shell parser/writer; core/base owns it.
        /// Pins recorded for any future shell surface.
        case xmlRpcCoreOwned
        case gridInfoCoreOwned
    }

    public static let surfaces: [Surface] = [
        .colladaCredited, .poserLlsdStagedFix,
        .xmlRpcCoreOwned, .gridInfoCoreOwned,
    ]

    /// Android error semantics a future shell surface must
    /// preserve (XmlSupportTest pins).
    public static let xmlRpcInvalidXmlMessage =
        "The server's response was not valid XML"
    public static let colladaInvalidXmlPrefix =
        "Invalid Collada (.dae) XML:"
    /// Grid-info: XXE and non-XML HTML both fall back to
    /// nil; only a well-formed <gridinfo> yields fields.
    public static let gridInfoFallsBackToNil = true
}

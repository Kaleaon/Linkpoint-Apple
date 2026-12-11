// Linkpoint for iOS — Linden text v2 notecard encoder (design §14, D261 follow-up).
//
// Mirror cycle 354 of Android `NotecardEncoder` as LANDED in `a60b1d1c`
// (v2.0.0.106 "Linkpoint 2.0.4", remote Linkpoint-Android head `d7557524`):
// - `core/tools/PresenceAndAo.kt` (blob `983ef37b…`, 17,013 B, 454 lines),
//   `object NotecardEncoder` (:433–454, doc comment :433–435, object
//   :436–454), single function `encodeLindenTextV2(plainText): ByteArray`.
//   This file is a byte-identical port of that one function — nothing
//   more. The decode side is Android's `NotecardParser.extractBodyText`
//   (`core/inventory/NotecardParser.kt`, blob `2964a4a1…`), which is NOT
//   ported here (see D354.5); the AO-profile codec `AoCodec` (cycle 339)
//   is a different codec and is not touched.
// - `core/ViewerSession.kt` (blob `f43ea556…`, 6,022 lines):
//   `saveNotecardText` (:2859) and `createNotecardAsync` (:2917) exist
//   on Android's trunk core — but NEITHER calls `NotecardEncoder`:
//   `saveNotecardText` calls `NotecardParser.encodeLindenNotecard`
//   (:2877). `NotecardEncoder` has ZERO call sites in `a60b1d1c`
//   (verified: 1 hit in `PresenceAndAo.kt` = the declaration itself,
//   0 in `ViewerSession.kt`, 0 in `PresenceAndAoTest.kt`, 0 in both
//   parser files; the commit's file list shows no other notecard
//   caller). There is no upload flow wired to this encoder on Android,
//   and none is wired here either — encode-only contract (D354.1).
// - `core/test/PresenceAndAoTest.kt` (blob `314f0950…`, 177 lines):
//   the notecard test (:147–153) pins the OTHER encoder
//   (`NotecardParser.encodeLindenNotecard` + `extractBodyText`
//   round-trip on a \r-free body). `NotecardEncoder` has NO Android
//   test. The vectors in `NotecardLocomotionTests.swift` pin THIS
//   encoder, including the Android test body verbatim (Text length 84).
//
// DIVERGENCE FOUND (D354.4 — new gap, read before landing): the two
// Android encoders agree ONLY on \r-free text. `NotecardEncoder`
// normalizes `\r\n` and `\r` → `\n` BEFORE counting bytes;
// `NotecardParser.encodeLindenNotecard` does NOT normalize — it
// UTF-8-encodes the raw text. For input containing `\r`, the live
// upload path (`saveNotecardText`) therefore uploads DIFFERENT bytes
// (and a different `Text length`) than this encoder would produce.
// This port follows the pinned `NotecardEncoder` verbatim (the brief's
// target), NOT the live upload path — so byte parity with Android's
// actual uploads holds only for \r-free text until Android wires one
// encoder. Do not "fix" this port to match the parser; the divergence
// belongs to Android's trunk, and unifying the two encoders is a
// follow-up for the Android loop / coordinator.
//
// iOS parameters honoured:
// - Pure Foundation (`Data` + `String`): no UIKit, no SwiftUI, so the
//   unit tests run without a host — same as the cycle-339 `ClientAo`.
// - `Text length` counts UTF-8 BYTES (`body.count`), never characters:
//   "café & 3D worlds ✨" is 79 characters but 84 bytes (D354.3).
// - No upload verb is added: `saveNotecardText` / `createNotecardAsync`
//   are standing base gaps (linkpoint-base `f251ca87` has no notecard
//   upload verbs; U-67 in flight) — upload stays honestly
//   unimplemented until the base verbs land (D354.1).
//
// UNVERIFIED-ON-APPLE: no Xcode exists on this VM. Byte identity was
// checked against an independent Python model of the Kotlin source
// (`test-vectors/c354-ios-notecard-locomotion-vectors.py`) only.

import Foundation

/// Wraps plain UTF-8 text into Second Life's standard
/// `Linden text version 2` notecard asset envelope for uploading via
/// `UpdateNotecardAgentInventory`.
///
/// Byte-identical to Android's `NotecardEncoder.encodeLindenTextV2`
/// (`PresenceAndAo.kt` :437–453):
/// - Normalize `\r\n` and `\r` → `\n` (in that order — `\r\n` first,
///   so a lone `\r` never splits a pair).
/// - Body = the normalized text as UTF-8 bytes.
/// - Header (ASCII):
///   `Linden text version 2\n{\nLLEmbeddedItems version 1\n{\ncount 0\n}\nText length <byteCount>\n`
///   where `<byteCount>` is the UTF-8 BYTE count of the body.
/// - Footer (ASCII): `\n}\n`.
/// - Result = header + body + footer, concatenated as bytes.
///
/// Encode-only: this encoder has no call sites on Android and no
/// upload verb exists for it on iOS (D354.1). Callers must not assume
/// an upload follows — there is no `saveNotecardText` to call yet.
enum NotecardEncoder {

    static func encodeLindenTextV2(_ plainText: String) -> Data {
        let normalized = plainText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let body = Data(normalized.utf8)
        var header = "Linden text version 2\n"
        header += "{\n"
        header += "LLEmbeddedItems version 1\n"
        header += "{\n"
        header += "count 0\n"
        header += "}\n"
        header += "Text length \(body.count)\n"
        let footer = "\n}\n"
        var out = Data(header.utf8)
        out.append(body)
        out.append(Data(footer.utf8))
        return out
    }
}

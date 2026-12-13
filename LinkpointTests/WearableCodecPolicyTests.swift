// XCTest goldens for WearableCodecPolicy.swift
// (mirror cycle 530, Android PR #332 canonical
// LLWearable v22 codec + slider bounds, merge
// 629029d6). UNVERIFIED-ON-APPLE: no Xcode on this
// VM; goldens cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WearableCodecPolicyTests: XCTestCase {
    private func spec(
        id: Int = 33, paramIndex: Int = 25,
        valueMin: Double = -2, valueMax: Double = 3,
        defaultNormalized: Double = 0.5
    ) -> ShapeSliderSpec {
        ShapeSliderSpec(
            id: id, paramIndex: paramIndex, label: "Height",
            category: "Body", defaultNormalized: defaultNormalized,
            valueMin: valueMin, valueMax: valueMax
        )
    }

    private var sample: String {
        """
        LLWearable version 22
        My Shape
        A description
        \tpermissions 0
        \t{
        \t\tbase_mask\t7fffffff
        \t\towner_mask\t00008000
        \t\tgroup_mask\t00000000
        \t\teveryone_mask\t00000000
        \t\tnext_owner_mask\t00082000
        \t\tcreator_id\t11111111-2222-3333-4444-555555555555
        \t\towner_id\tAAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE
        \t\tlast_owner_id\t00000000-0000-0000-0000-000000000000
        \t\tgroup_id\t00000000-0000-0000-0000-000000000000
        \t}
        \tsale_info\t0
        \t{
        \t\tsale_type\tcopy
        \t\tsale_price\t250
        \t}
        type 0
        parameters 3
        33 0.5
        9999 -1.25
        34 1
        textures 2
        0 00000000-0000-0000-0000-000000000000
        5 ABCDEFAB-CDEF-ABCD-EFAB-CDEFABCDEFAB
        """
            + "\n"
    }

    func testParseTypedBlocksAndDescription() throws {
        let w = try WearableCodecPolicy.parse(sample)
        XCTAssertEqual(w.version, 22)
        XCTAssertEqual(w.name, "My Shape")
        XCTAssertEqual(w.description, "A description")
        XCTAssertEqual(w.typeCode, 0)
        XCTAssertEqual(w.permissions.baseMask, 0x7FFF_FFFF)
        XCTAssertEqual(w.permissions.ownerMask, 0x0000_8000)
        XCTAssertFalse(w.permissions.isModifiable)
        XCTAssertEqual(
            w.permissions.ownerId,
            "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
        )
        XCTAssertEqual(w.saleInfo.saleType, "copy")
        XCTAssertEqual(w.saleInfo.salePrice, 250)
    }

    func testOrderUnknownParamsAndNullTextureRetained() throws {
        let w = try WearableCodecPolicy.parse(sample)
        XCTAssertEqual(w.parameters.map(\.id), [33, 9999, 34])
        XCTAssertEqual(w.parameterValue(9999), -1.25)
        XCTAssertEqual(
            w.textureId(0), WearableCodecPolicy.nullUUID
        )
        XCTAssertEqual(
            w.textureId(5), "abcdefab-cdef-abcd-efab-cdefabcdefab"
        )
    }

    func testSerializeRoundTripExactNoBlankLine() throws {
        let w = try WearableCodecPolicy.parse(sample)
        let text = w.serialize()
        XCTAssertTrue(text.hasPrefix(
            "LLWearable version 22\nMy Shape\nA description\n\tpermissions 0\n"
        ))
        XCTAssertFalse(text.contains("\n\n\tpermissions"))
        XCTAssertTrue(text.contains("\tsale_info\t0\n"))
        XCTAssertTrue(text.contains("33 0.5\n9999 -1.25\n34 1\n"))
        XCTAssertEqual(try WearableCodecPolicy.parse(text), w)
    }

    func testVersionRangeAndHeaderErrors() {
        XCTAssertThrowsError(try WearableCodecPolicy.parse("")) {
            XCTAssertEqual($0 as? WearableCodecError, .blank)
        }
        XCTAssertThrowsError(try WearableCodecPolicy.parse(Data())) {
            XCTAssertEqual($0 as? WearableCodecError, .emptyPayload)
        }
        XCTAssertThrowsError(
            try WearableCodecPolicy.parse("LLWearable version 15\nX\n")
        ) {
            XCTAssertEqual(
                $0 as? WearableCodecError, .unsupportedVersion(15)
            )
        }
        XCTAssertThrowsError(
            try WearableCodecPolicy.parse("LLWearable version 23\nX\n")
        ) {
            XCTAssertEqual(
                $0 as? WearableCodecError, .unsupportedVersion(23)
            )
        }
        XCTAssertThrowsError(
            try WearableCodecPolicy.parse("NotAWearable\nX\n")
        ) { error in
            guard case WearableCodecError.invalidHeader = error else {
                return XCTFail("expected invalidHeader, got \(error)")
            }
        }
    }

    func testBomNulAndCrlfStripped() throws {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(
            "LLWearable version 16\r\nOld\r\n\r\ntype 2\r\nparameters 1\r\n33 0.25\r\ntextures 0\r\n"
                .utf8
        ))
        data.append(Data([0, 0, 0]))
        let w = try WearableCodecPolicy.parse(data)
        XCTAssertEqual(w.version, 16)
        XCTAssertEqual(w.name, "Old")
        XCTAssertEqual(w.description, "")
        XCTAssertEqual(w.typeCode, 2)
        XCTAssertEqual(w.parameterValue(33), 0.25)
        // Re-serialize always emits v22.
        XCTAssertTrue(w.serialize().hasPrefix("LLWearable version 22\n"))
    }

    func testMissingNameDescriptionNotConsumingSections() throws {
        let w = try WearableCodecPolicy.parse(
            "LLWearable version 22\n\tpermissions 0\n\t{\n\t}\ntype 1\nparameters 0\ntextures 0\n"
        )
        XCTAssertEqual(w.name, "")
        XCTAssertEqual(w.description, "")
        XCTAssertEqual(w.typeCode, 1)
        XCTAssertEqual(w.permissions, CanonicalWearablePermissions())
        XCTAssertEqual(w.saleInfo, CanonicalWearableSaleInfo())
    }

    func testDuplicateIdsLastWinsFirstPosition() throws {
        let w = try WearableCodecPolicy.parse(
            "LLWearable version 22\nN\n\ntype 0\nparameters 3\n33 0.1\n34 0.2\n33 0.9\ntextures 0\n"
        )
        XCTAssertEqual(w.parameters.map(\.id), [33, 34])
        XCTAssertEqual(w.parameterValue(33), 0.9)
        let edited = w.withParameter(34, 0.7).withParameter(35, 0.3)
        XCTAssertEqual(edited.parameters.map(\.id), [33, 34, 35])
        XCTAssertEqual(edited.parameterValue(34), 0.7)
    }

    func testMalformedEntriesSkippedWithinDeclaredCount() throws {
        let w = try WearableCodecPolicy.parse(
            "LLWearable version 22\nN\n\ntype 0\nparameters 3\n33 0.1\nbogus line\n34 nope\ntextures 2\n0 not-a-uuid\n1 11111111-2222-3333-4444-555555555555\n"
        )
        XCTAssertEqual(w.parameters.map(\.id), [33])
        XCTAssertEqual(w.textures.map(\.teIndex), [1])
    }

    func testNonUnitBoundsConversion() {
        // valueMin -2, valueMax 3: normalized 0.5 -> 0.5,
        // normalized 0 -> -2, normalized 1 -> 3.
        let s = spec()
        let w = CanonicalWearable().withSliderNormalized(s, 0.5)
        XCTAssertEqual(w.parameterValue(33), 0.5)
        XCTAssertEqual(w.readSliderNormalized(s), 0.5, accuracy: 1e-9)
        XCTAssertEqual(
            CanonicalWearable().withSliderNormalized(s, 0)
                .parameterValue(33), -2
        )
        XCTAssertEqual(
            CanonicalWearable().withSliderNormalized(s, 1)
                .parameterValue(33), 3
        )
        // Absent parameter reads the spec default.
        XCTAssertEqual(
            CanonicalWearable().readSliderNormalized(s), 0.5,
            accuracy: 1e-9
        )
        // Out-of-range raw clamps.
        XCTAssertEqual(
            CanonicalWearable(parameters: [
                CanonicalWearableParameter(id: 33, value: 99),
            ]).readSliderNormalized(s), 1, accuracy: 1e-9
        )
    }

    func testSliderByIdShapePrecedenceAndTypeAware() {
        let shape656 = WearableSliderSpec(
            spec: spec(id: 656, paramIndex: 104), wearableTypeCode: 0
        )
        let skin656 = WearableSliderSpec(
            spec: spec(id: 656, paramIndex: 104), wearableTypeCode: 1
        )
        let hair675 = WearableSliderSpec(
            spec: spec(id: 675, paramIndex: 111), wearableTypeCode: 2
        )
        XCTAssertEqual(
            WearableCodecPolicy.sliderById(
                656, editable: [shape656], others: [skin656]
            ),
            shape656
        )
        XCTAssertEqual(
            WearableCodecPolicy.sliderById(
                675, editable: [shape656], others: [hair675]
            ),
            hair675
        )
        XCTAssertNil(WearableCodecPolicy.sliderById(
            1, editable: [shape656], others: [skin656]
        ))
        XCTAssertEqual(
            WearableCodecPolicy.sliderFor(
                typeCode: 1, paramId: 656,
                in: [shape656, skin656]
            ),
            skin656
        )
        XCTAssertEqual(
            WearableCodecPolicy.slidersFor(
                typeCode: 0, in: [shape656, skin656]
            ),
            [shape656]
        )
    }

    func testWithVisualParamsPreservesUnedited() throws {
        let s = spec(valueMin: 0, valueMax: 1)
        var bytes = [UInt8](repeating: 0, count: 249)
        bytes[25] = 255
        let w = try WearableCodecPolicy.parse(sample)
            .withVisualParams(
                bytes, specs: [WearableSliderSpec(spec: s)]
            )
        XCTAssertEqual(w.version, 22)
        XCTAssertEqual(w.parameterValue(33), 1)
        XCTAssertEqual(w.parameterValue(9999), -1.25)
        XCTAssertEqual(w.description, "A description")
        XCTAssertEqual(w.textures.count, 2)
    }

    func testApplyToVisualParamsRoundsAndFiltersType() {
        let s = spec(valueMin: 0, valueMax: 1)
        let other = WearableSliderSpec(
            spec: spec(id: 34, paramIndex: 26, valueMin: 0, valueMax: 1),
            wearableTypeCode: 1
        )
        let w = CanonicalWearable(
            typeCode: 0,
            parameters: [
                CanonicalWearableParameter(id: 33, value: 0.5),
                CanonicalWearableParameter(id: 34, value: 1),
            ]
        )
        let out = w.applyToVisualParams(
            base: [], specs: [WearableSliderSpec(spec: s), other]
        )
        XCTAssertEqual(out.count, 249)
        // 0.5 * 255 = 127.5 rounds to 128, never truncates.
        XCTAssertEqual(out[25], 128)
        // Skin spec not applied to a shape wearable; the
        // neutral default for paramIndex 26 stays.
        XCTAssertEqual(
            out[26],
            ShapeSliderCatalog.neutralVisualParams()[26]
        )
    }

    func testCreateDefaultFiltersTypeAndSeeds() {
        let shape = WearableSliderSpec(spec: spec())
        let skin = WearableSliderSpec(
            spec: spec(id: 34, paramIndex: 26), wearableTypeCode: 1
        )
        let owner = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        let w = WearableCodecPolicy.createDefault(
            typeCode: 0, name: "New Shape", ownerId: owner,
            specs: [shape, skin]
        )
        XCTAssertEqual(w.parameters.map(\.id), [33])
        XCTAssertEqual(w.parameterValue(33), 0.5)
        XCTAssertEqual(
            w.permissions.ownerId, owner.lowercased()
        )
        XCTAssertEqual(
            w.permissions.lastOwnerId, owner.lowercased()
        )
        var seed = [UInt8](repeating: 0, count: 249)
        seed[25] = 0
        let seeded = WearableCodecPolicy.createDefault(
            typeCode: 0, name: "Seeded", specs: [shape],
            seedVisualParams: seed
        )
        XCTAssertEqual(seeded.parameterValue(33), -2)
    }

    func testFormatParamFloatAndMask() {
        XCTAssertEqual(WearableCodecPolicy.formatParamFloat(0), "0")
        XCTAssertEqual(WearableCodecPolicy.formatParamFloat(1), "1")
        XCTAssertEqual(
            WearableCodecPolicy.formatParamFloat(-1.25), "-1.25"
        )
        XCTAssertEqual(
            WearableCodecPolicy.formatParamFloat(0.1234567),
            "0.123457"
        )
        XCTAssertEqual(
            WearableCodecPolicy.formatParamFloat(.nan), "0"
        )
        XCTAssertEqual(
            WearableCodecPolicy.formatMask(0x7FFF_FFFF), "7fffffff"
        )
        XCTAssertEqual(
            WearableCodecPolicy.formatMask(0x0008_2000), "00082000"
        )
    }

    func testInvalidTypeLineThrows() {
        XCTAssertThrowsError(try WearableCodecPolicy.parse(
            "LLWearable version 22\nN\n\ntype banana\n"
        )) {
            XCTAssertEqual(
                $0 as? WearableCodecError,
                .invalidTypeLine("type banana")
            )
        }
    }
}

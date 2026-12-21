// LinkpointTests/KotlinByteArrayBridgeTests.swift — Xcode simulator correctness
// and before-and-after benchmark tests for bulk NSData <-> KotlinByteArray
// conversion helpers in linkpoint-base (appleMain) and SessionBridge.swift.

import Foundation
import XCTest
#if canImport(linkpoint_base)
    import linkpoint_base
#endif
#if canImport(linkpoint_base) && canImport(Linkpoint)
    @testable import Linkpoint
#endif

#if canImport(linkpoint_base) && canImport(Linkpoint)
    final class KotlinByteArrayBridgeTests: XCTestCase {
        private func makeDeterministicPattern(count: Int) -> Data {
            var bytes = [UInt8](repeating: 0, count: count)
            for index in 0 ..< count {
                bytes[index] = UInt8(truncatingIfNeeded: index)
            }
            return Data(bytes)
        }

        private func baselinePerByteToKotlin(_ data: Data) -> KotlinByteArray {
            let array = KotlinByteArray(size: Int32(data.count))
            data.withUnsafeBytes { rawBuffer in
                for (index, byte) in rawBuffer.enumerated() {
                    array.set(index: Int32(index), value: Int8(bitPattern: byte))
                }
            }
            return array
        }

        private func baselinePerByteToData(_ bytes: KotlinByteArray) -> Data {
            let count = Int(bytes.size)
            guard count > 0 else { return Data() }
            var data = Data(count: count)
            for index in 0 ..< count {
                data[index] = UInt8(bitPattern: bytes.get(index: Int32(index)))
            }
            return data
        }

        func testEmptyRoundTrip() {
            let emptyData = Data()
            let kotlinFromEmpty = KotlinByteArrayBridge.kotlinByteArray(from: emptyData)
            XCTAssertEqual(kotlinFromEmpty.size, 0)
            XCTAssertEqual(KotlinByteArrayBridge.data(from: kotlinFromEmpty), emptyData)

            let directEmptyNSData = AppleByteArrayBridgeKt.byteArrayToNSData(
                bytes: KotlinByteArray(size: 0)
            )
            XCTAssertEqual(directEmptyNSData.count, 0)
            let directEmptyKotlin = AppleByteArrayBridgeKt.nsDataToByteArray(data: Data())
            XCTAssertEqual(directEmptyKotlin.size, 0)
        }

        func testSingleByteOddLengthsAndAll256ByteValuesRoundTrip() {
            let singleSamples: [UInt8] = [0x00, 0x01, 0x7F, 0x80, 0xFE, 0xFF]
            for sample in singleSamples {
                let input = Data([sample])
                let kotlin = KotlinByteArrayBridge.kotlinByteArray(from: input)
                XCTAssertEqual(kotlin.size, 1)
                XCTAssertEqual(kotlin.get(index: 0), Int8(bitPattern: sample))
                XCTAssertEqual(KotlinByteArrayBridge.data(from: kotlin), input)
            }

            for length in [3, 255, 256, 257, 1023] {
                let input = makeDeterministicPattern(count: length)
                let kotlin = KotlinByteArrayBridge.kotlinByteArray(from: input)
                XCTAssertEqual(Int(kotlin.size), length)
                let output = KotlinByteArrayBridge.data(from: kotlin)
                XCTAssertEqual(output, input)
            }
        }

        func testSixtyFourKiBRoundTrip() {
            let input = makeDeterministicPattern(count: 64 * 1024)
            let kotlin = KotlinByteArrayBridge.kotlinByteArray(from: input)
            XCTAssertEqual(Int(kotlin.size), input.count)
            XCTAssertEqual(KotlinByteArrayBridge.data(from: kotlin), input)
        }

        func testOneMiBRoundTrip() {
            let input = makeDeterministicPattern(count: 1024 * 1024)
            let kotlin = KotlinByteArrayBridge.kotlinByteArray(from: input)
            XCTAssertEqual(Int(kotlin.size), input.count)
            XCTAssertEqual(KotlinByteArrayBridge.data(from: kotlin), input)
        }

        func testBulkConversionOutperformsPerByteBaselineBenchmark() {
            let sizesMiB = [1, 8, 16, 32]
            for sizeMiB in sizesMiB {
                let byteCount = sizeMiB * 1024 * 1024
                let payload = makeDeterministicPattern(count: byteCount)

                let baselineStart = CFAbsoluteTimeGetCurrent()
                let baselineKotlin = baselinePerByteToKotlin(payload)
                let baselineRoundTrip = baselinePerByteToData(baselineKotlin)
                let baselineElapsed = CFAbsoluteTimeGetCurrent() - baselineStart

                let bulkStart = CFAbsoluteTimeGetCurrent()
                let bulkKotlin = KotlinByteArrayBridge.kotlinByteArray(from: payload)
                let bulkRoundTrip = KotlinByteArrayBridge.data(from: bulkKotlin)
                let bulkElapsed = CFAbsoluteTimeGetCurrent() - bulkStart

                XCTAssertEqual(baselineRoundTrip, payload)
                XCTAssertEqual(bulkRoundTrip, payload)

                let speedup = bulkElapsed > 0 ? baselineElapsed / bulkElapsed : .infinity
                print(
                    String(
                        format: "[KotlinByteArrayBridgeBenchmark] %2d MiB: baseline=%.4fs bulk=%.4fs speedup=%.1fx",
                        sizeMiB,
                        baselineElapsed,
                        bulkElapsed,
                        speedup
                    )
                )
                XCTAssertLessThan(
                    bulkElapsed,
                    baselineElapsed,
                    "Expected bulk conversion to outperform per-byte loop for \(sizeMiB) MiB payload"
                )
            }
        }
    }
#endif

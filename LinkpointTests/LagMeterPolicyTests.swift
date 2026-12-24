import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LagMeterPolicyTests: XCTestCase {
    private func makeScene(fps: Int) -> SceneDiagnosticsSnapshot {
        SceneDiagnosticsSnapshot(
            engineLabel: "Metal",
            drawn: 24,
            objectsInRegion: 64,
            culled: 40,
            avatars: 4,
            jellyDolls: 0,
            fps: fps,
            vramUsedMb: 128,
            pipelineTelemetry: nil
        )
    }

    private func makeSim(
        simFps: Double? = 45.0,
        timeDilation: Double? = 1.0,
        pingRttMs: Int64? = 85,
        packetLossRatio: Double? = 0.0,
        updatedAtMs: Int64 = 10_000
    ) -> SharedStateSimStatsPolicy.SimTelemetrySnapshot {
        SharedStateSimStatsPolicy.SimTelemetrySnapshot(
            simFps: simFps,
            timeDilation: timeDilation,
            physicsFps: 45.0,
            pingRttMs: pingRttMs,
            packetLossRatio: packetLossRatio,
            activeAgents: 12,
            activeScripts: 250,
            updatedAtMs: updatedAtMs
        )
    }

    func testAllGoodWhenMetricsHealthyAndLive() {
        let snapshot = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .nominal
        )

        XCTAssertEqual(snapshot.client.label, "Client")
        XCTAssertEqual(snapshot.client.severity, .good)
        XCTAssertEqual(snapshot.client.severity.statusLabel, "Good")
        XCTAssertEqual(snapshot.client.cause, "Client frame rate normal")

        XCTAssertEqual(snapshot.network.label, "Network")
        XCTAssertEqual(snapshot.network.severity, .good)
        XCTAssertEqual(snapshot.network.cause, "Connection healthy")

        XCTAssertEqual(snapshot.server.label, "Server")
        XCTAssertEqual(snapshot.server.severity, .good)
        XCTAssertEqual(snapshot.server.cause, "Region server running smoothly")
    }

    func testClientFpsThresholdBoundaries() {
        let goodBoundary = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 15),
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(goodBoundary.client.severity, .good)

        let warningUpper = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 14),
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(warningUpper.client.severity, .warning)
        XCTAssertEqual(warningUpper.client.severity.statusLabel, "Warning")
        XCTAssertEqual(warningUpper.client.cause, "Low client frame rate")

        let warningLower = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 10),
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(warningLower.client.severity, .warning)

        let criticalBoundary = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 9),
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(criticalBoundary.client.severity, .critical)
        XCTAssertEqual(criticalBoundary.client.severity.statusLabel, "Critical")
        XCTAssertEqual(criticalBoundary.client.cause, "Very low client frame rate")

        let zeroFps = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 0),
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(zeroFps.client.severity, .critical)
    }

    func testClientThermalTierOverrides() {
        let fairWithHighFps = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .fair
        )
        XCTAssertEqual(fairWithHighFps.client.severity, .warning)
        XCTAssertEqual(fairWithHighFps.client.cause, "Device thermal pressure")

        let fairWithLowFps = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 12),
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .fair
        )
        XCTAssertEqual(fairWithLowFps.client.severity, .warning)
        XCTAssertEqual(fairWithLowFps.client.cause, "Device thermal pressure and low FPS")

        for hotState: ProcessInfo.ThermalState in [.serious, .critical] {
            let throttled = LagMeterPolicy.evaluate(
                sceneDiagnostics: makeScene(fps: 60),
                simTelemetry: makeSim(),
                nowMs: 11_000,
                thermalState: hotState
            )
            XCTAssertEqual(throttled.client.severity, .critical)
            XCTAssertEqual(throttled.client.cause, "Device thermal throttling")
        }
    }

    func testNilSceneDiagnosticsFallsBackToThermalOrStale() {
        let nominal = LagMeterPolicy.evaluate(
            sceneDiagnostics: nil,
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(nominal.client.severity, .stale)
        XCTAssertEqual(nominal.client.severity.statusLabel, "Stale")
        XCTAssertEqual(nominal.client.cause, "Waiting for first frame")

        let fair = LagMeterPolicy.evaluate(
            sceneDiagnostics: nil,
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .fair
        )
        XCTAssertEqual(fair.client.severity, .warning)
        XCTAssertEqual(fair.client.cause, "Device thermal pressure")

        let serious = LagMeterPolicy.evaluate(
            sceneDiagnostics: nil,
            simTelemetry: makeSim(),
            nowMs: 11_000,
            thermalState: .serious
        )
        XCTAssertEqual(serious.client.severity, .critical)
        XCTAssertEqual(serious.client.cause, "Device thermal throttling")
    }

    func testNetworkPacketLossAndPingThresholds() {
        let justUnderWarn = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(pingRttMs: 299, packetLossRatio: 0.049),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(justUnderWarn.network.severity, .good)

        let lossWarn = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(pingRttMs: 100, packetLossRatio: 0.05),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(lossWarn.network.severity, .warning)
        XCTAssertEqual(lossWarn.network.cause, "High packet loss")

        let lossCrit = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(pingRttMs: 100, packetLossRatio: 0.10),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(lossCrit.network.severity, .critical)
        XCTAssertEqual(lossCrit.network.cause, "Severe packet loss")

        let pingWarn = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(pingRttMs: 300, packetLossRatio: 0.0),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(pingWarn.network.severity, .warning)
        XCTAssertEqual(pingWarn.network.cause, "High ping")

        let pingCrit = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(pingRttMs: 600, packetLossRatio: 0.0),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(pingCrit.network.severity, .critical)
        XCTAssertEqual(pingCrit.network.cause, "Very high ping")

        let bothWarn = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(pingRttMs: 350, packetLossRatio: 0.06),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(bothWarn.network.severity, .warning)
        XCTAssertEqual(bothWarn.network.cause, "High packet loss and high ping")

        let bothCrit = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(pingRttMs: 750, packetLossRatio: 0.15),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(bothCrit.network.severity, .critical)
        XCTAssertEqual(bothCrit.network.cause, "Severe packet loss and very high ping")
    }

    func testServerFpsAndTimeDilationThresholds() {
        let goodBoundary = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(simFps: 30.0, timeDilation: 0.90),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(goodBoundary.server.severity, .good)

        let fpsWarn = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(simFps: 29.9, timeDilation: 0.98),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(fpsWarn.server.severity, .warning)
        XCTAssertEqual(fpsWarn.server.cause, "Low region server FPS")

        let fpsCrit = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(simFps: 19.9, timeDilation: 0.95),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(fpsCrit.server.severity, .critical)
        XCTAssertEqual(fpsCrit.server.cause, "Very low region server FPS")

        let dilationWarn = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(simFps: 45.0, timeDilation: 0.89),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(dilationWarn.server.severity, .warning)
        XCTAssertEqual(dilationWarn.server.cause, "Region time dilation slowing")

        let dilationCrit = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(simFps: 45.0, timeDilation: 0.69),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(dilationCrit.server.severity, .critical)
        XCTAssertEqual(dilationCrit.server.cause, "Severe region time dilation")

        let bothWarn = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(simFps: 25.0, timeDilation: 0.80),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(bothWarn.server.severity, .warning)
        XCTAssertEqual(bothWarn.server.cause, "Busy region server")

        let bothCrit = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(simFps: 15.0, timeDilation: 0.50),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(bothCrit.server.severity, .critical)
        XCTAssertEqual(bothCrit.server.cause, "Region server overloaded")
    }

    func testStaleOrMissingSimSnapshotLeavesClientActive() {
        let missingSim = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 45),
            simTelemetry: nil,
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(missingSim.client.severity, .good)
        XCTAssertEqual(missingSim.network.severity, .stale)
        XCTAssertEqual(missingSim.network.cause, "No live network telemetry")
        XCTAssertEqual(missingSim.server.severity, .stale)
        XCTAssertEqual(missingSim.server.cause, "No live server telemetry")

        let staleSim = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 12),
            simTelemetry: makeSim(updatedAtMs: 10_000),
            nowMs: 20_000,
            thermalState: .nominal
        )
        XCTAssertEqual(staleSim.client.severity, .warning)
        XCTAssertEqual(staleSim.network.severity, .stale)
        XCTAssertEqual(staleSim.network.cause, "Network telemetry stale")
        XCTAssertEqual(staleSim.server.severity, .stale)
        XCTAssertEqual(staleSim.server.cause, "Server telemetry stale")

        let emptyLiveSim = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(
                simFps: nil,
                timeDilation: nil,
                pingRttMs: nil,
                packetLossRatio: nil,
                updatedAtMs: 10_000
            ),
            nowMs: 11_000,
            thermalState: .nominal
        )
        XCTAssertEqual(emptyLiveSim.network.severity, .stale)
        XCTAssertEqual(emptyLiveSim.network.cause, "Waiting for network metrics")
        XCTAssertEqual(emptyLiveSim.server.severity, .stale)
        XCTAssertEqual(emptyLiveSim.server.cause, "Waiting for region metrics")
    }

    func testAccessibilitySummaryAndHints() {
        let snapshot = LagMeterPolicy.evaluate(
            sceneDiagnostics: makeScene(fps: 60),
            simTelemetry: makeSim(pingRttMs: 350, packetLossRatio: 0.0),
            nowMs: 11_000,
            thermalState: .nominal
        )

        let compact = LagMeterPolicy.accessibilitySummary(
            snapshot: snapshot,
            expanded: false,
            localStrip: "[Metal] 24/64 objs · 60 fps · 128MB",
            simCompact: "Sim 45.0 · TD 1.00 · Ping 350ms · Loss 0.0%"
        )
        XCTAssertEqual(
            compact,
            "Client Good, Client frame rate normal. Network Warning, High ping. Server Good, Region server running smoothly"
        )

        let expanded = LagMeterPolicy.accessibilitySummary(
            snapshot: snapshot,
            expanded: true,
            localStrip: "[Metal] 24/64 objs · 60 fps · 128MB",
            simCompact: "Sim 45.0 · TD 1.00 · Ping 350ms · Loss 0.0%"
        )
        XCTAssertEqual(
            expanded,
            "\(compact). [Metal] 24/64 objs · 60 fps · 128MB. Sim 45.0 · TD 1.00 · Ping 350ms · Loss 0.0%"
        )

        XCTAssertEqual(
            LagMeterPolicy.toggleAccessibilityHint(expanded: false),
            "Double tap to expand lag causes and raw telemetry"
        )
        XCTAssertEqual(
            LagMeterPolicy.toggleAccessibilityHint(expanded: true),
            "Double tap to collapse lag meter details"
        )
    }

    // Session 1911 (Android b390a469): segmented-meter
    // placement mirrors in RTL so partial fills grow from
    // the leading edge; slot set is identical either way.
    func testSegmentedMeterPlacementMirrorsInRTL1911() {
        let stride = 12.0
        let ltr = SegmentedMeterPlacementPolicy.segmentLefts(
            segments: 15, blockWidth: 10, gap: 2, isRTL: false)
        let rtl = SegmentedMeterPlacementPolicy.segmentLefts(
            segments: 15, blockWidth: 10, gap: 2, isRTL: true)
        // Partial fill of 5: active slots leftmost in LTR,
        // rightmost in RTL.
        XCTAssertEqual(Array(ltr.prefix(5)),
                       [0, stride, 2 * stride, 3 * stride, 4 * stride])
        XCTAssertEqual(Array(rtl.prefix(5)),
                       [14 * stride, 13 * stride, 12 * stride,
                        11 * stride, 10 * stride])
        XCTAssertTrue(ltr.prefix(5).max()! < ltr.dropFirst(5).min()!)
        XCTAssertTrue(rtl.prefix(5).min()! > rtl.dropFirst(5).max()!)
        // Empty/full fills visit the same slot set reversed.
        XCTAssertEqual(Array(ltr.reversed()), rtl)
        XCTAssertEqual(Set(ltr), Set(rtl))
        XCTAssertEqual(rtl.last, 0)
        XCTAssertEqual(rtl.first, 14 * stride)
        // Single segment sits at the origin either way.
        for isRTL in [false, true] {
            XCTAssertEqual(
                SegmentedMeterPlacementPolicy.segmentLeft(
                    logicalIndex: 0, segments: 1,
                    blockWidth: 40, gap: 2, isRTL: isRTL), 0)
        }
        // Narrow clamped width mirrors cleanly, never negative.
        let narrowLTR = SegmentedMeterPlacementPolicy.segmentLefts(
            segments: 6, blockWidth: 1, gap: 2, isRTL: false)
        let narrowRTL = SegmentedMeterPlacementPolicy.segmentLefts(
            segments: 6, blockWidth: 1, gap: 2, isRTL: true)
        XCTAssertTrue(narrowRTL.allSatisfy { $0 >= 0 })
        XCTAssertEqual(Array(narrowLTR.reversed()), narrowRTL)
        XCTAssertEqual(narrowLTR.max(), narrowRTL.max())
        // Out-of-range index/segment counts clamp, never trap.
        XCTAssertEqual(
            SegmentedMeterPlacementPolicy.segmentLeft(
                logicalIndex: -3, segments: 15,
                blockWidth: 10, gap: 2, isRTL: false), 0)
        XCTAssertEqual(
            SegmentedMeterPlacementPolicy.segmentLeft(
                logicalIndex: 99, segments: 15,
                blockWidth: 10, gap: 2, isRTL: false), 14 * stride)
        XCTAssertEqual(
            SegmentedMeterPlacementPolicy.segmentLefts(
                segments: 0, blockWidth: 10, gap: 2, isRTL: true), [0])
    }
}

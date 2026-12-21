import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FramePacingTelemetryTests: XCTestCase {
    // MARK: - Ring Buffer Wrap-Around & Percentiles

    func testRingBufferWrapAroundAndPercentileAccuracy() {
        let telemetry = FramePacingTelemetry(windowSize: 120)

        // Push 160 frames: first 40 are 50 ms (should be evicted after wrap-around),
        // remaining 120 are 1 ms ... 120 ms.
        for _ in 0 ..< 40 {
            telemetry.recordRenderLoopFrame(
                frameDurationNanos: 50_000_000,
                deadlineMissed: true,
                syncNanos: 2_000_000,
                avatarSkinNanos: 1_000_000,
                uiNanos: 500_000,
                swapNanos: 3_000_000,
                drawCalls: 10,
                triangleCount: 1_000,
                textureBytes: 0,
                geometryBytes: 0,
                shadowBufferBytes: 0
            )
        }
        for ms in 1 ... 120 {
            telemetry.recordRenderLoopFrame(
                frameDurationNanos: Int64(ms) * 1_000_000,
                deadlineMissed: ms > 20,
                syncNanos: 2_000_000,
                avatarSkinNanos: 1_500_000,
                uiNanos: 500_000,
                swapNanos: 4_000_000,
                drawCalls: 42,
                triangleCount: 12_500,
                textureBytes: 32 * 1024 * 1024,
                geometryBytes: 16 * 1024 * 1024,
                shadowBufferBytes: 8 * 1024 * 1024
            )
        }

        let snap = telemetry.snapshot(nowNanos: 10_000_000_000)
        XCTAssertEqual(snap.sampleCount, 120)
        XCTAssertEqual(snap.p50FrameMs, 60.0, accuracy: 0.01)
        XCTAssertEqual(snap.p95FrameMs, 114.0, accuracy: 0.01)
        XCTAssertEqual(snap.p99FrameMs, 119.0, accuracy: 0.01)
        XCTAssertEqual(snap.meanFrameMs, 60.5, accuracy: 0.01)
        XCTAssertEqual(snap.jankFrames, 100)
        XCTAssertFalse(snap.frameMetricsActive)
        XCTAssertEqual(snap.syncPhaseMs, 2.0, accuracy: 0.01)
        XCTAssertEqual(snap.avatarSkinPhaseMs, 1.5, accuracy: 0.01)
        XCTAssertEqual(snap.uiPhaseMs, 0.5, accuracy: 0.01)
        XCTAssertEqual(snap.swapPhaseMs, 4.0, accuracy: 0.01)
        XCTAssertEqual(snap.drawCalls, 42)
        XCTAssertEqual(snap.triangleCount, 12_500)
        XCTAssertEqual(snap.kTris, 12.5, accuracy: 0.01)
        XCTAssertEqual(snap.textureMemoryMb, 32)
        XCTAssertEqual(snap.geometryMemoryMb, 16)
        XCTAssertEqual(snap.shadowBufferMemoryMb, 8)
        XCTAssertEqual(snap.trackedGpuMemoryMb, 56)
    }

    func testSkippedFrameCountsAsJankAndResetWindowPreservesPss() {
        let telemetry = FramePacingTelemetry(windowSize: 32)
        telemetry.updateProcessMemoryPssKb(
            nativePssKb: 100 * 1024,
            graphicsPssKb: 24 * 1024,
            totalPssKb: 124 * 1024
        )
        telemetry.recordSkippedFrame(targetFrameIntervalNanos: 16_666_667, workNanos: 2_000_000)

        let beforeReset = telemetry.snapshot(nowNanos: 1_000_000_000)
        XCTAssertEqual(beforeReset.sampleCount, 1)
        XCTAssertEqual(beforeReset.jankFrames, 1)
        XCTAssertEqual(beforeReset.nativePssMb, 100)
        XCTAssertEqual(beforeReset.graphicsPssMb, 24)
        XCTAssertEqual(beforeReset.totalPssMb, 124)

        telemetry.resetWindow()
        let afterReset = telemetry.snapshot(nowNanos: 2_000_000_000)
        XCTAssertEqual(afterReset.sampleCount, 0)
        XCTAssertEqual(afterReset.jankFrames, 0)
        XCTAssertEqual(afterReset.drawCalls, 0)
        XCTAssertEqual(afterReset.nativePssMb, 100)
        XCTAssertEqual(afterReset.totalPssMb, 124)
    }

    // MARK: - Source Switching (FrameMetrics -> RenderLoop Fallback)

    func testSourceSwitchesToRenderLoopFallbackWhenFrameMetricsStale() {
        let telemetry = FramePacingTelemetry(
            windowSize: 32,
            frameMetricsStaleTimeoutNanos: 3_000_000_000
        )
        telemetry.recordRenderLoopFrame(
            frameDurationNanos: 18_000_000,
            deadlineMissed: false,
            syncNanos: 1_000_000,
            avatarSkinNanos: 1_000_000,
            uiNanos: 1_000_000,
            swapNanos: 1_000_000,
            drawCalls: 12,
            triangleCount: 3_000,
            textureBytes: 4 * 1024 * 1024,
            geometryBytes: 2 * 1024 * 1024,
            shadowBufferBytes: 0
        )
        telemetry.recordFrameMetricsSample(
            totalDurationNanos: 12_000_000,
            uiToSwapNanos: 3_000_000,
            jank: false,
            sampleTimestampNanos: 10_000_000_000
        )

        let fresh = telemetry.toDiagnosticsTelemetry(
            fps: 60,
            targetFps: 60,
            meanFrameMs: 12.0,
            nowNanos: 12_000_000_000
        )
        XCTAssertEqual(fresh.source, FramePerformanceTelemetry.sourceFrameMetrics)
        XCTAssertEqual(fresh.p50FrameMs, 12.0, accuracy: 0.01)
        XCTAssertEqual(fresh.uiToSwapMs, 3.0, accuracy: 0.01)

        let stale = telemetry.toDiagnosticsTelemetry(
            fps: 55,
            targetFps: 60,
            meanFrameMs: 18.0,
            nowNanos: 14_000_000_000
        )
        XCTAssertEqual(stale.source, FramePerformanceTelemetry.sourceRenderLoopFallback)
        XCTAssertEqual(stale.p50FrameMs, 18.0, accuracy: 0.01)
        XCTAssertEqual(stale.uiToSwapMs, 0.0, accuracy: 0.01)
    }

    // MARK: - Deterministic schemaVersion = 1 JSON Export, Nulls, Redaction & RLVA Gating

    func testSceneDiagnosticsFormatterToJsonSchemaV1ParityAndDeterminism() throws {
        let frameTelemetry = FramePerformanceTelemetry(
            fps: 58,
            targetFps: 60,
            meanFrameMs: 17.2,
            p50FrameMs: 16.5,
            p95FrameMs: 22.1,
            p99FrameMs: 29.4,
            jankFrames: 3,
            sampleCount: 120,
            uiToSwapMs: 2.5,
            source: FramePerformanceTelemetry.sourceRenderLoopFallback,
            syncPhaseMs: 3.1,
            avatarSkinPhaseMs: 1.4,
            uiPhaseMs: 0.8,
            swapPhaseMs: 4.2,
            drawCalls: 148,
            triangleCount: 54_200,
            textureMemoryMb: 64,
            geometryMemoryMb: 28,
            shadowBufferMemoryMb: 12,
            trackedGpuMemoryMb: 104,
            nativePssMb: FramePerformanceTelemetry.unmeasuredPssMb,
            graphicsPssMb: FramePerformanceTelemetry.unmeasuredPssMb,
            totalPssMb: FramePerformanceTelemetry.unmeasuredPssMb
        )
        let snapshot = SceneDiagnostics.buildSnapshot(
            backend: .metal,
            drawn: [],
            objectsInRegion: 64,
            culled: 12,
            avatars: 4,
            jellyDolls: 1,
            fps: 58,
            vramUsedMb: 104,
            pipelineTelemetry: nil,
            frameTelemetry: frameTelemetry
        )

        let jsonA = SceneDiagnosticsFormatter.toJson(
            snapshot: snapshot,
            regionName: "Sandbox token=secret123 user@example.com",
            hideLocation: false,
            timestampMs: 1_766_260_000_000,
            prettyPrint: true
        )
        let jsonB = SceneDiagnosticsFormatter.toJson(
            snapshot: snapshot,
            regionName: "Sandbox token=secret123 user@example.com",
            hideLocation: false,
            timestampMs: 1_766_260_000_000,
            prettyPrint: true
        )
        XCTAssertEqual(jsonA, jsonB)
        XCTAssertFalse(jsonA.contains("secret123"))
        XCTAssertFalse(jsonA.contains("user@example.com"))

        let data = try XCTUnwrap(jsonA.data(using: .utf8))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["schemaVersion"] as? Int, 1)
        XCTAssertEqual(root["timestampMs"] as? Int64, 1_766_260_000_000)
        XCTAssertTrue(root["pipeline"] is NSNull)
        XCTAssertTrue(root["thermalGovernor"] is NSNull)

        let ftJson = try XCTUnwrap(root["frameTelemetry"] as? [String: Any])
        XCTAssertEqual(ftJson["fps"] as? Int, 58)
        XCTAssertEqual(ftJson["targetFps"] as? Int, 60)
        XCTAssertEqual(ftJson["jankFrames"] as? Int, 3)
        XCTAssertEqual(ftJson["sampleCount"] as? Int, 120)
        XCTAssertEqual(ftJson["source"] as? String, "render_loop_fallback")

        let percentiles = try XCTUnwrap(ftJson["percentiles"] as? [String: Any])
        XCTAssertNotNil(percentiles["p50Ms"])
        XCTAssertNotNil(percentiles["p95Ms"])
        XCTAssertNotNil(percentiles["p99Ms"])

        let phases = try XCTUnwrap(ftJson["phases"] as? [String: Any])
        XCTAssertNotNil(phases["syncMs"])
        XCTAssertNotNil(phases["avatarSkinMs"])
        XCTAssertNotNil(phases["uiMs"])
        XCTAssertNotNil(phases["swapMs"])

        let drawLoad = try XCTUnwrap(ftJson["drawLoad"] as? [String: Any])
        XCTAssertEqual(drawLoad["drawCalls"] as? Int, 148)
        XCTAssertEqual(drawLoad["triangleCount"] as? Int, 54_200)

        let memory = try XCTUnwrap(ftJson["memory"] as? [String: Any])
        XCTAssertEqual(memory["textureMb"] as? Int, 64)
        XCTAssertEqual(memory["geometryMb"] as? Int, 28)
        XCTAssertEqual(memory["shadowBufferMb"] as? Int, 12)
        XCTAssertEqual(memory["trackedGpuMb"] as? Int, 104)
        XCTAssertTrue(memory["nativePssMb"] is NSNull)
        XCTAssertTrue(memory["graphicsPssMb"] is NSNull)
        XCTAssertTrue(memory["totalPssMb"] is NSNull)
    }

    func testSceneDiagnosticsFormatterRespectsRlvaHideLocationGate() throws {
        let snapshot = SceneDiagnostics.buildSnapshot(
            backend: .metalReduced,
            drawn: [],
            objectsInRegion: 10,
            culled: 2,
            avatars: 1,
            jellyDolls: 0,
            fps: 30,
            vramUsedMb: 48
        )

        let json = SceneDiagnosticsFormatter.toJson(
            snapshot: snapshot,
            regionName: "SecretPrivateIsland",
            hideLocation: true,
            timestampMs: 1_766_260_000_000,
            prettyPrint: false
        )
        XCTAssertFalse(json.contains("SecretPrivateIsland"))
        XCTAssertTrue(json.contains("@showloc"))
    }

    func testBaseWorldRenderEnginePropagatesFrameTelemetryToDiagnosticsSnapshot() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let telemetry = FramePerformanceTelemetry(
            fps: 60,
            targetFps: 60,
            meanFrameMs: 16.6,
            p50FrameMs: 16.5,
            p95FrameMs: 17.8,
            p99FrameMs: 19.1,
            jankFrames: 0,
            sampleCount: 60,
            drawCalls: 32,
            triangleCount: 9_600
        )
        engine.measuredFps = 60
        engine.measuredVramMb = 96
        engine.frameTelemetry = telemetry

        let snap = engine.diagnosticsSnapshot
        XCTAssertEqual(snap.frameTelemetry, telemetry)
    }
}

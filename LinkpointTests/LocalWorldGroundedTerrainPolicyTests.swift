// Mirror cycle 580 — XCTest vectors for
// LocalWorldGroundedTerrainPolicy (Android PR #588 grounded
// terrain snap, iOS translation).
// UNVERIFIED-ON-APPLE until Xcode/Appetize runs them.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalWorldGroundedTerrainPolicyTests: XCTestCase {
    private typealias Policy = LocalWorldGroundedTerrainPolicy
    private typealias Vec3 = LocalWorldGroundedTerrainPolicy.Vec3

    private let radius = 64.0

    /// Synthetic slope terrain: height varies with heading
    /// angle so a walk crosses uphill and downhill stretches.
    private func height(_ dir: Vec3) -> Double {
        2.5 * sin(3.0 * atan2(dir.x, dir.y))
    }

    private func dir(_ theta: Double) -> Vec3 {
        Vec3(x: sin(theta), y: cos(theta), z: 0)
    }

    private func groundR(_ theta: Double) -> Double {
        radius + height(dir(theta))
    }

    /// One walking tick: advance heading at walk speed
    /// (tangent move preserving radius), then radial step.
    private func walkTick(
        theta: inout Double, state: Policy.State,
        jump: Bool, fly: Bool, dt: Double
    ) -> Policy.State {
        let speed = fly ? Policy.flySpeed : Policy.walkSpeed
        theta += speed * dt / state.position.length
        let tangent = dir(theta) * state.position.length
        return Policy.radialStep(
            positionAfterTangentMove: tangent,
            previousGrounded: state.grounded,
            previousRadialVelocity: state.radialVelocity,
            jump: jump, fly: fly, dtSeconds: dt,
            planetRadius: radius, heightAt: height
        )
    }

    private func spawn() -> Policy.State {
        Policy.State(
            position: dir(0) * groundR(0),
            radialVelocity: 0, grounded: true
        )
    }

    func testConstantsAndWasGrounded() {
        XCTAssertEqual(Policy.walkSpeed, 6.0)
        XCTAssertEqual(Policy.flySpeed, 14.0)
        XCTAssertEqual(Policy.jumpSpeed, 4.5)
        XCTAssertEqual(Policy.gravity, 9.81)
        XCTAssertTrue(Policy.wasGrounded(previousGrounded: true, fly: false))
        XCTAssertFalse(Policy.wasGrounded(previousGrounded: true, fly: true))
        XCTAssertFalse(Policy.wasGrounded(previousGrounded: false, fly: false))
        XCTAssertEqual(Policy.supportedTickRatesHz, [60, 120])
        XCTAssertTrue(Policy.sceneTickAllowed(isSceneActive: true))
        XCTAssertFalse(Policy.sceneTickAllowed(isSceneActive: false))
    }

    func testWalkingAt60And120FpsStaysGroundedAcrossSlopes() {
        for fps in [60, 120] {
            let dt = 1.0 / Double(fps)
            var theta = 0.0
            var state = spawn()
            var prevHeight = height(dir(theta))
            var sawUphill = false
            var sawDownhill = false
            for step in 0 ..< (fps * 15) {
                state = walkTick(
                    theta: &theta, state: state,
                    jump: false, fly: false, dt: dt
                )
                XCTAssertTrue(state.grounded, "lost ground at \(fps) FPS step \(step)")
                XCTAssertEqual(state.radialVelocity, 0, accuracy: 0)
                XCTAssertEqual(
                    state.position.length, groundR(theta), accuracy: 1e-9
                )
                let h = height(dir(theta))
                if h > prevHeight + 1e-4 { sawUphill = true }
                if h < prevHeight - 1e-4 { sawDownhill = true }
                prevHeight = h
            }
            XCTAssertTrue(sawUphill, "expected uphill at \(fps) FPS")
            XCTAssertTrue(sawDownhill, "expected downhill at \(fps) FPS")
        }
    }

    func testDownhillJumpTapLeavesAndReturnsToGround() {
        let dt = 1.0 / 120.0
        var theta = 0.0
        var state = spawn()
        var prevHeight = height(dir(theta))
        var foundDownhill = false
        for _ in 0 ..< (120 * 15) {
            state = walkTick(
                theta: &theta, state: state,
                jump: false, fly: false, dt: dt
            )
            let h = height(dir(theta))
            if h < prevHeight - 1e-4 {
                foundDownhill = true
                break
            }
            prevHeight = h
        }
        XCTAssertTrue(foundDownhill)
        state = walkTick(
            theta: &theta, state: state,
            jump: true, fly: false, dt: dt
        )
        XCTAssertFalse(state.grounded)
        XCTAssertGreaterThan(state.radialVelocity, 0)
        XCTAssertGreaterThan(state.position.length, groundR(theta))
        var landed = false
        for _ in 0 ..< (120 * 3) {
            state = walkTick(
                theta: &theta, state: state,
                jump: false, fly: false, dt: dt
            )
            if state.grounded {
                landed = true
                XCTAssertEqual(state.radialVelocity, 0, accuracy: 0)
                break
            }
        }
        XCTAssertTrue(landed)
    }

    func testUphillJumpTapStartsAboveTerrain() {
        let dt = 1.0 / 120.0
        var theta = 0.0
        var state = spawn()
        var prevHeight = height(dir(theta))
        var foundUphill = false
        for _ in 0 ..< (120 * 15) {
            state = walkTick(
                theta: &theta, state: state,
                jump: false, fly: false, dt: dt
            )
            let h = height(dir(theta))
            if h > prevHeight + 1e-4 {
                foundUphill = true
                break
            }
            prevHeight = h
        }
        XCTAssertTrue(foundUphill)
        state = walkTick(
            theta: &theta, state: state,
            jump: true, fly: false, dt: dt
        )
        XCTAssertFalse(state.grounded)
        XCTAssertGreaterThan(state.radialVelocity, 0)
        XCTAssertGreaterThan(state.position.length, groundR(theta))
    }

    func testUndergroundJumpStartClampsBeforeImpulse() {
        let dt = 1.0 / 120.0
        let below = Policy.State(
            position: dir(0) * (groundR(0) - 1.0),
            radialVelocity: 0, grounded: true
        )
        let state = Policy.radialStep(
            positionAfterTangentMove: below.position,
            previousGrounded: true, previousRadialVelocity: 0,
            jump: true, fly: false, dtSeconds: dt,
            planetRadius: radius, heightAt: height
        )
        XCTAssertFalse(state.grounded)
        // Impulse then same-tick gravity (Android order).
        XCTAssertEqual(
            state.radialVelocity,
            Policy.jumpSpeed - Policy.gravity * dt, accuracy: 1e-12
        )
        XCTAssertGreaterThan(state.position.length, groundR(0))
    }

    func testDisablingFlightInMidAirFallsSmoothlyAndLands() {
        let dt = 1.0 / 60.0
        var state = spawn()
        for _ in 0 ..< 30 {
            state = Policy.radialStep(
                positionAfterTangentMove: state.position,
                previousGrounded: state.grounded,
                previousRadialVelocity: state.radialVelocity,
                jump: true, fly: true, dtSeconds: dt,
                planetRadius: radius, heightAt: height
            )
            XCTAssertFalse(state.grounded)
        }
        state = Policy.radialStep(
            positionAfterTangentMove: state.position,
            previousGrounded: state.grounded,
            previousRadialVelocity: state.radialVelocity,
            jump: false, fly: true, dtSeconds: dt,
            planetRadius: radius, heightAt: height
        )
        XCTAssertFalse(state.grounded)
        XCTAssertEqual(state.radialVelocity, 0, accuracy: 0)
        XCTAssertGreaterThan(state.position.length - groundR(0), 2.0)
        state = Policy.radialStep(
            positionAfterTangentMove: state.position,
            previousGrounded: state.grounded,
            previousRadialVelocity: state.radialVelocity,
            jump: false, fly: false, dtSeconds: dt,
            planetRadius: radius, heightAt: height
        )
        XCTAssertFalse(state.grounded, "fly-off must not snap to ground")
        XCTAssertGreaterThan(state.position.length - groundR(0), 1.5)
        XCTAssertLessThan(state.radialVelocity, 0)
        var fallTicks = 1
        while !state.grounded && fallTicks < 60 * 5 {
            state = Policy.radialStep(
                positionAfterTangentMove: state.position,
                previousGrounded: state.grounded,
                previousRadialVelocity: state.radialVelocity,
                jump: false, fly: false, dtSeconds: dt,
                planetRadius: radius, heightAt: height
            )
            fallTicks += 1
        }
        XCTAssertTrue(state.grounded)
        XCTAssertGreaterThan(fallTicks, 10)
        XCTAssertEqual(state.radialVelocity, 0, accuracy: 0)
        XCTAssertEqual(state.position.length, groundR(0), accuracy: 1e-9)
    }

    func testFlyingAlongTerrainNeverSetsGrounded() {
        let dt = 1.0 / 60.0
        var theta = 0.0
        var state = spawn()
        for step in 0 ..< (60 * 5) {
            state = walkTick(
                theta: &theta, state: state,
                jump: false, fly: true, dt: dt
            )
            XCTAssertFalse(state.grounded, "flying grounded at step \(step)")
            XCTAssertGreaterThanOrEqual(
                state.position.length, groundR(theta) - 1e-9
            )
        }
    }

    func testLandingOnlyWhenFallingAndNotFlying() {
        let dt = 1.0 / 60.0
        // Rising through the surface: clamped out, not landed.
        let rising = Policy.radialStep(
            positionAfterTangentMove: dir(0) * (groundR(0) - 0.5),
            previousGrounded: false, previousRadialVelocity: 2.0,
            jump: false, fly: false, dtSeconds: dt,
            planetRadius: radius, heightAt: height
        )
        XCTAssertFalse(rising.grounded)
        XCTAssertGreaterThan(rising.radialVelocity, 0)
        XCTAssertEqual(rising.position.length, groundR(0), accuracy: 1e-9)
        // Falling onto the surface: lands, velocity zeroed.
        let falling = Policy.radialStep(
            positionAfterTangentMove: dir(0) * (groundR(0) + 0.01),
            previousGrounded: false, previousRadialVelocity: -5.0,
            jump: false, fly: false, dtSeconds: dt,
            planetRadius: radius, heightAt: height
        )
        XCTAssertTrue(falling.grounded)
        XCTAssertEqual(falling.radialVelocity, 0, accuracy: 0)
        XCTAssertEqual(falling.position.length, groundR(0), accuracy: 1e-9)
        // Fly lift velocity is flySpeed * 0.6, no gravity.
        let lift = Policy.radialStep(
            positionAfterTangentMove: dir(0) * groundR(0),
            previousGrounded: true, previousRadialVelocity: 0,
            jump: true, fly: true, dtSeconds: dt,
            planetRadius: radius, heightAt: height
        )
        XCTAssertFalse(lift.grounded)
        XCTAssertEqual(
            lift.radialVelocity, Policy.flySpeed * 0.6, accuracy: 1e-12
        )
    }

    func testDtClampAndNonFiniteGuards() {
        let airborne = Policy.State(
            position: dir(0) * (groundR(0) + 10),
            radialVelocity: 0, grounded: false
        )
        let clamped = Policy.radialStep(
            positionAfterTangentMove: airborne.position,
            previousGrounded: false, previousRadialVelocity: 0,
            jump: false, fly: false, dtSeconds: 10,
            planetRadius: radius, heightAt: height
        )
        XCTAssertEqual(
            clamped.radialVelocity,
            -Policy.gravity * Policy.maxTickSeconds, accuracy: 1e-12
        )
        let zero = Policy.radialStep(
            positionAfterTangentMove: airborne.position,
            previousGrounded: false, previousRadialVelocity: 0,
            jump: true, fly: false, dtSeconds: 0,
            planetRadius: radius, heightAt: height
        )
        XCTAssertEqual(zero, airborne)
        let nan = Policy.radialStep(
            positionAfterTangentMove: airborne.position,
            previousGrounded: false, previousRadialVelocity: 0,
            jump: false, fly: false, dtSeconds: .nan,
            planetRadius: radius, heightAt: height
        )
        XCTAssertEqual(nan, airborne)
    }
}

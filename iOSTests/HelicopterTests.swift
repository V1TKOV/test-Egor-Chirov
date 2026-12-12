import XCTest
import SceneKit
import simd
@testable import HandCube

final class HelicopterTests: XCTestCase {
    func testModeBCombinedStickAndTriggersIgnoreReleaseCompanions() {
        var input = HelicopterInput()
        _ = input.key(4, down: true); _ = input.key(24, down: true)
        XCTAssertEqual(input.forward, 1); XCTAssertEqual(input.lift, 1)
        for code in [20, 8, 6, 29, 9, 21, 23, 17] { XCTAssertNil(input.key(code, down: true)) }
        XCTAssertEqual(input.forward, 1); XCTAssertEqual(input.lift, 1)
        _ = input.key(24, down: false); XCTAssertEqual(input.lift, 0)
        _ = input.key(11, down: true); XCTAssertEqual(input.lift, -1)
        _ = input.key(4, down: false); XCTAssertEqual(input.forward, 0)
    }
    func testPauseRequiresReleaseAndCommandsAreEdgeTriggered() {
        var input = HelicopterInput()
        _ = input.key(24, down: true); input.pause()
        _ = input.key(24, down: true); XCTAssertEqual(input.lift, 0)
        _ = input.key(24, down: false); _ = input.key(24, down: true)
        XCTAssertEqual(input.lift, 1)
        XCTAssertEqual(input.key(28, down: true), .land)
        XCTAssertNil(input.key(28, down: true))
        XCTAssertEqual(input.key(13, down: true), .reset)
    }
    func testFlightRelativeToViewHoverLandingAndLimits() {
        var input = HelicopterInput(), flight = HelicopterMotion()
        flight.reset(to: .zero)
        _ = input.key(24, down: true)
        for _ in 0..<60 { flight.step(input: input, cameraForward: SIMD3<Float>(1, 0, 0), ground: 0, dt: 1 / 30) }
        XCTAssertGreaterThan(flight.position.y, 0.5)
        _ = input.key(4, down: true)
        for _ in 0..<30 { flight.step(input: input, cameraForward: SIMD3<Float>(1, 0, 0), ground: 0, dt: 1 / 30) }
        XCTAssertGreaterThan(flight.position.x, 0.4)
        input.pause()
        for _ in 0..<60 { flight.step(input: input, cameraForward: SIMD3<Float>(1, 0, 0), ground: 0, dt: 1 / 30) }
        XCTAssertLessThan(simd_length(flight.velocity), 0.001)
        let hoverHeight = flight.position.y
        for _ in 0..<30 { flight.step(input: input, cameraForward: SIMD3<Float>(0, 0, -1), ground: 0, dt: 1 / 30) }
        XCTAssertEqual(flight.position.y, hoverHeight, accuracy: 0.001)
        flight.landing = true
        for _ in 0..<300 { flight.step(input: input, cameraForward: SIMD3<Float>(0, 0, -1), ground: 0, dt: 1 / 30) }
        XCTAssertEqual(flight.position.y, 0, accuracy: 0.001); XCTAssertFalse(flight.landing)
        _ = input.key(24, down: false); _ = input.key(24, down: true)
        _ = input.key(4, down: false); _ = input.key(4, down: true)
        for _ in 0..<1000 { flight.step(input: input, cameraForward: SIMD3<Float>(0, 0, -1), ground: 0, dt: 1 / 30) }
        XCTAssertLessThanOrEqual(flight.position.y, 3)
        XCTAssertLessThanOrEqual(simd_length(SIMD2<Float>(flight.position.x, flight.position.z)), 4.001)
        flight.reset(to: .zero); XCTAssertEqual(flight.position, .zero); XCTAssertEqual(flight.velocity, .zero)
    }
    func testSceneSpawnRecallAndRemove() {
        let scene = SCNScene(), roomScene = SCNScene()
        let room = RoomCollisionWorld(scene: roomScene)
        let game = HelicopterGame(scene: scene, room: room)
        XCTAssertTrue(game.spawn(camera: matrix_identity_float4x4))
        XCTAssertTrue(game.active); XCTAssertTrue(game.virtualPad)
        let count = scene.rootNode.childNodes.count
        XCTAssertTrue(game.spawn(camera: matrix_identity_float4x4))
        XCTAssertEqual(scene.rootNode.childNodes.count, count)
        game.recall(); XCTAssertEqual(game.motion.position, game.motion.home)
        game.remove(); XCTAssertFalse(game.active); XCTAssertTrue(scene.rootNode.childNodes.isEmpty)
    }
}

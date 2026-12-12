import XCTest
import UIKit
import SceneKit
import Metal
import simd
@testable import HandCube

final class RemoteCarTests: XCTestCase {
    func testBundledModelHasDetailedBodyAndFourSeparateWheels() throws {
        let model = try XCTUnwrap(CarModel.make())
        XCTAssertNotNil(model.childNode(withName: "body", recursively: false))
        XCTAssertNotNil(model.childNode(withName: "spoiler", recursively: false))
        let wheels = model.childNodes.filter { $0.name?.hasPrefix("wheel-") == true }
        XCTAssertEqual(wheels.count, 4)
        let triangleCount = model.childNodes.compactMap { $0.geometry }.flatMap { $0.elements }.reduce(0) { $0 + $1.primitiveCount }
        XCTAssertEqual(triangleCount, 2088)
        XCTAssertTrue(wheels.allSatisfy { $0.geometry?.firstMaterial?.diffuse.contents is UIImage })
        XCTAssertLessThan(wheels[0].boundingBox.max.x - wheels[0].boundingBox.min.x, 0.05)
        XCTAssertGreaterThan(wheels[0].boundingBox.max.y - wheels[0].boundingBox.min.y, 0.07)
        let scene = SCNScene(); scene.rootNode.addChildNode(model)
        scene.background.contents = UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1)
        let camera = SCNNode(); camera.camera = SCNCamera(); camera.camera?.zNear = 0.01
        camera.position = SCNVector3(0.28,0.18,0.32); camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene; renderer.pointOfView = camera
        let preview = renderer.snapshot(atTime: 0, with: CGSize(width: 800,height:600), antialiasingMode: .multisampling4X)
        let attachment = XCTAttachment(image: preview); attachment.name = "CarPreview"; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testRemoteReversesOnlyAfterBrakingAndPauses() {
        let forward = DriveInputState.remote(steering: 1, throttle: 1, ready: true)
        XCTAssertEqual(forward.steering, 1); XCTAssertEqual(forward.throttle, 1)
        let reversal = DriveMotorControl.response(command: -1, speed: 0.6, ready: true)
        XCTAssertEqual(reversal.engine, 0); XCTAssertGreaterThan(reversal.brake, 0)
        XCTAssertLessThan(DriveMotorControl.response(command: -1, speed: 0, ready: true).engine, 0)
        let paused = DriveInputState.remote(steering: 1, throttle: 1, ready: false)
        XCTAssertFalse(paused.ready); XCTAssertEqual(paused.throttle, 0); XCTAssertEqual(paused.steering, 0)
        let simultaneous = DriveInputState.remote(steering: -1, throttle: 1, ready: true)
        XCTAssertEqual(simultaneous.steering, -1); XCTAssertEqual(simultaneous.throttle, 1)
    }
    func testVirtualCourseVehicleMovesAndRecallCleansScene() throws {
        let scene = SCNScene(); scene.physicsWorld.gravity = SCNVector3(0,-9.81,0)
        let car = CarGame(scene: scene, room: RoomCollisionWorld(scene: scene))
        XCTAssertTrue(car.spawn(headPose: matrix_identity_float4x4, allowVirtualCourse: true))
        XCTAssertTrue(car.virtualCourse)
        let camera = SCNNode(); camera.camera = SCNCamera(); camera.position = SCNVector3(0,1,2); scene.rootNode.addChildNode(camera)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene; renderer.pointOfView = camera
        for i in 0..<60 {
            car.tick(time: Double(i)/60)
            _ = renderer.snapshot(atTime: Double(i)/60, with: CGSize(width: 16,height:16), antialiasingMode: .none)
        }
        let start = try XCTUnwrap(car.position)
        for i in 60..<120 {
            let time = Double(i)/60
            car.input(.remote(steering: 1, throttle: 1, ready: true), time: time); car.tick(time: time)
            _ = renderer.snapshot(atTime: time, with: CGSize(width:16,height:16), antialiasingMode: .none)
        }
        let end = try XCTUnwrap(car.position)
        XCTAssertLessThan(end.z, start.z - 0.015, "Forward: start=\(start), end=\(end), speed=\(car.speed)")
        XCTAssertGreaterThan(end.y, -0.60, "Wheels must support the chassis above the floor: start=\(start), end=\(end)")
        XCTAssertLessThan(end.x, start.x - 0.005, "Steering must remain active together with throttle")
        car.recall(); car.remove()
        XCTAssertEqual(scene.rootNode.childNodes.count, 1)
        XCTAssertEqual(scene.physicsWorld.allBehaviors.count, 0)
    }
}

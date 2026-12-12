import XCTest
import SceneKit
import simd
@testable import HandCube

final class ObjectLifecycleTests:XCTestCase {
    func testDeletingSelectedPreservesOtherObjects() {
        let scene=SCNScene(),game=CubeGame(scene:scene)
        game.addObject(kind:.sphere,position:SIMD3<Float>(-1,0,0),orientation:simd_quatf(angle:0,axis:SIMD3<Float>(0,1,0)),floor:0)
        game.addObject(kind:.cube,position:SIMD3<Float>(1,0,0),orientation:simd_quatf(angle:0,axis:SIMD3<Float>(0,1,0)),floor:0)
        XCTAssertEqual(game.objectCount,2)
        game.removeSelected()
        XCTAssertEqual(game.objectCount,1)
        let remaining=scene.rootNode.childNodes.filter{$0.name=="GameCube"}
        XCTAssertEqual(remaining.count,1)
        XCTAssertTrue(remaining.first?.geometry is SCNSphere)
    }
    func testClearObjectsPreservesUnownedSceneNodes() {
        let scene=SCNScene(),game=CubeGame(scene:scene)
        let room=SCNNode();room.name="RoomSentinel";scene.rootNode.addChildNode(room)
        game.addObject(kind:.sphere,position:.zero,orientation:simd_quatf(angle:0,axis:SIMD3<Float>(0,1,0)),floor:0)
        game.clearObjects()
        XCTAssertEqual(game.objectCount,0)
        XCTAssertFalse(game.holding)
        XCTAssertTrue(room.parent === scene.rootNode)
        XCTAssertTrue(scene.rootNode.childNodes.allSatisfy{$0.name != "GameCube"})
        game.clearObjects();XCTAssertTrue(room.parent === scene.rootNode)
    }
}

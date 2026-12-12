import XCTest
import SceneKit
import simd
@testable import HandCube

final class RoomDefenseTests:XCTestCase {
    private func setupGame()->RoomDefense {
        let scene=SCNScene(),room=RoomCollisionWorld(scene:SCNScene())
        let game=RoomDefense(scene:scene,room:room)
        XCTAssertTrue(game.begin(ground:.zero,positions:[SIMD3<Float>(1,0.28,0),SIMD3<Float>(0,0.28,1),SIMD3<Float>(-1,0.28,0)]))
        return game
    }
    func testNeedsScannedSupport() {
        let scene=SCNScene(),room=RoomCollisionWorld(scene:SCNScene())
        let game=RoomDefense(scene:scene,room:room)
        XCTAssertFalse(game.start(camera:matrix_identity_float4x4));XCTAssertFalse(game.active)
    }
    func testPauseAndMissingHandDoNotAdvanceEnemies() {
        let game=setupGame()
        for i in 0..<500 { game.update(time:Double(i)/30,paused:false) }
        XCTAssertEqual(game.enemyCount,0);XCTAssertEqual(game.lives,3)
        for i in 500..<1000 {
            let t=Double(i)/30
            game.input(origin:SIMD3<Float>(0,1,0),direction:SIMD3<Float>(0,1,0),pinched:false,time:t)
            game.update(time:t,paused:true)
        }
        XCTAssertEqual(game.enemyCount,0)
    }
    func testFiniteRoundLosesAndCanRestart() {
        let game=setupGame();var finished=0
        game.onFinish={_ in finished+=1}
        for i in 0..<1500 {
            let t=Double(i)/30
            game.input(origin:SIMD3<Float>(0,1,0),direction:SIMD3<Float>(0,1,0),pinched:false,time:t)
            game.update(time:t,paused:false)
            XCTAssertLessThanOrEqual(game.enemyCount,5)
        }
        XCTAssertEqual(finished,1);XCTAssertFalse(game.active);XCTAssertEqual(game.enemyCount,0)
        XCTAssertTrue(game.begin(ground:.zero,positions:[SIMD3<Float>(1,0.28,0),SIMD3<Float>(0,0.28,1),SIMD3<Float>(-1,0.28,0)]))
        XCTAssertEqual(game.score,0);XCTAssertEqual(game.lives,3);XCTAssertEqual(game.wave,1)
    }
    func testAimAndHoldPinchCanWinAllThreeWaves() {
        let scene=SCNScene(),room=RoomCollisionWorld(scene:SCNScene())
        let game=RoomDefense(scene:scene,room:room)
        XCTAssertTrue(game.begin(ground:.zero,positions:[SIMD3<Float>(1,0.28,0),SIMD3<Float>(0,0.28,1),SIMD3<Float>(-1,0.28,0)]))
        var outcome=""
        game.onFinish={outcome=$0}
        game.input(origin:SIMD3<Float>(0,1,0),direction:SIMD3<Float>(0,1,0),pinched:false,time:0)
        for i in 1...3000 {
            let t=Double(i)/30
            let drone=scene.rootNode.childNodes.flatMap{$0.childNodes}.first{$0.name=="DefenseDrone"}
            let point=drone?.simdPosition ?? .zero
            game.input(origin:point+SIMD3<Float>(0,1,0),direction:SIMD3<Float>(0,-1,0),pinched:true,time:t)
            game.update(time:t,paused:false)
            if !game.active { break }
        }
        XCTAssertTrue(outcome.contains("Победа"),outcome)
        XCTAssertEqual(game.score,2100);XCTAssertEqual(game.lives,3)
        XCTAssertFalse(game.active)
    }
    func testNightSurfaceHasNormalsAndDistinctMaterials() {
        let vertices=[SCNVector3(0,0,0),SCNVector3(0,0,1),SCNVector3(1,0,0),SCNVector3(0,1,0)]
        let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices)],elements:[SCNGeometryElement(indices:[Int32(0),1,2,0,3,1],primitiveType:.triangles)])
        let result=NightSurface.node(geometry:geometry,transform:matrix_identity_float4x4,viewerY:1.6)
        XCTAssertEqual(result?.geometry?.materials.count,2)
        XCTAssertEqual(result?.geometry?.sources(for:.normal).first?.vectorCount,6)
    }
}

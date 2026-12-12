import XCTest
import SceneKit
import Metal
import simd
@testable import HandCube

final class SpatialDrawingTests:XCTestCase {
    private func hand(_ p:SIMD3<Float>,down:Bool,id:Int=1)->SpatialHandSample {
        SpatialHandSample(identity:id,palm:p,index:p,thumb:p,pinchRatio:down ? 0.2 : 0.8)
    }
    private func line(_ drawing:SpatialDrawing,id:Int=1) {
        drawing.update([hand(.zero,down:false,id:id)],time:0)
        drawing.update([hand(.zero,down:true,id:id)],time:0.05)
        drawing.update([hand(SIMD3<Float>(0.05,0,0),down:true,id:id)],time:0.1)
        drawing.update([hand(SIMD3<Float>(0.05,0,0),down:false,id:id)],time:0.15)
    }
    func testEitherHandCanCreateAndStrokeStaysFixed() {
        for id in [1,2] {
            let scene=SCNScene()
            let drawing=SpatialDrawing(scene:scene)
            line(drawing,id:id)
            XCTAssertEqual(drawing.count,1)
            let body=scene.rootNode.childNode(withName:"DrawingStroke",recursively:false)?.physicsBody
            XCTAssertEqual(body?.type,.static)
            XCTAssertEqual(body?.isAffectedByGravity,false)
            drawing.undo();XCTAssertEqual(drawing.count,0)
        }
    }
    func testTrackingLossDoesNotJoinDistantHandOrStartFromHeldPinch() {
        let scene=SCNScene(),drawing=SpatialDrawing(scene:scene)
        drawing.update([hand(.zero,down:true)],time:0)
        XCTAssertFalse(drawing.drawing)
        line(drawing)
        drawing.update([hand(.zero,down:true)],time:0.2)
        drawing.update([hand(SIMD3<Float>(0.05,0,0),down:true)],time:0.25)
        drawing.update([],time:0.6)
        XCTAssertFalse(drawing.drawing);XCTAssertEqual(drawing.count,2)
        drawing.update([hand(SIMD3<Float>(2,0,0),down:true)],time:0.65)
        XCTAssertFalse(drawing.drawing)
    }
    func testSquareCollisionLeavesInteriorEmpty() {
        let scene=SCNScene(),drawing=SpatialDrawing(scene:scene)
        drawing.update([hand(.zero,down:false)],time:0)
        drawing.update([hand(.zero,down:true)],time:0.05)
        let points:[SIMD3<Float>]=[SIMD3<Float>(0.1,0,0),SIMD3<Float>(0.1,0.1,0),SIMD3<Float>(0,0.1,0),.zero]
        for (i,p) in points.enumerated() { drawing.update([hand(p,down:true)],time:0.1+Double(i)*0.05) }
        drawing.update([hand(.zero,down:false)],time:0.3)
        XCTAssertEqual(drawing.count,1)
        let camera=SCNNode();camera.camera=SCNCamera();camera.position=SCNVector3(0,0,1);scene.rootNode.addChildNode(camera)
        let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene=scene;renderer.pointOfView=camera
        _=renderer.snapshot(atTime:0,with:CGSize(width:32,height:32),antialiasingMode:.none)
        scene.physicsWorld.updateCollisionPairs()
        let center=scene.physicsWorld.rayTestWithSegment(from:SCNVector3(0.05,0.05,1),to:SCNVector3(0.05,0.05,-1),options:nil)
        let edge=scene.physicsWorld.rayTestWithSegment(from:SCNVector3(0.05,0,1),to:SCNVector3(0.05,0,-1),options:nil)
        XCTAssertTrue(center.isEmpty);XCTAssertFalse(edge.isEmpty)
    }
    func testGravityToggleSurvivesObjectRelease() {
        let scene=SCNScene(),game=CubeGame(scene:scene)
        game.gravityEnabled=true
        game.addObject(kind:.sphere,position:.zero,orientation:simd_quatf(angle:0,axis:SIMD3<Float>(0,1,0)),floor:0)
        game.grab(origin:SIMD3<Float>(0,0,1),point:.zero,time:0)
        game.gravityEnabled=false
        game.drop(throwing:false,time:0.1)
        XCTAssertFalse(game.gravityEnabled);XCTAssertFalse(game.holding)
        let body=scene.rootNode.childNode(withName:"GameCube",recursively:false)?.physicsBody
        XCTAssertEqual(body?.isAffectedByGravity,false)
        game.gravityEnabled=true;XCTAssertEqual(body?.isAffectedByGravity,true)
    }
    func testOpenIndexFingerCannotPushFinishedStroke() {
        let scene=SCNScene(),drawing=SpatialDrawing(scene:scene)
        line(drawing)
        drawing.update([hand(SIMD3<Float>(0.05,0.02,0),down:false)],time:0.2)
        let node=scene.rootNode.childNode(withName:"DrawingStroke",recursively:false)!
        let camera=SCNNode();camera.camera=SCNCamera();camera.position=SCNVector3(0,0,1);scene.rootNode.addChildNode(camera)
        let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene=scene;renderer.pointOfView=camera
        for i in 0...30 { _=renderer.snapshot(atTime:Double(i)/60,with:CGSize(width:16,height:16),antialiasingMode:.none) }
        XCTAssertEqual(node.presentation.position.y,0,accuracy:0.0001)
    }
}

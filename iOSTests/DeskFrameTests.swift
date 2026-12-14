import XCTest
import UIKit
import SceneKit
import Metal
import simd
@testable import HandCube

final class DeskFrameTests:XCTestCase {
    private func frame(_ color:UIColor) throws -> DeskFrame {
        let format=UIGraphicsImageRendererFormat()
        format.opaque=true;format.scale=1
        let jpeg=UIGraphicsImageRenderer(size:CGSize(width:64,height:32),format:format).jpegData(withCompressionQuality:0.85) { c in
            color.setFill()
            c.fill(CGRect(x:0,y:0,width:64,height:32))
        }
        return try XCTUnwrap(DeskFrame(Data([1])+jpeg))
    }
    func testBlackDiagnosticsAndDirectView() throws {
        let desk=Desk(),black=try frame(.black),red=try frame(.red)
        XCTAssertTrue(black.black);XCTAssertFalse(red.black)
        XCTAssertNil(DeskFrame(Data([1,2,3,4])))
        desk.display(red);desk.toggle()
        XCTAssertTrue(desk.enabled)
        for _ in 0..<4 { desk.display(black) }
        XCTAssertTrue(desk.message.contains("чёрные"));XCTAssertFalse(desk.enabled)
        desk.display(red)
        XCTAssertFalse(desk.message.contains("чёрные"))
        desk.togglePreview()
        XCTAssertTrue(desk.screen.isHidden)
        XCTAssertEqual(desk.previews[0].image?.size.width,64)
        desk.stop()
        XCTAssertTrue(desk.previews.allSatisfy{$0.image==nil && $0.isHidden})
    }
    func testVirtualMonitorShowsSuccessiveJPEGs() throws {
        let scene=SCNScene(),camera=SCNNode(),desk=Desk()
        camera.camera=SCNCamera();camera.camera?.zNear=0.01;camera.camera?.zFar=30;camera.position=SCNVector3(0,0,1.25)
        scene.rootNode.addChildNode(camera);scene.rootNode.addChildNode(desk.screen)
        let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene=scene;renderer.pointOfView=camera
        for (n,color) in [UIColor.red,UIColor.blue].enumerated() {
            desk.display(try frame(color))
            SCNTransaction.flush()
            let shot=renderer.snapshot(atTime:Double(n),with:CGSize(width:128,height:128),antialiasingMode:.none)
            let center=try XCTUnwrap(shot.cgImage?.cropping(to:CGRect(x:60,y:60,width:8,height:8)))
            var pixel=[UInt8](repeating:0,count:4)
            try pixel.withUnsafeMutableBytes { buffer in
                let c=try XCTUnwrap(CGContext(data:buffer.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                                              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
                c.draw(center,in:CGRect(x:0,y:0,width:1,height:1))
            }
            XCTAssertGreaterThan(pixel[n==0 ? 0 : 2],100,"Frame \(n) RGBA \(pixel)")
            XCTAssertLessThan(pixel[n==0 ? 2 : 0],80)
        }
    }
    func testRepositionResizeAndMenuRoundTrip() throws {
        let desk=Desk()
        desk.display(try frame(.blue))
        desk.place(matrix_identity_float4x4)
        let node=desk.screen
        func aim(_ local:SIMD3<Float>,_ begin:Bool) {
            let world=node.simdConvertPosition(local,to:nil)
            XCTAssertNotNil(desk.handles.update(desk,origin:.zero,ray:simd_normalize(world),begin:begin))
        }
        let origin=node.simdPosition
        aim(desk.handles.bar.simdPosition,true)
        aim(desk.handles.bar.simdPosition+[0.2,0.1,0],false)
        XCTAssertGreaterThan(simd_distance(node.simdPosition,origin),0.1)
        desk.handles.end()
        let top=node.simdConvertPosition([-0.45,0.225,0],to:nil)
        aim(desk.handles.corner.simdPosition,true)
        aim(desk.handles.corner.simdPosition+[0.18,-0.09,0],false)
        XCTAssertGreaterThan(desk.plane.width,1)
        let anchored=node.simdConvertPosition([-Float(desk.plane.width)/2,Float(desk.plane.height)/2,0],to:nil)
        XCTAssertLessThan(simd_distance(anchored,top),0.001)
        let moved=node.simdPosition
        desk.focus(false)
        XCTAssertFalse(desk.handles.active)
        XCTAssertFalse(node.isHidden)
        XCTAssertTrue(desk.handles.bar.isHidden)
        desk.focus(true)
        XCTAssertEqual(node.simdPosition,moved)
        XCTAssertFalse(desk.handles.bar.isHidden)
    }
}

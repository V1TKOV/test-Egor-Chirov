import XCTest
import UIKit
import QuartzCore
import WebKit
@testable import HandCube

final class MediaLayerTests:XCTestCase {
    func testRepeatedRecoveryRestoresReplicasAndViewport() {
        let surface=LiveMediaSurface(frame:CGRect(x:0,y:0,width:640,height:360))
        let web=InlineWeb.make(size:surface.viewport);surface.mount(web)
        surface.refreshPlaybackLayer();surface.refreshPlaybackLayer()
        let completed=expectation(description:"Compositor restored")
        DispatchQueue.main.async {
            XCTAssertEqual((surface.layer as? CAReplicatorLayer)?.instanceCount,2)
            XCTAssertEqual(web.frame.size,surface.viewport)
            XCTAssertNotNil(web.superview)
            completed.fulfill()
        }
        wait(for:[completed],timeout:2)
    }
}

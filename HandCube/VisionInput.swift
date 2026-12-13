import UIKit
import ARKit
import SceneKit
import Vision
import AVFoundation
import simd

extension StudioSession {
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard running,!wasRevealed else { return }
        game.room.setFrame(frame)
        guard frame.timestamp-lastVisionTime>=0.05 else { return };lastVisionTime=frame.timestamp
        let detectFeet=frameCounter % 3 == 0 && workspace.page=="game" && workspace.footTracking && normalTracking && !media.hasOpenPanels && !deletingObjects
        frameCounter += 1
        guard visionGate.wait(timeout: .now()) == .success else { return }
        let viewport = arView.bounds.size
        guard viewport.width > 0, viewport.height > 0 else { visionGate.signal(); return }
        let orientation=view.window?.windowScene?.interfaceOrientation ?? (singleView ? .portrait : .landscapeRight)
        let transform = frame.displayTransform(for: orientation, viewportSize: viewport)
        let timestamp = frame.timestamp
        let buffer = frame.capturedImage
        let projector = (workspace.page == "game" || workspace.page == "draw" || workspace.page == "workshop") && !deletingObjects ? HandDepthProjector(frame:frame) : nil
        visionQueue.async { [weak self] in
            guard let self else { return }
            defer { self.visionGate.signal() }
            var result: [HandPose] = []
            var feet:[FootSample]=[]
            do {
                let requests:[VNRequest]=detectFeet ? [self.request,self.footRequest] : [self.request]
                try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up, options: [:]).perform(requests)
                if detectFeet,let body=self.footRequest.results?.max(by:{$0.confidence<$1.confidence}) {
                    feet=FootDepthProjector.samples(frame:frame,observation:body)
                }
                for observation in self.request.results ?? [] {
                    let p = try observation.recognizedPoints(.all)
                    if let index = p[.indexTip], let wrist = p[.wrist], let middle = p[.middleMCP],
                       index.confidence>0.35,wrist.confidence>0.3,middle.confidence>0.3 {
                        func mapped(_ point: VNRecognizedPoint) -> CGPoint {
                            CGPoint(x: point.location.x, y: 1 - point.location.y).applying(transform)
                        }
                        let i = mapped(index), w = mapped(wrist), m = mapped(middle)
                        let thumb=p[.thumbTip].flatMap { $0.confidence>0.4 ? $0 : nil }
                        let t=thumb.map { mapped($0) } ?? i
                        let ring = p[.ringMCP].flatMap { $0.confidence > 0.4 ? mapped($0) : nil } ?? m
                        let knuckles = CGPoint(x: (m.x + ring.x) / 2, y: (m.y + ring.y) / 2)
                        let palm = CGPoint(x: w.x * 0.35 + knuckles.x * 0.65, y: w.y * 0.35 + knuckles.y * 0.65)
                        let span = hypot((m.x - w.x) * viewport.width, (m.y - w.y) * viewport.height)
                        if span > 8 {
                            // The visible source is in the pinch gap, biased towards the index tip.
                            let source = CGPoint(x: i.x * 0.65 + t.x * 0.35, y: i.y * 0.65 + t.y * 0.35)
                            // Target depends only on wrist/middle/ring bases, never on either pinching fingertip.
                            let axis = CGVector(dx: (knuckles.x - w.x) * viewport.width, dy: (knuckles.y - w.y) * viewport.height)
                            let ratio: CGFloat = thumb == nil ? 1 : hypot((i.x - t.x) * viewport.width, (i.y - t.y) * viewport.height) / span
                            // Assign spatial roles on the main queue, never frame-by-frame chirality.
                            let identity=0
                            var palmSide: Double=0
                            if let a=p[.indexMCP],let b=p[.littleMCP],a.confidence>0.6,b.confidence>0.6 {
                                let av=mapped(a),bv=mapped(b)
                                let ax=Double((av.x-w.x)*viewport.width),ay=Double((av.y-w.y)*viewport.height)
                                let bx=Double((bv.x-w.x)*viewport.width),by=Double((bv.y-w.y)*viewport.height)
                                let denominator=hypot(ax,ay)*hypot(bx,by)
                                if denominator>1 { palmSide=(ax*by-ay*bx)/denominator }
                            }
                            let jointNames:[VNHumanHandPoseObservation.JointName] = [.wrist,.thumbCMC,.thumbMP,.thumbIP,.thumbTip,.indexMCP,.indexPIP,.indexDIP,.indexTip,.middleMCP,.middlePIP,.middleDIP,.middleTip,.ringMCP,.ringPIP,.ringDIP,.ringTip,.littleMCP,.littlePIP,.littleDIP,.littleTip]
                            let skeleton:[CGPoint?]=jointNames.map { name in
                                p[name].flatMap { $0.confidence>0.2 ? mapped($0) : nil }
                            }
                            let inverse=transform.inverted()
                            let spatial=projector?.sample(palm:palm.applying(inverse),index:i.applying(inverse),thumb:t.applying(inverse),wrist:w.applying(inverse),middle:m.applying(inverse),pinchRatio:ratio,joints:skeleton.map{$0.map{$0.applying(inverse)}})
                            let pointing=p[.indexPIP].map { pip in
                                let q=mapped(pip)
                                return pip.confidence>0.25 && hypot((i.x-w.x)*viewport.width,(i.y-w.y)*viewport.height)>hypot((q.x-w.x)*viewport.width,(q.y-w.y)*viewport.height)*1.08
                            } ?? false
                            result.append(HandPose(pointing:pointing,skeleton:skeleton,spatial:spatial,origin:source,palm:palm,axis:axis,palmSpan:span,pinchRatio:ratio,timestamp:timestamp,palmSide:palmSide,identity:identity,canPinch:thumb != nil,indexTip:i))
                        }
                    }
                }
            } catch { /* Missing hand never synthesizes a click or a throw. */ }
            let sample = result,footSamples=feet
            DispatchQueue.main.async {
                guard self.running,!self.wasRevealed, self.normalTracking, self.sessionMessage == nil, CACurrentMediaTime() - timestamp < 0.25 else { return }
                self.updateHands(sample,time:timestamp,frame:frame)
                if detectFeet,self.workspace.page=="game",self.quickMenu==nil,!self.media.hasOpenPanels,!self.deletingObjects {
                    self.footGame.update(footSamples,time:timestamp)
                    if !footSamples.isEmpty { self.game.room.handsVisible(true,time:timestamp) }
                }
            }
        }
    }
}

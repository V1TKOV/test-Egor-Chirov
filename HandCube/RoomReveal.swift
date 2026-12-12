import ARKit
import UIKit
import CoreImage
import simd

/// Camera first. A missing or uncertain reading can never authorize immersion.
final class RoomReveal {
    private var clearSince:TimeInterval?
    private var lastFrame:TimeInterval = -1
    private var lastPosition:SIMD3<Float>?
    private var previousTime:TimeInterval?
    private(set) var showing=true
    private(set) var reason="Осмотри свободное пространство"
    private let context=CIContext(options:[.cacheIntermediates:false])
    func reset() {
        clearSince=nil;lastFrame = -1;previousTime=nil;lastPosition=nil;showing=true
        reason="Осмотри свободное пространство"
    }
    private func reveal(_ text:String) {
        reason=text;clearSince=nil;showing=true
    }
    func evaluate(_ frame:ARFrame?,tracking:Bool,now:TimeInterval) {
        guard let frame,now-frame.timestamp<0.20,tracking,case .normal=frame.camera.trackingState else {
            reveal("Остановись · нет надёжного трекинга");return
        }
        guard frame.timestamp != lastFrame else { return }
        lastFrame=frame.timestamp
        let t=frame.camera.transform.columns.3
        let eye=SIMD3<Float>(t.x,t.y,t.z)
        defer { previousTime=frame.timestamp;lastPosition=eye }
        var limit:Float=showing ? 1.05 : 0.80
        if let lastPosition,let previousTime {
            let speed=simd_distance(lastPosition,eye)/Float(max(0.01,frame.timestamp-previousTime))
            limit+=min(0.45,speed*0.30)
        }
        // Previously mapped walls may still be beside the viewer after a turn.
        for case let p as ARPlaneAnchor in frame.anchors where p.alignment == .vertical {
            let local=simd_inverse(p.transform)*SIMD4<Float>(eye,1)
            guard abs(local.y)<limit else { continue }
            var low=SIMD2<Float>(repeating:Float.greatestFiniteMagnitude)
            var high = -low
            for v in p.geometry.boundaryVertices {
                let point=SIMD2<Float>(v.x,v.z)
                low=simd_min(low,point);high=simd_max(high,point)
            }
            let q=SIMD2<Float>(local.x,local.z)
            if low.x<=high.x && simd_distance(q,simd_clamp(q,low,high))<0.36 {
                reveal("Рядом стена · остановись");return
            }
        }
        guard let depth=frame.sceneDepth,let quality=depth.confidenceMap else {
            reveal("Нет данных LiDAR");return
        }
        let map=depth.depthMap
        let w=CVPixelBufferGetWidth(map),h=CVPixelBufferGetHeight(map)
        guard w>=32,h>=24,CVPixelBufferGetWidth(quality)==w,CVPixelBufferGetHeight(quality)==h,
              CVPixelBufferGetPixelFormatType(map)==kCVPixelFormatType_DepthFloat32,
              CVPixelBufferLockBaseAddress(map,.readOnly)==kCVReturnSuccess else { reveal("Нет глубины");return }
        defer { CVPixelBufferUnlockBaseAddress(map,.readOnly) }
        guard CVPixelBufferLockBaseAddress(quality,.readOnly)==kCVReturnSuccess else { reveal("Нет глубины");return }
        defer { CVPixelBufferUnlockBaseAddress(quality,.readOnly) }
        guard let pixels=CVPixelBufferGetBaseAddress(map),let flags=CVPixelBufferGetBaseAddress(quality) else { reveal("Нет глубины");return }
        let row=CVPixelBufferGetBytesPerRow(map),strideQ=CVPixelBufferGetBytesPerRow(quality)
        var usable=0,total=0
        for j in 0..<8 {
            for i in 0..<12 {
                var close=0,valid=0,count=0
                for y in stride(from:j*h/8,to:(j+1)*h/8,by:3) {
                    let distances=pixels.advanced(by:y*row).assumingMemoryBound(to:Float.self)
                    let confidence=flags.advanced(by:y*strideQ).assumingMemoryBound(to:UInt8.self)
                    for x in stride(from:i*w/12,to:(i+1)*w/12,by:3) {
                        count+=1
                        let z=distances[x]
                        guard z.isFinite,z>0,confidence[x]>=1 else { continue }
                        valid+=1
                        if z<limit { close+=1 }
                    }
                }
                if close>=max(3,count/6) { reveal("Препятствие рядом · остановись");return }
                if (3...8).contains(i),(2...5).contains(j),valid*4<count { reveal("Не видна глубина впереди");return }
                usable+=valid;total+=count
            }
        }
        guard usable*2>=total else { reveal("Недостаточно данных LiDAR");return }
        if clearSince==nil { clearSince=frame.timestamp }
        if frame.timestamp-(clearSince ?? frame.timestamp)>0.7 { showing=false }
    }

    func camera(_ frame:ARFrame,portrait:Bool)->UIImage? {
        let ci=CIImage(cvPixelBuffer:frame.capturedImage).oriented(portrait ? .right : .up)
        let size=min(1,1280/max(ci.extent.width,ci.extent.height))
        let scaled=ci.transformed(by:CGAffineTransform(scaleX:size,y:size))
        guard let cg=context.createCGImage(scaled,from:scaled.extent) else { return nil }
        return UIImage(cgImage:cg)
    }
}

extension StudioSession {
    func selectLandscape(_ choice:Landscape?) {
        worldNode?.removeFromParentNode()
        worldNode=nil;landscape=nil
        game.room.immersed=false
        wasRevealed=false;reveal.reset()
        eyeImages.forEach { $0.isHidden=false };ambientViews.forEach { $0.isHidden=false }
        realViews.forEach { $0.isHidden=true;$0.image=nil }
        revealLabels.forEach { $0.isHidden=true }
        guard let choice else { return }
        guard ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) else {
            let message=UIAlertController(title:"Нужен LiDAR",message:"Без карты глубины виртуальный фон останется выключенным.",preferredStyle:.alert)
            message.addAction(UIAlertAction(title:"Понятно",style:.default))
            present(message,animated:true);return
        }
        guard normalTracking,let camera=arView.pointOfView else { return }
        if nightVision { setNightVision(false) }
        let node=LandscapeBuilder().build(choice)
        node.isHidden=true
        node.simdPosition=camera.simdWorldPosition
        let forward=camera.simdWorldOrientation.act(SIMD3<Float>(0,0,-1))
        node.eulerAngles.y=atan2(-forward.x,-forward.z)
        arView.scene.rootNode.addChildNode(node)
        worldNode=node;landscape=choice
        menuHidden=true;panel?.isHidden=true
        notice.isHidden=true
        closeQuickMenu()
    }

    func updateSurroundings() -> Bool {
        guard let worldNode else { return false }
        let frame=arView.session.currentFrame
        let now=CACurrentMediaTime()
        reveal.evaluate(frame,tracking:normalTracking,now:now)
        let visible=reveal.showing
        worldNode.isHidden=visible
        game.room.immersed = !visible
        var picture:UIImage?
        if visible,let frame,now-frame.timestamp<0.20 {
            picture=reveal.camera(frame,portrait:view.window?.windowScene?.interfaceOrientation == .portrait)
        }
        for i in 0..<2 {
            let screen=realViews[i], label=revealLabels[i]
            screen.isHidden = !visible
            label.isHidden = !visible
            screen.frame=eyeImages[i].frame
            screen.image=picture
            label.text=picture == nil ? "Остановись · камера недоступна" : reveal.reason
            label.frame=CGRect(x:6,y:screen.bounds.midY+min(48,screen.bounds.height*0.17),width:max(0,screen.bounds.width-12),height:48)
            if visible { ambientViews[i].isHidden=true;eyeImages[i].isHidden=true;eyeContainers[i].bringSubviewToFront(screen) }
            else { ambientViews[i].isHidden=false;eyeImages[i].isHidden=false }
        }
        if visible {
            if !wasRevealed { UINotificationFeedbackGenerator().notificationOccurred(.warning);clearHand();pauseFlight() }
            if let picture { externalOutput.setMediaFrames([]);externalOutput.publish(picture,cameraSize:picture.size) }
            notice.isHidden=true
        }
        wasRevealed=visible
        return visible
    }
}

import ARKit
import UIKit
import CoreImage
import simd

/// Camera first. A missing or uncertain reading can never authorize immersion.
final class RoomReveal {
    private var clearSince:TimeInterval?
    private var lastFrame:TimeInterval = -1
    private var closeObstacle=false
    private let enter:Float=0.50
    private let leave:Float=0.58
    private(set) var showing=true
    private(set) var reason="Осмотри свободное пространство"
    private let context=CIContext(options:[.cacheIntermediates:false])
    func reset() {
        clearSince=nil;lastFrame = -1;closeObstacle=false;showing=true
        reason="Осмотри свободное пространство"
    }
    private func reveal(_ text:String) {
        reason=text;clearSince=nil;showing=true
    }
    // Euclidean distance to the finite wall polygon, including its edges.
    private func wallDistance(_ local:SIMD4<Float>,_ plane:ARPlaneAnchor)->Float {
        let points=plane.geometry.boundaryVertices
        guard points.count>=3,let last=points.last else { return .infinity }
        let q=SIMD2<Float>(local.x,local.z)
        var a=SIMD2<Float>(last.x,last.z)
        var inside=false
        var best=Float.greatestFiniteMagnitude
        for v in points {
            let b=SIMD2<Float>(v.x,v.z), edge=b-a
            let t=min(1,max(0,simd_dot(q-a,edge)/max(0.0000001,simd_length_squared(edge))))
            best=min(best,simd_distance(q,a+edge*t))
            if (a.y>q.y) != (b.y>q.y), q.x<a.x+(q.y-a.y)*edge.x/edge.y {
                inside.toggle()
            }
            a=b
        }
        return inside ? abs(local.y) : hypot(local.y,best)
    }

    func evaluate(_ frame:ARFrame?,tracking:Bool,now:TimeInterval) {
        guard let frame,now-frame.timestamp<0.20,tracking,case .normal=frame.camera.trackingState else {
            reveal("Остановись · нет надёжного трекинга");return
        }
        guard frame.timestamp != lastFrame else { return }
        lastFrame=frame.timestamp
        let t=frame.camera.transform.columns.3
        let eye=SIMD3<Float>(t.x,t.y,t.z)
        // Only a real proximity event arms the wider release threshold.
        let limit=closeObstacle ? leave : enter
        // Previously mapped walls may still be beside the viewer after a turn.
        for case let p as ARPlaneAnchor in frame.anchors where p.alignment == .vertical {
            let local=simd_inverse(p.transform)*SIMD4<Float>(eye,1)
            guard abs(local.y)<=limit else { continue }
            if wallDistance(local,p)<=limit {
                closeObstacle=true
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
                        if z<=limit { close+=1 }
                    }
                }
                if close>=max(3,count/6) { closeObstacle=true;reveal("Препятствие рядом · остановись");return }
                if (3...8).contains(i),(2...5).contains(j),valid*4<count { reveal("Не видна глубина впереди");return }
                usable+=valid;total+=count
            }
        }
        guard usable*2>=total else { reveal("Недостаточно данных LiDAR");return }
        if clearSince==nil { clearSince=frame.timestamp }
        if frame.timestamp-(clearSince ?? frame.timestamp)>=0.35 { showing=false;closeObstacle=false }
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
        defer { refreshOcclusion() }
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
        guard let node=Panorama.make(choice) else {
            let message=UIAlertController(title:"Панорама недоступна",message:"Оставляем камеру включённой.",preferredStyle:.alert)
            message.addAction(UIAlertAction(title:"ОК",style:.default))
            present(message,animated:true)
            return
        }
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
        // Rotation changes the view. Translation cannot move a 360 photo.
        if let camera=arView.pointOfView { worldNode.simdPosition=camera.simdWorldPosition }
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

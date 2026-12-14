import UIKit
import ARKit
import SceneKit
import Vision
import AVFoundation
import simd

extension StudioSession {
    @objc func resetBeam() {
        beamGain = 2.4
        leftRayAngle = 55; rightRayAngle = -55
        workspace.beamGain = beamGain
        workspace.leftRayAngle = leftRayAngle
        workspace.rightRayAngle = rightRayAngle
        UserDefaults.standard.set(leftRayAngle, forKey:"leftRayAngle14")
        UserDefaults.standard.set(rightRayAngle, forKey:"rightRayAngle14")
        UserDefaults.standard.set(Double(beamGain), forKey: "beamGain09")
        clearHand()
        textureKey = ""
        refreshPanel()
    }
    func showGamePalette(reposition:Bool=false) {
        deletingObjects=false;workspace.deletingObjects=false
        menuHidden=false;panel?.isHidden = !normalTracking
        if reposition || panel==nil { placeMainWindow(xHint:-0.32) }
    }
    @objc func bringCloser() { placeMainWindow(xHint:0) }
    func placeMainWindow(xHint:Float) {
        guard normalTracking, !awaitingAnchor, let camera = arView.pointOfView else { return }
        menuHidden = false
        clearHand()
        let distance=min(Float(1.5),max(0.85,Float(width)*windowScale.x*1.2))
        guard let transform=game.room.freePanelPose(camera:camera.simdWorldTransform,width:Float(width)*windowScale.x,height:Float(height)*windowScale.y,distance:distance,xHint:xHint,yHint:0,maxRange:1.5) else { setStatus("Освободи место перед собой и повтори щипок");return }
        workspace.wallLabel="К стене"
        if let panel {
            panel.simdWorldPosition = SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
            panel.simdWorldOrientation = simd_quatf(camera.simdWorldTransform)
        } else {
            let newAnchor = ARAnchor(name: "HandPanel", transform: transform)
            anchor = newAnchor
            awaitingAnchor = true
            textureKey = ""
            arView.session.add(anchor: newAnchor)
        }
    }

    @objc func resetView() {
        eyeZoom = 1
        eyeSeparation = 0
        calibrate(zoom: 0, separation: 0)
        textureKey = ""
        refreshPanel()
    }
    func calibrate(zoom: CGFloat, separation: CGFloat) {
        eyeZoom = min(1.4, max(0.65, eyeZoom + zoom))
        eyeSeparation = min(0.18, max(-0.18, eyeSeparation + separation))
        UserDefaults.standard.set(Double(eyeZoom), forKey: "eyeZoom03")
        UserDefaults.standard.set(Double(eyeSeparation), forKey: "eyeSeparation03")
        ambientViews.forEach{$0.invalidate()};view.setNeedsLayout();view.layoutIfNeeded()
        // Vision operates in renderer coordinates; calibration changes only presentation.
    }

    func ray(at point: CGPoint) -> (SIMD3<Float>, SIMD3<Float>)? {
        guard let camera = arView.pointOfView else { return nil }
        let origin = camera.simdWorldPosition
        let p = arView.unprojectPoint(SCNVector3(Float(point.x), Float(point.y), 1))
        let v = SIMD3<Float>(p.x, p.y, p.z) - origin
        guard simd_length(v) > 0.0001 else { return nil }
        return (origin, simd_normalize(v))
    }
    func panelHit(at point: CGPoint) -> (SIMD3<Float>, String?)? {
        guard let panel, !panel.isHidden, let (origin, direction) = ray(at: point) else { return nil }
        let inverse = simd_inverse(panel.simdWorldTransform)
        let localOrigin = inverse * SIMD4<Float>(origin, 1)
        let localDirection = inverse * SIMD4<Float>(direction, 0)
        guard abs(localDirection.z) > 0.00001 else { return nil }
        let t = -localOrigin.z / localDirection.z
        guard t > 0.02 else { return nil }
        let hit = localOrigin + localDirection * t
        let dx = (hit.x-Float(width/2))*windowScale.x
        let dy = (-hit.y-Float(height/2))*windowScale.y
        if ResizeArcGeometry.contains(dx:dx,dy:dy) {
            return (origin+direction*t,"resize")
        }
        let handleY = -Float(height / 2) - 0.035/windowScale.y
        if abs(hit.x)*windowScale.x <= 0.12 && abs(hit.y - handleY)*windowScale.y <= 0.022 {
            return (origin + direction * t, "drag")
        }
        guard abs(hit.x) <= Float(width / 2), abs(hit.y) <= Float(height / 2) else { return nil }
        let layout = canvasLayout()
        let p = CGPoint(x: (CGFloat(hit.x)/width+0.5)*layout.0.width, y: (0.5-CGFloat(hit.y)/height)*layout.0.height)
        guard layout.1.contains(p) else { return (origin+direction*t,nil) }
        let pixel = CGPoint(x: (p.x-layout.1.minX)/layout.1.width*1200, y: (p.y-layout.1.minY)/layout.1.height*700)
        let control = workspace.control(at: pixel, eyeZoom: eyeZoom, separation: eyeSeparation, directTouch: directTouch, cursorSize: cursorRadii[cursorSizeIndex])
        return (origin + direction * t, control)
    }
    func scenePoint(for gesture: UIGestureRecognizer) -> CGPoint? {
        guard let container = gesture.view,
              let i = eyeContainers.firstIndex(where: { $0 === container }) else { return nil }
        let imageView = eyeImages[i]
        let local = gesture.location(in: imageView)
        let rect = AVMakeRect(aspectRatio: arView.bounds.size, insideRect: imageView.bounds)
        guard rect.contains(local), rect.width > 0, rect.height > 0 else { return nil }
        return CGPoint(x: (local.x - rect.minX) / rect.width * arView.bounds.width,
                       y: (local.y - rect.minY) / rect.height * arView.bounds.height)
    }
    @objc func tapScene(_ gesture: UITapGestureRecognizer) {
        guard !wasRevealed,!cleanFrame,normalTracking, let point = scenePoint(for: gesture) else { return }
        if workspace.page=="workshop",workshop.pending != nil {
            aimPlacement(point,now:CACurrentMediaTime(),tapped:true);return
        }
        if let hit=combinedWindowHit(at:point),let id=hit.1,id.hasPrefix("quick") { activate(id) }
        else if let hit=combinedWindowHit(at:point),let id=hit.1,id.hasPrefix("media:") { activate(id) }
        else if workspace.page=="desktop",combinedWindowHit(at:point)==nil,
                let (o,d)=ray(at:point),let hit=desk.hit(o,d) { desk.click(hit.1) }
        else if workspace.page=="workshop",!workshop.shelf,let a=workshop.assembly,
                panelHit(at:point)==nil,let (o,d)=ray(at:point),let hit=a.hit(o,d) {
            a.select(hit.0);workshop.sync(workspace)
        }
        else if anchor == nil { bringCloser() }
        else if let hit = combinedWindowHit(at: point), let control = hit.1, control != "drag", control != "resize" { activate(control) }
    }


}

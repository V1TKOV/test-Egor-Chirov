import UIKit
import ARKit
import SceneKit
import Vision
import AVFoundation
import simd

extension StudioSession {
    func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) {
        if let plane = anchor as? ARPlaneAnchor {
            DispatchQueue.main.async { self.game.room.update(plane) }
        }
        if let mesh=anchor as? ARMeshAnchor { DispatchQueue.main.async { self.game.room.queue(mesh) } }
        guard anchor.name == "HandPanel" else { return }
        DispatchQueue.main.async {
            guard self.anchor?.identifier == anchor.identifier else { return }
            let geometry = SCNPlane(width: self.width, height: self.height)
            let material = SCNMaterial()
            material.lightingModel = .constant
            material.isDoubleSided = true
            material.diffuse.contents = UIColor.black
            geometry.materials = [material]
            let panel = SCNNode(geometry: geometry)
            panel.simdScale = SIMD3<Float>(self.windowScale.x, self.windowScale.y, 1)
            node.addChildNode(panel)
            self.panel = panel
            self.addHandle(to: panel)
            self.addResizeHandle(to: panel)
            self.layoutWindowHandles()
            self.awaitingAnchor = false
            self.refreshPanel()
        }
    }

    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        if let mesh=anchor as? ARMeshAnchor { DispatchQueue.main.async { self.game.room.queue(mesh) } }
        if let plane = anchor as? ARPlaneAnchor { DispatchQueue.main.async { self.game.room.update(plane) } }
    }
    func renderer(_ renderer: SCNSceneRenderer, didRemove node: SCNNode, for anchor: ARAnchor) {
        if anchor is ARPlaneAnchor || anchor is ARMeshAnchor { DispatchQueue.main.async { self.game.room.remove(anchor.identifier) } }
    }
    @objc func toggleMenu() {
        if panel == nil { menuHidden = false; bringCloser() }
        else { menuHidden.toggle(); panel?.isHidden = menuHidden || !normalTracking }
    }
    func addHandle(to panel: SCNNode) {
        let geometry = SCNPlane(width: 0.20, height: 0.014)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        material.diffuse.contents = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 42), format: format).image { _ in
            Orbit.mint.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 600, height: 42), cornerRadius: 21).fill()
        }
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.position = SCNVector3(0, -Float(height / 2) - 0.035, 0)
        panel.addChildNode(node)
        handle = node
    }

    func addResizeHandle(to panel: SCNNode) {
        let geometry = SCNPlane(width:CGFloat(ResizeArcGeometry.size),height:CGFloat(ResizeArcGeometry.size))
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.diffuse.contents=ResizeArcTexture.make()
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        panel.addChildNode(node)
        resizeHandle = node
    }
    func layoutWindowHandles() {
        handle?.position = SCNVector3(0, -Float(height/2) - 0.035/windowScale.y, 0.001)
        handle?.simdScale = SIMD3<Float>(1/windowScale.x, 1/windowScale.y, 1)
        resizeHandle?.position = SCNVector3(Float(width/2) + Float(ResizeArcGeometry.offset)/windowScale.x, -Float(height/2) - Float(ResizeArcGeometry.offset)/windowScale.y, 0.001)
        resizeHandle?.simdScale = SIMD3<Float>(1/windowScale.x, 1/windowScale.y, 1)
    }
    func saveWindowSize() {
        UserDefaults.standard.set(Double(windowScale.x), forKey: "windowUniform13")
        UserDefaults.standard.set(Double(windowScale.x), forKey: "windowWidth12")
        UserDefaults.standard.set(Double(windowScale.y), forKey: "windowHeight12")
    }
    func canvasLayout() -> (CGSize, CGRect) {
        let h = CGFloat(1200 * (Float(height) * windowScale.y) / (Float(width) * windowScale.x))
        let factor = min(1,1800/max(1200,h))
        let size = CGSize(width: 1200*factor, height: h*factor)
        return (size, AVMakeRect(aspectRatio: CGSize(width: 1200, height: 700), insideRect: CGRect(origin: .zero, size: size)))
    }
    func startResize(at world: SIMD3<Float>) {
        guard let panel else { return }
        resizing = true
        resizeInitial = windowScale
        resizeBasis = simd_float4x4(panel.simdWorldOrientation)
        resizeBasis.columns.3 = SIMD4<Float>(panel.simdWorldPosition, 1)
        resizeInverse = simd_inverse(resizeBasis)
        let local = resizeInverse * SIMD4<Float>(world, 1)
        resizeGrab = SIMD3<Float>(local.x,local.y,local.z)
        let corner = panel.simdWorldTransform * SIMD4<Float>(-Float(width/2),Float(height/2),0,1)
        resizeTopLeft = SIMD3<Float>(corner.x,corner.y,corner.z)
    }
    func updateResize(origin: SIMD3<Float>, direction: SIMD3<Float>) {
        guard resizing, let panel else { return }
        let o = resizeInverse * SIMD4<Float>(origin,1)
        let d = resizeInverse * SIMD4<Float>(direction,0)
        guard abs(d.z) > 0.00001 else { return }
        let t = -o.z/d.z
        guard t > 0.02 else { return }
        let local = o+d*t
        let delta = SIMD3<Float>(local.x,local.y,local.z) - resizeGrab
        let scale=InteractionMath.uniformScale(initial:Double(resizeInitial.x),width:Double(width),height:Double(height),dx:Double(delta.x),dy:Double(delta.y))
        windowScale = SIMD2<Float>(repeating:Float(scale))
        panel.simdScale = SIMD3<Float>(windowScale.x,windowScale.y,1)
        let offset = resizeBasis * SIMD4<Float>(Float(width)*windowScale.x/2,-Float(height)*windowScale.y/2,0,0)
        panel.simdWorldPosition = resizeTopLeft + SIMD3<Float>(offset.x,offset.y,offset.z)
        resizeCursor = origin + direction*t
        layoutWindowHandles()
        if CACurrentMediaTime()-lastResizePaint > 1.0/12.0 {
            lastResizePaint = CACurrentMediaTime()
            textureKey = ""
            refreshPanel()
        }
    }
    func displayPalmProgress(_ hand: HandPose, progress: Double) {
        externalOutput.showPalm(center:hand.palm,diameter:max(28,hand.palmSpan*0.46)/max(1,arView.bounds.width),progress:progress)
        for i in 0..<2 {
            let rect=AVMakeRect(aspectRatio:arView.bounds.size,insideRect:eyeImages[i].bounds)
            let center=CGPoint(x:rect.minX+hand.palm.x*rect.width,y:rect.minY+hand.palm.y*rect.height)
            let diameter=max(28,hand.palmSpan*0.46)/max(1,arView.bounds.width)*rect.width
            palmProgress[i].frame=CGRect(x:center.x-diameter/2,y:center.y-diameter/2,width:diameter,height:diameter)
            palmProgress[i].show(progress:progress)
        }
    }
    func closeQuickMenu() { quickMenu?.node.removeFromParentNode();quickMenu=nil }
    func showPalmMenu(_ hand: HandPose) {
        car.stop()
        let point=CGPoint(x:hand.palm.x*arView.bounds.width,y:hand.palm.y*arView.bounds.height)
        guard let (origin,direction)=ray(at:point),let camera=arView.pointOfView else { return }
        let left=CGPoint(x:point.x-hand.palmSpan*0.6,y:point.y)
        let right=CGPoint(x:point.x+hand.palmSpan*0.6,y:point.y)
        var size: Float=0.14
        if let (_,a)=ray(at:left),let (_,b)=ray(at:right) { size=min(0.18,max(0.10,simd_distance(a*0.45,b*0.45))) }
        clearHand()
        closeQuickMenu()
        let menu=PalmQuickMenu(width:size)
        let intended=simd_inverse(camera.simdWorldTransform)*SIMD4<Float>(origin+direction*0.45,1)
        guard let pose=game.room.freePanelPose(camera:camera.simdWorldTransform,width:size,height:size*0.9,distance:0.45,xHint:intended.x,yHint:intended.y+0.03) else { return }
        menu.node.simdWorldTransform=pose
        menu.node.simdWorldOrientation=camera.simdWorldOrientation
        arView.scene.rootNode.addChildNode(menu.node)
        quickMenu=menu
        if workspace.page != "game" { menuHidden=true;panel?.isHidden=true }
        setStatus("Мини-меню готово • выбирай лучом и щипком\nОно останется здесь, когда уберёшь ладонь")
    }
    func combinedWindowHit(at point: CGPoint) -> (SIMD3<Float>,String?)? {
        guard let (origin,direction)=ray(at:point) else { return nil }
        let main=panelHit(at:point),mini=quickMenu?.hit(origin:origin,direction:direction)
        let live=media.hit(origin:origin,direction:direction)
        var candidates:[(SIMD3<Float>,String?)]=[]
        if let main { candidates.append(main) }
        if let mini { candidates.append(mini) }
        if let live { candidates.append((live.0,live.1)) }
        guard let candidate=candidates.min(by:{simd_distance(origin,$0.0)<simd_distance(origin,$1.0)}),!game.room.isOccluded(origin:origin,target:candidate.0) else { return nil }
        return candidate
    }
    func quickAction(_ id: String) {
        closeQuickMenu()
        switch id {
        case "quickHome":workspace.activate("home");bringCloser()
        case "quickView":workspace.activate("settings");bringCloser()
        case "quickGame":leaveDriving();workspace.activate("game");showGamePalette()
        case "quickBring":bringCloser()
        case "quickHide":menuHidden=true;panel?.isHidden=true
        default:break
        }
    }

    func controls() -> [(String, CGRect, String)] {
        workspace.controls(eyeZoom: eyeZoom, separation: eyeSeparation, directTouch: directTouch, cursorSize: cursorRadii[cursorSizeIndex])
    }
    func refreshPanel() {
        guard let panel, let workspace else { return }
        let hover = hovered?.hasPrefix("web:") == true ? "web" : hovered
        let key = "\(workspace.revision)-\(hover ?? "")-\(accentIndex)-\(scaleIndex)-\(eyeZoom)-\(eyeSeparation)-\(directTouch)-\(cursorSizeIndex)-\(cursorColorIndex)-\(beamGain)-\(leftRayAngle)-\(rightRayAngle)-\(windowScale.x)-\(windowScale.y)"
        guard key != textureKey else { return }
        textureKey = key
        let content = workspace.render(hover: hover, accent: colors[accentIndex], eyeZoom: eyeZoom, separation: eyeSeparation, directTouch: directTouch, cursorSize: cursorRadii[cursorSizeIndex])
        let layout = canvasLayout()
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: layout.0, format: format).image { _ in
            Orbit.night.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero,size: layout.0),cornerRadius: 35).fill()
            content.draw(in: layout.1)
        }
        panel.geometry?.firstMaterial?.diffuse.contents = image
    }
}

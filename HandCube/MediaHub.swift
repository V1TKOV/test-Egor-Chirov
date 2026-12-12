import UIKit
import ARKit
import SceneKit
import WebKit
import AVFoundation
import simd

final class MediaHub {
    static let shared=MediaHub()
    private var services:[MediaKind:MediaService]=[:]
    private var panels:[MediaKind:SpatialMediaPanel]=[:]
    private weak var host:UIView?
    private weak var scene:SCNScene?
    private weak var room:RoomCollisionWorld?
    var requestPhone:((MediaKind)->Void)?
    private var audioFocus:MediaKind?
    private var viewer=SIMD3<Float>.zero
    var externalFrames:[ExternalMediaFrame]=[]
    var hasOpenPanels:Bool { !panels.isEmpty }
    func service(_ kind:MediaKind)->MediaService {
        if let existing=services[kind] { return existing }
        let service=MediaService(kind:kind)
        service.onPlaybackStarted={ [weak self] in self?.schedulePlaybackRefresh(kind) }
        service.onPhoneRequest={ [weak self] in self?.requestPhone?(kind) }
        service.onIssue={ [weak self] message in self?.panels[kind]?.notice(message) }
        services[kind]=service;return service
    }
    func attach(host:UIView,scene:SCNScene,room:RoomCollisionWorld) { self.host=host;self.scene=scene;self.room=room }
    func focus(_ kind:MediaKind,after:(()->Void)?=nil) {
        // Each service remains audible until explicitly paused/closed.
        // Opening a window must not stop background music.
        if audioFocus != kind {
            try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.moviePlayback,options:[.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            audioFocus=kind
        }
        service(kind).focus(true,completion:after)
    }
    @discardableResult func open(_ kind:MediaKind,camera:simd_float4x4)->Bool {
        guard let host,let scene,let room else { return false }
        let scale=panels[kind]?.scale ?? 1
        let offset:Float=panels.count>0 && panels[kind]==nil ? (kind == .youtube ? -0.42 : 0.42) : 0
        guard let transform=room.freePanelPose(camera:camera,width:0.72*scale,height:0.48*scale,distance:1.15,xHint:offset) else { return false }
        let service=self.service(kind);service.loadHomeIfNeeded()
        let panel:SpatialMediaPanel
        if let existing=panels[kind] { panel=existing }
        else {
            panel=SpatialMediaPanel(service:service)
            panels[kind]=panel;scene.rootNode.addChildNode(panel.node);host.addSubview(panel.surface)
            if let right=panel.rightVideo { host.addSubview(right.surface) }
        }
        panel.node.simdTransform=transform;panel.node.simdScale=SIMD3<Float>(repeating:panel.scale)
        focus(kind) { [weak self] in service.resumeIfWanted();self?.schedulePlaybackRefresh(kind) }
        return true
    }
    func restore(_ kind:MediaKind) {
        if let panel=panels[kind] { panel.surface.mount(panel.service.web);focus(kind) { [weak self] in panel.service.resumeIfWanted();self?.schedulePlaybackRefresh(kind) } }
    }
    func beginResize(_ kind:MediaKind,world:SIMD3<Float>) { panels[kind]?.beginResize(world:world) }
    func resize(_ kind:MediaKind,origin:SIMD3<Float>,direction:SIMD3<Float>)->SIMD3<Float>? { panels[kind]?.updateResize(origin:origin,direction:direction) }
    func close(_ kind:MediaKind) {
        service(kind).focus(false)
        if let panel=panels.removeValue(forKey:kind) { panel.node.removeFromParentNode();panel.surface.removeFromSuperview();panel.rightVideo?.close() }
        if panels.isEmpty { audioFocus=nil;try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation) }
    }
    func detach() { for kind in Array(panels.keys) { close(kind) };host=nil;scene=nil;requestPhone=nil }
    func pauseAll() { services.values.forEach{$0.pause();$0.focus(false)};audioFocus=nil }
    func releaseForGame() {
        pauseAll();resetWorld()
        services.values.forEach{$0.web.stopLoading();$0.web.removeFromSuperview()}
        services.removeAll();externalFrames=[]
    }
    func resetWorld() { for kind in Array(panels.keys) { close(kind) } }
    func hit(origin:SIMD3<Float>,direction:SIMD3<Float>)->(SIMD3<Float>,String)? {
        panels.values.compactMap{$0.hit(origin:origin,direction:direction)}.min(by:{simd_distance(origin,$0.0)<simd_distance(origin,$1.0)})
    }
    func localGrab(_ kind:MediaKind,world:SIMD3<Float>)->SIMD3<Float>? {
        guard let panel=panels[kind] else { return nil }
        let p=simd_inverse(panel.node.simdWorldTransform)*SIMD4<Float>(world,1)
        return SIMD3<Float>(p.x,p.y,p.z)
    }
    func drag(_ kind:MediaKind,target:SIMD3<Float>,grab:SIMD3<Float>,orientation:simd_quatf) {
        guard let panel=panels[kind] else { return }
        panel.node.simdWorldOrientation=orientation
        panel.node.simdWorldPosition=target-orientation.act(grab*panel.scale)
    }
    func hover(_ id:String?) {
        for panel in panels.values { panel.surface.showCursor(nil);panel.cursor=nil }
        guard let id else { return }
        let p=id.split(separator:":").map(String.init)
        if p.count==5,p[0]=="media",p[2]=="tap",let kind=MediaKind(rawValue:p[1]),let x=Double(p[3]),let y=Double(p[4]) {
            let point=CGPoint(x:CGFloat(x),y:CGFloat(y));panels[kind]?.cursor=point;panels[kind]?.surface.showCursor(point)
        }
    }
    func action(_ id:String) {
        let parts=id.split(separator:":").map(String.init)
        guard parts.count>=3,let kind=MediaKind(rawValue:parts[1]) else { return }
        let service=self.service(kind)
        switch parts[2] {
        case "close":close(kind)
        case "phone":requestPhone?(kind)
        case "back":service.web.goBack()
        case "home":service.web.load(URLRequest(url:kind.home))
        case "play":focus(kind) { service.toggle() }
        case "wall":
            snapToWall(kind)
        case "view":focus(kind) { service.showPlayer() }
        case "next":focus(kind) { service.skip(true) }
        case "previous":focus(kind) { service.skip(false) }
        case "up":service.scroll(false)
        case "down":service.scroll(true)
        case "minus":panels[kind]?.resize(-0.1)
        case "plus":panels[kind]?.resize(0.1)
        case "tap":
            if parts.count==5,let x=Double(parts[3]),let y=Double(parts[4]) { focus(kind) { service.click(x:x,y:y) } }
        default:break
        }
    }
    func presentPhone(_ kind:MediaKind,from owner:UIViewController,onExit:@escaping(Bool)->Void) {
        let service=self.service(kind);focus(kind)
        let phone=MediaPhoneController(service:service)
        let nav=UINavigationController(rootViewController:phone);nav.modalPresentationStyle = .fullScreen
        phone.onExit={ [weak self,weak nav] enter in
            service.web.requestMediaPlaybackState { state in
                service.wantsResume = state == .playing
                service.web.removeFromSuperview()
                nav?.dismiss(animated:true) {
                self?.restore(kind)
                if !enter,let self,self.panels[kind]==nil { service.focus(false) }
                onExit(enter)
                }
            }
        }
        owner.present(nav,animated:true)
    }
    private func snapToWall(_ kind:MediaKind) {
        guard let panel=panels[kind],let room else { return }
        let front=panel.node.simdWorldOrientation.act(SIMD3<Float>(0,0,1))
        guard let pose=room.wallPose(position:panel.node.simdWorldPosition,front:front,viewer:viewer,width:panel.width*panel.scale,height:panel.height*panel.scale) else {
            panel.service.report("Поднеси окно к отсканированной стене: не дальше 35 см.");return
        }
        panel.node.simdWorldPosition=SIMD3<Float>(pose.columns.3.x,pose.columns.3.y,pose.columns.3.z)
        panel.node.simdWorldOrientation=simd_quatf(pose);panel.lastMask=0;panel.service.report(nil)
    }
    private func schedulePlaybackRefresh(_ kind:MediaKind) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.12) { [weak self] in self?.refreshPlayback(kind) }
    }
    private func refreshPlayback(_ kind:MediaKind) {
        guard let panel=panels[kind] else { return }
        panel.service.preservePlayback { done in panel.surface.refreshPlaybackLayer(completion:done) }
    }
    func refreshPlaybackLayers() { Array(panels.keys).forEach{refreshPlayback($0)} }
    func render(arView:ARSCNView,eyes:[UIImageView],containers:[UIView],singleView:Bool,room:RoomCollisionWorld,tracking:Bool,otherOccludes:(SIMD3<Float>)->Bool) {
        externalFrames=[]
        guard let host,let camera=arView.pointOfView else { return }
        let origin=camera.simdWorldPosition;viewer=origin
        let ordered=panels.values.sorted{simd_distance(origin,$0.node.simdWorldPosition)>simd_distance(origin,$1.node.simdWorldPosition)}
        for panel in ordered {
            panel.surface.setInstances(singleView ? 1 : 2)
            panel.node.isHidden = !tracking
            guard tracking,panel.service.web.superview != nil else { panel.surface.mask([]);panel.rightVideo?.surface.mask([]);panel.lastMask=0;continue }
            let normal=panel.node.simdWorldOrientation.act(SIMD3<Float>(0,0,1))
            guard simd_dot(normal,origin-panel.node.simdWorldPosition)>0.03 else { panel.surface.mask([]);panel.rightVideo?.surface.mask([]);panel.lastMask=0;continue }
            let world=[panel.world(u:0,v:0),panel.world(u:1,v:0),panel.world(u:1,v:1),panel.world(u:0,v:1)]
            let projected=world.map{arView.projectPoint(SCNVector3($0.x,$0.y,$0.z))}
            guard projected.allSatisfy({$0.z>0 && $0.z<1}) else { panel.surface.mask([]);panel.rightVideo?.surface.mask([]);panel.lastMask=0;continue }
            let fit=AVMakeRect(aspectRatio:arView.bounds.size,insideRect:eyes[0].bounds)
            let quad=projected.map { p -> CGPoint in
                let local=CGPoint(x:fit.minX+CGFloat(p.x)/arView.bounds.width*fit.width,y:fit.minY+CGFloat(p.y)/arView.bounds.height*fit.height)
                return eyes[0].convert(local,to:host)
            }
            let left=eyes[0].convert(CGPoint.zero,to:host),right=eyes[1].convert(CGPoint.zero,to:host)
            panel.surface.frame=host.bounds
            let fits=eyes.map { $0.convert(AVMakeRect(aspectRatio:arView.bounds.size,insideRect:$0.bounds),to:host) }
            let visibleRects=(0..<(singleView ? 1 : 2)).map { i -> CGRect in
                let visible=fits[i].intersection(containers[i].convert(containers[i].bounds,to:host))
                return CGRect(x:(visible.minX-fits[i].minX)/fits[i].width,y:(visible.minY-fits[i].minY)/fits[i].height,width:visible.width/fits[i].width,height:visible.height/fits[i].height)
            }
            let common=singleView ? visibleRects[0] : visibleRects[0].intersection(visibleRects[1])
            let clipRect=CGRect(x:fits[0].minX+common.minX*fits[0].width,y:fits[0].minY+common.minY*fits[0].height,width:common.width*fits[0].width,height:common.height*fits[0].height)
            panel.surface.update(quad:quad,replicaOffset:CGPoint(x:right.x-left.x,y:right.y-left.y),clipRect:clipRect)
            host.bringSubviewToFront(panel.surface)
            let now=CACurrentMediaTime()
            if now-panel.lastMask>0.16 {
                panel.lastMask=now
                func visible(_ u:CGFloat,_ v:CGFloat)->Bool {
                    let target=panel.world(u:u,v:v)
                    if room.isOccluded(origin:origin,target:target,includeVirtual:true) || otherOccludes(target) { return false }
                    let direction=simd_normalize(target-origin),distance=simd_distance(origin,target)
                    return !panels.values.contains { other in
                        guard other !== panel,let hit=other.hit(origin:origin,direction:direction) else { return false }
                        return simd_distance(origin,hit.0)<distance-0.01
                    }
                }
                let probes=[visible(0,0),visible(1,0),visible(1,1),visible(0,1),visible(0.5,0.5)]
                var cells:[CGRect]=[]
                if probes.allSatisfy({$0}) { cells=[CGRect(x:0,y:0,width:1280,height:720)] }
                else if probes.contains(true) {
                    for y in 0..<6 { for x in 0..<10 {
                        if visible((CGFloat(x)+0.5)/10,(CGFloat(y)+0.5)/6) {
                            cells.append(CGRect(x:CGFloat(x)*128,y:CGFloat(y)*120,width:128,height:120))
                        }
                    } }
                }
                panel.maskRects=cells;panel.surface.mask(cells)
            }
            let frame=ExternalMediaFrame(kind:panel.service.kind,service:panel.service,quad:projected.map{CGPoint(x:CGFloat($0.x)/arView.bounds.width,y:CGFloat($0.y)/arView.bounds.height)},mask:panel.maskRects,cursor:panel.cursor)
            if let rightVideo=panel.rightVideo {
                let rightClip=fits[1].intersection(containers[1].convert(containers[1].bounds,to:host))
                rightVideo.update(frame,canvas:host.bounds,cameraRect:fits[1],time:now,clipRect:rightClip)
                host.bringSubviewToFront(rightVideo.surface)
            }
            externalFrames.append(frame)
        }
    }
}

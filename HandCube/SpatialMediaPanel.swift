import UIKit
import SceneKit
import simd

final class SpatialMediaPanel {
    let service:MediaService
    let node=SCNNode()
    let surface=LiveMediaSurface(frame:.zero)
    let rightVideo:ExternalMediaMirror?
    let width:Float=0.72,height:Float=0.48
    let webRect=CGRect(x:24,y:104,width:1152,height:648)
    private var handle:SCNNode!
    private var message:String?
    private let arc=SCNNode()
    private var resizeBasis=matrix_identity_float4x4
    private var resizeGrab=SIMD3<Float>.zero
    private var resizeScale:Float=1
    private var resizeCorner=SIMD3<Float>.zero
    private(set) var scale:Float=1
    var cursor:CGPoint?
    var lastMask:TimeInterval=0
    var maskRects=[CGRect(x:0,y:0,width:1280,height:720)]
    private var toolbar:[(String,CGRect,String)] {
        [("back",CGRect(x:16,y:16,width:56,height:66),"←"),
         ("home",CGRect(x:84,y:16,width:126,height:66),service.kind.title),
         ("view",CGRect(x:222,y:16,width:150,height:66),service.kind == .youtube ? (service.isExpanded ? "Вернуть сайт" : "На всё окно") : "Плеер"),
         ("phone",CGRect(x:384,y:16,width:160,height:66),"На телефоне"),
         ("play",CGRect(x:556,y:16,width:90,height:66),"▶ / Ⅱ"),
         (service.kind == .spotify ? "previous" : "up",CGRect(x:658,y:16,width:50,height:66),service.kind == .spotify ? "⏮" : "↑"),
         (service.kind == .spotify ? "next" : "down",CGRect(x:720,y:16,width:50,height:66),service.kind == .spotify ? "⏭" : "↓"),
         ("wall",CGRect(x:782,y:16,width:190,height:66),"К стене"),
         ("close",CGRect(x:984,y:16,width:200,height:66),"Закрыть")]

    }
    init(service:MediaService) {
        self.service=service
        rightVideo=nil
        if rightVideo != nil { surface.setInstances(1) }
        let plane=SCNPlane(width:CGFloat(width),height:CGFloat(height));plane.cornerRadius=0.012;plane.cornerSegmentCount=8
        let material=SCNMaterial();material.lightingModel = .constant;material.isDoubleSided=false
        plane.materials=[material];node.geometry=plane
        let bar=SCNPlane(width:0.2,height:0.014);bar.cornerRadius=0.007;bar.cornerSegmentCount=8
        let white=SCNMaterial();white.lightingModel = .constant;white.diffuse.contents=Orbit.mint;bar.materials=[white]
        handle=SCNNode(geometry:bar);handle.position=SCNVector3(0,-height/2-0.020,0);node.addChildNode(handle)
        surface.mount(service.web)
        let corner=SCNPlane(width:CGFloat(ResizeArcGeometry.size),height:CGFloat(ResizeArcGeometry.size))
        let ink=SCNMaterial();ink.lightingModel = .constant;ink.isDoubleSided=true
        ink.diffuse.contents=ResizeArcTexture.make()
        corner.materials=[ink];arc.geometry=corner;node.addChildNode(arc)
        layoutHandles();message=service.issue;redraw()
    }
    func notice(_ message:String?) { self.message=message;redraw() }
    private func redraw() {
        let format=UIGraphicsImageRendererFormat();format.scale=1
        let image=UIGraphicsImageRenderer(size:CGSize(width:1200,height:800),format:format).image { context in
            Orbit.night.setFill();context.fill(CGRect(x:0,y:0,width:1200,height:800))
            let icons=["back":"arrow.left","play":"playpause.fill","previous":"backward.end.fill","next":"forward.end.fill","up":"arrow.up","down":"arrow.down"]
            for (id,rect,label) in self.toolbar {
                let accent=self.service.kind == .youtube ? Orbit.rose : Orbit.mint
                Orbit.plate(rect,id=="play" ? accent : Orbit.panel,18)
                if let symbol=icons[id] {
                    Orbit.icon(symbol,CGRect(x:rect.midX-15,y:rect.midY-15,width:30,height:30),id=="play" ? Orbit.night : .white)
                } else {
                    let ink:UIColor=id=="home" ? accent : (id=="close" ? Orbit.rose : .white)
                    Orbit.label(label,rect.insetBy(dx:8,dy:0),24,ink)
                }
            }
            if let message=self.message {
                let style=NSMutableParagraphStyle();style.alignment = .center
                (String(message.prefix(180)) as NSString).draw(in:CGRect(x:24,y:756,width:1152,height:40),withAttributes:[.font:UIFont.systemFont(ofSize:18,weight:.medium),.foregroundColor:UIColor.systemOrange,.paragraphStyle:style])
            }
        }
        node.geometry?.firstMaterial?.diffuse.contents=image
    }
    func resize(_ delta:Float) { scale=min(2.2,max(0.55,scale+delta));node.simdScale=SIMD3<Float>(repeating:scale);layoutHandles() }
    private func layoutHandles() {
        handle.position=SCNVector3(0,-height/2-0.020/scale,0)
        handle.simdScale=SIMD3<Float>(repeating:1/scale)
        arc.position=SCNVector3(width/2+Float(ResizeArcGeometry.offset)/scale,-height/2-Float(ResizeArcGeometry.offset)/scale,0.001)
        arc.simdScale=SIMD3<Float>(repeating:1/scale);lastMask=0
    }
    func beginResize(world:SIMD3<Float>) {
        resizeBasis=simd_float4x4(node.simdWorldOrientation);resizeBasis.columns.3=SIMD4<Float>(node.simdWorldPosition,1)
        let p=simd_inverse(resizeBasis)*SIMD4<Float>(world,1)
        resizeGrab=SIMD3<Float>(p.x,p.y,p.z);resizeScale=scale
        let corner=node.simdWorldTransform*SIMD4<Float>(-width/2,height/2,0,1)
        resizeCorner=SIMD3<Float>(corner.x,corner.y,corner.z)
    }
    func updateResize(origin:SIMD3<Float>,direction:SIMD3<Float>)->SIMD3<Float>? {
        let inverse=simd_inverse(resizeBasis),o=inverse*SIMD4<Float>(origin,1),d=inverse*SIMD4<Float>(direction,0)
        guard abs(d.z)>0.00001 else { return nil };let t = -o.z/d.z;guard t>0.02 else { return nil }
        let p=o+d*t,dx=p.x-resizeGrab.x,dy=p.y-resizeGrab.y
        scale=min(2.2,max(0.55,Float(InteractionMath.uniformScale(initial:Double(resizeScale),width:Double(width),height:Double(height),dx:Double(dx),dy:Double(dy)))))
        node.simdScale=SIMD3<Float>(repeating:scale)
        node.simdWorldPosition=resizeCorner+node.simdWorldOrientation.act(SIMD3<Float>(width*scale/2,-height*scale/2,0))
        layoutHandles();return origin+direction*t
    }
    func world(u:CGFloat,v:CGFloat)->SIMD3<Float> {
        let x=webRect.minX+u*webRect.width,y=webRect.minY+v*webRect.height
        let p=node.simdWorldTransform*SIMD4<Float>((Float(x)/1200-0.5)*width,(0.5-Float(y)/800)*height,0,1)
        return SIMD3<Float>(p.x,p.y,p.z)
    }
    func hit(origin:SIMD3<Float>,direction:SIMD3<Float>)->(SIMD3<Float>,String)? {
        let inverse=simd_inverse(node.simdWorldTransform)
        let o=inverse*SIMD4<Float>(origin,1),d=inverse*SIMD4<Float>(direction,0)
        guard d.z < -0.00001 else { return nil }
        let t = -o.z/d.z;guard t>0.03 else { return nil }
        let p=o+d*t,prefix="media:\(service.kind.rawValue):"
        if ResizeArcGeometry.contains(dx:(p.x-width/2)*scale,dy:(-p.y-height/2)*scale) { return (origin+direction*t,prefix+"resize") }
        if abs(p.x)*scale<0.12 && abs(p.y+height/2+0.020/scale)*scale<0.022 { return (origin+direction*t,prefix+"drag") }
        guard abs(p.x)<width/2,abs(p.y)<height/2 else { return nil }
        let pixel=CGPoint(x:CGFloat(p.x/width+0.5)*1200,y:CGFloat(0.5-p.y/height)*800)
        if let button=toolbar.first(where:{$0.1.contains(pixel)}) { return (origin+direction*t,prefix+button.0) }
        if webRect.contains(pixel) {
            let x=Int((pixel.x-webRect.minX)/webRect.width*1280),y=Int((pixel.y-webRect.minY)/webRect.height*720)
            return (origin+direction*t,prefix+"tap:\(x):\(y)")
        }
        return (origin+direction*t,prefix+"none")
    }
}

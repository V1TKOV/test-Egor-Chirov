import ARKit
import CoreImage
import CryptoKit
import Network
import SceneKit
import Metal
import UIKit

final class Desk {
    private let device=MTLCreateSystemDefaultDevice()
    let screen=SCNNode()
    let handles=DeskHandles()
    var linked:Bool { connection != nil || scanning }
    private var focused=true
    private var clickTime:TimeInterval=0
    private var lastPicture:TimeInterval=0
    private var decoding=false
    func focus(_ value:Bool) {
        focused=value;nextClick=nil;handles.end()
        if !value { scanning=false }
        handles.layout(plane,visible:value && !preview)
        for view in previews { view.isHidden=true }
    }
    func resize(_ requested:CGFloat) {
        let width=max(0.30,min(2.40,requested))
        plane.height*=width/plane.width;plane.width=width
        handles.layout(plane,visible:focused && !preview)
    }
    let plane=SCNPlane(width:0.9,height:0.51)
    let previews=[UIImageView(),UIImageView()]
    private(set) var preview=false
    private var darkFrames=0
    private var noPicture=false
    private var latest:UIImage?
    private let decoder=DispatchQueue(label:"studio.pc.jpeg",qos:.userInitiated)
    private var connection:NWConnection?
    private var key:SymmetricKey?
    private var nextClick:SIMD2<Float>?
    private var scanning=false,busy=false,canClick=false,control=false
    private var revision=UUID()
    private var lastScan:Double=0,deadline:Double=0
    private let queue=DispatchQueue(label:"studio.qr",qos:.userInitiated)
    private lazy var detector=CIDetector(ofType:CIDetectorTypeQRCode,context:nil,options:[CIDetectorAccuracy:CIDetectorAccuracyHigh])
    var changed:((String)->Void)?
    var message="Наведи камеру на QR-код HandPanel на ПК" { didSet { changed?(message) } }
    var enabled:Bool { control }
    init() {
        let m=SCNMaterial();m.lightingModel = .constant
        m.isDoubleSided=true
        m.diffuse.mipFilter = .none
        for v in previews {
            v.isHidden=true;v.contentMode = .scaleAspectFit;v.isUserInteractionEnabled=false
        }
        plane.materials=[m];screen.geometry=plane;screen.isHidden=true
        screen.addChildNode(handles.bar);screen.addChildNode(handles.corner)
        handles.layout(plane,visible:true)
    }
    deinit { connection?.cancel() }
    func stop() {
        handles.end();decoding=false;lastPicture=0
        revision=UUID();scanning=false;control=false;canClick=false;nextClick=nil
        connection?.cancel();connection=nil;key=nil
        screen.isHidden=true;plane.firstMaterial?.diffuse.contents=nil
        preview=false;latest=nil;darkFrames=0;noPicture=false
        for v in previews { v.image=nil;v.isHidden=true }
    }
    func start() {
        stop();focus(true);scanning=true;message="Наведи камеру на QR-код HandPanel на ПК"
    }
    func place(_ camera:simd_float4x4) {
        var m=camera;m.columns.3=camera*SIMD4<Float>(0,0,-1.25,1);screen.simdWorldTransform=m
    }
    func toggle() {
        guard !preview,!noPicture else { return }
        guard canClick else { message="Только просмотр · на ПК нужен флаг --control";return }
        control.toggle();nextClick=nil
        message=control ? "Щипок по экрану — левый клик" : "Только просмотр"
    }
    func hit(_ o:SIMD3<Float>,_ d:SIMD3<Float>)->(SIMD3<Float>,SIMD2<Float>)? {
        guard !screen.isHidden,!noPicture,!preview else { return nil }
        let p=screen.simdConvertPosition(o,from:nil),v=screen.simdConvertVector(d,from:nil)
        guard v.z < -0.001,p.z>0 else { return nil }
        let local=p-v*(p.z/v.z)
        let uv=SIMD2<Float>(0.5+local.x/Float(plane.width),0.5-local.y/Float(plane.height))
        guard uv.x>=0,uv.x<=1,uv.y>=0,uv.y<=1 else { return nil }
        return (screen.simdConvertPosition(local,to:nil),uv)
    }
    func click(_ uv:SIMD2<Float>) {
        guard focused,control,!preview,!noPicture,!handles.active,
              CACurrentMediaTime()-lastPicture<0.6 else { return }
        nextClick=uv;clickTime=CACurrentMediaTime()
    }
    func cancelInput() { handles.end();nextClick=nil }
    func tick(_ frame:ARFrame) {
        if connection != nil,CACurrentMediaTime()>deadline { fail();return }
        guard scanning,!busy,frame.timestamp-lastScan>0.45 else { return }
        busy=true;lastScan=frame.timestamp
        let image=CIImage(cvPixelBuffer:frame.capturedImage),token=revision
        queue.async { [weak self] in
            let code=(self?.detector?.features(in:image).first as? CIQRCodeFeature)?.messageString
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy=false
                if let code,self.revision==token,self.scanning { self.connect(code) }
            }
        }
    }
    private func connect(_ code:String) {
        let f=code.components(separatedBy:"|")
        guard f.count==4,f[0]=="hpdesk1",let address=IPv4Address(f[1]),
              let port=UInt16(f[2]),port>1024,f[3].utf8.count==64 else { return }
        let ip=Array(address.rawValue)
        guard ip[0]==10 || (ip[0]==192 && ip[1]==168) || (ip[0]==172 && (16...31).contains(ip[1])) else { return }
        var bytes=Data()
        let hex=Array(f[3].utf8)
        for i in stride(from:0,to:64,by:2) {
            guard let b=UInt8(String(decoding:hex[i...i+1],as:UTF8.self),radix:16) else { return }
            bytes.append(b)
        }
        scanning=false;key=SymmetricKey(data:bytes)
        let tcp=NWProtocolTCP.Options();tcp.noDelay=true
        let config=NWParameters(tls:nil,tcp:tcp);config.requiredInterfaceType = .wifi
        let c=NWConnection(host:.ipv4(address),port:NWEndpoint.Port(rawValue:port)!,using:config)
        connection=c;deadline=CACurrentMediaTime()+18;message="Подключение по Wi-Fi…"
        c.stateUpdateHandler={ [weak self,weak c] state in
            guard let self,let c,self.connection===c else { return }
            switch state {
            case .ready:self.request()
            case .failed:self.fail()
            default:break
            }
        }
        c.start(queue:.main)
    }
    private func fail() { stop();message="Связь потеряна · проверь Wi-Fi и повтори сканирование" }
    private func receive(_ count:Int,_ done:@escaping (Desk,Data)->Void) {
        guard let c=connection else { return }
        c.receive(minimumIncompleteLength:count,maximumLength:count) { [weak self,weak c] data,_,_,_ in
            guard let self,let c,self.connection===c else { return }
            guard let data,data.count==count else { self.fail();return }
            done(self,data)
        }
    }
    func togglePreview() {
        guard latest != nil else { return }
        preview.toggle();handles.end();handles.layout(plane,visible:focused && !preview)
        control=false;nextClick=nil
        screen.isHidden=preview
        for v in previews { v.isHidden = !preview;v.image=preview ? latest : nil }
        status()
    }
    private func status() {
        if noPicture { message="ПК присылает чёрные кадры · проверь захват на ПК" }
        else if preview { message="Прямой просмотр · клики выключены" }
        else if let latest {
            let mode=control ? "Клики включены" : (canClick ? "Клики выключены" : "Только просмотр")
            message="\(Int(latest.size.width)) × \(Int(latest.size.height)) · "+mode
        }
    }
    func display(_ frame:DeskFrame) {
        let first=latest==nil,previous=noPicture
        darkFrames=frame.black ? darkFrames+1 : 0
        noPicture=darkFrames>=4
        canClick=frame.allowsClicks
        if noPicture || !canClick { control=false;nextClick=nil }
        let image=UIImage(cgImage:frame.pixels,scale:1,orientation:.up)
        latest=image;lastPicture=CACurrentMediaTime()
        SCNTransaction.begin()
        SCNTransaction.disableActions=true
        let height=plane.width*image.size.height/image.size.width
        if abs(plane.height-height)>0.00001 { plane.height=height;handles.layout(plane,visible:focused && !preview) }
        if let device,let texture=frame.texture(on:device) {
            plane.firstMaterial?.diffuse.contents=texture
        } else {
            plane.firstMaterial?.diffuse.contents=image
        }
        screen.isHidden=preview
        SCNTransaction.commit()
        if preview { for v in previews { v.image=image } }
        if first || previous != noPicture { status() }
    }
    private func request() {
        receive(16) { desk,challenge in
            guard let key=desk.key,let c=desk.connection else { return }
            if !desk.focused || CACurrentMediaTime()-desk.clickTime>0.35 { desk.nextClick=nil }
            let xy=desk.nextClick ?? SIMD2<Float>(repeating:-1);desk.nextClick=nil
            let raw=[xy.x.bitPattern.bigEndian,xy.y.bitPattern.bigEndian].withUnsafeBytes{Data($0)}
            guard let packet=try? AES.GCM.seal(raw,using:key,authenticating:challenge).combined else { desk.fail();return }
            c.send(content:packet,completion:.idempotent)
            desk.receive(4) { desk,header in
                let length=header.reduce(0){$0*256+Int($1)}
                guard length>29,length<=3000000 else { desk.fail();return }
                desk.receive(length) { desk,body in
                    // Overlap one transfer with the JPEG decoder. Drop superseded frames
                    // instead of letting old images wait behind a slow GPU upload.
                    desk.request()
                    guard !desk.decoding else { return }
                    desk.decoding=true
                    let token=desk.revision
                    let aad=challenge+packet.prefix(12)
                    desk.decoder.async { [weak desk] in
                        let frame:DeskFrame?=autoreleasepool {
                            guard let box=try? AES.GCM.SealedBox(combined:body),
                                  let data=try? AES.GCM.open(box,using:key,authenticating:aad) else { return nil }
                            return DeskFrame(data)
                        }
                        DispatchQueue.main.async { [weak desk] in
                            guard let desk,desk.revision==token,desk.connection != nil else { return }
                            guard let frame else {
                                desk.stop();desk.message="Ошибка расшифровки или чтения JPEG";return
                            }
                            desk.decoding=false;desk.deadline=CACurrentMediaTime()+15
                            desk.display(frame)
                        }
                    }
                }
            }
        }
    }
}

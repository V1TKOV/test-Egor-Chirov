import UIKit
import QuartzCore
import WebKit

// Public Core Animation replication of one LIVE WebKit layer tree. Video is not
// captured into UIImage or copied through WKWebView.takeSnapshot.
final class LiveMediaSurface:UIView {
    override class var layerClass:AnyClass { CAReplicatorLayer.self }
    private let clip=UIView()
    private let plane=UIView()
    private let cursor=CAShapeLayer()
    private let visibility=CAShapeLayer()
    private var refreshing=false
    let viewport=CGSize(width:1280,height:720)
    override init(frame:CGRect) {
        super.init(frame:frame);isUserInteractionEnabled=false;backgroundColor = .clear;clipsToBounds=true
        addSubview(clip);clip.clipsToBounds=true;clip.addSubview(plane);plane.layer.anchorPoint = .zero;plane.layer.position = .zero
        plane.bounds=CGRect(origin:.zero,size:viewport);plane.backgroundColor = .black
        plane.layer.mask=visibility
        (layer as! CAReplicatorLayer).instanceCount=2
    }
    required init?(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
    func setInstances(_ count:Int) { (layer as! CAReplicatorLayer).instanceCount=count }
    func showCursor(_ point:CGPoint?) {
        CATransaction.begin();CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let point else { cursor.isHidden=true;return }
        cursor.isHidden=false;cursor.zPosition=1000
        cursor.fillColor=UIColor.white.cgColor;cursor.strokeColor=Orbit.mint.cgColor;cursor.lineWidth=3
        cursor.path=UIBezierPath(ovalIn:CGRect(x:point.x-8,y:point.y-8,width:16,height:16)).cgPath
    }
    func mount(_ web:WKWebView) {
        web.removeFromSuperview();web.translatesAutoresizingMaskIntoConstraints=true
        web.frame=CGRect(origin:.zero,size:viewport);web.autoresizingMask=[];web.isUserInteractionEnabled=false
        plane.addSubview(web);plane.layer.addSublayer(cursor);cursor.isHidden=true
    }
    func refreshPlaybackLayer(completion:(()->Void)?=nil) {
        guard !refreshing,UIApplication.shared.applicationState == .active,let web=plane.subviews.compactMap({$0 as? WKWebView}).first else { return }
        refreshing=true
        let replica=layer as! CAReplicatorLayer,count=replica.instanceCount
        CATransaction.begin();CATransaction.setDisableActions(true)
        replica.instanceCount=0
        web.removeFromSuperview();plane.insertSubview(web,at:0)
        web.frame=CGRect(origin:.zero,size:CGSize(width:viewport.width,height:viewport.height+1))
        web.setNeedsLayout();web.layoutIfNeeded()
        CATransaction.commit()
        DispatchQueue.main.async { [weak self,weak web] in
            guard let self else { return }
            self.refreshing=false
            CATransaction.begin();CATransaction.setDisableActions(true)
            if let web,web.superview === self.plane {
                web.frame=CGRect(origin:.zero,size:self.viewport)
                web.setNeedsLayout();web.layoutIfNeeded()
            }
            (self.layer as! CAReplicatorLayer).instanceCount=count
            CATransaction.commit();completion?()
        }
    }
    func update(quad:[CGPoint],replicaOffset:CGPoint,clipRect:CGRect) {
        guard !clipRect.isEmpty,let mapping=MediaProjection.transform(quad.map{.init(x:Double($0.x-clipRect.minX),y:Double($0.y-clipRect.minY))}) else { isHidden=true;return }
        CATransaction.begin();CATransaction.setDisableActions(true)
        clip.frame=clipRect
        var m=CATransform3DIdentity
        m.m11=CGFloat(mapping.a)/viewport.width;m.m21=CGFloat(mapping.b)/viewport.height;m.m41=CGFloat(mapping.c)
        m.m12=CGFloat(mapping.d)/viewport.width;m.m22=CGFloat(mapping.e)/viewport.height;m.m42=CGFloat(mapping.f)
        m.m14=CGFloat(mapping.g)/viewport.width;m.m24=CGFloat(mapping.h)/viewport.height
        plane.layer.transform=m
        (layer as! CAReplicatorLayer).instanceTransform=CATransform3DMakeTranslation(replicaOffset.x,replicaOffset.y,0)
        isHidden=false;CATransaction.commit()
    }
    func mask(_ visible:[CGRect]) {
        let path=UIBezierPath()
        visible.forEach{path.append(UIBezierPath(rect:$0))}
        CATransaction.begin();CATransaction.setDisableActions(true)
        visibility.frame=CGRect(origin:.zero,size:viewport);visibility.path=path.cgPath
        CATransaction.commit()
    }
}

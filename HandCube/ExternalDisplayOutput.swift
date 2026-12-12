import UIKit
import AVFoundation

private final class SpectatorViewController:UIViewController {
    let imageView:UIImageView
    var onLayout:(()->Void)?
    init(imageView:UIImageView) { self.imageView=imageView;super.init(nibName:nil,bundle:nil) }
    required init?(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var prefersStatusBarHidden:Bool { true }
    override var supportedInterfaceOrientations:UIInterfaceOrientationMask { .landscape }
    override var preferredInterfaceOrientationForPresentation:UIInterfaceOrientation { .landscapeRight }
    override func loadView() {
        view=UIView(frame:.zero);view.backgroundColor = .black
        imageView.removeFromSuperview();imageView.translatesAutoresizingMaskIntoConstraints=false
        view.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo:view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            imageView.topAnchor.constraint(equalTo:view.topAnchor),
            imageView.bottomAnchor.constraint(equalTo:view.bottomAnchor)
        ])
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews();onLayout?() }
}

// Full external-window canvas, independent of the headset's two image frames.
final class ExternalDisplayOutput {
    private var mediaFrames:[ExternalMediaFrame]=[]
    private var mirrors:[MediaKind:ExternalMediaMirror]=[:]
    private var observers:[NSObjectProtocol]=[]
    private var window:UIWindow?
    private var controller:SpectatorViewController?
    private let imageView=UIImageView()
    private let skeleton=HandSkeletonView(frame:.zero)
    private let palm=PalmProgressView(frame:.zero)
    private var skeletons:[HandSkeletonSample]=[]
    private var skeletonTime:TimeInterval=0
    private var palmState:(CGPoint,CGFloat,Double,TimeInterval)?
    private var cameraSize=CGSize(width:1,height:1)
    private var lastDiscovery:TimeInterval=0
    init() {
        for name in [UIScreen.didConnectNotification,UIScreen.didDisconnectNotification,UIScreen.modeDidChangeNotification,UIScene.didActivateNotification,UIApplication.didBecomeActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in self?.attach() })
        }
        imageView.contentMode = .scaleAspectFit;imageView.backgroundColor = .black
        imageView.addSubview(skeleton);imageView.addSubview(palm)
        attach()
    }
    deinit { observers.forEach{NotificationCenter.default.removeObserver($0)} }
    private func clearMirrors() { mirrors.values.forEach{$0.close()};mirrors.removeAll() }
    func setMediaFrames(_ frames:[ExternalMediaFrame]) { mediaFrames=frames }
    private func attach() {
        guard let screen=UIScreen.screens.first(where:{$0 !== UIScreen.main}) else {
            clearMirrors();window?.isHidden=true;window=nil;controller=nil;imageView.removeFromSuperview();return
        }
        let targetScene=UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene}).first(where:{$0.screen === screen && $0.session.role == .windowExternalDisplayNonInteractive})
        if let current=window,current.screen === screen {
            if let targetScene {
                if current.windowScene === targetScene { synchronizeGeometry(force:true);return }
            } else { synchronizeGeometry(force:true);return }
        }
        clearMirrors();window?.isHidden=true
        let controller=SpectatorViewController(imageView:imageView)
        controller.onLayout={ [weak self] in self?.layoutOverlays() }
        let external:UIWindow
        if let scene=targetScene { external=UIWindow(windowScene:scene) }
        else {
            // Assign the display BEFORE calculating any frame or loading the root view.
            external=UIWindow(frame:.zero);external.screen=screen
        }
        screen.overscanCompensation = .none
        external.rootViewController=controller
        window=external;self.controller=controller
        synchronizeGeometry(force:true)
        external.isHidden=false
        synchronizeGeometry(force:true)
    }
    private func synchronizeGeometry(force:Bool=false) {
        guard let window,let controller else { return }
        let size=window.windowScene?.coordinateSpace.bounds.size ?? window.screen.coordinateSpace.bounds.size
        guard size.width>0,size.height>0 else { return }
        let rect=CGRect(origin:.zero,size:size)
        let changed=window.frame != rect || window.bounds != rect || controller.view.frame != rect || controller.view.bounds != rect
        guard force || changed else { return }
        // Do not retain the phone-sized root view/offset from the initial AirPlay negotiation.
        window.frame=rect;window.bounds=rect
        controller.view.transform = .identity
        controller.view.frame=rect;controller.view.bounds=rect
        controller.view.setNeedsLayout();controller.view.layoutIfNeeded()
        layoutOverlays()
    }
    private func layoutOverlays() {
        skeleton.frame=imageView.bounds
        let now=CACurrentMediaTime()
        skeleton.show(now-skeletonTime<0.22 ? skeletons : [],cameraSize:cameraSize,time:now)
        let active=Set(mediaFrames.map{$0.kind})
        for kind in Array(mirrors.keys) where !active.contains(kind) { mirrors.removeValue(forKey:kind)?.close() }
        let cameraRect=AVMakeRect(aspectRatio:cameraSize,insideRect:imageView.bounds)
        for frame in mediaFrames {
            let mirror:ExternalMediaMirror
            if let existing=mirrors[frame.kind] { mirror=existing }
            else { mirror=ExternalMediaMirror(kind:frame.kind);mirrors[frame.kind]=mirror;imageView.addSubview(mirror.surface) }
            mirror.update(frame,canvas:imageView.bounds,cameraRect:cameraRect,time:now)
            imageView.bringSubviewToFront(mirror.surface)
        }
        imageView.bringSubviewToFront(skeleton);imageView.bringSubviewToFront(palm)
        if let (center,diameter,progress,time)=palmState,now-time<0.2 {
            let rect=AVMakeRect(aspectRatio:cameraSize,insideRect:imageView.bounds)
            let size=diameter*rect.width
            palm.frame=CGRect(x:rect.minX+center.x*rect.width-size/2,y:rect.minY+center.y*rect.height-size/2,width:size,height:size)
            palm.show(progress:progress)
        } else { palm.isHidden=true }
    }
    func setSkeletons(_ value:[HandSkeletonSample]) { skeletons=value;skeletonTime=CACurrentMediaTime() }
    func showPalm(center:CGPoint,diameter:CGFloat,progress:Double) { palmState=(center,diameter,progress,CACurrentMediaTime()) }
    func clearHands() { skeletons=[];skeleton.clear();palmState=nil;palm.isHidden=true }
    func publish(_ image:UIImage,cameraSize:CGSize) {
        let now=CACurrentMediaTime()
        // Also detect routes whose connect notification arrives before their final geometry.
        if now-lastDiscovery>1 { lastDiscovery=now;attach() }
        guard window != nil else { return }
        self.cameraSize=cameraSize;imageView.image=image
        synchronizeGeometry();layoutOverlays()
    }
}

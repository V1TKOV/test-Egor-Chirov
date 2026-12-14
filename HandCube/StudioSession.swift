import UIKit
import ARKit
import SceneKit
import Vision
import AVFoundation
import simd

final class CameraDisplayTarget:NSObject {
    weak var owner:StudioSession?
    @objc func fire(_ link:CADisplayLink) { owner?.displayFrame() }
}

struct HandPose {
    let pointing:Bool
    let skeleton:[CGPoint?]
    let spatial: SpatialHandSample?
    let origin: CGPoint
    let palm: CGPoint
    let axis: CGVector
    let palmSpan: CGFloat
    let pinchRatio: CGFloat
    let timestamp: TimeInterval
    let palmSide: Double
    var identity: Int
    let canPinch: Bool
    let indexTip: CGPoint
}

// All SceneKit, anchor and interaction mutations are made on the main queue.
final class StudioSession: UIViewController, ARSCNViewDelegate, ARSessionDelegate {
    var singleView=false
    let workshop=Workshop()
    let desk=Desk()
    let liveMask=DepthMask()
    var pendingRoute:StudioRoute?
    var worldNode:SCNNode?
    var landscape:Landscape?
    let reveal=RoomReveal()
    var wasRevealed=false
    let realViews=[UIImageView(),UIImageView()]
    let revealLabels=[UILabel(),UILabel()]
    let toolbar=UIStackView()
    let notice=UILabel()
    var recovery:UITapGestureRecognizer?
    var cleanFrame=false
    var hiddenBeforeCapture=false
    var remoteDriving = false
    var carParkingBrake = false
    var helicopter: HelicopterGame!
    let helicopterRemote = HelicopterRemote()
    let helicopterHUD = [UILabel(), UILabel()]
    override var canBecomeFirstResponder: Bool { true }
    @objc func switchDisplayMode() {
        pauseFlight()
        clearHand()
        singleView.toggle()
        eyeContainers[1].isHidden=singleView
        updateDisplayControls()
        setNeedsUpdateOfSupportedInterfaceOrientations()
        view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations:singleView ? .portrait : .landscapeRight),errorHandler:{ _ in })
        view.setNeedsLayout()
    }
    var nightVision=false
    let nightBackdrop=SCNNode()
    let liveDepth=LiveDepthView()
    let depthLabels=[UILabel(),UILabel()]
    func setNightVision(_ enabled:Bool) {
        if enabled && worldNode != nil { selectLandscape(nil) }
        if nightBackdrop.geometry==nil {
            let plane=SCNPlane(width:100,height:100),ink=SCNMaterial()
            ink.lightingModel = .constant;ink.diffuse.contents=UIColor.black
            ink.readsFromDepthBuffer=false;ink.writesToDepthBuffer=false;plane.materials=[ink]
            nightBackdrop.geometry=plane;nightBackdrop.position=SCNVector3(0,0,-25)
            nightBackdrop.renderingOrder = -2000
        }
        nightBackdrop.isHidden = !enabled
        nightVision=enabled;workspace.nightVision=enabled;game.room.nightMode=enabled;refreshOcclusion()
        textureKey="";refreshPanel()
    }
    let media=MediaHub.shared
    var mediaDragging:MediaKind?
    var mediaResizing:MediaKind?
    var mediaResizePoint:SIMD3<Float>?
    var mediaGrab=SIMD3<Float>.zero
    let arView = ARSCNView()
    let eyeCover = UIView()
    let eyeContainers = [UIView(), UIView()]
    let externalOutput=ExternalDisplayOutput()
    var driving=false
    var car:CarGame!
    let ambientViews=[AmbientEdgeView(frame:.zero),AmbientEdgeView(frame:.zero)]
    let eyeImages = [UIImageView(), UIImageView()]
    var eyeZoom: CGFloat = 1
    var eyeSeparation: CGFloat = 0
    var dragging = false
    var resizing = false
    var resizeHandle: SCNNode?
    var windowScale = SIMD2<Float>(1, 1)
    var resizeInverse = matrix_identity_float4x4
    var resizeBasis = matrix_identity_float4x4
    var resizeGrab = SIMD3<Float>(repeating: 0)
    var resizeInitial = SIMD2<Float>(1, 1)
    var resizeTopLeft = SIMD3<Float>(repeating: 0)
    var resizeCursor: SIMD3<Float>?
    var lastResizePaint: TimeInterval = 0
    var backTap = BackHandTapGate()
    var handRoles = HandRoleTracker()
    var hostIdentity: Int?
    var pointerIdentity: Int?
    let skeletonViews = [HandSkeletonView(frame:.zero),HandSkeletonView(frame:.zero)]
    let palmProgress = [PalmProgressView(frame:.zero),PalmProgressView(frame:.zero)]
    var quickMenu: PalmQuickMenu?

    var leftRayAngle: Double = 55
    var rightRayAngle: Double = -55
    var dragDistance: Float = 1
    var dragLocalGrab = SIMD3<Float>(repeating: 0)
    var handle: SCNNode?
    let visionQueue = DispatchQueue(label: "handpanel.vision", qos: .userInitiated)
    let visionGate = DispatchSemaphore(value: 1)
    let request = VNDetectHumanHandPoseRequest()
    let footRequest=VNDetectHumanBodyPoseRequest()
    var footGame:FootInteraction!
    var timer:CADisplayLink?
    let displayTarget=CameraDisplayTarget()
    var deletingObjects=false
    var previousPage="home"
    var palettePinch=PinchState()
    var paletteRole:Int?
    var paletteArmed=false
    var paletteAim:CGPoint?
    var anchor: ARAnchor?
    var panel: SCNNode?
    let beam = SCNNode(geometry: SCNCylinder(radius: 0.0010, height: 1))
    let dot = SCNNode(geometry: SCNSphere(radius: 0.005))
    var pinching = false
    var pinchArmed = false
    var lastHandTime = CACurrentMediaTime()
    var lastActivation: TimeInterval = 0
    var aim: CGPoint?
    var workspace: Workspace!
    let directTouch = false
    var beamGain: CGFloat = 2.4
    var beamSource: CGPoint?
    var defense:RoomDefense!
    var defenseHUD=[UILabel(),UILabel()]
    var game: CubeGame!
    var drawing:SpatialDrawing!
    let inkColors:[UIColor]=[.systemCyan,.systemPink,.systemYellow,.systemGreen,.white,.systemPurple]
    var handGame: HandCubeInteraction!
    var menuHidden = false
    var cursorSizeIndex = 0
    var cursorColorIndex = 0
    let cursorRadii: [CGFloat] = [0.005, 0.008, 0.0035]
    let cursorColors: [UIColor] = [.white, .systemCyan, .systemPink]
    var hovered: String?
    let selectionFeedback = UISelectionFeedbackGenerator()
    let actionFeedback = UIImpactFeedbackGenerator(style: .light)
    var deleteAllArmed = false
    var accentIndex = 0
    var scaleIndex = 0
    var textureKey = ""
    var running = false
    var frameCounter = 0
    var lastVisionTime:TimeInterval=0
    var normalTracking = false
    var awaitingAnchor = false
    var sessionMessage: String?
    let width: CGFloat = 0.48
    let height: CGFloat = 0.28
    let scales: [Float] = [1, 1.25, 0.8]
    let colors: [UIColor] = [Orbit.mint, Orbit.lilac, Orbit.peach]

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { singleView ? .portrait : .landscapeRight }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { singleView ? .portrait : .landscapeRight }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        arView.scene = SCNScene()
        arView.delegate = self
        arView.session.delegate = self
        arView.automaticallyUpdatesLighting = false
        arView.contentScaleFactor=min(1.5,UIScreen.main.scale)
        arView.preferredFramesPerSecond = 30
        arView.antialiasingMode = .none
        view.addSubview(arView)
        selectionFeedback.prepare()
        actionFeedback.prepare()
        workspace = Workspace()
        game = CubeGame(scene: arView.scene)
        drawing=SpatialDrawing(scene:arView.scene)
        drawing.onChange={ [weak self] in
            guard let self else { return }
            self.workspace.drawingInfo=self.drawing.status;self.workspace.invalidate()
        }
        defense=RoomDefense(scene:arView.scene,room:game.room)
        defense.onFinish={ [weak self] result in
            guard let self else { return }
            self.workspace.defenseInfo=result;self.menuHidden=false;self.bringCloser();self.textureKey="";self.refreshPanel()
        }
        handGame = HandCubeInteraction(scene:arView.scene,game:game)
        footGame=FootInteraction(scene:arView.scene,game:game)
        car=CarGame(scene:arView.scene,room:game.room)
        helicopter=HelicopterGame(scene:arView.scene,room:game.room)
        helicopterRemote.onDisconnect = { [weak self] in self?.helicopter.pause(); self?.car.pause() }
        helicopterRemote.onCommand = { [weak self] command in
            guard let self, self.normalTracking, self.menuHidden, self.quickMenu == nil else { return }
            if self.remoteDriving, self.workspace.page == "drive" {
                switch command {
                case .land: self.carParkingBrake.toggle(); self.helicopterRemote.pause(); self.car.stop()
                case .reset: self.helicopterRemote.pause(); self.car.recall()
                }
                return
            }
            guard self.workspace.page == "helicopter" else { return }
            switch command {
            case .land: self.helicopter.land()
            case .reset: self.helicopterRemote.pause(); self.helicopter.recall()
            }
        }
        game.onChange = { [weak self] in
            guard let self else { return }
            self.workspace.gameInfo = self.game.status
            self.workspace.objectCount=self.game.objectCount
            self.textureKey = ""
            self.refreshPanel()
        }
        let savedGain = UserDefaults.standard.double(forKey: "beamGain09")
        if savedGain >= 1.2 && savedGain <= 8 { beamGain = CGFloat(savedGain) }
        workspace.beamGain = beamGain
        leftRayAngle = UserDefaults.standard.object(forKey:"leftRayAngle14") as? Double ?? 55
        rightRayAngle = UserDefaults.standard.object(forKey:"rightRayAngle14") as? Double ?? -55
        leftRayAngle = min(150,max(-150,leftRayAngle))
        rightRayAngle = min(150,max(-150,rightRayAngle))
        workspace.leftRayAngle = leftRayAngle
        workspace.rightRayAngle = rightRayAngle
        let sx = Float(UserDefaults.standard.double(forKey: "windowWidth12"))
        let sy = Float(UserDefaults.standard.double(forKey: "windowHeight12"))
        let savedUniform = Float(UserDefaults.standard.double(forKey:"windowUniform13"))
        let inherited = sqrt((sx >= 0.55 && sx <= 3 ? sx : 1)*(sy >= 0.55 && sy <= 3 ? sy : 1))
        let uniform = savedUniform >= 0.55 && savedUniform <= 3 ? savedUniform : inherited
        windowScale = SIMD2<Float>(repeating:uniform)
        arView.scene.rootNode.addChildNode(desk.screen)
        desk.changed={ [weak self] hint in
            guard let self else { return }
            self.workspace.deskHint=hint;self.workspace.deskControl=self.desk.enabled
            self.workspace.invalidate()
        }
        workspace.onChange = { [weak self] in
            guard let self else { return }
            let next=self.workspace.page,previous=self.previousPage
            if previous=="draw",next != previous { self.drawing.suspend() }
            if previous=="helicopter",next != previous { self.helicopterRemote.stop(); self.helicopter.remove() }
            if previous=="drive",next != previous, self.remoteDriving {
                self.remoteDriving=false; self.helicopterRemote.stop()
            }
            self.updateDisplayControls()
            self.previousPage=next
            if previous=="defense",next != previous { self.defense.stop() }
            if previous != next {
                self.workshop.release()
                if previous=="desktop" || next=="desktop" { self.desk.focus(next=="desktop") }
                if previous=="workshop" { self.workshop.job=UUID();self.workshop.loading=false;self.workshop.cancelPlacement() }
                self.workshop.assembly?.root.isHidden=next != "workshop"
                self.handGame.clear()
                self.footGame.clear()
                if previous=="drive" { self.car.remove();self.driving=false }
                self.deletingObjects=false
                self.workspace.deletingObjects=false
            }
            self.textureKey = ""
            self.refreshPanel()
        }
        // Render AR at the full window size. Half-width ARSCNView camera backgrounds can
        // be misaligned in a container. Both eyes now receive the very same full-frame image.
        arView.isPlaying = true
        arView.rendersContinuously = true
        eyeCover.backgroundColor = .black
        view.addSubview(eyeCover)
        eyeZoom = CGFloat(UserDefaults.standard.double(forKey: "eyeZoom03"))
        if eyeZoom < 0.65 || eyeZoom > 1.4 { eyeZoom = 1 }
        eyeSeparation = CGFloat(UserDefaults.standard.double(forKey: "eyeSeparation03"))
        eyeSeparation = min(0.18, max(-0.18, eyeSeparation))
        for i in 0..<2 {
            eyeContainers[i].clipsToBounds = true
            eyeContainers[i].backgroundColor = .black
            view.addSubview(eyeContainers[i])
            eyeImages[i].contentMode = .scaleAspectFit
            eyeContainers[i].addSubview(ambientViews[i])
            eyeContainers[i].addSubview(eyeImages[i])
            eyeImages[i].addSubview(desk.previews[i])
            eyeImages[i].addSubview(skeletonViews[i])
            let hud=defenseHUD[i];hud.textColor = .white;Orbit.hud(hud)
            hud.font = .systemFont(ofSize:12,weight:.semibold);hud.textAlignment = .center;hud.isHidden=true
            eyeImages[i].addSubview(hud)
            let label=depthLabels[i];label.textColor = Orbit.mint;Orbit.hud(label);label.textAlignment = .center
            label.font = .systemFont(ofSize:13,weight:.medium);label.numberOfLines=2;label.isHidden=true
            eyeImages[i].addSubview(label)
            let flightHUD = helicopterHUD[i]
            flightHUD.font = .systemFont(ofSize: 12, weight: .medium); flightHUD.textColor = .white
            Orbit.hud(flightHUD)
            flightHUD.numberOfLines = 4; flightHUD.textAlignment = .center; flightHUD.isHidden = true
            eyeImages[i].addSubview(flightHUD)
            eyeImages[i].addSubview(palmProgress[i])
            let live=realViews[i], warning=revealLabels[i]
            live.backgroundColor = .black
            live.contentMode = .scaleAspectFit
            live.isHidden=true
            warning.textColor = .white
            warning.font = .systemFont(ofSize:14,weight:.bold)
            warning.textAlignment = .center
            warning.numberOfLines=2
            Orbit.hud(warning)
            live.addSubview(warning)
            eyeContainers[i].addSubview(live)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapScene(_:)))
            eyeContainers[i].addGestureRecognizer(tap)
        }
        eyeContainers[1].isHidden=singleView
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor.white
        material.emission.contents = UIColor.white
        dot.geometry?.materials = [material]
        beam.geometry?.materials = [material]
        beam.isHidden = true
        arView.scene.rootNode.addChildNode(beam)
        dot.isHidden = true
        arView.scene.rootNode.addChildNode(dot)
        media.attach(host:view,scene:arView.scene,room:game.room)
        installControls()
        media.requestPhone={ [weak self] kind in
            guard let self,self.presentedViewController==nil else { return }
            self.background()
            self.media.presentPhone(kind,from:self) { [weak self] _ in self?.foreground() }
        }
        request.maximumHandCount = 2
        NotificationCenter.default.addObserver(self, selector: #selector(background), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(foreground), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(pauseFlight), name: UIApplication.willResignActiveNotification, object: nil)
        setStatus("HandPanel\nРазреши камеру и осмотри стол")
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let half = view.bounds.width / 2
        arView.frame = view.bounds
        eyeCover.frame = view.bounds
        let top=view.safeAreaInsets.top+8
        toolbar.frame=CGRect(x:view.bounds.midX-130,y:top,width:260,height:48)
        let w=min(370,view.safeAreaLayoutGuide.layoutFrame.width-24)
        notice.frame=CGRect(x:view.bounds.midX-w/2,y:view.bounds.height-view.safeAreaInsets.bottom-88,width:w,height:68)
        for i in 0..<2 {
            let container = eyeContainers[i]
            if singleView && i==1 { container.frame = .zero; continue }
            if singleView {
                container.frame=view.bounds
                ambientViews[i].frame=container.bounds
                eyeImages[i].frame=container.bounds
                continue
            }
            container.frame = CGRect(x: CGFloat(i) * half, y: 0, width: half, height: view.bounds.height)
            ambientViews[i].frame=container.bounds
            let direction: CGFloat = i == 0 ? -1 : 1
            let centerX = half / 2 + direction * eyeSeparation * half
            eyeImages[i].frame = CGRect(x: centerX - half * eyeZoom / 2,
                                       y: view.bounds.height * (1 - eyeZoom) / 2,
                                       width: half * eyeZoom, height: view.bounds.height * eyeZoom)
        }
        for i in 0..<2 {
            depthLabels[i].frame=CGRect(x:8,y:eyeImages[i].bounds.midY+35,width:eyeImages[i].bounds.width-16,height:40)
        }
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsUpdateOfSupportedInterfaceOrientations()
        view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations:singleView ? .portrait : .landscapeRight),errorHandler:{ _ in })
        foreground()
        becomeFirstResponder()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pauseFlight(); helicopterRemote.stop()
        background()
    }
    @objc func pauseFlight() { helicopterRemote.pause(); helicopter?.pause(); car?.pause() }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if (workspace.page == "helicopter" || remoteDriving), !helicopterRemote.connected {
            for press in presses { if let key = press.key { helicopterRemote.key(key.keyCode.rawValue, down: true) } }
        } else { super.pressesBegan(presses, with: event) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if (workspace.page == "helicopter" || remoteDriving), !helicopterRemote.connected {
            for press in presses { if let key = press.key { helicopterRemote.key(key.keyCode.rawValue, down: false) } }
        } else { super.pressesEnded(presses, with: event) }
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) { pauseFlight() }

    @objc func foreground() {
        guard view.window != nil,presentedViewController == nil,UIApplication.shared.applicationState == .active else { return }
        if running { media.refreshPlaybackLayers();return }
        guard ARWorldTrackingConfiguration.isSupported else {
            setStatus("ARKit недоступен в этой среде.\nПроверь поддержку ARKit в LiveContainer.")
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: startSession(reset: false)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { _ in
                DispatchQueue.main.async { self.foreground() }
            }
        default: setStatus("Разреши камеру в настройках\nприложения или LiveContainer")
        }
    }
    private(set) var systemOcclusion=false
    private func configureDepth(_ config:ARWorldTrackingConfiguration) {
        var semantics:ARConfiguration.FrameSemantics=[]
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) { semantics.insert(.sceneDepth) }
        let withPeople=semantics.union(.personSegmentationWithDepth)
        systemOcclusion=workspace.liveMask && !nightVision && landscape==nil &&
            ARWorldTrackingConfiguration.supportsFrameSemantics(withPeople)
        config.frameSemantics=systemOcclusion ? withPeople : semantics
    }
    func refreshOcclusion() {
        guard running,let config=arView.session.configuration as? ARWorldTrackingConfiguration else { return }
        let previous=config.frameSemantics
        configureDepth(config)
        if previous != config.frameSemantics { arView.session.run(config) }
    }
    func startSession(reset: Bool) {
        handRoles.reset()
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal,.vertical]
        let meshSupported=ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) { config.sceneReconstruction = .meshWithClassification }
        else if meshSupported { config.sceneReconstruction = .mesh }
        game.room.usesMesh=meshSupported
        config.environmentTexturing = .none
        configureDepth(config)
        textureKey = ""

        // Reconstruction supplies invisible room collisions; dynamic depth is composited separately.
        normalTracking = false
        clearHand()
        arView.session.run(config, options: reset ? [.resetTracking, .removeExistingAnchors] : [])
        running = true
        sessionMessage = nil
        UIApplication.shared.isIdleTimerDisabled = true
        timer?.invalidate()
        // One AR renderer avoids conflicting cameras. The other eye mirrors its rendered image.
        // This is a monoscopic prototype, not stereo or a calibrated headset renderer.
        displayTarget.owner=self
        let link=CADisplayLink(target:displayTarget,selector:#selector(CameraDisplayTarget.fire(_:)))
        link.preferredFramesPerSecond=30;link.add(to:.main,forMode:.common);timer=link
    }
    @objc func background() {
        desk.stop()
        if workspace.page=="desktop" { desk.message="Сеанс завершён · сканируй новый код" }
        reveal.reset();worldNode?.isHidden=true
        realViews.forEach { $0.image=nil }
        pauseFlight(); helicopterRemote.stop()
        media.pauseAll()
        car?.stop()
        running = false
        normalTracking = false
        game.setTracking(false)
        arView.session.pause()
        timer?.invalidate()
        timer = nil
        UIApplication.shared.isIdleTimerDisabled = false
        clearHand()
        panel?.isHidden = true
        setStatus("Сеанс приостановлен")
    }
    @objc func reposition() {
        if let anchor { arView.session.remove(anchor: anchor) }
        self.anchor = nil
        menuHidden = false
        panel?.removeFromParentNode()
        panel = nil
        handle = nil
        resizeHandle = nil
        awaitingAnchor = false
        textureKey = ""
        clearHand()
        setStatus("Сделай щипок, чтобы вернуть окно")
    }
    @objc func resetTracking() {
        desk.stop()
        workshop.cancelPlacement()
        workshop.assembly?.root.removeFromParentNode()
        workshop.assembly=nil;workshop.shelf=true;workshop.job=UUID();workshop.loading=false
        if workspace.page=="workshop" { workshop.sync(workspace) }
        selectLandscape(nil)
        if remoteDriving { pendingRoute = .remoteCar }
        if workspace.page == "helicopter" { pendingRoute = .helicopter }
        helicopterRemote.pause(); helicopter.remove()
        reposition()
        handGame.clear()
        car.remove();driving=false
        game.reset()
        drawing.clear()
        media.resetWorld()
        normalTracking = false
        startSession(reset: true)
    }
    deinit {
        timer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }
}

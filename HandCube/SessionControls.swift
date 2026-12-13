import UIKit
import ARKit

extension StudioSession {
    func installControls() {
        let actions: [(String,String,Selector)] = [
            ("xmark","Выйти в студию",#selector(exitSession)),
            ("square.grid.2x2.fill","Меню перед собой",#selector(showTools)),
            ("visionpro","Сменить AR или VR",#selector(switchDisplayMode)),
            ("viewfinder","Чистый кадр. Двойное касание вернёт меню",#selector(toggleCapture))
        ]
        toolbar.axis = .horizontal
        toolbar.distribution = .fillEqually
        Orbit.hud(toolbar)
        toolbar.layer.cornerRadius=24
        for (name,title,selector) in actions {
            let b=UIButton(type:.system)
            b.accessibilityLabel=title
            b.setImage(UIImage(systemName:name) ?? UIImage(systemName:"rectangle.split.2x1"),for:.normal)
            b.tintColor = name == "viewfinder" ? Orbit.mint : .white
            b.addTarget(self,action:selector,for:.touchUpInside)
            toolbar.addArrangedSubview(b)
        }
        let worlds=UIButton(type:.system)
        worlds.setImage(UIImage(systemName:"mountain.2.fill"),for:.normal)
        worlds.accessibilityLabel="Окружение"
        worlds.tintColor=Orbit.lilac
        worlds.showsMenuAsPrimaryAction=true
        let camera=UIAction(title:"Вернуть камеру",image:UIImage(systemName:"camera")) { [weak self] _ in self?.selectLandscape(nil) }
        let choices=Landscape.allCases.map { choice in
            UIAction(title:choice.rawValue,image:UIImage(systemName:choice.icon)) { [weak self] _ in self?.selectLandscape(choice) }
        }
        worlds.menu=UIMenu(title:"Оставайся на месте · LiDAR не видит всё вокруг",children:[camera]+choices)
        toolbar.addArrangedSubview(worlds)
        view.addSubview(toolbar)
        Orbit.hud(notice)
        notice.numberOfLines=3
        notice.textColor = .white
        notice.textAlignment = .center
        notice.font = .systemFont(ofSize:14,weight:.semibold)
        notice.isUserInteractionEnabled=false
        view.addSubview(notice)
        let restore=UITapGestureRecognizer(target:self,action:#selector(toggleCapture))
        restore.numberOfTapsRequired=2
        restore.isEnabled=false
        view.addGestureRecognizer(restore)
        recovery=restore
        updateDisplayControls()
    }

    func updateDisplayControls() {
        guard toolbar.arrangedSubviews.count==5,let b=toolbar.arrangedSubviews[2] as? UIButton else { return }
        b.setImage(UIImage(systemName:singleView ? "visionpro" : "iphone") ?? UIImage(systemName:"rectangle.split.2x1"),for:.normal)
        b.accessibilityLabel=singleView ? "Включить VR" : "Включить AR"
    }

    @objc func exitSession() {
        background()
        media.detach()
        arView.session.delegate=nil
        arView.delegate=nil
        dismiss(animated:true)
    }

    @objc func showTools() {
        if wasRevealed { selectLandscape(nil) }
        guard normalTracking else { return }
        closeQuickMenu()
        pauseFlight()
        if workspace.page=="workshop",workshop.pending != nil {
            workshop.cancelPlacement();workshop.sync(workspace)
        } else if !menuHidden && panel != nil { workspace.activate("home") }
        bringCloser()
    }

    @objc func toggleCapture() {
        if !cleanFrame && !normalTracking { return }
        cleanFrame.toggle()
        recovery?.isEnabled=cleanFrame
        toolbar.isHidden=cleanFrame
        if cleanFrame {
            hiddenBeforeCapture=menuHidden
            dragging=false;resizing=false;mediaDragging=nil;mediaResizing=nil
            hovered=nil;media.hover(nil);textureKey=""
            closeQuickMenu()
            menuHidden=true
            panel?.isHidden=true
            notice.isHidden=true
            beam.isHidden=true;dot.isHidden=true
            externalOutput.clearHands()
        } else {
            menuHidden=hiddenBeforeCapture
            panel?.isHidden=menuHidden || !normalTracking
            clearHand()
            refreshPanel()
        }
        for overlay in skeletonViews { overlay.isHidden=cleanFrame }
        palmProgress.forEach { $0.isHidden=true }
        UIImpactFeedbackGenerator(style:.medium).impactOccurred()
    }

    func consumeRoute() {
        guard normalTracking,let route=pendingRoute,let frame=arView.session.currentFrame else { return }
        pendingRoute=nil
        switch route {
        case .home: break
        case .forest: selectLandscape(.forest)
        case .lake: selectLandscape(.lake)
        case .winter: selectLandscape(.winter)
        case .nightVision: setNightVision(true)
        case .youtube,.spotify:
            let kind:MediaKind=route == .youtube ? .youtube : .spotify
            if media.open(kind,camera:frame.camera.transform) { menuHidden=true }
            else { bringCloser() }
        case .controller: break
        default:
            lastActivation=0
            activate(route.rawValue)
        }
    }

    func setStatus(_ text:String) {
        let visible = !cleanFrame && (!normalTracking || (anchor == nil && !menuHidden && quickMenu == nil && !nightVision))
        notice.isHidden = !visible
        if visible && notice.text != text { notice.text=text }
    }
}

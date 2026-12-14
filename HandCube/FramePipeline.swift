import UIKit
import ARKit
import SceneKit
import Vision
import AVFoundation
import simd

extension StudioSession {
    func displayFrame() { tick() }
    func tick() {
        guard running,UIApplication.shared.applicationState == .active else { return }
        game.updateHandContact(time:CACurrentMediaTime())
        if workspace.page=="game" && workspace.footTracking && normalTracking && !media.hasOpenPanels && !deletingObjects { footGame.expire(time:CACurrentMediaTime()) }
        else { footGame.clear() }
        arView.pointOfView?.camera?.zNear = 0.01
        arView.pointOfView?.camera?.zFar = 30
        if CACurrentMediaTime() - lastHandTime > 0.4 { clearHand() }
        if let frame = arView.session.currentFrame {
            if case .normal = frame.camera.trackingState {
                normalTracking = sessionMessage == nil
            } else {
                normalTracking = false
                clearHand()
            }
            panel?.isHidden = cleanFrame || !normalTracking || menuHidden
            notice.isHidden=cleanFrame || menuHidden || anchor != nil

            if desk.linked { desk.tick(frame) }
            liveMask.update(frame,root:arView.scene.rootNode,enabled:workspace.liveMask && !systemOcclusion && normalTracking && !nightVision && landscape==nil)
            game.room.poseReliable=normalTracking
            if normalTracking { game.room.process(time:CACurrentMediaTime()) }
            if nightVision,let camera=arView.pointOfView,nightBackdrop.parent !== camera {
                nightBackdrop.removeFromParentNode();camera.addChildNode(nightBackdrop)
            }
            game.setVisible(!nightVision || normalTracking);car.setVisible(!nightVision || normalTracking)
            liveDepth.update(frame:frame,camera:arView.pointOfView,enabled:nightVision && !normalTracking)
            depthLabels.forEach {
                $0.isHidden = !(nightVision && !normalTracking)
                $0.text=frame.sceneDepth == nil ? "Нет данных глубины LiDAR" : "Живая глубина • положение комнаты потеряно"
            }
            game.setTracking(normalTracking)
            if let sessionMessage {
                setStatus(sessionMessage)
            } else if !normalTracking {
                setStatus("Восстанавливаю положение…\nМедленно осмотри стол и комнату")
            } else if anchor == nil {
                setStatus("Щипок — открыть панель перед собой")
            } else if awaitingAnchor {
                setStatus("Закрепляю панель…")
            } else if aim == nil {
                setStatus("Панель закреплена в комнате\n⊕ на левой ладони • нажми правой рукой")
            }
        }
        if menuHidden && workspace.page == "game" && normalTracking { setStatus(game.holding ? game.status : handGame.summary) }
        consumeRoute()
        if updateSurroundings() {
            pauseFlight()
            car.stop()
            defense.update(time:CACurrentMediaTime(),paused:true)
            return
        }
        if cleanFrame { beam.isHidden=true;dot.isHidden=true;quickMenu?.node.isHidden=true }
        updateActivities()
        renderEyes()
    }

    func updateActivities() {
        if workspace.page == "helicopter", let frame = arView.session.currentFrame {
            helicopterRemote.start()
            let ready = normalTracking && menuHidden && quickMenu == nil
            if !ready { helicopterRemote.pause() }
            helicopter.tick(time: CACurrentMediaTime(), camera: frame.camera.transform, input: helicopterRemote.input, ready: ready)
        }
        for i in 0..<2 {
            let hud = helicopterHUD[i]
            hud.isHidden = cleanFrame || (workspace.page != "helicopter" && !remoteDriving)
            hud.frame = CGRect(x: 6, y: max(8, eyeImages[i].bounds.height - 94), width: max(0, eyeImages[i].bounds.width - 12), height: 86)
            if hud.isHidden { continue }
            if remoteDriving {
                let state = !normalTracking ? "Пауза · восстанавливаю AR" : (!helicopterRemote.connected ? "Подключи пульт B в Bluetooth" : (!menuHidden || quickMenu != nil ? "Пауза · меню" : (carParkingBrake ? "Ручник включён · C — снять" : car.status)))
                hud.text = "Пульт B · \(state)\nСтик ← → руль · верхний/A газ · нижний/B тормоз/назад\nC — ручник · D — на старт · " + String(format: "%.1f м/с", car.speed)
            } else if !hud.isHidden {
                let state = !normalTracking ? "Пауза · восстанавливаю AR" : (!helicopter.active ? "Осмотри свободное место и нажми «Летать»" : (!menuHidden || quickMenu != nil ? "Пауза · меню открыто" : helicopter.status))
                let connection = helicopterRemote.connected ? "Пульт B" : "Подключи пульт B в Bluetooth"
                hud.text = "\(connection) · \(state)\nСтик — полёт · верхний курок/A ↑ · нижний/B ↓\nC — посадка · D — сброс на площадку"
            }
        }
        quickMenu?.node.isHidden = !normalTracking
        if quickMenu != nil && normalTracking { setStatus("Мини-меню • выбирай лучом и щипком\nУбери ладонь — оно останется на месте") }

        if remoteDriving, workspace.page == "drive" {
            helicopterRemote.start()
            let ready = normalTracking && driving && menuHidden && quickMenu == nil && !media.hasOpenPanels
            if !ready { helicopterRemote.pause(); car.pause() }
            let steering = -Double(helicopterRemote.input.right)
            let throttle = Double(helicopterRemote.input.lift)
            car.input(.remote(steering: steering, throttle: throttle, ready: ready && !carParkingBrake), time: CACurrentMediaTime())
        }
        if !driving || !normalTracking || !menuHidden || quickMenu != nil || workspace.page != "drive" { car.stop() }
        car.tick(time:CACurrentMediaTime())
        if CACurrentMediaTime()-lastHandTime>0.4 { game.room.handsVisible(false,time:CACurrentMediaTime()) }
        defense.update(time:CACurrentMediaTime(),paused:!normalTracking || !menuHidden || quickMenu != nil)
        for i in 0..<2 {
            let label=defenseHUD[i];label.isHidden = cleanFrame || !defense.active
            if label.text != defense.hud { label.text=defense.hud }
            label.frame=CGRect(x:4,y:4,width:max(0,eyeImages[i].bounds.width-8),height:24)
            if workspace.page=="workshop",normalTracking,!cleanFrame,quickMenu==nil {
                let g=workshop.grip
                label.adjustsFontSizeToFitWidth=true
                if workshop.pending != nil {
                    label.isHidden=false
                    label.text=workshop.target.ready ? (workshop.target.touch ? "Коснись квадрата ещё раз" : "Щипок — поставить · меню — отменить") : "Укажи пальцем на пол или стол"
                } else if !g.message.isEmpty && CACurrentMediaTime()<g.messageUntil {
                    label.isHidden=false;label.text=g.message
                }
            }
        }

    }

    func renderEyes() {
        guard arView.bounds.width>0,arView.bounds.height>0 else { return }
        let image = arView.snapshot()
        eyeImages.forEach { $0.image = image }
        for i in 0..<(singleView ? 1 : 2) {
            let fit=AVMakeRect(aspectRatio:image.size,insideRect:eyeImages[i].bounds)
            if desk.preview {
                let v=desk.previews[i]
                v.isHidden = workspace.page != "desktop" || !normalTracking || quickMenu != nil || !menuHidden || wasRevealed
                v.frame=fit.insetBy(dx:fit.width*0.05,dy:fit.height*0.05)
            }
            let photo=eyeImages[i].convert(fit,to:eyeContainers[i])
            ambientViews[i].update(image:image,pictureRect:photo,time:CACurrentMediaTime())
        }
        media.render(arView:arView,eyes:eyeImages,containers:eyeContainers,singleView:singleView,room:game.room,tracking:normalTracking) { [weak self] target in
            guard let self else { return false }
            let p=self.arView.projectPoint(SCNVector3(target.x,target.y,target.z))
            let point=CGPoint(x:CGFloat(p.x),y:CGFloat(p.y))
            guard let (origin,direction)=self.ray(at:point) else { return false }
            let distance=simd_distance(origin,target)
            if let main=self.panelHit(at:point),simd_distance(origin,main.0)<distance-0.02 { return true }
            if let mini=self.quickMenu?.hit(origin:origin,direction:direction),simd_distance(origin,mini.0)<distance-0.02 { return true }
            return false
        }
        externalOutput.setMediaFrames(media.externalFrames)
        externalOutput.publish(image,cameraSize:arView.bounds.size)
        view.bringSubviewToFront(toolbar)
        view.bringSubviewToFront(notice)
    }

}

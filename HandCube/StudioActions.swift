import UIKit
import ARKit
import SceneKit
import Vision
import AVFoundation
import simd

extension StudioSession {
    func leaveDriving() {
        if remoteDriving { helicopterRemote.stop() }
        remoteDriving=false
        driving=false;car.remove()
    }
    func clearGameObjects(keepCar:Bool=false) {
        handGame.clear();footGame.clear();game.clearObjects()
        deletingObjects=false;workspace.deletingObjects=false
        if !keepCar { car.remove();driving=false }
    }
    func activate(_ control: String) {
        guard CACurrentMediaTime() - lastActivation > 0.20 else { return }
        lastActivation = CACurrentMediaTime()
        actionFeedback.impactOccurred(intensity: 0.72)
        actionFeedback.prepare()
        if control != "gameDeleteAll", deleteAllArmed {
            deleteAllArmed = false
            workspace.deleteAllArmed = false
        }
        if control != "gameDeleteMode" && deletingObjects { deletingObjects=false;workspace.deletingObjects=false }
        if control.hasPrefix("quick") { quickAction(control);return }
        if control.hasPrefix("media:") {
            if workspace.page != "home" { workspace.activate("home") }
            media.action(control);return
        }
        if workspace.page=="workshop",workspace.toolRows.joined().contains(where:{$0.0==control}) {
            workAction(control);return
        }
        switch control {
        case "workshop": workAction(control)
        case "desktop":
            leaveDriving();handGame.clear();workspace.activate(control)
            if !desk.linked {
                if let camera=arView.pointOfView { desk.place(camera.simdWorldTransform) }
                desk.start()
            }
            showGamePalette(reposition:true)
        case "previewPC":
            desk.togglePreview()
            if desk.preview { menuHidden=true;panel?.isHidden=true }
        case "scanPC": desk.start()
        case "stopPC": desk.stop();desk.message="Отключено"
        case "centerPC": if let camera=arView.pointOfView { desk.place(camera.simdWorldTransform) }
        case "smallerPC","largerPC":
            let factor:CGFloat=control=="smallerPC" ? 1/1.2 : 1.2
            let width=min(2.4,max(0.3,desk.plane.width*factor))
            desk.resize(width)
        case "controlPC": desk.toggle()
        case "mask": workspace.liveMask.toggle();refreshOcclusion()
        case "youtube", "spotify":
            if let kind=MediaKind(rawValue:control),let frame=arView.session.currentFrame,normalTracking {
                if media.open(kind,camera:frame.camera.transform) {
                    if workspace.page != "home" { workspace.activate("home") }
                    menuHidden=true;panel?.isHidden=true
                }
            }
        case "defense": leaveDriving();workspace.activate("defense");bringCloser()
        case "defenseStart":
            if let frame=arView.session.currentFrame,normalTracking {
                media.releaseForGame();clearGameObjects()
                if defense.start(camera:frame.camera.transform) { menuHidden=true;panel?.isHidden=true }
                else { workspace.defenseInfo="Пока мало данных. Медленно осмотри свободную поверхность и пространство вокруг неё, затем нажми ещё раз." }
            }
        case "home": workspace.activate("home");bringCloser()
        case "sysBring": bringCloser()
        case "sysReposition": reposition()
        case "sysHide": toggleMenu()
        case "showcase": toggleCapture()
        case "sysWall":
            if let panel,let camera=arView.pointOfView {
                let front=panel.simdWorldOrientation.act(SIMD3<Float>(0,0,1))
                if let pose=game.room.wallPose(position:panel.simdWorldPosition,front:front,viewer:camera.simdWorldPosition,width:Float(width)*windowScale.x,height:Float(height)*windowScale.y) {
                    panel.simdWorldPosition=SIMD3<Float>(pose.columns.3.x,pose.columns.3.y,pose.columns.3.z)
                    panel.simdWorldOrientation=simd_quatf(pose);workspace.wallLabel="На стене"
                } else { workspace.wallLabel="Стена далеко" }
            }
        case "leftRayLess": leftRayAngle = max(-150,leftRayAngle-5)
        case "leftRayMore": leftRayAngle = min(150,leftRayAngle+5)
        case "rightRayLess": rightRayAngle = max(-150,rightRayAngle-5)
        case "rightRayMore": rightRayAngle = min(150,rightRayAngle+5)
        case "game": leaveDriving();workspace.activate("game");showGamePalette()
        case "draw": leaveDriving();handGame.clear();workspace.activate("draw");showGamePalette()
        case "helicopter":
            leaveDriving(); handGame.clear(); drawing.suspend(); workspace.activate("helicopter")
            helicopterRemote.start(); becomeFirstResponder()
            if let frame = arView.session.currentFrame, normalTracking, helicopter.spawn(camera: frame.camera.transform) {
                menuHidden = true; panel?.isHidden = true
            } else { bringCloser() }
        case "heliFly", "heliPlace":
            helicopterRemote.pause()
            if let frame = arView.session.currentFrame, normalTracking {
                if helicopter.active && control == "heliFly" || helicopter.spawn(camera: frame.camera.transform) {
                    menuHidden = true; panel?.isHidden = true
                }
            }
        case "heliLand": helicopter.land(); menuHidden = true; panel?.isHidden = true
        case "heliRecall": helicopterRemote.pause(); helicopter.recall(); menuHidden = true; panel?.isHidden = true
        case "gravity":
            workspace.gravityEnabled.toggle()
            game.gravityEnabled=workspace.gravityEnabled
        case "drawingUndo": drawing.undo()
        case "redo": drawing.redo()
        case "glow": drawing.neon.toggle();workspace.neon=drawing.neon
        case "ink0", "ink1", "ink2", "ink3", "ink4", "ink5":
            if let index=Int(control.dropFirst(3)),inkColors.indices.contains(index) {
                workspace.drawingColor=index;drawing.color=inkColors[index]
            }
        case "brush0", "brush1", "brush2":
            if let index=Int(control.dropFirst(5)),(0..<3).contains(index) {
                workspace.drawingWidth=index;drawing.radius=[Float(0.003),0.006,0.012][index]
            }
        case "gameSpawn", "gameReset":
            leaveDriving()
            if game.spawn(headPose:arView.session.currentFrame?.camera.transform,lateralOffset:0.30) { showGamePalette() }
        case "gameSphere":
            leaveDriving()
            if game.spawn(headPose:arView.session.currentFrame?.camera.transform,kind:.sphere,lateralOffset:0.30) { showGamePalette() }
        case "gameStar", "gameDumbbell", "gameRing":
            leaveDriving()
            let kind:CubeGame.Kind=control=="gameStar" ? .star : (control=="gameRing" ? .ring : .dumbbell)
            if game.spawn(headPose:arView.session.currentFrame?.camera.transform,kind:kind,lateralOffset:0.30) { showGamePalette() }
        case "remoteCar":
            handGame.clear(); drawing.suspend(); media.releaseForGame()
            workspace.activate("drive"); remoteDriving=true; carParkingBrake=false
            helicopterRemote.start(); helicopterRemote.pause(); becomeFirstResponder()
            driving=car.spawn(headPose:arView.session.currentFrame?.camera.transform,allowVirtualCourse:true)
            if driving { menuHidden=true;panel?.isHidden=true } else { bringCloser() }
            updateDisplayControls()
        case "driveResume":
            if driving { helicopterRemote.pause();menuHidden=true;panel?.isHidden=true }
        case "forest": selectLandscape(.forest)
        case "lake": selectLandscape(.lake)
        case "winter": selectLandscape(.winter)
        case "camera": selectLandscape(nil)
        case "nightVision": setNightVision(!nightVision)
        case "gameFeet": workspace.footTracking.toggle()
        case "gameGrid": game.room.showGrid.toggle();workspace.gridVisible=game.room.showGrid
        case "gameDrop": game.drop(throwing: false, time: CACurrentMediaTime())
        case "gameDeleteMode":
            handGame.clear();footGame.clear();deletingObjects.toggle();workspace.deletingObjects=deletingObjects
            menuHidden=false;panel?.isHidden=false
        case "gameDeleteAll":
            if deleteAllArmed {
                clearGameObjects()
                deleteAllArmed=false;workspace.deleteAllArmed=false
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                deleteAllArmed=true;workspace.deleteAllArmed=true
                workspace.invalidate()
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        case "gameHide":
            menuHidden=true;panel?.isHidden=true
        case "color": accentIndex = (accentIndex + 1) % colors.count
        case "size":
            scaleIndex = (scaleIndex + 1) % scales.count
            windowScale = SIMD2<Float>(repeating: scales[scaleIndex])
            panel?.simdScale = SIMD3<Float>(windowScale.x,windowScale.y,1)
            layoutWindowHandles()
            saveWindowSize()
        case "zoomDown": calibrate(zoom: -0.05, separation: 0)
        case "zoomUp": calibrate(zoom: 0.05, separation: 0)
        case "gapDown": calibrate(zoom: 0, separation: -0.02)
        case "gapUp": calibrate(zoom: 0, separation: 0.02)
        case "beamDown": beamGain = max(1.2, beamGain - 0.4)
        case "beamUp": beamGain = min(8, beamGain + 0.4)
        case "beamReset": resetBeam()
        case "resetOptics": resetView()
        case "cursorColor": cursorColorIndex = (cursorColorIndex + 1) % cursorColors.count
        case "cursorSize":
            cursorSizeIndex = (cursorSizeIndex + 1) % cursorRadii.count
            (dot.geometry as? SCNSphere)?.radius = cursorRadii[cursorSizeIndex]
        default: workspace.activate(control)
        }
        workspace.beamGain = beamGain
        workspace.leftRayAngle = leftRayAngle
        workspace.rightRayAngle = rightRayAngle
        UserDefaults.standard.set(leftRayAngle, forKey:"leftRayAngle14")
        UserDefaults.standard.set(rightRayAngle, forKey:"rightRayAngle14")
        UserDefaults.standard.set(Double(beamGain), forKey: "beamGain09")
        hovered = nil
        textureKey = ""
        refreshPanel()
    }

}

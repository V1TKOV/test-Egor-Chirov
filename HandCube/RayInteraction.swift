import UIKit
import ARKit
import SceneKit
import Vision
import AVFoundation
import simd

extension StudioSession {
    func pointerCoordinates(_ hand:HandPose)->(CGPoint,CGPoint) {
        let size = arView.bounds.size
        let rawSource = CGPoint(x: hand.origin.x * size.width, y: hand.origin.y * size.height)
        let axisLength = hypot(hand.axis.dx, hand.axis.dy)
        let extensionLength = min(hand.palmSpan * beamGain, max(size.width, size.height) * 0.9)
        var rawTarget = CGPoint(x: hand.palm.x * size.width, y: hand.palm.y * size.height)
        if axisLength > 6 {
            let isLeft = hand.identity == 1
            let axis=InteractionMath.calibratedAxis(degrees:isLeft ? leftRayAngle : rightRayAngle)
            rawTarget.x += CGFloat(axis.0)*extensionLength
            rawTarget.y += CGFloat(axis.1)*extensionLength
        }
        rawTarget.x = min(size.width - 8, max(8, rawTarget.x))
        rawTarget.y = min(size.height - 8, max(8, rawTarget.y))
        return (rawSource,rawTarget)
    }
    func updateGamePalette(_ hands:[HandPose],time:TimeInterval)->Bool {
        guard !cleanFrame,!menuHidden else { return false }
        guard let hand=hands.first(where:{$0.identity==(paletteRole ?? 2) && $0.canPinch}) ?? hands.first(where:{$0.canPinch}) else {
            dragging=false
            if resizing { resizing=false;resizeCursor=nil;saveWindowSize() }
            palettePinch=PinchState();paletteRole=nil;paletteArmed=false;paletteAim=nil;return false
        }
        if paletteRole != hand.identity { paletteRole=hand.identity;palettePinch=PinchState();paletteArmed=false;paletteAim=nil }
        let previous=palettePinch.value,down=palettePinch.update(ratio:Double(hand.pinchRatio),time:time)
        if down==false { paletteArmed=true }
        if hands.filter({$0.canPinch && $0.pinchRatio<0.45}).count==2 && !dragging && !resizing { paletteAim=nil;return false }
        let near=game.hasObject(near:hands.compactMap{$0.spatial}.flatMap{[$0.index,$0.thumb,$0.palm]})
        guard dragging || resizing || (!game.holding && !handGame.creating && !near) else { paletteAim=nil;return false }
        let raw=pointerCoordinates(hand).1
        let target:CGPoint
        if hand.pinchRatio<0.4,previous != true,let old=paletteAim { target=old }
        else { target=paletteAim.map{CGPoint(x:$0.x*0.4+raw.x*0.6,y:$0.y*0.4+raw.y*0.6)} ?? raw }
        paletteAim=target
        guard let (origin,direction)=ray(at:target) else { return false }
        if down==false {
            dragging=false
            if resizing { resizing=false;resizeCursor=nil;saveWindowSize() }
        }
        if dragging { moveDraggedPanel(origin:origin,direction:direction) }
        if resizing { updateResize(origin:origin,direction:direction) }
        let hit=panelHit(at:target)
        if !dragging && !resizing,let hit {
            if game.room.isOccluded(origin:origin,target:hit.0) { return false }
            if let other=media.hit(origin:origin,direction:direction),simd_distance(origin,other.0)<simd_distance(origin,hit.0)-0.01 { return false }
        }
        guard dragging || resizing || hit != nil else {
            if hovered != nil { hovered=nil;refreshPanel() };return false
        }
        let control=resizing ? "resize" : (dragging ? "drag" : hit?.1)
        if hovered != control { hovered=control;refreshPanel() }
        if let point=hit?.0 ?? resizeCursor {
            dot.simdPosition=point;dot.simdScale=SIMD3<Float>(repeating:1)
            dot.geometry?.firstMaterial?.diffuse.contents=UIColor.systemGreen
            dot.geometry?.firstMaterial?.emission.contents=UIColor.systemGreen;dot.isHidden=false
        }
        if down==true,previous != true,paletteArmed {
            paletteArmed=false
            if control=="drag",let hit,let panel {
                dragging=true;workspace.wallLabel="К стене";dragDistance=simd_distance(origin,hit.0)
                let p=simd_inverse(panel.simdWorldTransform)*SIMD4<Float>(hit.0,1);dragLocalGrab=SIMD3<Float>(p.x,p.y,p.z)
            } else if control=="resize",let hit { startResize(at:hit.0) }
            else if let control { activate(control) }
        }
        return true
    }
    func updateHand(_ hand: HandPose) {
        lastHandTime = CACurrentMediaTime()
        let coordinates=pointerCoordinates(hand),rawSource=coordinates.0,rawTarget=coordinates.1
        guard arView.bounds.contains(rawSource) else { clearHand();return }
        let source = beamSource.map { CGPoint(x: $0.x * 0.30 + rawSource.x * 0.70, y: $0.y * 0.30 + rawSource.y * 0.70) } ?? rawSource
        let target: CGPoint
        if hand.pinchRatio < 0.40 && !pinching && !dragging && !resizing && !game.holding, let aim {
            // Keep the selected button steady during the final pinch-closing motion.
            target = aim
        } else {
            target = aim.map { CGPoint(x: $0.x * 0.45 + rawTarget.x * 0.55, y: $0.y * 0.45 + rawTarget.y * 0.55) } ?? rawTarget
        }
        beamSource = source
        aim = target
        guard let (origin, direction) = ray(at: target), let (sourceOrigin, sourceDirection) = ray(at: source) else { return }
        let wasPinching = pinching
        if hand.pinchRatio > 0.50 { pinching = false; pinchArmed = true }
        if hand.pinchRatio < 0.28 { pinching = true }
        if dragging && !pinching { dragging = false }
        if !pinching { mediaDragging=nil;mediaResizing=nil;mediaResizePoint=nil }
        if let kind=mediaResizing { mediaResizePoint=media.resize(kind,origin:origin,direction:direction) }
        if let kind=mediaDragging,let camera=arView.pointOfView {
            media.drag(kind,target:origin+direction*dragDistance,grab:mediaGrab,orientation:camera.simdWorldOrientation)
        }
        if resizing && !pinching {
            resizing = false; resizeCursor = nil; saveWindowSize()
            textureKey = ""; refreshPanel()
        }
        if resizing { updateResize(origin: origin,direction: direction) }
        if game.holding && !pinching { game.drop(throwing: true, time: hand.timestamp) }
        if game.holding { game.move(origin: origin, direction: direction, time: hand.timestamp) }
        if dragging { moveDraggedPanel(origin: origin, direction: direction) }
        let hit = combinedWindowHit(at: target)
        let candidate=deletingObjects ? game.targetForDeletion(origin:origin,direction:direction) : nil
        let cubeHit: (SIMD3<Float>,Float)? = candidate.flatMap { game.room.isOccluded(origin:origin,target:$0.0) ? nil : $0 }
        let cubeInFront = cubeHit.map { $0.1 < (hit.map { simd_distance(origin,$0.0) } ?? Float.greatestFiniteMagnitude) } ?? false
        let control = resizing ? "resize" : (dragging ? "drag" : (game.holding || cubeInFront ? (deletingObjects ? "deleteObject" : "cube") : hit?.1))
        media.hover(control)
        if hovered != control {
            hovered = control
            if control != nil { selectionFeedback.selectionChanged();selectionFeedback.prepare() }
            if quickMenu == nil { refreshPanel() }
            quickMenu?.paint(hover:control)
        }
        handle?.geometry?.firstMaterial?.multiply.contents = control == "drag" ? UIColor.systemGreen : .white
        resizeHandle?.geometry?.firstMaterial?.multiply.contents = control == "resize" ? UIColor.systemGreen : .white
        let destination = mediaResizePoint ?? (resizing ? (resizeCursor ?? (origin+direction)) : (game.holding ? game.heldPoint(origin: origin, direction: direction) : (cubeInFront ? cubeHit!.0 : (dragging ? origin + direction * dragDistance : (hit?.0 ?? (origin + direction * 6))))))
        let start = sourceOrigin + sourceDirection * 0.24
        let delta = destination - start
        let length = simd_length(delta)
        if length > 0.001 {
            (beam.geometry as? SCNCylinder)?.height = CGFloat(length)
            beam.simdPosition = (destination + start) / 2
            beam.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: delta / length)
            beam.isHidden = false
        }
        dot.simdPosition = destination
        dot.simdScale = SIMD3<Float>(repeating: max(0.5, min(4, simd_distance(origin, destination) / 0.65)))
        dot.isHidden = false
        let color = control=="deleteObject" ? UIColor.systemRed : (control != nil ? UIColor.systemGreen : cursorColors[cursorColorIndex])
        dot.geometry?.firstMaterial?.diffuse.contents = color
        dot.geometry?.firstMaterial?.emission.contents = color
        if pinching && !wasPinching && pinchArmed {
            pinchArmed = false
            if let control,control.hasPrefix("quick") { activate(control) }
            else if cubeInFront, let cubeHit {
                if deletingObjects {
                    game.removeSelected();deletingObjects=false;workspace.deletingObjects=false
                }
                else { game.grab(origin:origin,point:cubeHit.0,time:hand.timestamp) }
            }
            else if let control,control.hasPrefix("media:") {
                let parts=control.split(separator:":").map(String.init)
                if parts.count==3,parts[2]=="drag",let kind=MediaKind(rawValue:parts[1]),let hit,let grab=media.localGrab(kind,world:hit.0) {
                    mediaDragging=kind;mediaGrab=grab;dragDistance=simd_distance(origin,hit.0)
                } else if parts.count==3,parts[2]=="resize",let kind=MediaKind(rawValue:parts[1]),let hit {
                    mediaResizing=kind;mediaResizePoint=hit.0;media.beginResize(kind,world:hit.0)
                } else { activate(control) }
            }
            else if anchor == nil { bringCloser() }
            else if control == "resize", let hit { startResize(at: hit.0) }
            else if control == "drag", let hit, let panel {
                dragging = true;workspace.wallLabel="К стене"
                dragDistance = simd_distance(origin, hit.0)
                let local = simd_inverse(panel.simdWorldTransform) * SIMD4<Float>(hit.0, 1)
                dragLocalGrab = SIMD3<Float>(local.x, local.y, local.z)
            } else if let control { activate(control) }
        }
        if anchor != nil && !awaitingAnchor && !cleanFrame {
            if resizing { setStatus("Масштаб окна • тяни дугу по диагонали\nРазожми пальцы, чтобы сохранить") }
            else if control == "resize" { setStatus("Дуга справа снизу • изменение размера\nЗажми щипок и потяни") }
            else if game.holding { setStatus("Кубик в захвате • двигай кисть\nДля броска разожми пальцы во время движения") }
            else if control == "cube" { setStatus("Кубик • зажми щипок для захвата\nОтпусти медленно — упадёт, в движении — полетит") }
            else if dragging { setStatus("Перенос окна • удерживай щипок\nРазожми пальцы, чтобы оставить окно") }
            else if control == "drag" { setStatus("Белая полоска — перенос\nЗажми большой и указательный пальцы") }
            else { setStatus("Луч между большим и указательным\nНаведи на кнопку и сделай щипок") }
        }
    }
    func moveDraggedPanel(origin: SIMD3<Float>, direction: SIMD3<Float>) {
        guard dragging, normalTracking, let panel else { return }
        let grabTarget = origin + direction * dragDistance
        // Aim the panel front (+Z) towards the viewer only during the grab.
        // Preserve the grabbed local point while the panel turns, including its scale.
        let initialOffset = panel.simdWorldTransform * SIMD4<Float>(dragLocalGrab, 0)
        let estimatedCenter = grabTarget - SIMD3<Float>(initialOffset.x, initialOffset.y, initialOffset.z)
        let toViewer = origin - estimatedCenter
        guard simd_length(toViewer) > 0.05 else { return }
        let front = simd_normalize(toViewer)
        var right = simd_cross(SIMD3<Float>(0, 1, 0), front)
        if simd_length(right) < 0.01 {
            let cameraRight = arView.pointOfView?.simdWorldTransform.columns.0 ?? SIMD4<Float>(1, 0, 0, 0)
            let candidate = SIMD3<Float>(cameraRight.x, cameraRight.y, cameraRight.z)
            right = candidate - front * simd_dot(candidate, front)
        }
        guard simd_length(right) > 0.001 else { return }
        right = simd_normalize(right)
        let up = simd_normalize(simd_cross(front, right))
        let rotation = simd_quatf(simd_float3x3(columns: (right, up, front)))
        panel.simdWorldOrientation = simd_slerp(panel.simdWorldOrientation, rotation, 0.45)
        let newOffset = panel.simdWorldTransform * SIMD4<Float>(dragLocalGrab, 0)
        let desired = grabTarget - SIMD3<Float>(newOffset.x, newOffset.y, newOffset.z)
        panel.simdWorldPosition = panel.simdWorldPosition * 0.35 + desired * 0.65
    }

    func clearHand() {
        desk.cancelInput()
        workshop.release()
        drawing?.suspend()
        palettePinch=PinchState();paletteRole=nil;paletteArmed=false;paletteAim=nil
        mediaDragging=nil;mediaResizing=nil;mediaResizePoint=nil;media.hover(nil)
        if !remoteDriving { car?.stop() }
        externalOutput.clearHands()
        skeletonViews.forEach{$0.clear()}
        handGame?.clear()
        palmProgress.forEach { $0.isHidden=true }
        if resizing { saveWindowSize(); textureKey = ""; refreshPanel() }
        resizing = false
        resizeCursor = nil
        game?.drop(throwing: false, time: CACurrentMediaTime())
        dragging = false
        handle?.geometry?.firstMaterial?.multiply.contents = UIColor.white
        pinching = false
        pinchArmed = false
        aim = nil
        beamSource = nil
        beam.isHidden = true
        dot.isHidden = true
        if hovered != nil { hovered = nil; refreshPanel();quickMenu?.paint(hover:nil) }
    }
}

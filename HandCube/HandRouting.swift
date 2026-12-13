import UIKit
import ARKit
import SceneKit
import Vision
import AVFoundation
import simd

extension StudioSession {
    func updateHands(_ samples:[HandPose],time:TimeInterval,frame:ARFrame) {
        game.room.handsVisible(!samples.isEmpty,time:time)
        let roles=handRoles.update(samples.map { HandRoleTracker.Point(x:Double($0.palm.x),y:Double($0.palm.y)) },time:time,allowSideCorrection:workshop.owner==nil && !game.holding && !handGame.creating && !samples.contains{$0.pinchRatio<0.4} && !pinching && !dragging && !resizing)
        var hands=samples
        for i in hands.indices { hands[i].identity=roles[i] }
        hands=hands.filter{$0.identity != 0}
        if !cleanFrame && (((workspace.page == "game" || workspace.page == "draw") && quickMenu == nil) || nightVision) {
            let skeletons=hands.map { HandSkeletonSample(role:$0.identity,points:$0.skeleton) }
            externalOutput.setSkeletons(skeletons)
            for i in 0..<2 {
                skeletonViews[i].frame=eyeImages[i].bounds
                skeletonViews[i].show(skeletons,cameraSize:arView.bounds.size,time:time)
            }
        } else { skeletonViews.forEach{$0.clear()};externalOutput.setSkeletons([]) }
        // Keep the same host while visible. One hand can never press its own button.
        let eligible=hands.filter { $0.identity == 1 && $0.palmSide>0.18 }
        let host=eligible.first(where:{$0.identity==hostIdentity}) ?? eligible.first
        if hostIdentity != host?.identity { backTap.reset(); hostIdentity=host?.identity }
        let gamePinchActive=["game","draw","workshop","desktop"].contains(workspace.page) && hands.contains{$0.pinchRatio<0.5}
        if !cleanFrame,workshop.owner==nil,workshop.pending==nil,let host, !dragging, !resizing, !game.holding, quickMenu == nil, !gamePinchActive {
            let other=hands.first(where:{$0.identity == 2})
            let size=arView.bounds.size
            let radius=max(14,host.palmSpan*0.23)
            let distance=other.map { hypot(($0.indexTip.x-host.palm.x)*size.width,($0.indexTip.y-host.palm.y)*size.height) }
            let pressed=backTap.update(valid:other != nil,inside:distance.map{$0<radius} ?? false,time:time)
            displayPalmProgress(host,progress:backTap.progress(at:time))
            if pressed { showPalmMenu(host); return }
            if let distance, distance<radius*1.6 {
                // Suppress ray clicks while the opposite fingertip is pressing the menu button.
                pinching=false;pinchArmed=false;beam.isHidden=true;dot.isHidden=true
                lastHandTime=CACurrentMediaTime()
                return
            }
        } else { backTap.reset();palmProgress.forEach{$0.isHidden=true} }
        if (workspace.page=="workshop" || workspace.page=="desktop") && quickMenu==nil {
            toolHands(hands,time:time);return
        }
        if workspace.page == "draw" && quickMenu == nil {
            lastHandTime=CACurrentMediaTime();handGame.clear()
            if !drawing.drawing && updateGamePalette(hands,time:time) { drawing.suspend() }
            else {
                let physical=hands.compactMap { hand -> SpatialHandSample? in
                    guard var sample=hand.spatial,hand.canPinch else { return nil }
                    sample.identity=hand.identity;return sample
                }
                drawing.update(physical,time:time,frame:frame)
                dot.isHidden=true
            }
            beam.isHidden=true;return
        }
        if workspace.page == "game" && quickMenu == nil && !deletingObjects {
            let physical=hands.compactMap { hand -> SpatialHandSample? in
                guard var sample=hand.spatial else { return nil }
                sample.identity=hand.identity
                sample.palmFacing=hand.identity==1 ? hand.palmSide>0.10 : hand.palmSide < -0.10
                return sample
            }
            lastHandTime=CACurrentMediaTime()
            if updateGamePalette(hands,time:time) { handGame.clear() }
            else {
                if hovered != nil { hovered=nil;refreshPanel() }
                handGame.update(physical,vision:hands.map{HandGestureSample(identity:$0.identity,pinchRatio:$0.canPinch ? Float($0.pinchRatio) : nil)},visibleCount:samples.count,time:time)
                dot.isHidden=true
            }
            beam.isHidden=true
            return
        }
        if workspace.page=="defense",defense.active,menuHidden,quickMenu==nil {
            if let hand=hands.first(where:{$0.identity==2 && $0.canPinch}) ?? hands.first(where:{$0.canPinch}),let (origin,direction)=ray(at:pointerCoordinates(hand).1) {
                defense.input(origin:origin,direction:direction,pinched:hand.pinchRatio<0.4,time:time)
                lastHandTime=CACurrentMediaTime()
            }
            beam.isHidden=true;dot.isHidden=true;return
        }
        handGame.clear()
        if cleanFrame { beam.isHidden=true;dot.isHidden=true;return }
        let pointers=hands.filter{$0.canPinch}
        let pointer=pointers.first(where:{$0.identity==pointerIdentity}) ?? pointers.first(where:{$0.identity != host?.identity}) ?? pointers.first
        if let pointer {
            if pointer.identity != pointerIdentity { clearHand();pointerIdentity=pointer.identity }
            updateHand(pointer)
            if workspace.page=="game" { beam.isHidden=true }
        } else { clearHand();pointerIdentity=nil }
    }
}

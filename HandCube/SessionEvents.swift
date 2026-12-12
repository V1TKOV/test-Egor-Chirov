import UIKit
import ARKit
import SceneKit
import Vision
import AVFoundation
import simd

extension StudioSession {
    func sessionWasInterrupted(_ session: ARSession) {
        DispatchQueue.main.async {
            self.normalTracking = false
            self.sessionMessage = "AR-сеанс прерван\nВернись к ранее осмотренному столу"
            self.panel?.isHidden = true
            self.clearHand()
        }
    }
    func sessionInterruptionEnded(_ session: ARSession) {
        DispatchQueue.main.async { self.sessionMessage = nil }
    }
    func session(_ session: ARSession, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.sessionMessage = "Ошибка ARKit: \(error.localizedDescription)\nВыйди и открой студию заново"
            self.normalTracking = false
            self.panel?.isHidden = true
            self.clearHand()
        }
    }
}

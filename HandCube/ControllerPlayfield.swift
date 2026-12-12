import UIKit

/// Small, local controller playground. Touch does not move the player.
final class ControllerPlayfield: UIView {
    var running = false { didSet { setNeedsDisplay() } }
    private var player = CGPoint(x: 0.5, y: 0.5)
    private var goal = CGPoint(x: 0.75, y: 0.3)
    private var score = 0
    private var buttons: [Int: Float] = [:]
    func restart() {
        player = CGPoint(x: 0.5, y: 0.5); goal = CGPoint(x: 0.75, y: 0.3); score = 0
        buttons.removeAll(); running = true
    }
    func step(input: ControllerGameInput, dt: TimeInterval) {
        guard running, bounds.width > 0, bounds.height > 80 else { return }
        buttons = input.held
        var dx = CGFloat(input.x), dy = CGFloat(input.y)
        let length = max(1, sqrt(dx * dx + dy * dy)); dx /= length; dy /= length
        let speed: CGFloat = (buttons[5] ?? 0) > 0 ? 180 : 100
        player.x = min(0.95, max(0.05, player.x + dx * speed * CGFloat(dt) / bounds.width))
        player.y = min(0.95, max(0.05, player.y + dy * speed * CGFloat(dt) / (bounds.height - 95)))
        let distance = hypot((player.x - goal.x) * bounds.width, (player.y - goal.y) * (bounds.height - 95))
        if distance < 23 {
            score += 1
            // Keep the next target away from the current player.
            goal = CGPoint(x: player.x < 0.5 ? 0.8 : 0.2, y: CGFloat.random(in: 0.15...0.85))
        }
        setNeedsDisplay()
    }
    override func draw(_ rect: CGRect) {
        UIColor.secondarySystemBackground.setFill(); UIBezierPath(roundedRect: bounds, cornerRadius: 16).fill()
        let font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        let title = running ? "Собери огоньки · \(score)" : "Проверка управления"
        (title as NSString).draw(at: CGPoint(x: 14, y: 12), withAttributes: [.font: font, .foregroundColor: UIColor.white])
        for (offset, index) in [5, 6, 7, 8].enumerated() {
            let frame = CGRect(x: 14 + CGFloat(offset) * 28, y: bounds.height - 32, width: 24, height: 24)
            ((buttons[index] ?? 0) > 0 ? UIColor.systemTeal : UIColor.darkGray).setFill()
            UIBezierPath(roundedRect: frame, cornerRadius: 6).fill()
            (["A", "B", "C", "D"][offset] as NSString).draw(at: CGPoint(x: frame.minX + 6, y: frame.minY + 3), withAttributes: [.font: font, .foregroundColor: UIColor.white])
        }
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * bounds.width, y: 45 + p.y * (bounds.height - 95)) }
        let g = point(goal), p = point(player)
        UIColor.systemYellow.setFill()
        UIBezierPath(ovalIn: CGRect(x: g.x - 8, y: g.y - 8, width: 16, height: 16)).fill()
        UIColor.systemTeal.setFill()
        UIBezierPath(ovalIn: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)).fill()
    }
}

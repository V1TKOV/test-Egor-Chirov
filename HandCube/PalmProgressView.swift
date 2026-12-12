import UIKit

final class PalmProgressView: UIView {
    private let symbol=UILabel()
    private let track=CAShapeLayer()
    private let fill=CAShapeLayer()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled=false
        track.strokeColor=UIColor.white.withAlphaComponent(0.35).cgColor
        track.fillColor=UIColor.black.withAlphaComponent(0.25).cgColor
        track.lineWidth=3
        fill.strokeColor=Orbit.mint.cgColor
        fill.fillColor=UIColor.clear.cgColor
        fill.lineWidth=4
        fill.lineCap = .round
        layer.addSublayer(track);layer.addSublayer(fill)
        symbol.text="⊕";symbol.textColor = .white;symbol.textAlignment = .center
        addSubview(symbol)
        isHidden=true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        track.frame=bounds;fill.frame=bounds
        symbol.frame=bounds;symbol.font = .systemFont(ofSize:max(10,bounds.width*0.6),weight:.semibold)
        let path=UIBezierPath(arcCenter: CGPoint(x:bounds.midX,y:bounds.midY),radius:max(1,min(bounds.width,bounds.height)/2-4),startAngle:-CGFloat.pi/2,endAngle:CGFloat.pi*1.5,clockwise:true)
        track.path=path.cgPath;fill.path=path.cgPath
    }
    func show(progress: Double) {
        isHidden=false
        let value=CGFloat(min(1,max(0,progress)))
        let previous=fill.presentation()?.strokeEnd ?? fill.strokeEnd
        CATransaction.begin();CATransaction.setDisableActions(true)
        fill.strokeEnd=value
        CATransaction.commit()
        let animation=CABasicAnimation(keyPath:"strokeEnd")
        animation.fromValue=previous;animation.toValue=value;animation.duration=0.09
        fill.add(animation,forKey:"progress")
    }
}

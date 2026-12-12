import Foundation

struct DriveInputState {
    private(set) var steering:Double=0
    private(set) var throttle:Double=0
    private(set) var brake:Double=1
    private(set) var pedal:Double=0
    private(set) var ready=false
    static func remote(steering: Double, throttle: Double, ready: Bool) -> DriveInputState {
        var value = DriveInputState()
        value.ready = ready
        value.steering = ready ? min(1, max(-1, steering)) : 0
        value.throttle = ready ? min(1, max(-1, throttle)) : 0
        value.pedal = value.throttle; value.brake = value.throttle == 0 ? 1 : 0
        return value
    }

}


struct DriveMotorControl {
    let engine:Double
    let brake:Double
    static func response(command:Double,speed:Double,ready:Bool)->DriveMotorControl {
        guard ready else { return .init(engine:0,brake:4) }
        let command=min(1,max(-1,command))
        guard abs(command)>0.001 else { return .init(engine:0,brake:0.15) }
        // Brake before engaging the opposite direction.
        if command*speed < -0.025 { return .init(engine:0,brake:4) }
        let error=command-speed
        let engine=command>0 ? max(0,min(2,error*1.8)) : min(0,max(-2,error*1.8))
        let overspeed=max(0,speed*(command>0 ? 1 : -1)-abs(command))
        return .init(engine:engine,brake:overspeed*0.8)
    }
}

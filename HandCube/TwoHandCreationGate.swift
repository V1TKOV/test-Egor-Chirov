import Foundation

struct TwoHandCreationGate {
    enum Event: Equatable { case none, begin, update, finish, cancel }
    private(set) var active=false
    private var leftReady=false
    private var rightReady=false
    private var missingSince:TimeInterval?
    mutating func reset() { active=false;leftReady=false;rightReady=false;missingSince=nil }
    mutating func update(left:Bool?,right:Bool?,time:TimeInterval,canCreate:Bool=true)->Event {
        if let left,!left { leftReady=true }
        if let right,!right { rightReady=true }
        // Only a measured release finishes a preview; missing data is never a release.
        if active && (left == false || right == false) {
            active=false;leftReady = left == false;rightReady = right == false
            missingSince=nil;return .finish
        }
        guard let left,let right else {
            if missingSince == nil { missingSince=time }
            if time-(missingSince ?? time)>0.4 {
                let wasActive=active;reset();return wasActive ? .cancel : .none
            }
            return .none
        }
        missingSince=nil
        if active { return .update }
        if left && right && leftReady && rightReady && canCreate {
            active=true;leftReady=false;rightReady=false;return .begin
        }
        return .none
    }
}

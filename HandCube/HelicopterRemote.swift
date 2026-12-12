import GameController
import UIKit

final class HelicopterRemote {
    var input = HelicopterInput()
    var onCommand: ((HelicopterInput.Command) -> Void)?
    var onDisconnect: (() -> Void)?
    private var keyboard: GCKeyboardInput?
    private var observers: [NSObjectProtocol] = []
    var connected: Bool { keyboard != nil }
    var listening: Bool { !observers.isEmpty }
    func start() {
        guard !listening else { return }
        for name in [Notification.Name.GCKeyboardDidConnect, .GCKeyboardDidDisconnect] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.input.pause(); self?.onDisconnect?(); self?.bind()
            })
        }
        bind()
    }
    private func bind() {
        keyboard?.keyChangedHandler = nil
        let device = GCKeyboard.coalesced; device?.handlerQueue = .main
        keyboard = device?.keyboardInput
        for code in [4, 26, 7, 27, 24, 11, 28, 13] {
            if keyboard?.button(forKeyCode: GCKeyCode(rawValue: code))?.isPressed == false {
                _ = input.key(code, down: false)
            }
        }
        keyboard?.keyChangedHandler = { [weak self] _, _, code, down in self?.key(code.rawValue, down: down) }
    }
    func key(_ code: Int, down: Bool) {
        if let command = input.key(code, down: down) { onCommand?(command) }
    }
    func pause() { input.pause() }
    func stop() {
        pause(); keyboard?.keyChangedHandler = nil; keyboard = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers.removeAll()
    }
    deinit { stop() }
}

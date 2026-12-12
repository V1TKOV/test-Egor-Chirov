import UIKit
import GameController

/// Raw diagnostics plus an opt-in playground using this mode's recorded controls.
final class ControllerTestController: UIViewController {
    private let storageKey = "controllerTest.v1"
    private var record = ControllerTestRecord()
    private var capture: ControllerTestRecord.Capture?
    private var captureMode = 0
    private var observers: [NSObjectProtocol] = []
    private var profiles: [GCPhysicalInputProfile] = []
    private var keyboards: [GCKeyboardInput] = []
    private var mice: [GCMouseInput] = []
    private var timer: Timer?
    private var deadline: Date?
    private var active = false
    private var lines: [String] = []
    private var dirty = true
    private let modes = UISegmentedControl(items: ["Режим 1", "2", "3", "4"])
    private let devices = UILabel()
    private let progress = UILabel()
    private let live = UITextView()
    private let target = UIButton(configuration: .tinted())
    private let recording = UIButton(configuration: .filled())
    private let playground = ControllerPlayfield()
    private let playButton = UIButton(configuration: .tinted())
    private let gameHint = UILabel()
    private var gameInput: ControllerGameInput?
    private var lastTick = Date()
    private var selectedControl = 0
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var canBecomeFirstResponder: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = Orbit.night
        view.tintColor = Orbit.mint
        modes.selectedSegmentTintColor = Orbit.tile
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode(ControllerTestRecord.self, from: data), saved.modes.count == 4 {
            record = saved
        }
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let stack = UIStackView()
        stack.axis = .vertical; stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        func label(_ text: String, _ style: UIFont.TextStyle = .body) -> UILabel {
            let l = UILabel(); l.text = text; l.numberOfLines = 0
            l.textColor = style == .largeTitle ? .white : Orbit.muted
            l.font = .preferredFont(forTextStyle: style); l.adjustsFontForContentSizeCategory = true
            return l
        }
        func button(_ title: String, _ action: Selector) -> UIButton {
            let b = UIButton(configuration: .tinted()); b.setTitle(title, for: .normal)
            b.addTarget(self, action: action, for: .touchUpInside)
            b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            return b
        }
        stack.addArrangedSubview(button("Готово", #selector(close)))
        stack.addArrangedSubview(label("Тест пульта", .largeTitle))
        stack.addArrangedSubview(label("Подключи пульт в Настройках → Bluetooth. Переключи режим на самом пульте, затем выбери его номер здесь. Номер не меняет режим устройства.", .subheadline))
        devices.numberOfLines = 0; devices.font = .preferredFont(forTextStyle: .callout)
        stack.addArrangedSubview(devices)
        stack.addArrangedSubview(button("Обновить устройства", #selector(refreshDevices)))
        modes.selectedSegmentIndex = 0
        modes.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        stack.addArrangedSubview(modes)
        playButton.setTitle("▶ Мини-игра по записям этого режима", for: .normal)
        playButton.addTarget(self, action: #selector(toggleGame), for: .touchUpInside)
        stack.addArrangedSubview(playButton)
        playground.heightAnchor.constraint(equalToConstant: 240).isActive = true
        playground.isHidden = true; stack.addArrangedSubview(playground)
        gameHint.numberOfLines = 0; gameHint.font = .preferredFont(forTextStyle: .footnote)
        gameHint.text = "Для игры запиши четыре направления стика в этом режиме. Стик двигает шарик, A ускоряет. Записанные A/B/C/D подсвечиваются при удержании."
        stack.addArrangedSubview(gameHint)
        stack.addArrangedSubview(label("Держи пульт так же, как будешь играть. Вверх — от себя, вправо — вправо относительно этого положения. Выбирай A/B/C/D по надписям на корпусе, а не по расположению. На фото при стике слева: A сверху, B снизу, C слева, D справа.", .subheadline))
        stack.addArrangedSubview(label("1. Нажми «Записать».\n2. Нажми кнопку, подержи секунду и отпусти. Стик отклони, подержи и верни в центр.\n3. Подожди полсекунды и сохрани. Несколько строк на одно действие — нормально; нужны все, включая отпускание.", .subheadline))
        target.showsMenuAsPrimaryAction = true
        stack.addArrangedSubview(target)
        recording.addTarget(self, action: #selector(toggleRecording), for: .touchUpInside)
        stack.addArrangedSubview(recording)
        progress.numberOfLines = 0; progress.font = .preferredFont(forTextStyle: .footnote)
        stack.addArrangedSubview(progress)
        live.isEditable = false; live.isSelectable = false
        live.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        live.backgroundColor = Orbit.panel; live.layer.cornerRadius = 19; live.textColor = Orbit.mint
        live.heightAnchor.constraint(equalToConstant: 230).isActive = true
        stack.addArrangedSubview(live)
        stack.addArrangedSubview(button("Поделиться всеми 4 режимами", #selector(share)))
        stack.addArrangedSubview(label("Записи сохраняются на телефоне. Повторная запись заменяет результат выбранной кнопки. Если событий нет, это тоже попадёт в отчёт. Системные команды, например громкость, могут не передаваться приложению. Отсутствие событий не означает, что кнопка сломана.", .footnote))
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40)
        ])
        updateControls()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        active = true; becomeFirstResponder()
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect,
                     .GCKeyboardDidConnect, .GCKeyboardDidDisconnect, .GCMouseDidConnect, .GCMouseDidDisconnect] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.finish(); self?.refreshDevices()
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.finish(); self?.stopGame() })
        refreshDevices()
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let now = Date(), dt = min(0.05, max(0, now.timeIntervalSince(self.lastTick)))
            self.lastTick = now
            if let input = self.gameInput { self.playground.step(input: input, dt: dt) }
            if let end = self.deadline, Date() >= end { self.finish() }
            if self.dirty {
                self.live.text = self.lines.suffix(50).joined(separator: "\n")
                if !self.live.text.isEmpty { self.live.scrollRangeToVisible(NSRange(location: self.live.text.utf16.count - 1, length: 1)) }
                self.dirty = false
            }
        }
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        finish(); stopGame(); active = false; timer?.invalidate(); timer = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers.removeAll()
        unbind()
    }
    private func unbind() {
        profiles.forEach { $0.valueDidChangeHandler = nil }
        keyboards.forEach { $0.keyChangedHandler = nil }
        mice.forEach { $0.mouseMovedHandler = nil }
        profiles.removeAll(); keyboards.removeAll(); mice.removeAll()
    }
    @objc private func refreshDevices() {
        finish(); stopGame(); unbind()
        var names: [String] = []
        for (index, controller) in GCController.controllers().enumerated() {
            controller.handlerQueue = .main
            let name = "Gamepad \(index + 1): \(controller.vendorName ?? "без имени")"
            names.append(name); bind(controller.physicalInputProfile, source: name)
        }
        if let keyboard = GCKeyboard.coalesced, let input = keyboard.keyboardInput {
            keyboard.handlerQueue = .main
            names.append("Клавиатура: \(keyboard.vendorName ?? "объединённый ввод")")
            keyboards.append(input)
            input.keyChangedHandler = { [weak self] _, _, code, pressed in
                self?.event("Keyboard", "HID key \(code.rawValue)", [pressed ? 1 : 0])
            }
        }
        for (index, mouse) in GCMouse.mice().enumerated() {
            mouse.handlerQueue = .main
            let name = "Mouse \(index + 1): \(mouse.vendorName ?? "без имени")"
            names.append(name)
            if let input = mouse.mouseInput {
                bind(input, source: name); mice.append(input)
                input.mouseMovedHandler = { [weak self] _, x, y in self?.event(name, "delta X/Y", [x, y]) }
            }
        }
        devices.text = names.isEmpty ? "iOS пока не сообщает о геймпаде, клавиатуре или мыши. Проверь Bluetooth и попробуй другой режим пульта." : names.joined(separator: "\n")
        lines.append("— Устройства обновлены —"); dirty = true
    }
    private func bind(_ profile: GCPhysicalInputProfile, source: String) {
        profiles.append(profile)
        profile.valueDidChangeHandler = { [weak self] profile, element in
            let key = profile.elements.first(where: { $0.value === element })?.key ?? String(describing: type(of: element))
            if let pad = element as? GCControllerDirectionPad {
                self?.event(source, key + " X/Y", [pad.xAxis.value, pad.yAxis.value])
            } else if let button = element as? GCControllerButtonInput {
                self?.event(source, key, [button.value, button.isPressed ? 1 : 0])
            } else if let axis = element as? GCControllerAxisInput {
                self?.event(source, key, [axis.value])
            } else { self?.event(source, key, []) }
        }
    }
    private func event(_ source: String, _ input: String, _ values: [Float]) {
        guard active else { return }
        let sample = ControllerTestRecord.Sample(time: Date(), source: source, input: input, values: values)
        gameInput?.receive(sample)
        if capture != nil {
            if capture!.samples.count < 4000 { capture!.samples.append(sample) }
            else { capture!.truncated = true }
        }
        let state = input.hasPrefix("HID key ") || input.hasPrefix("press ")
            ? ((values.first ?? 0) > 0 ? "НАЖАТО" : "ОТПУЩЕНО")
            : values.map { String(format: "%.3f", $0) }.joined(separator: ", ")
        lines.append("\(source) · \(input): " + state)
        if lines.count > 100 { lines.removeFirst(lines.count - 100) }
        dirty = true
    }
    // Fallback for keyboard-like devices that UIKit exposes without GCKeyboard.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        logPresses(presses, down: true)
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        logPresses(presses, down: false)
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        logPresses(presses, down: false)
    }
    private func logPresses(_ presses: Set<UIPress>, down: Bool) {
        guard keyboards.isEmpty else { return }
        for press in presses {
            let key = press.key.map { "HID key \($0.keyCode.rawValue)" } ?? "press \(press.type.rawValue)"
            event("UIKit", key, [down ? 1 : 0])
        }
    }
    @objc private func modeChanged() { finish(); stopGame(); lines.removeAll(); dirty = true; updateControls() }
    private func stopGame() {
        gameInput = nil; playground.running = false
        playButton.setTitle("▶ Мини-игра по записям этого режима", for: .normal)
    }
    @objc private func toggleGame() {
        if gameInput != nil { stopGame(); return }
        finish()
        let input = ControllerGameInput(captures: record.modes[modes.selectedSegmentIndex])
        guard input.missing.isEmpty else {
            gameHint.text = "Сначала запиши заново: " + input.missing.joined(separator: ", ") + ". Нужно отклонение и возврат в центр. Режим мыши с относительным движением пока доступен только в журнале."
            return
        }
        gameInput = input; playground.isHidden = false; playground.restart()
        let unavailable = [5, 6, 7, 8].filter { input.bindings[$0] == nil }.map { ControllerTestRecord.controls[$0] }
        gameHint.text = "Собирай жёлтые огоньки. Стик двигает шарик, A ускоряет. Отпусти стик — шарик остановится."
            + (unavailable.isEmpty ? "" : " Ещё не настроены или неоднозначны: " + unavailable.joined(separator: ", "))
        playButton.setTitle("■ Остановить игру", for: .normal); becomeFirstResponder()
    }
    private func updateControls() {
        target.setTitle(ControllerTestRecord.controls[selectedControl], for: .normal)
        target.menu = UIMenu(children: ControllerTestRecord.controls.enumerated().map { index, name in
            UIAction(title: name, state: index == selectedControl ? .on : .off) { [weak self] _ in
                self?.finish(); self?.selectedControl = index; self?.updateControls()
            }
        })
        target.isEnabled = capture == nil; modes.isEnabled = capture == nil
        recording.setTitle(capture == nil ? "● Записать (до 8 секунд)" : "■ Сохранить после отпускания", for: .normal)
        let entries = record.modes[modes.selectedSegmentIndex]
        progress.text = capture == nil
            ? "Записано \(entries.count)/\(ControllerTestRecord.controls.count). " + entries.map { "\($0.control): \($0.samples.isEmpty ? "нет событий" : "✓")" }.joined(separator: " · ")
            : "Запись… Нажми и отпусти выбранную кнопку. Стик верни в центр."
    }
    @objc private func toggleRecording() {
        if capture != nil { finish(); return }
        stopGame()
        captureMode = modes.selectedSegmentIndex
        capture = .init(control: ControllerTestRecord.controls[selectedControl], devices: devices.text ?? "")
        deadline = Date().addingTimeInterval(8)
        lines.removeAll(); dirty = true; updateControls(); becomeFirstResponder()
    }
    private func finish() {
        guard let captured = capture else { return }
        record.save(captured, mode: captureMode)
        capture = nil; deadline = nil
        if let data = try? JSONEncoder().encode(record) { UserDefaults.standard.set(data, forKey: storageKey) }
        updateControls()
    }
    @objc private func close() { finish(); dismiss(animated: true) }
    @objc private func share(_ sender: UIButton) {
        finish()
        var report = "HandPanel \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "") — тест пульта\niOS \(UIDevice.current.systemVersion)\nНомера режимов выбраны вручную. Оси без поворота и переназначения.\n"
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for (mode, entries) in record.modes.enumerated() {
            report += "\nРЕЖИМ \(mode + 1)\n"
            for control in ControllerTestRecord.controls {
                report += "\n\(control):\n"
                guard let entry = entries.first(where: { $0.control == control }) else { report += "Не проверено\n"; continue }
                report += entry.devices + "\n"
                if entry.samples.isEmpty { report += "Запись выполнена, событий нет\n" }
                for sample in entry.samples {
                    report += "\(formatter.string(from: sample.time)) | \(sample.source) | \(sample.input) | \(sample.values)\n"
                }
                if entry.truncated { report += "Лимит 4000 событий: конец записи пропущен\n" }
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("HandPanel-controller-test.txt")
        do {
            try report.write(to: url, atomically: true, encoding: .utf8)
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = sender
            present(sheet, animated: true)
        } catch { progress.text = "Не удалось подготовить отчёт: \(error.localizedDescription)" }
    }
}

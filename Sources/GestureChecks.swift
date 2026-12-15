import AppKit

func testGestures() {
    let settings = GestureSettings()
    var gesture = Gesture()
    func finger(_ x: Double, _ y: Double) -> [Contact] { [Contact(id: 1, x: x, y: y)] }
    func fingers(_ count: Int, x: Double = 0.3) -> [Contact] {
        (1...count).map { Contact(id: Int32($0), x: x + 0.08 * Double($0), y: 0.5) }
    }
    func frame(_ contacts: [Contact], _ time: Double, allowSlide: Bool = true) -> GestureAction? {
        var opening: (Edge, SlideBinding)?
        if gesture.idle, contacts.count == 1, let edge = Edge.startingAt(contacts[0]), allowSlide {
            opening = (edge, settings.slide(edge))
        }
        return gesture.update(contacts, at: time, openingSlide: opening, slideAllowed: allowSlide)
    }

    precondition(frame(finger(0.25, 0.04), 1) == nil)
    precondition(gesture.hasSlide && !gesture.isSliding)
    precondition(frame(finger(0.32, 0.045), 1.4) == .move(settings.slide(.bottom), 3))
    precondition(gesture.isSliding)
    precondition(frame(finger(0.26, 0.05), 1.8) == .move(settings.slide(.bottom), -2))
    precondition(frame([], 1.9) == .endSlide(.preview, commit: true))
    precondition(!gesture.hasSlide && !gesture.isSliding)
    precondition(frame(finger(0.25, 0.04), 2, allowSlide: false) == nil)
    precondition(frame(finger(0.60, 0.04), 2.1, allowSlide: false) == nil)
    precondition(frame([], 2.2) == nil)

    func previewSweep(direction: Int, sampleInterval: Double) -> Int {
        var gesture = Gesture()
        let binding = settings.slide(.bottom)
        precondition(gesture.update(finger(0.5, 0.04), at: 0, openingSlide: (.bottom, binding)) == nil)
        let stride = Double(direction) * 0.01
        var steps = 0
        for sample in 1...20 {
            let x = 0.5 + Double(sample) * stride
            if case .move(_, let count) = gesture.update(finger(x, 0.04), at: Double(sample) * sampleInterval) {
                steps += count
            }
        }

        var correction = 0
        for sample in 1...10 {
            let x = 0.5 + Double(20 - sample) * stride
            let time = 20 * sampleInterval + Double(sample) * 0.05
            if case .move(_, let count) = gesture.update(finger(x, 0.04), at: time) {
                correction += count
            }
        }
        precondition((3...4).contains(-correction * direction))
        precondition(gesture.update(finger(0.5 + 10 * stride, 0.04), at: 2) == nil)
        precondition(gesture.update([], at: 2.1) == .endSlide(.preview, commit: true))
        return steps
    }

    let slowPreview = previewSweep(direction: 1, sampleInterval: 0.05)
    let fastPreview = previewSweep(direction: 1, sampleInterval: 0.004)
    precondition(slowPreview == 9 && fastPreview > 3 * slowPreview && fastPreview <= 94)
    precondition(previewSweep(direction: -1, sampleInterval: 0.004) == -fastPreview)

    precondition(frame(finger(0.02, 0.44), 3) == nil)
    precondition(frame(finger(0.03, 0.56), 3.1) == .move(settings.slide(.left), 2))
    precondition(frame(finger(0.22, 0.57), 3.15) == .endSlide(.brightness, commit: false))
    precondition(frame([], 3.2) == nil)
    precondition(frame(finger(0.99, 0.50), 4) == nil)
    precondition(frame(finger(0.98, 0.43), 4.1) == .move(settings.slide(.right), -1))
    precondition(frame([], 4.2) == .endSlide(.volume, commit: true))
    precondition(frame(finger(0.30, 0.97), 5) == nil)
    precondition(frame(finger(0.60, 0.97), 5.1) == .move(settings.slide(.top), 2))
    precondition(frame([], 5.2) == .endSlide(.switchApps, commit: true))
    precondition(frame(finger(0.30, 0.97), 5.3) == nil)
    precondition(frame(finger(0.64, 0.97), 5.4) == .move(settings.slide(.top), 2))
    precondition(frame(finger(0.64, 0.81), 5.5) == .endSlide(.switchApps, commit: false))
    precondition(frame([], 5.6) == nil)

    precondition(frame(fingers(3), 6) == nil && gesture.holdTarget == .three)
    precondition(frame([], 6.1) == .tap(.three))
    precondition(frame(fingers(3), 7) == nil)
    precondition(frame(fingers(4), 7.04) == nil && gesture.holdTarget == .four)
    precondition(!gesture.consumePress(.three))
    precondition(frame(Array(fingers(4).dropLast()), 7.1) == nil && gesture.holdTarget == nil)
    precondition(frame([], 7.2) == .tap(.four))
    precondition(frame(fingers(4), 8) == nil)
    precondition(gesture.consumePress(.four) && !gesture.consumePress(.four))
    precondition(frame([], 8.1) == nil)
    precondition(frame(fingers(3), 9) == nil)
    precondition(frame(fingers(3, x: 0.4), 9.1) == nil)
    precondition(gesture.holdTarget == nil && frame([], 9.2) == nil)
    precondition(frame(fingers(5), 10) == nil)
    precondition(frame([], 10.4) == nil)

    precondition(frame(finger(0.04, 0.04), 11) == nil && !gesture.hasSlide)
    precondition(frame([], 11.1) == .tap(.bottomLeft))
    precondition(frame(finger(0.96, 0.96), 12) == nil && !gesture.hasSlide)
    precondition(frame(finger(0.89, 0.96), 12.1) == nil)
    precondition(frame([], 12.2) == nil)

    var sequence = TapSequence()
    let corner = TapSequence.Event(device: 1, target: .bottomLeft, pid: 42)
    let three = TapSequence.Event(device: 1, target: .three, pid: 42)
    let otherApp = TapSequence.Event(device: 1, target: .three, pid: 43)
    let cornerSingle = sequence.tap(corner, at: 13)!
    let threeSingle = sequence.tap(three, at: 13.03)!
    let appSingle = sequence.tap(otherApp, at: 13.05)!
    precondition(sequence.tap(corner, at: 13.15) == nil)
    precondition(!sequence.takeSingle(cornerSingle))
    precondition(sequence.takeSingle(threeSingle) && sequence.takeSingle(appSingle))

    var feedback = HapticCadence()
    precondition(feedback.step(.layered, count: 1, emphasis: false, sampledAt: 17, now: 17.005) == .tick)
    precondition(feedback.step(.layered, count: 3, emphasis: false, sampledAt: 17.02, now: 17.021) == nil)
    precondition(feedback.step(.layered, count: 1, emphasis: false, sampledAt: 17.08, now: 17.082) == .accent)
    precondition(feedback.step(.strong, count: 1, emphasis: false, sampledAt: 17.1, now: 17.2) == nil)
    feedback.endStroke()
    precondition(feedback.step(.strong, count: 1, emphasis: false, sampledAt: 17.3, now: 17.301) == .strong)
    precondition(feedback.step(.off, count: 1, emphasis: true, sampledAt: 18, now: 18) == nil)

    let suite = "com.jiao77.trackpadedges.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = SettingsStore(defaults: defaults)
    let shortcut = Shortcut(key: 0, flags: .maskAlternate, keyLabel: "A")
    let binding = PressBinding(effect: .shortcut, shortcut: shortcut, app: AppScope(id: "com.gstudios.nook", title: "Nook"))
    store.update {
        $0.slides[.top]?.haptics = .strong
        $0.clicks[.four, default: PressBindings()].hold = binding
    }
    let saved = SettingsStore(defaults: defaults).settings
    precondition(saved.slide(.top).haptics == .strong && saved.press(.four, .hold) == binding)
    let defaultCurve = saved.slide(.bottom).previewCurve
    precondition(defaultCurve.multiplier(at: 0) == 0.8 && defaultCurve.multiplier(at: 3) == 8)
    let customCurve = VideoPreviewCurve(slowMultiplier: 1, fastMultiplier: 10, sensitivity: 1.5)
    store.update { $0.slides[.bottom]?.previewCurve = customCurve }
    let restoredCurve = SettingsStore(defaults: defaults).settings.slide(.bottom).previewCurve
    precondition(restoredCurve == customCurve && restoredCurve.multiplier(at: 3) == 10)
    precondition(restoredCurve.multiplier(at: 0.8) > defaultCurve.multiplier(at: 0.8))
    precondition(saved.slide(.top).switcherWidth == 9)
    store.update { $0.slides[.top]?.switcherWidth = 25 }
    precondition(SettingsStore(defaults: defaults).settings.slide(.top).switcherWidth == 25)
    precondition(binding.applies(to: "com.gstudios.nook") && !binding.applies(to: "com.apple.Safari"))
    precondition(shortcut.display == "⌥A")
    print("Slide, tap, hold, double tap, haptic cadence and settings checks passed")
}

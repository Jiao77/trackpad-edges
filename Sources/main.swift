import AppKit
import ApplicationServices
import SwiftUI

final class TrackpadApp: NSObject, NSApplicationDelegate {
    private struct CursorPin {
        let device: UInt
        let origin: CGPoint
        var lastContact: Double
        var active = false
    }
    private struct PendingHold {
        let target: PressTarget
        let work: DispatchWorkItem
    }

    static weak var live: TrackpadApp?
    private static let ardia = "com.ardia.browser"
    private static let videoBrowsers: Set = [ardia, "com.gstudios.nook", "com.apple.Safari", "com.google.Chrome"]
    private let settings = SettingsStore()
    private let switcher = AppSwitcher()
    private var paused = UserDefaults.standard.bool(forKey: "GesturesPaused")
    private var driver: TrackpadDriver?
    private var deviceMonitor: TrackpadDeviceMonitor?
    private var gestures: [UInt: Gesture] = [:]
    private var permissionTimer: Timer?
    private var statusItem: NSStatusItem!
    private var status: NSMenuItem!
    private var enableItem: NSMenuItem!
    private var settingsWindow: NSWindow?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var capturedClick: (up: CGEventType, drag: CGEventType, press: TapSequence.Event)?
    private var cursorPin: CursorPin?
    private var slideTargets: [UInt: pid_t] = [:]
    private var feedback: [UInt: HapticCadence] = [:]
    private var holds: [UInt: PendingHold] = [:]
    private var taps = TapSequence()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.live = self
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "hand.tap", accessibilityDescription: "Trackpad Edges")
        statusItem.button?.toolTip = "Trackpad Edges"
        let menu = NSMenu()
        menu.autoenablesItems = false
        status = NSMenuItem(title: "正在连接触控板…", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        addItem("设置…", action: #selector(openSettings), to: menu)
        enableItem = addItem("启用手势", action: #selector(toggleGestures), to: menu)
        addItem("打开辅助功能设置", action: #selector(openAccessibility), to: menu)
        addItem("重新连接触控板", action: #selector(activate), to: menu)
        menu.addItem(.separator())
        addItem("退出 Trackpad Edges", action: #selector(quit), to: menu)
        statusItem.menu = menu

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activate), name: NSWorkspace.didWakeNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(noteActivation), name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        deviceMonitor = TrackpadDeviceMonitor { [weak self] in
            guard let self else { return }
            self.activate()
            NSLog("Trackpad Edges: 触控板设备变化，%@", self.status.title)
        }
        activate()
        requestPermission()
    }

    private func requestPermission() {
        if !paused, !AXIsProcessTrusted(), permissionTimer == nil {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] timer in
                if AXIsProcessTrusted() {
                    timer.invalidate()
                    self?.permissionTimer = nil
                    self?.activate()
                }
            }
        }
    }

    @discardableResult
    private func addItem(_ title: String, action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func openAccessibility() {
        let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(pane)
    }

    @objc private func openSettings() {
        clearGestures()
        let window: NSWindow
        if let settingsWindow {
            window = settingsWindow
        } else {
            window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(store: settings)))
            window.title = "Trackpad Edges 设置"
            window.setContentSize(NSSize(width: 580, height: 630))
            window.contentMinSize = NSSize(width: 525, height: 485)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func noteActivation(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            switcher.noteActivation(app)
        }
    }

    @objc private func toggleGestures() {
        paused.toggle()
        UserDefaults.standard.set(paused, forKey: "GesturesPaused")
        activate()
        requestPermission()
    }

    private func clearGestures() {
        switcher.cancel()
        cursorPin = nil
        capturedClick = nil
        taps = TapSequence()
        slideTargets.removeAll()
        feedback.removeAll()
        for hold in holds.values { hold.work.cancel() }
        holds.removeAll()
        gestures = gestures.mapValues { _ in Gesture() }
    }

    @objc private func activate() {
        clearGestures()
        gestures.removeAll()
        enableItem.state = paused ? .off : .on
        if paused {
            permissionTimer?.invalidate()
            permissionTimer = nil
            driver?.disconnect()
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
            status.title = "手势已暂停"
            return
        }
        guard AXIsProcessTrusted() else {
            status.title = "等待辅助功能授权"
            return
        }
        do {
            if driver == nil { driver = try TrackpadDriver() }
            let driver = driver!
            let ids = try driver.connect()
            gestures = Dictionary(uniqueKeysWithValues: ids.map { ($0, Gesture()) })
            if ids.isEmpty {
                status.title = "未检测到触控板"
            } else if installEventTap() {
                status.title = "已连接 \(ids.count) 个触控板 · 强触觉可用 \(driver.hapticCount) 个"
            } else {
                status.title = "无法锁定指针或拦截实体按键"
            }
        } catch {
            status.title = error.localizedDescription
            NSLog("Trackpad Edges: %@", error.localizedDescription)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        deviceMonitor = nil
        clearGestures()
        driver?.disconnect()
        if let eventTap { CFMachPortInvalidate(eventTap) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
    }

    func receive(_ frame: [Contact], on device: UInt, at time: Double) {
        guard var gesture = gestures[device], settings.error == nil, settingsWindow?.isKeyWindow != true else { return }
        let front = NSWorkspace.shared.frontmostApplication
        var openingSlide: (Edge, SlideBinding)?
        if gesture.idle, frame.count == 1, let contact = frame.first, let edge = Edge.startingAt(contact) {
            let binding = settings.settings.slide(edge)
            if permitsSlide(binding.effect, in: front) {
                openingSlide = (edge, binding)
                if binding.effect == .preview || binding.effect == .seek {
                    slideTargets[device] = front?.processIdentifier
                }
            }
        }
        let pointerOrigin = openingSlide == nil ? nil : CGEvent(source: nil)?.location
        let slideAllowed = slideTargets[device].map { $0 == front?.processIdentifier } ?? true
        let action = gesture.update(frame, at: time, openingSlide: openingSlide, slideAllowed: slideAllowed)
        gestures[device] = gesture
        if !gesture.hasSlide { slideTargets.removeValue(forKey: device) }
        updateCursor(device: device, gesture: gesture, origin: pointerOrigin, at: time)
        updateHold(on: device, target: gesture.holdTarget, front: front, time: time)
        guard let action else { return }
        switch action {
        case .move(let binding, let steps):
            move(binding, steps: steps, device: device, front: front, time: time)
        case .endSlide(let effect, let commit):
            feedback[device]?.endStroke()
            if effect == .switchApps { switcher.finish(on: device, commit: commit) }
            if effect == .preview, slideAllowed { sendKey(80, flags: .maskControl) }
        case .tap(let target):
            if let front { handleTap(TapSequence.Event(device: device, target: target, pid: front.processIdentifier)) }
        }
    }

    private func permitsSlide(_ effect: SlideEffect, in app: NSRunningApplication?) -> Bool {
        switch effect {
        case .off:
            return false
        case .preview:
            guard let app else { return false }
            return BrowserPage.hasSeekableVideo(pid: app.processIdentifier)
        case .seek:
            guard let id = app?.bundleIdentifier else { return false }
            return Self.videoBrowsers.contains(id)
        default:
            return true
        }
    }

    private func move(_ binding: SlideBinding, steps: Int, device: UInt, front: NSRunningApplication?, time: Double) {
        if binding.effect == .switchApps, !switcher.move(on: device, from: front, by: steps) { return }
        if let pulse = feedback[device, default: HapticCadence()].step(
            binding.haptics, count: abs(steps), emphasis: binding.effect == .switchApps,
            sampledAt: time, now: ProcessInfo.processInfo.systemUptime
        ) {
            switch pulse {
            case .tick:
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            case .accent:
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            case .strong:
                if driver?.playStrongHaptic(on: device) != true {
                    NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                }
            }
        }
        switch binding.effect {
        case .brightness:
            for _ in 0..<abs(steps) { sendMediaKey(steps > 0 ? 2 : 3, fine: binding.fineAdjust) }
        case .volume:
            for _ in 0..<abs(steps) { sendMediaKey(steps > 0 ? 0 : 1, fine: binding.fineAdjust) }
        case .preview:
            for _ in 0..<abs(steps) { sendKey(steps > 0 ? 79 : 64, flags: .maskControl) }
        case .seek:
            for _ in 0..<abs(steps) { sendKey(steps > 0 ? 124 : 123) }
        case .switchApps:
            switcher.show(width: binding.switcherWidth)
        case .off:
            break
        }
    }

    private func updateCursor(device: UInt, gesture: Gesture, origin: CGPoint?, at time: Double) {
        if !gesture.hasSlide {
            if cursorPin?.device == device { cursorPin = nil }
            return
        }
        if let origin, cursorPin == nil, eventTap != nil {
            cursorPin = CursorPin(device: device, origin: origin, lastContact: time)
        }
        if cursorPin?.device == device { cursorPin?.lastContact = time }
        if gesture.isSliding, let pin = cursorPin, pin.device == device, !pin.active, warpCursor(to: pin.origin) {
            cursorPin?.active = true
        }
    }

    private func warpCursor(to origin: CGPoint) -> Bool {
        let result = CGWarpMouseCursorPosition(origin)
        guard result == .success else {
            NSLog("Trackpad Edges: 无法锁定指针 (%d)", result.rawValue)
            cursorPin = nil
            return false
        }
        return true
    }

    private func updateHold(on device: UInt, target: PressTarget?, front: NSRunningApplication?, time: Double) {
        if holds[device]?.target == target { return }
        holds.removeValue(forKey: device)?.work.cancel()
        guard let target, let front, settings.settings.press(target, .hold).applies(to: front.bundleIdentifier)
        else { return }
        let event = TapSequence.Event(device: device, target: target, pid: front.processIdentifier)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.holds.removeValue(forKey: device)
            guard self.gestures[device]?.consumePress(target) == true else { return }
            self.performPress(event, kind: .hold)
        }
        holds[device] = PendingHold(target: target, work: work)
        let delay = max(0, time + 0.55 - ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func handleTap(_ press: TapSequence.Event) {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == press.pid,
              press.pid != ProcessInfo.processInfo.processIdentifier else { return }
        guard settings.settings.press(press.target, .doubleTap).applies(to: app.bundleIdentifier) else {
            performPress(press, kind: .tap)
            return
        }
        guard let pending = taps.tap(press, at: ProcessInfo.processInfo.systemUptime) else {
            performPress(press, kind: .doubleTap)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + TapSequence.interval) { [weak self] in
            guard let self, self.taps.takeSingle(pending) else { return }
            self.performPress(pending.event, kind: .tap)
        }
    }

    private func performPress(_ event: TapSequence.Event, kind: PressKind) {
        guard let app = NSWorkspace.shared.frontmostApplication, event.pid == app.processIdentifier,
              event.pid != ProcessInfo.processInfo.processIdentifier else { return }
        let binding = settings.settings.press(event.target, kind)
        guard binding.applies(to: app.bundleIdentifier) else { return }
        if binding.effect == .mute {
            sendMediaKey(7)
        } else if let shortcut = binding.effect == .shortcut ? binding.shortcut : binding.effect.systemShortcut {
            sendKey(shortcut.key, flags: shortcut.flags)
        }
    }

    private func installEventTap() -> Bool {
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: true)
            return true
        }
        let mouseEvents: [CGEventType] = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                         .rightMouseDown, .rightMouseUp, .rightMouseDragged]
        let mask = mouseEvents.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: { _, type, event, _ in
            guard let app = TrackpadApp.live else { return Unmanaged.passUnretained(event) }
            return app.mouseEvent(type, event: event)
        }, userInfo: nil), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func mouseEvent(_ type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let original = Unmanaged.passUnretained(event)
        if paused { return original }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            capturedClick = nil
            cursorPin = nil
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return original
        }
        if type == .mouseMoved, let pin = cursorPin, pin.active {
            // 触控板断连时可能收不到抬手帧，指针移动必须能自行恢复。
            if ProcessInfo.processInfo.systemUptime - pin.lastContact > 0.35 {
                cursorPin = nil
                return original
            }
            return warpCursor(to: pin.origin) ? nil : original
        }
        if let click = capturedClick {
            if type == click.drag { return nil }
            if type == click.up {
                capturedClick = nil
                handleTap(click.press)
                return nil
            }
            return original
        }
        guard type == .leftMouseDown || type == .rightMouseDown,
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let match = gestures.first(where: { $0.value.holdTarget != nil }), let target = match.value.holdTarget,
              settings.settings.press(target, .tap).applies(to: app.bundleIdentifier)
                || settings.settings.press(target, .doubleTap).applies(to: app.bundleIdentifier),
              gestures[match.key]?.consumePress(target) == true else { return original }
        holds.removeValue(forKey: match.key)?.work.cancel()
        let press = TapSequence.Event(device: match.key, target: target, pid: app.processIdentifier)
        capturedClick = type == .leftMouseDown ? (.leftMouseUp, .leftMouseDragged, press) : (.rightMouseUp, .rightMouseDragged, press)
        return nil
    }

    private func sendKey(_ key: CGKeyCode, flags: CGEventFlags = []) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: isDown) else { continue }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }

    private func sendMediaKey(_ code: Int, fine: Bool = false) {
        for state in [0x0a00, 0x0b00] {
            let modifiers: NSEvent.ModifierFlags = fine ? [.shift, .option] : []
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                           modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state)).union(modifiers),
                                           timestamp: 0, windowNumber: 0, context: nil,
                                           subtype: 8, data1: (code << 16) | state, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

switch CommandLine.arguments.dropFirst().first {
case "--self-test":
    testGestures()
case "--test-haptic":
    do {
        let input = try TrackpadDriver()
        let devices = try input.connect()
        defer { input.disconnect() }
        guard let device = devices.first, input.playStrongHaptic(on: device) else {
            fputs("无法发送强触觉脉冲\n", stderr)
            exit(EXIT_FAILURE)
        }
        print("MTActuatorActuate accepted waveform 6")
    } catch {
        fputs("\(error.localizedDescription)\n", stderr)
        exit(EXIT_FAILURE)
    }
case "--probe-trackpads":
    do {
        let count = try TrackpadDriver().availableCount
        print("Trackpads: \(count)")
        if count == 0 { exit(EXIT_FAILURE) }
    } catch {
        fputs("\(error.localizedDescription)\n", stderr)
        exit(EXIT_FAILURE)
    }
default:
    let app = NSApplication.shared
    let delegate = TrackpadApp()
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    app.run()
}

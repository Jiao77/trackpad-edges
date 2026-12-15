import Foundation

struct Contact: Sendable {
    let id: Int32
    let x: Double
    let y: Double

    var corner: PressTarget? {
        switch (x, y) {
        case (...0.09, 0.91...): .topLeft
        case (0.91..., 0.91...): .topRight
        case (...0.09, ...0.09): .bottomLeft
        case (0.91..., ...0.09): .bottomRight
        default: nil
        }
    }
}

enum Edge: String, Codable, CaseIterable, Identifiable {
    case left, right, top, bottom

    var id: Self { self }
    var title: String {
        switch self {
        case .left: "左边缘"
        case .right: "右边缘"
        case .top: "上边缘"
        case .bottom: "下边缘"
        }
    }

    static func startingAt(_ contact: Contact) -> Edge? {
        guard contact.corner == nil else { return nil }
        if contact.x <= 0.065 { return .left }
        if contact.x >= 0.935 { return .right }
        if contact.y >= 0.935 { return .top }
        if contact.y <= 0.065 { return .bottom }
        return nil
    }

    func remainsInside(_ contact: Contact) -> Bool {
        switch self {
        case .left: contact.x <= 0.14
        case .right: contact.x >= 0.86
        case .top: contact.y >= 0.86
        case .bottom: contact.y <= 0.14
        }
    }

    func distance(from start: Contact, to end: Contact) -> (along: Double, across: Double) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        return self == .top || self == .bottom ? (dx, dy) : (dy, dx)
    }
}

enum GestureAction: Equatable {
    case move(SlideBinding, Int)
    case endSlide(SlideEffect, commit: Bool)
    case tap(PressTarget)
}

struct Gesture {
    private struct Slide {
        let edge: Edge
        let binding: SlideBinding
        let start: Contact
        var emitted = 0.0
        var recognized = false
        var previewSampleTime: Double
        var previewPosition = 0.0
        var previewVelocity = 0.0
        var previewDistance = 0.0

        mutating func scaledPreviewDistance(to along: Double, at time: Double) -> Double {
            let displacement = along - previewPosition
            let elapsed = max(time - previewSampleTime, 0.001)
            previewPosition = along
            previewSampleTime = time

            // 反向时从当前手指的速度重新估算，便于快速扫过后慢速回调。
            if displacement * previewVelocity < 0 { previewVelocity = 0 }
            let velocity = displacement / elapsed
            previewVelocity += (velocity - previewVelocity) * (elapsed / (0.035 + elapsed))
            let multiplier = binding.previewCurve.multiplier(at: abs(previewVelocity))
            previewDistance += displacement * multiplier
            return previewDistance
        }
    }

    private var slide: Slide?
    private var origins: [Int32: Contact] = [:]
    private var started = 0.0
    private var peakCount = 0
    private var count = 0
    private var pressEligible = true
    private var pressConsumed = false
    private var corner: PressTarget?
    private static let tapDuration = 0.34

    var idle: Bool { origins.isEmpty }
    var hasSlide: Bool { slide != nil }
    var isSliding: Bool { slide?.recognized == true }

    private var fingerTarget: PressTarget? {
        guard peakCount == origins.count else { return nil }
        switch peakCount {
        case 3: return .three
        case 4: return .four
        case 5: return .five
        default: return nil
        }
    }

    var holdTarget: PressTarget? {
        guard pressEligible, !pressConsumed, count == peakCount else { return nil }
        return fingerTarget
    }

    mutating func consumePress(_ target: PressTarget) -> Bool {
        guard holdTarget == target else { return false }
        pressConsumed = true
        return true
    }

    mutating func update(_ contacts: [Contact], at time: Double, openingSlide: (Edge, SlideBinding)? = nil,
                         slideAllowed: Bool = true) -> GestureAction? {
        count = contacts.count
        guard let contact = contacts.first else {
            defer { self = Gesture() }
            if let slide, slide.recognized { return .endSlide(slide.binding.effect, commit: slideAllowed) }
            guard pressEligible, !pressConsumed, time - started <= Self.tapDuration else { return nil }
            if let target = fingerTarget ?? (peakCount == 1 && origins.count == 1 ? corner : nil) {
                return .tap(target)
            }
            return nil
        }

        if origins.isEmpty {
            started = time
            if count == 1 {
                corner = contact.corner
                if let (edge, binding) = openingSlide {
                    slide = Slide(edge: edge, binding: binding, start: contact, previewSampleTime: time)
                }
            }
        }
        peakCount = max(peakCount, count)
        for contact in contacts {
            let origin = origins[contact.id, default: contact]
            origins[contact.id] = origin
            if abs(contact.x - origin.x) > 0.035 || abs(contact.y - origin.y) > 0.05 {
                pressEligible = false
            }
        }
        if let corner, count == 1, contact.corner != corner { self.corner = nil }

        guard var current = slide else { return nil }
        if count != 1 || contact.id != current.start.id || !current.edge.remainsInside(contact) || !slideAllowed {
            slide = nil
            return current.recognized ? .endSlide(current.binding.effect, commit: false) : nil
        }
        let (along, across) = current.edge.distance(from: current.start, to: contact)
        let distance = current.binding.effect == .preview ? current.scaledPreviewDistance(to: along, at: time) : along
        if !current.recognized {
            if abs(across) > 0.038 && abs(across) > abs(along) { slide = nil; return nil }
            guard abs(along) >= min(0.022, current.binding.distance) && abs(along) > abs(across) else {
                slide = current
                return nil
            }
            current.recognized = true
            pressEligible = false
        }
        let steps = Int((distance - current.emitted) / current.binding.distance)
        current.emitted += Double(steps) * current.binding.distance
        slide = current
        return steps == 0 ? nil : .move(current.binding, steps)
    }
}

struct TapSequence {
    struct Event: Hashable {
        let device: UInt
        let target: PressTarget
        let pid: Int32
    }

    struct Pending: Equatable {
        let event: Event
        let deadline: Double
    }

    static let interval = 0.29
    private var pending: [Event: Pending] = [:]

    mutating func tap(_ event: Event, at time: Double) -> Pending? {
        if let prior = pending[event], time <= prior.deadline {
            pending.removeValue(forKey: event)
            return nil
        }
        let single = Pending(event: event, deadline: time + Self.interval)
        pending[event] = single
        return single
    }

    mutating func takeSingle(_ expected: Pending) -> Bool {
        guard pending[expected.event] == expected else { return false }
        pending.removeValue(forKey: expected.event)
        return true
    }
}

struct HapticCadence {
    enum Pulse: Equatable { case tick, accent, strong }

    private var lastPulse = -Double.infinity
    private var detents = 0
    private var accentDue = false

    mutating func step(_ style: HapticStyle, count: Int, emphasis: Bool,
                       sampledAt: Double, now: Double) -> Pulse? {
        guard style != .off else { return nil }
        let interval = style == .strong ? 0.054 : 0.035
        detents += count
        if detents >= 4 || emphasis {
            accentDue = true
            detents %= 4
        }
        // 过期的触点帧照常调整设置，触觉反馈只跟随当前手指位置。
        guard now - sampledAt <= 0.055, now - lastPulse >= interval else { return nil }
        lastPulse = now
        defer { accentDue = false }
        switch style {
        case .light: return .tick
        case .layered: return accentDue ? .accent : .tick
        case .strong: return .strong
        case .off: return nil
        }
    }

    mutating func endStroke() {
        detents = 0
        accentDue = false
    }
}

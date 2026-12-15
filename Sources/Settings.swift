import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SlideEffect: String, Codable, CaseIterable, Identifiable {
    case off, brightness, volume, switchApps, preview, seek

    var id: Self { self }
    var title: String {
        switch self {
        case .off: "关闭"
        case .brightness: "亮度"
        case .volume: "音量"
        case .switchApps: "选择应用"
        case .preview: "实时视频预览"
        case .seek: "发送方向键跳转"
        }
    }
}

enum HapticStyle: String, Codable, CaseIterable, Identifiable {
    case off, light, layered, strong

    var id: Self { self }
    var title: String {
        switch self {
        case .off: "关闭"
        case .light: "轻柔"
        case .layered: "层次"
        case .strong: "强劲"
        }
    }
}

struct VideoPreviewCurve: Codable, Equatable {
    static let slowRange = 0.2...2.0
    static let fastRange = 2.0...12.0
    static let sensitivityRange = 0.5...2.0

    var slowMultiplier = 0.8
    var fastMultiplier = 8.0
    var sensitivity = 1.0

    var isValid: Bool {
        Self.slowRange.contains(slowMultiplier) && Self.fastRange.contains(fastMultiplier)
            && Self.sensitivityRange.contains(sensitivity)
    }

    func multiplier(at speed: Double) -> Double {
        let progress = min(1, max(0, (speed - 0.2) * sensitivity / 2.3))
        let easedProgress = progress * progress * (3 - 2 * progress)
        return slowMultiplier + (fastMultiplier - slowMultiplier) * easedProgress
    }
}

struct SlideBinding: Codable, Equatable {
    var effect: SlideEffect
    var haptics: HapticStyle = .layered
    var distance: Double
    var fineAdjust = false
    var appSwitcherWidth: Int?
    var videoPreviewCurve: VideoPreviewCurve?

    var switcherWidth: Int {
        get { appSwitcherWidth ?? 9 }
        set { appSwitcherWidth = newValue }
    }

    var previewCurve: VideoPreviewCurve {
        get { videoPreviewCurve ?? VideoPreviewCurve() }
        set { videoPreviewCurve = newValue }
    }
}

enum PressTarget: String, Codable, CaseIterable, Identifiable {
    case three, four, five, topLeft, topRight, bottomLeft, bottomRight

    static let fingers: [Self] = [.three, .four, .five]
    static let corners: [Self] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
    var id: Self { self }
    var title: String {
        switch self {
        case .three: "三指"
        case .four: "四指"
        case .five: "五指"
        case .topLeft: "左上"
        case .topRight: "右上"
        case .bottomLeft: "左下"
        case .bottomRight: "右下"
        }
    }
}

enum PressKind: String, Codable, Identifiable {
    case tap, doubleTap, hold

    var id: Self { self }
    var title: String {
        switch self {
        case .tap: "单次轻点"
        case .doubleTap: "双击"
        case .hold: "长按"
        }
    }
}

enum PressEffect: String, Codable, CaseIterable, Identifiable {
    case off, shortcut, mute, captureSelection, captureScreen, captureToolbar, fullscreen, missionControl

    var id: Self { self }
    var title: String {
        switch self {
        case .off: "关闭"
        case .shortcut: "快捷键"
        case .mute: "静音／取消静音"
        case .captureSelection: "截取选区"
        case .captureScreen: "截取全屏"
        case .captureToolbar: "截图和录屏选项"
        case .fullscreen: "切换应用全屏"
        case .missionControl: "调度中心"
        }
    }

    var systemShortcut: Shortcut? {
        switch self {
        case .captureSelection: Shortcut(key: 21, flags: [.maskCommand, .maskShift], keyLabel: "4")
        case .captureScreen: Shortcut(key: 20, flags: [.maskCommand, .maskShift], keyLabel: "3")
        case .captureToolbar: Shortcut(key: 23, flags: [.maskCommand, .maskShift], keyLabel: "5")
        case .fullscreen: Shortcut(key: 3, flags: [.maskControl, .maskCommand], keyLabel: "F")
        case .missionControl: Shortcut(key: 126, flags: .maskControl, keyLabel: "↑")
        default: nil
        }
    }
}

struct Shortcut: Codable, Equatable {
    let key: UInt16
    let modifiers: UInt64
    let keyLabel: String

    init(key: UInt16, flags: CGEventFlags, keyLabel: String) {
        self.key = key
        modifiers = flags.rawValue
        self.keyLabel = keyLabel
    }

    init(event: NSEvent) {
        let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
            .intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand])
        let specialKeys: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "空格", 51: "⌫", 53: "Esc", 76: "↩",
            115: "Home", 116: "Page Up", 117: "⌦", 119: "End", 121: "Page Down",
            123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
            105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
            80: "F19", 90: "F20",
        ]
        let label = specialKeys[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased()
        self.init(key: event.keyCode, flags: flags, keyLabel: label ?? "键 \(event.keyCode)")
    }

    var flags: CGEventFlags { CGEventFlags(rawValue: modifiers) }

    var display: String {
        let symbols: [(CGEventFlags, String)] = [(.maskControl, "⌃"), (.maskAlternate, "⌥"),
                                                (.maskShift, "⇧"), (.maskCommand, "⌘")]
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + keyLabel
    }
}

struct AppScope: Codable, Equatable {
    let id: String
    let title: String

    func includes(_ bundleID: String?) -> Bool { id == bundleID }
}

struct PressBinding: Codable, Equatable {
    var effect: PressEffect = .off
    var shortcut: Shortcut?
    var app: AppScope?

    func applies(to bundleID: String?) -> Bool {
        effect != .off && (effect != .shortcut || shortcut != nil)
            && (app?.includes(bundleID) ?? true)
    }
}

struct PressBindings: Codable, Equatable {
    var tap = PressBinding()
    var doubleTap = PressBinding()
    var hold = PressBinding()

    subscript(kind: PressKind) -> PressBinding {
        get {
            switch kind {
            case .tap: tap
            case .doubleTap: doubleTap
            case .hold: hold
            }
        }
        set {
            switch kind {
            case .tap: tap = newValue
            case .doubleTap: doubleTap = newValue
            case .hold: hold = newValue
            }
        }
    }
}

struct GestureSettings: Codable, Equatable {
    var slides: [Edge: SlideBinding] = [
        .left: SlideBinding(effect: .brightness, distance: 0.055),
        .right: SlideBinding(effect: .volume, distance: 0.055),
        .top: SlideBinding(effect: .switchApps, distance: 0.12),
        .bottom: SlideBinding(effect: .preview, distance: 0.017),
    ]
    var clicks: [PressTarget: PressBindings] = [
        .three: PressBindings(
            tap: PressBinding(effect: .shortcut, shortcut: Shortcut(key: 13, flags: .maskCommand, keyLabel: "W")),
            doubleTap: PressBinding(effect: .shortcut, shortcut: Shortcut(key: 12, flags: .maskCommand, keyLabel: "Q"))
        ),
        .bottomLeft: PressBindings(doubleTap: PressBinding(effect: .captureSelection)),
    ]

    func slide(_ edge: Edge) -> SlideBinding {
        slides[edge, default: SlideBinding(effect: .off, distance: 0.055)]
    }

    func press(_ target: PressTarget, _ kind: PressKind) -> PressBinding {
        clicks[target, default: PressBindings()][kind]
    }
}

final class SettingsStore: ObservableObject {
    enum Page: String { case slide, press }

    private let defaults: UserDefaults
    @Published private(set) var settings = GestureSettings()
    @Published private(set) var error: String?
    @Published var page: Page = .slide
    @Published var selectedPressTarget: PressTarget = .three

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let saved = defaults.data(forKey: "GestureSettings") else { return }
        do {
            let stored = try PropertyListDecoder().decode(GestureSettings.self, from: saved)
            guard stored.slides.values.allSatisfy({ (0.01...0.2).contains($0.distance) }) else {
                error = "每步滑动距离超出范围。请恢复默认配置。"
                return
            }
            guard stored.slides.values.allSatisfy({ $0.switcherWidth > 0 }) else {
                error = "切换栏宽度必须大于 0。请恢复默认配置。"
                return
            }
            guard stored.slides.values.allSatisfy({ $0.previewCurve.isValid }) else {
                error = "视频预览曲线超出范围。请恢复默认配置。"
                return
            }
            settings = stored
        } catch {
            self.error = "手势配置读取失败。请恢复默认配置。"
            NSLog("Trackpad Edges: %@", error.localizedDescription)
        }
    }

    func update(_ change: (inout GestureSettings) -> Void) {
        var next = settings
        change(&next)
        do {
            defaults.set(try PropertyListEncoder().encode(next), forKey: "GestureSettings")
            settings = next
            error = nil
        } catch {
            self.error = "手势配置保存失败。"
            NSLog("Trackpad Edges: %@", error.localizedDescription)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        let target = store.selectedPressTarget
        let kinds: [PressKind] = PressTarget.fingers.contains(target) ? [.tap, .doubleTap, .hold] : [.tap, .doubleTap]
        VStack(spacing: 0) {
            if let error = store.error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle")
                    Spacer()
                    Button("恢复默认配置") { store.update { $0 = GestureSettings() } }
                }
                .padding()
            }
            Picker("手势类别", selection: $store.page) {
                Label("滑动", systemImage: "hand.draw").tag(SettingsStore.Page.slide)
                Label("点按", systemImage: "hand.tap").tag(SettingsStore.Page.press)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 240)
            .padding(.top, 14)
            if store.page == .slide {
                Form {
                    ForEach(Edge.allCases) { edge in
                        SlideSettings(binding: slideBinding(edge), edge: edge)
                    }
                }
                .formStyle(.grouped)
            } else {
                Form {
                    Picker("手势", selection: $store.selectedPressTarget) {
                        Section("多指") { ForEach(PressTarget.fingers) { Text($0.title).tag($0) } }
                        Section("角落") { ForEach(PressTarget.corners) { Text($0.title).tag($0) } }
                    }
                    ForEach(kinds) { kind in
                        PressSettings(binding: pressBinding(target, kind), kind: kind)
                            .id("\(target.rawValue)-\(kind.rawValue)")
                    }
                }
                .formStyle(.grouped)
            }
        }
        .frame(minWidth: 525, minHeight: 485)
    }

    private func slideBinding(_ edge: Edge) -> Binding<SlideBinding> {
        Binding(get: { store.settings.slide(edge) }, set: { value in
            store.update { $0.slides[edge] = value }
        })
    }

    private func pressBinding(_ target: PressTarget, _ kind: PressKind) -> Binding<PressBinding> {
        Binding(get: { store.settings.press(target, kind) }, set: { value in
            store.update { $0.clicks[target, default: PressBindings()][kind] = value }
        })
    }
}

private struct SlideSettings: View {
    @Binding var binding: SlideBinding
    let edge: Edge
    private var switcherWidthInput = SwiftUI.State(initialValue: "")

    var body: some View {
        let enteredWidth = Int(switcherWidthInput.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines))
        Section(edge.title) {
            Picker("动作", selection: $binding.effect) {
                ForEach(SlideEffect.allCases) { Text($0.title).tag($0) }
            }
            if binding.effect != .off {
                Picker("触觉反馈", selection: $binding.haptics) {
                    ForEach(HapticStyle.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("每步滑动距离") {
                    Slider(value: $binding.distance, in: 0.01...0.2, step: 0.005) {
                        Text("每步滑动距离")
                    }
                    .frame(maxWidth: 140)
                    Text(binding.distance.formatted(.percent.precision(.fractionLength(1))))
                        .monospacedDigit()
                }
                if binding.effect == .brightness || binding.effect == .volume {
                    Toggle("使用 macOS 细调档位", isOn: $binding.fineAdjust)
                }
                if binding.effect == .switchApps {
                    LabeledContent("切换栏宽度") {
                        TextField("图标位数量", text: switcherWidthInput.projectedValue)
                            .labelsHidden()
                            .frame(width: 88)
                        Text("个图标位")
                    }
                    .onAppear { switcherWidthInput.wrappedValue = String(binding.switcherWidth) }
                    .onChange(of: enteredWidth) { _, width in
                        guard let width, width > 0, width != binding.switcherWidth else { return }
                        binding.switcherWidth = width
                    }
                    if (enteredWidth ?? 0) <= 0 {
                        Text("请输入大于 0 的整数。")
                            .foregroundStyle(.red)
                    }
                }
                if binding.effect == .seek {
                    Text("在 Nook、Ardia、Safari 或 Chrome 中，滑动会向当前页面发送左右方向键。")
                        .foregroundStyle(.secondary)
                } else if binding.effect == .preview {
                    previewCurveSlider("慢滑倍率", value: $binding.previewCurve.slowMultiplier,
                                       in: VideoPreviewCurve.slowRange, step: 0.1)
                    previewCurveSlider("快滑倍率上限", value: $binding.previewCurve.fastMultiplier,
                                       in: VideoPreviewCurve.fastRange, step: 0.5)
                    previewCurveSlider("加速灵敏度", value: $binding.previewCurve.sensitivity,
                                       in: VideoPreviewCurve.sensitivityRange, step: 0.1)
                    Text("浏览器需要安装并启用 Trackpad Edges Video 扩展。")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func previewCurveSlider(_ title: String, value: Binding<Double>,
                                    in range: ClosedRange<Double>, step: Double) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: range, step: step) { Text(title) }
                .frame(maxWidth: 140)
            Text("\(value.wrappedValue, specifier: "%.1f") 倍")
                .monospacedDigit()
        }
    }
}

private struct PressSettings: View {
    @Binding var binding: PressBinding
    let kind: PressKind

    var body: some View {
        Section(kind.title) {
            Picker("动作", selection: $binding.effect) {
                ForEach(PressEffect.allCases) { Text($0.title).tag($0) }
            }
            if binding.effect == .shortcut {
                LabeledContent("快捷键") {
                    ShortcutRecorder(value: $binding.shortcut)
                        .frame(width: 154)
                }
            }
            if binding.effect != .off {
                LabeledContent("适用应用") {
                    Text(binding.app?.title ?? "所有应用")
                    Button("选择…", action: chooseApp)
                    if binding.app != nil {
                        Button("清除") { binding.app = nil }
                    }
                }
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        panel.prompt = "选择"
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier else { return }
        binding.app = AppScope(id: id, title: url.deletingPathExtension().lastPathComponent)
    }
}

private struct ShortcutRecorder: NSViewRepresentable {
    @Binding var value: Shortcut?

    func makeNSView(context: Context) -> RecorderButton { RecorderButton() }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.value = value
        button.onRecord = { value = $0 }
    }

    final class RecorderButton: NSButton {
        var value: Shortcut? { didSet { refreshTitle() } }
        var onRecord: ((Shortcut) -> Void)?
        private var recording = false

        init() {
            super.init(frame: .zero)
            bezelStyle = .rounded
            target = self
            action = #selector(begin)
            refreshTitle()
        }

        required init?(coder: NSCoder) { fatalError("init(coder:)") }
        override var acceptsFirstResponder: Bool { true }

        @objc private func begin() {
            guard window?.makeFirstResponder(self) == true else { return }
            recording = true
            refreshTitle()
        }

        override func resignFirstResponder() -> Bool {
            recording = false
            refreshTitle()
            return super.resignFirstResponder()
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard recording, window?.isKeyWindow == true else { return super.performKeyEquivalent(with: event) }
            record(event)
            return true
        }

        override func keyDown(with event: NSEvent) {
            if recording { record(event) }
            else { super.keyDown(with: event) }
        }

        private func record(_ event: NSEvent) {
            let shortcut = Shortcut(event: event)
            if shortcut.key != 53 || !shortcut.flags.isEmpty { onRecord?(shortcut) }
            recording = false
            refreshTitle()
        }

        private func refreshTitle() {
            title = recording ? "按下快捷键，Esc 取消" : value?.display ?? "录入快捷键"
        }
    }
}

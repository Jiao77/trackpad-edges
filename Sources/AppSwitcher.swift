import AppKit
import SwiftUI

final class AppSwitcher {
    private var recent: [pid_t] = []
    private var apps: [NSRunningApplication] = []
    private var selected = 0
    private var panel: NSPanel?
    private(set) var device: UInt?

    func noteActivation(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular else { return }
        recent.removeAll { $0 == app.processIdentifier }
        recent.insert(app.processIdentifier, at: 0)
    }

    func move(on device: UInt, from front: NSRunningApplication?, by steps: Int) -> Bool {
        if self.device == nil {
            if let front { noteActivation(front) }
            let running = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && !$0.isTerminated
            }
            let ranks = Dictionary(uniqueKeysWithValues: recent.enumerated().map { ($0.element, $0.offset) })
            apps = running.sorted {
                let a = ranks[$0.processIdentifier, default: .max]
                let b = ranks[$1.processIdentifier, default: .max]
                if a != b { return a < b }
                return ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending
            }
            guard apps.count > 1 else { return false }
            self.device = device
            selected = apps.firstIndex { $0.processIdentifier == front?.processIdentifier } ?? 0
        }
        guard self.device == device else { return false }
        selected = ((selected + steps) % apps.count + apps.count) % apps.count
        return true
    }

    func finish(on device: UInt, commit: Bool) {
        guard self.device == device else { return }
        let app = apps[selected]
        cancel()
        if commit, !app.isTerminated, !app.activate(options: []) {
            NSLog("Trackpad Edges: 无法切换到 %@", app.localizedName ?? "所选应用")
        }
    }

    func cancel() {
        panel?.orderOut(nil)
        device = nil
        apps.removeAll()
    }

    func show(width: Int) {
        let cursor = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let slotWidth = AppPickerView.iconSize + 2 * AppPickerView.iconPadding + AppPickerView.spacing
        let panelInsets = 2 * AppPickerView.panelPadding - AppPickerView.spacing
        let fittingSlots = Int((frame.width - 32 - panelInsets) / slotWidth)
        let slots = max(1, min(width, fittingSlots))
        let panelWidth = CGFloat(slots) * slotWidth + panelInsets
        let start = max(0, min(selected - slots / 2, apps.count - slots))
        let end = min(start + slots, apps.count)

        let panel: NSPanel
        if let existing = self.panel {
            panel = existing
        } else {
            panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            panel.level = .floating
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            self.panel = panel
        }
        let content = AppPickerView(apps: Array(apps[start..<end]), selectedPID: apps[selected].processIdentifier,
                                    panelWidth: panelWidth)
        let view = NSHostingView(rootView: content)
        let size = view.fittingSize
        panel.contentView = view
        panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }
}

private struct AppPickerView: View {
    static let iconSize: CGFloat = 48
    static let iconPadding: CGFloat = 9
    static let spacing: CGFloat = 10
    static let panelPadding: CGFloat = 18

    let apps: [NSRunningApplication]
    let selectedPID: pid_t
    let panelWidth: CGFloat

    var body: some View {
        VStack(spacing: 13) {
            HStack(spacing: Self.spacing) {
                ForEach(apps, id: \.processIdentifier) { app in
                    let selected = app.processIdentifier == selectedPID
                    Group {
                        if let icon = app.icon {
                            Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                        } else {
                            Image(systemName: "app").font(.system(size: 35))
                        }
                    }
                    .frame(width: Self.iconSize, height: Self.iconSize)
                    .padding(Self.iconPadding)
                    .background(selected ? Color.accentColor.opacity(0.28) : .clear, in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(
                        selected ? Color.accentColor : .clear, lineWidth: 1.5))
                    .accessibilityLabel(app.localizedName ?? "应用")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text(apps.first { $0.processIdentifier == selectedPID }?.localizedName ?? "应用")
                .font(.callout.weight(.semibold))
                .lineLimit(1)
        }
        .padding(Self.panelPadding)
        .frame(width: panelWidth)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .fixedSize()
    }
}

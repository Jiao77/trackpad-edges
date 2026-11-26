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

    func show() {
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
        let start = max(0, min(selected - 3, apps.count - 7))
        let end = min(start + 7, apps.count)
        let content = AppPickerView(apps: Array(apps[start..<end]), selectedPID: apps[selected].processIdentifier)
        let view = NSHostingView(rootView: content)
        let size = view.fittingSize
        panel.contentView = view
        let cursor = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main {
            panel.setFrame(NSRect(x: screen.visibleFrame.midX - size.width / 2,
                                  y: screen.visibleFrame.midY - size.height / 2,
                                  width: size.width, height: size.height), display: true)
        }
        panel.orderFrontRegardless()
    }
}

private struct AppPickerView: View {
    let apps: [NSRunningApplication]
    let selectedPID: pid_t

    var body: some View {
        VStack(spacing: 13) {
            HStack(spacing: 10) {
                ForEach(apps, id: \.processIdentifier) { app in
                    let selected = app.processIdentifier == selectedPID
                    Group {
                        if let icon = app.icon {
                            Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                        } else {
                            Image(systemName: "app").font(.system(size: 35))
                        }
                    }
                    .frame(width: 48, height: 48)
                    .padding(9)
                    .background(selected ? Color.accentColor.opacity(0.28) : .clear, in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(
                        selected ? Color.accentColor : .clear, lineWidth: 1.5))
                    .accessibilityLabel(app.localizedName ?? "应用")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text(apps.first { $0.processIdentifier == selectedPID }?.localizedName ?? "应用")
                .font(.callout.weight(.semibold))
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .fixedSize()
    }
}

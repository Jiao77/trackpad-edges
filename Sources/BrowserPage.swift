import ApplicationServices
import Foundation

enum BrowserPage {
    private static let readyLabel = "Trackpad Edges video available"
    private static let containers: Set = [
        kAXGroupRole, kAXScrollAreaRole, kAXTabGroupRole, kAXSplitGroupRole, kAXUnknownRole,
    ]

    static func hasSeekableVideo(pid: pid_t) -> Bool {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.045)
        guard let window = elementAttribute(application, kAXFocusedWindowAttribute) else { return false }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.045

        // 优先检查键盘焦点所在的页面，包括从嵌入页面向上找到的主页面。
        var focus = elementAttribute(application, kAXFocusedUIElementAttribute)
        for _ in 0..<16 {
            guard let element = focus, !CFEqual(element, window),
                  ProcessInfo.processInfo.systemUptime < deadline else { break }
            if attribute(element, kAXRoleAttribute) as? String == "AXWebArea", containsMarker(element) {
                return true
            }
            focus = elementAttribute(element, kAXParentAttribute)
        }

        // 焦点留在侧栏或浏览器工具栏时，只遍历有限的原生容器。
        var pending = children(of: window, limit: 32).map { ($0, 0) }
        var index = 0
        while index < pending.count, index < 96, ProcessInfo.processInfo.systemUptime < deadline {
            let (element, depth) = pending[index]
            index += 1
            guard let role = attribute(element, kAXRoleAttribute) as? String else { continue }
            if role == "AXWebArea" {
                if containsMarker(element) { return true }
            } else if depth < 7, containers.contains(role) {
                pending.append(contentsOf: children(of: element, limit: 24).map { ($0, depth + 1) })
            }
        }
        return false
    }

    private static func containsMarker(_ page: AXUIElement, groupDepth: Int = 2) -> Bool {
        children(of: page, limit: 4).contains { element in
            // Chromium 可能把页面开头的标记放进匿名 AXGroup。
            switch attribute(element, kAXRoleAttribute) as? String {
            case kAXImageRole:
                return attribute(element, kAXDescriptionAttribute) as? String == readyLabel
                    || attribute(element, kAXTitleAttribute) as? String == readyLabel
            case kAXGroupRole where groupDepth > 0:
                return containsMarker(element, groupDepth: groupDepth - 1)
            default:
                return false
            }
        }
    }

    private static func children(of element: AXUIElement, limit: CFIndex) -> [AXUIElement] {
        var values: CFArray?
        guard AXUIElementCopyAttributeValues(element, kAXChildrenAttribute as CFString, 0, limit, &values) == .success
        else { return [] }
        return values as? [AXUIElement] ?? []
    }

    private static func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}

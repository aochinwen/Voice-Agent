import ApplicationServices
import Cocoa

let dryRun = CommandLine.arguments.contains("--dry")
let focusInputMode = CommandLine.arguments.contains("--focus-input")

guard let app = NSWorkspace.shared.runningApplications.first(where: {
    $0.localizedName == "Antigravity IDE" || ($0.bundleIdentifier?.lowercased().contains("antigravity") == true)
}) else {
    fputs("Antigravity IDE not found\n", stderr)
    exit(1)
}

func strAttr(_ el: AXUIElement, _ attr: String) -> String {
    var v: CFTypeRef?
    if AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success, let s = v as? String { return s }
    return ""
}

func boolAttr(_ el: AXUIElement, _ attr: String) -> Bool {
    var v: CFTypeRef?
    if AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
    }
    return false
}

func rectAttr(_ el: AXUIElement) -> CGRect {
    var posV: CFTypeRef?, sizeV: CFTypeRef?
    var pt = CGPoint.zero, sz = CGSize.zero
    if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posV) == .success, let pv = posV {
        AXValueGetValue(pv as! AXValue, .cgPoint, &pt)
    }
    if AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeV) == .success, let sv = sizeV {
        AXValueGetValue(sv as! AXValue, .cgSize, &sz)
    }
    return CGRect(origin: pt, size: sz)
}

func clickCenter(_ rect: CGRect) -> Bool {
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let origPos = CGEvent(source: nil)?.location
    guard let src = CGEventSource(stateID: .hidSystemState),
          let move = CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: center, mouseButton: .left),
          let down = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: center, mouseButton: .left),
          let up = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: center, mouseButton: .left) else {
        return false
    }
    move.post(tap: .cghidEventTap)
    usleep(25_000)
    down.post(tap: .cghidEventTap)
    usleep(35_000)
    up.post(tap: .cghidEventTap)
    if let orig = origPos,
       let restore = CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: orig, mouseButton: .left) {
        usleep(25_000)
        restore.post(tap: .cghidEventTap)
    }
    return true
}

func searchRoots(appPid: pid_t) -> [AXUIElement] {
    let appEl = AXUIElementCreateApplication(appPid)
    var roots: [AXUIElement] = []

    // 1. Fast path: ancestors of currently focused element
    var focusedRef: CFTypeRef?
    if AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
       let focused = focusedRef {
        var cur = focused as! AXUIElement
        for _ in 1...7 {
            var p: CFTypeRef?
            if AXUIElementCopyAttributeValue(cur, kAXParentAttribute as CFString, &p) == .success, let parent = p {
                cur = parent as! AXUIElement
            } else { break }
        }
        roots.append(cur)
    }

    // 2. Fallback: main/focused window (works even if user clicked another tab/pane)
    var winRef: CFTypeRef?
    if AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
       let win = winRef {
        roots.append(win as! AXUIElement)
    } else if AXUIElementCopyAttributeValue(appEl, kAXMainWindowAttribute as CFString, &winRef) == .success,
              let win = winRef {
        roots.append(win as! AXUIElement)
    }
    return roots
}

func findElement(appPid: pid_t, wantInput: Bool) -> (AXUIElement, CGRect, String)? {
    for (idx, root) in searchRoots(appPid: appPid).enumerated() {
        let maxDepth = idx == 0 ? 10 : 35
        var matched: (AXUIElement, CGRect, String)? = nil
        var visited = 0
        func walk(_ el: AXUIElement, depth: Int) {
            if depth > maxDepth || matched != nil || visited > 3500 { return }
            visited += 1
            let role = strAttr(el, kAXRoleAttribute)
            if wantInput {
                if role == "AXTextArea" {
                    let desc = strAttr(el, kAXDescriptionAttribute)
                    if desc.localizedCaseInsensitiveContains("message input") {
                        let rect = rectAttr(el)
                        if rect.width > 20 && rect.height > 10 {
                            matched = (el, rect, desc)
                            return
                        }
                    }
                }
            } else if role == "AXButton" {
                let desc = strAttr(el, kAXDescriptionAttribute)
                let title = strAttr(el, kAXTitleAttribute)
                let help = strAttr(el, kAXHelpAttribute)
                let combined = "\(desc) \(title) \(help)".lowercased()
                if combined.contains("send") || combined.contains("submit") {
                    let enabled = boolAttr(el, kAXEnabledAttribute)
                    let rect = rectAttr(el)
                    if enabled && rect.width > 4 && rect.height > 4 {
                        matched = (el, rect, desc.isEmpty ? title : desc)
                        return
                    }
                }
            }
            var childrenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenRef) == .success,
               let children = childrenRef as? [AXUIElement] {
                for c in children { walk(c, depth: depth + 1) }
            }
        }
        walk(root, depth: 0)
        if matched != nil { return matched }
    }
    return nil
}

if focusInputMode {
    guard let (_, rect, label) = findElement(appPid: app.processIdentifier, wantInput: true) else {
        fputs("Message input not found\n", stderr)
        exit(4)
    }
    if dryRun {
        print("DRY INPUT: '\(label)' at (\(Int(rect.midX)), \(Int(rect.midY)))")
        exit(0)
    }
    if clickCenter(rect) {
        print("Focused '\(label)' at (\(Int(rect.midX)), \(Int(rect.midY)))")
        exit(0)
    }
    exit(5)
}

var found: (AXUIElement, CGRect, String)? = nil
for _ in 0..<8 {
    found = findElement(appPid: app.processIdentifier, wantInput: false)
    if found != nil || dryRun { break }
    usleep(100_000)
}

guard let (_, rect, label) = found else {
    fputs("Enabled Send button not found\n", stderr)
    exit(4)
}

if dryRun {
    print("DRY SEND: '\(label)' at (\(Int(rect.midX)), \(Int(rect.midY)))")
    exit(0)
}

if clickCenter(rect) {
    print("Clicked '\(label)' at (\(Int(rect.midX)), \(Int(rect.midY)))")
    exit(0)
}
exit(5)

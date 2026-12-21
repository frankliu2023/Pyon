// Copyright (C) 2026 Pyon contributors
// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import ApplicationServices

struct Element: Accessible {
    let ref: AXUIElement
    static func == (lhs: Self, rhs: Self) -> Bool { CFEqual(lhs.ref, rhs.ref) }
    func read(_ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ref, key as CFString, &result) == .success else { return nil }
        return result
    }
    func string(_ key: String) -> String? {
        let value = read(key)
        if let classes = value as? [String] { return classes.joined(separator: " ") }
        return (value as? URL)?.absoluteString ?? value as? String
    }
    var children: [Element] {
        let normal = read("AXChildren") as? [AXUIElement] ?? []
        if !normal.isEmpty { return normal.prefix(256).map(Element.init) }
        let items = read("AXChildrenInNavigationOrder") as? [AXUIElement] ?? []
        return items.prefix(256).map(Element.init)
    }
    var actionable: Bool {
        guard read("AXEnabled") as? Bool == true, read("AXHidden") as? Bool != true,
              let size = read("AXSize"), CFGetTypeID(size) == AXValueGetTypeID() else { return false }
        var dimensions = CGSize.zero
        return AXValueGetValue(size as! AXValue, .cgSize, &dimensions) && dimensions.width > 0 && dimensions.height > 0
    }
    func element(_ key: String) -> Element? {
        guard let value = read(key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return Element(ref: value as! AXUIElement)
    }
    var window: Element? { element("AXFocusedWindow") ?? element("AXMainWindow") }
    // Follow focus up to the outermost document, never treat an embedded frame as the page.
    func focusedPage(in window: Element) -> Element? {
        return outerPage(from: element("AXFocusedUIElement"), in: window)
    }
    func pageAtCenter(of window: Element) -> Element? {
        guard let rect = window.bounds else { return nil }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(ref, Float(rect.midX), Float(rect.midY), &hit) == .success,
              let hit else { return nil }
        return outerPage(from: Element(ref: hit), in: window)
    }
    private func outerPage(from start: Element?, in window: Element) -> Element? {
        var cursor = start
        var page: Element?
        for _ in 0..<48 {
            guard let item = cursor else { break }
            if item == window { return page }
            if item.string("AXRole") == "AXWebArea" { page = item }
            cursor = item.element("AXParent")
        }
        return nil
    }
    func press() -> Bool { AXUIElementPerformAction(ref, kAXPressAction as CFString) == .success }
}

final class Browser {
    private(set) var detector = Detector<Element>()
    private var previous: pid_t?
    private var retryAfter = Date.distantPast
    private var missing = false
    func suspend() { detector.suspend() }
    func poll(pid: pid_t, mute: Bool, vision: Bool, active: @escaping () -> Bool) -> Outcome {
        let app = Element(ref: AXUIElementCreateApplication(pid))
        AXUIElementSetMessagingTimeout(app.ref, 0.25)
        if previous != pid || (missing && Date() >= retryAfter) {
            AXUIElementSetAttributeValue(app.ref, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            retryAfter = Date().addingTimeInterval(10)
            AXUIElementSetAttributeValue(app.ref, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            previous = pid
        }
        guard let window = app.window else { suspend(); return .noWindow }
        detector.autoMute = mute
        let focus = app.focusedPage(in: window)
        // A hit test only locates a document. Clicks always use a validated AXButton.
        let page = focus ?? app.pageAtCenter(of: window)
        let samePage = {
            guard app.window == window else { return false }
            guard let page else { return true }
            return (focus == nil ? app.pageAtCenter(of: window) : app.focusedPage(in: window)) == page
        }
        let address = { page?.string("AXURL") ?? page?.string("AXDocument") ?? window.string("AXDocument") }
        let original = address()
        detector.visualLabel = vision ? { item in
            Visual.label(item, window: window, pid: pid, active: active) {
                original != nil && samePage() && address() == original
            }
        } : nil
        defer { detector.visualLabel = nil }
        let result = detector.scan(window: window, focusedPage: page) { samePage() && active() }
        missing = result == .unavailable || result == .noAddress
        return result
    }
}

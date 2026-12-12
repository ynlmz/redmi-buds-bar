import AppKit
import Observation
import SwiftUI
import Testing
@testable import RedmiBudsBar

@MainActor
@Observable
private final class DisclosureFixture {
    var isExpanded = false
    var childPresses = 0
}

/// Drive the real SwiftUI button in a test-only panel, not by posting pointer
/// events to the Mac's session (the panel is off-screen, transparent, and never takes focus).
@Test(requiresPanelRendering) @MainActor
func shortcutDisclosureActivatesAcrossFullRowAndDoesNotCaptureChildButton() async throws {
    _ = NSApplication.shared
    let state = DisclosureFixture()
    let width: CGFloat = 306
    let height: CGFloat = 130
    let view = ShortcutDisclosure(isExpanded: .init(get: { state.isExpanded }, set: { state.isExpanded = $0 }),
                                  title: "Test disclosure", identifier: "test-disclosure", symbol: "headphones",
                                  summary: "First and second") {
        Button("Child control") { state.childPresses += 1 }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
    }
    .frame(width: width, height: height, alignment: .topLeading)
    let bounds = NSRect(x: 0, y: 0, width: width, height: height)
    let host = NSHostingView(rootView: view)
    let window = NSPanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
    window.contentView = host
    window.animationBehavior = .none
    window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
    window.alphaValue = 0
    window.orderFront(nil)
    defer { window.orderOut(nil) }
    host.layoutSubtreeIfNeeded()

    func click(x: CGFloat, y: CGFloat) throws {
        let point = NSPoint(x: x, y: y)
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: kind, location: point,
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }
    func waitUntil(_ expected: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .milliseconds(400)
        repeat {
            host.layoutSubtreeIfNeeded()
            if expected() { return }
            try await Task.sleep(for: .milliseconds(5))
        } while ContinuousClock.now < deadline
        try #require(expected())
    }

    // The icon, title, summary, far-right whitespace and chevron are all one hit area.
    for (x, y) in [(6.0, 15.0), (50, 7), (58, 22), (240, 15), (299, 15)] {
        try click(x: x, y: height - y)
        try await waitUntil { state.isExpanded }
        try click(x: x, y: height - y)
        try await waitUntil { !state.isExpanded }
    }
    try click(x: 240, y: height - 15)
    try await waitUntil { state.isExpanded }
    try click(x: 50, y: height - 45)
    try await waitUntil { state.childPresses == 1 }
    #expect(state.isExpanded)
}

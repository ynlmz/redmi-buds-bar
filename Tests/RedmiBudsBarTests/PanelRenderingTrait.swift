import AppKit
import SwiftUI
import Foundation
import Testing

// Only bitmap regression tests opt out. Default to running them on a Mac with graphics support.
let requiresPanelRendering = ConditionTrait.disabled(
    if: ProcessInfo.processInfo.environment["REDMI_BUDS_BAR_SKIP_RENDER_TESTS"] == "1",
    "SwiftUI bitmap rendering is disabled on the hosted Intel CI runner because Metal aborts."
)

@MainActor func nativePanelBitmap<Content: View>(_ content: Content, scheme: ColorScheme) throws -> NSBitmapImageRep {
    let host = NSHostingView(rootView: content)
    let frame = NSRect(origin: .zero, size: host.fittingSize)
    let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
    window.contentView = host
    host.frame = frame
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    withExtendedLifetime(window) {}
    return bitmap
}

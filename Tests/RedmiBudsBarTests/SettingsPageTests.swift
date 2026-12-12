import AppKit
import SwiftUI
import Testing
@testable import RedmiBudsBar

@Test @MainActor func configuredCountTracksAssignmentsNotLiveRegistrations() {
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let shortcuts = fixture.shortcuts
    #expect(shortcuts.configuredCount == 0)
    fixture.record(.bluetoothToggle, fixture.event())
    fixture.record(.noiseMode, fixture.event("n", code: 45))
    #expect(shortcuts.configuredCount == 2)
    shortcuts.setPowerAvailable(false)
    #expect(shortcuts.configuredCount == 2)
    shortcuts.beginRecording(.noiseMode)
    #expect(shortcuts.configuredCount == 2)
    shortcuts.cancelRecording()
    shortcuts.clear(.noiseMode)
    #expect(shortcuts.configuredCount == 1)
}

@Test func settingsOverviewCopyExistsInAllSupportedLanguages() throws {
    let resources = try #require(Localizer.resourceBundle())
    for language in Localizer.supported {
        let path = try #require(resources.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        for key in ["Menu bar", "Controls", "General", "Configured: %ld", "Icon", "Appearance"] {
            let text = bundle.localizedString(forKey: key, value: "MISSING", table: nil)
            #expect(text != "MISSING")
            #expect(text.components(separatedBy: "%ld").count == key.components(separatedBy: "%ld").count)
        }
    }
}

@Test(requiresPanelRendering) @MainActor
func settingsMenusStackRatherThanClipWhenTheRowIsNarrow() {
    let row = SettingsMenuRow(title: "Menu bar battery", value: "Percentage", identifier: "test",
                              options: MenuBarBatteryStyle.allCases, label: \.title,
                              selection: .constant(.percentage))
    let regular = NSHostingView(rootView: row.frame(width: 302)).fittingSize
    let narrow = NSHostingView(rootView: row.frame(width: 145)).fittingSize
    #expect(regular.height == 24)
    #expect(narrow.height > regular.height + 8)
}

@Test(requiresPanelRendering) @MainActor
func settingsOverviewRendersWithAndWithoutBluetoothAppearance() throws {
    let localizer = Localizer.shared, original = localizer.choice
    defer { localizer.choice = original }
    let fixture = ShortcutsFixture()
    defer { fixture.cleanup() }
    let model = BudsViewModel(monitorConnections: false,
                              noiseShortcutPreferences: .init(defaults: fixture.defaults),
                              writeFrame: { _ in Issue.record("Render sent a device command"); return false })
    let output = ProcessInfo.processInfo.environment["RBB_SETTINGS_RENDER_DIR"].map(URL.init(fileURLWithPath:))
    if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }

    for language in [Localizer.Choice.english, .turkish, .spanish] {
        localizer.choice = language
        for scheme in [ColorScheme.light, .dark] {
            var compactHeight = 0
            for style in [MenuBarIconStyle.earbuds, .bluetooth] {
                let content = VStack(spacing: 12) {
                    HeaderView(model: model, page: .constant(.settings))
                    SettingsPage(model: model, iconStyle: .constant(style), appearance: .default,
                                 configuredShortcuts: 3, openShortcuts: {}, openAppearance: {})
                }
                .padding(14).frame(width: Theme.panelWidth)
                .fixedSize(horizontal: false, vertical: true)
                .background(scheme == .dark ? Color(white: 0.14) : Color(white: 0.97))
                .environment(\.colorScheme, scheme)
                .environment(\.locale, localizer.locale)
                .defaultAppStorage(fixture.defaults)
                let bitmap = try nativePanelBitmap(content, scheme: scheme)
                #expect(bitmap.size.width == Theme.panelWidth)
                #expect(bitmap.size.height < 550)
                if style == .earbuds { compactHeight = Int(bitmap.size.height) }
                else { #expect(Int(bitmap.size.height) > compactHeight + 20) }
                if let output {
                    let png = try #require(bitmap.representation(using: .png, properties: [:]))
                    let tone = scheme == .dark ? "dark" : "light"
                    try png.write(to: output.appendingPathComponent("\(language.rawValue)-\(tone)-\(style.rawValue).png"))
                }
            }
        }
    }
}

@Test(requiresPanelRendering) @MainActor
func settingsDestinationRespondsAcrossItsWholeRowWithoutTakingFocus() throws {
    _ = NSApplication.shared
    var presses = 0
    let width = Theme.panelWidth - 52
    let row = SettingsDestination(title: "Appearance", symbol: "paintbrush.pointed",
                                  summary: "Custom", identifier: "test") { presses += 1 }
        .frame(width: width)
    let host = NSHostingView(rootView: row)
    let bounds = NSRect(origin: .zero, size: host.fittingSize)
    let panel = NSPanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    panel.contentView = host
    panel.animationBehavior = .none
    panel.setFrameOrigin(NSPoint(x: -4000, y: -4000))
    panel.alphaValue = 0
    panel.orderFront(nil)
    defer { panel.orderOut(nil) }
    host.layoutSubtreeIfNeeded()

    for x in [8, 55, width - 65, width - 5] {
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: kind, location: NSPoint(x: x, y: bounds.midY),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            panel.sendEvent(event)
        }
    }
    #expect(presses == 4)
    #expect(!panel.isKeyWindow)
}

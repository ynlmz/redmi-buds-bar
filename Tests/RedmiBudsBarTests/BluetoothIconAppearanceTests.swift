import AppKit
import SwiftUI
import Testing
@testable import RedmiBudsBar

@MainActor private struct AppearanceFixture {
    let suite = "appearance-test-" + UUID().uuidString
    let defaults: UserDefaults
    let store: BluetoothIconAppearanceStore

    init() {
        defaults = UserDefaults(suiteName: suite)!
        store = BluetoothIconAppearanceStore(defaults: defaults)
    }

    func cleanup() { defaults.removePersistentDomain(forName: suite) }
}

@Test func appearanceStateDoesNotConfuseOtherBluetoothDevicesWithEarbuds() {
    #expect(BluetoothIconState(powerOn: true, hasConnectedBuds: false) == .idle)
    #expect(BluetoothIconState(powerOn: true, hasConnectedBuds: true) == .connected)
    #expect(BluetoothIconState(powerOn: false, hasConnectedBuds: true) == .poweredOff)
    #expect(BluetoothIconState(powerOn: nil, hasConnectedBuds: true) == nil)
}

@Test @MainActor func appearanceDefaultsAreSystemAndTheTwoPoweredOnLooksMatch() {
    let f = AppearanceFixture(); defer { f.cleanup() }
    #expect(f.store.value == .default)
    #expect(f.store.value.size == .system)
    #expect(f.store.value.look(for: .connected) == f.store.value.look(for: .idle))
    #expect(f.store.value.look(for: .connected) == .init(glyph: .plain, ink: .palette(.system)))
    #expect(f.store.value.look(for: .poweredOff) == .init(glyph: .slash, ink: .palette(.system)))
    #expect(f.defaults.object(forKey: BluetoothIconAppearanceStore.key) == nil)
}

@Test @MainActor func appearanceCustomStartsWithColorfulAndRetainsEditsAcrossStylesAndLaunches() {
    let f = AppearanceFixture(); defer { f.cleanup() }
    f.store.selectStyle(.colorful)
    let stock = BluetoothIconState.allCases.map(f.store.value.look)
    #expect(f.store.value.look(for: .connected).ink == .palette(.green))
    #expect(f.store.value.look(for: .idle).ink.isTemplate)
    #expect(f.store.value.look(for: .poweredOff) == .init(glyph: .slash, ink: .palette(.gray)))

    f.store.selectStyle(.custom)
    #expect(BluetoothIconState.allCases.map(f.store.value.look) == stock)
    let color = BluetoothIconInk.rgb(.init(red: 44, green: 100, blue: 172))
    f.store.setGlyph(.dot, for: .connected)
    f.store.setInk(color, for: .connected)
    f.store.selectSize(.large)
    let edited = f.store.value
    #expect(edited.look(for: .idle) == stock[1] && edited.look(for: .poweredOff) == stock[2])

    f.store.selectStyle(.system)
    f.store.setInk(.palette(.orange), for: .connected) // no edits in System or Colorful
    f.store.selectStyle(.colorful)
    #expect(BluetoothIconState.allCases.map(f.store.value.look) == stock)
    #expect(f.store.value.size == .large)
    let reopened = BluetoothIconAppearanceStore(defaults: f.defaults)
    reopened.selectStyle(.custom)
    #expect(reopened.value == edited)
}

@Test @MainActor func appearanceResetOnlyChangesAppearanceAndInvalidPreferencesFallBack() {
    let f = AppearanceFixture(); defer { f.cleanup() }
    f.defaults.set(MenuBarIconStyle.bluetooth.rawValue, forKey: MenuBarIconStyle.defaultsKey)
    f.defaults.set(MenuBarBatteryStyle.off.rawValue, forKey: MenuBarBatteryStyle.defaultsKey)
    f.defaults.set(true, forKey: Blueutil.preferenceKey)
    f.defaults.set(Data([1, 2]), forKey: ShortcutAction.noiseMode.defaultsKey)
    f.store.selectStyle(.custom)
    f.store.setInk(.palette(.blue), for: .idle)
    f.store.selectSize(.slightlyLarger)
    f.store.reset()
    #expect(f.store.value == .default)
    #expect(BluetoothIconAppearanceStore(defaults: f.defaults).value == .default)
    #expect(f.defaults.object(forKey: BluetoothIconAppearanceStore.key) == nil)
    #expect(f.defaults.string(forKey: MenuBarIconStyle.defaultsKey) == MenuBarIconStyle.bluetooth.rawValue)
    #expect(MenuBarBatteryStyle.read(from: f.defaults) == .off)
    #expect(f.defaults.bool(forKey: Blueutil.preferenceKey))
    #expect(f.defaults.data(forKey: ShortcutAction.noiseMode.defaultsKey) == Data([1, 2]))

    for data in [Data([0xff]), Data(repeating: 1, count: 20_000), Data(#"{"style":"experimental","size":"huge"}"#.utf8)] {
        f.defaults.set(data, forKey: BluetoothIconAppearanceStore.key)
        #expect(BluetoothIconAppearanceStore(defaults: f.defaults).value == .default)
    }
}

@Test func appearanceColorConversionIsOpaqueAndBounded() throws {
    let bright = NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 0.2)
    let stored = try #require(BluetoothIconRGB(color: bright))
    #expect(stored == .init(red: 255, green: 128, blue: 0))
    #expect(stored.nsColor.alphaComponent == 1)
    let invalid = Data(#"{"red":600,"green":10,"blue":10}"#.utf8)
    #expect((try? JSONDecoder().decode(BluetoothIconRGB.self, from: invalid)) == nil)
}

@Test @MainActor func appearanceNativeColorPanelRoutesOnlyRealSelectionsAndCancelsQueuedOpening() async throws {
    var window: NSColorPanel?
    var edits: [BluetoothIconRGB] = []
    let coordinator = BluetoothAppearanceColorPanel(orderPanel: { window = $0 })
    defer { coordinator.dismiss() }

    coordinator.presentAfterClosingPopover(color: .red) { edits.append($0) }
    coordinator.dismiss() // dismissing the accessory panel invalidates the pending color window
    try await Task.sleep(for: .milliseconds(25))
    #expect(window == nil && edits.isEmpty)

    coordinator.presentAfterClosingPopover(color: .red) { edits.append($0) }
    let deadline = ContinuousClock.now + .seconds(1)
    while window == nil && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
    let panel = try #require(window)
    #expect(!panel.isVisible && !panel.showsAlpha && panel.isContinuous)
    #expect(edits.isEmpty) // opening preselects red without persisting it as a custom color
    panel.color = NSColor(srgbRed: 0, green: 0.5, blue: 1, alpha: 1)
    _ = NSApplication.shared.sendAction(NSSelectorFromString("colorChanged:"), to: coordinator, from: panel)
    #expect(edits.last == .init(red: 0, green: 128, blue: 255))

    coordinator.dismiss()
    let count = edits.count
    panel.color = .black
    _ = NSApplication.shared.sendAction(NSSelectorFromString("colorChanged:"), to: coordinator, from: panel)
    #expect(edits.count == count)
}

@Test func appearanceGeometryScalesTheGlyphRingDiameterAndBothStrokesTogether() {
    let system = BluetoothIconGeometry(.system)
    #expect(system.glyphOpticalBounds == NSSize(width: 8.5, height: 14))
    #expect(BluetoothIconGeometry(.slightlyLarger).scale > system.scale)
    #expect(BluetoothIconGeometry(.large).scale > BluetoothIconGeometry(.slightlyLarger).scale)
    for size in BluetoothIconSize.allCases {
        let geometry = BluetoothIconGeometry(size)
        let ratio = size.scale
        #expect(geometry.glyphOpticalBounds.width == system.glyphOpticalBounds.width * ratio)
        #expect(geometry.glyphOpticalBounds.height == system.glyphOpticalBounds.height * ratio)
        #expect(geometry.ringDiameter == system.ringDiameter * ratio)
        #expect(geometry.ringTrackWidth == system.ringTrackWidth * ratio)
        #expect(geometry.ringProgressWidth == system.ringProgressWidth * ratio)
        #expect(geometry.ringDiameter + geometry.ringProgressWidth < geometry.canvas.width)
    }
}

@MainActor private func iconBitmap(_ image: NSImage, scale: CGFloat = 2) throws -> NSBitmapImageRep {
    let w = Int(ceil(image.size.width * scale))
    let h = Int(ceil(image.size.height * scale))
    let context = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    image.draw(in: NSRect(x: (CGFloat(w) / scale - image.size.width) / 2,
                          y: (CGFloat(h) / scale - image.size.height) / 2,
                          width: image.size.width, height: image.size.height))
    NSGraphicsContext.restoreGraphicsState()
    return try NSBitmapImageRep(cgImage: #require(context.makeImage()))
}

private func inkBounds(_ bitmap: NSBitmapImageRep, alpha: CGFloat = 0.55) throws -> CGRect {
    var x0 = bitmap.pixelsWide, x1 = -1, y0 = bitmap.pixelsHigh, y1 = -1
    for y in 0..<bitmap.pixelsHigh {
        for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > alpha {
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
        }
    }
    try #require(x1 >= x0 && y1 >= y0)
    return CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
}

@Test @MainActor func appearanceRendersActualTemplateOpticsWithoutStretchingWhenBatteryRingAppears() throws {
    let look = BluetoothIconLook()
    var previous = CGSize.zero
    let output = ProcessInfo.processInfo.environment["RBB_APPEARANCE_RENDER_DIR"].map(URL.init(fileURLWithPath:))
    if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
    for size in BluetoothIconSize.allCases {
        let image = BluetoothIconRenderer.makeImage(look: look, size: size, ringPercent: nil)
        let withRing = BluetoothIconRenderer.makeImage(look: look, size: size, ringPercent: 72)
        #expect(image.isTemplate && withRing.isTemplate)
        #expect(image.size == withRing.size) // stable layout when battery data appears/disappears

        let mask = try iconBitmap(image)
        let plain = try inkBounds(mask)
        let expected = BluetoothIconGeometry(size).glyphOpticalBounds
        #expect(abs(plain.width / 2 - expected.width) <= 1.3)
        #expect(abs(plain.height / 2 - expected.height) <= 1.3)
        #expect(plain.width > previous.width && plain.height > previous.height)
        previous = plain.size

        let ring = try iconBitmap(withRing)
        for y in Int(plain.minY)..<Int(plain.maxY) {
            for x in Int(plain.minX)..<Int(plain.maxX) {
                let alpha = mask.colorAt(x: x, y: y)?.alphaComponent ?? 0
                if alpha > 0.55 {
                    let poweredAlpha = ring.colorAt(x: x, y: y)?.alphaComponent ?? 0
                    #expect(abs(alpha - poweredAlpha) < 0.012)
                }
            }
        }
        if let output {
            for (label, bitmap) in [("off", mask), ("ring", ring)] {
                let data = try #require(bitmap.representation(using: .png, properties: [:]))
                try data.write(to: output.appendingPathComponent("glyph-\(size.rawValue)-\(label).png"))
            }
        }
    }
}

@Test @MainActor func appearanceRendererKeepsDistinctGlyphsAndDoesNotTintTheBackground() throws {
    let dot = BluetoothIconRenderer.makeImage(look: .init(glyph: .dot, ink: .palette(.system)),
                                             size: .system, ringPercent: nil)
    let slash = BluetoothIconRenderer.makeImage(look: .init(glyph: .slash, ink: .palette(.system)),
                                               size: .system, ringPercent: nil)
    let plain = BluetoothIconRenderer.makeImage(look: .init(), size: .system, ringPercent: nil)
    let plainBounds = try inkBounds(iconBitmap(plain))
    let dotBounds = try inkBounds(iconBitmap(dot))
    let slashBounds = try inkBounds(iconBitmap(slash))
    #expect(dot.isTemplate && slash.isTemplate)
    #expect(dot.size == slash.size && slash.size == plain.size)
    #expect(dotBounds.maxX > plainBounds.maxX)
    #expect(slashBounds.minX < plainBounds.minX && slashBounds.maxX > plainBounds.maxX)

    let colored = BluetoothIconRenderer.makeImage(look: .init(ink: .rgb(.init(red: 15, green: 143, blue: 70))),
                                                 size: .system, ringPercent: nil)
    let pixels = try iconBitmap(colored)
    #expect(!colored.isTemplate)
    #expect(try inkBounds(pixels) == plainBounds)
    #expect(pixels.colorAt(x: 0, y: 0)?.alphaComponent == 0)
    var colorPixels = 0
    for y in 0..<pixels.pixelsHigh {
        for x in 0..<pixels.pixelsWide {
            if let rgb = pixels.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), rgb.alphaComponent > 0.7 {
                #expect(rgb.greenComponent > rgb.redComponent + 0.15 && rgb.greenComponent > rgb.blueComponent + 0.15)
                colorPixels += 1
            }
        }
    }
    #expect(colorPixels > 30)
}

@Test func appearanceTranslationKeysPreserveAllStateAndControlLabels() throws {
    let resources = try #require(Localizer.resourceBundle())
    let keys = ["Appearance…", "Bluetooth icon appearance", "Changes appear in the menu bar as you make them.",
                "Live preview", "Style", "Icon size", "System", "Colorful", "Custom", "System size", "Slightly larger",
                "Large", "Customize each state", "Reset appearance", "Earbuds connected", "Earbuds not connected",
                "Bluetooth off", "Plain", "Dotted", "Slashed", "Color", "Green", "Blue", "Purple", "Orange",
                "Red", "Gray", "Color for %@", "Symbol for %@", "Custom color", "Custom color…", "%@, %@"]
    for code in Localizer.supported {
        let path = try #require(resources.path(forResource: code, ofType: "lproj"))
        let localized = try #require(Bundle(path: path))
        for key in keys {
            let value = localized.localizedString(forKey: key, value: "MISSING_VALUE", table: nil)
            #expect(value != "MISSING_VALUE")
            #expect(value.components(separatedBy: "%@").count == key.components(separatedBy: "%@").count)
        }
    }
}

@MainActor private func nativePanelBitmap<Content: View>(_ content: Content, scheme: ColorScheme) throws -> NSBitmapImageRep {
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

@Test(requiresPanelRendering) @MainActor func appearanceSettingsRenderAllThemesAndLanguagesAtPanelWidth() async throws {
    let localizer = Localizer.shared; let original = localizer.choice
    defer { localizer.choice = original }
    let fixture = AppearanceFixture(); defer { fixture.cleanup() }
    let colorPanel = BluetoothAppearanceColorPanel()
    let output = ProcessInfo.processInfo.environment["RBB_APPEARANCE_RENDER_DIR"].map(URL.init(fileURLWithPath:))
    if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
    for language in [Localizer.Choice.english, .turkish, .spanish] {
        localizer.choice = language
        for scheme in [ColorScheme.light, .dark] {
            let appearance = scheme == .dark ? "dark" : "light"
            let fill = scheme == .dark ? Color(white: 0.14) : Color(white: 0.97)
            for style in BluetoothIconStyle.allCases {
                // Yield between AppKit renders so the app tests with independent timeouts
                // can make progress on the main actor. Each render is synchronous.
                await Task.yield()
                localizer.choice = language
                fixture.store.reset()
                fixture.store.selectStyle(style)
                if style == .custom {
                    fixture.store.selectSize(.large)
                    fixture.store.setInk(.rgb(.init(red: 83, green: 140, blue: 250)), for: .connected)
                    fixture.store.setGlyph(.dot, for: .connected)
                }
                let content = BluetoothAppearanceSettings(store: fixture.store,
                                                          batteryStyle: style == .system ? .off : .ring,
                                                          colorPanel: colorPanel)
                    .padding(14).frame(width: Theme.panelWidth).fixedSize(horizontal: false, vertical: true)
                    .background(fill).environment(\.colorScheme, scheme).environment(\.locale, localizer.locale)
                let image = try nativePanelBitmap(content, scheme: scheme)
                #expect(image.size.width == Theme.panelWidth)
                #expect((170..<510).contains(Int(image.size.height)))
                if let output {
                    let png = try #require(image.representation(using: .png, properties: [:]))
                    try png.write(to: output.appendingPathComponent("\(language.rawValue)-\(appearance)-\(style.rawValue).png"))
                }
            }
        }
    }
}

@Test(requiresPanelRendering) @MainActor func appearanceLinkOnlyOccupiesRoomForBluetoothAndReturnsToSettings() throws {
    #expect(BudsPanelPage.appearance.back == .settings)
    let primary = MenuBarIconSetting(style: .constant(.earbuds), openAppearance: {})
        .frame(width: Theme.panelWidth - 52)
    let bluetooth = MenuBarIconSetting(style: .constant(.bluetooth), openAppearance: {})
        .frame(width: Theme.panelWidth - 52)
    let primaryImage = try #require(ImageRenderer(content: primary).cgImage)
    let bluetoothImage = try #require(ImageRenderer(content: bluetooth).cgImage)
    #expect(bluetoothImage.height > primaryImage.height + 15)
}

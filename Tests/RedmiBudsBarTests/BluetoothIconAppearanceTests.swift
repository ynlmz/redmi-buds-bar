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

@Test @MainActor func appearanceColorEditorAppliesOnlyCompleteHexAndKeepsOtherStates() throws {
    let f = AppearanceFixture(); defer { f.cleanup() }
    f.store.selectStyle(.custom)
    let original = f.store.value
    var draft = BluetoothIconColorDraft(rgb: .init(red: 21, green: 180, blue: 90))
    func type(_ raw: String) {
        if let rgb = draft.typeHex(raw) { f.store.setInk(.rgb(rgb), for: .connected) }
    }

    for invalid in ["", "#F", "#12345", "#FFFFFF77", "###FFFFFF", "#ABZZ01", "0xFF0066", "😀😀😀😀😀😀"] {
        type(invalid)
        #expect(!draft.isValidHex)
        #expect(f.store.value == original)
    }
    type("  #1a38fE  ")
    #expect(draft.isValidHex)
    #expect(draft.hsv.rgb.hex == "#1A38FE")
    #expect(f.store.value.look(for: .connected).ink == .rgb(.init(red: 26, green: 56, blue: 254)))
    #expect(f.store.value.look(for: .idle) == original.look(for: .idle))
    #expect(f.store.value.look(for: .poweredOff) == original.look(for: .poweredOff))
    #expect(BluetoothIconAppearanceStore(defaults: f.defaults).value == f.store.value)
    type(String(repeating: "F", count: 2_000))
    #expect(!draft.isValidHex && draft.hex.count <= 24)
    #expect(f.store.value.look(for: .connected).ink == .rgb(.init(red: 26, green: 56, blue: 254)))
}

@Test func appearanceColorEditorSlidersRoundTripAndResynchronizeHex() {
    let inputs = ["#000000", "#FFFFFF", "#34C759", "#007AFF", "#FF00FF", "#B0B0B0", "#123456", "#FF8000"]
    for input in inputs {
        if let rgb = BluetoothIconRGB(hex: input) { #expect(BluetoothIconHSV(rgb: rgb).rgb.hex == input) }
        else { Issue.record("Could not parse \\(input)") }
    }
    var draft = BluetoothIconColorDraft(rgb: .init(red: 128, green: 128, blue: 128))
    #expect(draft.adjust(.hue, to: 1.0 / 3) == nil) // gray can remember a hue without overwriting a preset
    #expect(draft.adjust(.saturation, to: 1)?.hex == "#008000")
    #expect(draft.adjust(.brightness, to: 2)?.hex == "#00FF00")
    #expect(draft.adjust(.brightness, to: 5) == nil) // clamped
    #expect(draft.hex == "#00FF00")
    #expect(draft.typeHex("0000ff")?.hex == "#0000FF")
    #expect(abs(draft.value(for: .hue) - 2.0 / 3) < 0.001)
    #expect(draft.adjust(.hue, to: 1)?.hex == "#FF0000")
    #expect(draft.typeHex("#notyet") == nil)
    #expect(draft.adjust(.brightness, to: 0)?.hex == "#000000")
    #expect(draft.isValidHex && draft.hex == "#000000")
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
        #expect(geometry.stemWidth == system.stemWidth * ratio)
        #expect(geometry.diagonalWidth == system.diagonalWidth * ratio)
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

@Test @MainActor func appearanceGlyphHasNativeWeightAndEqualRingClearancesAtEverySize() throws {
    for size in BluetoothIconSize.allCases {
        for glyph in BluetoothIconGlyph.allCases {
            let look = BluetoothIconLook(glyph: glyph)
            let image = BluetoothIconRenderer.makeImage(look: look, size: size, ringPercent: nil)
            let full = BluetoothIconRenderer.makeImage(look: look, size: size, ringPercent: 100)
            let pixels = try iconBitmap(image)
            let glyphBounds = try inkBounds(pixels, alpha: 0.55)
            let ringBounds = try inkBounds(iconBitmap(full), alpha: 0.55)
            let north = glyphBounds.minY - ringBounds.minY
            let south = ringBounds.maxY - glyphBounds.maxY
            let west = glyphBounds.minX - ringBounds.minX
            let east = ringBounds.maxX - glyphBounds.maxX
            #expect(min(north, south, west, east) > 0)
            #expect(abs(north - south) <= 1 && abs(west - east) <= 1)
            if size == .system && glyph == .plain {
                #expect(abs(glyphBounds.height - 28) <= 1)
                #expect(abs(glyphBounds.width - 17) <= 1)
                // Prior template had ~151/134 lit pixels at comparable
                // respective thresholds on the same screen; native ~188/177.
                func count(above cutoff: CGFloat) -> Int {
                    (0..<pixels.pixelsHigh).reduce(0) { result, y in
                        result + (0..<pixels.pixelsWide).count {
                            (pixels.colorAt(x: $0, y: y)?.alphaComponent ?? 0) >= cutoff
                        }
                    }
                }
                #expect((176...201).contains(count(above: 125.0 / 229)))
                #expect((165...190).contains(count(above: 153.0 / 229)))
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
                "Red", "Gray", "Color for %@", "Symbol for %@", "Custom color", "%@, %@", "Hue", "Saturation",
                "Brightness", "Hex color", "Done", "Reset color", "Enter six hexadecimal digits, such as #34C759."]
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
    let output = ProcessInfo.processInfo.environment["RBB_APPEARANCE_RENDER_DIR"].map(URL.init(fileURLWithPath:))
    if let output { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) }
    for language in [Localizer.Choice.english, .turkish, .spanish] {
        localizer.choice = language
        for scheme in [ColorScheme.light, .dark] {
            let appearance = scheme == .dark ? "dark" : "light"
            let fill = scheme == .dark ? Color(white: 0.14) : Color(white: 0.97)
            let variants: [(name: String, style: BluetoothIconStyle, editing: BluetoothIconState?)] = [
                ("system", .system, nil), ("colorful", .colorful, nil), ("custom", .custom, nil), ("editing", .custom, .connected)
            ]
            for variant in variants {
                let style = variant.style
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
                                                          initiallyEditing: variant.editing)
                    .padding(14).frame(width: Theme.panelWidth).fixedSize(horizontal: false, vertical: true)
                    .background(fill).environment(\.colorScheme, scheme).environment(\.locale, localizer.locale)
                let image = try nativePanelBitmap(content, scheme: scheme)
                #expect(image.size.width == Theme.panelWidth)
                #expect((170..<720).contains(Int(image.size.height)))
                if let output {
                    let png = try #require(image.representation(using: .png, properties: [:]))
                    try png.write(to: output.appendingPathComponent("\(language.rawValue)-\(appearance)-\(variant.name).png"))
                }
            }
        }
    }
}

/// Send events to this transparent test window only, never to the user's session.
@Test(requiresPanelRendering) @MainActor func appearanceInlineEditorHandlesActualClicksInTheSamePanel() async throws {
    _ = NSApplication.shared
    let f = AppearanceFixture(); defer { f.cleanup() }
    let localizer = Localizer.shared, originalLanguage = localizer.choice
    localizer.choice = .english
    defer { localizer.choice = originalLanguage }
    f.store.selectStyle(.custom)
    f.store.selectSize(.large)
    f.store.setGlyph(.dot, for: .connected)
    let reference = f.store.value
    let height: CGFloat = 730
    let content = BluetoothAppearanceSettings(store: f.store, batteryStyle: .ring)
        .padding(14).frame(width: Theme.panelWidth, height: height, alignment: .topLeading)
        .environment(\.locale, Locale(identifier: "en")).environment(\.colorScheme, .light)
    let host = NSHostingView(rootView: content)
    let frame = NSRect(x: 0, y: 0, width: Theme.panelWidth, height: height)
    let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
    window.contentView = host
    window.appearance = NSAppearance(named: .aqua)
    host.frame = frame
    window.animationBehavior = .none
    window.setFrameOrigin(NSPoint(x: -4_000, y: -4_000))
    window.alphaValue = 0
    window.orderFront(nil)
    defer { window.orderOut(nil) }

    func click(_ x: CGFloat, _ yFromTop: CGFloat) throws {
        localizer.choice = .english
        host.layoutSubtreeIfNeeded()
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: kind, location: NSPoint(x: x, y: height - yFromTop),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }

    func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(1)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(condition())
    }

    // Controls as laid out by the real 354pt Appearance settings view.
    try click(315, 342) // connected color swatch
    try await Task.sleep(for: .milliseconds(50))
    #expect(f.store.value == reference) // opening is not a preference edit
    try click(106, 409) // Blue preset in the inline editor
    try await waitUntil { f.store.value.look(for: .connected).ink == .palette(.blue) }
    #expect(f.store.value.look(for: .idle) == reference.look(for: .idle))
    #expect(f.store.value.look(for: .poweredOff) == reference.look(for: .poweredOff))
    try click(289, 381) // Reset color, without resetting shape/size/other states
    try await waitUntil { f.store.value == reference }
    try click(294, 513) // Done
    try await Task.sleep(for: .milliseconds(50))
    try click(106, 409) // the editor/preset is no longer here
    try await Task.sleep(for: .milliseconds(50))
    #expect(f.store.value == reference)
    #expect(window.alphaValue == 0 && !window.isKeyWindow)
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

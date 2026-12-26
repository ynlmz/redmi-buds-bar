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
    #expect(draft.rgb.hex == "#1A38FE")
    #expect(f.store.value.look(for: .connected).ink == .rgb(.init(red: 26, green: 56, blue: 254)))
    #expect(f.store.value.look(for: .idle) == original.look(for: .idle))
    #expect(f.store.value.look(for: .poweredOff) == original.look(for: .poweredOff))
    #expect(BluetoothIconAppearanceStore(defaults: f.defaults).value == f.store.value)
    type(String(repeating: "F", count: 2_000))
    #expect(!draft.isValidHex && draft.hex.count <= 24)
    #expect(f.store.value.look(for: .connected).ink == .rgb(.init(red: 26, green: 56, blue: 254)))
}

@Test func appearanceColorPlaneMapsHorizontalHueAndVerticalLightness() throws {
    for (x, color) in [(0.0, "#FF0000"), (1.0 / 6, "#FFFF00"), (2.0 / 6, "#00FF00"), (0.5, "#00FFFF"),
                      (4.0 / 6, "#0000FF"), (5.0 / 6, "#FF00FF"), (1.0, "#FF0000")] {
        let point = BluetoothIconPlanePoint(hue: x, lightness: 0.5)
        #expect(point.rgb.hex == color)
        #expect(point.offset(lightness: 0.5).rgb.hex == "#FFFFFF")
        #expect(point.offset(lightness: -0.5).rgb.hex == "#000000")
    }
    let size = CGSize(width: 200, height: 100)
    let location = CGPoint(x: 100, y: 25)
    let mapped = try #require(BluetoothIconPlanePoint(location: location, size: size))
    #expect(mapped.hue == 0.5 && mapped.lightness == 0.75)
    #expect(mapped.rgb.hex == "#80FFFF")
    #expect(mapped.location(in: size) == location)
    #expect(mapped.offset(hue: 0.3).lightness == mapped.lightness)
    #expect(mapped.offset(lightness: -0.5).hue == mapped.hue)
    #expect(BluetoothIconPlanePoint(location: CGPoint(x: -20, y: 400), size: size) == .init(hue: 0, lightness: 0))
    #expect(BluetoothIconPlanePoint(location: .zero, size: .zero) == nil)
    #expect(BluetoothIconPlanePoint(location: CGPoint(x: CGFloat.nan, y: 0), size: size) == nil)
}

@Test func appearanceColorPlaneDoesNotConvertExactHEXUntilDeliberateMovement() throws {
    let exact = try #require(BluetoothIconRGB(hex: "#75696C"))
    var draft = BluetoothIconColorDraft(rgb: exact)
    #expect(draft.rgb == exact && draft.hex == "#75696C")
    #expect(draft.point.rgb != exact) // projection isn't a forced gamut conversion
    #expect(draft.move(to: draft.point) == exact)
    #expect(draft.typeHex("#123456")?.hex == "#123456")
    #expect(draft.rgb.hex == "#123456")
    let next = draft.point.offset(hue: 0.08)
    #expect(draft.move(to: next) == next.rgb)
    #expect(draft.hex == next.rgb.hex)
    let hue = draft.point.hue
    #expect(draft.typeHex("#505050")?.hex == "#505050")
    #expect(draft.point.hue == hue) // neutral input doesn't jerk the thumb to the left.
}

@Test @MainActor func appearanceColorDragPreviewsWithoutPersistingAndCommitsOnlyItsState() throws {
    let f = AppearanceFixture(); defer { f.cleanup() }
    f.store.selectStyle(.custom)
    let baseline = f.store.value
    let initialData = try #require(f.defaults.data(forKey: BluetoothIconAppearanceStore.key))
    var updates = 0
    f.store.onColorPreviewChange = { updates += 1 }
    for n in 1...90 {
        let rgb = BluetoothIconRGB(red: UInt8(n), green: 145, blue: 88)
        f.store.previewColor(rgb, for: .connected)
        f.store.previewColor(rgb, for: .connected)
        #expect(f.store.displayedLook(for: .connected).ink == .rgb(rgb))
        #expect(f.store.displayedLook(for: .idle) == baseline.look(for: .idle))
        #expect(f.store.displayedLook(for: .poweredOff) == baseline.look(for: .poweredOff))
        #expect(f.store.value == baseline && f.defaults.data(forKey: BluetoothIconAppearanceStore.key) == initialData)
    }
    #expect(updates == 90)
    f.store.commitColorPreview(for: .idle) // cannot commit a different state's drag
    #expect(f.defaults.data(forKey: BluetoothIconAppearanceStore.key) == initialData)
    let final = BluetoothIconRGB(red: 90, green: 145, blue: 88)
    f.store.commitColorPreview(for: .connected)
    #expect(f.store.value.look(for: .connected).ink == .rgb(final))
    #expect(BluetoothIconAppearanceStore(defaults: f.defaults).value.look(for: .connected).customColor == final)

    let committed = f.defaults.data(forKey: BluetoothIconAppearanceStore.key)
    f.store.previewColor(.init(red: 220, green: 190, blue: 41), for: .connected)
    f.store.cancelColorPreview()
    #expect(f.store.displayedLook(for: .connected).ink == .rgb(final))
    #expect(f.defaults.data(forKey: BluetoothIconAppearanceStore.key) == committed)
}

@Test @MainActor func appearanceRetainsEachLegacyCustomColorAcrossPresetsAndResetIsScoped() throws {
    let f = AppearanceFixture(); defer { f.cleanup() }
    let exact = BluetoothIconRGB(red: 23, green: 81, blue: 59)
    var prior = BluetoothIconLooks.colorful
    prior.connected.ink = .rgb(exact) // data from 1.3.4 didn't have a remembered custom key
    let stored = BluetoothIconAppearance(style: .custom, size: .large, custom: prior)
    let data = try JSONEncoder().encode(stored)
    #expect(!String(decoding: data, as: UTF8.self).contains("savedCustom"))
    f.defaults.set(data, forKey: BluetoothIconAppearanceStore.key)
    let reopened = BluetoothIconAppearanceStore(defaults: f.defaults)
    #expect(reopened.value.look(for: .connected).customColor == exact)

    reopened.setInk(.palette(.blue), for: .connected)
    #expect(reopened.value.look(for: .connected).ink == .palette(.blue))
    #expect(reopened.value.look(for: .connected).customColor == exact)
    #expect(BluetoothIconAppearanceStore(defaults: f.defaults).value.look(for: .connected).customColor == exact)
    let other = BluetoothIconRGB(red: 133, green: 44, blue: 18)
    reopened.setInk(.rgb(other), for: .idle)
    reopened.resetInk(for: .connected)
    #expect(reopened.value.look(for: .connected) == BluetoothIconLooks.colorful.connected)
    #expect(reopened.value.look(for: .idle).customColor == other)
    #expect(reopened.value.size == .large)
}

@Test func appearanceGeometryScalesTheGlyphRingDiameterAndBothStrokesTogether() {
    let system = BluetoothIconGeometry(.system)
    #expect(system.glyphOpticalBounds == NSSize(width: 8.5, height: 14))
    #expect(system.canvas == NSSize(width: 19, height: 19))
    #expect(system.ringDiameter == 17.3)
    #expect(system.ringTrackWidth == 0.75)
    #expect(system.ringProgressWidth == 0.95)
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

@Test @MainActor func appearanceRingKeepsFaintTrackAndClockwiseNeutralFill() throws {
    // Sample the stroke center, away from antialiased edges and the glyph.
    let scale: CGFloat = 8
    for size in BluetoothIconSize.allCases {
        let radius = BluetoothIconGeometry(size).ringDiameter / 2 * scale
        for theme in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try #require(NSAppearance(named: theme))
            for level in [nil, 0, 50, 100] as [Int?] {
                let icon = BluetoothIconRenderer.makeImage(look: .init(ink: .palette(.green)), size: size,
                                                           ringPercent: level, previewAppearance: appearance)
                let pixels = try iconBitmap(icon, scale: scale)
                let center = CGFloat(pixels.pixelsWide) / 2
                for side in [-1.0, 1.0] as [CGFloat] {
                    let x = Int(center + side * radius)
                    let sample = try #require(pixels.colorAt(x: x, y: Int(center))?.usingColorSpace(.sRGB))
                    let filled = level == 100 || (level == 50 && side > 0)
                    if filled {
                        #expect(sample.alphaComponent > 0.75)
                        #expect(abs(sample.greenComponent - sample.redComponent) < 0.05)
                        #expect(theme == .darkAqua ? sample.redComponent > 0.7 : sample.redComponent < 0.3)
                    } else {
                        let opacity: CGFloat = level == nil ? 0 : 0.17
                        #expect(abs(sample.alphaComponent - opacity) < 0.01)
                    }
                }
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
    let keys = ["Bluetooth icon appearance", "Live preview", "Style", "Icon size", "System", "Colorful", "Custom", "System size", "Slightly larger",
                "Large", "Customize each state", "Reset appearance", "Earbuds connected", "Earbuds not connected",
                "Bluetooth off", "Plain", "Dotted", "Slashed", "Green", "Blue", "Purple", "Orange",
                "Red", "Gray", "Color for %@", "Symbol for %@", "Custom color", "%@, %@", "Hue", "Lightness",
                "Preset colors", "Custom color…", "Color plane", "Hex", "Use color", "Hex color", "Done", "Reset color",
                "Enter six hexadecimal digits, such as #34C759.",
                "Drag to change hue and lightness. Use arrow keys when focused."]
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
            let variants: [(name: String, style: BluetoothIconStyle, editing: BluetoothIconState?, showsPlane: Bool)] = [
                ("system", .system, nil, false), ("colorful", .colorful, nil, false), ("custom", .custom, nil, false),
                ("presets", .custom, .connected, false), ("plane", .custom, .connected, true)
            ]
            for variant in variants {
                let style = variant.style
                // Yield between AppKit renders so the app tests with independent timeouts
                // can make progress on the main actor. Each render is synchronous.
                // Those tests share the language, so hand it back while they run.
                localizer.choice = original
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
                                                          initiallyEditing: variant.editing,
                                                          initiallyShowsPlane: variant.showsPlane)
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
    let resetReference = f.store.value
    let original = try #require(BluetoothIconRGB(hex: "#75696C"))
    let precise = try #require(BluetoothIconRGB(hex: "#3B4457"))
    f.store.setInk(.rgb(original), for: .connected)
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

    func pointer(_ kind: NSEvent.EventType, _ x: CGFloat, _ yFromTop: CGFloat) throws {
        localizer.choice = .english
        host.layoutSubtreeIfNeeded()
        let event = try #require(NSEvent.mouseEvent(with: kind, location: NSPoint(x: x, y: height - yFromTop),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        window.sendEvent(event)
    }

    func click(_ x: CGFloat, _ yFromTop: CGFloat) throws {
        try pointer(.leftMouseDown, x, yFromTop)
        try pointer(.leftMouseUp, x, yFromTop)
    }

    func letViewSettle() async throws { try await Task.sleep(for: .milliseconds(65)) }
    func savedLook() -> BluetoothIconLook { f.store.value.look(for: .connected) }
    func displayedLook() -> BluetoothIconLook { f.store.displayedLook(for: .connected) }
    func savedBytes() -> Data? { f.defaults.data(forKey: BluetoothIconAppearanceStore.key) }

    func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(1)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(condition())
    }

    // Rows as laid out by the real 354pt Appearance settings view.
    let swatchRow: CGFloat = 287, resetRow: CGFloat = 314, presetRow: CGFloat = 342, customRow: CGFloat = 371
    let planeTop: CGFloat = 389, hexRow: CGFloat = 492
    try click(315, swatchRow) // connected color swatch
    try await letViewSettle()
    let originalBytes = savedBytes()
    try click(115, customRow) // open the plane from the separate Custom tile
    try await letViewSettle()
    #expect(savedLook().ink == .rgb(original))
    #expect(savedBytes() == originalBytes) // opening a muted HEX color never converts or saves it
    try click(306, planeTop + 47) // focus via the existing thumb without altering its exact HEX
    try await letViewSettle()
    #expect(savedLook().ink == .rgb(original) && savedBytes() == originalBytes)
    try click(115, customRow) // collapse just the Custom plane
    try await letViewSettle()
    try click(106, presetRow) // apply the ready Blue preset without entering the plane
    try await waitUntil { savedLook().ink == .palette(.blue) }
    #expect(savedLook().customColor == original) // restoreable independently of the ready palette
    let blueBytes = savedBytes()

    try click(115, customRow) // plane starts with the remembered Custom color, without applying it
    try await letViewSettle()
    #expect(savedBytes() == blueBytes)
    try click(300, hexRow) // Use color (recall exact HEX)
    try await waitUntil { savedLook().ink == .rgb(original) }

    try click(315, swatchRow)
    try await letViewSettle()
    try click(106, presetRow)
    try await waitUntil { savedLook().ink == .palette(.blue) }
    let beforeDrag = savedBytes()
    try click(115, customRow)
    try await letViewSettle()

    try pointer(.leftMouseDown, 150, planeTop + 33)
    try pointer(.leftMouseDragged, 175, planeTop + 33)
    try await waitUntil { displayedLook().ink != .palette(.blue) }
    let first = try #require(displayedLook().customColor)
    try pointer(.leftMouseDragged, 235, planeTop + 33)
    try await waitUntil { displayedLook().customColor != first }
    let horizontal = try #require(displayedLook().customColor)
    #expect(savedLook().ink == .palette(.blue) && savedBytes() == beforeDrag)
    let beforeHoriz = BluetoothIconPlanePoint(projecting: first)
    let afterHoriz = BluetoothIconPlanePoint(projecting: horizontal)
    #expect(abs(afterHoriz.lightness - beforeHoriz.lightness) < 0.01)
    #expect(afterHoriz.hue > beforeHoriz.hue + 0.1)
    try pointer(.leftMouseUp, 235, planeTop + 33)
    try await waitUntil { savedLook().ink == .rgb(horizontal) }
    let afterFirstSave = savedBytes()

    try pointer(.leftMouseDown, 235, planeTop + 33)
    try pointer(.leftMouseDragged, 235, planeTop + 60)
    try await waitUntil { displayedLook().customColor != horizontal }
    let vertical = try #require(displayedLook().customColor)
    let afterVert = BluetoothIconPlanePoint(projecting: vertical)
    #expect(abs(afterVert.hue - afterHoriz.hue) < 0.015)
    #expect(afterVert.lightness < afterHoriz.lightness - 0.2)
    #expect(savedBytes() == afterFirstSave)
    try pointer(.leftMouseUp, 235, planeTop + 60)
    try await waitUntil { savedLook().ink == .rgb(vertical) }
    #expect(savedBytes() != afterFirstSave)

    try click(105, hexRow) // native HEX input
    let fieldEditor = try #require(window.firstResponder as? NSTextView)
    let beforeHex = savedBytes()
    fieldEditor.insertText("#12Z", replacementRange: NSRange(location: 0, length: (fieldEditor.string as NSString).length))
    try await letViewSettle()
    #expect(savedBytes() == beforeHex)
    fieldEditor.insertText(precise.hex, replacementRange: NSRange(location: 0, length: (fieldEditor.string as NSString).length))
    try await waitUntil { savedLook().ink == .rgb(precise) }
    #expect(savedLook().customColor == precise)

    try click(289, resetRow) // Reset this color and its remembered Custom color only
    try await waitUntil { f.store.value == resetReference }
    try click(304, customRow) // Done
    try await letViewSettle()
    try click(106, presetRow) // the editor/preset is no longer here
    try await letViewSettle()
    #expect(f.store.value == resetReference)
    #expect(f.store.value.look(for: .idle) == reference.look(for: .idle))
    #expect(f.store.value.look(for: .poweredOff) == reference.look(for: .poweredOff))
    #expect(window.alphaValue == 0 && !window.isKeyWindow)
}

@Test(requiresPanelRendering) @MainActor func appearanceLinkOnlyOccupiesRoomForBluetoothAndReturnsToSettings() throws {
    #expect(PanelPage.appearance.parent == .settings)
    let primary = MenuBarIconSetting(style: .constant(.earbuds), appearance: .default, openAppearance: {})
        .frame(width: Theme.panelWidth - 52)
    let bluetooth = MenuBarIconSetting(style: .constant(.bluetooth), appearance: .default, openAppearance: {})
        .frame(width: Theme.panelWidth - 52)
    let primaryImage = try #require(ImageRenderer(content: primary).cgImage)
    let bluetoothImage = try #require(ImageRenderer(content: bluetooth).cgImage)
    #expect(bluetoothImage.height > primaryImage.height + 15)
}

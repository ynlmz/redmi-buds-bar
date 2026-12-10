# RedmiBudsBar

A macOS menu bar app for Xiaomi **REDMI Buds** earbuds. It shows battery levels (left, right, case), switches
the noise mode, and exposes the settings your model supports: equalizer presets, custom equalizer curves,
gestures, find my earbuds and more. It lives only in the menu bar (no Dock icon).

This is an unofficial fork of [ChristianVeneko/RedmiBudsBar](https://github.com/ChristianVeneko/redmi-buds-bar).

<img src="assets/AppIcon.svg" alt="RedmiBudsBar app icon" width="96">
<img src="docs/screenshot.png" alt="RedmiBudsBar connected to Redmi Buds 6 Lite, showing three noise modes and battery levels" width="354">

## Supported models

Capabilities per model are ported from [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge)'s
REDMI Buds support. The app only shows the controls a model supports. Unknown "Redmi Buds ..." names fall back
to a minimal set (battery and noise mode).

| Model | Status |
| --- | --- |
| REDMI Buds 8 | Tested on hardware |
| REDMI Buds 8 Active | Untested (protocol shared with Gadgetbridge) |
| Redmi Buds 6 Pro | Untested (protocol shared with Gadgetbridge) |
| Redmi Buds 6 | Untested (protocol shared with Gadgetbridge) |
| Redmi Buds 6 Active | Untested (protocol shared with Gadgetbridge) |
| Redmi Buds 6 Lite | Connection, three noise modes, EQ preset and custom curve readback tested on hardware |
| Redmi Buds 5 Pro | Untested (protocol shared with Gadgetbridge) |
| Redmi Buds 4 Active | Untested (protocol shared with Gadgetbridge) |
| Redmi Buds 3 Pro | Untested (protocol shared with Gadgetbridge) |
| Other "Redmi Buds ..." | Generic fallback, untested |

REDMI Buds 8 is modelled as the Buds 8 Active capability set plus noise control, which was confirmed on hardware.
If you test another model, please open an issue with the result.

## Features

- Battery levels for left, right and case, with a charging indicator
- Noise mode (Off / Noise cancelling / Transparency) and level, where the model supports it
- Press ⌘1 for noise cancelling, ⌘2 for transparency, or ⌘3 to turn both off while the Sound panel is open
- [Optional global shortcut](#optional-global-keyboard-shortcut) to toggle Noise Cancelling and Transparency
- Equalizer: the model's firmware presets, plus app-defined custom curves (Bass Boost+, ASMR, Vocal clarity,
  Night) on models with a custom equalizer
- Find my earbuds (left / right), wearing detection and other toggles the earbuds report
- Gesture configuration (tap actions, long-press cycle)
- English, Spanish, and Turkish, switchable live or matched to the system language
- Optional low battery notification (below 15%)
- Launch at login (enabled on first run)
- A device picker in Settings when several REDMI Buds are paired

## Requirements

- macOS 14 or later, Apple Silicon or Intel (releases are universal binaries)
- The earbuds must be paired with the Mac **and connected** to it

## Install from Releases

1. Download `RedmiBudsBar-<version>.zip` and `SHA256SUMS.txt` from [this fork’s Releases](https://github.com/ynlmz/redmi-buds-bar/releases).
2. Optional: verify the ZIP with `shasum -a 256 -c SHA256SUMS.txt` from the directory containing both files.
3. Unzip the app and move `RedmiBudsBar.app` to `/Applications`.
4. The preview is ad-hoc signed and not notarized by Apple. If macOS blocks it, follow Apple’s
   [instructions to open an app from an unidentified developer](https://support.apple.com/guide/mac-help/mh40616/mac).
5. Allow Bluetooth access when macOS asks.

## Optional: Global keyboard shortcut

The shortcut is off by default. Go to **Settings → Global noise mode shortcut** and choose
**Record shortcut**, then press a character key with Control, Option, or Command (Shift is
optional). Use **Change…** to record a new combination, **Clear** to remove it, or
**Cancel** / Escape to keep the previous one.

While the app is running and the earbuds are connected, the shortcut toggles Noise Cancelling
and Transparency on models that support both, even with the panel closed or menu bar icon hidden.
If the current mode is Off, the first press switches to Noise Cancelling. A brief confirmation
appears after the earbuds report the new mode.

## Set a custom equalizer

On models with custom EQ, click the pencil next to **Active preset** in the **Equalizer**.
The editor shows the preset’s name. Changes to its ten bands (−6 to +6 dB) go straight to the
earbuds, and **Reset** restores the curve or built-in preset you opened. For built-in presets,
the sliders start flat because the earbuds don’t expose their factory curves; the first edit
switches to the custom slot. The earbuds store one custom curve at a time.

Under **Custom presets → More presets**, try **Rock**, **Pop**, **Acoustic**, or **Electronic**.
Click the **More presets** row to expand it. Its pencil opens a local copy; changing or saving
that copy does not affect the earbuds. Use **Save as preset…** to keep the curve in **My presets**
on this Mac, then select the saved preset when you want to apply it.

### Genre preset tuning

The four genre curves are adapted from the [Android Open Source Project's five-band software presets](https://android.googlesource.com/platform/frameworks/av/+/f9446570e63522cabda2c7f77af0c8b5140e5222/media/libeffects/lvm/wrapper/Aidl/BundleTypes.h#54).
They are listening starting points, not official Xiaomi settings or calibration curves for a specific earbud model.

The source bands are centered at 60, 230, 910, 3,600, 14,000 Hz. To adapt them, the app's
ten band gains were calculated by interpolating on a logarithmic frequency scale, holding
the nearest source gain outside that range, halving the dB values, and rounding to the nearest
whole dB (ties away from zero). This maps gain settings, not the original filters' acoustic response.

Band centers are in Hz; gains are in dB.

| Preset | AOSP reference | 62 | 125 | 250 | 500 | 1,000 | 2,016 | 4,000 | 8,000 | 12,000 | 16,000 |
| :-- | :-- | --: | --: | --: | --: | --: | --: | --: | --: | --: | --: |
| Rock | Rock | +2 | +2 | +1 | 0 | 0 | +1 | +2 | +2 | +2 | +3 |
| Pop | Pop | 0 | 0 | +1 | +2 | +2 | +1 | 0 | 0 | −1 | −1 |
| Acoustic | Folk | +1 | +1 | 0 | 0 | 0 | +1 | +1 | 0 | 0 | −1 |
| Electronic | Dance | +3 | +1 | 0 | +1 | +1 | +2 | +2 | +1 | +1 | +1 |

## Choose a menu bar icon

Open **Settings → Menu bar icon** and choose **Earbuds** or **Bluetooth**. The Bluetooth
icon is gray and slashed when the radio is off, white when it is on, and green when a
paired Bluetooth device is connected. Native Bluetooth mode does not need Hammerspoon
or blueutil. The icon reacts to macOS Bluetooth power events, as well as connection
changes, wake, and click. It checks power every 30 seconds only when power events are
unavailable. Background reconnect checks pause while connected and back off while the
earbuds are away.

Click the Bluetooth icon to open the buds panel while your REDMI Buds are connected.
Right-click the Bluetooth icon to show connected devices first and other paired devices below.
Option-click or click while the buds are disconnected to reach the same menu.
Connect or disconnect supported Classic audio devices directly from their rows; keyboards,
mice and other unsupported devices are listed without connection controls. This manages
the Bluetooth link, not the Mac's selected audio output. Use **Open Bluetooth Settings**
for pairing, forgetting devices, and changing Bluetooth power. The earbuds button returns to the buds panel.

The panel shows Bluetooth power as read-only by default. If you already have a trusted
Homebrew installation of blueutil, you can enable **Experimental Bluetooth power control**
in the app settings to add a manual power action. Blueutil's Bluetooth power mechanism is
not a public macOS API and may stop working after an update. The app does not install it
or run it in the background. Turning Bluetooth off requires confirmation because it
disconnects all Bluetooth devices. The Bluetooth Settings link remains available.
For either icon style, set **Menu bar battery** to **Thin ring**, **Percentage**, or **Off**.
The ring fits around the original Bluetooth artwork without resizing the glyph.
The ring or number shows the lower of the reported earbud levels. Hover over the icon for
individual readings, including the case when it reports a level.

## Optional: Hammerspoon integration

RedmiBudsBar still works on its own. To reuse another menu bar item, wire its
click handler to the panel URL below. The URL toggles the existing panel; it
does not change Bluetooth, noise, or EQ settings.

Pass the item's rectangle in screen points, measured from the top-left of
the primary display (secondary displays can have negative coordinates):

```lua
local function toggleBudsPanel(frame)
    local app = "/Applications/RedmiBudsBar.app"
    local url = ("redmibudsbar://toggle-panel?x=%d&y=%d&w=%d&h=%d"):format(
        math.floor(frame.x), math.floor(frame.y), math.ceil(frame.w), math.ceil(frame.h))
    local task = hs.task.new("/usr/bin/open", nil, { "-g", "-a", app, url })
    if task then task:start() end
end
```

Call this with the frame of your menu bar item. With `hs.menubar`, a menu
attached via `setMenu` takes precedence over `setClickCallback`; if you want
both, keep the existing menu on a separate hidden item and show it with
`popupMenu`, for example on Option-click.

Once the integration works, turn off **Settings → Show app icon in menu bar**
to avoid a second icon. You can still reopen RedmiBudsBar from Finder to restore
its icon. Leave this option on if you use the app on its own.

## Build from source

Requires Xcode / the Swift 6 toolchain.

```sh
swift build
swift test
./scripts/build-app.sh          # universal app in build/, installed to ~/Applications
./scripts/package-release.sh    # dist/RedmiBudsBar-<version>.zip
```

The version comes from the `VERSION` file. `build-app.sh` writes it into `Info.plist`.

## How it works

- The earbuds expose a control channel as an RFCOMM service named **"miwear"** (custom UUID
  `df21fe2c-2515-4fdb-8886-f12c4d67927c`). The app finds the channel through SDP and falls back to channel 28.
- Frames look like `FE DC BA | type | opcode | length (2 bytes, big endian) | [status] | seq | payload | EF`.
  Types: `C4` phone request, `04` response, `C0` earbuds request, `C7` earbuds notification. Several frames can
  arrive in one read, so the decoder is a streaming parser.
- On connect the phone and the earbuds authenticate each other with a challenge/response based on a SAFER+
  variant (opcode `0x50`/`0x51`). The app then requests device info, run info and configuration.
- `Sources/BudsProtocol` is pure Swift (frame codec, authentication, parsers, command builders, model
  capabilities). `Sources/RedmiBudsBar` contains the IOBluetooth transport, view model and SwiftUI views.
  Tests use frames captured from a real REDMI Buds 8 as fixtures.

## Troubleshooting

- **Nothing happens / "Disconnected":** the earbuds must be connected to the Mac (for example as the audio
  output). Use the refresh button in the panel to reconnect.
- **Bluetooth permission:** if you denied it, enable RedmiBudsBar under System Settings > Privacy & Security >
  Bluetooth, then relaunch.
- **Logs:**

  ```sh
  log stream --predicate 'subsystem == "io.github.redmibudsbar.RedmiBudsBar"' --level debug
  ```

  Frames the app does not understand are logged as hex; please include them in bug reports.

## Why there is no iOS version

The control channel is classic Bluetooth RFCOMM. On iOS, third-party apps can only use RFCOMM with accessories
that are part of Apple's MFi program, so this protocol is not reachable from an iOS app.

## Credits and license

The protocol implementation is a port of the REDMI Buds support in
[Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) (Copyright (C) 2024 Jonathan Gobbo and the
Gadgetbridge contributors). Gadgetbridge is licensed under the GNU Affero General Public License v3.0, so this
project is released under **AGPL-3.0-or-later**. See [LICENSE](LICENSE).

## Disclaimer

This is an unofficial community project. It is not affiliated with, endorsed by or sponsored by Xiaomi.
REDMI, Xiaomi and related names are trademarks of their respective owners. Use at your own risk.

## Español

RedmiBudsBar es una app de la barra de menús de macOS para auriculares Xiaomi **REDMI Buds**. Muestra la
batería (izquierdo, derecho y estuche), cambia el modo de ruido y permite ajustar el ecualizador, los gestos y
la función de buscar auriculares, según lo que soporte cada modelo. La conexión de control se ha probado en
REDMI Buds 8 y Redmi Buds 6 Lite.

- **Requisitos:** macOS 14 o superior (Apple Silicon o Intel); los auriculares deben estar vinculados y
  conectados al Mac.
- **Instalación:** descarga el `.zip` desde Releases y mueve la app a `/Applications`. La versión
  preliminar tiene firma ad hoc y no está notarizada; si macOS la bloquea, sigue las
  [instrucciones de Apple](https://support.apple.com/guide/mac-help/mh40616/mac).
- **Idioma:** inglés, español, turco o el del sistema, desde Ajustes dentro del panel.
- **Licencia:** AGPL-3.0-or-later. Proyecto no oficial, sin relación con Xiaomi.

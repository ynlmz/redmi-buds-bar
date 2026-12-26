# RedmiBudsBar

<img src="assets/AppIcon.svg" alt="RedmiBudsBar app icon" width="64">

RedmiBudsBar is a native macOS menu bar app for Xiaomi REDMI Buds. See earbud and case battery levels, switch noise modes, and customize EQ, gestures, and other controls your model supports. The optional Bluetooth icon also gives you quick access to paired devices without opening System Settings.

## Install

Requires **macOS 14 or later** on Apple Silicon or Intel.

1. Download `RedmiBudsBar-<version>.zip` from [GitHub Releases](https://github.com/ynlmz/redmi-buds-bar/releases). If the release includes `SHA256SUMS.txt`, you can verify the ZIP with `shasum -a 256 -c SHA256SUMS.txt`.
2. Unzip it, move **RedmiBudsBar.app** to **Applications**, and open it. Builds are ad-hoc signed and not notarized. If macOS blocks the app, follow [Apple’s instructions for opening an unnotarized app](https://support.apple.com/guide/mac-help/mh40616/mac).
3. Allow Bluetooth access when prompted. Pair and connect your earbuds in **System Settings → Bluetooth**, then open RedmiBudsBar from the menu bar. The app has no Dock icon.

## Use the menu bar

- **Earbuds icon:** click it to open the Buds panel. Battery and listening mode come first; the rows below show the current equalizer and open gestures, **Find my earbuds**, and the other controls your model supports. In the panel, ⌘1, ⌘2, and ⌘3 choose noise cancelling, transparency, and off, ⌘R refreshes, ⌘, opens Settings, and ⌘[ goes back.
- **Bluetooth icon:** choose it under **Settings → Menu bar → Icon**. Left-click opens the Buds panel while your REDMI Buds are connected. Right-click or Option-click opens Bluetooth devices; a normal click also opens that panel when the Buds are disconnected. The earbuds button in the Bluetooth panel returns you to the Buds controls.
- **Bluetooth icon appearance:** with the Bluetooth icon selected, open **Appearance** to preview the icon for connected earbuds, disconnected earbuds, and Bluetooth off. **System** is monochrome and follows macOS; **Colorful** uses a preset and **Custom** lets you choose each symbol and color, using ready swatches or a two-dimensional color plane with precise HEX entry. Drag to preview, then release to save. Each state remembers its last custom color separately. The three sizes scale the symbol and thin ring together. Battery visibility remains a separate setting.
- **Battery display:** under **Settings → Menu bar → Battery**, choose **Thin ring**, **Percentage**, or **Off**. The ring and percentage show the lower reported earbud level. Hover over the icon to see individual readings, including the case when it reports a level.

### Bluetooth devices

The Bluetooth panel shows **Connected devices** first, then **Paired devices**. Click anywhere on a supported audio device’s row to try connecting, or to disconnect if already connected. The app checks the current power and link state on click. It never turns the radio on for a connection, scans nearby devices, or polls paired devices for reachability. A paired device can be out of range or in its case. Keyboards, mice and other unsupported devices are shown for information only. macOS manages audio routing.

Use **Bluetooth Settings…** to pair or forget devices, manage unsupported devices, or turn Bluetooth on and off. The panel’s power status is read-only by default. If you already have a trusted Homebrew installation of `blueutil`, you can opt in under **Settings → Controls → Bluetooth power control**, regardless of your menu bar icon. The info button beside the setting explains where to find the controls. The app does not bundle or install the helper. Turning Bluetooth off disconnects all Bluetooth devices. This experimental control relies on a non-public macOS mechanism, and its full on/off flow hasn’t been independently verified on live hardware.

### Switching macOS users

With Fast User Switching, leave RedmiBudsBar open in both accounts. Only the active console session uses the battery and noise control channel. Switching users releases that channel without requesting a Bluetooth disconnect, changing the audio output, or turning the radio off. Each account needs Bluetooth access. This is a handoff, not simultaneous control.

If the earbuds are linked but controls do not respond, the app allows one automatic retry. **Controls unavailable → Try again** retries the controls without forcing a Bluetooth connection. Make sure other headset utilities or older copies of RedmiBudsBar aren’t holding the control channel.

## Customize your earbuds

- **Keyboard shortcuts:** open **Settings → Controls → Keyboard shortcuts** to assign global keys for Bluetooth on, off, or toggle, and for cycling through two or three supported noise modes. Open **Cycle order** to select at least two (Noise Cancelling and Transparency by default). With all three selected, the order is Noise Cancelling → Off → Transparency. The settings summary counts saved keys, even when a shortcut is temporarily unavailable. No keys are assigned by default; existing noise mode shortcuts carry over. Bluetooth power shortcuts work with either menu bar icon and require the Bluetooth power control setting and `blueutil`. Turning Bluetooth off disconnects all Bluetooth devices.
- **Device connections:** expand **Device connections** under **Keyboard shortcuts**, choose a paired audio device for **Connect to device**, **Disconnect device**, or **Toggle device connection**, then record a key. Each shortcut can target a different device. Toggle follows the selected device’s current connection state. While connecting, a small indicator stays visible until macOS responds or the 12-second deadline expires (text only with Reduce Motion). Repeated Toggle presses do not queue another action. For one second after success, Toggle cannot disconnect that device by accident; the menu and explicit Disconnect shortcut still work immediately. These shortcuts never turn Bluetooth on, do not require `blueutil`, and leave other devices alone. macOS manages audio routing.
- **Equalizer:** select a built-in or custom preset. On supported models, **Edit** beside the active equalizer opens a ten-band editor that applies changes directly: drag a point, or select it and use the arrow keys. **Reset** restores what you opened. The pencil on a custom preset edits a copy and leaves the earbuds unchanged. The earbuds hold one custom curve at a time; use **Save as preset…** to keep more profiles on your Mac. A deleted preset can be restored with **Undo** until you leave the page. The genre presets are listening starting points [adapted from AOSP](https://android.googlesource.com/platform/frameworks/av/+/f9446570e63522cabda2c7f77af0c8b5140e5222/media/libeffects/lvm/wrapper/Aidl/BundleTypes.h#54), not Xiaomi calibration curves.
- **Other controls:** supported models can configure gestures, play a sound to find an earbud, and expose additional settings. The app offers English, Spanish, and Turkish, with an option to follow the system language.

## Compatibility and help

| Hardware | Support |
| --- | --- |
| **REDMI Buds 8** | Tested on hardware |
| **Redmi Buds 6 Lite** | Tested on hardware: control connection, noise modes, and EQ preset and custom curve readback |
| **Buds 8 Active, 6 Pro, 6, 6 Active, 5 Pro, 4 Active, 3 Pro** | Model-specific support based on Gadgetbridge; not verified on hardware here |
| **Other Redmi Buds models** | Untested fallback for battery and noise mode |

If the Buds panel shows **Disconnected**, connect the earbuds in macOS Bluetooth settings, then choose **Reconnect** in RedmiBudsBar. If the app cannot use Bluetooth, check **System Settings → Privacy & Security → Bluetooth**, allow RedmiBudsBar, and reopen the app. macOS may ask again after replacing an ad-hoc signed build.

[Report an issue or share results for another model](https://github.com/ynlmz/redmi-buds-bar/issues). Include your earbud model, macOS version, app version, and steps to reproduce.

## Build from source

Requires Xcode with a Swift 6 toolchain.

```sh
swift build
swift test
SKIP_INSTALL=1 ./scripts/build-app.sh  # Universal .app in build/
./scripts/package-release.sh          # Versioned ZIP in dist/; does not install
swift run RedmiBudsBar --demo         # Debug build with simulated earbuds and devices
```

The demo needs no earbuds or Bluetooth access and keeps its settings apart from the installed app.

The package version comes from [VERSION](VERSION).

## Credits and license

An unofficial fork of [ChristianVeneko/RedmiBudsBar](https://github.com/ChristianVeneko/redmi-buds-bar), with protocol support adapted from [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge). Licensed under [AGPL-3.0-or-later](LICENSE). Not affiliated with Xiaomi.

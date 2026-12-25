# Hrana

**Volume, brightness, media buttons and drawn shortcuts, on the trackpad your Mac already has.** They appear while you hold a key.

![A finger moves along the right edge and the volume changes, then rests on a button at the top, then draws a circle that opens Mission Control](docs/demo.gif)

*Hrana* is Slovak for *edge*. It is a free, open-source menu bar app. It uses no third-party libraries and never connects to the internet.

## What it does

Hold the right ⌘ key (or another modifier) and:

| Part | What to do | Default |
|---|---|---|
| **Left and right edges** | Slide a finger along the edge | Brightness on the left, volume on the right |
| **Top edge** | Rest a finger on a button, then lift it. Slide away to cancel. | Previous track, play/pause, next track |
| **Middle** | Draw a shape in one stroke | Circle: Mission Control. Tick: search (⌘Space). Z: undo. |

The bottom edge can be a slider too. While you hold the key, the pointer stays where it is.

- **Sliders** can change the volume, brightness, keyboard backlight, position in a video, scroll, zoom, tabs, desktops, undo and redo, or run two actions you choose.
- **Buttons and shapes** can run about 40 actions: media, screenshots, tabs, windows, editing, any keyboard shortcut, text, an app, a file, a link or one of your Shortcuts.
- **Each app can have its own layout.** There are templates for browsers, Finder, music and video players, editors, terminals and more.
- **Teach it your own shapes** by drawing them three times.
- Layouts can be exported and imported.
- English and Slovak.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
  <img src="docs/settings-light.png" width="700" alt="The settings window: a picture of the trackpad with its sliders and buttons, and the list of drawn shapes under it">
</picture>

## Install

You need macOS 14 or newer. Hrana was built and tested on one Mac: an M4 Pro MacBook Pro with macOS 15.7. Intel, macOS 26 and 27, and the Magic Trackpad have **not** been tested. Reports are welcome.

### Build it yourself (recommended)

With Xcode 16 or newer:

```bash
git clone https://github.com/xdisko/hrana.git
cd hrana
./build.sh
open build/Hrana.app
```

### Download

1. Get the zip from [Releases](https://github.com/xdisko/hrana/releases), unpack it and move Hrana to Applications.
2. Open it. macOS will refuse, because the app is not notarized by Apple (that needs a paid developer account).
3. If you trust it, go to System Settings › Privacy & Security, scroll down and choose **Open Anyway**.

### The permission

Hrana needs **Accessibility** (System Settings › Privacy & Security). It is a powerful permission: it lets an app read and control the keyboard and the pointer. Hrana uses it to see the held key, keep the pointer still and press shortcuts for you.

In macOS 27 the same permission has a new name, and from 27.3 you have to add the app by hand and confirm several warnings. The introduction in the app shows the steps for your version, but the ones for macOS 27 have not been tested.

After an update, remove Hrana from the list with **−** and add it again. The app has no developer certificate, so macOS sees each version as a new app.

## Privacy

- There is no networking code, no analytics and no update check. A link opens only if you put one on a slider, button or shape, or import a layout that has one.
- What you type is not stored. Hrana is told about each key press, but only looks at which modifier keys are held ([InputTap.swift](Sources/Hrana/InputTap.swift)). It reads the key itself only while you record a shortcut in its own window.
- Settings are in `~/Library/Application Support/Hrana/config.json`, and the chosen language in `~/Library/Preferences/local.hrana.plist`. Text you set for a "Type text" action is stored there unencrypted, so do not use it for passwords.
- An imported layout can open, type or press things chosen by its author. Hrana lists all of them and asks before it uses the layout.

## Good to know

- It reads the trackpad through private Apple interfaces. A macOS update can break it, and it cannot be in the App Store.
- A finger that was already on the trackpad when you pressed the key can only move a slider. Lift it first to use a button or draw.
- On keyboard layouts without [ and ], Back and Forward send ⌘← and ⌘→. In a text field that only moves the cursor.
- "Sleep display" waits a second after you release the key. Otherwise your finger would wake the display again.

## Remove

1. Turn off **Open at login** in the settings and quit Hrana from the menu bar.
2. Delete the app, the folder `~/Library/Application Support/Hrana` and the file `~/Library/Preferences/local.hrana.plist`.
3. Remove Hrana from the Accessibility list.

## Development

```bash
swift test                          # logic: gestures, shapes, settings
scripts/check-translations.sh       # every text has a translation
swift build && .build/debug/Hrana --check /tmp   # pictures of every screen; changes the volume for a moment
```

- `Sources/HranaCore`: logic without the system (parts of the trackpad, gestures, shape recognition, settings)
- `Sources/CMultitouch`: fingers, haptic feedback and brightness, through private interfaces
- `Sources/Hrana`: the app (`SystemControl.swift` also uses private interfaces)

To add a language, copy `Resources/sk.lproj`, translate the right-hand side, and add the language to `Resources/Info.plist`, `Sources/Hrana/Language.swift` and the language picker in `Sources/Hrana/SettingsView.swift`.

## Credit

The idea comes from [ZincWolf Trackpad](https://zincwolf.app), a polished commercial app. Hrana is an independent project, written from scratch, and is not affiliated with it. If you want a notarized app with support, buy theirs.

## License

[MIT](LICENSE)

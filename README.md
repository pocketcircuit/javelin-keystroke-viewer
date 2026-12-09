# Javelin Keystroke Viewer

Native macOS menu bar application that allows for Javelin firmware boards to show
the latest five Paper Tape entries and active key-presses. Only English keyboard
layouts are supported at this time. They are a default stenography machine layout,
The Uni, The Polyglot, and The Asterisk boards.

Use **Layout** in the menu bar to select 'Default Steno', 'The Uni',
'The Polyglot', or 'The Asterisk'. My board, The Uni is the default layout on
first launch.

For key presses, each physical key highlights independently. The tape keeps the
latest, five completed chords on display. Even if the window is hidden the application's
paper tape keeps collecting strokes for later viewing.

## Build, test, and launch

Run these commands from the project root:

```sh
xcodebuild -scheme 'Javelin Keystroke Viewer' -configuration Debug -derivedDataPath build build
xcodebuild -scheme 'Javelin Keystroke Viewer' -destination 'platform=macOS' -derivedDataPath build test
open 'build/Build/Products/Debug/Javelin Keystroke Viewer.app'
```

If you wish to keep the application then run the following command to move the
built application to your Application folder if desired:

```sh
cp 'build/Build/Products/Debug/Javelin Keystroke Viewer.app' '/Applications/'
```

The keyboard icon in the menu bar shows HID device connection status and toggles
the window as visible. If you wish to change the color theme of the window select
**Theme** > **Match System** (the default), **Light**, or **Dark**.
The application stores your selection. The app automatically reconnects after
system wake or keyboard reattachment.

## Verification

I have only verified the application functions on my own physical hardware:

* macOS 27.2.1 w/ Xcode 27.2
* Uni v2 with RP2040 microcontroller

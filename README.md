# Javelin Keystroke Viewer

A macOS menu bar and Linux system tray viewer for Javelin firmware boards.
It shows the latest five Paper Tape entries and active key presses. A foreground
iOS app can replay recordings from the console. Only English keyboard
layouts are supported at this time. They are a default stenography machine layout,
The Uni, The Polyglot, and The Asterisk boards.

**Layout → Match Connected Board** follows the configuration identifier reported
by the keyboard. Every identifier starting with `uni_` uses The Uni layout.
Automatic layout selection is the default on first launch. Choose Default Steno,
The Uni, The Polyglot, or The Asterisk to save a manual override.

For key presses, each physical key highlights independently. The tape keeps the
latest, five completed chords on display. Even if the window is hidden the application's
paper tape keeps collecting strokes for later viewing.

## macOS

Run these commands from the project root:

```sh
xcodebuild -scheme 'Javelin Keystroke Viewer' -configuration Debug -derivedDataPath build build
xcodebuild -scheme 'Javelin Keystroke Viewer' -destination 'platform=macOS' -derivedDataPath build test
open 'build/Build/Products/Debug/Javelin Keystroke Viewer.app'
```

If you wish to keep the application then run the following command to move the
built application to your Application folder if desired:

```sh
cp -r 'build/Build/Products/Debug/Javelin Keystroke Viewer.app' '/Applications/'
```

The keyboard icon in the menu bar shows HID device connection status and toggles
the window as visible. If you wish to change the color theme of the window select
**Theme** > **Match System** (the default), **Light**, or **Dark**.
The application stores your selection. The app automatically reconnects after
system wake or keyboard reattachment.

Open **Device** to choose the keyboard that drives the viewer. **Automatic** keeps
the current connection and tries another available Javelin keyboard if needed.
An explicit choice is remembered across launches. If that keyboard is unplugged,
the menu shows its name and waits for it to return. Boards without unique serial
numbers are identified by USB port. Switching boards starts a fresh tape.
The status line shows the device name and connection state independently of the
selected display layout.

## Linux

Build with Swift 5.9 or newer, CMake 3.25 or newer, Ninja, Qt 6 Widgets and SVG,
pkg-config, and HIDAPI's hidraw backend (0.14 or newer). On Ubuntu 24.04 with
the Swift toolchain installed:

```sh
sudo apt install cmake ninja-build pkg-config qt6-base-dev qt6-svg-dev libhidapi-dev
swift test
cmake -S Linux -B build/linux -G Ninja
cmake --build build/linux
sudo install -m 0644 Linux/70-javelin-console.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
```

Reconnect the keyboard after installing the rule. Launch
`build/linux/javelin-viewer` as the logged-in desktop user. It connects to an
available supported keyboard and retries after disconnection. The **Layout**
menu saves a display override. Close the window to keep collecting in the tray,
then choose **Show Viewer** to reopen it or **Quit** to exit. On a desktop
without a tray, closing the window exits.

Run `build/linux/javelin-console` to see JSON snapshots with connection status,
display layout, per-key pressed state, and tape. To capture individual button and
tape events for iOS, quit the viewer and run:

```sh
build/linux/javelin-console --events > strokes.txt
```

Press and release several chords, then stop the capture with Ctrl-C.

## iOS replay

Open the Xcode project, select **Javelin Replay**, and run it on an iPhone or
iPad running iOS 16 or later. Choose a development team for physical-device
signing. **Next event** advances the bundled sample one button or tape event at
a time. To replay a capture, transfer the text file to Files, choose **Open
recording**, select the recorded board, and advance through its events.
Live USB access and a desktop relay are future connectivity milestones.

## Shared code and verification

`swift test` exercises the portable JavelinCore package, including fragmented
console replies, subscription, physical-key mapping, release, and tape rollover.
The Xcode targets and the Linux build compile these same Swift sources. All
three viewers use the four board SVGs in `Resources`.

For a hardware check, hold a chord and verify its individual highlighted keys,
release it and check the paper tape, then enter six more chords while the
window is hidden. Reopen it and verify the last five. Repeat after unplug/replug
and suspend/resume, and verify ordinary keyboard input throughout.

## Previously verified macOS hardware

I have only verified the application functions on my own physical hardware:

* macOS 27.2.1 w/ Xcode 27.2
* macOS 13.7.8 w/ Xcode 15.2
* Uni v2 with RP2040 microcontroller

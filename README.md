# SoundBar

A small native macOS menu-bar app for the **Soundcore Liberty 5 Pro** earbuds —
change their settings from your Mac instead of reaching for the phone app.

<table>
  <tr>
    <td><img src="docs/screenshots/sound.png" width="300" alt="Sound: noise control modes and strength"></td>
    <td><img src="docs/screenshots/eq.png" width="300" alt="EQ: 8-band custom curve"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/controls.png" width="300" alt="Controls: tap gestures per earbud, touch sensitivity"></td>
    <td><img src="docs/screenshots/settings.png" width="300" alt="Settings: behaviour, sounds and device info"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/settings-behaviour.png" width="300" alt="Settings: wear detection, multipoint, auto power-off, prompt tones"></td>
    <td><img src="docs/screenshots/not-connected.png" width="300" alt="Waiting for the earbuds to connect"></td>
  </tr>
</table>

<sub>Screenshots use demo mode (`-SoundBarDemo YES`), so all values are made up.</sub>

## Features

- **Battery** — left, right and case (the case reports its level only while a
  bud is inside it; otherwise the last reading is shown, dimmed)
- **Noise modes** — noise cancelling, transparency, normal, adaptive;
  manual strength and transportation mode (airplane / car)
- **Equalizer** — 8-band custom curve
- **Controls** — tap / long-press actions per earbud, touch sensitivity, touch lock
- **Settings** — LDAC, multipoint, wear detection, sound field, Easy Chat,
  wind-noise reduction, prompt tones, auto power-off
- **Info** — firmware and serial number
- **Alerts** — a small on-screen HUD when the earbuds connect (with battery
  levels) or disconnect, and when noise control or a setting changes, e.g.
  when you switch modes by tapping an earbud (Settings → Alerts)
- Connects automatically when the earbuds connect to the Mac

## Requirements

- macOS 14 or later, Xcode 16 or later
- Liberty 5 Pro paired with the Mac in System Settings → Bluetooth

## Build & run

Open `SoundBar.xcodeproj` in Xcode and press ⌘R. The app lives in the menu bar
(earbuds icon). On first launch macOS asks for Bluetooth access.

If the connection fails, close the Soundcore app on your phone — only one
device can hold the earbuds' control channel at a time.

## Tests

The protocol code (`SoundBar/Protocol`) has no Bluetooth dependency and is
tested with Swift Testing against byte captures from the official app:

```sh
swift test
```

## How it works

SoundBar talks to the earbuds over Bluetooth RFCOMM (the "soundcore" SDP
service) using Soundcore's binary packet protocol: a state request returns
battery, firmware and all settings as tag–length–value fields, and each
setting has its own write command. After every change the app re-reads the
state, so the UI always shows what the earbuds actually report.

For screenshots or trying the UI without earbuds, launch in demo mode
(fake data, no Bluetooth); `-SoundBarTab` picks the starting tab:

```sh
open SoundBar.app --args -SoundBarDemo YES -SoundBarTab eq
```

The developer log (hammer button) shows every packet sent and received, with
the meaning of each state field.

## Known limitations

- EQ presets are shown but can't be selected yet (their band data isn't known)
- Wind-noise reduction can be changed but not read back
- Only the Liberty 5 Pro (model code 1203) is supported

## Credits

The protocol knowledge is based on the reverse-engineering work in
[OpenSCQ30](https://github.com/Oppzippy/OpenSCQ30), in particular
[PR #414](https://github.com/Oppzippy/OpenSCQ30/pull/414), and was verified
against real hardware.

## Disclaimer

Not affiliated with or endorsed by Anker or Soundcore. "Soundcore" and
"Liberty" are trademarks of their respective owners. Use at your own risk.

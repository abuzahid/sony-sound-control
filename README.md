# XM5 Control

A Mac menu bar app that controls Sony WH-1000XM5 headphones over Bluetooth. It uses no account and no network.

- Build and install: `scripts/build.sh --install` (needs Xcode; installs to `~/Applications`)
- Tests: `swift test --scratch-path .build/tests`
- Check against the real headset (changes, confirms, and restores each setting):
  `"build/XM5 Control.app/Contents/MacOS/XM5Control" --check report.txt`
  Add `--reconnects` to test multipoint instead; the headphones disconnect briefly.
  Add `--power-off` to test turning the headphones off; it waits up to 45 seconds for silence.
- Render the interface to PNGs: `--snapshot FOLDER`

## Known limits (firmware 2.5.1)

- The headset acknowledges but refuses touch panel changes, so the app has no switch for it.
- The headset refuses timed values for its automatic power off. "After silence" is a timer in this app: it needs the app
  running, the Mac awake and the headphones connected. It cannot tell whether they are being worn.
- Changing connection priority has not been tested on hardware.
- macOS has no LDAC; AAC is the best codec available.

The link layer is adapted from Open Sound Connect (MIT); see THIRD_PARTY_NOTICES.md. Not affiliated with Sony.

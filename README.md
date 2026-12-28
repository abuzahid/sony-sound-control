# XM5 Control

A Mac menu bar app for Sony WH-1000XM5 headphones. It talks to the headphones directly over Bluetooth, so you can change their settings without Sony's phone app. It needs no account and makes no network connections.

<img src="docs/sound.png" width="560" alt="The Sound page, with noise control, the equalizer and quality settings">

<img src="docs/headset.png" width="560" alt="The Headset page, with the power-off timer"> <img src="docs/menu.png" width="220" alt="The menu bar panel">

*Screenshots use sample data.*

## Features

**Sound**
- Noise cancelling, Ambient Sound with 20 levels and voice focus, or off
- Five-band equalizer with Clear Bass, Sony's presets, and your own saved curves
- DSEE Extreme, and connection priority (sound quality or stability)
- Mic Guard, which keeps the Mac's own microphone as input so apps can't push the headphones into low-quality call mode
- **Use best sound**, which turns on noise cancelling, DSEE Extreme and Mic Guard in one click, with undo

**Headset**
- Speak-to-Chat, with sensitivity and resume time
- Pause music when you take the headphones off
- Automatic power off: when taken off, after a chosen time without sound, or never

**Devices**
- Connect to two devices at once, with steps for pairing an iPhone

The menu bar shows the battery level and gives quick access to the main controls.

## Supported models

| Model | Supported |
| --- | --- |
| Sony WH-1000XM5 | Yes, tested with firmware 2.5.1 |
| Any other model, including WH-1000XM4, WH-1000XM6 and WF-1000XM5 earbuds | No |

The app looks for a paired device with "WH-1000XM5" in its Bluetooth name and ignores everything else. If you have renamed your headphones, keep "WH-1000XM5" somewhere in the name. Other Sony models may use similar messages, but their features differ and none have been tested.

## Requirements

- macOS 15 or later (developed and tested on an Apple silicon Mac)
- A [supported model](#supported-models), already paired with the Mac
- Xcode, to build the app

## Install

There is no ready-made download yet, so build it from source:

```sh
git clone https://github.com/abuzahid/sony-sound-control.git
cd sony-sound-control
scripts/build.sh --install
open ~/Applications/"XM5 Control.app"
```

Choose **Allow** when macOS asks about Bluetooth. If you missed the question, turn the app on in **System Settings > Privacy & Security > Bluetooth**.

To update, run `git pull` and then `scripts/build.sh --install` again. Quit and reopen the app afterwards.

## The power-off timer

The headphones only offer two power-off settings of their own: "When taken off" and "Never". They refuse any other time. To set your own, open **Headset > Power**, choose **After silence**, and pick 5 minutes to 8 hours.

The app then sets the headphones to "Never" and turns them off itself once nothing has played for that long. Sound from the Mac, playback or a call reported by the headphones (including from a phone), and use of the headphone microphone all restart the count.

- It works only while the app is open, the Mac is awake and the headphones are connected to it. Otherwise the headphones stay on.
- It can't tell whether you are wearing the headphones, so it also turns them off if you wear them in silence.
- Before you remove the app, set **Turn off automatically** back to **When taken off**.

Once the headphones are off, only their power button can turn them on again.

## Firmware

Each time it connects, the app compares the headphones' firmware with 2.5.1, the version it was tested with. The result is under **Headset > This app**.

| Firmware | What the app does |
| --- | --- |
| Older than 2.5.1 | Shows "Firmware update available" and links to Sony's update page |
| 2.5.1 | Confirms it is the tested version |
| Newer than 2.5.1 | Tells you this version is untested, and keeps working |

The app does not install firmware itself. Sony provides updates through its Sound Connect phone app, the transfer method is not publicly documented, and Sony warns that an interrupted update can make the headphones unusable and that updates cannot be reversed.

## Troubleshooting

| Problem | Try this |
| --- | --- |
| The app does not connect | Check that the headphones are connected in macOS Bluetooth settings and that the app is allowed to use Bluetooth. Close other apps that control the headphones. |
| Music sounds thin or muffled | An app is probably using the headphone microphone. Turn on Mic Guard. |
| People can't hear you through the headphones | Mic Guard is on. Turn it off for the call. |
| A phone won't connect | Turn on **Connect to two devices** on the Devices page and follow the steps there. |

## Known limits

- The headphones acknowledge but refuse changes to the touch panel setting, so the app has no switch for it.
- macOS does not support LDAC. AAC is the best codec available.
- The app cannot install firmware. See [Firmware](#firmware).
- Not yet tested on real headphones: changing connection priority, and the timer's power-off command.

## Development

```sh
swift test --scratch-path .build/tests   # unit tests
scripts/build.sh                         # builds build/XM5 Control.app
```

The app binary has extra modes. Quit the running app before a `--check`, because only one program can control the headphones at a time.

```sh
APP="build/XM5 Control.app/Contents/MacOS/XM5Control"
"$APP" --check report.txt               # changes, confirms and restores settings on the real headphones
"$APP" --check report.txt --reconnects  # does the same for the two-device setting; they disconnect briefly
"$APP" --check report.txt --power-off   # turns them off, if there is silence within 45 seconds
"$APP" --snapshot folder                # renders the interface to PNG files
```

| Folder | Contents |
| --- | --- |
| `Sources/XM5Control/Link` | Bluetooth channel and Sony's message framing |
| `Sources/XM5Control/Headset` | Decoding replies, and writing and confirming each setting |
| `Sources/XM5Control/Mac` | Mic Guard, the power-off timer and Mac audio state |
| `Sources/XM5Control/UI` | Main window, menu bar panel and snapshots |
| `Sources/XM5Control/App` | App startup, shared state and the hardware check |
| `Tests` | Unit tests, using replies captured from real headphones |

## Credits and license

Licensed under the [Apache License 2.0](LICENSE). Parts of the Bluetooth link are adapted from [Open Sound Connect](https://github.com/clever-mechanisms/open-sound-connect) (MIT); see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

This is an independent project. It is not affiliated with or endorsed by Sony.

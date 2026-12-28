# XM5 Control

A Mac menu bar app for Sony 1000X headphones and earbuds, built and tested on the WH-1000XM5. It talks to the headphones directly over Bluetooth, so you can change their settings without Sony's phone app. It needs no account and makes no network connections.

<img src="docs/sound.png" width="560" alt="The Sound page, with noise control, the equalizer and quality settings">

<img src="docs/devices.png" width="560" alt="The Devices page, with switching between two devices">

<img src="docs/headset.png" width="560" alt="The Headset page, with the power-off timer"> <img src="docs/menu.png" width="220" alt="The menu bar panel">

*Screenshots use sample data.*

## Features

**Sound**
- Noise cancelling, Ambient Sound with 20 levels and voice focus, or off
- Headphone volume
- Equalizer with the bands your model has, Clear Bass where available, Sony's presets, and your own saved curves
- DSEE, and connection priority (sound quality or stability)
- Microphone choice. **Automatic** uses the Mac's mic, so the headphones stay out of low-quality call mode, and the headphone mic when the lid is closed. You can also always use one, or let macOS choose
- **Use best sound**, which turns on noise cancelling, DSEE and the automatic microphone in one click, with undo

**Headset**
- Speak-to-Chat, with sensitivity and resume time
- Pause music when you take the headphones off
- Automatic power off: when taken off, after a chosen time without sound, or never

**Devices**
- Connect to two devices at once, with steps for pairing an iPhone
- Switch to whichever device plays last, or choose the device yourself

You only see the controls your model reports. The menu bar shows the battery level and gives quick access to the main controls.

## Supported models

| Model | Status |
| --- | --- |
| WH-1000XM5 | Tested on real headphones, firmware 2.5.1 |
| WH-1000XM3 | Not tested on real headphones. Decoding checked against replies recorded from a real pair |
| WF-1000XM5 | Not tested on real earbuds. Decoding checked against replies recorded from a real pair |
| MDR-1000X, WH-1000XM2, WH-1000XM4, WH-1000XM6, WF-1000XM3, WF-1000XM4 | Not tested. Built from public protocol references |
| Models without "1000X" in the name | No |

If you try an untested model, please open an issue and say what worked. Before changing anything else, note your current settings.

The app looks for a paired device with "1000X" in its Bluetooth name. If you have renamed your headphones, keep "1000X" somewhere in the name.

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

## Using two devices

Sony's headphones normally stay with the first device until it stops. With **Switch to whichever plays last** turned on (Devices page), the app changes that:

| What happens | What the app does | Tested on the WH-1000XM5 |
| --- | --- | --- |
| The Mac starts playing while the headphones are on the phone | Pauses the phone if it is playing, then moves the sound to the Mac | The move took about 0.2 seconds. Pausing a phone that is playing is not tested yet |
| The headphones move to the phone while the Mac plays, and the phone reports playback | Pauses the Mac after about a second | Not tested yet |
| The headphones move to the phone for a notification or another short sound | Leaves the Mac playing and brings the sound back after about 2.5 seconds | Not tested yet |
| The phone starts but the headphones stay on the Mac | Nothing, because the app is not told. Choose the phone under **Sound from** | |

- It works only while the app is open and connected, on models that report source switching.
- It does nothing during a call. macOS alert sounds do not cause a switch.
- The app cannot lower one device and mix in the other. While a phone alert plays, the Mac keeps playing but you don't hear it.
- The Mac may not be able to take over while an app uses the headphone microphone. The app tries three times.
- If the phone takes the sound repeatedly within 30 seconds, the app treats it as playing and pauses the Mac.
- An app that keeps its audio running while silent does not count as starting again.
- Pausing the Mac uses a private macOS function, because there is no public one. If Apple removes it, the Mac will not pause.

## The power-off timer

The WH-1000XM5 only offers two power-off settings of its own: "When taken off" and "Never". It refuses any other time. To set your own, open **Headset > Power**, choose **After silence**, and pick 5 minutes to 8 hours.

The app then sets the headphones to "Never" and turns them off itself once nothing has played for that long. Sound from the Mac, playback or a call reported by the headphones (including from a phone), and use of the headphone microphone all restart the count.

- It works only while the app is open, the Mac is awake and the headphones are connected to it. Otherwise the headphones stay on.
- It can't tell whether you are wearing the headphones, so it also turns them off if you wear them in silence.
- Before you remove the app, set **Turn off automatically** back to **When taken off**.

Models that cannot be turned off remotely do not show **After silence**. They list their own times instead.

Once the headphones are off, only their power button can turn them on again.

## Firmware

On the WH-1000XM5, the app compares the firmware with 2.5.1, the version it was tested with, each time it connects. On other models it says that the model is untested. The result is under **Headset > This app**.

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
| Music sounds thin or muffled, or the app shows "Call mode" | An app is using the headphone microphone, and XM5 Control names it. System Settings does this while its Sound page is open. Set **Microphone** to **Automatic**. If it stays, choose the Mac's mic inside that app. |
| The headphones are missing from the microphone list | Disconnect them in the Mac's Bluetooth menu and connect them again. |
| People can't hear you through the headphones | The Mac's mic is in use. Move closer to it, or set **Microphone** to **Headphone mic** for the call. |
| The sound is too quiet | Raise **Volume** on the Sound page, and the volume on the device that is playing. Try the **Flat** equalizer preset. On an iPhone, check **Settings > Sounds & Haptics > Headphone Safety**. |
| A phone won't connect | Turn on **Connect to two devices** on the Devices page and follow the steps there. |

## Known limits

- The WH-1000XM5 acknowledges but refuses changes to the touch panel setting, so the app has no switch for it.
- macOS does not support LDAC. AAC is the best codec available.
- The app cannot install firmware. See [Firmware](#firmware).
- Not yet tested on real headphones: changing connection priority, pausing a phone that is playing, and the timer's power-off command.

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
"$APP" --check report.txt --handoff     # checks switching between two connected devices
"$APP" --snapshot folder                # renders the interface to PNG files
```

| Folder | Contents |
| --- | --- |
| `Sources/XM5Control/Link` | Bluetooth channel and Sony's message framing |
| `Sources/XM5Control/Headset` | Decoding replies, and writing and confirming each setting |
| `Sources/XM5Control/Mac` | Microphone choice, the power-off timer, two-device switching and Mac audio state |
| `Sources/XM5Control/UI` | Main window, menu bar panel and snapshots |
| `Sources/XM5Control/App` | App startup, shared state and the hardware check |
| `Tests` | Unit tests, mostly using replies captured from real headphones |

## Credits and license

Licensed under the [Apache License 2.0](LICENSE). Parts of the Bluetooth link are adapted from [Open Sound Connect](https://github.com/clever-mechanisms/open-sound-connect) (MIT). Support for other models draws on it and on [SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient) (MIT), whose recorded replies are used in the tests. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

This is an independent project. It is not affiliated with or endorsed by Sony.

# XM5 Control

A Mac menu bar app for Sony 1000X headphones and earbuds, built and tested on the WH-1000XM5. It talks to the headphones directly over Bluetooth, so you can change their settings without Sony's phone app. It needs no account and makes no network connections.

<img src="docs/sound.png" width="560" alt="The Sound page, with noise control, the equalizer and quality settings">

<img src="docs/scenes.png" width="560" alt="The Scenes page">

<img src="docs/devices.png" width="560" alt="The Devices page, with switching between two devices">

<img src="docs/headset.png" width="560" alt="The Headset page, with the power-off timer"> <img src="docs/menu.png" width="220" alt="The menu bar panel">

*Screenshots use sample data.*

## Features

You only see the controls your model reports.

### Sound
- **Noise control:** noise cancelling, Ambient Sound with an adjustable level and voice focus, or off
- **Volume:** a slider for the headphones' own volume, showing which device it applies to
- **Volume limit:** turns the headphones down when either device goes over your maximum
- **Volume memory:** brings your music volume back after call mode, never louder than it was
- **Equalizer:** drag the points on the curve, with five or ten bands depending on the model, and Clear Bass where available
- **Find my sound:** compare A and B over six rounds with your own music, and the app builds an equalizer curve for you
- **Presets:** Sony's presets, plus your own curves that you can save, apply and delete
- **DSEE:** restores detail lost in compressed audio
- **Connection priority:** sound quality or a stable connection
- **Use best sound:** noise cancelling, DSEE, sound quality priority and the automatic microphone in one click, with undo

### Scenes
- **One click for several settings:** noise control, equalizer, DSEE, Speak-to-Chat and microphone. Starts with Meeting, Focus and Music, which you can edit or delete
- **Start by themselves:** during calls on the Mac (including Google Meet in a browser), while an app is open, or at a set time ([details](#automatic-scenes))
- **Undo:** puts back your earlier settings, except any you have changed since

### Microphone
- **Automatic:** the Mac's mic for better sound, or the headphone mic when the Mac's lid is closed
- **Manual:** always the Mac's mic, always the headphone mic, or let macOS choose
- **Call mode warning:** names the app that is using the headphone mic and lowering the sound quality

### Two devices
- **Two connections:** stay connected to the Mac and a phone together, with steps for pairing an iPhone
- **Latest device wins:** starting sound on one device pauses the other ([details](#using-two-devices))
- **Notifications don't pause your music:** the sound returns to the Mac by itself
- **Calls are left alone:** the app does not move the sound to the Mac during a call
- **Pause during phone calls:** pauses the Mac when you take a call on the phone, and resumes it when you hang up
- **Sound from:** choose the device yourself

### Headset
- **Speak-to-Chat:** pause when you speak, with voice sensitivity and resume time
- **Wear detection:** pause music when you take the headphones off
- **Noise button:** choose which modes each press steps through
- **Listening level:** how loud the headphones are playing now, with daily averages kept for 30 days, only on your Mac
- **Automatic power off:** when taken off, after 5 minutes to 8 hours without sound, or never ([details](#the-power-off-timer))
- **Firmware check:** shows the version, and links to Sony's update page if yours is older than the tested one

### Mac app
- **Menu bar panel:** battery level and the main controls, without opening the window
- **Keyboard shortcuts:** for noise control, switching devices and each scene, from any app
- **Apple Shortcuts and links:** control the headphones from the Shortcuts app, Raycast or a script ([details](#apple-shortcuts-and-links))
- **Low battery alert:** a notification at 20% and at 10%
- **Status at a glance:** battery, charging, Bluetooth audio format and current microphone
- **Confirmed changes:** each setting is read back from the headphones, and you are told if they refuse it
- **Reconnects by itself** after sleep or when the headphones are turned on again
- **Open at login**, and light and dark mode
- **Private:** no account, no tracking and no network connections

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
| The Mac starts playing while the headphones are on the phone | Pauses the phone if it is playing, then moves the sound to the Mac | The move took about 0.2 seconds. Works in everyday use |
| The headphones move to the phone while the Mac plays, and the phone reports playback | Pauses the Mac after about a second | Works in everyday use |
| The headphones move to the phone for a notification or another short sound | Leaves the Mac playing and brings the sound back after about 2.5 seconds | Works in everyday use |
| You take a call on the phone | Pauses the Mac and leaves the sound on the phone. After you hang up, the Mac resumes if the app paused it | Not tested with a real call yet |
| The phone starts but the headphones stay on the Mac | Nothing, because the app is not told. Choose the phone under **Sound from** | |

- It works only while the app is open and connected, on models that report source switching.
- If the headphones report a ringing phone as a call, the Mac pauses while it rings, and resumes if you decline.
- It does not switch devices during a call. macOS alert sounds do not cause a switch.
- The app cannot lower one device and mix in the other. While a phone alert plays, the Mac keeps playing but you don't hear it.
- The Mac may not be able to take over while an app uses the headphone microphone. The app tries three times.
- If the phone takes the sound repeatedly within 30 seconds, the app treats it as playing and pauses the Mac.
- An app that keeps its audio running while silent does not count as starting again.
- Pausing and resuming the Mac uses a private macOS function, because there is no public one. If Apple removes it, the Mac will not pause or resume.

## Automatic scenes

Open **Scenes**, click **Edit** and choose when the scene starts:

| Start | Begins | Ends |
| --- | --- | --- |
| During calls on this Mac | About 2 seconds after an app both uses a microphone and plays sound | 5 seconds after it stops |
| When an app is open | When you open the app, or when the headphones connect while it is open | When you quit the app |
| At a set time | At that time, if the headphones are connected | It stays on |

When a scene ends, your earlier settings return, except any you changed yourself in the meantime. If two scenes overlap, the newest one wins.

## Apple Shortcuts and links

The Shortcuts app offers four actions: **Apply Headphone Scene**, **Set Headphone Noise Control**, **Switch Headphones Between Devices** and **Get Headphone Battery**. macOS indexes them when the app is installed, but running them has not been tested yet.

These links do the same from any app or script, for example `open "xm5control://scene/Focus"`. They open XM5 Control if needed.

| Link | What it does |
| --- | --- |
| `xm5control://scene/Focus` | Applies the scene with that name. Write spaces as `%20` |
| `xm5control://scene/undo` | Undoes the last scene |
| `xm5control://noise/cancelling`, `/ambient` or `/off` | Sets noise control |
| `xm5control://source/switch` | Moves the sound to the other connected device |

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
- The app cannot change what the Quick Access taps do. The headphones report the setting, but what its values mean is not documented.
- The volume limit acts after the volume goes over, usually within a second, and only while the app is open and connected. To protect your hearing on an iPhone, also use its own Headphone Safety settings.
- macOS does not support LDAC. AAC is the best codec available.
- The app cannot install firmware. See [Firmware](#firmware).
- Not yet tested on real headphones: changing connection priority, the timer's power-off command, the automatic microphone with the lid closed, pausing for a real phone call, the listening history over a full day, the full Find my sound steps, and running the Shortcuts actions.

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
"$APP" --check report.txt --scenes      # applies and undoes each starter scene
"$APP" --snapshot folder                # renders the interface to PNG files
```

| Folder | Contents |
| --- | --- |
| `Sources/XM5Control/Link` | Bluetooth channel and Sony's message framing |
| `Sources/XM5Control/Headset` | Decoding replies, and writing and confirming each setting |
| `Sources/XM5Control/Mac` | Microphone choice, the power-off timer, two-device switching, phone calls, battery alerts, volume rules, the listening history and Mac audio state |
| `Sources/XM5Control/Scenes` | Scenes, and what starts them |
| `Sources/XM5Control/UI` | Main window, menu bar panel and snapshots |
| `Sources/XM5Control/App` | App startup, shared state, keyboard shortcuts, Shortcuts actions, links and the hardware check |
| `Tests` | Unit tests, mostly using replies captured from real headphones |

## Credits and license

Licensed under the [Apache License 2.0](LICENSE). Parts of the Bluetooth link are adapted from [Open Sound Connect](https://github.com/clever-mechanisms/open-sound-connect) (MIT). Support for other models draws on it and on [SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient) (MIT), whose recorded replies are used in the tests. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

This is an independent project. It is not affiliated with or endorsed by Sony.

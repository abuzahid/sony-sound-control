import Foundation

/// `--check FILE [--reconnects]`: changes each setting on the real headset, confirms it, and restores it.
@MainActor
enum HardwareCheck {
    static func run(output: URL, reconnects: Bool, powerOff: Bool) async -> Int32 {
        var lines: [String] = [], failed = 0
        func log(_ line: String) {
            lines.append(line)
            try? lines.joined(separator: "\n").write(to: output, atomically: true, encoding: .utf8)
        }
        let headset = AppModel.shared.headset
        func waitForConnection(_ seconds: Double) async -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end, !headset.isConnected { try? await Task.sleep(for: .milliseconds(100)) }
            return headset.isConnected
        }
        headset.start()
        guard await waitForConnection(55) else { log("FAIL not connected: \(headset.phase)"); return 2 }
        let original = headset.state
        log("Connected. \(original)")

        if powerOff {
            // Waits for real silence, so it also shows that sound holds the power off back.
            let end = Date().addingTimeInterval(45)
            while Date() < end, headset.isConnected {
                let inUse = headset.state.isInUse || AudioHardware.headsetInUse()
                log("in use: \(inUse) (headset playing: \(headset.state.isPlaying.map(String.init) ?? "-"), call: \(headset.state.isOnCall), Mac: \(AudioHardware.headsetInUse()))")
                await headset.turnOffIfSilent()
                try? await Task.sleep(for: .seconds(4))
            }
            log(headset.isConnected ? "NOT TURNED OFF" : "PASS headset turned off")
            return headset.isConnected ? 1 : 0
        }

        func cycle(_ name: String, _ change: HeadsetChange, restore: HeadsetChange) async {
            for (step, item) in [("change", change), ("restore", restore)] {
                headset.perform(item)
                await headset.settle()
                if item.reconnects {
                    try? await Task.sleep(for: .seconds(4))
                    _ = await waitForConnection(40)
                }
                let ok = headset.isConnected && item.isConfirmed(by: headset.state)
                if !ok { failed += 1 }
                log("\(ok ? "PASS" : "FAIL") \(name) \(step)\(ok ? "" : " phase=\(headset.phase) message=\(headset.message ?? "-")")")
            }
        }
        if reconnects {
            if let on = original.multipoint, let slot = original.settingSlots[HeadsetState.multipointKey] {
                await cycle("multipoint", .setting(key: HeadsetState.multipointKey, slot: slot, on: !on),
                            restore: .setting(key: HeadsetState.multipointKey, slot: slot, on: on))
            }
        } else {
            if let n = original.noise {
                for mode in NoiseMode.allCases {
                    await cycle("noise \(mode)", .noise(.init(mode: mode, ambientLevel: 7, voiceFocus: true)), restore: .noise(n))
                }
            }
            if let on = original.dsee { await cycle("dsee", .dsee(!on), restore: .dsee(on)) }
            if let on = original.speakToChat { await cycle("speak-to-chat", .speakToChat(!on), restore: .speakToChat(on)) }
            if let s = original.chatSensitivity, let t = original.chatTimeout {
                await cycle("chat options", .chatOptions(s == .high ? .low : .high, t == .long ? .short : .long), restore: .chatOptions(s, t))
            }
            if let on = original.pauseWhenRemoved { await cycle("pause when removed", .pauseWhenRemoved(!on), restore: .pauseWhenRemoved(on)) }
            if let v = original.autoPowerOff { await cycle("auto power off", .autoPowerOff(v == .never ? .whenTakenOff : .never), restore: .autoPowerOff(v)) }
            if let eq = original.equalizer {
                await cycle("preset bass boost", .preset(0x16), restore: .preset(eq.preset))
                // Manual holds its own curve, so read it first and put exactly that back.
                headset.perform(.preset(Equalizer.manualPreset))
                await headset.settle()
                if let manual = headset.state.equalizer, manual.preset == Equalizer.manualPreset {
                    await cycle("manual curve", .equalizer(.init(preset: manual.preset, clearBass: 3, bands: [2, 0, -1, 1, 4])), restore: .equalizer(manual))
                } else { failed += 1; log("FAIL could not select Manual") }
                headset.perform(.preset(eq.preset))
                await headset.settle()
            }
        }
        var now = headset.state, before = original
        now.battery = nil; before.battery = nil
        now.isPlaying = nil; before.isPlaying = nil; now.isOnCall = false; before.isOnCall = false
        if now != before { failed += 1; log("FAIL settings differ from the start: \(now)") } else { log("PASS all original settings restored") }
        log("Done, \(failed) failed")
        return failed == 0 ? 0 : 1
    }
}

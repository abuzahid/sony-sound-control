import Foundation

/// `--check FILE [--reconnects]`: changes each setting on the real headset, confirms it, and restores it.
@MainActor
enum HardwareCheck {
    static func run(output: URL, reconnects: Bool, powerOff: Bool, handoff: Bool, scenes: Bool) async -> Int32 {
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

        if scenes {
            // Applies each starter scene, confirms it on the headset, and undoes it.
            let store = Scenes(headset: headset, mic: AppModel.shared.mic, stores: false)
            let mic = AppModel.shared.mic.choice
            for scene in SoundScene.starters(equalizer: original.equalizer) {
                store.apply(scene)
                await headset.settle()
                let applied = scene.isActive(headset.state, mic: AppModel.shared.mic.choice)
                store.undo()
                await headset.settle()
                let restored = headset.state.noise == original.noise && headset.state.equalizer == original.equalizer
                    && headset.state.dsee == original.dsee && headset.state.speakToChat == original.speakToChat && AppModel.shared.mic.choice == mic
                if !applied || !restored { failed += 1 }
                log("\(applied ? "PASS" : "FAIL") \(scene.name) applied, \(restored ? "PASS" : "FAIL") restored")
            }
            return failed == 0 ? 0 : 1
        }

        if handoff {
            // Hands the sound to the other device, then plays near-silence on the Mac and times its return.
            guard original.canSwitchSource, let mac = headset.macAddress, let start = original.source,
                  let other = original.devices.first(where: { $0.address != mac }) else { log("FAIL needs two connected devices"); return 1 }
            await headset.switchSource(to: other)
            log("\(headset.state.source == other ? "PASS" : "FAIL") other device is the source")
            AppModel.shared.handoff.start()
            try? await Task.sleep(for: .seconds(2))
            let player = Process()
            player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
            player.arguments = ["-v", "0.001", "/System/Library/Sounds/Submarine.aiff"]
            let began = Date()
            try? player.run()
            var heard: Int?
            while Date().timeIntervalSince(began) < 6, headset.state.source?.address != mac {
                if heard == nil, !AudioHardware.appsPlayingToHeadset().isEmpty { heard = Int(Date().timeIntervalSince(began) * 1000) }
                try? await Task.sleep(for: .milliseconds(20))
            }
            log("Mac sound noticed after \(heard.map(String.init) ?? "-") ms")
            var ok = headset.state.source?.address == mac
            log("\(ok ? "PASS" : "FAIL") Mac took over after \(Int(Date().timeIntervalSince(began) * 1000)) ms")
            if ok {
                // Moves the sound away while the Mac plays and the other device is quiet, as a notification would.
                player.terminate()
                try? await Task.sleep(for: .seconds(1))
                let music = Process()
                music.executableURL = URL(fileURLWithPath: "/bin/sh")
                music.arguments = ["-c", "for i in 1 2 3 4 5 6 7 8; do /usr/bin/afplay -v 0.001 /System/Library/Sounds/Submarine.aiff; done"]
                try? music.run()
                try? await Task.sleep(for: .seconds(1))
                await headset.switchSource(to: other)
                let left = Date()
                while Date().timeIntervalSince(left) < 6, headset.state.source?.address != mac { try? await Task.sleep(for: .milliseconds(20)) }
                ok = headset.state.source?.address == mac
                log("\(ok ? "PASS" : "FAIL") sound came back after \(Int(Date().timeIntervalSince(left) * 1000)) ms, Mac still playing: \(music.isRunning)")
                music.terminate()
            }
            log("headphone mic used by: \(AudioHardware.appUsingHeadsetMic() ?? "nobody"), call: \(headset.state.isOnCall), playing: \(headset.state.isPlaying.map(String.init) ?? "-"), message: \(headset.message ?? "none")")
            await headset.switchSource(to: start)
            log("\(headset.state.source == start ? "PASS" : "FAIL") source restored")
            return ok ? 0 : 1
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
                for mode in original.noiseModes {
                    await cycle("noise \(mode)", .noise(.init(mode: mode, ambientLevel: 7, voiceFocus: true)), restore: .noise(n))
                }
            }
            // The headset ignores the ambient level outside Ambient Sound, so put it back from there.
            if var n = original.noise, original.noiseModes.contains(.ambient) {
                n.mode = .ambient
                headset.perform(.noise(n))
                await headset.settle()
                if let start = original.noise { headset.perform(.noise(start)); await headset.settle() }
            }
            if let on = original.dsee { await cycle("dsee", .dsee(!on), restore: .dsee(on)) }
            if let on = original.speakToChat { await cycle("speak-to-chat", .speakToChat(!on), restore: .speakToChat(on)) }
            if let s = original.chatSensitivity, let t = original.chatTimeout {
                await cycle("chat options", .chatOptions(s == .high ? .low : .high, t == .long ? .short : .long), restore: .chatOptions(s, t))
            }
            if let on = original.pauseWhenRemoved { await cycle("pause when removed", .pauseWhenRemoved(!on), restore: .pauseWhenRemoved(on)) }
            if let v = original.autoPowerOff { await cycle("auto power off", .autoPowerOff(v == .never ? .whenTakenOff : .never), restore: .autoPowerOff(v)) }
            if let button = original.noiseButton { await cycle("noise button", .noiseButton(button == .all ? .cancellingAmbient : .all), restore: .noiseButton(button)) }
            if let v = original.volume, v > 0 { await cycle("volume", .volume(v - 2), restore: .volume(v)) }
            if let eq = original.equalizer, eq.bands.count == 5, original.presets.contains(0x16) {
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
        now.isPlaying = nil; before.isPlaying = nil; now.soundLevel = nil; before.soundLevel = nil; now.isOnCall = false; before.isOnCall = false
        if now != before { failed += 1; log("FAIL settings differ from the start: \(now)") } else { log("PASS all original settings restored") }
        log("Done, \(failed) failed")
        return failed == 0 ? 0 : 1
    }
}

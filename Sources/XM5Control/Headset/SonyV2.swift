import Foundation

/// Decoding for the newer protocol (WH-1000XM5, WH-1000XM6, WF-1000XM5, WF-1000XM6).
/// It mostly encodes on as 0x00 and off as 0x01; the exceptions are noted inline.
extension HeadsetState {
    /// The second message table: which devices are connected.
    mutating func decodeV2More(_ command: UInt8, _ r: inout ByteReader) throws {
        switch command {
        case 0x07:
            _ = try r.u8()
            moreFunctions = []
            for _ in 0..<Int(try r.u8()) {
                moreFunctions.insert(try r.u8())
                _ = try r.u8()
            }
        case 0x5B, 0x59:
            guard try r.u8() == levelType else { return }
            let level = try r.u8()
            soundLevel = level == 0xFF ? nil : Int(level)
        case 0x37, 0x39:
            let type = try r.u8()
            guard type == 0x00 || type == 0x02 else { return }
            var found: [LinkedDevice] = []
            for _ in 0..<Int(try r.u8()) {
                let address = String(decoding: try r.take(17), as: UTF8.self).uppercased()
                let slot = try r.u8()
                if type == 0x02 { try r.skip(3) }
                let name = try r.string()
                if slot != 0 { found.append(LinkedDevice(address: address, name: name, slot: slot)) }
            }
            devices = found
            sourceSlot = try r.u8()
        default: break
        }
    }

    mutating func decodeV2(_ command: UInt8, _ r: inout ByteReader) throws {
        switch command {
        case 0x05: try decodeDeviceInfo(&r)
        case 0x07:
            _ = try r.u8()
            var found: Set<UInt8> = []
            for _ in 0..<Int(try r.u8()) {
                found.insert(try r.u8())
                _ = try r.u8()
            }
            functions = found
        case 0x13, 0x15:
            if try r.u8() == 0x02 { codec = try r.u8() }
        case 0x21:
            guard [0x04, 0x05].contains(try r.u8()) else { return }
            autoPowerOffOptions = try r.take(Int(try r.u8())).map(AutoPowerOff.init)
        case 0x23, 0x25:
            switch try r.u8() {
            case 0x00, 0x08: try decodeBattery(pair: false, &r)
            case 0x01, 0x09: try decodeBattery(pair: true, &r)
            default: break
            }
        case 0x27, 0x29:
            if try r.u8() == powerOffSelector { autoPowerOff = AutoPowerOff(rawValue: try r.u8()) }
        case 0x51: try decodeEqualizerCapability(&r)
        case 0x53, 0x55:
            _ = try r.u8()
            equalizerAvailable = try r.u8() == 0x00
        case 0x57, 0x59: try decodeEqualizer(&r)
        case 0x67, 0x69:
            let type = try r.u8()
            if type == 0x30 { noiseButton = NoiseButton(rawValue: try r.u8()); return }
            guard type == noiseSelector else { return }
            _ = try r.u8()
            let active = try r.u8() == 0x01
            let ambient = try type == 0x22 || r.u8() == 0x01
            let voice = try r.u8() == 0x01
            noise = NoiseControl(mode: active ? (ambient ? .ambient : .noiseCancelling) : .off,
                                 ambientLevel: Int(try r.u8()), voiceFocus: voice)
            if type == 0x19 { adaptiveAmbient = try r.take(2) }
        case 0xA3, 0xA5:
            guard try r.u8() == 0x01 else { return }
            _ = try r.u8()
            isPlaying = try r.u8() == 0x01
            isOnCall = try r.u8() == 0x01
        case 0xA7, 0xA9:
            if try r.u8() == 0x20 { volume = Int(try r.u8()) }
        case 0xD1:
            let slot = try r.u8()
            guard try r.u8() == 0x00 else { return } // booleans only
            _ = try r.u8()
            settingSlots[try r.string()] = slot
        case 0xD7, 0xD9:
            let slot = try r.u8()
            guard try r.u8() == 0x00 else { return }
            settingValues[slot] = try r.u8() == 0x00
        case 0xE1:
            if try r.u8() == 0x01 { dseeName = Self.dseeName(try r.u8()) }
        case 0xE7, 0xE9:
            switch try r.u8() {
            case 0x00: priority = ConnectionPriority(rawValue: try r.u8())
            case 0x01: dsee = try r.u8() == 0x01 // on = 1 here
            default: break
            }
        case 0xF7, 0xF9:
            switch try r.u8() {
            case 0x01: pauseWhenRemoved = try r.u8() == 0x00
            case 0x0C: speakToChat = try r.u8() == 0x00
            default: break
            }
        case 0xFB, 0xFD:
            guard try r.u8() == 0x0C else { return }
            chatSensitivity = ChatSensitivity(rawValue: try r.u8())
            chatTimeout = ChatTimeout(rawValue: try r.u8())
        default: break
        }
    }
}

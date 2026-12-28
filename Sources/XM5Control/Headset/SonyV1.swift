// Message layouts follow Open Sound Connect and SonyHeadphonesClient (MIT). See THIRD_PARTY_NOTICES.md.
import Foundation

/// Decoding for the older protocol (MDR-1000X, WH-1000XM2 to XM4, WF-1000XM3, WF-1000XM4). On is 0x01 here.
extension HeadsetState {
    mutating func decodeV1(_ command: UInt8, _ r: inout ByteReader) throws {
        switch command {
        case 0x05: try decodeDeviceInfo(&r)
        case 0x07:
            _ = try r.u8()
            functions = Set(try r.take(Int(try r.u8())))
        case 0x11, 0x13:
            switch try r.u8() {
            case 0x00: try decodeBattery(pair: false, &r)
            case 0x01: try decodeBattery(pair: true, &r)
            default: break
            }
        case 0x19, 0x1B:
            _ = try r.u8()
            codec = try r.u8()
        case 0x51: try decodeEqualizerCapability(&r)
        case 0x53, 0x55:
            _ = try r.u8()
            equalizerAvailable = try r.u8() == 0x00
        case 0x57, 0x59: try decodeEqualizer(&r)
        case 0x61:
            guard try r.u8() == 0x02 else { return }
            let cancelling = try r.u8()
            _ = try r.u8()
            noiseTypes = [cancelling, try r.u8()]
            var highest = 0
            hasVoiceFocus = false
            for _ in 0..<Int(try r.u8()) {
                if try r.u8() == 0x01 { hasVoiceFocus = true }
                highest = max(highest, Int(try r.u8()))
            }
            ambientRange = 1...max(1, highest)
        case 0x67, 0x69:
            guard try r.u8() == 0x02 else { return }
            let active = try r.u8() != 0x00
            _ = try r.u8()
            let cancelling = try r.u8() != 0x00 // 2 is noise cancelling, 1 its wind-reduction form
            _ = try r.u8()
            let voice = try r.u8() == 0x01
            let level = Int(try r.u8())
            // The level reads 0 outside Ambient Sound, so keep the last real one.
            noise = NoiseControl(mode: active ? (cancelling ? .noiseCancelling : .ambient) : .off,
                                 ambientLevel: level > 0 ? level : noise?.ambientLevel ?? ambientRange.upperBound, voiceFocus: voice)
        case 0xA3, 0xA5:
            guard try r.u8() == 0x01 else { return }
            _ = try r.u8()
            isPlaying = try r.u8() == 0x01
        case 0xA7, 0xA9:
            _ = try r.u8()
            if try r.u8() == 0x20 { volume = Int(try r.u8()) }
        case 0xD1:
            let slot = try r.u8()
            _ = try r.u8()
            let key = try r.string()
            _ = try r.string()
            if try r.u8() == 0x01 { settingSlots[key] = slot } // booleans only
        case 0xD7, 0xD9:
            let slot = try r.u8()
            guard try r.u8() == 0x01 else { return }
            settingValues[slot] = try r.u8() == 0x01
        case 0xE1:
            if try r.u8() == 0x02 { dseeName = Self.dseeName(try r.u8()) }
        case 0xE7, 0xE9:
            let type = try r.u8()
            _ = try r.u8()
            if type == 0x01 { priority = ConnectionPriority(rawValue: try r.u8()) }
            if type == 0x02 { dsee = try r.u8() == 0x01 }
        case 0xF1:
            if try r.u8() == 0x04 { autoPowerOffOptions = try r.take(Int(try r.u8())).map(AutoPowerOff.init) }
        case 0xF7, 0xF9:
            let type = try r.u8()
            _ = try r.u8()
            switch type {
            case 0x03: pauseWhenRemoved = try r.u8() == 0x01
            case 0x04: autoPowerOff = AutoPowerOff(rawValue: try r.u8())
            case 0x05: speakToChat = try r.u8() == 0x01
            default: break
            }
        case 0xFB, 0xFD:
            guard try r.u8() == 0x05 else { return }
            _ = try r.u8()
            chatSensitivity = ChatSensitivity(rawValue: try r.u8())
            chatVoiceFocus = try r.u8()
            chatTimeout = ChatTimeout(rawValue: try r.u8())
        default: break
        }
    }
}

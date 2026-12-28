import Foundation

enum NoiseMode: String, CaseIterable, Sendable {
    case noiseCancelling, ambient, off
    var title: String {
        switch self {
        case .noiseCancelling: "Noise Cancelling"
        case .ambient: "Ambient Sound"
        case .off: "Off"
        }
    }
}

struct NoiseControl: Equatable, Sendable {
    var mode: NoiseMode
    var ambientLevel: Int
    var voiceFocus: Bool
}

struct Equalizer: Equatable, Sendable {
    static let frequencies = ["400 Hz", "1 kHz", "2.5 kHz", "6.3 kHz", "16 kHz"]
    static let range = -10...10
    static let manualPreset: UInt8 = 0xA0

    var preset: UInt8
    var clearBass: Int
    var bands: [Int]

    /// Manual and Custom slots store their own curve; the others are fixed by Sony.
    static func isEditable(_ preset: UInt8) -> Bool { (0xA0...0xA2).contains(preset) }

    static func name(of preset: UInt8) -> String {
        switch preset {
        case 0x00: "Flat"
        case 0x10: "Bright"
        case 0x11: "Excited"
        case 0x12: "Mellow"
        case 0x13: "Relaxed"
        case 0x14: "Vocal"
        case 0x15: "Treble Boost"
        case 0x16: "Bass Boost"
        case 0x17: "Speech"
        case 0xA0: "Manual"
        case 0xA1: "Custom 1"
        case 0xA2: "Custom 2"
        default: String(format: "Preset %02X", preset)
        }
    }
}

enum ConnectionPriority: UInt8, Sendable { case soundQuality = 0, stableConnection = 1 }

enum ChatSensitivity: UInt8, CaseIterable, Sendable {
    case auto, high, low
    var title: String { ["Auto", "High", "Low"][Int(rawValue)] }
}

enum ChatTimeout: UInt8, CaseIterable, Sendable {
    case short, standard, long, never
    var title: String { ["Short", "Standard", "Long", "Never"][Int(rawValue)] }
}

enum AutoPowerOff: UInt8, CaseIterable, Sendable {
    case whenTakenOff = 0x10, never = 0x11
    var title: String { self == .whenTakenOff ? "When taken off" : "Never" }
}

/// Everything the headset has reported. `apply` is the only place replies are decoded.
/// Sony's V2 protocol mostly encodes on as 0x00 and off as 0x01; the exceptions are noted inline.
struct HeadsetState: Equatable, Sendable {
    var model: String?
    var firmware: String?
    var functions: Set<UInt8> = []
    var battery: Int?
    var isCharging = false
    var codec: UInt8?
    var noise: NoiseControl?
    var presets: [UInt8] = []
    var equalizer: Equalizer?
    var equalizerAvailable = true
    var dsee: Bool?
    var priority: ConnectionPriority?
    var speakToChat: Bool?
    var chatSensitivity: ChatSensitivity?
    var chatTimeout: ChatTimeout?
    var pauseWhenRemoved: Bool?
    var autoPowerOff: AutoPowerOff?
    /// Playback and calls from any connected device, including a phone.
    var isPlaying: Bool?
    var isOnCall = false
    var settingSlots: [String: UInt8] = [:]
    var settingValues: [UInt8: Bool] = [:]

    /// Until the headset has reported playback, assume it is in use rather than risk cutting it off.
    var isInUse: Bool { isPlaying != false || isOnCall }

    static let multipointKey = "MULTIPOINT_SETTING"
    var multipoint: Bool? { settingSlots[Self.multipointKey].flatMap { settingValues[$0] } }

    var codecName: String? {
        switch codec {
        case 0x01: "SBC"
        case 0x02: "AAC"
        case 0x10: "LDAC"
        case 0x20: "aptX"
        case 0x21: "aptX HD"
        case 0x30: "LC3"
        default: nil
        }
    }

    mutating func apply(_ frame: MDRFrame) throws {
        guard frame.type == .dataMdr, let command = frame.payload.first else { return }
        var r = ByteReader(frame.payload, offset: 1)
        switch command {
        case 0x05:
            switch try r.u8() {
            case 0x01: model = try r.string()
            case 0x02: firmware = try r.string()
            default: break
            }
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
        case 0x23, 0x25:
            guard [0x00, 0x08].contains(try r.u8()) else { return }
            let level = Int(try r.u8())
            guard level <= 100 else { return }
            battery = level
            isCharging = try r.u8() == 0x01
        case 0x27, 0x29:
            if try r.u8() == 0x05 { autoPowerOff = AutoPowerOff(rawValue: try r.u8()) }
        case 0x51:
            _ = try r.u8()
            guard try r.u8() == 6 else { return } // Clear Bass + 5 bands, the XM5 layout
            _ = try r.u8()
            var ids: [UInt8] = []
            for _ in 0..<Int(try r.u8()) {
                ids.append(try r.u8())
                _ = try r.string()
            }
            presets = ids
        case 0x53, 0x55:
            _ = try r.u8()
            equalizerAvailable = try r.u8() == 0x00
        case 0x57, 0x59:
            _ = try r.u8()
            let preset = try r.u8()
            guard try r.u8() == 6 else { return }
            let raw = try r.take(6).map { Int($0) - 10 }
            equalizer = Equalizer(preset: preset, clearBass: raw[0], bands: Array(raw[1...]))
        case 0x67, 0x69:
            guard try r.u8() == 0x17 else { return }
            _ = try r.u8()
            let active = try r.u8() == 0x01
            let ambient = try r.u8() == 0x01
            let voice = try r.u8() == 0x01
            noise = NoiseControl(mode: active ? (ambient ? .ambient : .noiseCancelling) : .off,
                                 ambientLevel: Int(try r.u8()), voiceFocus: voice)
        case 0xA3, 0xA5:
            guard try r.u8() == 0x01 else { return }
            _ = try r.u8()
            let playing = try r.u8() == 0x01
            isOnCall = try r.u8() == 0x01
            isPlaying = playing
        case 0xD1:
            let slot = try r.u8()
            guard try r.u8() == 0x00 else { return } // booleans only
            _ = try r.u8()
            settingSlots[try r.string()] = slot
        case 0xD7, 0xD9:
            let slot = try r.u8()
            guard try r.u8() == 0x00 else { return }
            settingValues[slot] = try r.u8() == 0x00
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
        default:
            break
        }
    }
}

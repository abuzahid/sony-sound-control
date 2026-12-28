import Foundation

enum NoiseMode: String, CaseIterable, Codable, Sendable {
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

/// Which modes a press of the headset's noise button steps through.
enum NoiseButton: UInt8, CaseIterable, Sendable {
    case all = 0x01, cancellingAmbient = 0x02, cancellingOff = 0x03, ambientOff = 0x04
    var title: String {
        switch self {
        case .all: "Cancelling, Ambient, Off"
        case .cancellingAmbient: "Cancelling, Ambient"
        case .cancellingOff: "Cancelling, Off"
        case .ambientOff: "Ambient, Off"
        }
    }
}

struct Equalizer: Equatable, Sendable {
    static let manualPreset: UInt8 = 0xA0

    var preset: UInt8
    /// Nil on ten-band models, which have no separate bass control.
    var clearBass: Int?
    var bands: [Int]

    /// Manual and Custom slots store their own curve; the others are fixed by Sony.
    static func isEditable(_ preset: UInt8) -> Bool { (0xA0...0xAF).contains(preset) }

    static func label(band: Int, of count: Int) -> String {
        switch count {
        case 5: ["400 Hz", "1 kHz", "2.5 kHz", "6.3 kHz", "16 kHz"][band]
        case 10: ["31 Hz", "63 Hz", "125 Hz", "250 Hz", "500 Hz", "1 kHz", "2 kHz", "4 kHz", "8 kHz", "16 kHz"][band]
        default: "Band \(band + 1)"
        }
    }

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
        case 0x30: "Heavy"
        case 0x31: "Clear"
        case 0x32: "Hard"
        case 0x33: "Soft"
        case 0xA0: "Manual"
        case 0xA1...0xAF: "Custom \(preset - 0xA0)"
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

/// The headset's own power-off setting. Which values exist depends on the model.
struct AutoPowerOff: RawRepresentable, Hashable, Sendable {
    let rawValue: UInt8
    static let whenTakenOff = AutoPowerOff(rawValue: 0x10)
    static let never = AutoPowerOff(rawValue: 0x11)

    var title: String {
        switch rawValue {
        case 0x00: "After 5 minutes"
        case 0x01: "After 30 minutes"
        case 0x02: "After 1 hour"
        case 0x03: "After 3 hours"
        case 0x04: "After 15 minutes"
        case 0x10: "When taken off"
        case 0x11: "Never"
        default: String(format: "Setting %02X", rawValue)
        }
    }
}

/// A phone or computer connected to the headset.
struct LinkedDevice: Equatable, Sendable, Identifiable {
    var address: String
    var name: String
    /// 1 or 2 while connected.
    var slot: UInt8
    var id: String { address }
}

/// Everything the headset has reported. `apply` is the only place replies are decoded.
struct HeadsetState: Equatable, Sendable {
    var family = SonyFamily.v2
    var model: String?
    var firmware: String?
    var functions: Set<UInt8> = []
    /// Functions from the newer protocol's second message table.
    var moreFunctions: Set<UInt8> = []
    var battery: Int?
    var isCharging = false
    var codec: UInt8?
    var volume: Int?
    var noise: NoiseControl?
    var ambientRange = 0...20
    var hasVoiceFocus = true
    var presets: [UInt8] = []
    var equalizer: Equalizer?
    var equalizerAvailable = true
    /// Bands run from minus this to plus this; the headset sends them with this added.
    var bandLimit = 10
    /// The modes the noise button steps through.
    var noiseButton: NoiseButton?
    /// How loud the headset is playing, in decibels. Nil while nothing plays.
    var soundLevel: Int?
    var dsee: Bool?
    var dseeName = "DSEE"
    var priority: ConnectionPriority?
    var speakToChat: Bool?
    var chatSensitivity: ChatSensitivity?
    var chatTimeout: ChatTimeout?
    var chatVoiceFocus: UInt8 = 0
    var pauseWhenRemoved: Bool?
    var autoPowerOff: AutoPowerOff?
    var autoPowerOffOptions: [AutoPowerOff] = []
    /// Playback and calls from any connected device, including a phone.
    var isPlaying: Bool?
    var isOnCall = false
    var devices: [LinkedDevice] = []
    var sourceSlot: UInt8 = 0
    var settingSlots: [String: UInt8] = [:]
    var settingValues: [UInt8: Bool] = [:]
    /// Bytes the headset expects back unchanged when its noise setting is written.
    var noiseTypes: [UInt8] = [0x02, 0x01]
    var adaptiveAmbient: [UInt8] = [0x00, 0x00]

    /// Until the headset has reported playback, assume it is in use rather than risk cutting it off.
    var isInUse: Bool { isPlaying != false || isOnCall }

    /// The connected device whose sound is playing.
    var source: LinkedDevice? { devices.first { $0.slot == sourceSlot } }
    var canSwitchSource: Bool { family == .v2 && moreFunctions.contains(0x31) && devices.count > 1 }

    static let multipointKey = "MULTIPOINT_SETTING"
    var multipoint: Bool? { settingSlots[Self.multipointKey].flatMap { settingValues[$0] } }

    var noiseModes: [NoiseMode] { noiseSelector == 0x22 ? [.ambient, .off] : NoiseMode.allCases }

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

    /// Ignores a malformed reply as a whole, so half of it never reaches the interface.
    mutating func apply(_ frame: MDRFrame) throws {
        guard let command = frame.payload.first else { return }
        var next = self
        var reader = ByteReader(frame.payload, offset: 1)
        if frame.type == .dataMdrNo2, family == .v2 {
            try next.decodeV2More(command, &reader)
            self = next
            return
        }
        guard frame.type == .dataMdr else { return }
        switch family {
        case .v1: try next.decodeV1(command, &reader)
        case .v2: try next.decodeV2(command, &reader)
        }
        self = next
    }

    // MARK: Replies both families share

    mutating func decodeDeviceInfo(_ r: inout ByteReader) throws {
        switch try r.u8() {
        case 0x01: model = try r.string()
        case 0x02: firmware = try r.string()
        default: break
        }
    }

    /// Earbuds report each side. A bud that is off or in its case reports 0, so show the lower of the rest.
    mutating func decodeBattery(pair: Bool, _ r: inout ByteReader) throws {
        var levels = [Int(try r.u8())], charging = try r.u8() == 0x01
        if pair {
            levels.append(Int(try r.u8()))
            charging = try r.u8() == 0x01 && charging
        }
        guard levels.allSatisfy({ $0 <= 100 }) else { return }
        battery = levels.filter { $0 > 0 }.min() ?? 0
        isCharging = charging
    }

    mutating func decodeEqualizerCapability(_ r: inout ByteReader) throws {
        let type = try r.u8()
        _ = try r.u8()
        let steps = Int(try r.u8())
        if family == .v2, type == 0x03 { _ = try r.u8() }
        var ids: [UInt8] = []
        for _ in 0..<Int(try r.u8()) {
            ids.append(try r.u8())
            _ = try r.string()
        }
        bandLimit = max(1, (steps - 1) / 2)
        presets = ids
    }

    mutating func decodeEqualizer(_ r: inout ByteReader) throws {
        _ = try r.u8()
        let preset = try r.u8()
        let raw = try r.take(Int(try r.u8())).map { Int($0) - bandLimit }
        guard !raw.isEmpty else { equalizer?.preset = preset; return }
        // Six values are Clear Bass and five bands.
        equalizer = raw.count == 6 ? Equalizer(preset: preset, clearBass: raw[0], bands: Array(raw[1...]))
            : Equalizer(preset: preset, clearBass: nil, bands: raw)
    }

    static func dseeName(_ type: UInt8) -> String {
        switch type {
        case 0x00: "DSEE HX"
        case 0x02: "DSEE Extreme"
        case 0x03: "DSEE Ultimate"
        default: "DSEE"
        }
    }
}

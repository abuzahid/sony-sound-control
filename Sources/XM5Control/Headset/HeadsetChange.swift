import Foundation

/// One setting change: the bytes that write it, the bytes that read it back, and what "it worked" means.
enum HeadsetChange: Equatable, Sendable {
    case noise(NoiseControl)
    case preset(UInt8)
    case equalizer(Equalizer)
    case dsee(Bool)
    case priority(ConnectionPriority)
    case speakToChat(Bool)
    case chatOptions(ChatSensitivity, ChatTimeout)
    case pauseWhenRemoved(Bool)
    case autoPowerOff(AutoPowerOff)
    case volume(Int)
    case noiseButton(NoiseButton)
    case setting(key: String, slot: UInt8, on: Bool)

    /// The messages that make this change on the connected model. Empty when the model has no such setting.
    func writes(_ s: HeadsetState) -> [[UInt8]] { s.family == .v1 ? writesV1(s) : writesV2(s) }

    private func writesV2(_ s: HeadsetState) -> [[UInt8]] {
        func flag(_ on: Bool) -> UInt8 { on ? 0x00 : 0x01 }
        switch self {
        case .noise(let n):
            guard let type = s.noiseSelector else { return [] }
            let active: UInt8 = n.mode == .off ? 0 : 1, voice: UInt8 = n.voiceFocus ? 1 : 0, level = Self.level(n, s)
            if type == 0x22 { return [[0x68, type, 0x01, active, voice, level]] }
            let base: [UInt8] = [0x68, type, 0x01, active, n.mode == .ambient ? 1 : 0, voice, level]
            guard type == 0x19 else { return [base] }
            // Choosing a level by hand ends the headset's automatic level.
            let automatic = n.ambientLevel == s.noise?.ambientLevel ? s.adaptiveAmbient[0] : 0x00
            return [base + [automatic, s.adaptiveAmbient[1]]]
        case .preset(let id): return s.equalizerSelector.map { [[0x58, $0, id, 0x00]] } ?? []
        case .equalizer(let eq):
            let steps = Self.steps(eq, s)
            return s.equalizerSelector.map { [[0x58, $0, eq.preset, UInt8(steps.count)] + steps] } ?? []
        case .dsee(let on): return [[0xE8, 0x01, on ? 1 : 0]]
        case .priority(let p): return [[0xE8, 0x00, p.rawValue]]
        case .speakToChat(let on): return [[0xF8, 0x0C, flag(on), 0x01]]
        case .chatOptions(let sensitivity, let timeout): return [[0xFC, 0x0C, sensitivity.rawValue, timeout.rawValue]]
        case .pauseWhenRemoved(let on): return [[0xF8, 0x01, flag(on)]]
        case .autoPowerOff(let value): return s.powerOffSelector.map { [[0x28, $0, value.rawValue, 0x00]] } ?? []
        case .volume(let value): return [[0xA8, 0x20, UInt8(min(30, max(0, value)))]]
        case .noiseButton(let value): return s.noiseButton == nil ? [] : [[0x68, 0x30, value.rawValue]]
        case .setting(_, let slot, let on): return [[0xD8, slot, 0x00, flag(on)]]
        }
    }

    private func writesV1(_ s: HeadsetState) -> [[UInt8]] {
        func flag(_ on: Bool) -> UInt8 { on ? 0x01 : 0x00 }
        switch self {
        case .noise(let n):
            guard let type = s.noiseSelector else { return [] }
            // 0x00 off, 0x01 turning on, 0x11 finished adjusting. Off keeps the mode that was active.
            let effect: UInt8 = n.mode == .off ? 0x00 : s.noise?.mode == .off ? 0x01 : 0x11
            let shown = n.mode == .off ? s.noise?.mode ?? .noiseCancelling : n.mode
            let voice: UInt8 = n.voiceFocus && s.hasVoiceFocus ? 0x01 : 0x00
            return [[0x68, type, effect, s.noiseTypes[0], shown == .ambient ? 0x00 : 0x02, s.noiseTypes[1], voice,
                     shown == .ambient ? Self.level(n, s) : 0x00]]
        case .preset(let id): return s.equalizerSelector.map { [[0x58, $0, id, 0x00]] } ?? []
        case .equalizer(let eq):
            guard let type = s.equalizerSelector else { return [] }
            // Levels always go to the active preset (0xFF), so an editable one has to be selected first.
            let select: [[UInt8]] = eq.preset == s.equalizer?.preset ? [] : [[0x58, type, eq.preset, 0x00]]
            let steps = Self.steps(eq, s)
            return select + [[0x58, type, 0xFF, UInt8(steps.count)] + steps]
        case .dsee(let on): return [[0xE8, 0x02, 0x00, flag(on)]]
        case .priority(let p): return [[0xE8, 0x01, 0x00, p.rawValue]]
        case .speakToChat(let on): return [[0xF8, 0x05, 0x01, flag(on)]]
        case .chatOptions(let sensitivity, let timeout): return [[0xFC, 0x05, 0x00, sensitivity.rawValue, s.chatVoiceFocus, timeout.rawValue]]
        case .pauseWhenRemoved(let on): return [[0xF8, 0x03, 0x00, flag(on)]]
        case .autoPowerOff(let value): return s.powerOffSelector.map { [[0xF8, $0, 0x01, value.rawValue, value.rawValue]] } ?? []
        case .volume(let value): return [[0xA8, 0x01, 0x20, UInt8(min(30, max(0, value)))]]
        case .noiseButton: return []
        case .setting(_, let slot, let on): return [[0xD8, slot, 0x01, flag(on)]]
        }
    }

    private static func level(_ n: NoiseControl, _ s: HeadsetState) -> UInt8 {
        UInt8(min(s.ambientRange.upperBound, max(s.ambientRange.lowerBound, n.ambientLevel)))
    }

    private static func steps(_ eq: Equalizer, _ s: HeadsetState) -> [UInt8] {
        ((eq.clearBass.map { [$0] } ?? []) + eq.bands).map { UInt8(min(s.bandLimit, max(-s.bandLimit, $0)) + s.bandLimit) }
    }

    /// Every "set" command is its "get" command plus two.
    func read(_ s: HeadsetState) -> [UInt8]? {
        if case .volume = self { return s.volumeRead }
        return writes(s).last.map { [$0[0] - 2, $0[1]] }
    }

    /// Changes of the same kind replace each other while they wait, so dragging a slider stays responsive.
    var key: String {
        switch self {
        case .noise: "noise"
        case .preset, .equalizer: "equalizer"
        case .dsee: "dsee"
        case .priority: "priority"
        case .speakToChat: "speakToChat"
        case .chatOptions: "chatOptions"
        case .pauseWhenRemoved: "pause"
        case .autoPowerOff: "powerOff"
        case .volume: "volume"
        case .noiseButton: "noiseButton"
        case .setting(let key, _, _): key
        }
    }

    /// The headset drops and restarts its Bluetooth link to apply these.
    var reconnects: Bool {
        switch self {
        case .priority: true
        case .setting(let key, _, _): key == HeadsetState.multipointKey
        default: false
        }
    }

    var title: String {
        switch self {
        case .noise: "Noise control"
        case .preset, .equalizer: "Equalizer"
        case .dsee: "DSEE"
        case .priority: "Connection priority"
        case .speakToChat, .chatOptions: "Speak-to-Chat"
        case .pauseWhenRemoved: "Pause when removed"
        case .autoPowerOff: "Automatic power off"
        case .volume: "Volume"
        case .noiseButton: "Noise button"
        case .setting(let key, _, _): key == HeadsetState.multipointKey ? "Two-device connection" : "This setting"
        }
    }

    func applied(to state: HeadsetState) -> HeadsetState {
        var s = state
        switch self {
        case .noise(let n): s.noise = n
        case .preset(let id): s.equalizer?.preset = id
        case .equalizer(let eq): s.equalizer = eq
        case .dsee(let on): s.dsee = on
        case .priority(let p): s.priority = p
        case .speakToChat(let on): s.speakToChat = on
        case .chatOptions(let sensitivity, let timeout): s.chatSensitivity = sensitivity; s.chatTimeout = timeout
        case .pauseWhenRemoved(let on): s.pauseWhenRemoved = on
        case .autoPowerOff(let value): s.autoPowerOff = value
        case .volume(let value): s.volume = value
        case .noiseButton(let value): s.noiseButton = value
        case .setting(_, let slot, let on): s.settingValues[slot] = on
        }
        return s
    }

    /// True when the headset's own report already matches this change.
    func isConfirmed(by state: HeadsetState) -> Bool {
        if case .noise(let n) = self, n.mode != .ambient { return state.noise?.mode == n.mode }
        // Bluetooth volume can round to the next step.
        if case .volume(let wanted) = self { return state.volume.map { abs($0 - wanted) <= 1 } ?? false }
        return applied(to: state) == state
    }
}

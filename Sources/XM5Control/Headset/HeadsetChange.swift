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
    case setting(key: String, slot: UInt8, on: Bool)

    private static func flag(_ on: Bool) -> UInt8 { on ? 0x00 : 0x01 }

    var write: [UInt8] {
        switch self {
        case .noise(let n):
            [0x68, 0x17, 0x01, n.mode == .off ? 0 : 1, n.mode == .ambient ? 1 : 0, n.voiceFocus ? 1 : 0,
             UInt8(min(20, max(0, n.ambientLevel)))]
        case .preset(let id): [0x58, 0x00, id, 0x00]
        case .equalizer(let eq):
            [0x58, 0x00, eq.preset, 0x06] + ([eq.clearBass] + eq.bands).map { UInt8(min(10, max(-10, $0)) + 10) }
        case .dsee(let on): [0xE8, 0x01, on ? 1 : 0]
        case .priority(let p): [0xE8, 0x00, p.rawValue]
        case .speakToChat(let on): [0xF8, 0x0C, Self.flag(on), 0x01]
        case .chatOptions(let s, let t): [0xFC, 0x0C, s.rawValue, t.rawValue]
        case .pauseWhenRemoved(let on): [0xF8, 0x01, Self.flag(on)]
        case .autoPowerOff(let value): [0x28, 0x05, value.rawValue, 0x00]
        case .setting(_, let slot, let on): [0xD8, slot, 0x00, Self.flag(on)]
        }
    }

    /// Every V2 "set" command is its "get" command plus two.
    var read: [UInt8] { [write[0] - 2, write[1]] }

    /// Changes with the same key replace each other while they wait, so dragging a slider stays responsive.
    var key: [UInt8] { read }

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
        case .dsee: "DSEE Extreme"
        case .priority: "Connection priority"
        case .speakToChat, .chatOptions: "Speak-to-Chat"
        case .pauseWhenRemoved: "Pause when removed"
        case .autoPowerOff: "Automatic power off"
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
        case .setting(_, let slot, let on): s.settingValues[slot] = on
        }
        return s
    }

    /// True when the headset's own report already matches this change.
    func isConfirmed(by state: HeadsetState) -> Bool {
        if case .noise(let n) = self, n.mode != .ambient { return state.noise?.mode == n.mode }
        return applied(to: state) == state
    }
}

import Foundation

enum SceneEqualizer: Codable, Equatable, Hashable, Sendable {
    case preset(UInt8)
    case curve(SavedCurve)

    var title: String {
        switch self {
        case .preset(let id): Equalizer.name(of: id)
        case .curve(let curve): curve.name
        }
    }
}

enum SceneStart: Codable, Equatable, Hashable, Sendable {
    case manual
    case app(bundle: String, name: String)
    case macCall
    case time(minute: Int, weekdaysOnly: Bool)

    var title: String {
        switch self {
        case .manual: "Starts when you choose it"
        case .app(_, let name): "Starts with \(name)"
        case .macCall: "Starts with calls on this Mac"
        case .time(let minute, let weekdays): "Starts at \(Self.clock(minute))\(weekdays ? " on weekdays" : "")"
        }
    }

    static func clock(_ minute: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    /// True when the start time falls between two checks. A Mac that slept through it does not start the scene hours late.
    func isDue(after last: Date, now: Date, calendar: Calendar = .current) -> Bool {
        guard case .time(let minute, let weekdaysOnly) = self,
              let start = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: now) else { return false }
        if weekdaysOnly, calendar.isDateInWeekend(now) { return false }
        return last < start && start <= now && now.timeIntervalSince(start) < 600
    }
}

/// A named set of settings. Nil means the scene leaves that setting alone.
struct SoundScene: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var noise: NoiseMode?
    var ambientLevel = 12
    var voiceFocus = false
    var equalizer: SceneEqualizer?
    var dsee: Bool?
    var speakToChat: Bool?
    var mic: MicChoice?
    var start = SceneStart.manual

    static func starters(equalizer: Equalizer?) -> [SoundScene] {
        var current: SceneEqualizer?
        if let eq = equalizer {
            current = Equalizer.isEditable(eq.preset) ? .curve(SavedCurve(name: "My curve", clearBass: eq.clearBass, bands: eq.bands)) : .preset(eq.preset)
        }
        return [SoundScene(name: "Meeting", noise: .noiseCancelling, mic: .mac),
                SoundScene(name: "Focus", noise: .noiseCancelling, equalizer: .preset(0x00)),
                SoundScene(name: "Music", noise: .noiseCancelling, equalizer: current, dsee: true)]
    }

    /// Only what differs from the headset and what this model supports.
    func changes(from s: HeadsetState) -> [HeadsetChange] {
        var list: [HeadsetChange] = []
        if let wanted = wantedNoise(s), !hasNoise(s) { list.append(.noise(wanted)) }
        if !hasEqualizer(s) {
            switch equalizer {
            case .preset(let id) where s.presets.contains(id): list.append(.preset(id))
            case .curve(let curve) where curve.bands.count == s.equalizer?.bands.count:
                list.append(.equalizer(Equalizer(preset: Equalizer.manualPreset, clearBass: curve.clearBass, bands: curve.bands)))
            default: break
            }
        }
        if let dsee, s.dsee != nil, s.dsee != dsee { list.append(.dsee(dsee)) }
        if let speakToChat, s.speakToChat != nil, s.speakToChat != speakToChat { list.append(.speakToChat(speakToChat)) }
        return list
    }

    private func wantedNoise(_ s: HeadsetState) -> NoiseControl? {
        guard let noise, var wanted = s.noise, s.noiseModes.contains(noise) else { return nil }
        wanted.mode = noise
        if noise == .ambient { wanted.ambientLevel = ambientLevel; wanted.voiceFocus = voiceFocus && s.hasVoiceFocus }
        return wanted
    }

    private func hasNoise(_ s: HeadsetState) -> Bool {
        guard let noise else { return false }
        guard noise == .ambient else { return s.noise?.mode == noise }
        return s.noise == wantedNoise(s)
    }

    private func hasEqualizer(_ s: HeadsetState) -> Bool {
        switch equalizer {
        case .preset(let id): s.equalizer?.preset == id
        case .curve(let curve): s.equalizer.map { Equalizer.isEditable($0.preset) && $0.bands == curve.bands && $0.clearBass == curve.clearBass } ?? false
        case nil: false
        }
    }

    /// Puts back what the scene changed. A setting the person has changed since then stays as it is.
    func restore(_ before: HeadsetState, from s: HeadsetState) -> [HeadsetChange] {
        var list: [HeadsetChange] = []
        if hasNoise(s), let old = before.noise, old != s.noise { list.append(.noise(old)) }
        if hasEqualizer(s), let old = before.equalizer, old != s.equalizer {
            list.append(Equalizer.isEditable(old.preset) ? .equalizer(old) : .preset(old.preset))
        }
        if let dsee, s.dsee == dsee, let old = before.dsee, old != dsee { list.append(.dsee(old)) }
        if let speakToChat, s.speakToChat == speakToChat, let old = before.speakToChat, old != speakToChat { list.append(.speakToChat(old)) }
        return list
    }

    func isActive(_ s: HeadsetState, mic current: MicChoice) -> Bool { changes(from: s).isEmpty && (mic == nil || mic == current) }

    var summary: String {
        var parts: [String] = []
        if let noise { parts.append(noise == .ambient ? "Ambient Sound \(ambientLevel)" : noise == .off ? "Noise control off" : noise.title) }
        if let equalizer { parts.append("\(equalizer.title) equalizer") }
        if let dsee { parts.append(dsee ? "DSEE on" : "DSEE off") }
        if let speakToChat { parts.append(speakToChat ? "Speak-to-Chat on" : "Speak-to-Chat off") }
        if let mic { parts.append(mic == .automatic ? "Automatic microphone" : mic.title) }
        return parts.isEmpty ? "Changes nothing yet" : parts.joined(separator: ", ")
    }
}

/// Which automatic scene should be on. Pure so the rules can be tested.
struct SceneTriggers: Sendable {
    private var order: [UUID] = []

    /// The scene whose app or call began last wins; when it ends, the one before it returns.
    mutating func update(running: [UUID]) -> UUID? {
        order.removeAll { !running.contains($0) }
        order += running.filter { !order.contains($0) }
        return order.last
    }
}

/// Ignores blips: on after 2 seconds, off after 5.
struct CallDebounce: Sendable {
    private(set) var isOn = false
    private var since: TimeInterval?

    mutating func update(_ raw: Bool, at time: TimeInterval) -> Bool {
        guard raw != isOn else { since = nil; return isOn }
        let began = since ?? time
        since = began
        if time - began >= (raw ? 2 : 5) { isOn = raw; since = nil }
        return isOn
    }
}

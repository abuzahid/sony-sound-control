import Foundation
import Observation
import OSLog

/// Restores the volume after call mode and holds it under a limit. Pure so the rules can be tested.
struct VolumeRule: Sendable {
    struct Now: Sendable {
        var volume: Int
        /// The headphone mic is in use. The headset keeps a separate volume for this.
        var callMode: Bool
        var isMac: Bool
        var restores: Bool
        var limit: Int?
        var time: TimeInterval
    }

    private var candidate: (volume: Int, since: TimeInterval)?
    private var steady: Int?
    private var saved: Int?
    private var wasCall = false
    private var ended: TimeInterval = 0
    private var handled: (volume: Int, time: TimeInterval)?

    /// The volume to set, if any.
    mutating func update(_ now: Now) -> Int? {
        defer { wasCall = now.callMode }
        if now.callMode, !wasCall { saved = steady }
        if !now.callMode, wasCall { ended = now.time; candidate = nil }

        if let limit = now.limit, now.volume > limit {
            // The headset can round to the next step, so one reading is corrected once, not forever.
            if let handled, handled.volume == now.volume, now.time - handled.time < 10 { return nil }
            handled = (now.volume, now.time)
            return limit
        }
        handled = nil
        guard !now.callMode, now.isMac else { return nil }

        if let wanted = saved {
            guard now.restores, now.time - ended < 5 else { saved = nil; return nil }
            // Give the headset a moment to report its music volume.
            guard now.time - ended >= 1, now.volume < wanted - 1 else { return nil }
            saved = nil
            return min(wanted, now.limit ?? wanted)
        }
        // Only a volume that has held for a moment counts, not one that call mode is just replacing.
        if candidate?.volume != now.volume { candidate = (now.volume, now.time) }
        if let candidate, now.time - candidate.since >= 2 { steady = candidate.volume }
        return nil
    }
}

@MainActor
@Observable
final class VolumeGuard {
    static let limits = 5...30
    private(set) var restores = UserDefaults.standard.object(forKey: "volumeMemory") as? Bool ?? true
    private(set) var hasLimit = UserDefaults.standard.bool(forKey: "volumeLimitOn")
    private(set) var limit = UserDefaults.standard.object(forKey: "volumeLimit") as? Int ?? 24

    @ObservationIgnored private let headset: HeadsetController
    @ObservationIgnored private let log = Logger(subsystem: "local.xm5control", category: "volume")
    @ObservationIgnored private var rule = VolumeRule()
    @ObservationIgnored private var timer: Timer?

    init(headset: HeadsetController) { self.headset = headset }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func setRestores(_ on: Bool) { restores = on; UserDefaults.standard.set(on, forKey: "volumeMemory") }
    func setHasLimit(_ on: Bool) { hasLimit = on; UserDefaults.standard.set(on, forKey: "volumeLimitOn") }
    func setLimit(_ value: Int) { limit = value; UserDefaults.standard.set(value, forKey: "volumeLimit") }

    private func tick() {
        let state = headset.state
        guard headset.isConnected, let volume = state.volume else { rule = VolumeRule(); return }
        let isMac = !state.canSwitchSource || state.source?.address == headset.macAddress
        let now = VolumeRule.Now(volume: volume, callMode: AudioHardware.isHeadsetMicRunning(), isMac: isMac, restores: restores,
                                 limit: hasLimit ? limit : nil, time: ProcessInfo.processInfo.systemUptime)
        if let wanted = rule.update(now) {
            log.info("volume \(volume) to \(wanted), limit \(now.limit ?? 0)")
            headset.perform(.volume(wanted))
        }
    }
}

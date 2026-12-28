import Foundation
import Observation

/// Counts unbroken silence. Pure so the rules can be tested.
struct IdleClock: Equatable, Sendable {
    private(set) var silentSince: TimeInterval?

    /// Returns the silent seconds so far. Any use of the headset starts the count again.
    mutating func update(now: TimeInterval, inUse: Bool) -> TimeInterval {
        if inUse { silentSince = nil; return 0 }
        if silentSince == nil { silentSince = now }
        return now - (silentSince ?? now)
    }

    mutating func reset() { silentSince = nil }
}

/// Turns the headset off after a chosen time without sound. The XM5 refuses timed values for its own
/// automatic power off, so the headset is set to "Never" and this app sends the power-off command.
@MainActor
@Observable
final class IdlePowerOff {
    static let choices = [5, 10, 15, 30, 45, 60, 90, 120, 180, 240, 360, 480]

    private(set) var isOn = UserDefaults.standard.bool(forKey: "idlePowerOff")
    private(set) var minutes = UserDefaults.standard.object(forKey: "idlePowerOffMinutes") as? Int ?? 60
    /// Nil while the headset is in use or away.
    private(set) var turnsOffAt: Date?

    @ObservationIgnored private let headset: HeadsetController
    @ObservationIgnored private var clock = IdleClock()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wasConnected = false
    @ObservationIgnored private var turningOff = false

    init(headset: HeadsetController) { self.headset = headset }

    /// Needs a headset that can be turned off remotely and told not to turn itself off.
    var isAvailable: Bool { headset.state.powerOffCommand != nil && headset.state.playbackRead != nil && headset.state.autoPowerOffOptions.contains(.never) }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func turnOn(minutes: Int) {
        isOn = true
        self.minutes = minutes
        store()
        headset.perform(.autoPowerOff(.never))
        tick()
    }

    /// Hands power off back to the headset's own setting.
    func turnOff(headsetSetting: AutoPowerOff) {
        isOn = false
        store()
        headset.perform(.autoPowerOff(headsetSetting))
        tick()
    }

    private func store() {
        clock.reset()
        UserDefaults.standard.set(isOn, forKey: "idlePowerOff")
        UserDefaults.standard.set(minutes, forKey: "idlePowerOffMinutes")
    }

    private func tick() {
        guard isOn, headset.isConnected, isAvailable else {
            clock.reset()
            wasConnected = false
            if turnsOffAt != nil { turnsOffAt = nil }
            return
        }
        if !wasConnected {
            wasConnected = true
            if headset.shown.autoPowerOff != .never { headset.perform(.autoPowerOff(.never)) }
        }
        let inUse = headset.state.isInUse || AudioHardware.headsetInUse()
        // systemUptime stops while the Mac sleeps, so sleep never counts as silence.
        let silent = clock.update(now: ProcessInfo.processInfo.systemUptime, inUse: inUse)
        let left = TimeInterval(minutes * 60) - silent
        if inUse {
            if turnsOffAt != nil { turnsOffAt = nil }
        } else {
            let end = Date().addingTimeInterval(max(0, left))
            if abs((turnsOffAt ?? .distantPast).timeIntervalSince(end)) > 2 { turnsOffAt = end }
        }
        if left <= 0, !turningOff {
            turningOff = true
            Task {
                await headset.turnOffIfSilent()
                clock.reset() // if it did not turn off, try again after another full wait
                turningOff = false
            }
        }
    }

    var status: String {
        guard let turnsOffAt else { return "The timer starts when the sound stops." }
        return "Turns off at \(turnsOffAt.formatted(date: .omitted, time: .shortened)) unless something plays."
    }

    /// Fills the UI for design snapshots.
    func loadDemo() { isOn = true; minutes = 30; turnsOffAt = Date().addingTimeInterval(1500) }

    static func label(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) minutes" }
        if minutes == 60 { return "1 hour" }
        return minutes % 60 == 0 ? "\(minutes / 60) hours" : "\(minutes / 60)½ hours"
    }
}

import Foundation
import Observation
import OSLog

/// Decides when to pause the Mac for a call on the other device, and whether to resume it. Pure so the rules can be tested.
struct CallRule: Sendable {
    enum Action: Equatable, Sendable { case pause, resume }

    struct Now: Sendable {
        var macApps: Set<UInt32>
        /// A call on the phone, with the headset on the phone. The Mac's own calls do not count.
        var phoneCall: Bool
        var isConnected = true
        var time: TimeInterval
    }

    private var paused: (apps: Set<UInt32>, time: TimeInterval, wentQuiet: Bool)?
    private var lastApps: Set<UInt32> = []
    private var wasOnCall = false
    /// The two-device rule may have paused the Mac already, while the phone was ringing.
    private var pausedBySwitch: (apps: Set<UInt32>, time: TimeInterval)?

    mutating func switchPaused(apps: Set<UInt32>, at time: TimeInterval) { pausedBySwitch = (apps, time) }

    mutating func update(_ now: Now) -> Action? {
        defer { wasOnCall = now.phoneCall; lastApps = now.macApps }
        // Without the headset, resuming would play through the speakers.
        guard now.isConnected else { self = Self(); return nil }
        if now.phoneCall {
            if !wasOnCall {
                if !now.macApps.isEmpty {
                    paused = (now.macApps, now.time, false)
                    return .pause
                }
                if let early = pausedBySwitch, now.time - early.time < 60 { paused = (early.apps, early.time, true) }
            }
            if now.macApps.isEmpty { paused?.wentQuiet = true }
            return nil
        }
        guard wasOnCall, let paused else { return nil }
        self.paused = nil
        pausedBySwitch = nil
        // Players can hold their audio open for a few seconds after pausing, so a short call proves nothing.
        let quiet = paused.wentQuiet || now.time - paused.time < 10
        // Anything playing after a quiet spell was started by the person.
        guard quiet, now.macApps.isEmpty || (!paused.wentQuiet && now.macApps.isSubset(of: paused.apps)) else { return nil }
        return .resume
    }
}

/// Pauses the Mac while the person is on a phone call, then carries on where it stopped.
@MainActor
@Observable
final class CallPause {
    private(set) var isOn = UserDefaults.standard.object(forKey: "callPause") as? Bool ?? true

    @ObservationIgnored private let headset: HeadsetController
    @ObservationIgnored private var rule = CallRule()
    @ObservationIgnored private var timer: Timer?
    private static let log = Logger(subsystem: "local.xm5control", category: "call")

    init(headset: HeadsetController) { self.headset = headset }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func setOn(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: "callPause")
        rule = CallRule()
    }

    func switchPaused(apps: Set<UInt32>) { rule.switchPaused(apps: apps, at: ProcessInfo.processInfo.systemUptime) }

    private func tick() {
        guard isOn else { return }
        let state = headset.state
        let onPhone = state.isOnCall && state.source != nil && state.source?.address != headset.macAddress && !AudioHardware.isMacInCall()
        let now = CallRule.Now(macApps: AudioHardware.appsPlayingToHeadset(), phoneCall: onPhone, isConnected: headset.isConnected,
                               time: ProcessInfo.processInfo.systemUptime)
        guard let action = rule.update(now) else { return }
        Self.log.notice("\("\(action)", privacy: .public) mac apps \(now.macApps.count)")
        switch action {
        case .pause: MacMedia.pause()
        case .resume: MacMedia.play()
        }
    }
}

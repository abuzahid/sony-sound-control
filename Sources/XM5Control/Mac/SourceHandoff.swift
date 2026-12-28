import Foundation
import Observation
import OSLog

/// Pauses and resumes whichever Mac app is playing, the same way a keyboard's media key does.
/// macOS has no public call for this, so it is looked up at run time and simply does nothing if Apple removes it.
enum MacMedia {
    private typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool
    private static let send: Send? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let symbol = dlsym(library, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(symbol, to: Send.self)
    }()

    static func pause() { _ = send?(1, nil) }
    static func play() { _ = send?(0, nil) }
}

/// Decides who gives way when both devices play. Pure so the rules can be tested.
struct HandoffRule: Sendable {
    enum Source: Equatable, Sendable { case mac, other }
    enum Action: Equatable, Sendable { case takeOver, pauseMac, returnToMac }

    struct Now: Sendable {
        var macApps: Set<UInt32>
        var source: Source
        /// Playback on the current source. Music reports it; a notification sound does not.
        var isPlaying: Bool
        var onCall: Bool
        var time: TimeInterval
    }

    /// The first moments after a move can still carry the old device's playback state.
    static let settleTime: TimeInterval = 1
    /// A sound that has not turned into playback by now is treated as a notification.
    static let alertTime: TimeInterval = 2.5
    static let retryTime: TimeInterval = 1.5

    private var last: Now?
    /// When the headset left a playing Mac without us knowing why yet.
    private var awaySince: TimeInterval?
    private var returns: [TimeInterval] = []
    private var takeOver: (time: TimeInterval, tries: Int)?
    private var chosenUntil: TimeInterval = -.infinity

    /// True while the app has to find out whether the other device plays music or only an alert.
    var isDeciding: Bool { awaySince != nil }

    mutating func update(_ now: Now) -> Action? {
        defer { last = now }
        guard let last else { return nil }
        guard !now.onCall else { awaySince = nil; takeOver = nil; return nil }
        guard now.source == .other else { awaySince = nil; takeOver = nil; return nil }

        let left = last.source == .mac || last.onCall
        if left, now.time > chosenUntil, !now.macApps.isEmpty { awaySince = now.time }
        if !left, !now.macApps.isSubset(of: last.macApps) {
            awaySince = nil
            takeOver = (now.time, 1)
            return .takeOver
        }
        // The headset can refuse for a moment, for example while a microphone is closing.
        if let attempt = takeOver, now.time - attempt.time >= Self.retryTime {
            guard attempt.tries < 3, !now.macApps.isEmpty else { takeOver = nil; return nil }
            takeOver = (now.time, attempt.tries + 1)
            return .takeOver
        }
        guard let since = awaySince else { return nil }
        guard !now.macApps.isEmpty else { awaySince = nil; return nil }
        if now.isPlaying, now.time - since >= Self.settleTime { awaySince = nil; return .pauseMac }
        guard now.time - since >= Self.alertTime else { return nil }
        awaySince = nil
        returns = returns.filter { now.time - $0 < 30 }
        // A device that keeps taking the sound back is really playing, even if it does not say so.
        guard returns.count < 3 else { returns = []; return .pauseMac }
        returns.append(now.time)
        return .returnToMac
    }

    /// The person picked the other device, so leave the sound there.
    mutating func chooseOther(at time: TimeInterval) { self = Self(); chosenUntil = time + 3 }
    mutating func reset() { self = Self() }
}

/// With two devices connected, the one that started playing last wins and the other is paused.
/// Short sounds such as notifications do not pause the Mac: the sound comes back by itself.
@MainActor
@Observable
final class SourceHandoff {
    private(set) var isOn = UserDefaults.standard.object(forKey: "sourceHandoff") as? Bool ?? true

    @ObservationIgnored private let headset: HeadsetController
    @ObservationIgnored private var rule = HandoffRule()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastLogged = ""
    @ObservationIgnored private var isAsking = false
    private static let log = Logger(subsystem: "local.xm5control", category: "handoff")

    /// Told when this pauses the Mac, in case it was a ringing phone.
    @ObservationIgnored var onPause: (Set<UInt32>) -> Void = { _ in }

    init(headset: HeadsetController) { self.headset = headset }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func setOn(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: "sourceHandoff")
        rule.reset()
    }

    private func tick() {
        let state = headset.state
        guard isOn, headset.isConnected, state.canSwitchSource, let mac = headset.macAddress, let source = state.source else {
            rule.reset()
            return
        }
        let now = HandoffRule.Now(macApps: AudioHardware.appsPlayingToHeadset(), source: source.address == mac ? .mac : .other,
                                  isPlaying: state.isPlaying == true, onCall: state.isOnCall, time: ProcessInfo.processInfo.systemUptime)
        let action = rule.update(now)
        let line = "source \(now.source) playing \(now.isPlaying) call \(now.onCall) mac apps \(now.macApps.count) action \(action.map { "\($0)" } ?? "none")"
        if line != lastLogged { Self.log.notice("\(line, privacy: .public)"); lastLogged = line }
        switch action {
        case .takeOver, .returnToMac:
            if let device = state.devices.first(where: { $0.address == mac }) { Task { await headset.switchSource(to: device, quietly: true) } }
        case .pauseMac:
            MacMedia.pause()
            onPause(now.macApps)
        case nil: break
        }
        if rule.isDeciding, !isAsking {
            isAsking = true
            Task { await headset.refreshPlayback(); isAsking = false }
        }
    }

    /// The person picked a device in the app.
    func choose(_ device: LinkedDevice) {
        if device.address != headset.macAddress {
            MacMedia.pause()
            rule.chooseOther(at: ProcessInfo.processInfo.systemUptime)
        } else { rule.reset() }
        Task { await headset.switchSource(to: device) }
    }
}

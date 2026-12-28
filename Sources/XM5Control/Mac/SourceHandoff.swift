import Foundation
import Observation

/// Pauses whichever Mac app is playing, the same way a keyboard's media key does.
/// macOS has no public call for this, so it is looked up at run time and simply does nothing if Apple removes it.
enum MacMedia {
    private typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool
    private static let send: Send? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let symbol = dlsym(library, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(symbol, to: Send.self)
    }()

    static func pause() { _ = send?(1, nil) }
}

/// Decides who gives way when both devices play. Pure so the rules can be tested.
struct HandoffRule: Equatable, Sendable {
    enum Source: Equatable, Sendable { case mac, other }
    enum Action: Equatable, Sendable { case takeOver, pauseMac }

    private var last: (apps: Set<UInt32>, source: Source)?

    static func == (a: Self, b: Self) -> Bool { a.last?.apps == b.last?.apps && a.last?.source == b.last?.source }

    /// Acts only on a change: another Mac app starting to play, or the headset moving to the other device.
    mutating func update(macApps: Set<UInt32>, source: Source, onCall: Bool) -> Action? {
        defer { last = (macApps, source) }
        guard let last, !onCall else { return nil }
        if source == .other, last.source == .mac { return macApps.isEmpty ? nil : .pauseMac }
        if source == .other, !macApps.isSubset(of: last.apps) { return .takeOver }
        return nil
    }

    mutating func reset() { last = nil }
}

/// With two devices connected, the one that started playing last wins and the other is paused.
@MainActor
@Observable
final class SourceHandoff {
    private(set) var isOn = UserDefaults.standard.object(forKey: "sourceHandoff") as? Bool ?? true

    @ObservationIgnored private let headset: HeadsetController
    @ObservationIgnored private var rule = HandoffRule()
    @ObservationIgnored private var timer: Timer?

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
        let action = rule.update(macApps: AudioHardware.appsPlayingToHeadset(),
                                 source: source.address == mac ? .mac : .other, onCall: state.isOnCall)
        switch action {
        case .takeOver:
            if let device = state.devices.first(where: { $0.address == mac }) { Task { await headset.switchSource(to: device) } }
        case .pauseMac: MacMedia.pause()
        case nil: break
        }
    }

    /// The person picked a device in the app.
    func choose(_ device: LinkedDevice) {
        if device.address != headset.macAddress { MacMedia.pause() }
        rule.reset()
        Task { await headset.switchSource(to: device) }
    }
}

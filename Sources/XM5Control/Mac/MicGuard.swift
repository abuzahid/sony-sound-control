import CoreAudio
import Foundation
import Observation

/// Chooses the microphone Mic Guard should switch to. Pure so the rules can be tested.
struct InputDevice: Equatable, Sendable {
    var id: AudioObjectID
    var name: String
    var transport: UInt32

    var isHeadset: Bool { transport == kAudioDeviceTransportTypeBluetooth && SonyFamily.isSupported(name: name) }

    /// Only the built-in mic counts: picking an arbitrary device (a phone, a virtual cable) would surprise people.
    static func replacement(for current: InputDevice?, among all: [InputDevice]) -> InputDevice? {
        guard let current, current.isHeadset else { return nil }
        return all.first { $0.transport == kAudioDeviceTransportTypeBuiltIn }
    }
}

/// Keeps the Mac's own microphone as the input. When any app records from a Bluetooth headset's microphone,
/// macOS switches the whole headset to call mode and music quality collapses.
@MainActor
@Observable
final class MicGuard {
    private(set) var isOn = UserDefaults.standard.object(forKey: "micGuard") as? Bool ?? true
    private(set) var input: InputDevice?
    private(set) var headsetMicInUse = false
    private(set) var headsetMicApp: String?

    var callModeReason: String { "\(headsetMicApp ?? "An app") is using the headphone mic, so sound quality is reduced." }

    @ObservationIgnored private var timer: Timer?

    func start() {
        for selector in [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] {
            var address = AudioHardware.address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func setOn(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: "micGuard")
        refresh()
    }

    func refresh() {
        let devices = Self.inputDevices()
        var current = devices.first { $0.id == AudioHardware.read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0)) }
        if isOn, let better = InputDevice.replacement(for: current, among: devices), Self.setDefaultInput(better.id) {
            current = better
        }
        if input != current { input = current }
        let busy = devices.contains { $0.isHeadset && AudioHardware.isRunning($0.id) }
        if headsetMicInUse != busy { headsetMicInUse = busy }
        let app = busy ? AudioHardware.appUsingHeadsetMic() : nil
        if headsetMicApp != app { headsetMicApp = app }
    }

    /// Frees the headphone mic once, without turning Mic Guard on. Apps that picked it themselves keep it.
    func useMacMic() {
        if let builtIn = Self.inputDevices().first(where: { $0.transport == kAudioDeviceTransportTypeBuiltIn }) { _ = Self.setDefaultInput(builtIn.id) }
        refresh()
    }

    // MARK: CoreAudio

    private static func inputDevices() -> [InputDevice] {
        return AudioHardware.devices().compactMap { id in
            var streams = AudioHardware.address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput), bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0 else { return nil }
            return InputDevice(id: id, name: AudioHardware.name(id), transport: AudioHardware.read(id, kAudioDevicePropertyTransportType, UInt32(0)))
        }
    }

    private static func setDefaultInput(_ id: AudioObjectID) -> Bool {
        var address = AudioHardware.address(kAudioHardwarePropertyDefaultInputDevice), value = id
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value) == noErr
    }
}

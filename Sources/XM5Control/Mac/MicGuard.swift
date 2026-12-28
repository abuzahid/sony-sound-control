import CoreAudio
import Foundation
import IOKit
import Observation

/// Which microphone the Mac should offer to apps.
enum MicChoice: String, CaseIterable, Codable, Sendable {
    case automatic, mac, headphones, system

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .mac: "Mac's mic"
        case .headphones: "Headphone mic"
        case .system: "Let macOS choose"
        }
    }

    var detail: String {
        switch self {
        case .automatic: "Uses the Mac's mic for better sound, and the headphone mic when the Mac's lid is closed."
        case .mac: "Keeps the headphones at full quality during calls."
        case .headphones: "Best when you are away from the Mac. Sound quality is lower while an app uses it."
        case .system: "macOS usually picks the headphone mic each time they connect."
        }
    }
}

/// Chooses the microphone to switch to. Pure so the rules can be tested.
struct InputDevice: Equatable, Sendable {
    var id: AudioObjectID
    var name: String
    var transport: UInt32

    var isHeadset: Bool { transport == kAudioDeviceTransportTypeBluetooth && SonyFamily.isSupported(name: name) }
    var isBuiltIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }

    /// Only ever swaps the built-in and headphone mics. Another mic (USB, a phone) was picked on purpose, so it stays,
    /// unless the person has just made a choice in the app.
    static func replacement(for current: InputDevice?, among all: [InputDevice], choice: MicChoice, lidClosed: Bool, justChosen: Bool = false) -> InputDevice? {
        let builtIn = all.first(where: \.isBuiltIn), headset = all.first(where: \.isHeadset)
        let wanted: InputDevice? = switch choice {
        case .system: nil
        case .mac: builtIn
        case .headphones: headset
        case .automatic: lidClosed ? headset ?? builtIn : builtIn
        }
        guard let wanted, wanted != current else { return nil }
        guard justChosen || current == nil || current!.isBuiltIn || current!.isHeadset else { return nil }
        return wanted
    }
}

/// Keeps the chosen microphone as the input. When any app records from a Bluetooth headset's microphone,
/// macOS switches the whole headset to call mode and music quality collapses.
@MainActor
@Observable
final class MicGuard {
    /// Older versions stored an on/off switch, where off meant leaving the choice to macOS.
    private(set) var choice: MicChoice
    private static let stored = UserDefaults.standard.string(forKey: "micChoice").flatMap(MicChoice.init)
        ?? (UserDefaults.standard.object(forKey: "micGuard") as? Bool == false ? .system : .automatic)
    private(set) var hasHeadsetMic = true
    private(set) var input: InputDevice?
    private(set) var headsetMicInUse = false
    private(set) var headsetMicApp: String?

    var callModeReason: String { "\(headsetMicApp ?? "An app") is using the headphone mic, so sound quality is reduced." }

    @ObservationIgnored private var timer: Timer?

    init(demo: MicChoice? = nil) { choice = demo ?? Self.stored }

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

    /// True for the choices that keep the headphones out of call mode while the Mac is open.
    var protectsQuality: Bool { choice == .automatic || choice == .mac }

    func choose(_ new: MicChoice) {
        choice = new
        UserDefaults.standard.set(new.rawValue, forKey: "micChoice")
        refresh(justChosen: true)
    }

    func refresh(justChosen: Bool = false) {
        let devices = Self.inputDevices()
        var current = devices.first { $0.id == AudioHardware.read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0)) }
        if let better = InputDevice.replacement(for: current, among: devices, choice: choice, lidClosed: Self.isLidClosed(), justChosen: justChosen),
           Self.setDefaultInput(better.id) {
            current = better
        }
        let found = devices.contains(where: \.isHeadset)
        if hasHeadsetMic != found { hasHeadsetMic = found }
        if input != current { input = current }
        let busy = devices.contains { $0.isHeadset && AudioHardware.isRunning($0.id) }
        if headsetMicInUse != busy { headsetMicInUse = busy }
        let app = busy ? AudioHardware.appUsingHeadsetMic() : nil
        if headsetMicApp != app { headsetMicApp = app }
    }

    /// The built-in mic is muffled and switched off when a MacBook is closed. Macs without a lid report nothing.
    private static func isLidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool ?? false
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

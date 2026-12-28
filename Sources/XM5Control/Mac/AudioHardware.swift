import CoreAudio
import Foundation

/// The few CoreAudio reads the app needs.
enum AudioHardware {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func read<T>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ fallback: T) -> T {
        var address = address(selector), value = fallback, size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0) }
        return status == noErr ? value : fallback
    }

    static func name(_ id: AudioObjectID) -> String { string(id, kAudioObjectPropertyName) }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
        var address = address(selector), size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }

    static func devices() -> [AudioObjectID] { objects(kAudioHardwarePropertyDevices) }

    private static func objects(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var list = address(selector), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func isRunning(_ id: AudioObjectID) -> Bool { read(id, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) != 0 }

    /// The apps playing sound while the headset is the Mac's output. Alert sounds do not count.
    static func appsPlayingToHeadset() -> Set<AudioObjectID> {
        let output = read(system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
        guard SonyFamily.isSupported(name: name(output)) else { return [] }
        return Set(objects(kAudioHardwarePropertyProcessObjectList).filter { process in
            read(process, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0
                && string(process, kAudioProcessPropertyBundleID) != "systemsoundserverd"
        })
    }

    /// True while any Mac app plays to, or records from, the headset.
    static func headsetInUse() -> Bool { devices().contains { isRunning($0) && SonyFamily.isSupported(name: name($0)) } }
}

import AppKit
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

    private static func objects(_ selector: AudioObjectPropertySelector, of owner: AudioObjectID = system, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var list = address(selector, scope), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(owner, &list, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(owner, &list, 0, nil, &size, &ids) == noErr else { return [] }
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

    /// True while one app both records and plays, which is what a call does. Music and dictation do only one.
    static func isMacInCall() -> Bool {
        objects(kAudioHardwarePropertyProcessObjectList).contains {
            read($0, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0 && read($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0
        }
    }

    /// The headset's microphone is its own device, separate from its speaker.
    static func isHeadsetMicRunning() -> Bool {
        devices().contains { id in
            var streams = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput), bytes: UInt32 = 0
            return SonyFamily.isSupported(name: name(id)) && AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr && bytes > 0 && isRunning(id)
        }
    }

    /// The name of an app recording from the headset, which is what puts it in call mode.
    static func appUsingHeadsetMic() -> String? {
        for process in objects(kAudioHardwarePropertyProcessObjectList) where read(process, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0 {
            guard objects(kAudioProcessPropertyDevices, of: process, scope: kAudioObjectPropertyScopeInput).contains(where: { SonyFamily.isSupported(name: name($0)) }) else { continue }
            if string(process, kAudioProcessPropertyBundleID).hasPrefix("com.apple.Sound-Settings") { return "System Settings" }
            guard let app = NSRunningApplication(processIdentifier: read(process, kAudioProcessPropertyPID, pid_t(0)))?.localizedName else { continue }
            return app.components(separatedBy: " Helper")[0]
        }
        return nil
    }

    /// True while any Mac app plays to, or records from, the headset.
    static func headsetInUse() -> Bool { devices().contains { isRunning($0) && SonyFamily.isSupported(name: name($0)) } }
}

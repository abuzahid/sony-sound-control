import Foundation
import Observation
import ServiceManagement

struct SavedCurve: Codable, Equatable, Hashable, Identifiable, Sendable {
    var name: String
    var clearBass: Int?
    var bands: [Int]
    var id: String { name }
}

/// What Best Sound changes, so one click can put it back.
struct SoundSnapshot: Equatable, Sendable {
    var noise: NoiseControl?
    var dsee: Bool?
    var priority: ConnectionPriority?
    var mic: MicChoice

    /// Only the differences are written; an unneeded priority write would restart the Bluetooth link.
    static func bestSoundChanges(from state: HeadsetState) -> [HeadsetChange] {
        var changes: [HeadsetChange] = []
        if var noise = state.noise, noise.mode != .noiseCancelling, state.noiseModes.contains(.noiseCancelling) { noise.mode = .noiseCancelling; changes.append(.noise(noise)) }
        if state.dsee == false { changes.append(.dsee(true)) }
        if state.priority == .stableConnection { changes.append(.priority(.soundQuality)) }
        return changes
    }

    func restoreChanges(from state: HeadsetState) -> [HeadsetChange] {
        var changes: [HeadsetChange] = []
        if let noise, noise != state.noise { changes.append(.noise(noise)) }
        if let dsee, dsee != state.dsee { changes.append(.dsee(dsee)) }
        if let priority, priority != state.priority { changes.append(.priority(priority)) }
        return changes
    }
}

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    let headset = HeadsetController()
    let mic: MicGuard
    let idle: IdlePowerOff
    let handoff: SourceHandoff
    let calls: CallPause
    let battery: BatteryAlert
    let scenes: Scenes
    let keys: HotKeys
    let volume: VolumeGuard
    let listening: ListeningLog
    private(set) var beforeBestSound: SoundSnapshot?
    private(set) var curves: [SavedCurve]
    private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled

    /// `isDemo` keeps the person's own scenes and shortcuts out of design snapshots.
    init(isDemo: Bool = false) {
        mic = MicGuard(demo: isDemo ? .automatic : nil)
        idle = IdlePowerOff(headset: headset)
        handoff = SourceHandoff(headset: headset)
        calls = CallPause(headset: headset)
        battery = BatteryAlert(headset: headset)
        scenes = Scenes(headset: headset, mic: mic, stores: !isDemo)
        keys = HotKeys(stores: !isDemo)
        volume = VolumeGuard(headset: headset)
        listening = ListeningLog(headset: headset, stores: !isDemo)
        curves = UserDefaults.standard.data(forKey: "curves").flatMap { try? JSONDecoder().decode([SavedCurve].self, from: $0) } ?? []
    }

    func start() {
        headset.start()
        mic.start()
        idle.start()
        handoff.onPause = { [calls] in calls.switchPaused(apps: $0) }
        handoff.start()
        calls.start()
        battery.start()
        scenes.start()
        volume.start()
        listening.start()
        keys.perform = { [weak self] in self?.run($0) }
        keys.start()
    }

    /// A keyboard shortcut was pressed.
    private func run(_ action: String) {
        guard headset.isConnected else { return }
        let state = headset.shown
        switch action {
        case HotKeys.noise:
            guard var noise = state.noise else { return }
            let next: NoiseMode = noise.mode == .ambient ? .noiseCancelling : .ambient
            noise.mode = state.noiseModes.contains(next) ? next : .off
            headset.perform(.noise(noise))
        case HotKeys.source:
            if state.canSwitchSource, let other = state.devices.first(where: { $0 != state.source }) { handoff.choose(other) }
        default:
            if let scene = scenes.list.first(where: { HotKeys.scene($0.id) == action }) { scenes.apply(scene) }
        }
    }

    /// Shortcuts and links can start the app, so give the headphones time to connect.
    func waitUntilConnected() async -> Bool {
        let end = Date().addingTimeInterval(15)
        while !headset.isConnected, Date() < end { try? await Task.sleep(for: .milliseconds(200)) }
        return headset.isConnected
    }

    /// Returns false when the headphones are away or the command does not fit them.
    @discardableResult
    func run(_ command: LinkCommand) async -> Bool {
        guard await waitUntilConnected() else { return false }
        switch command {
        case .scene(let name):
            guard let scene = scenes.list.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
                headset.show("There is no scene called \(name).")
                return false
            }
            scenes.apply(scene)
        case .noise(let mode):
            guard var noise = headset.shown.noise, headset.shown.noiseModes.contains(mode) else { return false }
            noise.mode = mode
            headset.perform(.noise(noise))
        case .switchSource:
            guard headset.shown.canSwitchSource else { return false }
            run(HotKeys.source)
        case .undoScene: scenes.undo()
        }
        await headset.settle()
        return true
    }

    func deleteScene(_ scene: SoundScene) {
        keys.set(nil, for: HotKeys.scene(scene.id))
        scenes.delete(scene)
    }

    var hasBestSound: Bool {
        headset.isConnected && SoundSnapshot.bestSoundChanges(from: headset.shown).isEmpty && mic.protectsQuality
    }

    func applyBestSound() {
        let state = headset.shown
        beforeBestSound = SoundSnapshot(noise: state.noise, dsee: state.dsee, priority: state.priority, mic: mic.choice)
        SoundSnapshot.bestSoundChanges(from: state).forEach(headset.perform)
        if !mic.protectsQuality { mic.choose(.automatic) }
    }

    func undoBestSound() {
        guard let snapshot = beforeBestSound else { return }
        snapshot.restoreChanges(from: headset.shown).forEach(headset.perform)
        mic.choose(snapshot.mic)
        beforeBestSound = nil
    }

    // MARK: Equalizer

    /// Editing a fixed Sony preset moves the edited curve to Manual, as Sony's own app does.
    func edit(_ change: (inout Equalizer) -> Void) {
        guard var eq = headset.shown.equalizer else { return }
        let before = eq
        change(&eq)
        guard eq != before else { return }
        if !Equalizer.isEditable(eq.preset) { eq.preset = Equalizer.manualPreset }
        headset.perform(.equalizer(eq))
    }

    /// Curves only fit headphones with the same number of bands.
    var usableCurves: [SavedCurve] { curves.filter { $0.bands.count == headset.shown.equalizer?.bands.count } }

    func saveCurve(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let eq = headset.shown.equalizer else { return }
        curves.removeAll { $0.name == name }
        curves.append(SavedCurve(name: name, clearBass: eq.clearBass, bands: eq.bands))
        storeCurves()
    }

    func apply(_ curve: SavedCurve) {
        headset.perform(.equalizer(Equalizer(preset: Equalizer.manualPreset, clearBass: curve.clearBass, bands: curve.bands)))
    }

    func delete(_ curve: SavedCurve) {
        curves.removeAll { $0 == curve }
        storeCurves()
    }

    private func storeCurves() {
        UserDefaults.standard.set(try? JSONEncoder().encode(curves), forKey: "curves")
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            headset.show("Open at login could not be changed. \(error.localizedDescription)")
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

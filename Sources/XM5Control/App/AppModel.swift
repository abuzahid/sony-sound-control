import Foundation
import Observation
import ServiceManagement

struct SavedCurve: Codable, Equatable, Identifiable, Sendable {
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
    let mic = MicGuard()
    let idle: IdlePowerOff
    let handoff: SourceHandoff
    private(set) var beforeBestSound: SoundSnapshot?
    private(set) var curves: [SavedCurve]
    private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled

    init() {
        idle = IdlePowerOff(headset: headset)
        handoff = SourceHandoff(headset: headset)
        curves = UserDefaults.standard.data(forKey: "curves").flatMap { try? JSONDecoder().decode([SavedCurve].self, from: $0) } ?? []
    }

    func start() {
        headset.start()
        mic.start()
        idle.start()
        handoff.start()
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

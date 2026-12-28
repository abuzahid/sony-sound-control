import AppKit
import Observation

/// Keeps the scenes, applies them, and starts the automatic ones.
@MainActor
@Observable
final class Scenes {
    private struct Session {
        var scene: SoundScene
        var before: HeadsetState
        var mic: MicChoice
        var isAutomatic: Bool
    }

    private(set) var list: [SoundScene] = []
    private var session: Session?

    @ObservationIgnored private let headset: HeadsetController
    @ObservationIgnored private let mic: MicGuard
    @ObservationIgnored private let stores: Bool
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var triggers = SceneTriggers()
    @ObservationIgnored private var call = CallDebounce()
    @ObservationIgnored private var automatic: UUID?
    @ObservationIgnored private var lastCheck = Date()
    @ObservationIgnored private var isNew = false

    init(headset: HeadsetController, mic: MicGuard, stores: Bool = true) {
        self.headset = headset
        self.mic = mic
        self.stores = stores
        let data = stores ? UserDefaults.standard.data(forKey: "scenes") : nil
        list = data.flatMap { try? JSONDecoder().decode([SoundScene].self, from: $0) } ?? SoundScene.starters(equalizer: nil)
        isNew = data == nil
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    // MARK: Applying

    /// The scene last applied, while its settings still hold.
    var active: SoundScene? {
        guard let session, headset.isConnected, session.scene.isActive(headset.shown, mic: mic.choice) else { return nil }
        return session.scene
    }
    var canUndo: Bool { session != nil && headset.isConnected }

    func apply(_ scene: SoundScene) { apply(scene, automatic: false) }

    private func apply(_ scene: SoundScene, automatic: Bool) {
        guard headset.isConnected else { return }
        session = Session(scene: scene, before: headset.shown, mic: mic.choice, isAutomatic: automatic)
        scene.changes(from: headset.shown).forEach(headset.perform)
        if let choice = scene.mic, choice != mic.choice { mic.choose(choice) }
        if automatic { headset.show("\(scene.name) scene is on.") }
    }

    func undo() {
        guard let session, headset.isConnected else { return }
        session.scene.restore(session.before, from: headset.shown).forEach(headset.perform)
        if session.scene.mic == mic.choice, session.mic != mic.choice { mic.choose(session.mic) }
        self.session = nil
    }

    // MARK: Editing

    func save(_ scene: SoundScene) {
        if let i = list.firstIndex(where: { $0.id == scene.id }) { list[i] = scene } else { list.append(scene) }
        store()
    }

    func delete(_ scene: SoundScene) {
        list.removeAll { $0.id == scene.id }
        store()
    }

    private func store() {
        isNew = false
        if stores { UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "scenes") }
    }

    // MARK: Starting by themselves

    private func tick() {
        let now = Date(), last = lastCheck
        lastCheck = now
        guard headset.isConnected else { return }
        if isNew { list = SoundScene.starters(equalizer: headset.state.equalizer); store() }

        let onCall = call.update(AudioHardware.isMacInCall(), at: ProcessInfo.processInfo.systemUptime)
        let open = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let running = list.filter { scene in
            switch scene.start {
            case .app(let bundle, _): open.contains(bundle)
            case .macCall: onCall
            default: false
            }
        }
        let wanted = triggers.update(running: running.map(\.id))
        if wanted != automatic {
            if let session, session.isAutomatic, session.scene.id == automatic { undo() }
            automatic = wanted
            if let scene = list.first(where: { $0.id == wanted }) { apply(scene, automatic: true) }
        }
        if let scene = list.first(where: { $0.start.isDue(after: last, now: now) }) {
            apply(scene, automatic: false)
            headset.show("\(scene.name) scene is on.")
        }
    }
}

import AppIntents

/// Actions for the Shortcuts app and Siri.
struct SceneEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Scene"
    static let defaultQuery = SceneQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct SceneQuery: EntityQuery {
    @MainActor private var all: [SceneEntity] { AppModel.shared.scenes.list.map { SceneEntity(id: $0.id, name: $0.name) } }
    func entities(for identifiers: [UUID]) async throws -> [SceneEntity] { await all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [SceneEntity] { await all }
}

enum NoiseChoice: String, AppEnum {
    case cancelling, ambient, off
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Noise control"
    static let caseDisplayRepresentations: [NoiseChoice: DisplayRepresentation] = [.cancelling: "Noise cancelling", .ambient: "Ambient Sound", .off: "Off"]
    var mode: NoiseMode { self == .cancelling ? .noiseCancelling : self == .ambient ? .ambient : .off }
}

struct NotConnected: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { "Your headphones are not connected to this Mac." }
}

struct ApplySceneIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Headphone Scene"
    @Parameter(title: "Scene") var scene: SceneEntity
    @MainActor func perform() async throws -> some IntentResult {
        guard await AppModel.shared.run(.scene(scene.name)) else { throw NotConnected() }
        return .result()
    }
}

struct SetNoiseIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Headphone Noise Control"
    @Parameter(title: "Mode") var mode: NoiseChoice
    @MainActor func perform() async throws -> some IntentResult {
        guard await AppModel.shared.run(.noise(mode.mode)) else { throw NotConnected() }
        return .result()
    }
}

struct SwitchSourceIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Headphones Between Devices"
    @MainActor func perform() async throws -> some IntentResult {
        guard await AppModel.shared.run(.switchSource) else { throw NotConnected() }
        return .result()
    }
}

struct BatteryIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Headphone Battery"
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard await AppModel.shared.waitUntilConnected(), let level = AppModel.shared.headset.state.battery else { throw NotConnected() }
        return .result(value: level, dialog: "Your headphones are at \(level)%.")
    }
}

struct HeadphoneShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ApplySceneIntent(), phrases: ["Apply a scene in \(.applicationName)"], shortTitle: "Apply Scene", systemImageName: "square.stack")
        AppShortcut(intent: SetNoiseIntent(), phrases: ["Set noise control in \(.applicationName)"], shortTitle: "Noise Control", systemImageName: "ear")
        AppShortcut(intent: SwitchSourceIntent(), phrases: ["Switch devices in \(.applicationName)"], shortTitle: "Switch Device", systemImageName: "laptopcomputer.and.iphone")
        AppShortcut(intent: BatteryIntent(), phrases: ["Headphone battery in \(.applicationName)"], shortTitle: "Battery", systemImageName: "battery.75percent")
    }
}

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ScenesPage: View {
    let model: AppModel
    @State private var editing: SoundScene?

    var body: some View {
        let scenes = model.scenes, active = scenes.active
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                SectionTitle(text: "Scenes")
                Spacer()
                if scenes.canUndo { Button("Undo") { scenes.undo() } }
                Button("Add scene") { editing = SoundScene(name: "") }
            }
            Text("A scene changes several settings at once. Anything it doesn't mention stays as it is.").foregroundStyle(.secondary)
            if scenes.list.isEmpty { Text("No scenes yet. Add one to get started.").foregroundStyle(.secondary) }
            VStack(spacing: 0) {
                ForEach(scenes.list) { scene in
                    row(scene, isActive: active?.id == scene.id)
                    if scene.id != scenes.list.last?.id { Divider() }
                }
            }
        }
        .sheet(item: $editing) { SceneEditor(model: model, scene: $0) }
    }

    private func row(_ scene: SoundScene, isActive: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(scene.name).fontWeight(.medium)
                    if let combo = model.keys.combos[HotKeys.scene(scene.id)] { Text(combo.title).font(.callout).foregroundStyle(.secondary) }
                }
                Text(scene.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if scene.start != .manual { Text(scene.start.title).font(.callout).foregroundStyle(Color.petrol) }
            }
            Spacer(minLength: 12)
            Button("Edit") { editing = scene }.buttonStyle(.link)
            if isActive {
                Label("On", systemImage: "checkmark.circle.fill").foregroundStyle(Color.petrol).frame(width: 58)
            } else {
                Button("Apply") { model.scenes.apply(scene) }.disabled(!model.headset.isConnected).frame(width: 58)
            }
        }
        .padding(.vertical, 12)
    }
}

struct SceneEditor: View {
    let model: AppModel
    @State var scene: SoundScene
    @Environment(\.dismiss) private var dismiss

    private enum StartKind: String, CaseIterable {
        case manual = "When I choose it", call = "During calls on this Mac", app = "When an app is open", time = "At a set time"
    }

    var body: some View {
        let state = model.headset.shown, exists = model.scenes.list.contains { $0.id == scene.id }
        VStack(alignment: .leading, spacing: 14) {
            TextField("Scene name", text: $scene.name).font(.title3)
            Divider()
            row("Noise control") {
                Picker("Noise control", selection: $scene.noise) {
                    Text("Don't change").tag(NoiseMode?.none)
                    ForEach(state.noiseModes, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
            }
            if scene.noise == .ambient {
                row("Outside sound") {
                    HStack {
                        Slider(value: Binding(get: { Double(scene.ambientLevel) }, set: { scene.ambientLevel = Int($0.rounded()) }), in: 1...20)
                        Text("\(scene.ambientLevel)").monospacedDigit().frame(width: 24, alignment: .trailing)
                    }
                }
                row("Focus on voices") { Toggle("Focus on voices", isOn: $scene.voiceFocus) }
            }
            row("Equalizer") {
                Picker("Equalizer", selection: $scene.equalizer) {
                    Text("Don't change").tag(SceneEqualizer?.none)
                    ForEach(equalizers(state), id: \.self) { Text($0.title).tag(Optional($0)) }
                }
            }
            row(state.dseeName) { onOff(state.dseeName, $scene.dsee) }
            row("Speak-to-Chat") { onOff("Speak-to-Chat", $scene.speakToChat) }
            row("Microphone") {
                Picker("Microphone", selection: $scene.mic) {
                    Text("Don't change").tag(MicChoice?.none)
                    ForEach(MicChoice.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
            }
            Divider()
            row("Start") {
                Picker("Start", selection: Binding(get: { kind }, set: choose)) { ForEach(StartKind.allCases, id: \.self) { Text($0.rawValue) } }
            }
            startDetail
            if exists { row("Keyboard shortcut") { ShortcutField(keys: model.keys, action: HotKeys.scene(scene.id)) } }
            HStack {
                if exists {
                    Button("Delete scene", role: .destructive) {
                        model.deleteScene(scene)
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction).disabled(trimmed.isEmpty)
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(width: 460)
        .tint(.petrol)
    }

    private var trimmed: String { scene.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        scene.name = trimmed
        model.scenes.save(scene)
        dismiss()
    }

    @ViewBuilder private var startDetail: some View {
        switch scene.start {
        case .manual: EmptyView()
        case .macCall: note("Starts when an app here uses a microphone and plays sound, such as Google Meet in a browser. Your earlier settings return when the call ends.")
        case .app(_, let name):
            row("App") { Button(name) { pickApp() } }
            note("Your earlier settings return when you quit the app.")
        case .time(let minute, let weekdays):
            row("Time") {
                DatePicker("Time", selection: Binding(get: {
                    Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
                }, set: {
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                    scene.start = .time(minute: (parts.hour ?? 0) * 60 + (parts.minute ?? 0), weekdaysOnly: weekdays)
                }), displayedComponents: .hourAndMinute)
            }
            row("Weekdays only") { Toggle("Weekdays only", isOn: Binding(get: { weekdays }, set: { scene.start = .time(minute: minute, weekdaysOnly: $0) })) }
            note("The headphones must be connected at that time.")
        }
    }

    private var kind: StartKind {
        switch scene.start {
        case .manual: .manual
        case .macCall: .call
        case .app: .app
        case .time: .time
        }
    }

    private func choose(_ kind: StartKind) {
        switch kind {
        case .manual: scene.start = .manual
        case .call: scene.start = .macCall
        case .app: pickApp()
        case .time: scene.start = .time(minute: 9 * 60, weekdaysOnly: true)
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url)?.bundleIdentifier else { return }
        scene.start = .app(bundle: bundle, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
    }

    /// The scene's own choice is always listed, even if that curve was deleted or these headphones lack the preset.
    private func equalizers(_ state: HeadsetState) -> [SceneEqualizer] {
        let known = state.presets.filter { !Equalizer.isEditable($0) }.map(SceneEqualizer.preset) + model.usableCurves.map(SceneEqualizer.curve)
        guard let own = scene.equalizer, !known.contains(own) else { return known }
        return known + [own]
    }

    private func onOff(_ title: String, _ value: Binding<Bool?>) -> some View {
        Picker(title, selection: value) {
            Text("Don't change").tag(Bool?.none)
            Text("On").tag(Optional(true))
            Text("Off").tag(Optional(false))
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 16)
            control().labelsHidden().frame(maxWidth: 240, alignment: .trailing)
        }
    }
}

/// For the menu bar panel.
struct SceneMenu: View {
    let scenes: Scenes

    var body: some View {
        Menu(scenes.active?.name ?? "Choose") {
            ForEach(scenes.list) { scene in Button(scene.name) { scenes.apply(scene) } }
            if scenes.canUndo { Divider(); Button("Undo") { scenes.undo() } }
        }
    }
}

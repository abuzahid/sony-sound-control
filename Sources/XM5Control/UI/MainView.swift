import AppKit
import SwiftUI

struct MainView: View {
    let model: AppModel
    @State var page: Page = .sound

    enum Page: String, CaseIterable {
        case sound = "Sound", scenes = "Scenes", headset = "Headset", devices = "Devices"
        var symbol: String {
            switch self {
            case .sound: "slider.vertical.3"
            case .scenes: "square.stack"
            case .headset: "headphones"
            case .devices: "laptopcomputer.and.iphone"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Rail(model: model, page: $page).frame(width: 224)
            Color.hairline.frame(width: 1)
            Group {
                if model.headset.isConnected || page == .devices || page == .scenes {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 30) {
                            switch page {
                            case .sound: SoundPage(model: model)
                            case .scenes: ScenesPage(model: model)
                            case .headset: HeadsetPage(model: model)
                            case .devices: DevicesPage(model: model)
                            }
                        }
                        .padding(EdgeInsets(top: 38, leading: 32, bottom: 32, trailing: 32))
                        .frame(maxWidth: 720, alignment: .leading)
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    ConnectionHelp(headset: model.headset)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(alignment: .bottom) { MessageBar(headset: model.headset) }
        }
        .ignoresSafeArea()
        .tint(.petrol)
    }
}

private struct Rail: View {
    let model: AppModel
    @Binding var page: MainView.Page

    var body: some View {
        let state = model.headset.shown
        VStack(alignment: .leading, spacing: 0) {
            Text(SonyFamily.shortName(state.model)).font(.system(size: 40, weight: .bold).width(.expanded)).padding(.top, 48)
            Text(statusText).foregroundStyle(.secondary).padding(.bottom, 22)
            if model.headset.isConnected {
                VStack(alignment: .leading, spacing: 9) {
                    if let battery = state.battery {
                        fact(state.isCharging ? "battery.100percent.bolt" : batterySymbol(battery),
                             state.isCharging ? "\(battery)%, charging" : "\(battery)% battery")
                    }
                    if let codec = state.codecName { fact("dot.radiowaves.right", "\(codec) audio") }
                    if FirmwareCheck(state.firmware, model: state.model) == .older {
                        fact("arrow.down.circle", "Firmware update available").foregroundStyle(.orange)
                    }
                    if model.mic.headsetMicInUse {
                        fact("exclamationmark.triangle.fill", "Call mode, lower quality").foregroundStyle(.orange)
                        Text(model.mic.callModeReason).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if model.mic.input?.isHeadset == true { Button("Use the Mac's mic") { model.mic.choose(.mac) } }
                    } else if let input = model.mic.input {
                        fact("mic", input.name)
                    }
                }
                .padding(.bottom, 26)
            }
            ForEach(MainView.Page.allCases, id: \.self) { item in
                Button { page = item } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.symbol).frame(width: 22)
                        Text(item.rawValue)
                    }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 9).padding(.vertical, 7)
                        .background(page == item ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, -9)
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            Spacer()
            if model.headset.isConnected { BestSoundButton(model: model) }
        }
        .padding(.horizontal, 22).padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(.regularMaterial)
    }

    private var statusText: String {
        switch model.headset.phase {
        case .connected: "Connected"
        case .connecting: "Connecting…"
        case .starting: "Starting…"
        default: "Not connected"
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 22)
            Text(text).lineLimit(1).truncationMode(.tail)
        }
        .font(.callout)
    }

    private func batterySymbol(_ level: Int) -> String {
        level > 87 ? "battery.100percent" : level > 62 ? "battery.75percent" : level > 37 ? "battery.50percent" : level > 12 ? "battery.25percent" : "battery.0percent"
    }
}

struct BestSoundButton: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if model.hasBestSound {
                Label("Best sound is on", systemImage: "checkmark.circle.fill").foregroundStyle(Color.petrol)
                if model.beforeBestSound != nil {
                    Button("Undo") { model.undoBestSound() }.buttonStyle(.link)
                }
            } else {
                Button { model.applyBestSound() } label: { Text("Use best sound").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Text("Noise cancelling, \(model.headset.shown.dsee == nil ? "" : "\(model.headset.shown.dseeName), ")and the Mac's own mic.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SoundPage: View {
    let model: AppModel
    @State private var naming = false
    @State private var name = ""
    @State private var askPriority = false
    @State private var finding = false

    var body: some View {
        let headset = model.headset, state = headset.shown
        if state.noise != nil {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(text: "Noise")
                NoisePicker(headset: headset)
            }
        }
        if let volume = state.volume {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(text: "Volume")
                HStack(spacing: 12) {
                    Text(state.canSwitchSource ? state.source?.name ?? "Headphones" : "Headphones").lineLimit(1)
                    Slider(value: Binding(get: { Double(volume) }, set: { value in
                        if Int(value.rounded()) != volume { headset.perform(.volume(Int(value.rounded()))) }
                    }), in: 0...30).accessibilityLabel("Headphone volume")
                    Text("\(volume)").monospacedDigit().frame(width: 28, alignment: .trailing)
                }
                ToggleRow(title: "Limit the volume", detail: "Turns the headphones down when they go over your limit, from either device.", isOn: model.volume.hasLimit) { model.volume.setHasLimit($0) }
                if model.volume.hasLimit {
                    HStack(spacing: 12) {
                        Text("Highest volume")
                        Slider(value: Binding(get: { Double(model.volume.limit) }, set: { model.volume.setLimit(Int($0.rounded())) }), in: 5...30).accessibilityLabel("Highest volume")
                        Text("\(model.volume.limit)").monospacedDigit().frame(width: 28, alignment: .trailing)
                    }
                }
                ToggleRow(title: "Restore the volume after call mode", detail: "The headphones keep a separate volume while their mic is in use.", isOn: model.volume.restores) { model.volume.setRestores($0) }
            }
        }
        if let eq = state.equalizer {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SectionTitle(text: "Equalizer")
                    Spacer()
                    EqualizerMenu(model: model).fixedSize()
                    Button("Find my sound…") { finding = true }.sheet(isPresented: $finding) { FinderSheet(model: model) }
                    Button("Save curve…") { name = ""; naming = true }
                        .popover(isPresented: $naming, arrowEdge: .bottom) { nameForm }
                }
                if !state.equalizerAvailable {
                    Text("The headphones have paused the equalizer. Another sound feature is using it.").foregroundStyle(.secondary)
                }
                EqualizerTrace(equalizer: eq, limit: state.bandLimit) { band, level in model.edit { $0.bands[band] = level } }.frame(height: 236)
                if let bass = eq.clearBass {
                    HStack(spacing: 12) {
                        Text("Clear Bass")
                        Slider(value: Binding(get: { Double(bass) }, set: { value in
                            model.edit { $0.clearBass = Int(value.rounded()) }
                        }), in: -10...10).accessibilityLabel("Clear Bass")
                        Text(signed(bass)).monospacedDigit().frame(width: 28, alignment: .trailing)
                    }
                }
            }
            .disabled(!state.equalizerAvailable)
        }
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: "Quality")
            if let on = state.dsee {
                ToggleRow(title: state.dseeName, detail: "Restores high-frequency detail lost in compressed audio. Uses more battery.", isOn: on) { headset.perform(.dsee($0)) }
            }
            SettingRow(title: "Microphone", detail: model.mic.choice.detail) { MicPicker(mic: model.mic).fixedSize() }
            if model.mic.choice == .headphones, model.headset.isConnected, !model.mic.hasHeadsetMic {
                Text("macOS does not see the headphone mic. Disconnect the headphones in the Bluetooth menu and connect them again.").font(.callout).foregroundStyle(.orange)
            }
            if let priority = state.priority {
                SettingRow(title: "Connection priority", detail: "Choose stability if the sound drops out.") {
                    Button(priority == .soundQuality ? "Switch to stability" : "Switch to sound quality") { askPriority = true }
                }
                .confirmationDialog("Change connection priority?", isPresented: $askPriority) {
                    Button("Change and reconnect") { headset.perform(.priority(priority == .soundQuality ? .stableConnection : .soundQuality)) }
                } message: { Text("Your sound will stop for a few seconds while the headphones reconnect.") }
            }
        }
    }

    private var nameForm: some View {
        HStack {
            TextField("Curve name", text: $name).frame(width: 180).onSubmit(save)
            Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(14)
    }

    private func save() {
        model.saveCurve(named: name)
        naming = false
    }
}

struct EqualizerMenu: View {
    let model: AppModel

    var body: some View {
        let state = model.headset.shown
        Menu(title) {
            Section("Sony presets") {
                ForEach(state.presets.filter { !Equalizer.isEditable($0) }, id: \.self, content: preset)
            }
            Section("Stored on the headphones") {
                ForEach(state.presets.filter(Equalizer.isEditable), id: \.self, content: preset)
            }
            if !model.usableCurves.isEmpty {
                Section("Saved on this Mac") {
                    ForEach(model.usableCurves) { curve in Button(curve.name) { model.apply(curve) } }
                }
                Menu("Delete saved curve") {
                    ForEach(model.usableCurves) { curve in Button(curve.name, role: .destructive) { model.delete(curve) } }
                }
            }
        }
    }

    private var title: String {
        guard let eq = model.headset.shown.equalizer else { return "Equalizer" }
        if eq.preset == Equalizer.manualPreset, let match = model.usableCurves.first(where: { $0.bands == eq.bands && $0.clearBass == eq.clearBass }) { return match.name }
        return Equalizer.name(of: eq.preset)
    }

    private func preset(_ id: UInt8) -> some View {
        Button(Equalizer.name(of: id)) { model.headset.perform(.preset(id)) }
    }
}

private struct HeadsetPage: View {
    let model: AppModel

    var body: some View {
        let headset = model.headset, state = headset.shown
        if let on = state.speakToChat {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Speak-to-Chat")
                ToggleRow(title: "Pause when I speak", detail: "Your own voice, including singing along, pauses the music and lets outside sound in.", isOn: on) { headset.perform(.speakToChat($0)) }
                if on, let sensitivity = state.chatSensitivity, let timeout = state.chatTimeout {
                    SettingRow(title: "Voice sensitivity") {
                        Picker("Voice sensitivity", selection: Binding(get: { sensitivity }, set: { headset.perform(.chatOptions($0, timeout)) })) {
                            ForEach(ChatSensitivity.allCases, id: \.self) { Text($0.title) }
                        }.fixedSize()
                    }
                    SettingRow(title: "Resume music after") {
                        Picker("Resume music after", selection: Binding(get: { timeout }, set: { headset.perform(.chatOptions(sensitivity, $0)) })) {
                            ForEach(ChatTimeout.allCases, id: \.self) { Text($0.title) }
                        }.fixedSize()
                    }
                }
            }
        }
        if let on = state.pauseWhenRemoved {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "When you take them off")
                ToggleRow(title: "Pause music", isOn: on) { headset.perform(.pauseWhenRemoved($0)) }
            }
        }
        if let button = state.noiseButton {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Noise button")
                SettingRow(title: "Each press steps through") {
                    Picker("Each press steps through", selection: Binding(get: { button }, set: { headset.perform(.noiseButton($0)) })) {
                        ForEach(NoiseButton.allCases, id: \.self) { Text($0.title) }
                    }.fixedSize()
                }
            }
        }
        if state.levelType != nil { ListeningSection(log: model.listening, level: state.soundLevel) }
        if let value = state.autoPowerOff {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(text: "Power")
                PowerOffRows(idle: model.idle, options: state.autoPowerOffOptions, headsetSetting: value)
            }
        }
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(text: "Keyboard shortcuts")
            SettingRow(title: "Noise cancelling or Ambient Sound", detail: "Shortcuts work from any app. Each scene can have its own, on the Scenes page.") { ShortcutField(keys: model.keys, action: HotKeys.noise) }
            SettingRow(title: "Switch the sound between devices") { ShortcutField(keys: model.keys, action: HotKeys.source) }
        }
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(text: "This app")
            ToggleRow(title: "Low battery alert", detail: "Sends a notification at 20% and at 10%.", isOn: model.battery.isOn) { model.battery.setOn($0) }
            if model.battery.isOn, model.battery.isBlocked {
                HStack(spacing: 10) {
                    Text("macOS is blocking notifications from XM5 Control.").font(.callout).foregroundStyle(.orange)
                    Button("Open Notification settings") { openSettings("com.apple.Notifications-Settings.extension") }.buttonStyle(.link)
                }
            }
            ToggleRow(title: "Open at login", isOn: model.opensAtLogin) { model.setOpensAtLogin($0) }
            if let firmware = state.firmware {
                let check = FirmwareCheck(firmware, model: state.model)
                SettingRow(title: "Headphone firmware", detail: check.detail) {
                    HStack(spacing: 10) {
                        Text(firmware).foregroundStyle(.secondary)
                        if check == .older { Link("Update steps", destination: FirmwareCheck.updatePage) }
                    }
                }
            }
        }
    }
}

private struct ListeningSection: View {
    let log: ListeningLog
    let level: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(text: "Listening level")
            ToggleRow(title: "Keep a daily average", detail: "Stored only on this Mac, for 30 days. The World Health Organization suggests at most 80 dB for 40 hours a week.", isOn: log.isOn) { log.setOn($0) }
            if log.isOn {
                SettingRow(title: "Now") { Text(level.map { $0 > 0 ? "\($0) dB" : "Very quiet" } ?? "Nothing playing").foregroundStyle(.secondary) }
                if log.days.isEmpty {
                    Text("Your daily averages appear here once you have listened for a while.").foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 7) { ForEach(log.week(), id: \.date) { row($0.date, $0.day) } }
                    Button("Clear history") { log.clear() }
                }
            }
        }
    }

    private func row(_ date: Date, _ day: ListeningDay) -> some View {
        HStack(spacing: 12) {
            Text(Calendar.current.isDateInToday(date) ? "Today" : date.formatted(.dateTime.weekday(.wide))).frame(width: 90, alignment: .leading)
            GeometryReader { proxy in
                // 40 to 100 dB covers everything from a whisper to a level that harms hearing within minutes.
                let share = day.average.map { min(1, max(0.02, Double($0 - 40) / 60)) } ?? 0
                Capsule().fill((day.average ?? 0) > 80 ? Color.orange : Color.petrol).frame(width: proxy.size.width * share)
            }
            .frame(height: 8)
            Text(day.average.map { "\($0) dB" } ?? "None").monospacedDigit().frame(width: 56, alignment: .trailing)
            Text(day.average == nil ? "" : Duration.seconds(day.seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))).foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

private struct PowerOffRows: View {
    let idle: IdlePowerOff
    let options: [AutoPowerOff]
    let headsetSetting: AutoPowerOff

    private enum Mode: Hashable { case headset(AutoPowerOff), silence }

    var body: some View {
        let mode: Mode = idle.isOn && idle.isAvailable ? .silence : .headset(headsetSetting)
        SettingRow(title: "Turn off automatically", detail: detail(mode)) {
            Picker("Turn off automatically", selection: Binding(get: { mode }, set: choose)) {
                ForEach(options.contains(headsetSetting) ? options : options + [headsetSetting], id: \.self) { Text($0.title).tag(Mode.headset($0)) }
                if idle.isAvailable { Text("After silence").tag(Mode.silence) }
            }.fixedSize()
        }
        if idle.isOn, idle.isAvailable {
            SettingRow(title: "Turn off after", detail: idle.status) {
                Picker("Turn off after", selection: Binding(get: { idle.minutes }, set: { idle.turnOn(minutes: $0) })) {
                    ForEach(IdlePowerOff.choices, id: \.self) { Text(IdlePowerOff.label($0)) }
                }.fixedSize()
            }
        }
    }

    private func choose(_ mode: Mode) {
        switch mode {
        case .silence: idle.turnOn(minutes: idle.minutes)
        case .headset(let setting): idle.turnOff(headsetSetting: setting)
        }
    }

    private func detail(_ mode: Mode) -> String {
        switch mode {
        case .headset(.whenTakenOff): "The headphones turn off about 15 minutes after you take them off."
        case .headset(.never): "The headphones stay on until you turn them off or the battery runs out."
        case .headset: "Uses the headphones' own timer."
        case .silence: "Turns off when nothing has played, even if you are wearing them. Works while this app is open, the Mac is awake and the headphones are connected to it."
        }
    }
}

private struct DevicesPage: View {
    let model: AppModel
    @State private var requested: Bool?

    var body: some View {
        let headset = model.headset, name = headset.shown.model ?? "your headphones"
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(text: "Two devices at once")
            if headset.isConnected, let on = headset.shown.multipoint {
                ToggleRow(title: "Connect to two devices", detail: "Stay connected to this Mac and your iPhone together. While this is off, the headphones hold one device at a time.", isOn: on) { requested = $0 }
                    .confirmationDialog(requested == true ? "Turn on two-device connection?" : "Turn off two-device connection?",
                                        isPresented: Binding(get: { requested != nil }, set: { if !$0 { requested = nil } })) {
                        Button(requested == true ? "Turn on and reconnect" : "Turn off and reconnect") {
                            if let requested { headset.setSetting(HeadsetState.multipointKey, requested) }
                        }
                    } message: { Text("Your sound will stop for a few seconds while the headphones reconnect.") }
            } else if headset.isConnected {
                Text("These headphones have no two-device setting that this app can change.").foregroundStyle(.secondary)
            } else {
                Text("Connect the headphones to this Mac to change this setting.").foregroundStyle(.secondary)
            }
            if headset.isConnected, headset.shown.canSwitchSource {
                ToggleRow(title: "Switch to whichever plays last", detail: "Sound started on this Mac takes over from the other device. If the other device starts playing, this Mac pauses. Notifications do not pause it.", isOn: model.handoff.isOn) { model.handoff.setOn($0) }
                ToggleRow(title: "Pause this Mac during phone calls", detail: "Pauses what is playing when you take a call on the other device, and resumes it when you hang up.", isOn: model.calls.isOn) { model.calls.setOn($0) }
                SettingRow(title: "Sound from") { SourcePicker(model: model).fixedSize() }
            }
        }
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(text: "Pair your iPhone")
            step(1, "Turn on “Connect to two devices” above, and wait for the headphones to reconnect.")
            step(2, "On the iPhone, open Settings, then Bluetooth. If \(name) is listed, tap the info button and choose Forget This Device.")
            step(3, "Turn the headphones off. Then hold the power button for about 5 seconds, until the light flashes blue and you hear “Pairing”.")
            step(4, "On the iPhone, tap \(name) under Other Devices.")
            step(5, "On this Mac, choose \(name) in Bluetooth settings if it doesn't reconnect by itself.")
            Button("Open Bluetooth settings") { openSettings("com.apple.BluetoothSettings") }.padding(.top, 4)
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").fontWeight(.semibold).foregroundStyle(Color.petrol).monospacedDigit().frame(width: 14, alignment: .trailing)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MicPicker: View {
    let mic: MicGuard

    var body: some View {
        Picker("Microphone", selection: Binding(get: { mic.choice }, set: { mic.choose($0) })) {
            ForEach(MicChoice.allCases, id: \.self) { Text($0.title).tag($0) }
        }
    }
}

struct SourcePicker: View {
    let model: AppModel

    var body: some View {
        let state = model.headset.shown
        Picker("Sound from", selection: Binding(get: { state.source?.id }, set: { id in
            if let device = state.devices.first(where: { $0.id == id }) { model.handoff.choose(device) }
        })) {
            ForEach(state.devices) { Text($0.name).tag(Optional($0.id)) }
        }
    }
}

struct ConnectionHelp: View {
    let headset: HeadsetController

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "headphones").font(.system(size: 52, weight: .light)).foregroundStyle(Color.petrol)
            Text(title).font(.title2.weight(.semibold))
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            switch headset.phase {
            case .starting, .connecting: ProgressView().controlSize(.small)
            case .bluetoothDenied: Button("Open Privacy settings") { openSettings("com.apple.preference.security?Privacy_Bluetooth") }
            case .failed: Button("Try again") { headset.retryNow() }
            default: Button("Open Bluetooth settings") { openSettings("com.apple.BluetoothSettings") }
            }
        }
        .padding(32)
    }

    private var title: String {
        switch headset.phase {
        case .bluetoothOff: "Bluetooth is off"
        case .bluetoothDenied: "Allow Bluetooth access"
        case .failed: "The headphones didn't respond"
        case .waiting: "Connect your headphones"
        case .starting: "Checking Bluetooth"
        default: "Connecting to your headphones"
        }
    }

    private var detail: String {
        switch headset.phase {
        case .bluetoothOff: "Turn on Bluetooth to control your headphones."
        case .bluetoothDenied: "Turn on XM5 Control under Privacy & Security, Bluetooth. Then open the app again."
        case .failed(let reason): "\(reason) Turn the headphones off and on, and close other apps that control them."
        case .waiting: "Turn the headphones on and connect them in Bluetooth settings. The controls appear here by themselves."
        case .starting: "If macOS asks to let XM5 Control use Bluetooth, choose Allow."
        default: "Reading the current settings."
        }
    }
}

private struct MessageBar: View {
    let headset: HeadsetController

    var body: some View {
        if let message = headset.message {
            HStack(spacing: 12) {
                Text(message).fixedSize(horizontal: false, vertical: true)
                Button("Dismiss") { headset.dismissMessage() }.buttonStyle(.link)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            .padding(18)
        }
    }
}

func openSettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
}

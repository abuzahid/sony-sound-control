import SwiftUI

struct MenuPanel: View {
    let model: AppModel

    var body: some View {
        let headset = model.headset, state = headset.shown
        VStack(alignment: .leading, spacing: 14) {
            if headset.isConnected {
                HStack {
                    Text(state.model ?? "Headphones").font(.headline)
                    Spacer()
                    if let battery = state.battery { Text(state.isCharging ? "\(battery)%, charging" : "\(battery)%").foregroundStyle(.secondary) }
                }
                NoisePicker(headset: headset, compact: true)
                if state.canSwitchSource {
                    HStack {
                        Text("Sound from")
                        Spacer()
                        SourcePicker(model: model).labelsHidden().frame(maxWidth: 180)
                    }
                }
                if !model.scenes.list.isEmpty {
                    HStack {
                        Text("Scene")
                        Spacer()
                        SceneMenu(scenes: model.scenes).fixedSize()
                    }
                }
                if state.equalizer != nil {
                    HStack {
                        Text("Equalizer")
                        Spacer()
                        EqualizerMenu(model: model).fixedSize()
                    }
                }
                if let on = state.dsee { ToggleRow(title: state.dseeName, isOn: on) { headset.perform(.dsee($0)) } }
                HStack {
                    Text("Microphone")
                    Spacer()
                    MicPicker(mic: model.mic).labelsHidden().frame(maxWidth: 180)
                }
                if model.mic.headsetMicInUse {
                    Label(model.mic.callModeReason, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange)
                }
                BestSoundButton(model: model)
                if model.idle.isOn { Text(model.idle.status).font(.callout).foregroundStyle(.secondary) }
                if let message = headset.message { Text(message).font(.callout).foregroundStyle(.secondary) }
            } else {
                ConnectionHelp(headset: headset).frame(maxWidth: .infinity).padding(-16)
            }
            Divider()
            HStack {
                Button("Open XM5 Control") { AppDelegate.showWindow() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 310)
        .tint(.petrol)
    }
}

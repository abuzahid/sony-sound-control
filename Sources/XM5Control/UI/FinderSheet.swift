import SwiftUI

/// Plays the person's own music through two curves and lets them pick, six times.
struct FinderSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var finder: EqualizerFinder?
    @State private var playing = EqualizerFinder.Option.a
    @State private var original: Equalizer?
    /// The Manual slot is used for listening, so what it held is put back on Cancel.
    @State private var manual: Equalizer?
    @State private var name = "My sound"
    @State private var isLeaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Find my sound").font(.title2.weight(.semibold))
            if let finder {
                if finder.isDone { result(finder) } else { compare(finder) }
            } else {
                Text("Start some music you know well. You'll compare two sounds six times, and the app builds your equalizer curve.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                buttons { Button("Start") { Task { await begin() } }.keyboardShortcut(.defaultAction) }
            }
        }
        .padding(24)
        .frame(width: 440)
        .tint(.petrol)
        .disabled(isLeaving)
        .interactiveDismissDisabled()
    }

    private func compare(_ finder: EqualizerFinder) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Round \(finder.round + 1) of \(EqualizerFinder.rounds). Switch between A and B while your music plays, then keep the one you prefer.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker("Listening to", selection: Binding(get: { playing }, set: { play($0) })) {
                Text("A").tag(EqualizerFinder.Option.a)
                Text("B").tag(EqualizerFinder.Option.b)
            }
            .pickerStyle(.segmented).controlSize(.large)
            buttons {
                Button("No difference") { choose(nil) }
                Button("Keep \(playing == .a ? "A" : "B")") { choose(playing) }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private func result(_ finder: EqualizerFinder) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("This is your curve. Save it to use it any time from the Equalizer menu.").foregroundStyle(.secondary)
            EqualizerTrace(equalizer: finder.curve, limit: finder.limit) { _, _ in }.frame(height: 170).allowsHitTesting(false)
            TextField("Curve name", text: $name)
            buttons {
                Button("Save") {
                    model.saveCurve(named: name)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func buttons(@ViewBuilder _ actions: () -> some View) -> some View {
        HStack {
            Button("Cancel") { Task { await cancel() } }.keyboardShortcut(.cancelAction)
            Spacer()
            actions()
        }
    }

    private func begin() async {
        let headset = model.headset
        guard let current = headset.shown.equalizer else { return }
        original = current
        if current.preset != Equalizer.manualPreset {
            headset.perform(.preset(Equalizer.manualPreset))
            await headset.settle()
        }
        manual = headset.state.equalizer?.preset == Equalizer.manualPreset ? headset.state.equalizer : nil
        finder = EqualizerFinder(bands: current.bands.count, hasClearBass: current.clearBass != nil, limit: headset.shown.bandLimit)
        play(.a)
    }

    private func play(_ option: EqualizerFinder.Option) {
        playing = option
        if let finder { model.headset.perform(.equalizer(finder.candidate(option))) }
    }

    private func choose(_ option: EqualizerFinder.Option?) {
        finder?.choose(option)
        play(.a)
    }

    private func cancel() async {
        isLeaving = true
        let headset = model.headset
        if finder != nil {
            if let manual { headset.perform(.equalizer(manual)); await headset.settle() }
            if let original, original.preset != Equalizer.manualPreset { headset.perform(.preset(original.preset)); await headset.settle() }
        }
        dismiss()
    }
}

import AppKit
import SwiftUI

extension Color {
    /// Deep petrol, tuned separately for each appearance so text and strokes keep their contrast.
    /// Opaque, because a translucent one-point line can draw as solid white in dark mode.
    static let hairline = Color(nsColor: NSColor(name: nil) { appearance in
        NSColor(white: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.27 : 0.82, alpha: 1)
    })
    static let petrol = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.36, green: 0.78, blue: 0.80, alpha: 1)
            : NSColor(srgbRed: 0.02, green: 0.42, blue: 0.47, alpha: 1)
    })
    static let onPetrol = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .black : .white
    })
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
    }
}

/// A labelled row: what it is, what it does, and its control on the trailing edge.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control.labelsHidden()
        }
    }
}

struct ToggleRow: View {
    let title: String
    var detail: String?
    let isOn: Bool
    let set: (Bool) -> Void

    var body: some View {
        SettingRow(title: title, detail: detail) {
            Toggle(title, isOn: Binding(get: { isOn }, set: set)).toggleStyle(.switch)
        }
    }
}

struct NoisePicker: View {
    let headset: HeadsetController
    var compact = false

    var body: some View {
        if let noise = headset.shown.noise {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    ForEach(headset.shown.noiseModes, id: \.self) { mode in
                        modeButton(mode, selected: noise.mode == mode) {
                            headset.perform(.noise(.init(mode: mode, ambientLevel: noise.ambientLevel, voiceFocus: noise.voiceFocus)))
                        }
                    }
                }
                if noise.mode == .ambient {
                    HStack(spacing: 12) {
                        Text("Outside sound")
                        Slider(value: Binding(get: { Double(noise.ambientLevel) }, set: { value in
                            guard Int(value.rounded()) != noise.ambientLevel else { return }
                            var next = noise
                            next.ambientLevel = Int(value.rounded())
                            headset.perform(.noise(next))
                        }), in: Double(headset.shown.ambientRange.lowerBound)...Double(max(headset.shown.ambientRange.upperBound, headset.shown.ambientRange.lowerBound + 1)))
                        .accessibilityLabel("Outside sound level")
                        Text("\(noise.ambientLevel)").monospacedDigit().frame(width: 24, alignment: .trailing)
                    }
                    if headset.shown.hasVoiceFocus { Toggle("Focus on voices", isOn: Binding(get: { noise.voiceFocus }, set: {
                        var next = noise
                        next.voiceFocus = $0
                        headset.perform(.noise(next))
                    })) }
                }
            }
        }
    }

    private func modeButton(_ mode: NoiseMode, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: compact ? 4 : 7) {
                Image(systemName: symbol(mode)).font(compact ? .title3 : .title2).frame(height: compact ? 20 : 26)
                Text(compact && mode != .off ? (mode == .ambient ? "Ambient" : "Cancelling") : mode.title)
                    .font(compact ? .caption : .body)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 8 : 14)
            .foregroundStyle(selected ? Color.onPetrol : Color.primary)
            .background(selected ? AnyShapeStyle(Color.petrol) : AnyShapeStyle(.quaternary.opacity(0.6)),
                        in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func symbol(_ mode: NoiseMode) -> String {
        switch mode {
        case .noiseCancelling: "waveform.slash"
        case .ambient: "ear"
        case .off: "power"
        }
    }
}

/// The five bands as one response trace. Drag anywhere in a band's column, or use the arrow keys.
struct EqualizerTrace: View {
    let equalizer: Equalizer
    var limit = 10
    let setBand: (Int, Int) -> Void

    @FocusState private var focused: Int?
    private let inset: CGFloat = 16

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let size = proxy.size
                let points = equalizer.bands.indices.map { point($0, in: size) }
                ZStack {
                    Path { path in
                        for level in [-limit, -limit / 2, limit / 2, limit] {
                            path.move(to: CGPoint(x: 0, y: y(level, size)))
                            path.addLine(to: CGPoint(x: size.width, y: y(level, size)))
                        }
                    }.stroke(.quaternary, lineWidth: 1)
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y(0, size)))
                        path.addLine(to: CGPoint(x: size.width, y: y(0, size)))
                    }.stroke(.tertiary, lineWidth: 1)
                    trace(points, size, closed: true).fill(Color.petrol.opacity(0.16))
                    trace(points, size, closed: false).stroke(Color.petrol, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    ForEach(points.indices, id: \.self) { band in
                        handle(band).position(points[band])
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let count = equalizer.bands.count
                    let band = min(count - 1, max(0, Int(drag.startLocation.x / size.width * CGFloat(count))))
                    let level = (0.5 - (drag.location.y - inset) / (size.height - inset * 2)) * CGFloat(limit * 2)
                    setBand(band, min(limit, max(-limit, Int(level.rounded()))))
                })
            }
            HStack(spacing: 0) {
                ForEach(equalizer.bands.indices, id: \.self) { band in
                    VStack(spacing: 1) {
                        Text(signed(equalizer.bands[band])).monospacedDigit().fontWeight(.medium)
                        Text(Equalizer.label(band: band, of: equalizer.bands.count)).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func handle(_ band: Int) -> some View {
        Circle()
            .fill(Color(nsColor: .windowBackgroundColor))
            .overlay(Circle().strokeBorder(Color.petrol, lineWidth: 3))
            .frame(width: 18, height: 18)
            .padding(4)
            .overlay(Circle().strokeBorder(Color.petrol.opacity(focused == band ? 0.5 : 0), lineWidth: 3))
            .focusable()
            .focusEffectDisabled()
            .focused($focused, equals: band)
            .onMoveCommand { direction in
                if direction == .up { nudge(band, 1) }
                if direction == .down { nudge(band, -1) }
            }
            .accessibilityElement()
            .accessibilityLabel(Equalizer.label(band: band, of: equalizer.bands.count))
            .accessibilityValue(signed(equalizer.bands[band]))
            .accessibilityAdjustableAction { nudge(band, $0 == .increment ? 1 : -1) }
    }

    private func nudge(_ band: Int, _ by: Int) { setBand(band, min(limit, max(-limit, equalizer.bands[band] + by))) }

    private func y(_ level: Int, _ size: CGSize) -> CGFloat {
        inset + (size.height - inset * 2) * (1 - CGFloat(level + limit) / CGFloat(limit * 2))
    }

    private func point(_ band: Int, in size: CGSize) -> CGPoint {
        CGPoint(x: size.width * (CGFloat(band) + 0.5) / CGFloat(equalizer.bands.count), y: y(equalizer.bands[band], size))
    }

    /// Horizontal tangents at each band: the curve never overshoots a value the person set.
    private func trace(_ points: [CGPoint], _ size: CGSize, closed: Bool) -> Path {
        Path { path in
            guard let first = points.first, let last = points.last else { return }
            path.move(to: CGPoint(x: 0, y: first.y))
            var previous = CGPoint(x: 0, y: first.y)
            for next in points + [CGPoint(x: size.width, y: last.y)] {
                let middle = (previous.x + next.x) / 2
                path.addCurve(to: next, control1: CGPoint(x: middle, y: previous.y), control2: CGPoint(x: middle, y: next.y))
                previous = next
            }
            if closed {
                path.addLine(to: CGPoint(x: size.width, y: y(0, size)))
                path.addLine(to: CGPoint(x: 0, y: y(0, size)))
                path.closeSubpath()
            }
        }
    }
}

func signed(_ value: Int) -> String { value > 0 ? "+\(value)" : "\(value)" }

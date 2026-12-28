import Foundation

/// Finds a curve by comparing two at a time: bass, treble, then voices, first in big steps and then small ones.
/// Pure so the rules can be tested.
struct EqualizerFinder: Equatable, Sendable {
    enum Option: CaseIterable, Sendable { case a, b }
    private enum Part: CaseIterable { case bass, treble, voices }

    static let rounds = 6
    private(set) var round = 0
    private(set) var curve: Equalizer
    let limit: Int

    init(bands: Int, hasClearBass: Bool, limit: Int) {
        curve = Equalizer(preset: Equalizer.manualPreset, clearBass: hasClearBass ? 0 : nil, bands: Array(repeating: 0, count: bands))
        self.limit = limit
    }

    var isDone: Bool { round >= Self.rounds }

    /// A has more of the part being compared, B has less.
    func candidate(_ option: Option) -> Equalizer {
        guard !isDone else { return curve }
        let part = Part.allCases[round % 3]
        // Five-band models run to 10, ten-band ones to 6.
        let step = max(1, Int((Double(limit) * (round < 3 ? 0.4 : 0.2)).rounded()))
        let change = option == .a ? step : -step
        func moved(_ value: Int) -> Int { min(limit, max(-limit, value + change)) }
        var next = curve
        let count = next.bands.count
        switch part {
        case .bass:
            if let bass = next.clearBass { next.clearBass = moved(bass) }
            else { for band in 0..<min(3, count) { next.bands[band] = moved(next.bands[band]) } }
        case .treble:
            for band in max(0, count - (count > 5 ? 3 : 2))..<count { next.bands[band] = moved(next.bands[band]) }
        case .voices:
            for band in (count > 5 ? 4..<7 : 1..<3) where band < count { next.bands[band] = moved(next.bands[band]) }
        }
        return next
    }

    /// Nil means the two sounded equally good, so this part stays as it is.
    mutating func choose(_ option: Option?) {
        guard !isDone else { return }
        if let option { curve = candidate(option) }
        round += 1
    }
}

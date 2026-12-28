import Foundation
import Observation

/// One day of listening. The average is by sound energy, as hearing guidance uses, so short loud spells count fully.
struct ListeningDay: Codable, Equatable, Sendable {
    private(set) var seconds: Double = 0
    private(set) var energy: Double = 0

    var average: Int? { seconds > 0 ? Int((10 * log10(energy / seconds)).rounded()) : nil }

    mutating func add(level: Int, seconds: Double) {
        self.seconds += seconds
        energy += pow(10, Double(level) / 10) * seconds
    }

    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let d = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", d.year ?? 0, d.month ?? 0, d.day ?? 0)
    }
}

/// Reads how loud the headset is playing and keeps 30 days of it, only on this Mac.
@MainActor
@Observable
final class ListeningLog {
    private(set) var isOn = UserDefaults.standard.object(forKey: "listeningLog") as? Bool ?? true
    private(set) var days: [String: ListeningDay]

    @ObservationIgnored private let headset: HeadsetController
    @ObservationIgnored private let stores: Bool
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ticks = 0
    private static let interval = 5.0

    init(headset: HeadsetController, stores: Bool = true) {
        self.headset = headset
        self.stores = stores
        let data = stores ? UserDefaults.standard.data(forKey: "listeningDays") : nil
        days = data.flatMap { try? JSONDecoder().decode([String: ListeningDay].self, from: $0) } ?? [:]
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func setOn(_ on: Bool) { isOn = on; UserDefaults.standard.set(on, forKey: "listeningLog") }
    func clear() { days = [:]; store() }

    /// Today first.
    func week(from today: Date = Date()) -> [(date: Date, day: ListeningDay)] {
        (0..<7).compactMap { back in
            guard let date = Calendar.current.date(byAdding: .day, value: -back, to: today) else { return nil }
            return (date, days[ListeningDay.key(date)] ?? ListeningDay())
        }
    }

    private func tick() {
        guard isOn, headset.isConnected, headset.state.levelType != nil else { return }
        Task {
            await headset.refreshLevel()
            // Zero is the headset's reading for sound too quiet to measure.
            guard let level = headset.state.soundLevel, level > 0 else { return }
            days[ListeningDay.key(Date()), default: ListeningDay()].add(level: level, seconds: Self.interval)
            ticks += 1
            if ticks % 6 == 0 { store() }
        }
    }

    private func store() {
        let oldest = ListeningDay.key(Date().addingTimeInterval(-30 * 86400))
        days = days.filter { $0.key >= oldest }
        if stores { UserDefaults.standard.set(try? JSONEncoder().encode(days), forKey: "listeningDays") }
    }

    /// Fills the UI for design snapshots.
    func loadDemo() {
        for (back, sample) in [(0, (68, 95)), (1, (74, 140)), (2, (83, 60)), (4, (71, 210)), (5, (66, 45))] {
            var day = ListeningDay()
            day.add(level: sample.0, seconds: Double(sample.1 * 60))
            days[ListeningDay.key(Date().addingTimeInterval(Double(-back) * 86400))] = day
        }
    }
}

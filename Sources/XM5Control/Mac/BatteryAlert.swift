import Foundation
import Observation
import UserNotifications

/// Picks when to warn about the battery. Pure so the rules can be tested.
struct BatteryRule: Equatable, Sendable {
    static let levels = [20, 10]
    private var warned: Set<Int> = []

    /// Returns the level to warn about, at most once per level until the headset is charged.
    mutating func update(level: Int, isCharging: Bool) -> Int? {
        // A few percent of slack, so a reading that wobbles does not warn twice.
        warned = isCharging ? [] : warned.filter { level <= $0 + 5 }
        guard !isCharging, let reached = Self.levels.filter({ level <= $0 }).min(), !warned.contains(reached) else { return nil }
        warned.formUnion(Self.levels.filter { $0 >= reached })
        return reached
    }
}

@MainActor
@Observable
final class BatteryAlert {
    private(set) var isOn = UserDefaults.standard.object(forKey: "batteryAlert") as? Bool ?? true
    private(set) var isBlocked = false

    @ObservationIgnored private let headset: HeadsetController
    @ObservationIgnored private var rule = BatteryRule()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var asked = false

    init(headset: HeadsetController) { self.headset = headset }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func setOn(_ on: Bool) {
        isOn = on
        asked = false
        UserDefaults.standard.set(on, forKey: "batteryAlert")
    }

    private func tick() {
        guard isOn, headset.isConnected, let level = headset.state.battery else { return }
        if !asked {
            asked = true
            Task { isBlocked = !(await Self.allowed()) }
        }
        guard rule.update(level: level, isCharging: headset.state.isCharging) != nil else { return }
        let model = headset.state.model ?? "Your headphones"
        Task { isBlocked = !(await Self.send(title: "\(model): \(level)% battery", body: "Charge them soon.")) }
    }

    private static func allowed() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    @discardableResult
    static func send(title: String, body: String) async -> Bool {
        guard await allowed() else { return false }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        return (try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "battery", content: content, trigger: nil))) != nil
    }
}

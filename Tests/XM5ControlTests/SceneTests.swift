import Carbon.HIToolbox
import Foundation
import Testing
@testable import XM5Control

private func headset() -> HeadsetState {
    var s = HeadsetState()
    s.functions = [0x6B, 0x50]
    s.noise = NoiseControl(mode: .ambient, ambientLevel: 20, voiceFocus: false)
    s.presets = [0x00, 0x15, 0xA0]
    s.equalizer = Equalizer(preset: 0x15, clearBass: 0, bands: [0, 0, 2, 6, 10])
    s.dsee = false
    s.speakToChat = true
    return s
}

private func apply(_ changes: [HeadsetChange], to s: HeadsetState) -> HeadsetState { changes.reduce(s) { $1.applied(to: $0) } }

@Test func sceneChangesOnlyWhatItMentions() {
    let before = headset(), focus = SoundScene.starters(equalizer: before.equalizer)[1]
    let changes = focus.changes(from: before)
    #expect(changes.map(\.key) == ["noise", "equalizer"])
    let after = apply(changes, to: before)
    #expect(after.noise?.mode == .noiseCancelling && after.equalizer?.preset == 0 && after.dsee == false && after.speakToChat == true)
    #expect(focus.changes(from: after).isEmpty && focus.isActive(after, mic: .automatic))
}

@Test func sceneSkipsWhatTheModelLacks() {
    var s = headset()
    s.dsee = nil; s.speakToChat = nil; s.presets = [0xA0]
    let scene = SoundScene(name: "All", equalizer: .preset(0x00), dsee: true, speakToChat: false)
    #expect(scene.changes(from: s).isEmpty)
    let tenBands = SoundScene(name: "Ten", equalizer: .curve(SavedCurve(name: "x", clearBass: nil, bands: Array(repeating: 1, count: 10))))
    #expect(tenBands.changes(from: s).isEmpty)
}

@Test func undoKeepsWhatThePersonChangedSince() {
    let before = headset(), focus = SoundScene.starters(equalizer: nil)[1]
    var s = apply(focus.changes(from: before), to: before)
    #expect(focus.restore(before, from: s) == [.noise(before.noise!), .preset(0x15)])
    s.noise?.mode = .off // by hand
    #expect(focus.restore(before, from: s) == [.preset(0x15)])
}

@Test func musicSceneKeepsThePersonsCurve() {
    let manual = Equalizer(preset: 0xA0, clearBass: 3, bands: [1, 2, 3, 4, 5])
    let music = SoundScene.starters(equalizer: manual)[2]
    #expect(music.changes(from: headset()).contains(.equalizer(manual)))
    #expect(SoundScene.starters(equalizer: headset().equalizer)[2].equalizer == .preset(0x15))
}

@Test func scenesSurviveSaving() throws {
    var scenes = SoundScene.starters(equalizer: Equalizer(preset: 0xA0, clearBass: nil, bands: [1]))
    scenes[0].start = .app(bundle: "us.zoom.xos", name: "Zoom")
    scenes[1].start = .time(minute: 540, weekdaysOnly: true)
    scenes[2].start = .macCall
    #expect(try JSONDecoder().decode([SoundScene].self, from: JSONEncoder().encode(scenes)) == scenes)
}

@Test func newestTriggerWinsAndTheEarlierOneReturns() {
    let a = UUID(), b = UUID()
    var triggers = SceneTriggers()
    #expect(triggers.update(running: []) == nil)
    #expect(triggers.update(running: [b]) == b)
    #expect(triggers.update(running: [a, b]) == a)
    #expect(triggers.update(running: [b]) == b)
    #expect(triggers.update(running: []) == nil)
}

@Test func timedSceneStartsOnce() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    func at(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }
    let start = SceneStart.time(minute: 9 * 60, weekdaysOnly: true) // 28 December 2026 is a Monday
    #expect(start.isDue(after: at(28, 8, 59, 59), now: at(28, 9, 0), calendar: calendar))
    #expect(!start.isDue(after: at(28, 9, 0), now: at(28, 9, 0, 1), calendar: calendar))
    #expect(!start.isDue(after: at(28, 7, 0), now: at(28, 11, 0), calendar: calendar)) // slept through it
    #expect(!start.isDue(after: at(27, 8, 59, 59), now: at(27, 9, 0), calendar: calendar)) // Sunday
}

@Test func callDebounceIgnoresBlips() {
    var call = CallDebounce()
    let raw: [(Bool, Double)] = [(true, 0), (false, 1), (true, 2), (true, 4), (false, 5), (false, 9), (false, 10)]
    #expect(raw.map { call.update($0.0, at: $0.1) } == [false, false, false, true, true, true, false])
}

// MARK: Battery

@Test func batteryWarnsOncePerLevel() {
    var rule = BatteryRule()
    let readings = [50, 21, 20, 19, 21, 20, 12, 10, 9, 5]
    #expect(readings.compactMap { rule.update(level: $0, isCharging: false) } == [20, 10])
    #expect(rule.update(level: 9, isCharging: true) == nil)
    #expect(rule.update(level: 15, isCharging: false) == 20)
}

@Test func batteryAlreadyVeryLowWarnsOnce() {
    var rule = BatteryRule()
    #expect(rule.update(level: 8, isCharging: false) == 10)
    #expect(rule.update(level: 7, isCharging: false) == nil)
}

// MARK: Phone calls

private extension CallRule {
    mutating func at(_ time: Double, apps: Set<UInt32> = [], call: Bool = false, connected: Bool = true) -> Action? {
        update(Now(macApps: apps, phoneCall: call, isConnected: connected, time: time))
    }
}

@Test func phoneCallPausesAndResumesTheMac() {
    var rule = CallRule()
    #expect(rule.at(0, apps: [1]) == nil)
    #expect(rule.at(1, apps: [1], call: true) == .pause)
    #expect(rule.at(2, apps: [1], call: true) == nil)
    #expect(rule.at(5, call: true) == nil)
    #expect(rule.at(60) == .resume)
    #expect(rule.at(61) == nil)
}

@Test func shortCallStillResumes() {
    var rule = CallRule()
    #expect(rule.at(0, apps: [1], call: true) == .pause)
    #expect(rule.at(3, apps: [1]) == .resume)
}

@Test func callDoesNotStartSoundThatWasNotPlaying() {
    var silent = CallRule()
    #expect(silent.at(0, call: true) == nil)
    #expect(silent.at(30) == nil)
    var ignored = CallRule() // a game that does not obey pause
    #expect(ignored.at(0, apps: [1], call: true) == .pause)
    #expect(ignored.at(30, apps: [1], call: true) == nil)
    #expect(ignored.at(31, apps: [1]) == nil)
    var restarted = CallRule() // the person pressed play during the call
    #expect(restarted.at(0, apps: [1], call: true) == .pause)
    #expect(restarted.at(5, call: true) == nil)
    #expect(restarted.at(20, apps: [1], call: true) == nil)
    #expect(restarted.at(30, apps: [1]) == nil)
    var gone = CallRule() // headphones disconnected
    #expect(gone.at(0, apps: [1], call: true) == .pause)
    #expect(gone.at(10, connected: false) == nil)
    #expect(gone.at(11) == nil)
}

@Test func macPausedWhileRingingResumesAfterTheCall() {
    var rule = CallRule()
    rule.switchPaused(apps: [1], at: 0)
    #expect(rule.at(8, call: true) == nil)
    #expect(rule.at(90) == .resume)
    var late = CallRule() // music paused long before the call is not ours to resume
    late.switchPaused(apps: [1], at: 0)
    #expect(late.at(300, call: true) == nil)
    #expect(late.at(400) == nil)
}

// MARK: Shortcuts

@Test func shortcutTitleListsModifiersInMacOrder() {
    #expect(KeyCombo(keyCode: 45, modifiers: UInt32(cmdKey | optionKey | controlKey | shiftKey), key: "N").title == "⌃⌥⇧⌘N")
}

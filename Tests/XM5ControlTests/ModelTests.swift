import Foundation
import Testing
@testable import XM5Control

private func state(_ family: SonyFamily, _ replies: [String], more: [String] = []) throws -> HeadsetState {
    var s = HeadsetState()
    s.family = family
    for reply in replies { try s.apply(MDRFrame(type: .dataMdr, sequence: 0, payload: bytes(reply))) }
    for reply in more { try s.apply(MDRFrame(type: .dataMdrNo2, sequence: 0, payload: bytes(reply))) }
    return s
}

/// Captured from a real WH-1000XM3 (firmware 4.5.2) by the SonyHeadphonesClient project (MIT).
private func xm3() throws -> HeadsetState {
    try state(.v1, [
        "05 01 0A 57 48 2D 31 30 30 30 58 4D 33", "05 02 05 34 2E 35 2E 32",
        "07 00 13 11 C1 12 13 14 30 71 62 81 42 41 51 A1 E1 E2 D1 D2 F4 39",
        "51 01 06 15 0C 00 00 10 00 11 00 12 00 13 00 14 00 15 00 16 00 17 00 A0 00 A1 00 A2 00",
        "61 02 02 00 01 02 00 14 01 14", "E1 02 00 00", "F1 04 05 00 01 02 03 11",
        "D1 D2 02 13 54 4F 55 43 48 5F 50 41 4E 45 4C 5F 53 45 54 54 49 4E 47 00 01",
        "53 01 00", "57 01 00 06 0A 0A 0A 0A 0A 0A", "67 02 01 02 02 01 00 00", "A7 01 20 15", "A3 01 00 00",
        "E7 01 00 00", "E7 02 00 01", "F7 04 01 00 00", "11 00 64 00", "19 00 10", "D7 D2 01 01",
    ])
}

/// Captured from real WF-1000XM5 earbuds (firmware 6.1.0) by the same project.
private func earbuds() throws -> HeadsetState {
    try state(.v2, [
        "05 01 0A 57 46 2D 31 30 30 30 58 4D 35",
        "07 00 2E 10 FF 12 FF 13 FF 14 FF 15 FF 16 FF 17 FF 23 FF 25 36 11 FF 27 FF 29 FF 2A FF 92 FF 50 11 6B 08 70 01 90 FF A1 12 C1 FF C2 FF E2 1B F1 38 FC 0D 93 FF F6 33 F9 41 D1 3B 94 FF 40 2E 42 3A 44 FF FF 2D 19 FF F3 26 E7 1A D2 20 FD 2B B6 1D B0 42 B2 43 B8 1F B7 15 34 3F F4 23 F5 24",
        "A7 20 0C", "A3 01 00 02 00", "67 17 01 00 01 00 14", "57 00 A0 06 14 0B 0A 0D 09 0C", "E7 01 01", "27 05 10 00", "23 09 00 00 64 00 64 64",
    ])
}

@Test func decodesRealXM3() throws {
    let s = try xm3()
    #expect(s.model == "WH-1000XM3" && s.firmware == "4.5.2" && s.functions.count == 19)
    #expect(s.battery == 100 && !s.isCharging && s.codecName == "LDAC" && s.volume == 21)
    #expect(s.noise?.mode == .noiseCancelling && s.ambientRange == 1...20 && s.hasVoiceFocus)
    #expect(s.equalizer == Equalizer(preset: 0, clearBass: 0, bands: [0, 0, 0, 0, 0]))
    #expect(s.dsee == true && s.dseeName == "DSEE HX" && s.priority == .soundQuality)
    #expect(s.autoPowerOffOptions.map(\.title) == ["After 5 minutes", "After 30 minutes", "After 1 hour", "After 3 hours", "Never"])
    #expect(s.autoPowerOff?.title == "After 5 minutes")
    // The XM3 has none of these, so the app must not offer them.
    #expect(s.speakToChat == nil && s.pauseWhenRemoved == nil && s.multipoint == nil && s.powerOffCommand == nil && !s.canSwitchSource)
}

@Test func encodesChangesForOlderModels() throws {
    let s = try xm3()
    #expect(HeadsetChange.noise(.init(mode: .ambient, ambientLevel: 0, voiceFocus: true)).writes(s) == [bytes("68 02 11 02 00 01 01 01")])
    #expect(HeadsetChange.noise(.init(mode: .off, ambientLevel: 20, voiceFocus: false)).writes(s) == [bytes("68 02 00 02 02 01 00 00")])
    #expect(HeadsetChange.dsee(false).writes(s) == [bytes("E8 02 00 00")])
    #expect(HeadsetChange.autoPowerOff(.never).writes(s) == [bytes("F8 04 01 11 11")])
    #expect(HeadsetChange.volume(10).read(s) == bytes("A6 01 20"))
    // Levels apply to the active preset, so Manual is selected first, and only when needed.
    let curve = HeadsetChange.equalizer(.init(preset: 0xA0, clearBass: 1, bands: [0, 0, 0, 0, 2]))
    #expect(curve.writes(s) == [bytes("58 01 A0 00"), bytes("58 01 FF 06 0B 0A 0A 0A 0A 0C")])
    #expect(curve.writes(HeadsetChange.preset(0xA0).applied(to: s)).count == 1)
}

@Test func onlyAsksOlderModelsWhatTheyList() throws {
    let reads = try xm3().startupReads
    #expect(reads.contains([0x60, 0x02]) && reads.contains([0x10, 0x00]) && reads.contains([0xF0, 0x04]))
    #expect(!reads.contains([0xF6, 0x05]) && !reads.contains([0xF6, 0x03]))
}

@Test func decodesRealEarbuds() throws {
    let s = try earbuds()
    #expect(s.battery == 100) // one bud is in its case and reports 0
    #expect(s.equalizer == Equalizer(preset: 0xA0, clearBass: 10, bands: [1, 0, 3, -1, 2]))
    #expect(s.noise?.mode == .off && s.dsee == true && s.isPlaying == false)
    #expect(s.refreshReads.contains([0x22, 0x09]))
}

/// Built from the protocol reference; no XM6 capture was available.
@Test func tenBandEqualizerAndAdaptiveAmbientForXM6() throws {
    let s = try state(.v2, ["07 00 02 57 00 6D 00", "51 04 0A 0D 02 A0 00 30 00", "57 04 A0 0A 06 07 05 06 06 06 06 06 06 0C", "67 19 01 01 01 00 0A 01 01"])
    #expect(s.bandLimit == 6 && s.equalizer == Equalizer(preset: 0xA0, clearBass: nil, bands: [0, 1, -1, 0, 0, 0, 0, 0, 0, 6]))
    #expect(HeadsetChange.equalizer(s.equalizer!).writes(s) == [bytes("58 04 A0 0A 06 07 05 06 06 06 06 06 06 0C")])
    #expect(HeadsetChange.noise(.init(mode: .noiseCancelling, ambientLevel: 10, voiceFocus: false)).writes(s) == [bytes("68 19 01 01 00 00 0A 01 01")])
    #expect(HeadsetChange.noise(.init(mode: .ambient, ambientLevel: 12, voiceFocus: false)).writes(s) == [bytes("68 19 01 01 01 00 0C 00 01")])
}

@Test func recognisesThe1000XLineOnly() {
    for name in ["MDR-1000X", "WH-1000XM2", "WH-1000XM6", "WF-1000XM4", "My WH-1000XM5"] { #expect(SonyFamily.isSupported(name: name)) }
    for name in ["WH-CH720N", "AirPods Pro", nil] { #expect(!SonyFamily.isSupported(name: name)) }
    #expect(["WH-1000XM4", "MDR-1000X", "WF-1000XM3", nil].map(SonyFamily.shortName) == ["XM4", "1000X", "XM3", "XM"])
}

// MARK: Two devices

private func deviceList(source: UInt8) -> String {
    func hex(_ text: String) -> String { text.utf8.map { String(format: "%02X", $0) }.joined(separator: " ") }
    let mac = hex("AA:BB:CC:00:00:01") + " 01 03 " + hex("Mac")
    let phone = hex("AA:BB:CC:00:00:02") + " 02 05 " + hex("Phone")
    let old = hex("AA:BB:CC:00:00:03") + " 00 03 " + hex("Old")
    return "39 00 03 \(mac) \(phone) \(old) " + String(format: "%02X", source)
}

@Test func listsConnectedDevicesAndTheSource() throws {
    // The function list was captured from the XM5; names and addresses are made up.
    let s = try state(.v2, [], more: ["07 00 06 41 25 50 FF F2 FF 32 03 31 FF F8 1E", deviceList(source: 2)])
    #expect(s.devices.map(\.name) == ["Mac", "Phone"])
    #expect(s.source?.name == "Phone" && s.canSwitchSource)
}

private extension HandoffRule {
    mutating func at(_ time: Double, _ source: Source, apps: Set<UInt32> = [1], playing: Bool = false, call: Bool = false) -> Action? {
        update(Now(macApps: apps, source: source, isPlaying: playing, onCall: call, time: time))
    }
}

@Test func macTakesOverWhenItStartsPlaying() {
    var rule = HandoffRule()
    #expect(rule.at(0, .other, apps: []) == nil)
    #expect(rule.at(0.25, .other) == .takeOver)
    #expect(rule.at(0.5, .mac) == nil)
    #expect(rule.at(9, .mac) == nil)
}

@Test func aSecondMacAppStartingAlsoTakesOver() {
    var rule = HandoffRule()
    #expect(rule.at(0, .other) == nil)
    #expect(rule.at(1, .other, apps: [1, 2]) == .takeOver)
}

@Test func aRefusedTakeOverIsRetriedAFewTimes() {
    var rule = HandoffRule()
    _ = rule.at(0, .other, apps: [])
    let actions = stride(from: 1.0, to: 12, by: 0.25).compactMap { rule.at($0, .other) }
    #expect(actions == [.takeOver, .takeOver, .takeOver])
}

@Test func musicOnTheOtherDevicePausesTheMac() {
    var rule = HandoffRule()
    _ = rule.at(0, .mac, playing: true)
    #expect(rule.at(0.25, .other, playing: true) == nil) // may still be the Mac's own state
    #expect(rule.at(1.25, .other, playing: true) == .pauseMac)
    #expect(rule.at(9, .other, playing: true) == nil)
    #expect(rule.at(10, .other, apps: []) == nil)
    #expect(rule.at(11, .other) == .takeOver)
}

@Test func aNotificationNeverPausesTheMac() {
    var rule = HandoffRule()
    _ = rule.at(0, .mac, playing: true)
    #expect(rule.at(0.25, .other) == nil && rule.isDeciding)
    #expect(rule.at(2, .other) == nil)
    #expect(rule.at(2.75, .other) == .returnToMac)
    #expect(rule.at(3, .mac) == nil && !rule.isDeciding)
}

@Test func aDeviceThatKeepsTakingTheSoundWins() {
    var rule = HandoffRule(), actions: [HandoffRule.Action] = []
    for round in 0..<4 {
        let start = Double(round) * 4
        _ = rule.at(start, .mac)
        _ = rule.at(start + 0.25, .other)
        if let action = rule.at(start + 3, .other) { actions.append(action) }
    }
    #expect(actions == [.returnToMac, .returnToMac, .returnToMac, .pauseMac])
}

@Test func handoffStaysOutOfCallsAndThenReturns() {
    var rule = HandoffRule()
    _ = rule.at(0, .mac)
    #expect(rule.at(1, .other) == nil)
    #expect(rule.at(2, .other, call: true) == nil)
    #expect(rule.at(60, .other, apps: [1, 2], call: true) == nil)
    #expect(rule.at(61, .other) == nil)
    #expect(rule.at(64, .other) == .returnToMac)
}

@Test func choosingTheOtherDeviceSticks() {
    var rule = HandoffRule()
    rule.chooseOther(at: 0)
    _ = rule.at(0.1, .mac)
    #expect(rule.at(0.5, .other) == nil)
    #expect(rule.at(5, .other) == nil && !rule.isDeciding)
}

import Foundation
import Testing
@testable import XM5Control

// MARK: Volume

private extension VolumeRule {
    mutating func at(_ time: Double, _ volume: Int, call: Bool = false, mac: Bool = true, restores: Bool = true, limit: Int? = nil) -> Int? {
        update(Now(volume: volume, callMode: call, isMac: mac, restores: restores, limit: limit, time: time))
    }
    /// Music at 20, then a call that ends at time 60.
    mutating func throughCall() {
        for step in stride(from: 0.0, through: 5, by: 0.5) { _ = at(step, 20) }
        _ = at(6, 12, call: true)
        _ = at(59, 12, call: true)
    }
}

@Test func volumeReturnsAfterCallMode() {
    var rule = VolumeRule()
    rule.throughCall()
    #expect(rule.at(60, 3) == nil) // the headset has not settled yet
    #expect(rule.at(61.5, 3) == 20)
    #expect(rule.at(62, 20) == nil)
}

@Test func volumeIsNeverRaisedAboveWhatItWas() {
    var louder = VolumeRule()
    louder.throughCall()
    #expect(louder.at(60, 28) == nil)
    #expect(louder.at(62, 28) == nil)
    var late = VolumeRule() // turned down by hand well after the call
    late.throughCall()
    #expect(late.at(60, 20) == nil)
    #expect(late.at(66, 20) == nil)
    #expect(late.at(67, 5) == nil)
    var limited = VolumeRule()
    limited.throughCall()
    _ = limited.at(60, 3, limit: 15)
    #expect(limited.at(61.5, 3, limit: 15) == 15)
}

@Test func volumeMemoryCanBeOffAndIgnoresThePhone() {
    var off = VolumeRule()
    off.throughCall()
    _ = off.at(60, 3, restores: false)
    #expect(off.at(61.5, 3, restores: false) == nil)
    var phone = VolumeRule()
    phone.throughCall()
    _ = phone.at(60, 3, mac: false)
    #expect(phone.at(61.5, 3, mac: false) == nil)
}

@Test func volumeLimitCorrectsOnceForEachReading() {
    var rule = VolumeRule()
    #expect(rule.at(0, 20, limit: 20) == nil)
    #expect(rule.at(1, 25, mac: false, limit: 20) == 20)
    #expect(rule.at(1.5, 25, limit: 20) == nil)
    #expect(rule.at(2, 20, limit: 20) == nil)
    #expect(rule.at(3, 25, limit: 20) == 20)
}

// MARK: Listening level

@Test func dailyAverageIsByEnergy() {
    var day = ListeningDay()
    #expect(day.average == nil)
    day.add(level: 60, seconds: 100)
    #expect(day.average == 60)
    day.add(level: 90, seconds: 100) // half the time at 90 is an average of 87, not 75
    #expect(day.average == 87)
}

@Test func decodesListeningLevelAndNoiseButton() throws {
    var s = HeadsetState()
    s.functions = [0x69, 0x6B]
    s.moreFunctions = [0x50]
    try s.apply(MDRFrame(type: .dataMdrNo2, sequence: 0, payload: [0x5B, 0x00, 0x44, 0x03]))
    #expect(s.soundLevel == 68)
    try s.apply(MDRFrame(type: .dataMdrNo2, sequence: 0, payload: [0x5B, 0x00, 0xFF, 0x00])) // captured with nothing playing
    #expect(s.soundLevel == nil)
    try s.apply(MDRFrame(type: .dataMdr, sequence: 0, payload: [0x67, 0x30, 0x02])) // captured from the XM5
    #expect(s.noiseButton == .cancellingAmbient && s.noise == nil)
    #expect(s.startupReads.contains([0x66, 0x30]))
    #expect(HeadsetChange.noiseButton(.cancellingOff).writes(s) == [[0x68, 0x30, 0x03]])
    #expect(HeadsetChange.noiseButton(.cancellingOff).read(s) == [0x66, 0x30])
}

// MARK: Equalizer finder

@Test func finderBuildsACurveInSixRounds() {
    var finder = EqualizerFinder(bands: 5, hasClearBass: true, limit: 10)
    #expect(finder.candidate(.a).clearBass == 4 && finder.candidate(.b).clearBass == -4)
    for option: EqualizerFinder.Option? in [.a, .b, nil, .a, .a, .b] { finder.choose(option) }
    #expect(finder.isDone)
    #expect(finder.curve == Equalizer(preset: 0xA0, clearBass: 6, bands: [0, -2, -2, -2, -2]))
    finder.choose(.a)
    #expect(finder.round == 6)
}

@Test func finderFitsTenBandModels() {
    var finder = EqualizerFinder(bands: 10, hasClearBass: false, limit: 6)
    for _ in 0..<6 { finder.choose(.a) }
    #expect(finder.curve.clearBass == nil && finder.curve.bands == [3, 3, 3, 0, 3, 3, 3, 3, 3, 3])
}

// MARK: Links

@Test func linksBecomeCommands() throws {
    func command(_ text: String) throws -> LinkCommand? { LinkCommand(try #require(URL(string: text))) }
    #expect(try command("xm5control://scene/Deep%20Work") == .scene("Deep Work"))
    #expect(try command("xm5control://scene/undo") == .undoScene)
    #expect(try command("xm5control://noise/ambient") == .noise(.ambient))
    #expect(try command("xm5control://source/switch") == .switchSource)
    #expect(try command("xm5control://noise/loud") == nil)
    #expect(try command("https://scene/Focus") == nil)
}

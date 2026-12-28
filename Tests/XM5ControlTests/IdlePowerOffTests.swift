import Foundation
import Testing
@testable import XM5Control

private func state(after replies: String...) throws -> HeadsetState {
    var s = HeadsetState()
    for reply in replies { try s.apply(MDRFrame(type: .dataMdr, sequence: 0, payload: bytes(reply))) }
    return s
}

@Test func silenceIsCountedFromWhenSoundStops() {
    var clock = IdleClock()
    #expect(clock.update(now: 100, inUse: true) == 0)
    #expect(clock.update(now: 105, inUse: false) == 0)
    #expect(clock.update(now: 165, inUse: false) == 60)
    #expect(clock.update(now: 170, inUse: true) == 0)
    #expect(clock.update(now: 500, inUse: false) == 0)
    clock.reset()
    #expect(clock.update(now: 900, inUse: false) == 0)
}

/// The first two replies were captured from the real headset; the call reply follows the protocol reference.
@Test func playbackAndCallsCountAsUse() throws {
    #expect(try state(after: "A3 01 00 01 00").isInUse)
    #expect(try !state(after: "A3 01 00 01 00", "A5 01 00 02 00").isInUse)
    #expect(try state(after: "A5 01 00 02 01").isInUse)
}

@Test func unknownPlaybackNeverAllowsPowerOff() {
    #expect(HeadsetState().isInUse)
}

@MainActor @Test func durationsReadNaturally() {
    #expect([5, 60, 90, 120].map(IdlePowerOff.label) == ["5 minutes", "1 hour", "1½ hours", "2 hours"])
}

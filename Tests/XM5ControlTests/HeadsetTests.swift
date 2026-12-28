import CoreAudio
import Foundation
import Testing
@testable import XM5Control

func bytes(_ hex: String) -> [UInt8] { hex.split(separator: " ").map { UInt8($0, radix: 16)! } }

/// Replies captured from a real WH-1000XM5 (firmware 2.5.1) on 2026-12-27.
let capturedReplies = [
    "05 01 0A 57 48 2D 31 30 30 30 58 4D 35", "05 02 05 32 2E 35 2E 31",
    "07 00 21 10 FF 12 FF 13 FF 14 FF 23 FF 25 21 20 FF 27 FF D1 19 32 26 50 0A 6B 06 70 01 90 FF A1 0B C1 FF C2 FF E1 0D E2 0F F4 14 93 FF 69 1A D2 12 F9 27 B0 28 B2 2B B6 2A F1 23 FD 1B FC 09 B8 FF B7 FF 19 FF",
    "23 00 32 00", "13 02 02",
    "51 00 06 15 0C 00 00 10 00 11 00 12 00 13 00 14 00 15 00 16 00 17 00 A0 00 A1 00 A2 00",
    "53 00 00", "57 00 00 06 0A 0A 0A 0A 0A 0A", "67 17 01 01 01 00 14", "E7 00 00", "E7 01 00", "F7 0C 01 01", "F7 01 00",
    "D1 D1 00 01 13 54 4F 55 43 48 5F 50 41 4E 45 4C 5F 53 45 54 54 49 4E 47 00", "D7 D1 00 00",
    "D1 D2 00 01 12 4D 55 4C 54 49 50 4F 49 4E 54 5F 53 45 54 54 49 4E 47 00", "D7 D2 00 01",
]

func capturedState() throws -> HeadsetState {
    var state = HeadsetState()
    for reply in capturedReplies { try state.apply(MDRFrame(type: .dataMdr, sequence: 0, payload: bytes(reply))) }
    return state
}

@Test func decodesRealHeadset() throws {
    let s = try capturedState()
    #expect(s.model == "WH-1000XM5")
    #expect(s.firmware == "2.5.1")
    #expect(s.functions.count == 33)
    #expect(s.battery == 50 && !s.isCharging)
    #expect(s.codecName == "AAC")
    #expect(s.noise == NoiseControl(mode: .ambient, ambientLevel: 20, voiceFocus: false))
    #expect(s.presets.count == 12)
    #expect(s.equalizer == Equalizer(preset: 0, clearBass: 0, bands: [0, 0, 0, 0, 0]))
    #expect(s.dsee == false && s.priority == .soundQuality)
    #expect(s.speakToChat == false && s.pauseWhenRemoved == true)
    #expect(s.multipoint == false)
}

@Test func truncatedReplyIsRejectedWithoutCorruptingState() throws {
    var s = try capturedState()
    let before = s
    #expect(throws: (any Error).self) { try s.apply(MDRFrame(type: .dataMdr, sequence: 0, payload: [0x67, 0x17, 0x01])) }
    #expect(throws: (any Error).self) { try s.apply(MDRFrame(type: .dataMdr, sequence: 0, payload: [0x57, 0x00, 0x00, 0x06, 0x0A])) }
    #expect(s == before)
}

@Test func encodesChanges() throws {
    let s = try capturedState()
    #expect(HeadsetChange.noise(.init(mode: .noiseCancelling, ambientLevel: 20, voiceFocus: false)).writes(s) == [bytes("68 17 01 01 00 00 14")])
    #expect(HeadsetChange.noise(.init(mode: .off, ambientLevel: 99, voiceFocus: true)).writes(s) == [bytes("68 17 01 00 00 01 14")])
    #expect(HeadsetChange.equalizer(.init(preset: 0xA0, clearBass: 10, bands: [-10, 0, 1, 2, 30])).writes(s) == [bytes("58 00 A0 06 14 00 0A 0B 0C 14")])
    #expect(HeadsetChange.dsee(true).read(s) == bytes("E6 01"))
    #expect(HeadsetChange.chatOptions(.auto, .short).read(s) == bytes("FA 0C"))
    #expect(HeadsetChange.autoPowerOff(.never).writes(s) == [bytes("28 05 11 00")])
    #expect(HeadsetChange.volume(99).writes(s) == [bytes("A8 20 1E")])
    let multipoint = HeadsetChange.setting(key: HeadsetState.multipointKey, slot: 0xD2, on: true)
    #expect(multipoint.writes(s) == [bytes("D8 D2 00 00")])
    #expect(multipoint.reconnects)
}

@Test func confirmationComparesWithHeadsetReport() throws {
    let s = try capturedState()
    #expect(HeadsetChange.dsee(false).isConfirmed(by: s))
    #expect(!HeadsetChange.dsee(true).isConfirmed(by: s))
    #expect(!HeadsetChange.noise(.init(mode: .noiseCancelling, ambientLevel: 20, voiceFocus: false)).isConfirmed(by: s))
    #expect(HeadsetChange.preset(0).isConfirmed(by: s))
}

@Test func framesSurviveEscapingAndSplitDelivery() {
    let frame = MDRFrame(type: .dataMdr, sequence: 1, payload: [0x3C, 0x3D, 0x3E, 0x00])
    var assembler = MDRFrameAssembler()
    var received: [MDRFrame] = []
    for byte in frame.encoded() + frame.encoded() {
        for case .frame(let f, _) in assembler.append([byte]) { received.append(f) }
    }
    #expect(received == [frame, frame])
}

/// A scripted headset: acknowledges commands and answers from `reply`.
@MainActor final class FakeTransport: ByteTransport {
    weak var delegate: RFCOMMTransportDelegate?
    var assembler = MDRFrameAssembler()
    var dropAcks = 0
    var sent: [[UInt8]] = []
    var reply: ([UInt8]) -> [UInt8]? = { _ in nil }

    func write(_ bytes: [UInt8]) throws {
        for case .frame(let f, _) in assembler.append(bytes) where f.type != .ack {
            sent.append(f.payload)
            if dropAcks > 0 { dropAcks -= 1; continue }
            var out = MDRFrame(type: .ack, sequence: 1 - f.sequence, payload: []).encoded()
            if let answer = reply(f.payload) { out += MDRFrame(type: .dataMdr, sequence: 0, payload: answer).encoded() }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.delegate?.transport(self, didReceive: out) } }
        }
    }
    func close() {}
}

@MainActor @Test func linkRetriesLostAcknowledgementAndGetsReply() async throws {
    let fake = FakeTransport()
    fake.dropAcks = 1
    fake.reply = { $0 == [0xE6, 0x01] ? [0xE7, 0x01, 0x01] : nil }
    let link = MDRLink(transport: fake)
    link.ackTimeout = 0.05
    let answer = try await link.request([0xE6, 0x01], expect: .init(.dataMdr, 0xE7, 0x01))
    #expect(answer == [0xE7, 0x01, 0x01])
    #expect(fake.sent.count == 2)
}

@MainActor @Test func linkClosesWhenHeadsetStopsAcknowledging() async {
    let fake = FakeTransport()
    fake.dropAcks = 99
    let link = MDRLink(transport: fake)
    link.ackTimeout = 0.02
    await #expect(throws: (any Error).self) { try await link.send([0xE8, 0x01, 0x01]) }
    #expect(link.isClosed)
}

@Test func bestSoundWritesOnlyDifferencesAndUndoes() throws {
    let start = try capturedState()
    let changes = SoundSnapshot.bestSoundChanges(from: start)
    #expect(changes.count == 2 && !changes.contains { $0.reconnects })
    let improved = changes.reduce(start) { $1.applied(to: $0) }
    #expect(SoundSnapshot.bestSoundChanges(from: improved).isEmpty)
    let snapshot = SoundSnapshot(noise: start.noise, dsee: start.dsee, priority: start.priority, mic: .system)
    #expect(snapshot.restoreChanges(from: improved).reduce(improved) { $1.applied(to: $0) } == start)
}

@Test func micGuardOnlyReplacesTheHeadsetMic() {
    let headset = InputDevice(id: 1, name: "WH-1000XM5", transport: kAudioDeviceTransportTypeBluetooth)
    let builtIn = InputDevice(id: 2, name: "MacBook Pro Microphone", transport: kAudioDeviceTransportTypeBuiltIn)
    let usb = InputDevice(id: 3, name: "USB Mic", transport: kAudioDeviceTransportTypeUSB)
    let all = [usb, headset, builtIn]
    func pick(_ current: InputDevice?, _ choice: MicChoice, lid: Bool = false, chosen: Bool = false, from devices: [InputDevice]? = nil) -> InputDevice? {
        InputDevice.replacement(for: current, among: devices ?? all, choice: choice, lidClosed: lid, justChosen: chosen)
    }
    #expect(pick(headset, .automatic) == builtIn)
    #expect(pick(builtIn, .automatic) == nil)
    #expect(pick(builtIn, .automatic, lid: true) == headset)
    #expect(pick(headset, .automatic, lid: true) == nil)
    #expect(pick(headset, .automatic, from: [usb, headset]) == nil)
    #expect(pick(headset, .mac, lid: true) == builtIn)
    #expect(pick(builtIn, .headphones) == headset)
    #expect(pick(builtIn, .headphones, from: [usb, builtIn]) == nil)
    #expect(pick(headset, .system) == nil)
    // A mic picked elsewhere stays until the person chooses again in the app.
    #expect(pick(usb, .automatic) == nil && pick(usb, .headphones) == nil)
    #expect(pick(usb, .headphones, chosen: true) == headset)
}

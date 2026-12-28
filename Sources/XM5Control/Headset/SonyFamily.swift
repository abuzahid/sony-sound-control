import Foundation

/// Sony changed its control protocol between generations. Each has its own Bluetooth service.
enum SonyFamily: Equatable, Sendable {
    case v1, v2

    /// The 1000X line, over-ear and earbuds. Matching on the name leaves other Sony audio devices alone.
    static func isSupported(name: String?) -> Bool { name?.contains("1000X") == true }

    /// "WH-1000XM4" becomes "XM4", for the large title.
    static func shortName(_ model: String?) -> String {
        guard let model, let x = model.range(of: "1000X") else { return "XM" }
        let generation = model[x.upperBound...]
        return generation.isEmpty ? "1000X" : "X\(generation)"
    }
}

/// What to ask, based only on the functions the headset lists.
extension HeadsetState {
    func has(_ function: UInt8) -> Bool { functions.contains(function) }

    var noiseSelector: UInt8? {
        switch family {
        case .v1: has(0x62) ? 0x02 : nil
        case .v2: has(0x6D) ? 0x19 : has(0x6B) ? 0x17 : has(0x67) ? 0x22 : nil
        }
    }

    var equalizerSelector: UInt8? {
        switch family {
        case .v1: has(0x51) ? 0x01 : has(0x53) ? 0x03 : nil
        case .v2: has(0x50) ? 0x00 : has(0x52) ? 0x02 : has(0x53) ? 0x03 : has(0x57) ? 0x04 : nil
        }
    }

    var powerOffSelector: UInt8? {
        switch family {
        case .v1: has(0xF4) ? 0x04 : nil
        case .v2: has(0x25) ? 0x05 : has(0x24) ? 0x04 : nil
        }
    }

    /// Turns the headset off, on models that allow it.
    var powerOffCommand: [UInt8]? {
        switch family {
        case .v1: has(0x21) ? [0x22, 0x00, 0x01] : nil
        case .v2: has(0x23) ? [0x24, 0x03, 0x01] : nil
        }
    }

    var playbackRead: [UInt8]? {
        switch family {
        case .v1: has(0xA1) ? [0xA2, 0x01] : nil
        case .v2: has(0xA1) || has(0xA2) || has(0xA3) || has(0xA4) ? [0xA2, 0x01] : nil
        }
    }

    /// Which form of the listening level request the model answers.
    var levelType: UInt8? { family == .v2 ? [(0x50, 0x00), (0x52, 0x02), (0x51, 0x01), (0x53, 0x03)].first { moreFunctions.contains($0.0) }?.1 : nil }

    var volumeRead: [UInt8]? { playbackRead == nil ? nil : family == .v1 ? [0xA6, 0x01, 0x20] : [0xA6, 0x20] }

    /// Routes the headset's confirmation prompts to this app.
    var promptRequest: [UInt8]? {
        switch family {
        case .v1: [0x94, 0x01, 0x00]
        case .v2: has(0x90) ? [0x94, 0x00, 0x00] : nil
        }
    }

    /// Values the headset does not always announce when they change.
    var refreshReads: [[UInt8]] {
        var reads: [[UInt8]] = []
        switch family {
        case .v1:
            if has(0x11) { reads.append([0x10, 0x00]) }
            if has(0x15) { reads.append([0x10, 0x01]) }
            if has(0x13) { reads.append([0x18, 0x00]) }
        case .v2:
            if has(0x20) { reads.append([0x22, 0x00]) } else if has(0x28) { reads.append([0x22, 0x08]) }
            if has(0x21) { reads.append([0x22, 0x01]) } else if has(0x29) { reads.append([0x22, 0x09]) }
            if has(0x12) { reads.append([0x12, 0x02]) }
        }
        return reads + [playbackRead, volumeRead].compactMap { $0 }
    }

    var startupReads: [[UInt8]] {
        var reads: [[UInt8]] = [[0x04, 0x01], [0x04, 0x02]]
        if let eq = equalizerSelector { reads += [[0x50, eq, 0x01], [0x52, eq], [0x56, eq]] }
        if let noise = noiseSelector { reads += family == .v1 ? [[0x60, noise], [0x66, noise]] : [[0x66, noise]] }
        for slot: UInt8 in [0xD1, 0xD2, 0xD3, 0xD4] where has(slot) { reads += [[0xD0, slot, 0x01], [0xD6, slot]] }
        switch family {
        case .v1:
            if has(0xE1) { reads.append([0xE6, 0x01]) }
            if has(0xE2) { reads += [[0xE0, 0x02], [0xE6, 0x02]] }
            if has(0xF3) { reads.append([0xF6, 0x03]) }
            if has(0xF4) { reads += [[0xF0, 0x04], [0xF6, 0x04]] }
            if has(0xF5) { reads += [[0xF6, 0x05], [0xFA, 0x05]] }
        case .v2:
            if has(0xE1) { reads.append([0xE6, 0x00]) }
            if has(0xE2) { reads += [[0xE0, 0x01], [0xE6, 0x01]] }
            if has(0xF1) { reads.append([0xF6, 0x01]) }
            if let power = powerOffSelector { reads += [[0x20, power], [0x26, power]] }
            if has(0xFC) { reads += [[0xF6, 0x0C], [0xFA, 0x0C]] }
        }
        if family == .v2, has(0x69) { reads.append([0x66, 0x30]) }
        return reads + refreshReads
    }

    /// A reply is the request's command plus one, normally with the same selector.
    func reply(to request: [UInt8]) -> MDRLink.Matcher {
        let command = request[0] + 1
        if request[0] <= 0x02 || request[0] == 0x06 || (family == .v1 && request[0] == 0x18) { return .init(.dataMdr, command) }
        if family == .v1, request[0] == 0xA6 { return .init(.dataMdr, command, request[1], detail: request[2]) }
        return .init(.dataMdr, command, request[1])
    }
}

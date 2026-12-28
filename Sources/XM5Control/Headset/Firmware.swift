import Foundation

/// Compares the headset's firmware with the version this app was tested on. It never installs firmware:
/// Sony documents only its own phone app for that, and a failed write can make the headset unusable.
enum FirmwareCheck: Equatable, Sendable {
    case tested, older, newer, unknown, otherModel

    static let testedModel = "WH-1000XM5"
    static let testedVersion = "2.5.1"
    static let updatePage = URL(string: "https://www.sony.com/electronics/support/wireless-headphones-bluetooth-headphones/wh-1000xm5/downloads")!

    init(_ version: String?, model: String? = testedModel) {
        guard model == Self.testedModel else { self = .otherModel; return }
        guard let version, let found = Self.parts(version), let tested = Self.parts(Self.testedVersion) else { self = .unknown; return }
        self = found == tested ? .tested : found.lexicographicallyPrecedes(tested) ? .older : .newer
    }

    private static func parts(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count <= 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 } + Array(repeating: 0, count: 3 - parts.count)
    }

    var detail: String {
        switch self {
        case .tested: "This is the version the app was tested with."
        case .older: "The app was tested with \(Self.testedVersion), so some settings may not work. Update with Sony's Sound Connect app on your phone."
        case .newer: "Newer than \(Self.testedVersion), the version the app was tested with. Most settings should still work."
        case .otherModel: "The app was tested on the \(Self.testedModel), not on this model."
        case .unknown: "The app could not read this version. It was tested with \(Self.testedVersion)."
        }
    }
}

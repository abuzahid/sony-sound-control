import Foundation

/// `xm5control://` links, for Apple Shortcuts, Raycast and scripts.
enum LinkCommand: Equatable, Sendable {
    case scene(String), noise(NoiseMode), switchSource, undoScene

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "xm5control", let host = url.host?.lowercased() else { return nil }
        let value = url.pathComponents.dropFirst().first ?? ""
        switch (host, value.lowercased()) {
        case ("scene", "undo"): self = .undoScene
        case ("scene", let name) where !name.isEmpty: self = .scene(value)
        case ("noise", "cancelling"): self = .noise(.noiseCancelling)
        case ("noise", "ambient"): self = .noise(.ambient)
        case ("noise", "off"): self = .noise(.off)
        case ("source", "switch"): self = .switchSource
        default: return nil
        }
    }
}

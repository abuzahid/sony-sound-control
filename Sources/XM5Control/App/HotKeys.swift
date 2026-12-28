import AppKit
import Carbon.HIToolbox
import Observation

/// A key combination that works from any app.
struct KeyCombo: Codable, Equatable, Hashable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32
    var key: String

    var title: String {
        (modifiers & UInt32(controlKey) != 0 ? "⌃" : "") + (modifiers & UInt32(optionKey) != 0 ? "⌥" : "")
            + (modifiers & UInt32(shiftKey) != 0 ? "⇧" : "") + (modifiers & UInt32(cmdKey) != 0 ? "⌘" : "") + key
    }

    init(keyCode: UInt32, modifiers: UInt32, key: String) { self.keyCode = keyCode; self.modifiers = modifiers; self.key = key }

    /// Nil unless Control, Option or Command is held, because a plain letter would stop working everywhere else.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags, code = Int(event.keyCode)
        var carbon = 0
        if flags.contains(.control) { carbon |= controlKey }
        if flags.contains(.option) { carbon |= optionKey }
        if flags.contains(.command) { carbon |= cmdKey }
        let isFunctionKey = Self.names[code]?.hasPrefix("F") == true
        guard carbon != 0 || isFunctionKey else { return nil }
        if flags.contains(.shift) { carbon |= shiftKey }
        let key = Self.names[code] ?? event.charactersIgnoringModifiers?.uppercased() ?? ""
        guard !key.isEmpty else { return nil }
        self.init(keyCode: UInt32(code), modifiers: UInt32(carbon), key: key)
    }

    private static let names: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
}

/// Registers the shortcuts with macOS. This needs no Accessibility permission.
@MainActor
@Observable
final class HotKeys {
    static let noise = "noise", source = "source"
    static func scene(_ id: UUID) -> String { "scene-\(id.uuidString)" }

    private(set) var combos: [String: KeyCombo]
    /// Actions whose shortcut another app already holds.
    private(set) var refused: Set<String> = []
    @ObservationIgnored var perform: (String) -> Void = { _ in }

    @ObservationIgnored private var registered: [UInt32: (ref: EventHotKeyRef, action: String)] = [:]
    @ObservationIgnored private var nextID: UInt32 = 1
    @ObservationIgnored private var handler: EventHandlerRef?

    init(stores: Bool = true) {
        let data = stores ? UserDefaults.standard.data(forKey: "shortcuts") : nil
        combos = data.flatMap { try? JSONDecoder().decode([String: KeyCombo].self, from: $0) } ?? [:]
    }

    func start() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard let context else { return noErr }
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { if let action = keys.registered[id.id]?.action { keys.perform(action) } }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        register()
    }

    func set(_ combo: KeyCombo?, for action: String) {
        // One combination can do only one thing, so the newest choice keeps it.
        if let combo { combos = combos.filter { $0.value.keyCode != combo.keyCode || $0.value.modifiers != combo.modifiers } }
        combos[action] = combo
        UserDefaults.standard.set(try? JSONEncoder().encode(combos), forKey: "shortcuts")
        register()
    }

    /// While a new shortcut is recorded, the existing ones must reach the recorder instead of firing.
    func suspend() {
        registered.values.forEach { UnregisterEventHotKey($0.ref) }
        registered = [:]
    }

    func register() {
        guard handler != nil else { return }
        suspend()
        var failed: Set<String> = []
        for (action, combo) in combos {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x584D_3543, id: nextID)
            if RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                registered[nextID] = (ref, action)
            } else { failed.insert(action) }
            nextID += 1
        }
        refused = failed
    }
}

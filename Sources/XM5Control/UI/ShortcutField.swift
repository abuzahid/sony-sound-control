import AppKit
import SwiftUI

/// Click, then press the keys. Escape cancels and Delete clears.
struct ShortcutField: View {
    let keys: HotKeys
    let action: String
    @State private var monitor: Any?
    @State private var needsModifier = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            HStack(spacing: 6) {
                Button(monitor == nil ? keys.combos[action]?.title ?? "Set shortcut" : "Press the keys…") { monitor == nil ? record() : stop() }
                    .accessibilityHint("Press Escape to cancel or Delete to remove the shortcut")
                if monitor == nil, keys.combos[action] != nil {
                    Button { keys.set(nil, for: action) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove shortcut")
                }
            }
            if needsModifier {
                Text("Include Control, Option or Command.").font(.caption).foregroundStyle(.secondary)
            } else if keys.refused.contains(action) {
                Text("Another app uses these keys.").font(.caption).foregroundStyle(.orange)
            }
        }
        .onDisappear(perform: stop)
    }

    private func record() {
        keys.suspend()
        needsModifier = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            if event.keyCode == 51 { stop(); keys.set(nil, for: action); return nil }
            guard let combo = KeyCombo(event) else { needsModifier = true; return nil }
            stop()
            keys.set(combo, for: action)
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        needsModifier = false
        keys.register()
    }
}

import AppKit
import SwiftUI

@main
struct XM5ControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuPanel(model: .shared)
        } label: {
            Image(systemName: "headphones")
            if let battery = AppModel.shared.headset.state.battery, AppModel.shared.headset.isConnected { Text("\(battery)%") }
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static weak var current: AppDelegate?
    private var window: NSWindow?

    static func showWindow() { current?.showWindow() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.current = self
        let arguments = CommandLine.arguments
        if let i = arguments.firstIndex(of: "--snapshot"), i + 1 < arguments.count {
            Task { await Snapshots.write(to: URL(fileURLWithPath: arguments[i + 1])); exit(0) }
            return
        }
        if let i = arguments.firstIndex(of: "--check"), i + 1 < arguments.count {
            Task { exit(await HardwareCheck.run(output: URL(fileURLWithPath: arguments[i + 1]), reconnects: arguments.contains("--reconnects"), powerOff: arguments.contains("--power-off"),
                                              handoff: arguments.contains("--handoff"), scenes: arguments.contains("--scenes"))) }
            return
        }
        AppModel.shared.start()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin { showWindow() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for command in urls.compactMap(LinkCommand.init) { Task { await AppModel.shared.run(command) } }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func showWindow() {
        if window == nil {
            let new = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 640),
                               styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            new.title = "XM5 Control"
            new.titleVisibility = .hidden
            new.titlebarAppearsTransparent = true
            new.isReleasedWhenClosed = false
            new.contentMinSize = NSSize(width: 780, height: 560)
            new.contentView = NSHostingView(rootView: MainView(model: .shared))
            new.center()
            new.setFrameAutosaveName("main")
            new.delegate = self
            window = new
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// Closing the window leaves the app in the menu bar, without a Dock icon.
    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }
}

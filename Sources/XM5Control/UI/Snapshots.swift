import AppKit
import SwiftUI

/// `--snapshot DIR`: renders the real views with sample data, for checking the design without a headset.
@MainActor
enum Snapshots {
    static func write(to folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = AppModel()
        var demo = HeadsetState()
        demo.model = "WH-1000XM5"; demo.firmware = "2.5.1"; demo.battery = 50; demo.codec = 2
        demo.noise = NoiseControl(mode: .ambient, ambientLevel: 12, voiceFocus: true)
        demo.presets = [0, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0xA0, 0xA1, 0xA2]
        demo.equalizer = Equalizer(preset: 0xA0, clearBass: 3, bands: [2, -1, -3, 1, 5])
        demo.dsee = false; demo.priority = .soundQuality; demo.speakToChat = true
        demo.chatSensitivity = .auto; demo.chatTimeout = .standard; demo.pauseWhenRemoved = true; demo.autoPowerOff = .whenTakenOff
        demo.settingSlots = [HeadsetState.multipointKey: 0xD2]
        demo.settingValues = [0xD2: false]

        await render(MainView(model: model), "waiting", 860, 640, false, folder)
        model.headset.loadDemo(demo)
        model.idle.loadDemo()
        demo.firmware = "2.4.1"
        model.headset.loadDemo(demo)
        await render(MainView(model: model, page: .headset), "headset-old-firmware", 860, 700, false, folder)
        demo.firmware = "2.5.1"
        model.headset.loadDemo(demo)
        for dark in [false, true] {
            for page in MainView.Page.allCases {
                await render(MainView(model: model, page: page), "\(page)-\(dark ? "dark" : "light")", 860, page == .sound ? 860 : 700, dark, folder)
            }
            await render(MenuPanel(model: model).background(Color(nsColor: .windowBackgroundColor)), "menu-\(dark ? "dark" : "light")", 310, 460, dark, folder)
        }
    }

    private static func render(_ view: some View, _ name: String, _ width: CGFloat, _ height: CGFloat, _ dark: Bool, _ folder: URL) async {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(250))
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        }
        window.orderOut(nil)
    }
}

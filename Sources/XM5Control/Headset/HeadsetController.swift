import AppKit
import CoreBluetooth
import IOBluetooth
import Observation

/// Owns the connection. The UI reads `shown` (including changes still on their way) and calls `perform`.
@MainActor
@Observable
final class HeadsetController {
    enum Phase: Equatable {
        case starting, bluetoothOff, bluetoothDenied, waiting, connecting, connected
        case failed(String)
    }

    private(set) var phase: Phase = .starting
    private(set) var state = HeadsetState()
    private(set) var shown = HeadsetState()
    private(set) var message: String?

    @ObservationIgnored private var link: MDRLink?
    @ObservationIgnored private var bluetooth: BluetoothPermission?
    @ObservationIgnored private var supervisor: Task<Void, Never>?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var pending: [HeadsetChange] = []
    @ObservationIgnored private var inFlight: HeadsetChange?
    @ObservationIgnored private var restartExpectedUntil = Date.distantPast
    @ObservationIgnored private var retryAfter = Date.distantPast
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var messageTask: Task<Void, Never>?

    var isConnected: Bool { phase == .connected }

    /// This Mac, as the headset lists it.
    @ObservationIgnored private(set) lazy var macAddress: String? =
        IOBluetoothHostController.default()?.addressAsString()?.uppercased().replacingOccurrences(of: "-", with: ":")

    // MARK: Connection

    func start() {
        guard supervisor == nil else { return }
        bluetooth = BluetoothPermission()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryNow() }
        }
        // One loop covers first connection, headset power cycles, sleep, and restarts after a setting change.
        supervisor = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                await self?.superviseOnce(refresh: ticks % 20 == 19)
                ticks += 1
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func retryNow() {
        retryAfter = .distantPast
        failures = 0
    }

    private func superviseOnce(refresh: Bool) async {
        switch bluetooth?.state {
        case .poweredOn: break
        case .poweredOff: drop(); phase = .bluetoothOff; return
        case .unauthorized: drop(); phase = .bluetoothDenied; return
        default: return
        }
        if link != nil {
            if refresh, isConnected { for payload in state.refreshReads { _ = try? await query(payload) } }
            return
        }
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        guard let device = devices.first(where: { $0.isConnected() && SonyFamily.isSupported(name: $0.name) }) else {
            if Date() > restartExpectedUntil { phase = .waiting }
            return
        }
        guard Date() > retryAfter else { return }
        await connect(device)
    }

    private func connect(_ device: IOBluetoothDevice) async {
        phase = .connecting
        do {
            let transport = try await RFCOMMTransport.open(device: device, allowBasebandConnect: false)
            let link = MDRLink(transport: transport)
            self.link = link
            state = HeadsetState()
            state.family = transport.family
            link.onFrame = { [weak self] in self?.receive($0) }
            link.onClose = { [weak self] error in self?.linkClosed(error) }
            let hello = try await query([0x00, 0x00])
            try await query([0x06, 0x00])
            guard !state.functions.isEmpty else { throw UnsupportedHeadset() }
            if let request = state.promptRequest { try await link.send(request) }
            for payload in state.startupReads {
                do { try await query(payload) } catch MDRLink.LinkError.replyTimeout { continue }
            }
            if state.family == .v2, hello.byte(7) == 0x00 { try await readDevices(link) }
            shown = state
            failures = 0
            restartExpectedUntil = .distantPast
            phase = .connected
        } catch {
            link?.close()
            link = nil
            failures += 1
            retryAfter = Date().addingTimeInterval(min(60, pow(2, Double(failures))))
            phase = failures < 3 ? .connecting : .failed(error.localizedDescription)
        }
    }

    struct UnsupportedHeadset: LocalizedError {
        var errorDescription: String? { "These headphones did not list any settings." }
    }

    /// Sends a "get" and waits for its reply. `receive` updates the state.
    @discardableResult
    private func query(_ payload: [UInt8], timeout: TimeInterval = 2.5) async throws -> [UInt8] {
        guard let link else { throw MDRLink.LinkError.closed }
        return try await link.request(payload, expect: state.reply(to: payload), timeout: timeout)
    }

    private func readDevices(_ link: MDRLink) async throws {
        do {
            _ = try await link.request([0x06, 0x00], table: .dataMdrNo2, expect: .init(.dataMdrNo2, 0x07))
            guard !state.moreFunctions.isDisjoint(with: [0x30, 0x32, 0x33]) else { return }
            let type: UInt8 = state.moreFunctions.isDisjoint(with: [0x32, 0x33]) ? 0x00 : 0x02
            _ = try await link.request([0x36, type], table: .dataMdrNo2, expect: .init(.dataMdrNo2, 0x37, type))
        } catch MDRLink.LinkError.replyTimeout { return }
    }

    /// Moves the sound to `device`. The one playing now is paused first, so the two never overlap.
    func switchSource(to device: LinkedDevice, quietly: Bool = false) async {
        guard isConnected, let link, state.canSwitchSource, state.source != device else { return }
        do {
            if state.isPlaying == true { try await link.send([0xA4, 0x01, 0x00, 0x01]) }
            let reply = try await link.request([0x3C, 0x01] + Array(device.address.utf8), table: .dataMdrNo2, expect: .init(.dataMdrNo2, 0x3D, 0x01))
            switch reply.byte(2) {
            case 0x00: state.sourceSlot = device.slot
            case _ where quietly: break
            case 0x02: show("The headphones can't switch during a call.")
            case 0x03: show("\(device.name) has no sound connection to the headphones.")
            default: show("The headphones did not switch to \(device.name).")
            }
            if inFlight == nil && pending.isEmpty { shown = state }
        } catch {
            if isConnected, !quietly { show("The headphones did not switch to \(device.name). \(error.localizedDescription)") }
        }
    }

    func refreshPlayback() async {
        if isConnected, let playback = state.playbackRead { _ = try? await query(playback, timeout: 1) }
    }

    func refreshLevel() async {
        guard isConnected, let link, let type = state.levelType else { return }
        _ = try? await link.request([0x5A, type], table: .dataMdrNo2, expect: .init(.dataMdrNo2, 0x5B, type), timeout: 1)
    }

    private func linkClosed(_ error: Error) {
        drop()
        phase = Date() < restartExpectedUntil ? .connecting : .waiting
    }

    private func drop() {
        link?.close()
        link = nil
        pending.removeAll()
        shown = state
    }

    private func receive(_ frame: MDRFrame) {
        if frame.type == .dataMdr, frame.payload.count >= 4, frame.payload[0] == 0x99 {
            answerPrompt(group: frame.payload[1], type: frame.payload[2], needsAnswer: frame.payload[3] == 0x01)
        }
        try? state.apply(frame)
        if inFlight == nil && pending.isEmpty { shown = state }
    }

    /// The headset asks before it restarts its link. The person already agreed in the app, so accept,
    /// but only for a change that is in progress.
    private func answerPrompt(group: UInt8, type: UInt8, needsAnswer: Bool) {
        guard needsAnswer, inFlight?.reconnects == true, let link else { return }
        Task { try? await link.send([0x98, group, type, 0x01]) }
    }

    // MARK: Changes

    func perform(_ change: HeadsetChange) {
        guard isConnected else { return }
        pending.removeAll { $0.key == change.key }
        pending.append(change)
        shown = change.applied(to: shown)
        guard worker == nil else { return }
        worker = Task { [weak self] in
            while let self, !self.pending.isEmpty { await self.run(self.pending.removeFirst()) }
            self?.worker = nil
        }
    }

    /// Resolves once every requested change has been written and read back.
    func settle() async { await worker?.value }

    private func run(_ change: HeadsetChange) async {
        inFlight = change
        if change.reconnects { restartExpectedUntil = Date().addingTimeInterval(45) }
        do {
            guard let link else { throw MDRLink.LinkError.closed }
            let writes = change.writes(state)
            guard !writes.isEmpty, let read = change.read(state) else {
                show("These headphones have no setting for \(change.title).")
                inFlight = nil
                if pending.isEmpty { shown = state }
                return
            }
            for payload in writes { try await link.send(payload) }
            // Reading back is what makes the app honest: it shows what the headset did, not what we asked for.
            var confirmed = false
            for attempt in 0..<4 where !confirmed {
                if attempt > 0 { try await Task.sleep(for: .milliseconds(150)) }
                try await query(read, timeout: change.reconnects ? 20 : 2.5)
                confirmed = change.isConfirmed(by: state)
            }
            if !confirmed, !pending.contains(where: { $0.key == change.key }) {
                show("The headphones did not accept the change to \(change.title).")
            }
        } catch {
            if !change.reconnects { show("\(change.title) was not changed. \(error.localizedDescription)") }
        }
        inFlight = nil
        if pending.isEmpty { shown = state }
    }

    /// Asks for playback once more right before acting, so music or a call that just started is never cut off.
    func turnOffIfSilent() async {
        guard isConnected, let link, let playback = state.playbackRead, let off = state.powerOffCommand else { return }
        do {
            try await query(playback)
            guard !state.isInUse, !AudioHardware.headsetInUse() else { return }
            try await link.send(off)
        } catch {
            // The link can close before the acknowledgement arrives; that is the headset turning off.
            if isConnected { show("The headphones could not be turned off. \(error.localizedDescription)") }
        }
    }

    func setSetting(_ key: String, _ on: Bool) {
        guard let slot = state.settingSlots[key] else { return }
        perform(.setting(key: key, slot: slot, on: on))
    }

    func show(_ text: String) {
        message = text
        messageTask?.cancel()
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self?.message = nil }
        }
    }

    func dismissMessage() { message = nil }

    /// Fills the UI for design snapshots without touching Bluetooth.
    func loadDemo(_ demo: HeadsetState) {
        state = demo
        shown = demo
        phase = .connected
    }
}

/// Asks for Bluetooth access and tracks whether the radio is on.
@MainActor
private final class BluetoothPermission: NSObject, CBCentralManagerDelegate {
    private var manager: CBCentralManager!
    private(set) var state: CBManagerState = .unknown

    override init() {
        super.init()
        manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let new = central.state
        MainActor.assumeIsolated { state = new }
    }
}

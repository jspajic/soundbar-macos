import AppKit
import Foundation
import IOBluetooth
import Observation
import os

/// Owns the Bluetooth connection to the earbuds and the latest known state.
/// The UI reads `status` / `state` and calls the `set…` methods.
///
/// Lifecycle (all automatic):
///
///   find paired "soundcore…" device
///     → earbuds connect to the Mac (notification) → open RFCOMM "soundcore"
///     → ask for state (01 01) + read the on/off switches (41 07 / 41 08)
///     → re-ask every 60 s, and right after each change
///   case lid closes → channel drops → wait for the earbuds to come back
///   app quits → close the channel cleanly
///
/// Writes are "optimistic + confirmed": the UI updates immediately, then we
/// re-read the state, so what you see is what the earbuds report. That matters
/// because the earbuds ACK some values they then ignore (PR #414).
///
/// Threading: the app's default actor isolation is MainActor, so this whole
/// class runs on the main thread — as do IOBluetooth's callbacks.
@Observable
final class EarbudsController: NSObject {

    enum Status: Equatable {
        case noPairedDevice        // nothing named "soundcore…" is paired
        case earbudsAway           // paired, but not connected to this Mac
        case connecting
        case connected
        case failed(String)
    }

    private(set) var status: Status = .earbudsAway
    private(set) var deviceName: String?
    private(set) var state: DeviceState?
    /// Short message for the UI when a change wasn't confirmed.
    private(set) var warning: String?
    private(set) var log: [String] = []
    /// Last real case reading (the case is silent while the buds are out of
    /// it). Kept across launches so the UI can show it dimmed.
    private(set) var lastCaseBattery: (level: Int, date: Date)? = {
        let d = UserDefaults.standard
        guard let date = d.object(forKey: "lastCaseBatteryDate") as? Date else { return nil }
        return (d.integer(forKey: "lastCaseBatteryLevel"), date)
    }()

    // MARK: Private connection state

    private var device: IOBluetoothDevice?
    private var channel: IOBluetoothRFCOMMChannel?
    private var reader = PacketReader()
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotification: IOBluetoothUserNotification?
    private var pollTask: Task<Void, Never>?
    private var confirmTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    /// Commands we sent and are waiting to see answered (→ timeout warning).
    private var pendingAcks: [Command: Task<Void, Never>] = [:]
    private var openAttempts = 0
    private var didQuerySDP = false
    /// Set when the user pressed Disconnect, so we don't auto-reconnect.
    private var userDisconnected = false
    /// No change alerts right after connecting: the first reads would "change"
    /// whatever was left over from the last session.
    private var alertsMutedUntil = ContinuousClock.now
    /// Set when the channel opens; the "Connected" alert waits for the first
    /// state packet so it can show fresh battery levels.
    private var announceConnected = false

    private static let pollInterval: Duration = .seconds(60)
    private static let maxOpenAttempts = 3

    init(autoStart: Bool = true) {
        super.init()
        if autoStart { start() }
    }

    // MARK: - Lifecycle

    private func start() {
        if Demo.isEnabled {
            deviceName = Demo.deviceName
            state = Demo.state
            status = .connected
            write("Demo mode — no Bluetooth, changes only update the UI")
            return
        }

        // Hear about ANY Bluetooth device connecting, so we notice when the
        // earbuds come out of the case. The selector is called by name.
        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(bluetoothDeviceConnected(_:device:)))

        // Close the channel when the app quits, so the earbuds don't keep a
        // half-open session (that made the next connect fail before).
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeChannel() }
        }

        guard let found = Self.findPairedEarbuds() else {
            status = .noPairedDevice
            write("No paired device named “soundcore…” found")
            return
        }
        adopt(found)
        write("Found paired “\(found.name ?? "?")” — \(found.isConnected() ? "connected" : "waiting for it to connect")")
        if found.isConnected() { connect() } else { status = .earbudsAway }
    }

    /// The first paired device whose name contains "soundcore", preferring one
    /// that's currently connected.
    private static func findPairedEarbuds() -> IOBluetoothDevice? {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let soundcore = paired.filter { ($0.name ?? "").localizedCaseInsensitiveContains("soundcore") }
        return soundcore.first { $0.isConnected() } ?? soundcore.first
    }

    private func adopt(_ newDevice: IOBluetoothDevice) {
        device = newDevice
        deviceName = newDevice.name
        disconnectNotification?.unregister()
        disconnectNotification = newDevice.register(
            forDisconnectNotification: self,
            selector: #selector(bluetoothDeviceDisconnected(_:device:)))
    }

    @objc private func bluetoothDeviceConnected(_ note: IOBluetoothUserNotification, device connected: IOBluetoothDevice) {
        let isOurs = device.map { $0.addressString == connected.addressString }
            ?? (connected.name ?? "").localizedCaseInsensitiveContains("soundcore")
        guard isOurs else { return }
        adopt(connected)
        write("Earbuds connected to the Mac")
        userDisconnected = false
        // Give the earbuds a moment after the Bluetooth link comes up before
        // opening the control channel; immediately is often too early.
        scheduleConnect(after: .seconds(2))
    }

    @objc private func bluetoothDeviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        write("Earbuds disconnected from the Mac")
        // macOS sometimes reports the same disconnect twice: announce once.
        if status != .earbudsAway { announceConnection(.disconnected(deviceName)) }
        closeChannel()
        status = .earbudsAway
    }

    // MARK: - Connect / disconnect

    /// Opens the RFCOMM channel of the "soundcore" service (channel 15 on our
    /// earbuds, but we look it up by name in case it differs).
    func connect() {
        userDisconnected = false
        guard channel == nil else { return }
        guard let device else { status = .noPairedDevice; return }
        guard device.isConnected() else { status = .earbudsAway; return }

        guard let channelID = soundcoreChannelID(of: device) else {
            // macOS hasn't cached the service list yet — ask for it once, then
            // `sdpQueryComplete` calls connect() again.
            if !didQuerySDP {
                didQuerySDP = true
                status = .connecting
                write("Looking up the earbuds' services…")
                device.performSDPQuery(self)
            } else {
                status = .failed("The earbuds don't offer the Soundcore control service.")
            }
            return
        }

        status = .connecting
        openAttempts += 1
        write("Opening RFCOMM channel \(channelID) (attempt \(openAttempts))")
        // Async: returns at once; the result arrives in rfcommChannelOpenComplete.
        // (The Sync variant would freeze the menu for a few seconds.)
        var newChannel: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&newChannel, withChannelID: channelID, delegate: self)
        if result == kIOReturnSuccess, let newChannel {
            channel = newChannel   // keep it alive while it opens
        } else {
            openFailed(result)
        }
    }

    /// User-initiated disconnect (Developer panel). No auto-reconnect after it.
    func disconnect() {
        userDisconnected = true
        closeChannel()
        status = device?.isConnected() == true ? .failed("Disconnected.") : .earbudsAway
    }

    private func closeChannel() {
        pollTask?.cancel(); pollTask = nil
        confirmTask?.cancel(); confirmTask = nil
        reconnectTask?.cancel(); reconnectTask = nil
        pendingAcks.values.forEach { $0.cancel() }
        pendingAcks.removeAll()
        if let channel {
            channel.setDelegate(nil)
            channel.close()
        }
        channel = nil
        reader.reset()
    }

    private func scheduleConnect(after delay: Duration) {
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    private func channelOpened() {
        openAttempts = 0
        status = .connected
        warning = nil
        alertsMutedUntil = .now + .seconds(4)
        announceConnected = true
        write("✅ Connected")
        refresh()
        readSwitches()
        // `-SoundBarSelfTest YES` on the command line runs the self-test once
        // after connecting (used to test from Terminal without clicking).
        if UserDefaults.standard.bool(forKey: "SoundBarSelfTest") {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))  // let the reads arrive
                self?.runSelfTest()
            }
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.pollInterval)
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
    }

    private func openFailed(_ result: IOReturn) {
        channel = nil
        write("❌ Couldn't open the channel: \(hex(result))")
        if openAttempts < Self.maxOpenAttempts, device?.isConnected() == true {
            scheduleConnect(after: .seconds(2))
        } else {
            openAttempts = 0
            // The usual cause (PR #414 saw the same on Windows): another app —
            // typically the Soundcore phone app — is using the control channel.
            status = .failed("Couldn't reach the earbuds. Is the Soundcore app open on your phone? Close it and try again.")
        }
    }

    private func soundcoreChannelID(of device: IOBluetoothDevice) -> BluetoothRFCOMMChannelID? {
        let records = (device.services as? [IOBluetoothSDPServiceRecord]) ?? []
        for record in records where record.getServiceName() == "soundcore" {
            var channelID: BluetoothRFCOMMChannelID = 0
            if record.getRFCOMMChannelID(&channelID) == kIOReturnSuccess { return channelID }
        }
        return nil
    }

    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        if status == kIOReturnSuccess { connect() } else {
            self.status = .failed("Couldn't read the earbuds' services (\(hex(status))).")
        }
    }

    // MARK: - Reads

    /// Ask for the full state. Called on connect, every 60 s, after changes,
    /// and when the menu opens.
    func refresh() {
        send(Commands.stateRequest(), expectAnswer: false)
    }

    /// The on/off settings that aren't in the state packet. Each answers with
    /// `[id, 0|1]`. Sent a little apart so we don't flood the earbuds.
    private func readSwitches() {
        Task { [weak self] in
            for s in Switch.allCases where s.isReadable {
                try? await Task.sleep(for: .milliseconds(120))
                guard let self, self.channel != nil else { return }
                self.send(Commands.read(s), expectAnswer: false)
            }
        }
    }

    // MARK: - Writes (called by the UI)

    func setAmbientMode(_ mode: AmbientMode) { updateSoundMode { $0.ambient = mode } }
    func setNoiseCancellingMode(_ mode: NoiseCancellingMode) { updateSoundMode { $0.noiseCancelling = mode } }
    func setManualLevel(_ level: UInt8) { updateSoundMode { $0.manualLevel = level } }
    func setTransport(_ transport: TransportType) { updateSoundMode { $0.transport = transport } }

    /// All four sound-mode values go out together in one `06 81`.
    private func updateSoundMode(_ change: (inout SoundMode) -> Void) {
        guard var mode = state?.soundMode else { return }
        change(&mode)
        guard mode != state?.soundMode else { return }
        let old = state
        state?.soundMode = mode
        announceChanges(from: old, byUser: true)
        send(Commands.soundMode(mode))
        confirmSoon()
    }

    func setButton(_ key: ButtonKey, _ action: ButtonAction) {
        guard state?.buttons[key] != action else { return }
        state?.buttons[key] = action
        send(Commands.button(key, action))
        confirmSoon()
    }

    /// Applies a custom curve (this also switches the preset to "Custom").
    func setCustomEQ(_ gains: [Float]) {
        let old = state
        state?.customEQ = gains
        state?.eqPreset = .custom
        announceChanges(from: old, byUser: true)
        send(Commands.customEQ(gains))
        confirmSoon()
    }

    func setSwitch(_ s: Switch, _ on: Bool) {
        let old = state
        state?.switches[s] = on
        announceChanges(from: old, byUser: true)
        send(Commands.write(s, on))   // the echo confirms it (see handle)
        if s == .ldac || s == .easyChat { confirmSoon() }  // also in tag 27
    }

    func setAutoPowerOff(_ value: AutoPowerOff) {
        guard state?.autoPowerOff != value else { return }
        state?.autoPowerOff = value
        send(Commands.autoPowerOff(value))
        confirmSoon()
    }

    func setTouchSensitivity(_ value: TouchSensitivity) {
        guard state?.touchSensitivity != value else { return }
        state?.touchSensitivity = value
        send(Commands.touchSensitivity(value))
        confirmSoon()
    }

    /// Re-read the state shortly after a change. Debounced: several quick
    /// changes (e.g. dragging a slider) cause one refresh.
    private func confirmSoon(after delay: Duration = .milliseconds(600)) {
        confirmTask?.cancel()
        confirmTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    // MARK: - Change alerts

    /// Shows the on-screen alert for whatever changed between `old` and the
    /// current state, if the user's preference allows it.
    private func announceChanges(from old: DeviceState?, byUser: Bool) {
        guard let old, let new = state else { return }
        switch ChangeAlertPreference.current {
        case .off: return
        case .external: if byUser { return }
        case .all: break
        }
        guard byUser || ContinuousClock.now >= alertsMutedUntil else { return }
        if let alert = ChangeAlert.changes(from: old, to: new).first {
            ChangeHUD.shared.show(alert)
        }
    }

    /// Connected / disconnected. Shown unless alerts are off.
    private func announceConnection(_ alert: ChangeAlert) {
        guard ChangeAlertPreference.current != .off else { return }
        ChangeHUD.shared.show(alert)
    }

    // MARK: - Sending

    private func send(_ packet: SoundcorePacket, expectAnswer: Bool = true) {
        if Demo.isEnabled { return }  // UI already updated optimistically
        guard let channel, status == .connected else {
            write("⚠️ Not connected — dropped \(packet.command)")
            return
        }
        var bytes = packet.encoded()
        write("→ \(bytes.hex)")
        // writeSync wants a raw pointer + length (C-style API).
        // withUnsafeMutableBytes lends us a pointer to the array's memory
        // just for the duration of the closure.
        let result = bytes.withUnsafeMutableBytes { buffer in
            channel.writeSync(buffer.baseAddress, length: UInt16(buffer.count))
        }
        guard result == kIOReturnSuccess else {
            write("❌ write failed: \(hex(result))")
            warning = "Couldn't send to the earbuds."
            return
        }
        if expectAnswer { expectAck(for: packet.command) }
    }

    /// Writes are answered with the same command. No answer in 2 s → warn.
    /// (For the custom EQ a missing ACK is the only sign it wasn't applied.)
    private func expectAck(for command: Command) {
        pendingAcks[command]?.cancel()
        pendingAcks[command] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.pendingAcks[command] = nil
            self.write("⚠️ no answer to \(command)")
            self.warning = "The earbuds didn't confirm the last change."
        }
    }

    // MARK: - Receiving

    fileprivate func received(_ bytes: [UInt8]) {
        for output in reader.append(bytes) {
            switch output {
            case .packet(let packet): handle(packet)
            case .badChecksum(let raw): write("⚠️ checksum mismatch, dropped: \(raw.hex)")
            case .skippedGarbage(let raw): write("⚠️ skipped non-message bytes: \(raw.hex)")
            }
        }
    }

    private func handle(_ packet: SoundcorePacket) {
        pendingAcks.removeValue(forKey: packet.command)?.cancel()

        switch packet.command {
        case Commands.requestState:
            let new = DeviceState(stateBody: packet.body).keepingSwitches(from: state)
            let old = state
            if let old {
                let changes = TLV.diff(from: old.rawFields, to: new.rawFields)
                write(changes.isEmpty ? "← state (unchanged)" : "← state changed:")
                changes.forEach(write)
            } else {
                write("← state (\(packet.body.count) bytes):")
                TLV.dump(packet.body).forEach(write)
            }
            state = new
            if announceConnected {
                announceConnected = false
                announceConnection(.connected(deviceName, state: new))
            } else {
                announceChanges(from: old, byUser: false)
            }
            if let c = new.caseBattery {
                lastCaseBattery = (c.level, .now)
                UserDefaults.standard.set(c.level, forKey: "lastCaseBatteryLevel")
                UserDefaults.standard.set(Date.now, forKey: "lastCaseBatteryDate")
            }

        // Answers to our switch reads, and echoes of our switch writes:
        // both have the body [id, 0|1].
        case Commands.readTones, Commands.writeTones,
             Commands.readSwitches, Commands.writeSwitches:
            let family: Switch.Family =
                (packet.command == Commands.readTones || packet.command == Commands.writeTones) ? .tones : .switches
            guard packet.body.count >= 2, let s = Switch.from(family: family, id: packet.body[0]) else {
                write("← \(packet.command) \(packet.body.hex) (unrecognised)")
                return
            }
            let on = packet.body[1] != 0
            write("← \(s) = \(on)")
            if state == nil { state = DeviceState() }
            let old = state
            state?.switches[s] = on
            announceChanges(from: old, byUser: false)

        // The mode was changed on the earbuds: read the full state right away
        // instead of waiting for the next poll (that's what fires the alert).
        case Commands.soundModeChanged:
            write("← \(packet.command) \(packet.body.hex) (sound mode changed on the earbuds)")
            confirmSoon(after: .milliseconds(150))

        default:
            // ACKs for 06 81, 04 8c, 03 8a, 01 86, 04 85 … — confirmed by the
            // state re-read that confirmSoon() schedules.
            write("← \(packet.command) \(packet.body.isEmpty ? "ACK" : packet.body.hex)")
        }
    }

    fileprivate func channelClosedByRemote() {
        let wasConnected = status == .connected
        closeChannel()
        write("Channel closed")
        guard !userDisconnected, device?.isConnected() == true else {
            status = .earbudsAway
            return
        }
        // Earbuds still connected (e.g. after sleep): try again shortly.
        status = .connecting
        if wasConnected { scheduleConnect(after: .seconds(2)) }
    }

    // MARK: - Log

    func clearLog() { log.removeAll() }

    /// Also goes to the macOS unified log, so it's readable without Xcode:
    ///   log stream --predicate 'subsystem == "SoundBar"'   (or Console.app)
    private static let logger = Logger(subsystem: "SoundBar", category: "earbuds")

    private func write(_ line: String) {
        Self.logger.notice("\(line, privacy: .public)")
        log.append(line)
        if log.count > 800 { log.removeFirst(log.count - 800) }
    }

    // MARK: - Self-test

    private(set) var isSelfTesting = false

    /// Changes two settings, checks that the earbuds report the change, then
    /// puts everything back. Uses only writes confirmed in PR #414:
    /// sound mode (06 81, checked via state tag 36) and touch tone (41 87,
    /// checked via its echo and a 41 07 re-read).
    func runSelfTest() {
        guard !isSelfTesting, status == .connected, let original = state?.soundMode else {
            write("Self-test: needs a connection and a known sound mode")
            return
        }
        isSelfTesting = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isSelfTesting = false }
            var passed = 0, failed = 0
            @MainActor func check(_ name: String, _ ok: Bool) {
                if ok { passed += 1 } else { failed += 1 }
                self.write("Self-test \(ok ? "✅" : "❌") \(name)")
            }

            // 1. Sound mode: switch to a different mode, read back, restore.
            let target: AmbientMode = original.ambient == .transparency ? .normal : .transparency
            self.write("Self-test: sound mode \(original.ambient) → \(target)")
            self.setAmbientMode(target)
            try? await Task.sleep(for: .seconds(2))  // write + debounced re-read
            check("sound mode reads back as \(target)", self.state?.soundMode?.ambient == target)

            self.updateSoundMode { $0 = original }
            try? await Task.sleep(for: .seconds(2))
            check("sound mode restored to \(original.ambient)", self.state?.soundMode == original)

            // 2. Touch tone: flip, read back with 41 07, restore.
            if let tone = self.state?.switches[.touchTone] {
                self.write("Self-test: touch tone \(tone) → \(!tone)")
                self.setSwitch(.touchTone, !tone)
                try? await Task.sleep(for: .seconds(1))
                self.state?.switches[.touchTone] = nil          // forget, then re-read
                self.send(Commands.read(.touchTone), expectAnswer: false)
                try? await Task.sleep(for: .seconds(1))
                check("touch tone reads back as \(!tone)", self.state?.switches[.touchTone] == !tone)

                self.setSwitch(.touchTone, tone)
                try? await Task.sleep(for: .seconds(1))
                self.state?.switches[.touchTone] = nil
                self.send(Commands.read(.touchTone), expectAnswer: false)
                try? await Task.sleep(for: .seconds(1))
                check("touch tone restored to \(tone)", self.state?.switches[.touchTone] == tone)
            } else {
                self.write("Self-test: touch tone not reported by the earbuds — skipped")
            }

            self.write("Self-test finished: \(passed) passed, \(failed) failed")
        }
    }

    private func hex(_ value: IOReturn) -> String { String(format: "0x%08x", value) }
}

// MARK: - IOBluetooth channel callbacks (delivered on the main thread)

extension EarbudsController: IOBluetoothRFCOMMChannelDelegate {

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        guard rfcommChannel === channel else { return }
        if error == kIOReturnSuccess { channelOpened() } else { openFailed(error) }
    }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!,
                           data dataPointer: UnsafeMutableRawPointer!,
                           length dataLength: Int) {
        // The pointer is only valid during this call: copy the bytes out now.
        received([UInt8](UnsafeRawBufferPointer(start: dataPointer, count: dataLength)))
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        guard rfcommChannel === channel else { return }
        channelClosedByRemote()
    }
}

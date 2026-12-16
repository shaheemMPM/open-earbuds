import AppKit
import Combine
import Foundation
import IOBluetooth
import os

/// One noise control setting of a model, such as transparency.
struct NoiseMode: Equatable, Identifiable {
    let id: String
    let title: String
    /// SF Symbol names, first one available is used.
    let symbols: [String]
    /// Bytes sent to select this mode.
    let set: [UInt8]
    /// Byte patterns the earbuds report while in this mode. Noise cancellation
    /// lists one per strength level.
    let events: [[UInt8]]

    /// The first of the symbols this macOS version has.
    var symbol: String {
        symbols.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? "circle"
    }
}

/// One of the sound presets built into the earbuds, such as a bass boost.
struct SoundPreset: Equatable, Identifiable {
    /// The byte the earbuds use for this preset.
    let id: UInt8
    let title: String
}

/// An earbuds model that speaks the OPPO family control protocol.
struct NoiseModel: Equatable {
    let productID: String
    let name: String
    let modes: [NoiseMode]
    var presets: [SoundPreset] = []

    private static let realmePresets = [
        SoundPreset(id: 0x00, title: "Original"),
        SoundPreset(id: 0x01, title: "Deep Bass"),
        SoundPreset(id: 0x02, title: "Serenade"),
        SoundPreset(id: 0x03, title: "Clear Bass"),
    ]

    /// The protocol details and the values below were worked out by the BudsLink
    /// project (github.com/maniacx/BudsLink). Only the realme Buds Air8 has been
    /// tested with this app.
    static let known: [NoiseModel] = [
        realme("064812", "realme Buds Air 7"),
        realme("064C12", "realme Buds Air 7 Pro"),
        realme("066812", "realme Buds Air 8"),
        realme("051412", "realme Buds Wireless 5 ANC"),
        NoiseModel(productID: "200005", name: "realme Buds Wireless 3", modes: [
            cancellation(set: [0x08], events: [[0x08]]),
            transparency(set: [0x02], events: [[0x02]]),
            off(set: [0x01], events: [[0x01]]),
        ], presets: realmePresets),
        onePlus("065414", "OnePlus Buds 4", adaptive: true),
        onePlus("065C10", "OPPO Enco Air3 Pro", adaptive: false),
    ]

    private static func cancellation(set: [UInt8], events: [[UInt8]]) -> NoiseMode {
        NoiseMode(id: "cancellation", title: "Cancellation",
                  symbols: ["person.and.background.dotted", "ear"], set: set, events: events)
    }

    private static func transparency(set: [UInt8], events: [[UInt8]]) -> NoiseMode {
        NoiseMode(id: "transparency", title: "Transparency",
                  symbols: ["person.wave.2", "waveform"], set: set, events: events)
    }

    private static func off(set: [UInt8], events: [[UInt8]]) -> NoiseMode {
        NoiseMode(id: "off", title: "Off", symbols: ["circle.slash", "nosign"], set: set, events: events)
    }

    /// Cancellation levels are auto 0x20, low 0x04, mid 0x10 and high 0x08. Selecting it uses auto.
    private static func realme(_ productID: String, _ name: String) -> NoiseModel {
        NoiseModel(productID: productID, name: name, modes: [
            cancellation(set: [0x20], events: [[0x20], [0x04], [0x10], [0x08]]),
            transparency(set: [0x02], events: [[0x02]]),
            off(set: [0x01], events: [[0x01]]),
        ], presets: realmePresets)
    }

    private static func onePlus(_ productID: String, _ name: String, adaptive: Bool) -> NoiseModel {
        var modes = [
            cancellation(set: [0x80], events: [[0x80, 0x00], [0x40, 0x00], [0x20, 0x00], [0x10, 0x00]]),
            transparency(set: [0x04], events: [[0x00, 0x01]]),
            off(set: [0x01], events: [[0x08, 0x00]]),
        ]
        if adaptive {
            modes.insert(NoiseMode(id: "adaptive", title: "Adaptive", symbols: ["sparkles"],
                                   set: [0x00, 0x08], events: [[0x00, 0x08]]), at: 1)
        }
        // The Enco Air3 Pro has no preset list in BudsLink, so it gets none here.
        let presets = adaptive ? [
            SoundPreset(id: 0x00, title: "Original"),
            SoundPreset(id: 0x01, title: "Serenade"),
            SoundPreset(id: 0x02, title: "Bass"),
        ] : []
        return NoiseModel(productID: productID, name: name, modes: modes, presets: presets)
    }
}

/// Reads and sets the noise control mode and the sound preset over the earbuds' own control channel
/// (Bluetooth classic RFCOMM). The channel is only held open while the menu or
/// the settings window is showing.
///
/// A frame is: 0xAA, length (7 + payload), 0x00, 0x00, command (2 bytes, low first),
/// sequence, payload length (2 bytes, low first), payload.
final class NoiseController: NSObject, ObservableObject, IOBluetoothRFCOMMChannelDelegate {
    private enum Command {
        static let handshake: UInt16 = 0x0100
        static let productID: UInt16 = 0x0103
        static let mode: UInt16 = 0x010C
        static let preset: UInt16 = 0x010F
        static let event: UInt16 = 0x0204
        static let subscribe: UInt16 = 0x0205
        static let setMode: UInt16 = 0x0404
        static let setPreset: UInt16 = 0x0406
        static let presetEvent: UInt16 = 0x0504
        static let reply: UInt16 = 0x8000
    }
    private static let modeEvent: UInt8 = 0x03
    private static let serviceUUID: [UInt8] = [
        0x00, 0x00, 0x07, 0x9A, 0xD1, 0x02, 0x11, 0xE1, 0x9B, 0x23, 0x00, 0x02, 0x5B, 0x00, 0xA5, 0xA5,
    ]
    /// How long the channel stays open after the menu closes, so a last change gets through.
    private static let closeDelay: TimeInterval = 2

    /// The connected model, when it is one this app can control.
    @Published private(set) var model: NoiseModel?
    /// The id of the mode the earbuds are in, when known.
    @Published private(set) var current: String?
    /// The sound preset the earbuds are using, when known.
    @Published private(set) var preset: UInt8?
    /// A preset the earbuds reported that isn't in the model's list, such as one
    /// made in the phone app. It is kept so the user can go back to it.
    @Published private(set) var otherPreset: UInt8?
    /// True once the earbuds have answered and a change can be sent.
    @Published private(set) var ready = false
    /// The product id the earbuds reported, also for a model this app doesn't know.
    @Published private(set) var productID: String?
    /// Called after `cycle` with the mode it switched to, or nil when it couldn't switch.
    var onCycle: ((NoiseMode?) -> Void)?

    private var device: IOBluetoothDevice?
    private var channel: IOBluetoothRFCOMMChannel?
    private var wanted = false
    private var sequence: UInt8 = 0
    private var buffer: [UInt8] = []
    private var queue: [(command: UInt16, payload: [UInt8])] = []
    private var waiting = false
    private var replyTimeout: Timer?
    private var closeTimer: Timer?
    private var triedQuery = false
    private var cycleWhenReady = false
    private var cycleTimeout: Timer?
    private let log = Logger(subsystem: "com.shaheemmpm.OpenEarbuds", category: "noise")

    // MARK: Device

    /// Points the controller at the earbuds now being shown.
    func attach(_ next: IOBluetoothDevice) {
        guard next.addressString != device?.addressString else { return }
        detach()
        device = next
        triedQuery = false
        // Show the switch at once for earbuds that answered before.
        let defaults = UserDefaults.standard
        if let address = next.addressString, let saved = defaults.string(forKey: "noise.\(address).model") {
            productID = saved
            model = NoiseModel.known.first { $0.productID == saved }
            current = defaults.string(forKey: "noise.\(address).mode")
            preset = (defaults.object(forKey: "noise.\(address).preset") as? Int).map { UInt8(clamping: $0) }
            otherPreset = (defaults.object(forKey: "noise.\(address).otherPreset") as? Int).map { UInt8(clamping: $0) }
        }
        if wanted { open() }
    }

    func detach() {
        closeChannel()
        device = nil
        model = nil
        current = nil
        preset = nil
        otherPreset = nil
        productID = nil
    }

    // MARK: Channel

    /// Opens the channel, when the earbuds have one. Called when the menu opens.
    func open() {
        wanted = true
        connectChannel()
    }

    private func connectChannel() {
        closeTimer?.invalidate()
        closeTimer = nil
        guard channel == nil, let device else { return }
        let uuid = IOBluetoothSDPUUID(bytes: Self.serviceUUID, length: Self.serviceUUID.count)
        guard let record = device.getServiceRecord(for: uuid) else {
            // The service list may not be loaded yet. Ask for it once and try on the next open.
            if !triedQuery {
                triedQuery = true
                device.performSDPQuery(nil)
            }
            return
        }
        var channelID: BluetoothRFCOMMChannelID = 0
        guard record.getRFCOMMChannelID(&channelID) == kIOReturnSuccess else { return }
        var opened: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&opened, withChannelID: channelID, delegate: self)
        guard result == kIOReturnSuccess, let opened else {
            log.notice("open failed \(result)")
            return
        }
        channel = opened
    }

    /// Closes the channel shortly after the menu closes.
    func closeSoon() {
        wanted = false
        closeTimer?.invalidate()
        let timer = Timer(timeInterval: Self.closeDelay, repeats: false) { [weak self] _ in self?.closeChannel() }
        RunLoop.main.add(timer, forMode: .common)
        closeTimer = timer
    }

    private func closeChannel() {
        closeTimer?.invalidate()
        closeTimer = nil
        replyTimeout?.invalidate()
        replyTimeout = nil
        channel?.setDelegate(nil)
        channel?.close()
        channel = nil
        ready = false
        waiting = false
        queue = []
        buffer = []
    }

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        guard error == kIOReturnSuccess else {
            log.notice("open completed with \(error)")
            closeChannel()
            return
        }
        log.notice("channel open")
        // A change picked before the channel opened goes out after the setup.
        let pending = queue
        queue = [
            (Command.handshake, []),
            (Command.productID, []),
            (Command.mode, [0x01, 0x01]),
        ] + pending + [
            // Asks for mode changes made on the earbuds.
            (Command.subscribe, [0x01, Self.modeEvent]),
        ]
        sendNext()
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        log.notice("channel closed")
        channel = nil
        ready = false
        waiting = false
    }

    // MARK: Sending

    /// Switches the earbuds to a mode. The switch moves at once and the earbuds confirm it.
    func select(_ mode: NoiseMode) {
        current = mode.id
        queue.removeAll { $0.command == Command.setMode }
        queue.append((Command.setMode, [0x01, 0x01] + mode.set))
        if channel == nil { connectChannel() } else { sendNext() }
    }

    /// Switches the earbuds to one of their sound presets, by its byte.
    func select(preset next: UInt8) {
        preset = next
        queue.removeAll { $0.command == Command.setPreset }
        queue.append((Command.setPreset, [next]))
        if channel == nil { connectChannel() } else { sendNext() }
    }

    /// Moves to the next mode, for the keyboard shortcut. With the menu closed
    /// the channel is opened for a moment and closed again.
    func cycle() {
        guard device != nil else {
            onCycle?(nil)
            return
        }
        guard ready else {
            // The mode has to be read first: it may have been changed on the earbuds.
            cycleWhenReady = true
            connectChannel()
            cycleTimeout?.invalidate()
            let timer = Timer(timeInterval: 5, repeats: false) { [weak self] _ in
                guard let self, self.cycleWhenReady else { return }
                self.cycleWhenReady = false
                self.onCycle?(nil)
                if !self.wanted { self.closeChannel() }
            }
            RunLoop.main.add(timer, forMode: .common)
            cycleTimeout = timer
            return
        }
        defer { if !wanted { closeSoon() } }
        guard let model, !model.modes.isEmpty else {
            onCycle?(nil)
            return
        }
        let index = model.modes.firstIndex { $0.id == current } ?? -1
        let next = model.modes[(index + 1) % model.modes.count]
        select(next)
        onCycle?(next)
    }

    private func sendNext() {
        guard !waiting, !queue.isEmpty, let channel, channel.isOpen() else { return }
        let (command, payload) = queue.removeFirst()
        sequence = sequence >= 250 ? 1 : sequence + 1
        var frame: [UInt8] = [
            0xAA, UInt8(7 + payload.count), 0x00, 0x00,
            UInt8(command & 0xFF), UInt8(command >> 8), sequence,
            UInt8(payload.count & 0xFF), UInt8(payload.count >> 8),
        ] + payload
        let result = channel.writeSync(&frame, length: UInt16(frame.count))
        log.notice("sent \(String(format: "%04x", command), privacy: .public) result \(result)")
        // The subscribe request is never answered, so nothing waits on it.
        guard command != Command.subscribe else {
            sendNext()
            return
        }
        waiting = true
        // Move on if the earbuds don't answer.
        replyTimeout?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: false) { [weak self] _ in
            self?.waiting = false
            self?.sendNext()
        }
        RunLoop.main.add(timer, forMode: .common)
        replyTimeout = timer
    }

    // MARK: Receiving

    func rfcommChannelData(
        _ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int
    ) {
        buffer += [UInt8](Data(bytes: dataPointer, count: dataLength))
        while let frame = nextFrame() {
            handle(command: frame.command, payload: frame.payload)
        }
    }

    private func nextFrame() -> (command: UInt16, payload: [UInt8])? {
        guard let start = buffer.firstIndex(of: 0xAA) else {
            buffer = []
            return nil
        }
        buffer.removeFirst(start)
        guard buffer.count >= 9 else { return nil }
        let length = Int(buffer[1]) + 2
        guard length >= 9 else {
            buffer.removeFirst()
            return nextFrame()
        }
        guard buffer.count >= length else { return nil }
        let frame = Array(buffer[0..<length])
        buffer.removeFirst(length)
        let command = UInt16(frame[4]) | UInt16(frame[5]) << 8
        let payloadLength = min(Int(frame[7]) | Int(frame[8]) << 8, length - 9)
        return (command, Array(frame[9..<9 + payloadLength]))
    }

    private func handle(command: UInt16, payload: [UInt8]) {
        if command & Command.reply != 0 {
            replyTimeout?.invalidate()
            replyTimeout = nil
            waiting = false
        }
        switch command {
        case Command.productID | Command.reply:
            // Status byte, then the id as three bytes, low first.
            guard payload.count >= 4, payload[0] == 0 else { break }
            let reported = String(format: "%02X%02X%02X", payload[3], payload[2], payload[1])
            productID = reported
            model = NoiseModel.known.first { $0.productID == reported }
            log.notice("product \(reported, privacy: .public) known \(self.model != nil)")
            // The preset is only asked for on models that have a list of them.
            if model?.presets.isEmpty == false { queue.insert((Command.preset, []), at: 0) }
            save()
        case Command.mode | Command.reply:
            // Status, action (1 is the mode), a count, then the mode bytes.
            guard payload.count >= 4, payload[0] == 0, payload[1] == 0x01 else { break }
            ready = true
            apply(Array(payload[3...]))
            if cycleWhenReady {
                cycleWhenReady = false
                cycleTimeout?.invalidate()
                cycle()
            }
        case Command.preset | Command.reply:
            // Status, then the preset.
            guard payload.count >= 2, payload[0] == 0 else { break }
            applyPreset(payload[1])
        case Command.presetEvent:
            // Sent when the preset is changed from a phone. Some models put a zero first.
            guard let first = payload.first else { break }
            applyPreset(payload.count >= 2 && first == 0 ? payload[1] : first)
        case Command.event:
            // Event code, action (1 is the mode), a count, then the mode bytes.
            guard payload.count >= 4, payload[0] == Self.modeEvent, payload[1] == 0x01 else { break }
            apply(Array(payload[3...]))
        default:
            break
        }
        sendNext()
    }

    private func apply(_ bytes: [UInt8]) {
        guard let model else { return }
        let match = model.modes.first { $0.events.contains(bytes) }
        log.notice("mode \(bytes.map { String(format: "%02x", $0) }.joined(separator: " "), privacy: .public)")
        // A change the user just picked may still be on its way.
        if queue.contains(where: { $0.command == Command.setMode }) { return }
        if current != match?.id { current = match?.id }
        save()
    }

    private func applyPreset(_ value: UInt8) {
        log.notice("preset \(value)")
        if queue.contains(where: { $0.command == Command.setPreset }) { return }
        if preset != value { preset = value }
        if let model, !model.presets.contains(where: { $0.id == value }), otherPreset != value {
            otherPreset = value
        }
        save()
    }

    private func save() {
        guard let address = device?.addressString else { return }
        let defaults = UserDefaults.standard
        defaults.set(model?.productID, forKey: "noise.\(address).model")
        defaults.set(current, forKey: "noise.\(address).mode")
        defaults.set(preset.map { Int($0) }, forKey: "noise.\(address).preset")
        defaults.set(otherPreset.map { Int($0) }, forKey: "noise.\(address).otherPreset")
    }

    /// Fills in fixed values, for rendering a preview of the menu.
    func loadSample(mode: String?) {
        model = mode == nil ? nil : NoiseModel.known.first { $0.productID == "066812" }
        current = mode
        preset = mode == nil ? nil : 0
        ready = true
    }
}

import AppKit
import Combine
import CoreBluetooth
import IOBluetooth
import os

/// One battery reading: a bud or the case.
struct Slot: Equatable {
    var level: Int?
    var charging = false
    /// When this slot last reported a level.
    var seen: Date?
    /// True when the slot reported in the most recent read.
    var live = false
}

/// Reads left, right and case battery from the Fast Pair advert the earbuds
/// broadcast over Bluetooth LE. It only scans while the earbuds are connected
/// to this Mac, in short bursts that stop at the first reading.
final class BudsMonitor: NSObject, ObservableObject, CBCentralManagerDelegate {
    static let refreshInterval: TimeInterval = 5 * 60
    static let scanWindow: TimeInterval = 8
    /// While the menu is open the scan stays on; this is how often it is checked.
    static let liveInterval: TimeInterval = 2
    /// How long a timed read keeps listening after the first advert, so a stale one is replaced.
    static let settleTime: TimeInterval = 1
    private static let fastPair = CBUUID(string: "FE2C")
    private static let nameMatch = "realme"

    @Published private(set) var left = Slot()
    @Published private(set) var right = Slot()
    @Published private(set) var charger = Slot()
    @Published private(set) var connected = false
    @Published private(set) var deviceName = "realme Buds"
    @Published private(set) var scanning = false
    @Published private(set) var bluetoothDenied = false
    @Published private(set) var lastRead: Date?
    /// Bumped when the menu opens so relative times redraw.
    @Published var now = Date()

    private var central: CBCentralManager?
    private var wantsScan = false
    private var scanTimeout: Timer?
    private var refreshTimer: Timer?
    private var liveTimer: Timer?
    private var settleTimer: Timer?
    private let log = Logger(subsystem: "com.shaheemmpm.RealmeBuds", category: "monitor")
    /// True while the menu is open and readings are taken every few seconds.
    @Published private(set) var live = false
    private var connectNote: IOBluetoothUserNotification?
    private var disconnectNote: IOBluetoothUserNotification?

    /// The single number for the menubar: the lower of the buds that are reporting.
    var menuBarLevel: Int? {
        let live = [left, right].filter { $0.live }.compactMap { $0.level }
        if let lowest = live.min() { return lowest }
        return [left, right].compactMap { $0.level }.min()
    }

    func start() {
        load()
        central = CBCentralManager(delegate: self, queue: .main)
        connectNote = IOBluetoothDevice.register(
            forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        checkConnection()

        let timer = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self?.tick() }
        }
    }

    /// Starts a read, if the earbuds are connected and none is running. A timed
    /// read ends shortly after the first advert; while the menu is open it stays on.
    func refresh() {
        guard connected, !scanning, let central else { return }
        guard central.state == .poweredOn else { wantsScan = true; return }
        wantsScan = false
        scanning = true
        log.notice("scan start live=\(self.live)")
        central.scanForPeripherals(
            withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        guard !live else { return }
        let timeout = Timer(timeInterval: Self.scanWindow, repeats: false) { [weak self] _ in self?.stopScan() }
        RunLoop.main.add(timeout, forMode: .common)
        scanTimeout = timeout
    }

    /// Keeps reading until the menu closes, so changes show as they happen.
    func menuOpened() {
        log.notice("menu opened")
        now = Date()
        live = true
        checkConnection()
        stopScan()
        refresh()
        liveTimer?.invalidate()
        let timer = Timer(timeInterval: Self.liveInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.now = Date()
            self.checkConnection()
            self.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        liveTimer = timer
    }

    func menuClosed() {
        log.notice("menu closed")
        liveTimer?.invalidate()
        liveTimer = nil
        live = false
        stopScan()
    }

    // MARK: Connection

    private func tick() {
        checkConnection()
        refresh()
    }

    private func checkConnection() {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        let match = paired.first { $0.isConnected() && Self.matches($0.name) }
        if let match {
            if !connected { setConnected(match) }
        } else if connected {
            setDisconnected()
        }
    }

    private static func matches(_ name: String?) -> Bool {
        (name ?? "").lowercased().contains(nameMatch)
    }

    private func setConnected(_ device: IOBluetoothDevice) {
        connected = true
        deviceName = device.name ?? deviceName
        disconnectNote?.unregister()
        disconnectNote = device.register(
            forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        // The battery advert takes a moment to appear after connecting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.refresh() }
    }

    private func setDisconnected() {
        connected = false
        disconnectNote?.unregister()
        disconnectNote = nil
        stopScan()
        left.live = false
        right.live = false
        charger.live = false
        left.charging = false
        right.charging = false
        charger.charging = false
    }

    @objc private func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard Self.matches(device.name), !connected else { return }
        setConnected(device)
    }

    @objc private func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        setDisconnected()
    }

    // MARK: Scanning

    private func stopScan() {
        scanTimeout?.invalidate()
        scanTimeout = nil
        settleTimer?.invalidate()
        settleTimer = nil
        if scanning {
            log.notice("scan stop")
            central?.stopScan()
            scanning = false
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let auth = CBCentralManager.authorization
        bluetoothDenied = auth == .denied || auth == .restricted
        if central.state == .poweredOn, wantsScan { refresh() }
        if central.state != .poweredOn { stopScan() }
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi: NSNumber
    ) {
        guard scanning,
              let services = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data],
              let payload = services[Self.fastPair]
        else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        guard Self.matches(name), let bytes = Self.batteryBytes(in: payload) else { return }
        apply(bytes)
        guard !live, settleTimer == nil else { return }
        let settle = Timer(timeInterval: Self.settleTime, repeats: false) { [weak self] _ in self?.stopScan() }
        RunLoop.main.add(settle, forMode: .common)
        settleTimer = settle
    }

    /// Finds the battery field in a Fast Pair advert. After a flags byte the
    /// payload is a list of fields, each with a header byte: length in the high
    /// nibble, type in the low nibble. Types 3 and 4 hold left, right and case.
    static func batteryBytes(in payload: Data) -> [UInt8]? {
        let bytes = [UInt8](payload)
        var index = 1
        while index < bytes.count {
            let length = Int(bytes[index] >> 4)
            let type = bytes[index] & 0x0F
            index += 1
            guard index + length <= bytes.count else { return nil }
            if (type == 3 || type == 4), length == 3 {
                return Array(bytes[index..<index + 3])
            }
            index += length
        }
        return nil
    }

    private func apply(_ bytes: [UInt8]) {
        let time = Date()
        let slots = [left, right, charger]
        let next = zip(slots, bytes).map { Self.updated($0, with: $1, at: time) }
        let changed = zip(slots, next).contains {
            $0.level != $1.level || $0.live != $1.live || $0.charging != $1.charging
        }
        // Adverts arrive several times a second; only republish when something changed.
        if !changed, let lastRead, time.timeIntervalSince(lastRead) < 1 { return }
        left = next[0]
        right = next[1]
        charger = next[2]
        lastRead = time
        now = time
        save()
        if changed {
            log.notice("reading \(bytes.map { String(format: "%02x", $0) }.joined(separator: " "), privacy: .public)")
        }
    }

    /// Low 7 bits are the percentage (0x7F means unknown); the top bit means charging.
    private static func updated(_ slot: Slot, with byte: UInt8, at time: Date) -> Slot {
        var slot = slot
        let value = Int(byte & 0x7F)
        if value == 0x7F {
            slot.live = false
            slot.charging = false
        } else {
            slot.level = min(value, 100)
            slot.charging = byte & 0x80 != 0
            slot.seen = time
            slot.live = true
        }
        return slot
    }

    // MARK: Last known values

    private func save() {
        let defaults = UserDefaults.standard
        for (key, slot) in [("left", left), ("right", right), ("case", charger)] {
            defaults.set(slot.level, forKey: "\(key).level")
            defaults.set(slot.seen, forKey: "\(key).seen")
        }
        defaults.set(deviceName, forKey: "deviceName")
    }

    private func load() {
        let defaults = UserDefaults.standard
        func slot(_ key: String) -> Slot {
            Slot(level: defaults.object(forKey: "\(key).level") as? Int,
                 seen: defaults.object(forKey: "\(key).seen") as? Date)
        }
        left = slot("left")
        right = slot("right")
        charger = slot("case")
        deviceName = defaults.string(forKey: "deviceName") ?? deviceName
    }

    /// Fills in fixed values, for rendering a preview of the menu.
    func loadSample(_ sample: String) {
        let time = Date()
        deviceName = "realme Buds Air8"
        now = time
        switch sample {
        case "one-bud":
            connected = true
            left = Slot(level: 70, seen: time.addingTimeInterval(-14 * 60))
            right = Slot(level: 55, seen: time, live: true)
            charger = Slot(level: 20, seen: time.addingTimeInterval(-3 * 3600))
            lastRead = time.addingTimeInterval(-120)
        case "case-stale":
            connected = true
            left = Slot(level: 80, seen: time, live: true)
            right = Slot(level: 70, seen: time, live: true)
            charger = Slot(level: 50, seen: time.addingTimeInterval(-8 * 60))
            lastRead = time
        case "disconnected":
            connected = false
            left = Slot(level: 70, seen: time.addingTimeInterval(-2 * 3600))
            right = Slot(level: 65, seen: time.addingTimeInterval(-2 * 3600))
            charger = Slot()
            lastRead = time.addingTimeInterval(-2 * 3600)
        default:
            connected = true
            left = Slot(level: 85, seen: time, live: true)
            right = Slot(level: 15, charging: true, seen: time, live: true)
            charger = Slot(level: 40, seen: time, live: true)
            lastRead = time
        }
    }
}

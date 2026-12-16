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

/// A connected Bluetooth audio device the levels could be shown for.
struct Earbuds: Identifiable, Equatable {
    /// The Bluetooth address.
    let id: String
    let name: String
}

/// Reads left, right and case battery from the Fast Pair advert that earbuds
/// broadcast over Bluetooth LE. It only scans while a Bluetooth audio device is
/// connected to this Mac, in short bursts that stop soon after the first reading.
final class BudsMonitor: NSObject, ObservableObject, CBCentralManagerDelegate {
    static let refreshInterval: TimeInterval = 5 * 60
    static let scanWindow: TimeInterval = 8
    /// While the levels are on screen the scan stays on; this is how often it is checked.
    static let liveInterval: TimeInterval = 2
    /// How long a timed read keeps listening after the first advert, so a stale one is replaced.
    static let settleTime: TimeInterval = 1
    private static let fastPair = CBUUID(string: "FE2C")
    /// After an advert matched by name, nameless adverts are ignored for this long.
    private static let namedMatchHold: TimeInterval = 30
    /// A nameless advert weaker than this is too far away to be the user's earbuds.
    private static let minimumFallbackSignal = -75

    @Published private(set) var left = Slot()
    @Published private(set) var right = Slot()
    @Published private(set) var charger = Slot()
    @Published private(set) var connected = false
    @Published private(set) var deviceName = "Earbuds"
    @Published private(set) var scanning = false
    @Published private(set) var bluetoothDenied = false
    @Published private(set) var lastRead: Date?
    /// Bumped when the menu opens so relative times redraw.
    @Published var now = Date()

    /// The connected audio devices, for choosing between them when there are several.
    @Published private(set) var devices: [Earbuds] = []
    /// The address of the device being shown.
    @Published private(set) var selectedAddress: String?
    /// True while a connection the user asked for is being made.
    @Published private(set) var connecting = false
    /// A device the user picked by hand is kept until it disconnects.
    private var pinned: String?
    private var connectTimeout: Timer?

    /// Fires once after the earbuds connect, when their first levels are in.
    let connectedReading = PassthroughSubject<Void, Never>()
    private var started = false
    private var awaitingFirstReading: Date?

    /// Noise control for the earbuds being shown, when they support it.
    let noise = NoiseController()

    private var central: CBCentralManager?
    private var wantsScan = false
    private var scanTimeout: Timer?
    private var refreshTimer: Timer?
    private var liveTimer: Timer?
    private var settleTimer: Timer?
    private let log = Logger(subsystem: "com.shaheemmpm.OpenEarbuds", category: "monitor")
    /// True while the menu or the settings window is showing and readings are taken every few seconds.
    @Published private(set) var live = false
    private var viewers = 0
    /// Connected Bluetooth audio devices, and the one whose levels are shown.
    private var candidates: [IOBluetoothDevice] = []
    private var device: IOBluetoothDevice?
    private var lastNamedMatch: Date?
    /// The nameless advert currently trusted, when no advert matches by name.
    private var fallback: (id: UUID, signal: Int, seen: Date)?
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
        started = true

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

    /// Keeps reading while the menu or the settings window is showing, so
    /// changes appear as they happen. Each call is paired with `endLive`.
    func beginLive() {
        viewers += 1
        now = Date()
        guard viewers == 1 else { return }
        log.notice("live on")
        live = true
        checkConnection()
        stopScan()
        refresh()
        noise.open()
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

    func endLive() {
        viewers = max(0, viewers - 1)
        guard viewers == 0, live else { return }
        log.notice("live off")
        liveTimer?.invalidate()
        liveTimer = nil
        live = false
        stopScan()
        noise.closeSoon()
    }

    // MARK: Connection

    private func tick() {
        checkConnection()
        refresh()
    }

    private func checkConnection() {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        candidates = paired.filter {
            $0.isConnected() && Int($0.deviceClassMajor) == kBluetoothDeviceClassMajorAudio
        }
        let found = candidates.compactMap { candidate in
            candidate.addressString.map { Earbuds(id: $0, name: candidate.name ?? "Earbuds") }
        }
        if found != devices { devices = found }
        if connected, connecting { finishConnecting() }
        if let device, candidates.contains(where: { $0.addressString == device.addressString }) { return }
        pinned = nil
        // Prefer the device that gave a reading last time.
        let saved = UserDefaults.standard.string(forKey: "deviceAddress")
        if let next = candidates.first(where: { $0.addressString == saved }) ?? candidates.first {
            let wasConnected = connected
            track(next)
            // Earbuds that were already connected when the app started are not news.
            if started, !wasConnected { awaitingFirstReading = Date() }
        } else if connected {
            setDisconnected()
        }
    }

    private func track(_ next: IOBluetoothDevice) {
        let address = next.addressString
        let saved = UserDefaults.standard.string(forKey: "deviceAddress")
        let switched = device != nil && device?.addressString != address
        if switched || (saved != nil && saved != address) {
            // The stored levels belong to another device.
            left = Slot()
            right = Slot()
            charger = Slot()
            lastRead = nil
        }
        device = next
        selectedAddress = address
        noise.attach(next)
        connected = true
        deviceName = next.name ?? "Earbuds"
        fallback = nil
        lastNamedMatch = nil
        disconnectNote?.unregister()
        disconnectNote = next.register(
            forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        // The battery advert takes a moment to appear after connecting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.refresh() }
    }

    private func setDisconnected() {
        connected = false
        device = nil
        pinned = nil
        selectedAddress = nil
        noise.detach()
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
        // The name and device class can lag behind the connect notification.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.checkConnection() }
    }

    @objc private func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        setDisconnected()
        checkConnection()
    }

    // MARK: Choosing and connecting

    /// Shows the levels of another connected device, when several are connected.
    func select(_ address: String) {
        guard address != device?.addressString,
              let next = candidates.first(where: { $0.addressString == address }) else { return }
        pinned = address
        track(next)
        save()
        refresh()
    }

    /// True when there are earbuds this Mac has seen that could be connected.
    var canConnect: Bool {
        !connected && UserDefaults.standard.string(forKey: "deviceAddress") != nil
    }

    /// Asks macOS to connect the earbuds that were shown last.
    func connect() {
        guard !connected, !connecting,
              let address = UserDefaults.standard.string(forKey: "deviceAddress"),
              let target = IOBluetoothDevice(addressString: address) else { return }
        connecting = true
        log.notice("connect asked")
        if target.openConnection(self) != kIOReturnSuccess { finishConnecting() }
        let timer = Timer(timeInterval: 15, repeats: false) { [weak self] _ in self?.finishConnecting() }
        RunLoop.main.add(timer, forMode: .common)
        connectTimeout = timer
    }

    @objc func connectionComplete(_ device: IOBluetoothDevice, status: IOReturn) {
        log.notice("connect result \(status)")
        finishConnecting()
        // The audio profiles take a moment after the link is up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.checkConnection() }
    }

    private func finishConnecting() {
        connectTimeout?.invalidate()
        connectTimeout = nil
        if connecting { connecting = false }
    }

    /// Drops the Bluetooth connection to the earbuds being shown.
    func disconnect() {
        log.notice("disconnect asked")
        device?.closeConnection()
    }

    /// An advert usually carries a short form of the device name, such as the brand alone.
    static func nameMatches(advert: String, device: String) -> Bool {
        let advert = advert.lowercased().trimmingCharacters(in: .whitespaces)
        let device = device.lowercased()
        guard advert.count >= 3, !device.isEmpty else { return false }
        return device.contains(advert) || advert.contains(device)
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
        guard let bytes = Self.batteryBytes(in: payload) else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        let time = Date()
        if let name, !name.isEmpty {
            // A named advert must belong to one of the connected devices.
            guard let match = candidates.first(where: { Self.nameMatches(advert: name, device: $0.name ?? "") })
            else { return }
            lastNamedMatch = time
            if match.addressString != device?.addressString {
                // An advert from other earbuds doesn't override the user's pick.
                if pinned != nil { return }
                track(match)
            }
        } else {
            // Nameless adverts can't be tied to a device, so trust the strongest one nearby.
            if let lastNamedMatch, time.timeIntervalSince(lastNamedMatch) < Self.namedMatchHold { return }
            let signal = rssi.intValue
            guard signal < 0, signal >= Self.minimumFallbackSignal else { return }
            if let fallback, fallback.id != peripheral.identifier,
               time.timeIntervalSince(fallback.seen) < 5, signal <= fallback.signal + 8 { return }
            fallback = (peripheral.identifier, signal, time)
        }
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
        if let awaiting = awaitingFirstReading, left.live || right.live {
            awaitingFirstReading = nil
            if time.timeIntervalSince(awaiting) < 30 { connectedReading.send() }
        }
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
        defaults.set(device?.addressString, forKey: "deviceAddress")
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
        noise.loadSample(mode: sample == "disconnected" ? nil : sample == "one-bud" ? "transparency" : "cancellation")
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

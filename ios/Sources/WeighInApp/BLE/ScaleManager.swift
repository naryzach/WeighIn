import Foundation
import Combine
import CoreBluetooth
#if canImport(WeighInKit)
import WeighInKit
#endif

public enum ScaleState: Equatable {
    case idle
    case bluetoothOff
    /// This device has no Bluetooth that apps can use, like the simulator.
    case unsupported
    case needsPermission
    case searching
    case connecting
    case weighing(kg: Double, stable: Bool)
    case measuring(kg: Double)
    case finished(WeighInResult)
    case failed(String)

    public var description: String {
        switch self {
        case .idle: return "idle"
        case .bluetoothOff: return "Bluetooth off"
        case .unsupported: return "no Bluetooth on this device"
        case .needsPermission: return "needs permission"
        case .searching: return "searching for the scale"
        case .connecting: return "connecting"
        case .weighing(let kg, let stable):
            return String(format: "weighing %.2f kg%@", kg, stable ? " (stable)" : "")
        case .measuring(let kg):
            return String(format: "measuring impedance at %.2f kg", kg)
        case .finished(let r):
            return String(format: "finished: %.2f kg, %@ ohm", r.kg, r.impedanceOhm.map(String.init) ?? "no")
        case .failed(let msg):
            return "failed: \(msg)"
        }
    }
}

public struct FoundDevice: Identifiable, Equatable {
    public let id: String
    public let name: String?
    public let rssi: Int
    public let hasScaleService: Bool
    public let brandHint: String?
    public let servicesSummary: String?

    public var likely: Bool {
        brandHint != nil || hasScaleService
    }

    public init(
        id: String,
        name: String?,
        rssi: Int,
        hasScaleService: Bool,
        brandHint: String? = nil,
        servicesSummary: String? = nil
    ) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.hasScaleService = hasScaleService
        self.brandHint = brandHint
        self.servicesSummary = servicesSummary
    }
}

/// One line of the Bluetooth log.
public struct LogLine: Identifiable, Equatable {
    public let id: Int
    public let time: String
    public let kind: String
    public let text: String

    public var full: String { "\(time) \(kind) \(text)" }
}

/// Real CoreBluetooth BLE scale manager supporting all 4 protocols (Vitafit/Fitdays, Renpho/Yolanda,
/// Standard Bluetooth SIG 0x181D/0x181B, and Xiaomi Mi Scale 1 & 2) plus passive broadcast decoding,
/// raw packet diagnostics logging, and hardware-free weigh-in simulation.
@MainActor
public final class ScaleManager: NSObject, ObservableObject {
    @Published public private(set) var state: ScaleState = .idle
    @Published public private(set) var found: [FoundDevice] = []
    @Published public private(set) var log: [LogLine] = []
    @Published public private(set) var bluetoothAuthorization: CBManagerAuthorization = CBManager.authorization
    @Published public private(set) var bluetoothState: CBManagerState = .unknown

    public let results = PassthroughSubject<WeighInResult, Never>()

    public var units: UnitSystem = .metric

    /// Made when it is first needed, because making it is what brings up the question about Bluetooth.
    private var central: CBCentralManager?
    private var nearby: [String: Nearby] = [:]
    private var foundTimer: Timer?
    private var connectedPeripheral: CBPeripheral?
    private var activeDriver: any ScaleDriver = VitafitScaleDriver.shared
    private var activeEndpoints: DriverEndpoints?
    private var writeCharacteristic: CBCharacteristic?

    private var targetId: String?
    private var targetName: String?
    private var listening = false
    private var discovering = false
    private var scanning = false
    private var simulating = false
    /// A weigh-in from a scale that only broadcasts is going on.
    private var broadcasting = false
    /// The last broadcast that was read. The scale repeats each one, also for a while after the weigh-in.
    private var lastBroadcast: [String: [UInt8]] = [:]

    private var machine = WeighInMachine()
    private var assembler = VitafitProtocol.Assembler()
    private var cooldownUntilMs: Int64 = 0

    private var writeQueue: [[UInt8]] = []
    private var isWriting = false

    private var tickTimer: Timer?
    private var connectTimer: Timer?
    private var sessionTimer: Timer?
    private var writeTimer: Timer?
    private var simWorkItems: [DispatchWorkItem] = []
    private var teardownItem: DispatchWorkItem?
    private var acknowledgeItem: DispatchWorkItem?
    private var lineCount = 0

    private struct Nearby {
        var device: FoundDevice
        /// The best signal so far in steps of 10 dB, and when it was first seen. Devices keep their place in the list this way.
        var strength: Int
        let order: Int
    }

    private static let stampFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "HH:mm:ss.SSS"
        return df
    }()

    public override init() { super.init() }

    /// Makes the connection to Bluetooth, which asks for permission the first time.
    private func ready() -> CBCentralManager {
        if let central { return central }
        let made = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        central = made
        bluetoothState = made.state
        bluetoothAuthorization = CBManager.authorization
        return made
    }

    public var hasPermissions: Bool {
        bluetoothAuthorization == .allowedAlways || bluetoothAuthorization == .notDetermined
    }

    /// A person is on the scale, so the screen should not go dark.
    public var isWeighing: Bool {
        switch state {
        case .connecting, .weighing, .measuring: return true
        default: return false
        }
    }

    // MARK: - Public API

    public func startListening(identifier: String?, name: String?, units: UnitSystem) {
        self.units = units
        guard identifier != nil || name != nil else { return }
        _ = ready()
        targetId = identifier
        targetName = name
        if listening {
            refresh()
            return
        }
        listening = true
        appendLog("evt", "listening for \(name ?? identifier ?? "scale") (\(Units.weightUnit(system: units)))")
        beginSearch()
    }

    public func refresh() {
        bluetoothAuthorization = CBManager.authorization
        bluetoothState = central?.state ?? .unknown
        if case .finished = state { return }
        if listening && connectedPeripheral == nil && !simulating {
            beginSearch()
        }
    }

    public func stopListening() {
        listening = false
        if !discovering { stopScan() }
        // A simulated weigh-in and a finished one that is still shown end by themselves.
        if simulating { return }
        teardown()
        if case .finished = state { return }
        state = .idle
    }

    public func acknowledge() {
        acknowledgeItem?.cancel()
        switch state {
        case .finished, .failed:
            state = listening ? .searching : .idle
            if listening { beginSearch() }
        default:
            break
        }
    }

    public func startDiscovery() {
        discovering = true
        found = []
        nearby = [:]
        _ = ready()
        foundTimer?.invalidate()
        foundTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.publishFound() }
        }
        guard checkReady() else { return }
        appendLog("evt", "BLE discovery started")
        startScan()
    }

    public func stopDiscovery() {
        discovering = false
        foundTimer?.invalidate()
        foundTimer = nil
        if !listening {
            stopScan()
            if !simulating, !isWeighing { state = .idle }
        }
    }

    public func clearLog() {
        log.removeAll()
    }

    /// Runs a realistic weigh-in sequence through the exact Vitafit frame assembler and WeighInMachine pipeline.
    public func simulate(kg: Double = 72.4, ohm: Int = 468, slowdown: Int = 1) {
        switch state {
        case .idle, .searching, .finished, .failed, .bluetoothOff, .unsupported, .needsPermission:
            break
        default:
            return
        }
        guard !simulating else { return }

        teardown()
        simulating = true
        appendLog("evt", String(format: "simulated weigh-in %.1f kg, %d ohm", kg, ohm))
        startSession()

        func weightFrame(_ value: Double, flag: UInt8) -> [UInt8] {
            let raw = Int((value * 100.0).rounded())
            return VitafitProtocol.scaleFrame(
                type: VitafitProtocol.typeWeight,
                data: [flag, 0, 0, 0x21, UInt8((raw >> 8) & 0xFF), UInt8(raw & 0xFF)]
            )
        }

        let slow = max(1, slowdown)
        var steps: [(TimeInterval, [UInt8])] = []
        var delayMs = 550 * slow
        for v in [kg + 7.5, kg + 3.1, kg + 0.9, kg - 0.3, kg + 0.1] {
            steps.append((Double(delayMs) / 1000.0, weightFrame(v, flag: 1)))
            delayMs += 420 * slow
        }
        steps.append((Double(delayMs) / 1000.0, weightFrame(kg, flag: 2)))
        delayMs += 1600 * slow
        steps.append((
            Double(delayMs) / 1000.0,
            VitafitProtocol.scaleFrame(
                type: VitafitProtocol.typeImpedance,
                data: [0, 0, 0, 0, 0, UInt8((ohm >> 8) & 0xFF), UInt8(ohm & 0xFF)]
            )
        ))

        simWorkItems.forEach { $0.cancel() }
        simWorkItems.removeAll()

        for (delay, bytes) in steps {
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.simulating else { return }
                self.onData(bytes)
            }
            simWorkItems.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    // MARK: - Scanning

    private func beginSearch() {
        guard checkReady() else { return }
        switch state {
        case .connecting, .weighing, .measuring:
            break
        default:
            state = .searching
        }
        startScan()
    }

    private func checkReady() -> Bool {
        bluetoothAuthorization = CBManager.authorization
        guard let central else { return false }
        bluetoothState = central.state

        if bluetoothAuthorization == .denied || bluetoothAuthorization == .restricted {
            state = .needsPermission
            return false
        }
        if central.state == .unauthorized {
            state = .needsPermission
            return false
        }
        if central.state == .poweredOff || central.state == .unsupported {
            state = central.state == .unsupported ? .unsupported : .bluetoothOff
            return false
        }
        if central.state != .poweredOn {
            // Wait for centralManagerDidUpdateState callback
            return false
        }
        return true
    }

    private func startScan() {
        guard let central, central.state == .poweredOn, !scanning else { return }
        scanning = true
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    private func stopScan() {
        guard scanning else { return }
        scanning = false
        central?.stopScan()
    }

    private func note(_ device: FoundDevice) {
        let strength = device.rssi / 10
        if var known = nearby[device.id] {
            known.device = device
            known.strength = max(known.strength, strength)
            nearby[device.id] = known
        } else if nearby.count < 300 || device.likely {
            nearby[device.id] = Nearby(device: device, strength: strength, order: nearby.count)
        }
    }

    private func publishFound() {
        let sorted = nearby.values.sorted { a, b in
            if a.device.likely != b.device.likely { return a.device.likely }
            return a.strength != b.strength ? a.strength > b.strength : a.order < b.order
        }
        let list = sorted.prefix(150).map(\.device)
        if list != found { found = list }
    }

    /// Reads a scale that broadcasts its weight. Returns false when it has to be connected to instead.
    private func readBroadcast(_ serviceData: [String: [UInt8]], name: String) -> Bool {
        guard let reading = ScaleDrivers.parseAdvertisement(serviceData: serviceData) else {
            return XiaomiScaleProtocol.isBroadcast(serviceData)
        }
        guard serviceData != lastBroadcast else { return true }
        lastBroadcast = serviceData
        appendLog("adv", "broadcast from \(name): \(reading)")
        if !broadcasting {
            startSession()
            broadcasting = true
        }
        apply(machine.onReading(reading, nowMs: Self.nowMs(), driver: XiaomiScaleDriver.shared))
        return true
    }

    // MARK: - Connecting & Session

    private func connect(to peripheral: CBPeripheral) {
        stopScan()
        state = .connecting
        appendLog("evt", "connecting to \(peripheral.name ?? peripheral.identifier.uuidString)")
        startSession()
        connectedPeripheral = peripheral
        peripheral.delegate = self
        central?.connect(peripheral, options: nil)

        connectTimer?.invalidate()
        connectTimer = Timer.scheduledTimer(withTimeInterval: 12.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if case .connecting = self.state {
                    self.fail("Could not connect to the scale.")
                }
            }
        }
    }

    private func startSession() {
        teardownItem?.cancel()
        acknowledgeItem?.cancel()
        machine = WeighInMachine(units: units)
        assembler = VitafitProtocol.Assembler()
        writeQueue.removeAll()
        isWriting = false

        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.apply(self.machine.onTick(nowMs: Self.nowMs()))
                if self.machine.isDone {
                    self.tickTimer?.invalidate()
                }
            }
        }

        sessionTimer?.invalidate()
        sessionTimer = Timer.scheduledTimer(withTimeInterval: 50.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.connectedPeripheral != nil || self.simulating || self.broadcasting {
                    self.fail("The weigh-in took too long.")
                }
            }
        }
    }

    private func teardown() {
        teardownItem?.cancel()
        teardownItem = nil
        tickTimer?.invalidate()
        tickTimer = nil
        sessionTimer?.invalidate()
        sessionTimer = nil
        connectTimer?.invalidate()
        connectTimer = nil
        writeTimer?.invalidate()
        writeTimer = nil
        simWorkItems.forEach { $0.cancel() }
        simWorkItems.removeAll()
        writeQueue.removeAll()
        writeCharacteristic = nil
        activeEndpoints = nil
        isWriting = false
        simulating = false
        broadcasting = false
        if let p = connectedPeripheral {
            p.delegate = nil
            central?.cancelPeripheralConnection(p)
        }
        connectedPeripheral = nil
        activeDriver = VitafitScaleDriver.shared
    }

    private func fail(_ message: String) {
        appendLog("err", message)
        teardown()
        state = .failed(message)
        if listening {
            cooldownUntilMs = Self.nowMs() + 3_000
            acknowledge(after: 4.0)
        }
    }

    /// Goes back to waiting for the scale after the result has been on the screen for a while.
    private func acknowledge(after seconds: TimeInterval) {
        acknowledgeItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.acknowledge() }
        acknowledgeItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func onData(_ bytes: [UInt8], from characteristic: String = "") {
        appendLog("rx", VitafitProtocol.hex(bytes))
        if activeDriver is VitafitScaleDriver {
            for frame in assembler.feed(bytes) {
                if let parsed = VitafitProtocol.parse(frame) {
                    apply(machine.onFrame(parsed, nowMs: Self.nowMs()))
                }
            }
        } else {
            let readings = activeDriver.parseData(bytes, from: characteristic, units: units)
            for reading in readings {
                apply(machine.onReading(reading, nowMs: Self.nowMs(), driver: activeDriver))
            }
        }
    }

    private func apply(_ effects: [WeighInMachine.Effect]) {
        for effect in effects {
            switch effect {
            case .send(let bytes):
                send(bytes)
            case .live(let kg, let stable):
                state = .weighing(kg: kg, stable: stable)
            case .measuring(let kg):
                state = .measuring(kg: kg)
            case .done(let result):
                finish(result)
            }
        }
    }

    private func finish(_ result: WeighInResult) {
        appendLog("evt", String(format: "done: %.2f kg, impedance %@", result.kg, result.impedanceOhm.map(String.init) ?? "none"))
        tickTimer?.invalidate()
        sessionTimer?.invalidate()
        cooldownUntilMs = Self.nowMs() + 20_000
        state = .finished(result)
        results.send(result)

        // The last answer to the scale still has to go out.
        let item = DispatchWorkItem { [weak self] in self?.teardown() }
        teardownItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
        acknowledge(after: 6.0)
    }

    private func send(_ bytes: [UInt8]) {
        appendLog("tx", VitafitProtocol.hex(bytes))
        guard connectedPeripheral != nil else { return } // simulation mode
        writeQueue.append(bytes)
        pumpWrites()
    }

    private func pumpWrites() {
        guard let peripheral = connectedPeripheral,
              let char = writeCharacteristic,
              !isWriting,
              !writeQueue.isEmpty
        else { return }

        let next = writeQueue.removeFirst()
        isWriting = true

        writeTimer?.invalidate()
        writeTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.isWriting = false
                self?.pumpWrites()
            }
        }

        let writeType: CBCharacteristicWriteType = char.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(Data(next), for: char, type: writeType)
        if writeType == .withoutResponse {
            writeFinished()
        }
    }

    private func writeFinished() {
        writeTimer?.invalidate()
        isWriting = false
        pumpWrites()
    }

    // MARK: - Logging

    private func appendLog(_ kind: String, _ text: String) {
        let stamp = Self.stampFormatter.string(from: Date())
        lineCount += 1
        log.append(LogLine(id: lineCount, time: stamp, kind: kind, text: text))
        if log.count > 300 {
            log.removeFirst(log.count - 300)
        }
    }

    private static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    private static func propertyNames(_ props: CBCharacteristicProperties) -> String {
        var out = ""
        if props.contains(.read) { out += "R" }
        if props.contains(.write) { out += "W" }
        if props.contains(.writeWithoutResponse) { out += "w" }
        if props.contains(.notify) { out += "N" }
        if props.contains(.indicate) { out += "I" }
        return out
    }
}

// MARK: - CBCentralManagerDelegate

extension ScaleManager: CBCentralManagerDelegate {
    nonisolated public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let newState = central.state
        Task { @MainActor in
            self.bluetoothState = newState
            self.bluetoothAuthorization = CBManager.authorization
            self.appendLog("evt", "Bluetooth state: \(newState.rawValue)")
            if newState == .poweredOn {
                if self.discovering { self.startScan() }
                self.refresh()
            } else if newState == .poweredOff || newState == .unsupported || newState == .unauthorized {
                // The system has already ended the scan and the connection.
                self.scanning = false
                if self.simulating { return }
                self.teardown()
                if self.listening { _ = self.checkReady() }
            }
        }
    }

    nonisolated public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let id = peripheral.identifier.uuidString
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advName ?? peripheral.name
        let rssiVal = RSSI.intValue
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map {
            BLEUUIDHelper.normalize($0.uuidString)
        } ?? []

        var serviceDataMap: [String: [UInt8]] = [:]
        if let rawServiceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] {
            for (uuid, data) in rawServiceData {
                serviceDataMap[BLEUUIDHelper.normalize(uuid.uuidString)] = [UInt8](data)
            }
        }

        Task { @MainActor in
            let brand = ScaleDrivers.detectBrand(name: name, serviceUUIDs: serviceUUIDs)
            let hasService = brand != nil
                || serviceUUIDs.contains(VitafitProtocol.serviceUUID)
                || serviceUUIDs.contains(StandardScaleProtocol.serviceWSS)
                || serviceUUIDs.contains(StandardScaleProtocol.serviceBCS)
                || serviceUUIDs.contains(RenphoProtocol.serviceFFE0)
                || serviceUUIDs.contains(RenphoProtocol.serviceFAF0)
                || serviceDataMap.keys.contains(XiaomiScaleProtocol.serviceMiScale1)
                || serviceDataMap.keys.contains(XiaomiScaleProtocol.serviceMiScale2)

            if self.discovering {
                let shortServices = serviceUUIDs.isEmpty ? nil : serviceUUIDs.map { String($0.prefix(8)) }.joined(separator: ", ")
                let device = FoundDevice(
                    id: id,
                    name: name,
                    rssi: rssiVal,
                    hasScaleService: hasService,
                    brandHint: brand,
                    servicesSummary: shortServices
                )
                self.note(device)

                if hasService, let firstSvc = serviceDataMap.first {
                    self.appendLog("adv", "\(name ?? id) svc \(firstSvc.key.prefix(8)) \(VitafitProtocol.hex(firstSvc.value))")
                }
            }

            if self.listening && self.connectedPeripheral == nil && !self.simulating && Self.nowMs() >= self.cooldownUntilMs {
                let matchesTarget = id == self.targetId
                    || (self.targetId == nil && name != nil && name == self.targetName)
                    || (name != nil && self.targetName != nil && name == self.targetName)

                if matchesTarget {
                    if self.readBroadcast(serviceDataMap, name: name ?? id) { return }
                    self.connect(to: peripheral)
                }
            }
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            guard peripheral == self.connectedPeripheral else { return }
            self.appendLog("evt", "connected to \(peripheral.name ?? peripheral.identifier.uuidString)")
            peripheral.discoverServices(nil)
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            guard peripheral == self.connectedPeripheral else { return }
            self.fail("Connection failed: \(error?.localizedDescription ?? "unknown error")")
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            guard peripheral == self.connectedPeripheral else { return }
            self.appendLog("evt", "disconnected (\(error?.localizedDescription ?? "clean"))")
            switch self.state {
            case .finished:
                self.teardown()
            case .measuring(let kg):
                self.appendLog("evt", "disconnected while measuring impedance; keeping weight")
                self.finish(WeighInResult(kg: kg, impedanceOhm: nil))
            case .connecting, .weighing:
                self.fail("The scale disconnected before it finished weighing.")
            default:
                self.teardown()
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension ScaleManager: CBPeripheralDelegate {
    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            guard peripheral == self.connectedPeripheral else { return }
            if let error {
                self.fail("Service discovery failed: \(error.localizedDescription)")
                return
            }
            guard let services = peripheral.services, !services.isEmpty else {
                self.fail("No GATT services found on scale.")
                return
            }
            for service in services {
                peripheral.discoverCharacteristics(nil, for: service)
            }
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            guard peripheral == self.connectedPeripheral else { return }
            let chars = service.characteristics ?? []
            let summary = chars.map { "\($0.uuid.uuidString)/\(Self.propertyNames($0.properties))" }.joined(separator: ", ")
            self.appendLog("evt", "service \(service.uuid.uuidString): \(summary)")

            // Wait until all services have discovered their characteristics
            guard let services = peripheral.services, services.allSatisfy({ $0.characteristics != nil }) else {
                return
            }

            let serviceUUIDs = Set(services.map { BLEUUIDHelper.normalize($0.uuid.uuidString) })
            let charUUIDs = Set(services.flatMap { ($0.characteristics ?? []).map { BLEUUIDHelper.normalize($0.uuid.uuidString) } })

            guard let (driver, endpoints) = ScaleDrivers.findDriver(serviceUUIDs: serviceUUIDs, charUUIDs: charUUIDs) else {
                self.fail("This scale protocol is not recognized. See Diagnostics for service UUIDs.")
                return
            }

            self.activeDriver = driver
            self.activeEndpoints = endpoints
            self.appendLog("evt", "matched scale driver: \(driver.name)")

            let allChars = services.flatMap { $0.characteristics ?? [] }
            let notifyChar = allChars.first { BLEUUIDHelper.normalize($0.uuid.uuidString) == endpoints.notifyUUID }
            let writeChar = endpoints.writeUUID.flatMap { target in
                allChars.first { BLEUUIDHelper.normalize($0.uuid.uuidString) == target }
            }

            guard let notifyChar else {
                self.fail("Could not find notification characteristic for \(driver.name).")
                return
            }

            self.writeCharacteristic = writeChar
            self.connectTimer?.invalidate()
            peripheral.setNotifyValue(true, for: notifyChar)

            if let secUUID = endpoints.secondaryNotifyUUID,
               let secChar = allChars.first(where: { BLEUUIDHelper.normalize($0.uuid.uuidString) == secUUID })
            {
                peripheral.setNotifyValue(true, for: secChar)
            }
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            guard peripheral == self.connectedPeripheral else { return }
            if let error {
                self.fail("The scale refused notifications: \(error.localizedDescription)")
                return
            }
            self.appendLog("evt", "notifications enabled on \(characteristic.uuid.uuidString)")
            if let ep = self.activeEndpoints,
               BLEUUIDHelper.normalize(characteristic.uuid.uuidString) == ep.notifyUUID
            {
                self.apply(self.machine.onConnected(driver: self.activeDriver))
            }
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            guard peripheral == self.connectedPeripheral else { return }
            if let error {
                self.appendLog("err", "write error: \(error.localizedDescription)")
            }
            self.writeFinished()
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let data = characteristic.value
        let source = BLEUUIDHelper.normalize(characteristic.uuid.uuidString)
        Task { @MainActor in
            guard peripheral == self.connectedPeripheral, let data else { return }
            self.onData([UInt8](data), from: source)
        }
    }
}

import Foundation
import Combine
import CoreBluetooth
#if canImport(WeighInKit)
import WeighInKit
#endif

public enum ScaleState: Equatable {
    case idle
    case bluetoothOff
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

/// Real CoreBluetooth BLE scale manager supporting all 4 protocols (Vitafit/Fitdays, Renpho/Yolanda,
/// Standard Bluetooth SIG 0x181D/0x181B, and Xiaomi Mi Scale 1 & 2) plus passive broadcast decoding,
/// raw packet diagnostics logging, and hardware-free weigh-in simulation.
@MainActor
public final class ScaleManager: NSObject, ObservableObject {
    @Published public private(set) var state: ScaleState = .idle
    @Published public private(set) var found: [FoundDevice] = []
    @Published public private(set) var log: [String] = []
    @Published public private(set) var bluetoothAuthorization: CBManagerAuthorization = CBManager.authorization
    @Published public private(set) var bluetoothState: CBManagerState = .unknown

    public let results = PassthroughSubject<WeighInResult, Never>()

    public var units: UnitSystem = .metric

    private var central: CBCentralManager!
    private var peripheralsById: [String: CBPeripheral] = [:]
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

    private static let stampFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "HH:mm:ss.SSS"
        return df
    }()

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        bluetoothState = central.state
        bluetoothAuthorization = CBManager.authorization
    }

    public var hasPermissions: Bool {
        let auth = CBManager.authorization
        return auth == .allowedAlways || auth == .notDetermined
    }

    public var isBluetoothOn: Bool {
        central.state == .poweredOn
    }

    // MARK: - Public API

    public func startListening(identifier: String?, name: String?, units: UnitSystem) {
        self.units = units
        guard identifier != nil || name != nil else { return }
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
        bluetoothState = central.state
        if listening && connectedPeripheral == nil && !simulating {
            beginSearch()
        }
    }

    public func stopListening() {
        listening = false
        if !discovering { stopScan() }
        if !simulating { teardown() }
        if case .finished = state { } else { state = .idle }
    }

    public func acknowledge() {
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
        guard checkReady() else { return }
        appendLog("evt", "BLE discovery started")
        startScan()
    }

    public func stopDiscovery() {
        discovering = false
        if !listening { stopScan() }
    }

    public func clearLog() {
        log.removeAll()
    }

    /// Runs a realistic weigh-in sequence through the exact Vitafit frame assembler and WeighInMachine pipeline.
    public func simulate(kg: Double = 72.4, ohm: Int = 468, slowdown: Int = 1) {
        switch state {
        case .idle, .searching, .finished, .failed, .bluetoothOff, .needsPermission:
            break
        default:
            return
        }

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
            state = .bluetoothOff
            return false
        }
        if central.state != .poweredOn {
            // Wait for centralManagerDidUpdateState callback
            return false
        }
        return true
    }

    private func startScan() {
        guard central.state == .poweredOn, !scanning else { return }
        scanning = true
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    private func stopScan() {
        guard scanning else { return }
        scanning = false
        central.stopScan()
    }

    // MARK: - Connecting & Session

    private func connect(to peripheral: CBPeripheral) {
        stopScan()
        state = .connecting
        appendLog("evt", "connecting to \(peripheral.name ?? peripheral.identifier.uuidString)")
        startSession()
        connectedPeripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)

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
                if self.connectedPeripheral != nil || self.simulating {
                    self.fail("The weigh-in took too long.")
                }
            }
        }
    }

    private func teardown() {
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
        if let p = connectedPeripheral {
            p.delegate = nil
            central.cancelPeripheralConnection(p)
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                guard let self else { return }
                if case .failed = self.state {
                    self.acknowledge()
                }
            }
        }
    }

    private func onData(_ bytes: [UInt8]) {
        appendLog("rx", VitafitProtocol.hex(bytes))
        if activeDriver is VitafitScaleDriver {
            for frame in assembler.feed(bytes) {
                if let parsed = VitafitProtocol.parse(frame) {
                    apply(machine.onFrame(parsed, nowMs: Self.nowMs()))
                }
            }
        } else {
            let readings = activeDriver.parseData(bytes, units: units)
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

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.teardown()
        }
        if listening {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { [weak self] in
                guard let self else { return }
                if case .finished = self.state {
                    self.acknowledge()
                }
            }
        }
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
        log.append("\(stamp) \(kind) \(text)")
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
                if self.discovering {
                    self.startScan()
                } else if self.listening && self.connectedPeripheral == nil && !self.simulating {
                    self.beginSearch()
                }
            } else if newState == .poweredOff || newState == .unsupported {
                self.stopScan()
                if self.listening { self.state = .bluetoothOff }
            } else if newState == .unauthorized {
                self.stopScan()
                if self.listening { self.state = .needsPermission }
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
        let mfrBytes: [UInt8]? = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data).map { [UInt8]($0) }

        Task { @MainActor in
            self.peripheralsById[id] = peripheral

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
                var updated = self.found.filter { $0.id != id }
                updated.append(device)
                updated.sort { a, b in
                    if a.likely != b.likely { return a.likely }
                    return a.rssi > b.rssi
                }
                if updated.count > 150 { updated = Array(updated.prefix(150)) }
                self.found = updated

                if hasService, let firstSvc = serviceDataMap.first {
                    self.appendLog("adv", "\(name ?? id) svc \(firstSvc.key.prefix(8)) \(VitafitProtocol.hex(firstSvc.value))")
                }
            }

            if self.listening && self.connectedPeripheral == nil && !self.simulating && Self.nowMs() >= self.cooldownUntilMs {
                let matchesTarget = id == self.targetId
                    || (self.targetId == nil && name != nil && name == self.targetName)
                    || (name != nil && self.targetName != nil && name == self.targetName)

                if matchesTarget {
                    // Check passive broadcast reading first (Xiaomi Mi Scale / broadcast Renpho)
                    if let broadcast = ScaleDrivers.parseAdvertisement(
                        serviceData: serviceDataMap.isEmpty ? nil : serviceDataMap,
                        manufacturerData: mfrBytes
                    ) {
                        self.appendLog("adv", "broadcast from \(name ?? id): \(broadcast)")
                        if case .searching = self.state {
                            self.machine = WeighInMachine(units: self.units)
                        }
                        self.apply(self.machine.onReading(broadcast, nowMs: Self.nowMs(), driver: XiaomiScaleDriver.shared))
                        return
                    }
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
        Task { @MainActor in
            guard peripheral == self.connectedPeripheral, let data else { return }
            self.onData([UInt8](data))
        }
    }
}

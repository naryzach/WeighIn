import Foundation

// MARK: - Universal Scale Reading & Driver Protocol

public enum ScaleReading: Equatable, Sendable {
    /// Live weight reading; `stable` turns true once the scale locks in the final weight.
    case weight(kg: Double, stable: Bool)
    /// Body impedance in ohms from BIA electrodes.
    case impedance(ohm: Int)
    /// Combined weight and optional impedance (e.g. broadcast scales).
    case complete(kg: Double, ohm: Int?)
}

public struct DriverEndpoints: Equatable, Sendable {
    public let serviceUUID: String
    public let notifyUUID: String
    public let writeUUID: String?
    public let isIndication: Bool
    public let secondaryServiceUUID: String?
    public let secondaryNotifyUUID: String?
    public let secondaryIsIndication: Bool

    public init(
        serviceUUID: String,
        notifyUUID: String,
        writeUUID: String? = nil,
        isIndication: Bool = false,
        secondaryServiceUUID: String? = nil,
        secondaryNotifyUUID: String? = nil,
        secondaryIsIndication: Bool = false
    ) {
        self.serviceUUID = serviceUUID
        self.notifyUUID = notifyUUID
        self.writeUUID = writeUUID
        self.isIndication = isIndication
        self.secondaryServiceUUID = secondaryServiceUUID
        self.secondaryNotifyUUID = secondaryNotifyUUID
        self.secondaryIsIndication = secondaryIsIndication
    }
}

public protocol ScaleDriver: Sendable {
    var name: String { get }
    func match(serviceUUIDs: Set<String>, charUUIDs: Set<String>) -> DriverEndpoints?
    func onConnected(units: UnitSystem) -> [[UInt8]]
    func parseData(_ bytes: [UInt8], units: UnitSystem) -> [ScaleReading]
    /// - Parameter characteristic: where the bytes came from, as a full lowercase UUID.
    func parseData(_ bytes: [UInt8], from characteristic: String, units: UnitSystem) -> [ScaleReading]
    func ackWeight() -> [UInt8]?
    func ackImpedance() -> [UInt8]?
}

public extension ScaleDriver {
    func onConnected(units: UnitSystem) -> [[UInt8]] { [] }
    func parseData(_ bytes: [UInt8], from characteristic: String, units: UnitSystem) -> [ScaleReading] {
        parseData(bytes, units: units)
    }
    func ackWeight() -> [UInt8]? { nil }
    func ackImpedance() -> [UInt8]? { nil }
}

public enum BLEUUIDHelper {
    /// Expands 16-bit/32-bit BLE short UUIDs (e.g. "FFF0" / "181D") into canonical lowercase 128-bit UUID strings.
    public static func normalize(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned.count == 4 {
            return "0000\(cleaned)-0000-1000-8000-00805f9b34fb"
        }
        if cleaned.count == 8 {
            return "\(cleaned)-0000-1000-8000-00805f9b34fb"
        }
        return cleaned
    }
}

// MARK: - 1. Vitafit / Fitdays Protocol (0xFFF0)

public enum VitafitProtocol {
    public static let serviceUUID = "0000fff0-0000-1000-8000-00805f9b34fb"
    public static let notifyUUID = "0000fff1-0000-1000-8000-00805f9b34fb"
    public static let writeUUID = "0000fff2-0000-1000-8000-00805f9b34fb"

    private static let headerScale: UInt8 = 0x5A
    private static let headerPhone: UInt8 = 0xA5
    private static let product: UInt8 = 0x26
    private static let trailer: UInt8 = 0xAA

    public static let typeWeight: UInt8 = 0x10
    public static let typeImpedance: UInt8 = 0x11
    public static let typeUnit: UInt8 = 0x17
    private static let flagStable: UInt8 = 0x02

    public static let unitKg: UInt8 = 0x01
    public static let unitLb: UInt8 = 0x02
    public static let unitSt: UInt8 = 0x03

    public static func unitByte(_ units: UnitSystem) -> UInt8 {
        switch units {
        case .metric: return unitKg
        case .imperial: return unitLb
        }
    }

    public enum Frame: Equatable, Sendable {
        case weight(kg: Double, stable: Bool, flag: Int)
        case impedance(ohm: Int)
        case other(type: Int, data: [UInt8])
    }

    public static func command(type: UInt8, data: [UInt8] = []) -> [UInt8] {
        frame(header: headerPhone, type: type, data: data)
    }

    public static func scaleFrame(type: UInt8, data: [UInt8]) -> [UInt8] {
        frame(header: headerScale, type: type, data: data)
    }

    private static func frame(header: UInt8, type: UInt8, data: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: data.count + 6)
        out[0] = header
        out[1] = UInt8((data.count + 4) & 0xFF)
        out[2] = product
        out[3] = type
        for i in data.indices {
            out[4 + i] = data[i]
        }
        out[out.count - 2] = checksum(out, from: 1, toExclusive: out.count - 2)
        out[out.count - 1] = trailer
        return out
    }

    public static func unitCommand(_ units: UnitSystem) -> [UInt8] {
        command(type: typeUnit, data: [unitByte(units)])
    }

    public static func hello(_ units: UnitSystem = .metric) -> [[UInt8]] {
        [
            command(type: 0x33, data: [0x00]),
            command(type: 0x44),
            unitCommand(units),
        ]
    }

    public static func ackWeight() -> [UInt8] {
        command(type: typeWeight, data: [flagStable])
    }

    public static func ackImpedance() -> [UInt8] {
        command(type: typeImpedance, data: [0x00])
    }

    public static func parse(_ bytes: [UInt8]) -> Frame? {
        guard isValid(bytes) else { return nil }
        let type = bytes[3]
        let data = Array(bytes[4..<(bytes.count - 2)])
        if type == typeWeight && bytes.count >= 12 {
            let flag = Int(bytes[4])
            let raw = (Int(bytes[8]) << 8) | Int(bytes[9])
            return .weight(kg: Double(raw) / 100.0, stable: bytes[4] == flagStable, flag: flag)
        }
        if type == typeImpedance && bytes.count >= 13 {
            let ohm = (Int(bytes[9]) << 8) | Int(bytes[10])
            return .impedance(ohm: ohm)
        }
        return .other(type: Int(type), data: data)
    }

    public static func isValid(_ bytes: [UInt8]) -> Bool {
        guard bytes.count >= 6 else { return false }
        guard bytes[0] == headerScale else { return false }
        guard bytes[2] == product else { return false }
        guard bytes.last == trailer else { return false }
        guard Int(bytes[1]) == bytes.count - 2 else { return false }
        return checksum(bytes, from: 1, toExclusive: bytes.count - 2) == bytes[bytes.count - 2]
    }

    private static func checksum(_ frame: [UInt8], from: Int, toExclusive: Int) -> UInt8 {
        var acc: UInt8 = 0
        for i in from..<toExclusive {
            acc ^= frame[i]
        }
        return acc
    }

    public final class Assembler {
        private var buffer: [UInt8] = []

        public init() {}

        public func feed(_ chunk: [UInt8]) -> [[UInt8]] {
            buffer.append(contentsOf: chunk)
            var out: [[UInt8]] = []
            while true {
                guard let start = buffer.firstIndex(of: VitafitProtocol.headerScale) else {
                    buffer.removeAll()
                    break
                }
                if start > 0 {
                    buffer.removeFirst(start)
                }
                if buffer.count < 2 { break }
                let total = Int(buffer[1]) + 2
                if total < 6 || total > 64 {
                    buffer.removeFirst()
                    continue
                }
                if buffer.count < total { break }
                let candidate = Array(buffer[0..<total])
                if VitafitProtocol.isValid(candidate) {
                    out.append(candidate)
                    buffer.removeFirst(total)
                } else {
                    buffer.removeFirst()
                }
            }
            return out
        }

        public func reset() {
            buffer.removeAll()
        }
    }

    public static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    public static func fromHex(_ text: String) -> [UInt8] {
        text.split(whereSeparator: { $0.isWhitespace })
            .compactMap { UInt8($0, radix: 16) }
    }
}

public struct VitafitScaleDriver: ScaleDriver {
    public static let shared = VitafitScaleDriver()
    public let name = "Vitafit / Fitdays"

    public func match(serviceUUIDs: Set<String>, charUUIDs: Set<String>) -> DriverEndpoints? {
        if serviceUUIDs.contains(VitafitProtocol.serviceUUID) && charUUIDs.contains(VitafitProtocol.notifyUUID) {
            return DriverEndpoints(
                serviceUUID: VitafitProtocol.serviceUUID,
                notifyUUID: VitafitProtocol.notifyUUID,
                writeUUID: charUUIDs.contains(VitafitProtocol.writeUUID) ? VitafitProtocol.writeUUID : nil
            )
        }
        return nil
    }

    public func onConnected(units: UnitSystem) -> [[UInt8]] {
        VitafitProtocol.hello(units)
    }

    public func parseData(_ bytes: [UInt8], units: UnitSystem) -> [ScaleReading] {
        guard let frame = VitafitProtocol.parse(bytes) else { return [] }
        switch frame {
        case .weight(let kg, let stable, _):
            return [.weight(kg: kg, stable: stable)]
        case .impedance(let ohm):
            return [.impedance(ohm: ohm)]
        case .other:
            return []
        }
    }

    public func ackWeight() -> [UInt8]? { VitafitProtocol.ackWeight() }
    public func ackImpedance() -> [UInt8]? { VitafitProtocol.ackImpedance() }
}

// MARK: - 2. Renpho / Yolanda Protocol (0xFFE0 / 0xFAF0)

public enum RenphoProtocol {
    public static let serviceFFE0 = "0000ffe0-0000-1000-8000-00805f9b34fb"
    public static let notifyFFE1 = "0000ffe1-0000-1000-8000-00805f9b34fb"
    public static let writeFFE2 = "0000ffe2-0000-1000-8000-00805f9b34fb"

    public static let serviceFAF0 = "0000faf0-0000-1000-8000-00805f9b34fb"
    public static let notifyFAF1 = "0000faf1-0000-1000-8000-00805f9b34fb"
    public static let writeFAF2 = "0000faf2-0000-1000-8000-00805f9b34fb"

    public static func parse(_ bytes: [UInt8], units: UnitSystem = .metric) -> [ScaleReading] {
        guard bytes.count >= 4 else { return [] }

        // 1. Fitdays / Vitafit OEM frame
        if bytes[0] == 0x5A, let frame = VitafitProtocol.parse(bytes) {
            switch frame {
            case .weight(let kg, let stable, _): return [.weight(kg: kg, stable: stable)]
            case .impedance(let ohm): return [.impedance(ohm: ohm)]
            case .other: break
            }
        }

        // 2. Standard Yolanda QN-Scale format
        let header = bytes[0]
        var out: [ScaleReading] = []

        switch header {
        case 0x0D, 0x0F, 0x0A:
            if bytes.count >= 5 {
                let status = Int(bytes[2])
                let stable = header == 0x0F || (status & 0x01) != 0 || status == 0x02 || status == 0x03
                let rawWeight = (Int(bytes[3]) << 8) | Int(bytes[4])
                if (200...30000).contains(rawWeight) {
                    out.append(.weight(kg: Double(rawWeight) / 100.0, stable: stable))
                    if bytes.count >= 7 && stable {
                        let rawImp = (Int(bytes[5]) << 8) | Int(bytes[6])
                        if (100...2000).contains(rawImp) {
                            out.append(.impedance(ohm: rawImp))
                        }
                    }
                }
            }
        case 0x02, 0x10:
            if bytes.count >= 5 {
                let rawWeight = (Int(bytes[1]) << 8) | Int(bytes[2])
                let status = Int(bytes[3])
                let stable = (status & 0x01) != 0 || header == 0x02
                if (200...30000).contains(rawWeight) {
                    out.append(.weight(kg: Double(rawWeight) / 100.0, stable: stable))
                    if bytes.count >= 6 && stable {
                        let rawImp = (Int(bytes[4]) << 8) | Int(bytes[5])
                        if (100...2000).contains(rawImp) {
                            out.append(.impedance(ohm: rawImp))
                        }
                    }
                }
            }
        default:
            break
        }
        return out
    }

    public static func hello(_ units: UnitSystem) -> [[UInt8]] {
        let unitByte: UInt8 = (units == .metric) ? 0x01 : 0x02
        return [
            [0x02, 0x01, unitByte],
            VitafitProtocol.command(type: VitafitProtocol.typeUnit, data: [VitafitProtocol.unitByte(units)]),
        ]
    }

    public static func ackWeight() -> [UInt8] {
        [0x0D, 0x01, 0x01]
    }

    public static func parseAdvertisement(_ data: [UInt8]) -> ScaleReading? {
        guard data.count >= 5 else { return nil }
        let status = Int(data[2])
        let stable = (status & 0x01) != 0 || (status & 0x02) != 0
        let rawWeight = (Int(data[3]) << 8) | Int(data[4])
        guard (200...30000).contains(rawWeight) else { return nil }
        let kg = Double(rawWeight) / 100.0
        var ohm: Int? = nil
        if data.count >= 7 && stable {
            let imp = (Int(data[5]) << 8) | Int(data[6])
            if (100...2000).contains(imp) {
                ohm = imp
            }
        }
        return stable ? .complete(kg: kg, ohm: ohm) : .weight(kg: kg, stable: false)
    }
}

public struct RenphoScaleDriver: ScaleDriver {
    public static let shared = RenphoScaleDriver()
    public let name = "Renpho / Yolanda"

    public func match(serviceUUIDs: Set<String>, charUUIDs: Set<String>) -> DriverEndpoints? {
        if serviceUUIDs.contains(RenphoProtocol.serviceFFE0) && charUUIDs.contains(RenphoProtocol.notifyFFE1) {
            return DriverEndpoints(
                serviceUUID: RenphoProtocol.serviceFFE0,
                notifyUUID: RenphoProtocol.notifyFFE1,
                writeUUID: charUUIDs.contains(RenphoProtocol.writeFFE2) ? RenphoProtocol.writeFFE2 : nil
            )
        }
        if serviceUUIDs.contains(RenphoProtocol.serviceFAF0) && charUUIDs.contains(RenphoProtocol.notifyFAF1) {
            return DriverEndpoints(
                serviceUUID: RenphoProtocol.serviceFAF0,
                notifyUUID: RenphoProtocol.notifyFAF1,
                writeUUID: charUUIDs.contains(RenphoProtocol.writeFAF2) ? RenphoProtocol.writeFAF2 : nil
            )
        }
        return nil
    }

    public func onConnected(units: UnitSystem) -> [[UInt8]] {
        RenphoProtocol.hello(units)
    }

    public func parseData(_ bytes: [UInt8], units: UnitSystem) -> [ScaleReading] {
        RenphoProtocol.parse(bytes, units: units)
    }

    public func ackWeight() -> [UInt8]? {
        RenphoProtocol.ackWeight()
    }
}

// MARK: - 3. Standard Bluetooth SIG Weight Scale / Body Composition Protocol (0x181D / 0x181B)

public enum StandardScaleProtocol {
    public static let serviceWSS = "0000181d-0000-1000-8000-00805f9b34fb"
    public static let charWeightMeasurement = "00002a9d-0000-1000-8000-00805f9b34fb"

    public static let serviceBCS = "0000181b-0000-1000-8000-00805f9b34fb"
    public static let charBodyComposition = "00002a9c-0000-1000-8000-00805f9b34fb"

    /// Parses Bluetooth SIG Weight Measurement (0x2A9D).
    /// Byte 0: Flags (bit 0: 0=SI kg res 0.005, 1=Imperial lb res 0.01). Bytes 1-2: uint16 LE.
    public static func parseWeight(_ bytes: [UInt8]) -> ScaleReading? {
        guard bytes.count >= 3 else { return nil }
        let flags = Int(bytes[0])
        let isImperial = (flags & 0x01) != 0
        let raw = Int(bytes[1]) | (Int(bytes[2]) << 8)
        let kg = isImperial ? (Double(raw) * 0.01) / Units.lbPerKg : Double(raw) * 0.005
        guard kg >= 2.0 && kg <= 400.0 else { return nil }
        return .weight(kg: kg, stable: true)
    }

    /// Parses Bluetooth SIG Body Composition Measurement (0x2A9C) extracting impedance (bit 9).
    public static func parseBodyComposition(_ bytes: [UInt8]) -> ScaleReading? {
        guard bytes.count >= 4 else { return nil }
        let flags = Int(bytes[0]) | (Int(bytes[1]) << 8)
        let hasImpedance = (flags & (1 << 9)) != 0
        guard hasImpedance else { return nil }

        var offset = 4 // flags (2) + body fat % (2)
        if (flags & (1 << 1)) != 0 { offset += 7 } // timestamp
        if (flags & (1 << 2)) != 0 { offset += 1 } // user ID
        if (flags & (1 << 3)) != 0 { offset += 2 } // basal metabolism
        if (flags & (1 << 4)) != 0 { offset += 2 } // muscle percent
        if (flags & (1 << 5)) != 0 { offset += 2 } // muscle mass
        if (flags & (1 << 6)) != 0 { offset += 2 } // fat free mass
        if (flags & (1 << 7)) != 0 { offset += 2 } // soft lean mass
        if (flags & (1 << 8)) != 0 { offset += 2 } // body water mass

        guard bytes.count >= offset + 2 else { return nil }
        let rawOhm = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
        let ohm = Int(Double(rawOhm) * 0.1)
        guard (100...2000).contains(ohm) else { return nil }
        return .impedance(ohm: ohm)
    }

    public static func parse(_ bytes: [UInt8]) -> [ScaleReading] {
        var out: [ScaleReading] = []
        if let w = parseWeight(bytes) { out.append(w) }
        if let b = parseBodyComposition(bytes) { out.append(b) }
        return out
    }
}

public struct StandardWssScaleDriver: ScaleDriver {
    public static let shared = StandardWssScaleDriver()
    public let name = "Standard Bluetooth Scale"

    public func match(serviceUUIDs: Set<String>, charUUIDs: Set<String>) -> DriverEndpoints? {
        if serviceUUIDs.contains(StandardScaleProtocol.serviceWSS)
            && charUUIDs.contains(StandardScaleProtocol.charWeightMeasurement)
        {
            let hasBcs = serviceUUIDs.contains(StandardScaleProtocol.serviceBCS)
                && charUUIDs.contains(StandardScaleProtocol.charBodyComposition)
            return DriverEndpoints(
                serviceUUID: StandardScaleProtocol.serviceWSS,
                notifyUUID: StandardScaleProtocol.charWeightMeasurement,
                isIndication: true,
                secondaryServiceUUID: hasBcs ? StandardScaleProtocol.serviceBCS : nil,
                secondaryNotifyUUID: hasBcs ? StandardScaleProtocol.charBodyComposition : nil,
                secondaryIsIndication: true
            )
        }
        return nil
    }

    public func parseData(_ bytes: [UInt8], units: UnitSystem) -> [ScaleReading] {
        StandardScaleProtocol.parse(bytes)
    }

    /// A body composition message can look like a weight, so each message is only read as what it is.
    public func parseData(_ bytes: [UInt8], from characteristic: String, units: UnitSystem) -> [ScaleReading] {
        switch characteristic {
        case StandardScaleProtocol.charWeightMeasurement:
            return StandardScaleProtocol.parseWeight(bytes).map { [$0] } ?? []
        case StandardScaleProtocol.charBodyComposition:
            return StandardScaleProtocol.parseBodyComposition(bytes).map { [$0] } ?? []
        default:
            return []
        }
    }
}

// MARK: - 4. Xiaomi Mi Scale 1 & Mi Body Composition Scale 2 Protocol (0x181D / 0x181B)

public enum XiaomiScaleProtocol {
    public static let serviceMiScale1 = "0000181d-0000-1000-8000-00805f9b34fb"
    public static let serviceMiScale2 = "0000181b-0000-1000-8000-00805f9b34fb"

    /// Reads the bytes a Xiaomi scale broadcasts. Nil when there is no weight in them that counts, for example the last
    /// one that is still repeated after the person has stepped off.
    public static func parse(_ bytes: [UInt8], isScale2: Bool = true) -> ScaleReading? {
        isScale2 ? parseScale2(bytes) : parseScale1(bytes)
    }

    /// Mi Smart Scale, 10 bytes: status, weight (2), date and time (7).
    private static func parseScale1(_ bytes: [UInt8]) -> ScaleReading? {
        guard bytes.count == 10 else { return nil }
        let status = bytes[0]
        guard status & 0x80 == 0, let kg = kilograms(bytes[1], bytes[2], pounds: status & 0x01 != 0) else { return nil }
        return status & 0x20 != 0 ? .complete(kg: kg, ohm: nil) : .weight(kg: kg, stable: false)
    }

    /// Mi Body Composition Scale 2, 13 bytes: unit, status, date and time (7), impedance (2), weight (2).
    /// The steady weight comes first, and the impedance a few seconds later.
    private static func parseScale2(_ bytes: [UInt8]) -> ScaleReading? {
        guard bytes.count == 13 else { return nil }
        let status = bytes[1]
        guard status & 0x80 == 0, let kg = kilograms(bytes[11], bytes[12], pounds: bytes[0] & 0x01 != 0) else { return nil }
        guard status & 0x20 != 0 else { return .weight(kg: kg, stable: false) }
        let ohm = Int(bytes[9]) | (Int(bytes[10]) << 8)
        if status & 0x02 != 0, (100...2999).contains(ohm) { return .complete(kg: kg, ohm: ohm) }
        return .weight(kg: kg, stable: true)
    }

    /// The number stands for hundredths of a pound, or of half a kilogram.
    private static func kilograms(_ low: UInt8, _ high: UInt8, pounds: Bool) -> Double? {
        let raw = Double(Int(low) | (Int(high) << 8))
        let kg = pounds ? raw / 100.0 / Units.lbPerKg : raw / 200.0
        return (2.0...300.0).contains(kg) ? kg : nil
    }

    /// Whether this comes from a scale that only broadcasts, so that there is no need to connect to it.
    public static func isBroadcast(_ serviceData: [String: [UInt8]]) -> Bool {
        serviceData.contains { uuid, bytes in
            let service = BLEUUIDHelper.normalize(uuid)
            return (service == serviceMiScale1 && bytes.count == 10) || (service == serviceMiScale2 && bytes.count == 13)
        }
    }
}

public struct XiaomiScaleDriver: ScaleDriver {
    public static let shared = XiaomiScaleDriver()
    public let name = "Xiaomi Mi Scale"

    public func match(serviceUUIDs: Set<String>, charUUIDs: Set<String>) -> DriverEndpoints? {
        let hasScale2 = serviceUUIDs.contains(XiaomiScaleProtocol.serviceMiScale2)
        let hasScale1 = serviceUUIDs.contains(XiaomiScaleProtocol.serviceMiScale1)
        if (hasScale1 || hasScale2) && charUUIDs.contains(StandardScaleProtocol.charWeightMeasurement) {
            return DriverEndpoints(
                serviceUUID: hasScale2 ? XiaomiScaleProtocol.serviceMiScale2 : XiaomiScaleProtocol.serviceMiScale1,
                notifyUUID: StandardScaleProtocol.charWeightMeasurement,
                isIndication: true
            )
        }
        return nil
    }

    public func parseData(_ bytes: [UInt8], units: UnitSystem) -> [ScaleReading] {
        if let r = XiaomiScaleProtocol.parse(bytes) {
            return [r]
        }
        return StandardScaleProtocol.parse(bytes)
    }
}

// MARK: - Driver Registry & Brand Detection

public enum ScaleDrivers {
    public static let all: [any ScaleDriver] = [
        VitafitScaleDriver.shared,
        RenphoScaleDriver.shared,
        StandardWssScaleDriver.shared,
        XiaomiScaleDriver.shared,
    ]

    public static func findDriver(serviceUUIDs: Set<String>, charUUIDs: Set<String>) -> (any ScaleDriver, DriverEndpoints)? {
        let normServices = Set(serviceUUIDs.map(BLEUUIDHelper.normalize))
        let normChars = Set(charUUIDs.map(BLEUUIDHelper.normalize))
        for driver in all {
            if let ep = driver.match(serviceUUIDs: normServices, charUUIDs: normChars) {
                return (driver, ep)
            }
        }
        return nil
    }

    public static func detectBrand(name: String?, serviceUUIDs: [String]) -> String? {
        let n = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = n.lowercased()
        let normServices = Set(serviceUUIDs.map(BLEUUIDHelper.normalize))

        if lower.hasPrefix("renpho") || lower.contains("qn-scale") || lower.contains("yolanda")
            || lower.hasPrefix("es-") || lower.hasPrefix("elis") || lower.hasPrefix("r-a")
        {
            return "Renpho Smart Scale"
        }

        if lower.hasPrefix("vitafit") {
            return "Vitafit Scale"
        }
        if lower.contains("fitdays") || lower.contains("senssun")
            || lower.contains("runstar") || lower.contains("wellue")
        {
            return "Fitdays / Vitafit Scale"
        }

        if lower.contains("mi scale") || lower.contains("mibfs") || lower.contains("xiaomi") {
            return "Xiaomi Mi Scale"
        }

        if lower.hasPrefix("beurer") || lower.hasPrefix("bf7") || lower.hasPrefix("bf8")
            || lower.hasPrefix("sanitas") || lower.hasPrefix("sbf")
        {
            return "Beurer / Sanitas Scale"
        }

        if lower.hasPrefix("omron") { return "Omron Scale" }
        if lower.hasPrefix("a&d") || lower.hasPrefix("uc-352") { return "A&D Medical Scale" }
        if lower.contains("eufy") { return "Eufy Smart Scale" }
        if lower.contains("yunmai") { return "Yunmai Scale" }

        if normServices.contains(StandardScaleProtocol.serviceWSS)
            || normServices.contains(StandardScaleProtocol.serviceBCS)
        {
            return "Bluetooth SIG Scale"
        }
        if normServices.contains(RenphoProtocol.serviceFFE0)
            || normServices.contains(RenphoProtocol.serviceFAF0)
        {
            return "Renpho / Yolanda Scale"
        }
        if normServices.contains(VitafitProtocol.serviceUUID) {
            return "Fitdays / Vitafit Scale"
        }

        if lower.contains("scale") || lower.contains("weight")
            || lower.contains("bodyfat") || lower.contains("bia")
        {
            return "Smart Scale"
        }

        return nil
    }

    /// Only looks at data under a scale's own service. Other data in an advertisement, such as the scale's address,
    /// can look like a weight by chance.
    public static func parseAdvertisement(serviceData: [String: [UInt8]]?) -> ScaleReading? {
        if let serviceData = serviceData {
            var normalized: [String: [UInt8]] = [:]
            for (k, v) in serviceData {
                normalized[BLEUUIDHelper.normalize(k)] = v
            }
            if let d = normalized[XiaomiScaleProtocol.serviceMiScale2],
               let r = XiaomiScaleProtocol.parse(d, isScale2: true)
            {
                return r
            }
            if let d = normalized[XiaomiScaleProtocol.serviceMiScale1],
               let r = XiaomiScaleProtocol.parse(d, isScale2: false)
            {
                return r
            }
            if let d = normalized[RenphoProtocol.serviceFFE0],
               let r = RenphoProtocol.parseAdvertisement(d)
            {
                return r
            }
        }
        return nil
    }
}

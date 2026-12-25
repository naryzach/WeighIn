import Foundation

public struct WeighInResult: Equatable, Sendable {
    public let kg: Double
    public let impedanceOhm: Int?

    public init(kg: Double, impedanceOhm: Int?) {
        self.kg = kg
        self.impedanceOhm = impedanceOhm
    }
}

/// Pure weigh-in stabilization state machine: live unstable readings -> locked stable weight ->
/// optional impedance measurement with timeout -> done.
public final class WeighInMachine {
    public static let minKg: Double = 2.0
    public static let maxKg: Double = 400.0

    public enum Effect: Equatable, Sendable {
        case send([UInt8])
        case live(kg: Double, stable: Bool)
        case measuring(kg: Double)
        case done(WeighInResult)
    }

    private enum Phase {
        case weighing
        case measuring
        case done
    }

    private let units: UnitSystem
    private let impedanceWaitMs: Int64
    private var phase: Phase = .weighing
    private var latchedKg: Double = 0.0
    private var latchedAt: Int64 = 0

    public var isDone: Bool { phase == .done }

    public init(units: UnitSystem = .metric, impedanceWaitMs: Int64 = 15_000) {
        self.units = units
        self.impedanceWaitMs = impedanceWaitMs
    }

    public func onConnected(driver: any ScaleDriver = VitafitScaleDriver.shared) -> [Effect] {
        driver.onConnected(units: units).map { .send($0) }
    }

    public func onReading(
        _ reading: ScaleReading,
        nowMs: Int64,
        driver: any ScaleDriver = VitafitScaleDriver.shared
    ) -> [Effect] {
        guard phase != .done else { return [] }
        switch reading {
        case .weight(let kg, let stable):
            return onWeight(kg: kg, stable: stable, nowMs: nowMs, ack: driver.ackWeight())
        case .impedance(let ohm):
            return onImpedance(ohmRaw: ohm, ack: driver.ackImpedance())
        case .complete(let kg, let ohm):
            return onComplete(kg: kg, ohmRaw: ohm)
        }
    }

    public func onFrame(_ frame: VitafitProtocol.Frame, nowMs: Int64) -> [Effect] {
        guard phase != .done else { return [] }
        switch frame {
        case .weight(let kg, let stable, _):
            return onWeight(kg: kg, stable: stable, nowMs: nowMs, ack: VitafitProtocol.ackWeight())
        case .impedance(let ohm):
            return onImpedance(ohmRaw: ohm, ack: VitafitProtocol.ackImpedance())
        case .other:
            return []
        }
    }

    /// Periodically called to finish a weigh-in whose impedance never arrived.
    public func onTick(nowMs: Int64) -> [Effect] {
        guard phase == .measuring, nowMs - latchedAt >= impedanceWaitMs else { return [] }
        phase = .done
        return [.done(WeighInResult(kg: latchedKg, impedanceOhm: nil))]
    }

    private func onWeight(kg: Double, stable: Bool, nowMs: Int64, ack: [UInt8]?) -> [Effect] {
        guard phase != .measuring else { return [] }
        guard kg >= Self.minKg && kg <= Self.maxKg else { return [] }
        if !stable {
            return [.live(kg: kg, stable: false)]
        }
        phase = .measuring
        latchedKg = kg
        latchedAt = nowMs
        var effects: [Effect] = [.live(kg: kg, stable: true)]
        if let ack = ack {
            effects.append(.send(ack))
        }
        effects.append(.measuring(kg: kg))
        return effects
    }

    private func onImpedance(ohmRaw: Int, ack: [UInt8]?) -> [Effect] {
        guard phase == .measuring else { return [] }
        phase = .done
        let ohm: Int? = ohmRaw > 0 ? ohmRaw : nil
        var effects: [Effect] = []
        if let ack = ack {
            effects.append(.send(ack))
        }
        effects.append(.done(WeighInResult(kg: latchedKg, impedanceOhm: ohm)))
        return effects
    }

    private func onComplete(kg: Double, ohmRaw: Int?) -> [Effect] {
        guard phase != .done else { return [] }
        guard kg >= Self.minKg && kg <= Self.maxKg else { return [] }
        phase = .done
        latchedKg = kg
        let ohm: Int? = ohmRaw.flatMap { $0 > 0 ? $0 : nil }
        return [.live(kg: kg, stable: true), .done(WeighInResult(kg: kg, impedanceOhm: ohm))]
    }
}

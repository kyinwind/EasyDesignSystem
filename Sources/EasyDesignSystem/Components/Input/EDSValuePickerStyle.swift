import SwiftUI

public enum EDSValuePickerStyle: Sendable {
    case compact, ruler, popover
}

private struct EDSValuePickerStyleKey: EnvironmentKey {
    static let defaultValue: EDSValuePickerStyle = .compact
}

extension EnvironmentValues {
    var edsValuePickerStyle: EDSValuePickerStyle {
        get { self[EDSValuePickerStyleKey.self] }
        set { self[EDSValuePickerStyleKey.self] = newValue }
    }
}

public extension View {
    func edsValuePickerStyle(_ style: EDSValuePickerStyle) -> some View {
        environment(\.edsValuePickerStyle, style)
    }
}

struct EDSValueScale {
    let range: ClosedRange<Double>
    let step: Double

    var isValid: Bool {
        range.lowerBound.isFinite && range.upperBound.isFinite &&
        step.isFinite && step > 0 &&
        ((range.upperBound - range.lowerBound) / step).isFinite
    }

    func normalized(_ value: Double) -> Double {
        guard isValid else { return 0 }
        guard value.isFinite else { return range.lowerBound }
        let clamped = min(range.upperBound, max(range.lowerBound, value))
        if clamped == range.upperBound { return clamped }
        let index = ((clamped - range.lowerBound) / step).rounded()
        let grid = min(range.upperBound, max(range.lowerBound, range.lowerBound + index * step))
        return abs(range.upperBound - clamped) < abs(grid - clamped) ? range.upperBound : grid
    }

    func advanced(_ value: Double, by count: Double) -> Double {
        guard isValid else { return 0 }
        let current = normalized(value)
        if count < 0 && current == range.upperBound {
            let index = (range.upperBound - range.lowerBound) / step
            let last = floor(index)
            if index - last > 1e-9 {
                return normalized(range.lowerBound + (last + count + 1) * step)
            }
        }
        return normalized(current + count * step)
    }

    func fraction(_ value: Double) -> Double {
        guard isValid, range.upperBound > range.lowerBound else { return 0 }
        return (normalized(value) - range.lowerBound) / (range.upperBound - range.lowerBound)
    }
}

extension EDSValueScale {
    struct Tick {
        let value: Double
        let major: Bool
    }

    /// Major ticks are anchored to the lower bound, not the moving selection.
    /// The upper bound remains a separate tick if it is off the regular grid.
    func visibleTicks(around value: Double, radius: Int, majorInterval: Int) -> [Tick] {
        guard isValid else { return [] }
        let current = normalized(value)
        let index = ((current - range.lowerBound) / step).rounded()
        let interval = Double(max(1, majorInterval))
        let radius = max(0, min(250, radius))
        var ticks: [Tick] = []
        for offset in -radius...radius {
            let i = index + Double(offset)
            let tick = range.lowerBound + i * step
            guard i >= 0, tick <= range.upperBound + step * 1e-8 else { continue }
            let bounded = min(tick, range.upperBound)
            if ticks.last?.value == bounded { continue }
            ticks.append(Tick(value: bounded, major: i.truncatingRemainder(dividingBy: interval) == 0 || bounded == range.upperBound))
        }
        if abs(range.upperBound - current) / step <= Double(radius) + 1,
           !ticks.contains(where: { abs($0.value - range.upperBound) < step * 1e-8 }) {
            ticks.append(Tick(value: range.upperBound, major: true))
        }
        return ticks
    }
}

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

import SwiftUI

public enum EDSDurationUnit: Sendable {
    case milliseconds, seconds, minutes
    var symbol: String {
        switch self {
        case .milliseconds: "ms"
        case .seconds: "s"
        case .minutes: "min"
        }
    }
}

/// The binding is expressed in the specified unit; no implicit conversion occurs.
public struct EDSDurationPicker: View {
    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let step: Double
    private let unit: EDSDurationUnit
    private let precision: Int?
    private let presets: [Double]

    public init(value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                unit: EDSDurationUnit = .milliseconds, precision: Int? = nil,
                presets: [Double] = []) {
        self._value = value
        self.range = range
        self.step = step
        self.unit = unit
        self.precision = precision
        self.presets = presets
    }

    public var body: some View {
        EDSValuePicker(value: $value, range: range, step: step, suffix: unit.symbol,
                       precision: precision, presets: presets)
    }
}

import SwiftUI

public enum EDSRulerBoundsPlacement: String, CaseIterable, Sendable {
    case top, bottom, hidden
}

/// Presentation only. Range, value and step remain owned by the picker.
public struct EDSRulerConfiguration: Sendable {
    public var showsValue: Bool
    public var showsStepButtons: Bool
    public var boundsPlacement: EDSRulerBoundsPlacement
    public var showsTickLabels: Bool
    public var showsUnit: Bool
    public var showsBackground: Bool
    public var rulerHeight: CGFloat
    public var tickSpacing: CGFloat
    public var majorTickInterval: Int
    public var fadesEdges: Bool

    public init(showsValue: Bool = true, showsStepButtons: Bool = true,
                boundsPlacement: EDSRulerBoundsPlacement = .bottom,
                showsTickLabels: Bool = true, showsUnit: Bool = true,
                showsBackground: Bool = true, rulerHeight: CGFloat = 54,
                tickSpacing: CGFloat = 12, majorTickInterval: Int = 5,
                fadesEdges: Bool = false) {
        self.showsValue = showsValue
        self.showsStepButtons = showsStepButtons
        self.boundsPlacement = boundsPlacement
        self.showsTickLabels = showsTickLabels
        self.showsUnit = showsUnit
        self.showsBackground = showsBackground
        self.rulerHeight = rulerHeight
        self.tickSpacing = tickSpacing
        self.majorTickInterval = majorTickInterval
        self.fadesEdges = fadesEdges
    }

    public static let standard = Self()
    public static let compact = Self(boundsPlacement: .top, rulerHeight: 44)
    public static let minimal = Self(showsValue: false, showsStepButtons: false,
                                     boundsPlacement: .hidden, showsBackground: false,
                                     rulerHeight: 44)

    var resolvedHeight: CGFloat {
        max(showsTickLabels ? 32 : 16, min(200, rulerHeight.isFinite ? rulerHeight : 54))
    }
    var resolvedSpacing: CGFloat { max(4, min(100, tickSpacing.isFinite ? tickSpacing : 12)) }
    var resolvedMajorInterval: Int { max(1, majorTickInterval) }
}

private struct EDSRulerConfigurationKey: EnvironmentKey {
    static let defaultValue = EDSRulerConfiguration.standard
}

extension EnvironmentValues {
    var edsRulerConfiguration: EDSRulerConfiguration {
        get { self[EDSRulerConfigurationKey.self] }
        set { self[EDSRulerConfigurationKey.self] = newValue }
    }
}

public extension View {
    /// Configures the inline ruler or the ruler inside a popover.
    func edsRulerConfiguration(_ configuration: EDSRulerConfiguration) -> some View {
        environment(\.edsRulerConfiguration, configuration)
    }
}

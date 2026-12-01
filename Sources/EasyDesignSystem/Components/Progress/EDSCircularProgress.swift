import SwiftUI

public struct EDSCircularProgress: View {
    @Environment(\.edsTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let progress: Double
    private let style: EDSCircularProgressStyle

    public init(progress: Double, style: EDSCircularProgressStyle = .init()) {
        self.progress = progress
        self.style = style
    }

    nonisolated static func normalized(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }

    public var body: some View {
        let fraction = Self.normalized(progress)
        ZStack {
            Circle().strokeBorder(style.trackColor ?? theme.colors.subtleFill, lineWidth: style.resolvedWidth)
            Circle()
                .inset(by: style.resolvedWidth / 2)
                .trim(from: 0, to: CGFloat(fraction))
                .stroke(style.tint ?? theme.colors.primary, style: StrokeStyle(lineWidth: style.resolvedWidth, lineCap: .round))
                .rotationEffect(style.startAngle)
                .opacity(fraction == 0 ? 0 : 1)
        }
        .frame(width: style.resolvedDiameter, height: style.resolvedDiameter)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: fraction)
        .accessibilityLabel(Text("Progress"))
        .accessibilityValue(Text(fraction.formatted(.percent.precision(.fractionLength(0)))))
    }
}

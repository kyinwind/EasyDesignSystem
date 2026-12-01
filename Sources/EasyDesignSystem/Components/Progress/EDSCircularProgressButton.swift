import SwiftUI

public struct EDSCircularProgressButton<Content: View>: View {
    @Environment(\.edsTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let progress: Double
    private let state: EDSProgressButtonState
    private let valueText: String?
    private let valuePlacement: EDSProgressValuePlacement
    private let style: EDSCircularProgressStyle
    private let action: () -> Void
    private let content: Content

    public init(progress: Double, state: EDSProgressButtonState,
                valueText: String? = nil, valuePlacement: EDSProgressValuePlacement = .center,
                style: EDSCircularProgressStyle = .init(), action: @escaping () -> Void,
                @ViewBuilder content: () -> Content) {
        self.progress = progress
        self.state = state
        self.valueText = valueText
        self.valuePlacement = valuePlacement
        self.style = style
        self.action = action
        self.content = content()
    }

    private var background: Color {
        switch state {
        case .idle: style.idleBackground ?? theme.colors.subtleFill
        case .running: style.runningBackground ?? theme.colors.primary.opacity(0.22)
        case .paused: style.pausedBackground ?? theme.colors.warning.opacity(0.18)
        case .completed: style.completedBackground ?? theme.colors.success.opacity(0.22)
        }
    }

    private var displayedValue: String {
        valueText ?? EDSCircularProgress.normalized(progress).formatted(.percent.precision(.fractionLength(0)))
    }

    private var valueLabel: some View {
        Text(verbatim: displayedValue)
            .edsFont(.bodyStrong, tokens: theme.typography)
            .monospacedDigit()
            .foregroundStyle(theme.colors.textPrimary)
    }

    public var body: some View {
        VStack(spacing: theme.spacing.xs) {
            if valuePlacement == .top { valueLabel }
            ZStack {
                EDSCircularProgress(progress: progress, style: style)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Button(action: action) {
                    VStack(spacing: theme.spacing.xs) {
                        if valuePlacement == .center { valueLabel }
                        content
                    }
                    .padding(theme.spacing.xs)
                    .frame(width: style.innerDiameter, height: style.innerDiameter)
                    .background(background, in: Circle())
                    .clipShape(Circle())
                    .contentShape(Circle())
                }
                .buttonStyle(EDSCircularPressStyle())
                .accessibilityValue(Text(verbatim: displayedValue))
            }
            if valuePlacement == .bottom { valueLabel }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: state)
    }
}

public extension EDSCircularProgressButton where Content == EDSProgressButtonLabel {
    init(progress: Double, state: EDSProgressButtonState,
         valueText: String? = nil, valuePlacement: EDSProgressValuePlacement = .center,
         style: EDSCircularProgressStyle = .init(), title: String? = nil,
         action: @escaping () -> Void) {
        self.init(progress: progress, state: state, valueText: valueText,
                  valuePlacement: valuePlacement, style: style, action: action) {
            EDSProgressButtonLabel(state: state, title: title)
        }
    }
}

public struct EDSProgressButtonLabel: View {
    @Environment(\.edsTheme) private var theme
    let state: EDSProgressButtonState
    let title: String?

    public var body: some View {
        VStack(spacing: theme.spacing.xs) {
            if let title { Text(verbatim: title) }
            else {
                switch state {
                case .idle: Text("Start")
                case .running: Text("Pause")
                case .paused: Text("Resume")
                case .completed: Text("Completed")
                }
            }
            Image(systemName: state == .running ? "pause.fill" : state == .completed ? "checkmark" : "play.fill")
                .accessibilityHidden(true)
        }
        .edsFont(.body, tokens: theme.typography)
        .foregroundStyle(theme.colors.textPrimary)
    }
}

private struct EDSCircularPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

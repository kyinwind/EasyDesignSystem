import SwiftUI
import Foundation

public struct EDSValuePicker: View {
    @Environment(\.edsTheme) private var theme
    @Environment(\.edsValuePickerStyle) private var style
    @Environment(\.edsRulerConfiguration) private var rulerConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.locale) private var locale
    @Binding private var value: Double
    private let scale: EDSValueScale
    private let suffix: String
    private let precision: Int?
    private let presets: [Double]
    @State private var showingPopover = false
    @State private var editing = false
    @State private var draft = ""
    @GestureState private var dragOffset: CGFloat = 0
    @State private var dragOrigin: Double?
    @FocusState private var inputFocused: Bool

    public init(value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                suffix: String = "", precision: Int? = nil, presets: [Double] = []) {
        self._value = value
        self.scale = EDSValueScale(range: range, step: step)
        self.suffix = suffix
        self.precision = precision
        self.presets = presets
    }

    private var current: Double { scale.normalized(value) }
    private var enabled: Bool { isEnabled && scale.isValid }
    private var digits: Int {
        if let precision { return min(12, max(0, precision)) }
        guard scale.isValid else { return 0 }
        for n in 0...12 {
            let factor = pow(10.0, Double(n))
            if [scale.step, scale.range.lowerBound, scale.range.upperBound].allSatisfy({
                let scaled = $0 * factor
                return scaled.isFinite && abs(scaled - scaled.rounded()) < 1e-7
            }) { return n }
        }
        return 12
    }

    private func format(_ number: Double) -> String {
        number.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    private func change(_ number: Double) {
        guard enabled, number.isFinite else { return }
        value = scale.normalized(number)
    }

    private func advance(_ count: Double) {
        change(scale.advanced(current, by: count))
    }

    public var body: some View {
        Group {
            switch style {
            case .compact: compact
            case .ruler: ruler
            case .popover:
                Button { showingPopover = true } label: {
                    VStack(spacing: theme.spacing.xxs) {
                        HStack(spacing: theme.spacing.xs) {
                            readout()
                            Image(systemName: "chevron.down").font(.caption2)
                                .foregroundStyle(theme.colors.textSecondary)
                        }
                        rangeLine
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(theme.spacing.sm)
                    .background(theme.colors.subtleFill, in: RoundedRectangle(cornerRadius: theme.radius.sm))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showingPopover) {
                    ruler
                        .padding(16)
                        .frame(width: 300)
                        .presentationCompactAdaptation(.popover)
                }
            }
        }
        .disabled(!scale.isValid)
        .opacity(enabled ? 1 : 0.55)
        .onChange(of: enabled) { _, newValue in
            if !newValue { editing = false; showingPopover = false; dragOrigin = nil }
        }
        .onChange(of: dragOffset) { _, offset in
            if offset == 0 { dragOrigin = nil }
        }
    }

    private func readout(showsUnit: Bool = true) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxs) {
            Text(verbatim: scale.isValid ? format(current) : "—")
                .edsFont(.bodyStrong, tokens: theme.typography)
                .monospacedDigit()
                .foregroundStyle(theme.colors.primary)
            if showsUnit && !suffix.isEmpty {
                Text(verbatim: suffix)
                    .edsFont(.caption, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textSecondary)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func editableReadout(showsUnit: Bool = true) -> some View {
        Group {
            if editing {
                HStack(spacing: 4) {
                    TextField("Value", text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .monospacedDigit()
                        .frame(minWidth: 72, idealWidth: 100, maxWidth: 140)
                        .focused($inputFocused)
                        #if os(iOS)
                        .keyboardType(.numbersAndPunctuation)
                        #endif
                        .onSubmit(commit)
                        .onAppear { inputFocused = true }
                    Button(action: commit) { Image(systemName: "checkmark") }
                        .accessibilityLabel(Text("Confirm"))
                    Button { editing = false } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Text("Cancel"))
                }
                .buttonStyle(.plain)
            } else {
                readout(showsUnit: showsUnit).padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .onTapGesture { draft = format(current); editing = true }
                    .gesture(drag(direction: 1))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Value"))
                    .accessibilityValue(Text(verbatim: format(current) + " " + suffix))
                    .accessibilityAction { draft = format(current); editing = true }
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: advance(1)
                        case .decrement: advance(-1)
                        @unknown default: break
                        }
                    }
            }
        }
    }

    private func commit() {
        if let number = try? Double(draft, format: .number.locale(locale)), number.isFinite {
            change(number)
            editing = false
        }
    }

    private func drag(direction: Double, spacing: CGFloat = 12) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($dragOffset) { gesture, offset, _ in offset = gesture.translation.width }
            .onChanged { gesture in
                guard enabled else { return }
                if dragOrigin == nil { dragOrigin = current }
                let steps = (Double(gesture.translation.width) * direction / Double(spacing)).rounded()
                if let origin = dragOrigin { change(scale.advanced(origin, by: steps)) }
            }
            .onEnded { _ in dragOrigin = nil }
    }

    private func stepButton(_ increment: Bool) -> some View {
        Button { advance(increment ? 1 : -1) } label: {
            Image(systemName: increment ? "plus" : "minus")
                .font(.body.weight(.medium))
                .foregroundStyle(theme.colors.textSecondary)
                #if os(iOS)
                .frame(width: 44, height: 44)
                #else
                .frame(width: 28, height: 28)
                #endif
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled || (increment ? current >= scale.range.upperBound : current <= scale.range.lowerBound))
        .accessibilityLabel(increment ? Text("Increase") : Text("Decrease"))
    }

    private var rangeLine: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.colors.textSecondary.opacity(0.18))
                Capsule().fill(theme.colors.primary)
                    .frame(width: geometry.size.width * CGFloat(scale.fraction(current)))
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }

    private var compact: some View {
        VStack(spacing: theme.spacing.xxs) {
            HStack(spacing: theme.spacing.xxs) {
                stepButton(false)
                editableReadout()
                stepButton(true)
            }
            rangeLine
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(theme.spacing.xs)
        .background(theme.colors.subtleFill, in: RoundedRectangle(cornerRadius: theme.radius.sm))
    }

    private var ruler: some View {
        let configuration = rulerConfiguration
        return VStack(spacing: theme.spacing.xs) {
            if configuration.showsValue || configuration.showsStepButtons || configuration.boundsPlacement == .top {
                rulerHeader
            }
            rulerTicks
            if configuration.boundsPlacement == .bottom {
                HStack {
                    boundLabel(false)
                    Spacer()
                    boundLabel(true)
                }
            }
            if !presets.isEmpty && scale.isValid {
                EDSFlowLayout(horizontalSpacing: theme.spacing.xs, verticalSpacing: theme.spacing.xs) {
                    ForEach(Array(presets.enumerated()), id: \.offset) { _, preset in
                        if preset.isFinite && scale.range.contains(preset) {
                            Button { change(preset) } label: {
                                Text(verbatim: format(preset) + suffix)
                                    .edsFont(.caption, tokens: theme.typography)
                                    .padding(theme.spacing.xs)
                                    .background(theme.colors.primary.opacity(abs(current - scale.normalized(preset)) < scale.step * 1e-8 ? 0.24 : 0.06),
                                                in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(configuration.showsBackground ? theme.spacing.sm : 0)
        .background {
            if configuration.showsBackground {
                RoundedRectangle(cornerRadius: theme.radius.md).fill(theme.colors.subtleFill)
            }
        }
    }

    private func boundLabel(_ upper: Bool) -> some View {
        Text(verbatim: scale.isValid ? format(upper ? scale.range.upperBound : scale.range.lowerBound) : "—")
            .edsFont(.caption, tokens: theme.typography)
            .foregroundStyle(theme.colors.textSecondary)
            .monospacedDigit()
    }

    private var rulerHeader: some View {
        let configuration = rulerConfiguration
        return HStack(spacing: theme.spacing.xs) {
            HStack(spacing: theme.spacing.xxs) {
                if configuration.boundsPlacement == .top { boundLabel(false) }
                if configuration.showsStepButtons { stepButton(false) }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            if configuration.showsValue {
                editableReadout(showsUnit: configuration.showsUnit)
            }
            HStack(spacing: theme.spacing.xxs) {
                Spacer(minLength: 0)
                if configuration.showsStepButtons { stepButton(true) }
                if configuration.boundsPlacement == .top { boundLabel(true) }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var rulerTicks: some View {
        let configuration = rulerConfiguration
        let height = configuration.resolvedHeight
        let spacing = configuration.resolvedSpacing
        return GeometryReader { geometry in
            let center = geometry.size.width / 2
            let baseline = height - (configuration.showsTickLabels ? 19 : 2)
            let ticks = scale.visibleTicks(around: current, radius: min(250, Int(min(250, ceil(center / spacing) + 2))), majorInterval: configuration.resolvedMajorInterval)
            ZStack(alignment: .topLeading) {
                ForEach(ticks, id: \.value) { tick in
                    let x = center + CGFloat((tick.value - current) / scale.step) * spacing
                    let selected = abs(tick.value - current) < scale.step * 1e-8
                    let length = min(baseline, selected ? 28 : tick.major ? 22 : 12)
                    Capsule()
                        .fill(selected ? theme.colors.primary : theme.colors.textSecondary.opacity(0.65))
                        .frame(width: selected ? 3 : 1, height: length)
                        .position(x: x, y: baseline - length / 2)
                    if configuration.showsTickLabels && (tick.major || (selected && !configuration.showsValue)) &&
                        (configuration.showsValue || selected || abs(x - center) >= 36) {
                        Text(verbatim: format(tick.value) + (selected && !configuration.showsValue && configuration.showsUnit && !suffix.isEmpty ? " " + suffix : ""))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(selected ? theme.colors.primary : theme.colors.textSecondary)
                            .fixedSize()
                            .position(x: x, y: baseline + 10)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .mask {
                if configuration.fadesEdges {
                    LinearGradient(stops: [.init(color: .clear, location: 0),
                                           .init(color: .black, location: 0.10),
                                           .init(color: .black, location: 0.90),
                                           .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                } else { Rectangle() }
            }
            .contentShape(Rectangle())
            .gesture(drag(direction: -1, spacing: spacing))
            .clipped()
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Value ruler"))
        .accessibilityValue(Text(verbatim: format(current) + " " + suffix))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: advance(1)
            case .decrement: advance(-1)
            @unknown default: break
            }
        }
    }
}

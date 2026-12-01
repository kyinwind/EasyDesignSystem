import SwiftUI
import Foundation

public struct EDSValuePicker: View {
    @Environment(\.edsTheme) private var theme
    @Environment(\.edsValuePickerStyle) private var style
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
                            readout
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

    private var readout: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxs) {
            Text(verbatim: scale.isValid ? format(current) : "—")
                .edsFont(.bodyStrong, tokens: theme.typography)
                .monospacedDigit()
                .foregroundStyle(theme.colors.primary)
            if !suffix.isEmpty {
                Text(verbatim: suffix)
                    .edsFont(.caption, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textSecondary)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var editableReadout: some View {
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
                readout.padding(.vertical, 6)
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

    private func drag(direction: Double) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($dragOffset) { gesture, offset, _ in offset = gesture.translation.width }
            .onChanged { gesture in
                guard enabled else { return }
                if dragOrigin == nil { dragOrigin = current }
                let steps = (Double(gesture.translation.width) * direction / 12).rounded()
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
                editableReadout
                stepButton(true)
            }
            rangeLine
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(theme.spacing.xs)
        .background(theme.colors.subtleFill, in: RoundedRectangle(cornerRadius: theme.radius.sm))
    }

    private var ruler: some View {
        VStack(spacing: theme.spacing.sm) {
            HStack {
                stepButton(false)
                Spacer(minLength: 4)
                editableReadout
                Spacer(minLength: 4)
                stepButton(true)
            }
            GeometryReader { geometry in
                let center = geometry.size.width / 2
                ZStack(alignment: .top) {
                    ForEach(-25...25, id: \.self) { offset in
                        let tick = current + Double(offset) * scale.step
                        let x = center + CGFloat(offset) * 12
                        if scale.isValid && tick >= scale.range.lowerBound - scale.step * 1e-8 &&
                            tick <= scale.range.upperBound + scale.step * 1e-8 && x >= 0 && x <= geometry.size.width {
                            VStack(spacing: 4) {
                                Capsule().fill(offset == 0 ? theme.colors.primary : theme.colors.textSecondary.opacity(0.65))
                                    .frame(width: offset == 0 ? 3 : 1, height: offset == 0 ? 28 : offset % 5 == 0 ? 22 : 12)
                                if offset % 5 == 0 {
                                    Text(verbatim: format(tick))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(theme.colors.textSecondary)
                                        .fixedSize()
                                }
                            }
                            .position(x: x, y: 24)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(drag(direction: -1))
                .clipped()
                .accessibilityHidden(true)
            }
            .frame(height: 54)
            HStack {
                Text(verbatim: format(scale.isValid ? scale.range.lowerBound : 0))
                Spacer()
                Text(verbatim: format(scale.isValid ? scale.range.upperBound : 0))
            }
            .edsFont(.caption, tokens: theme.typography)
            .foregroundStyle(theme.colors.textSecondary)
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
        .padding(theme.spacing.sm)
        .background(theme.colors.subtleFill, in: RoundedRectangle(cornerRadius: theme.radius.md))
    }
}

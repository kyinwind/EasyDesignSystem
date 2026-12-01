import SwiftUI
import EasyDesignSystem

/// Interactive gallery of the reusable Components collection.
public struct EDSComponentsShowcase: View {
    @State private var progress = 0.34
    @State private var state: EDSProgressButtonState = .idle
    @State private var placement: EDSProgressValuePlacement = .center
    @State private var diameter = 180.0
    @State private var ringWidth = 8.0
    @State private var ringSpacing = 10.0
    @State private var milliseconds = 250.0
    @State private var seconds = 3.0
    @State private var opacityValue = 80.0
    @State private var enabled = true
    @State private var orange = true
    @State private var dark = true

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("EDS Components").font(.largeTitle.bold())
                Toggle("Orange theme", isOn: $orange)
                Toggle("Dark appearance", isOn: $dark)
                Toggle("Enable controls", isOn: $enabled)
                progressSection
                valueSection
            }
            .padding(24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .easyDesignTheme(orange ? EDSPresetTheme.orange : .blue)
        .preferredColorScheme(dark ? .dark : .light)
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Circular progress").font(.title2.bold())
            let style = EDSCircularProgressStyle(diameter: CGFloat(diameter),
                                                 ringWidth: CGFloat(ringWidth),
                                                 ringSpacing: CGFloat(ringSpacing))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) {
                    plainProgress(style)
                    progressButton(style)
                }
                VStack(spacing: 16) {
                    plainProgress(style)
                    progressButton(style)
                }
            }
            .frame(maxWidth: .infinity)
            .disabled(!enabled)
            Picker("State", selection: $state) {
                Text("Idle").tag(EDSProgressButtonState.idle)
                Text("Running").tag(EDSProgressButtonState.running)
                Text("Paused").tag(EDSProgressButtonState.paused)
                Text("Completed").tag(EDSProgressButtonState.completed)
            }
            .pickerStyle(.segmented)
            Picker("Value placement", selection: $placement) {
                Text("Top").tag(EDSProgressValuePlacement.top)
                Text("Center").tag(EDSProgressValuePlacement.center)
                Text("Bottom").tag(EDSProgressValuePlacement.bottom)
                Text("Hidden").tag(EDSProgressValuePlacement.hidden)
            }
            .pickerStyle(.segmented)
            Slider(value: $progress, in: 0...1) {
                Text("Progress")
            }
            LabeledContent("Diameter") {
                EDSValuePicker(value: $diameter, range: 120...240, step: 10, suffix: "pt")
            }
            LabeledContent("Ring width") {
                EDSValuePicker(value: $ringWidth, range: 2...16, step: 1, suffix: "pt")
            }
            LabeledContent("Ring spacing") {
                EDSValuePicker(value: $ringSpacing, range: 0...20, step: 1, suffix: "pt")
            }
        }
        .easyDesign(.card)
    }

    private func plainProgress(_ style: EDSCircularProgressStyle) -> some View {
        EDSCircularProgress(progress: progress, style: style)
            .overlay {
                Text(progress.formatted(.percent.precision(.fractionLength(0))))
                    .font(.title2.monospacedDigit())
                    .allowsHitTesting(false)
            }
    }

    private func progressButton(_ style: EDSCircularProgressStyle) -> some View {
        EDSCircularProgressButton(progress: progress, state: state,
                                  valueText: "\(Int(progress * 2000)) / 2,000",
                                  valuePlacement: placement, style: style) {
            switch state {
            case .idle, .paused: state = .running
            case .running: state = .paused
            case .completed: state = .idle; progress = 0
            }
        }
    }

    private var valueSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Value and duration pickers").font(.title2.bold())
            LabeledContent("Compact") {
                EDSDurationPicker(value: $milliseconds, range: 100...500, step: 10)
                    .edsValuePickerStyle(.compact)
            }
            LabeledContent("Popover") {
                EDSDurationPicker(value: $milliseconds, range: 100...500, step: 10)
                    .edsValuePickerStyle(.popover)
            }
            Text("Ruler · shared milliseconds binding").font(.headline)
            EDSDurationPicker(value: $milliseconds, range: 100...500, step: 10)
                .edsValuePickerStyle(.ruler)
            Text("Page duration").font(.headline)
            EDSDurationPicker(value: $seconds, range: 0.5...60, step: 0.1,
                              unit: .seconds, presets: [1, 3, 5, 10, 30])
                .edsValuePickerStyle(.ruler)
            LabeledContent("Generic opacity") {
                EDSValuePicker(value: $opacityValue, range: 0...100, step: 5, suffix: "%")
            }
        }
        .disabled(!enabled)
        .easyDesign(.card)
    }
}

#Preview("EDS Components · interactive") {
    EDSComponentsShowcase()
}

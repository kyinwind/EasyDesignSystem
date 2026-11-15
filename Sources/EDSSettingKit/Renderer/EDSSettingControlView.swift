//
//  EDSSettingControlView.swift
//  EDSSettingKit
//
//  控件渲染：item.control → EDS 组件。
//  P0 只做已有八种控件；`.custom` 渲染诊断占位，注册表属 P1。
//

import SwiftUI
import EasyDesignSystem

struct EDSSettingControlView: View {
    @Environment(\.edsTheme) private var theme
    let item: EDSSettingItem
    let session: EDSSettingSession
    let registry: EDSSettingRowRegistry

    var body: some View {
        Group {
            switch item.control {
            case .toggle(let source):
                toggle(source)
            case .choice(let source, let style, let options):
                choice(source, style: style, options: options)
            case .number(let source, let range, let step, let style):
                number(source, range: range, step: step, style: style)
            case .integer(let source, let range, let step):
                integer(source, range: range, step: step)
            case .text(let source, let placeholder, let kind):
                text(source, placeholder: placeholder, kind: kind)
            case .readOnly(let text):
                text.resolved()
                    .edsFont(.bodyStrong, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textSecondary)
            case .action(let action):
                actionView(action)
            case .custom:
                customRow
            }
        }
        .disabled(item.isDisabled || isBusy)
    }

    // MARK: 控件

    private func toggle(_ source: EDSSettingSource<Bool>) -> some View {
        Toggle(isOn: binding(source, fallback: false)) {
            EmptyView()
        }
        .labelsHidden()
        .toggleStyle(.switch)
        .tint(theme.colors.primary)
    }

    @ViewBuilder
    private func choice(
        _ source: EDSSettingSource<String>,
        style: EDSChoiceStyle,
        options: [EDSSettingOption]
    ) -> some View {
        let selection = binding(source, fallback: options.first?.value ?? "")
        if style == .page {
            NavigationLink {
                EDSSettingChoiceListPage(
                    title: item.title.resolved(),
                    options: options,
                    selection: selection
                )
            } label: {
                HStack(spacing: theme.spacing.xs) {
                    currentOptionTitle(options, value: selection.wrappedValue)
                        .edsFont(.body, tokens: theme.typography)
                        .foregroundStyle(theme.colors.textSecondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.colors.textTertiary)
                }
            }
            .buttonStyle(.plain)
        } else if style == .segmented {
            picker(selection, options: options)
                .pickerStyle(.segmented)
                .frame(maxWidth: 360, alignment: .trailing)
        } else {
            // .inlineList 在 P0 降级为 menu（内联列表的排版与 EDS Form 冲突，留 P1）
            picker(selection, options: options)
                .pickerStyle(.menu)
                .frame(maxWidth: 220, alignment: .trailing)
        }
    }

    private func currentOptionTitle(_ options: [EDSSettingOption], value: String) -> Text {
        if let option = options.first(where: { $0.value == value }) {
            return option.title.resolved()
        }
        return Text(verbatim: value)
    }

    private func picker(_ selection: Binding<String>, options: [EDSSettingOption]) -> some View {
        Picker(item.title.plainString, selection: selection) {
            ForEach(options, id: \.value) { option in
                if let symbol = option.symbol {
                    Label {
                        option.title.resolved()
                    } icon: {
                        Image(systemName: symbol)
                    }
                    .tag(option.value)
                } else {
                    option.title.resolved().tag(option.value)
                }
            }
        }
        .labelsHidden()
    }

    private func number(
        _ source: EDSSettingSource<Double>,
        range: ClosedRange<Double>,
        step: Double,
        style: EDSNumberStyle
    ) -> some View {
        let value = binding(source, fallback: range.lowerBound)
        return HStack(spacing: theme.spacing.sm) {
            if style == .slider {
                Slider(value: value, in: range, step: step)
                    .frame(minWidth: 120, maxWidth: 200)
                    .tint(theme.colors.primary)
            }
            #if os(macOS)
            Stepper(value: value, in: range, step: step) { EmptyView() }
                .labelsHidden()
            #else
            if style == .stepper {
                Stepper(value: value, in: range, step: step) { EmptyView() }
                    .labelsHidden()
            }
            #endif
            Text(verbatim: value.wrappedValue.formatted(.number.precision(.fractionLength(0...2))))
                .edsFont(.bodyStrong, tokens: theme.typography)
                .foregroundStyle(theme.colors.textPrimary)
                .frame(minWidth: 44, alignment: .trailing)
                .monospacedDigit()
        }
    }

    private func integer(
        _ source: EDSSettingSource<Int>,
        range: ClosedRange<Int>,
        step: Int
    ) -> some View {
        let value = binding(source, fallback: range.lowerBound)
        return Stepper(value: value, in: range, step: step) {
            Text("\(value.wrappedValue)")
                .edsFont(.bodyStrong, tokens: theme.typography)
                .foregroundStyle(theme.colors.textPrimary)
                .monospacedDigit()
        }
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private func text(
        _ source: EDSSettingSource<String>,
        placeholder: EDSSettingText?,
        kind: EDSTextKind
    ) -> some View {
        let value = binding(source, fallback: "")
        let prompt = placeholder.map { $0.resolved() }
        Group {
            if kind == .secure {
                SecureField(text: value, prompt: prompt) { EmptyView() }
            } else {
                TextField(text: value, prompt: prompt) { EmptyView() }
            }
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .frame(maxWidth: 240)
        #if os(iOS)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        #endif
    }

    // MARK: 动作

    private func actionView(_ action: EDSSettingAction) -> some View {
        let state = session.actionState(for: item.id)
        return VStack(alignment: .trailing, spacing: theme.spacing.xxs) {
            HStack(spacing: theme.spacing.sm) {
                if case .running(let progress) = state {
                    if let progress {
                        ProgressView(value: progress).frame(width: 60)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                } else if state == .preparing {
                    ProgressView().controlSize(.small)
                }

                Button {
                    Task { await session.performAction(id: item.id, action).value }
                } label: {
                    item.title.resolved()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(state.isBusy)

                if case .succeeded = state {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(theme.colors.success)
                        .font(.caption)
                }
            }

            if case .failed(let message) = state {
                Text(verbatim: message)
                    .edsFont(.caption, tokens: theme.typography)
                    .foregroundStyle(theme.colors.danger)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    @ViewBuilder
    private var customRow: some View {
        if let view = registry.view(for: item, session: session) {
            view
        } else {
            #if DEBUG
            if case .custom(let id) = item.control {
                Text(verbatim: "custom(\(id)) 未注册")
                    .edsFont(.caption, tokens: theme.typography)
                    .foregroundStyle(theme.colors.danger)
            }
            #else
            EmptyView()
            #endif
        }
    }

    // MARK: 绑定

    private func binding<Value: EDSSettingValue>(
        _ source: EDSSettingSource<Value>,
        fallback: Value
    ) -> Binding<Value> {
        Binding(
            get: { (try? session.value(for: source)) ?? fallback },
            set: { newValue in
                if session.isAsyncStore {
                    // SwiftUI 的 Binding 是同步的：异步存储用乐观写入（先改镜像，失败回滚）。
                    session.setOptimistically(newValue, for: source)
                } else {
                    do {
                        try session.set(newValue, for: source)
                    } catch {
                        // 失败路径由 session 的 onDidApply / reconciliation 统一呈现。
                        #if DEBUG
                        print("[EDSSettingKit] set failed: \(error.localizedDescription)")
                        #endif
                    }
                }
            }
        )
    }

    private var isBusy: Bool {
        session.actionState(for: item.id).isBusy
    }
}

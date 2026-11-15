//
//  EDSSettingChoiceListPage.swift
//  EDSSettingKit
//
//  `.choice(.page)` 的子页面：可搜索的长列表，选中即写回同一 source。
//  因为读写的是同一个 source，**不需要"返回值"管道**：返回父页时行上已经是新值；
//  暂存模式下写的是同一份草稿，返回后草稿仍在。
//

import SwiftUI
import EasyDesignSystem

// MARK: - 搜索（纯函数，可单测）

public enum EDSSettingOptionSearch {
    /// 空查询返回全部；否则按标题明文或关键词做不区分大小写的包含匹配。
    public static func filter(_ options: [EDSSettingOption], query: String) -> [EDSSettingOption] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return options }
        return options.filter { option in
            let haystacks = [option.title.plainString] + option.keywords
            return haystacks.contains { $0.localizedCaseInsensitiveContains(trimmed) }
        }
    }
}

// MARK: - 列表页

struct EDSSettingChoiceListPage: View {
    @Environment(\.edsTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let title: Text
    let options: [EDSSettingOption]
    @Binding var selection: String

    @State private var query = ""

    private var filteredOptions: [EDSSettingOption] {
        EDSSettingOptionSearch.filter(options, query: query)
    }

    var body: some View {
        EDSPage(maxWidth: 720) {
            VStack(alignment: .leading, spacing: theme.spacing.sm) {
                title
                    .edsFont(.pageTitle, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textPrimary)
                searchField
            }

            if filteredOptions.isEmpty {
                EDSSettingBuiltIn.text("settingkit.search.empty")
                    .edsFont(.body, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textSecondary)
                    .padding(.vertical, theme.spacing.lg)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filteredOptions.enumerated()), id: \.element.value) { index, option in
                        optionRow(option)
                        if index < filteredOptions.count - 1 {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: theme.spacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.colors.textSecondary)
                .font(.caption)

            TextField(text: $query, prompt: EDSSettingBuiltIn.text("settingkit.search")) {
                EmptyView()
            }
            .labelsHidden()
            .textFieldStyle(.plain)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.colors.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(EDSSettingBuiltIn.text("settingkit.search.clear"))
            }
        }
        .padding(.horizontal, theme.spacing.sm)
        .padding(.vertical, theme.spacing.xs)
        .background(
            theme.colors.subtleFill,
            in: RoundedRectangle(cornerRadius: theme.radius.sm, style: .continuous)
        )
    }

    private func optionRow(_ option: EDSSettingOption) -> some View {
        Button {
            selection = option.value
            dismiss()
        } label: {
            HStack(spacing: theme.spacing.sm) {
                if let symbol = option.symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(theme.colors.textSecondary)
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                }

                option.title.resolved()
                    .edsFont(.body, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textPrimary)

                Spacer(minLength: theme.spacing.md)

                if option.value == selection {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.colors.primary)
                }
            }
            .frame(minHeight: theme.controlSize.rowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(option.value == selection ? [.isSelected] : [])
    }
}

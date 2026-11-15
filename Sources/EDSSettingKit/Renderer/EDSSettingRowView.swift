//
//  EDSSettingRowView.swift
//  EDSSettingKit
//
//  设置行：图标 + 标题/副标题 + 装饰 + 控件，附带冲突 / 读取失败态。
//  布局规则与 EDS 的 `EDSSettingRow` 对齐（同一套 metrics、大字号竖排），
//  额外支持图标与任意 trailing 内容。
//

import SwiftUI
import EasyDesignSystem

struct EDSSettingRowView<Trailing: View>: View {
    @Environment(\.edsTheme) private var theme
    @Environment(\.edsInteractionProfile) private var interactionProfile
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let item: EDSSettingItem
    let conflict: EDSSettingConflict?
    let readFailed: Bool
    let onReload: () -> Void
    let onResolveConflict: (EDSConflictResolution) -> Void
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        let metrics = EDSResolvedMetrics.resolve(
            tokens: theme.tokens,
            profile: interactionProfile,
            horizontalSizeClass: horizontalSizeClass
        )

        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: theme.spacing.sm) {
                    labels
                    HStack(spacing: theme.spacing.sm) {
                        Spacer(minLength: 0)
                        accessory
                        trailing()
                    }
                }
            } else {
                HStack(alignment: .center, spacing: theme.spacing.md) {
                    labels
                    Spacer(minLength: theme.spacing.md)
                    accessory
                    trailing()
                }
            }
        }
        .frame(minHeight: metrics.interactiveHeight(for: theme.controlSize.rowMinHeight))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.title.resolved())
        .accessibilityHint(item.subtitle?.resolved() ?? Text(verbatim: ""))
    }

    private var labels: some View {
        HStack(alignment: .top, spacing: theme.spacing.sm) {
            if let icon = item.icon {
                Image(systemName: icon.systemName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(icon.role.color(in: theme.colors))
                    .frame(width: 20, height: 20)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: theme.spacing.xxs) {
                item.title.resolved()
                    .edsFont(.bodyStrong, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textPrimary)

                if let subtitle = item.subtitle {
                    subtitle.resolved()
                        .edsFont(.caption, tokens: theme.typography)
                        .foregroundStyle(theme.colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if readFailed {
                    HStack(spacing: theme.spacing.sm) {
                        EDSSettingBuiltIn.readFailed
                            .edsFont(.caption, tokens: theme.typography)
                            .foregroundStyle(theme.colors.danger)
                        Button(action: onReload) {
                            EDSSettingBuiltIn.retry
                                .edsFont(.caption, tokens: theme.typography)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.colors.primary)
                    }
                }

                if let conflict {
                    conflictView(conflict)
                }
            }
        }
    }

    @ViewBuilder
    private var accessory: some View {
        switch item.accessory {
        case .badge(let text, let role):
            EDSSettingBadge(text: text, role: role)
        case .swatches(let roles):
            HStack(spacing: 4) {
                ForEach(roles, id: \.self) { role in
                    Circle()
                        .fill(role.color(in: theme.colors))
                        .frame(width: 12, height: 12)
                        .overlay(
                            Circle().strokeBorder(theme.colors.border, lineWidth: 0.5)
                        )
                }
            }
            .accessibilityLabel(EDSSettingBuiltIn.text("settingkit.swatches.preview"))
        case nil:
            EmptyView()
        }
    }

    private func conflictView(_ conflict: EDSSettingConflict) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.xs) {
            EDSSettingBuiltIn.text("settingkit.conflict.message")
                .edsFont(.caption, tokens: theme.typography)
                .foregroundStyle(theme.colors.warning)

            HStack(spacing: theme.spacing.sm) {
                Button {
                    onResolveConflict(.keepDraft)
                } label: {
                    EDSSettingBuiltIn.keepDraft.edsFont(.caption, tokens: theme.typography)
                }
                .buttonStyle(.borderless)

                Button {
                    onResolveConflict(.loadLatest)
                } label: {
                    EDSSettingBuiltIn.loadLatest.edsFont(.caption, tokens: theme.typography)
                }
                .buttonStyle(.borderless)
            }
        }
        .accessibilityElement(children: .contain)
    }
}


/// 轻量状态徽标。EDS 的 `EDSBadge` 只接受 `LocalizedStringKey` / `String`，
/// 而我们的文案是 `EDSSettingText`（可能是延迟解析的 key），所以这里用 token 拼一个
/// 同色的胶囊，避免为了徽标把文案模型拆开。
private struct EDSSettingBadge: View {
    @Environment(\.edsTheme) private var theme
    let text: EDSSettingText
    let role: EDSSettingIconRole

    var body: some View {
        text.resolved()
            .edsFont(.caption, tokens: theme.typography)
            .foregroundStyle(role.color(in: theme.colors))
            .padding(.horizontal, theme.spacing.sm)
            .padding(.vertical, theme.spacing.xxs)
            .background(
                role.color(in: theme.colors).opacity(0.12),
                in: Capsule(style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

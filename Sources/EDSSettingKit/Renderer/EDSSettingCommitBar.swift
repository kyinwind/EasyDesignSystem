//
//  EDSSettingCommitBar.swift
//  EDSSettingKit
//
//  提交条的纯状态 + 视图。
//  状态单独抽出来是为了能单测：能不能提交不依赖 SwiftUI。
//

import SwiftUI
import EasyDesignSystem

// MARK: - 状态

public struct EDSSettingCommitBarState: Equatable {
    public let isDirty: Bool
    public let blockingIssues: [EDSSettingIssue]
    public let conflicts: [EDSSettingConflict]

    public init(isDirty: Bool, blockingIssues: [EDSSettingIssue], conflicts: [EDSSettingConflict]) {
        self.isDirty = isDirty
        self.blockingIssues = blockingIssues
        self.conflicts = conflicts
    }

    public var canApply: Bool {
        isDirty && blockingIssues.isEmpty && conflicts.isEmpty
    }

    /// 无改动且无冲突时不显示提交条，避免制造"没生效"的错觉。
    public var isVisible: Bool {
        isDirty || !conflicts.isEmpty
    }
}

extension EDSSettingSession {
    public func commitBarState(for target: EDSCommitTarget) -> EDSSettingCommitBarState {
        EDSSettingCommitBarState(
            isDirty: isDirty(target),
            blockingIssues: issues(for: target).filter { $0.severity == .blocking },
            conflicts: conflicts(for: target)
        )
    }
}

// MARK: - 视图

struct EDSSettingCommitBarView: View {
    @Environment(\.edsTheme) private var theme
    let target: EDSCommitTarget
    let session: EDSSettingSession

    var body: some View {
        let state = session.commitBarState(for: target)
        if state.isVisible {
            HStack(spacing: theme.spacing.sm) {
                statusLabel(state)
                Spacer(minLength: theme.spacing.md)

                EDSButton(EDSSettingBuiltIn.string("settingkit.reset"), role: .normal) {
                    try? session.resetToDefaults(target)
                }

                EDSButton(EDSSettingBuiltIn.string("settingkit.revert"), role: .normal) {
                    session.revert(target)
                }

                if session.isApplying {
                    ProgressView().controlSize(.small)
                }

                EDSButton(EDSSettingBuiltIn.string("settingkit.apply"), role: .primary) {
                    performApply(state)
                }
                .disabled(!state.canApply || session.isApplying)
            }
            .accessibilityElement(children: .contain)
            .background(shortcutHost)
        }
    }

    // MARK: 动作

    private func performApply(_ state: EDSSettingCommitBarState) {
        guard state.canApply, !session.isApplying else { return }
        if session.isAsyncStore {
            Task { try? await session.apply(target) }
        } else {
            try? session.apply(target)
        }
    }

    /// macOS 快捷键只挂在页级提交条上：多个分组提交条同时挂 ⌘⏎ 会互相抢。
    /// 还原用 ⌘⇧⏎ 而不是 ⌘Z——⌘Z 在文本框里是文本撤销。
    @ViewBuilder
    private var shortcutHost: some View {
        #if os(macOS)
        if target == .page {
            HStack(spacing: 0) {
                Button("") { performApply(session.commitBarState(for: target)) }
                    .keyboardShortcut(.return, modifiers: .command)
                Button("") { session.revert(target) }
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
        #endif
    }

    @ViewBuilder
    private func statusLabel(_ state: EDSSettingCommitBarState) -> some View {
        if !state.conflicts.isEmpty {
            EDSSettingBuiltIn.conflictBlocked
                .edsFont(.caption, tokens: theme.typography)
                .foregroundStyle(theme.colors.warning)
        } else if !state.blockingIssues.isEmpty {
            EDSSettingBuiltIn.text("settingkit.blocking")
                .edsFont(.caption, tokens: theme.typography)
                .foregroundStyle(theme.colors.warning)
        } else {
            EDSSettingBuiltIn.text("settingkit.dirty")
                .edsFont(.caption, tokens: theme.typography)
                .foregroundStyle(theme.colors.textSecondary)
        }
    }
}

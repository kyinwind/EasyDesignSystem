//
//  EDSSettingDiagnosticsView.swift
//  EDSSettingKit
//
//  诊断面板：把每行的值来源、可见性、冲突与读失败摊开。
//  不参与正常设置流程，宿主用 sheet / 独立页呈现即可。
//

import SwiftUI
import EasyDesignSystem

public struct EDSSettingDiagnosticsView: View {
    @Environment(\.edsTheme) private var theme
    private let session: EDSSettingSession

    public init(session: EDSSettingSession) {
        self.session = session
    }

    public var body: some View {
        let snapshot = session.diagnostics()

        EDSPage(maxWidth: 960) {
            VStack(alignment: .leading, spacing: theme.spacing.xxs) {
                Text(verbatim: "设置页诊断").edsFont(.pageTitle, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textPrimary)
                Text(verbatim: "pageID: \(snapshot.pageID) · schemaVersion: \(snapshot.schemaVersion)")
                    .edsFont(.caption, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textSecondary)
            }

            if let message = snapshot.migrationFailure {
                notice("迁移失败：\(message)", tone: theme.colors.danger)
            }
            if let message = snapshot.lastFailure {
                notice("最近一次提交失败：\(message)", tone: theme.colors.danger)
            }
            if let reconciliation = snapshot.reconciliation {
                notice("回滚失败：\(reconciliation.message)", tone: theme.colors.warning)
            }

            ForEach(snapshot.declarationIssues) { issue in
                notice(
                    "\(issue.code)：\(issue.message)",
                    tone: issue.severity == .error ? theme.colors.danger : theme.colors.warning
                )
            }

            EDSGroup {
                VStack(spacing: 0) {
                    ForEach(Array(snapshot.rows.enumerated()), id: \.element.id) { index, row in
                        rowView(row)
                        if index < snapshot.rows.count - 1 { Divider() }
                    }
                }
            }
        }
    }

    private func notice(_ text: String, tone: Color) -> some View {
        Text(verbatim: text)
            .edsFont(.caption, tokens: theme.typography)
            .foregroundStyle(theme.colors.textPrimary)
            .padding(theme.spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tone.opacity(0.10), in: RoundedRectangle(cornerRadius: theme.radius.sm, style: .continuous))
    }

    private func rowView(_ row: EDSSettingDiagnosticRow) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxs) {
            HStack(spacing: theme.spacing.sm) {
                Text(verbatim: row.id)
                    .edsFont(.bodyStrong, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textPrimary)
                if let address = row.address {
                    Text(verbatim: address)
                        .edsFont(.caption, tokens: theme.typography)
                        .foregroundStyle(theme.colors.textSecondary)
                }
                Spacer(minLength: theme.spacing.md)
                if let value = row.value {
                    Text(verbatim: value)
                        .edsFont(.caption, tokens: theme.typography)
                        .foregroundStyle(theme.colors.textSecondary)
                        .monospacedDigit()
                }
            }

            HStack(spacing: theme.spacing.xs) {
                if row.isDirty { chip("未提交", tone: theme.colors.warning) }
                if !row.isVisible { chip("隐藏", tone: theme.colors.textSecondary) }
                if !row.isEnabled { chip("禁用", tone: theme.colors.textSecondary) }
                if row.conflict != nil { chip("冲突", tone: theme.colors.warning) }
                if let error = row.readError { chip("读失败：\(error)", tone: theme.colors.danger) }
            }
        }
        .padding(.vertical, theme.spacing.xs)
    }

    private func chip(_ text: String, tone: Color) -> some View {
        Text(verbatim: text)
            .edsFont(.caption, tokens: theme.typography)
            .foregroundStyle(tone)
            .padding(.horizontal, theme.spacing.sm)
            .padding(.vertical, 2)
            .background(tone.opacity(0.12), in: Capsule(style: .continuous))
    }
}

//
//  EDSSettingDiagnostics.swift
//  EDSSettingKit
//
//  诊断快照：把"每行当前值从哪来、为什么不可见、有没有冲突 / 读失败"摊开。
//  纯数据、可单测；视图只是它的渲染。
//

import Foundation

public struct EDSSettingDiagnosticRow: Identifiable, Equatable {
    public let id: String
    public let address: String?
    public let value: String?
    public let isDirty: Bool
    public let isVisible: Bool
    public let isEnabled: Bool
    public let readError: String?
    public let conflict: String?

    public init(
        id: String,
        address: String?,
        value: String?,
        isDirty: Bool,
        isVisible: Bool,
        isEnabled: Bool,
        readError: String?,
        conflict: String?
    ) {
        self.id = id
        self.address = address
        self.value = value
        self.isDirty = isDirty
        self.isVisible = isVisible
        self.isEnabled = isEnabled
        self.readError = readError
        self.conflict = conflict
    }
}

public struct EDSSettingDiagnosticsSnapshot: Equatable {
    public let pageID: String
    public let schemaVersion: Int
    public let declarationIssues: [EDSSettingDeclarationIssue]
    public let rows: [EDSSettingDiagnosticRow]
    public let reconciliation: EDSReconciliation?
    public let lastFailure: String?
    public let migrationFailure: String?

    public init(
        pageID: String,
        schemaVersion: Int,
        declarationIssues: [EDSSettingDeclarationIssue],
        rows: [EDSSettingDiagnosticRow],
        reconciliation: EDSReconciliation?,
        lastFailure: String?,
        migrationFailure: String?
    ) {
        self.pageID = pageID
        self.schemaVersion = schemaVersion
        self.declarationIssues = declarationIssues
        self.rows = rows
        self.reconciliation = reconciliation
        self.lastFailure = lastFailure
        self.migrationFailure = migrationFailure
    }
}

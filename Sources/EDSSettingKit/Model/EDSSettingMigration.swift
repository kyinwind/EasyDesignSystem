//
//  EDSSettingMigration.swift
//  EDSSettingKit
//
//  声明版本与迁移。
//  版本号存在标准域里的一个**库保留 key**（`settingkit.schema.<pageID>`），
//  这是"库不生成宿主 key"原则的唯一例外，理由：迁移需要知道用户当前装的是哪一版。
//

import Foundation

// MARK: - 迁移

public struct EDSSettingMigration {
    public let from: Int
    public let to: Int
    public let run: () throws -> Void

    public init(from: Int, to: Int, run: @escaping () throws -> Void) {
        self.from = from
        self.to = to
        self.run = run
    }
}

public enum EDSSettingMigrationError: Error, LocalizedError, Equatable {
    case missingStep(from: Int, to: Int)
    case tooManySteps

    public var errorDescription: String? {
        switch self {
        case .missingStep(let from, let to):
            return "缺少从版本 \(from) 到 \(to) 的迁移"
        case .tooManySteps:
            return "迁移链过长，疑似成环"
        }
    }
}

// MARK: - 版本地址

enum EDSSettingSchema {
    /// 库保留 key：`settingkit.schema.<pageID>`，只存 Int。
    static func versionAddress(for pageID: String) -> EDSSettingAddress {
        .stored(store: .standard, name: "settingkit.schema.\(pageID)")
    }

    /// 没有记录时视为基线版本 1。
    static let baselineVersion = 1
}

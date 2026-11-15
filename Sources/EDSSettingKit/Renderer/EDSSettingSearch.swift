//
//  EDSSettingSearch.swift
//  EDSSettingKit
//
//  整页搜索：按标题 / 副标题 / item id 做不区分大小写的包含匹配。
//  `.key` 文案拿不到明文，因此**不可被搜索**——需要可搜索就给 `.string` 或 id 取有意义的词。
//

import Foundation

public struct EDSSettingSearchHit: Identifiable, Hashable {
    public let itemID: String
    public let sectionID: String

    public var id: String { itemID }

    public init(itemID: String, sectionID: String) {
        self.itemID = itemID
        self.sectionID = sectionID
    }
}

public enum EDSSettingSearch {
    /// 空查询返回空集合（表示"未启用过滤"）。
    public static func hits(page: EDSSettingPage, query: String) -> [EDSSettingSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var result: [EDSSettingSearchHit] = []
        for section in page.sections {
            for item in section.items {
                let haystacks = [
                    item.title.plainString,
                    item.subtitle?.plainString ?? "",
                    item.id,
                ]
                if haystacks.contains(where: { $0.localizedCaseInsensitiveContains(trimmed) }) {
                    result.append(EDSSettingSearchHit(itemID: item.id, sectionID: section.id))
                }
            }
        }
        return result
    }

    public static func itemIDs(page: EDSSettingPage, query: String) -> Set<String> {
        Set(hits(page: page, query: query).map(\.itemID))
    }
}

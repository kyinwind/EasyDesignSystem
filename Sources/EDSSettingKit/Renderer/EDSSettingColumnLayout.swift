//
//  EDSSettingColumnLayout.swift
//  EDSSettingKit
//
//  双列切分：按分节数量均分，返回每列的下标区间。
//  纯函数，便于单测；视图只负责按区间取分节。
//

import Foundation

enum EDSSettingColumnLayout {
    /// 把 `count` 个分节切成最多 `columns` 段。`columns <= 1` 或数量不足时返回单段。
    static func split(count: Int, columns: Int) -> [Range<Int>] {
        guard count > 0 else { return [] }
        guard columns > 1, count > 1 else { return [0..<count] }

        let effective = min(columns, count)
        let base = count / effective
        let remainder = count % effective

        var ranges: [Range<Int>] = []
        var start = 0
        for index in 0..<effective {
            let size = base + (index < remainder ? 1 : 0)
            ranges.append(start..<(start + size))
            start += size
        }
        return ranges
    }
}

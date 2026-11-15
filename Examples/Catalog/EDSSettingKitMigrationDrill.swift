//
//  EDSSettingKitMigrationDrill.swift
//  EasyDesignSystemCatalog
//
//  迁移演练：用 EDSSettingKit 复现 VideoHero 的「通用设置页」。
//  原页：VideoHero/VideoHero/View/Settings/VideoHeroSettingsView.swift:224-403（约 180 行）
//
//  目的：用真实页面验证完整调用链（声明 → 会话 → 渲染 → 宿主副作用），
//  而不是只展示控件。宿主的 AutoLaunchManager / SHCAppLanguageManager /
//  VideoHeroThemeController 用最小假实现替代。
//

import SwiftUI
import EDSSettingKit

// MARK: - 宿主侧假实现

@MainActor
final class DrillHostState {
    static let shared = DrillHostState()
    var launchAtLogin = true
    var themeSelection = "brand"
    var lastCommittedItemIDs: [String] = []
    private init() {}
}

private enum DrillKeys {
    static let language = EDSSettingKey("videohero.language", default: "system")
    static let theme = EDSSettingKey("videohero.theme", default: "brand")
    static let displayStyle = EDSSettingKey("videohero.displayStyle", default: "standard")
}

private func drillText(_ value: String) -> EDSSettingText { .string(value) }

// MARK: - 演练页

@MainActor
enum EDSSettingKitMigrationDrill {

    private static func launchAtLoginSource() -> EDSSettingSource<Bool> {
        let host = DrillHostState.shared
        return EDSSettingSource<Bool>.computed(
            id: "videohero.launchAtLogin",
            read: { host.launchAtLogin },
            write: { host.launchAtLogin = $0 }
        )
    }

    private static func startupSection() -> EDSSettingSection {
        let launchAtLogin = EDSSettingItem(
            id: "launchAtLogin",
            title: drillText("开机自启"),
            subtitle: drillText("登录时自动启动 VideoHero"),
            icon: .init(systemName: "power", role: .warning),
            control: .toggle(launchAtLoginSource()),
            refreshesOnActivate: true
        )

        let languageOptions: [EDSSettingOption] = [
            EDSSettingOption(value: "system", title: drillText("跟随系统")),
            EDSSettingOption(value: "zhHans", title: drillText("简体中文")),
            EDSSettingOption(value: "english", title: drillText("English")),
        ]
        let language = EDSSettingItem(
            id: "language",
            title: drillText("显示语言"),
            icon: .init(systemName: "globe", role: .neutral),
            control: .choice(.stored(DrillKeys.language), style: .segmented, options: languageOptions)
        )

        return EDSSettingSection(
            id: "startup",
            header: drillText("启动"),
            style: .plain,
            items: [launchAtLogin, language]
        )
    }

    private static func appearanceSection() -> EDSSettingSection {
        let themeOptions: [EDSSettingOption] = [
            EDSSettingOption(value: "brand", title: drillText("品牌色")),
            EDSSettingOption(value: "warm", title: drillText("暖色")),
            EDSSettingOption(value: "cool", title: drillText("冷色")),
            EDSSettingOption(value: "mono", title: drillText("单色")),
        ]
        let theme = EDSSettingItem(
            id: "theme",
            title: drillText("主题色"),
            icon: .init(systemName: "paintpalette", role: .brand),
            control: .choice(.stored(DrillKeys.theme), style: .menu, options: themeOptions),
            // 原页在 picker 右侧显示 4 个语义色块。
            accessory: .swatches([.brand, .success, .warning, .danger])
        )

        let displayOptions: [EDSSettingOption] = [
            EDSSettingOption(value: "standard", title: drillText("标准")),
            EDSSettingOption(value: "compact", title: drillText("紧凑")),
        ]
        let displayStyle = EDSSettingItem(
            id: "displayStyle",
            title: drillText("显示风格"),
            icon: .init(systemName: "rectangle.on.rectangle", role: .neutral),
            control: .choice(.stored(DrillKeys.displayStyle), style: .segmented, options: displayOptions)
        )

        return EDSSettingSection(
            id: "appearance",
            header: drillText("外观"),
            style: .plain,
            items: [theme, displayStyle]
        )
    }

    private static func diagnosticsSection() -> EDSSettingSection {
        let openLogs = EDSSettingItem(
            id: "openLogs",
            title: drillText("打开诊断日志目录"),
            icon: .init(systemName: "folder", role: .neutral),
            control: .action(
                EDSSettingAction(run: { _ in
                    // 原页：NSWorkspace.open(logDirectory)；演练只模拟耗时。
                    try await Task.sleep(nanoseconds: 80_000_000)
                })
            )
        )
        return EDSSettingSection(
            id: "diagnostics",
            header: drillText("诊断"),
            style: .carded,
            items: [openLogs]
        )
    }

    private static func page() -> EDSSettingPage {
        EDSSettingPage(
            id: "videohero.settings.general",
            title: drillText("通用"),
            sections: [startupSection(), appearanceSection(), diagnosticsSection()]
        )
    }

    static func makeSession() -> EDSSettingSession {
        let host = DrillHostState.shared
        let session = EDSSettingSession(page: page(), store: EDSInMemoryStore())

        // R12：先改宿主主题再落盘；写库失败时补偿回旧值。
        session.onWillChange = { changeSet, collector in
            guard
                let change = changeSet.changes.first(where: { $0.address == DrillKeys.theme.address }),
                case .string(let newTheme) = change.newValue
            else { return }
            let previous = host.themeSelection
            collector.register { host.themeSelection = previous }
            host.themeSelection = newTheme
        }

        session.onChange = { changeSet in
            host.lastCommittedItemIDs = changeSet.changes.map(\.itemID)
        }

        return session
    }
}

// MARK: - 入口

public struct EDSSettingKitMigrationDrillView: View {
    @State private var session: EDSSettingSession

    @MainActor
    public init() {
        _session = State(initialValue: EDSSettingKitMigrationDrill.makeSession())
    }

    public var body: some View {
        EDSSettingPageView(session: session)
    }
}

#Preview {
    EDSSettingKitMigrationDrillView()
        .frame(minWidth: 680, minHeight: 620)
}

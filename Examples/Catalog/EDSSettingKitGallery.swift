//
//  EDSSettingKitGallery.swift
//  EasyDesignSystemCatalog
//
//  EDSSettingKit P0 展示页：即时项、暂存组、系统状态源、动作、两种分组样式。
//  数据放内存 store，避免把演示值写进真实 UserDefaults。
//

import SwiftUI
import EasyDesignSystem
import EDSSettingKit

// MARK: - 演示用系统状态（computed 源）

@MainActor
final class EDSSettingKitDemoSystem {
    static let shared = EDSSettingKitDemoSystem()
    var launchAtLogin = true
    private init() {}
}

// MARK: - 键

private enum DemoPrefs {
    static let autoUpdate = EDSSettingKey("settingkit.demo.autoUpdate", default: true)
    static let language = EDSSettingKey("settingkit.demo.language", default: "system")
    static let quality = EDSSettingKey("settingkit.demo.quality", default: 0.6)
    static let outputDir = EDSSettingKey("settingkit.demo.outputDir", default: "")
    static let stageBefore = EDSSettingKey("settingkit.demo.stage.before", default: "")
    static let stageDuring = EDSSettingKey("settingkit.demo.stage.during", default: "")
    static let stageAfter = EDSSettingKey("settingkit.demo.stage.after", default: "")
    static let advancedMode = EDSSettingKey("settingkit.demo.advanced", default: false)
    static let advancedQuality = EDSSettingKey("settingkit.demo.advancedQuality", default: 0.5)
    static let expertNote = EDSSettingKey("settingkit.demo.expertNote", default: "")
    static let voice = EDSSettingKey("settingkit.demo.voice", default: "xiaoxiao")
}

private func demoText(_ value: String) -> EDSSettingText { .string(value) }

// MARK: - 校验器

private struct PipelineValidator: EDSSettingSectionValidating {
    func validate(_ draft: EDSSettingDraftReading) -> [EDSSettingIssue] {
        let stages = [
            draft.value(DemoPrefs.stageBefore),
            draft.value(DemoPrefs.stageDuring),
            draft.value(DemoPrefs.stageAfter),
        ]
        guard stages.contains(where: \.isEmpty) else { return [] }
        return [
            EDSSettingIssue(
                itemID: "stageBefore",
                severity: .blocking,
                message: demoText("三个阶段都填写后才能应用")
            )
        ]
    }
}

private func demoVoice(_ value: String, _ title: String, _ keywords: String) -> EDSSettingOption {
    EDSSettingOption(value: value, title: demoText(title), keywords: [value, keywords])
}

private func demoVoiceOptions() -> [EDSSettingOption] {
    [
        demoVoice("xiaoxiao", "晓晓 · 女声", "xiaoxiao nv sheng"),
        demoVoice("yunxi", "云希 · 男声", "yunxi nan sheng"),
        demoVoice("xiaoyi", "晓伊 · 女声", "xiaoyi nv sheng"),
        demoVoice("yunjian", "云健 · 男声", "yunjian nan sheng"),
        demoVoice("xiaohan", "晓涵 · 女声", "xiaohan nv sheng"),
        demoVoice("xiaomo", "晓墨 · 女声", "xiaomo nv sheng"),
        demoVoice("xiaorui", "晓睿 · 女声", "xiaorui nv sheng"),
        demoVoice("yunze", "云泽 · 男声", "yunze nan sheng"),
        demoVoice("xiaoshuang", "晓双 · 女声", "xiaoshuang nv sheng"),
        demoVoice("yunye", "云野 · 男声", "yunye nan sheng"),
        demoVoice("xiaochen", "晓辰 · 女声", "xiaochen nv sheng"),
        demoVoice("yunfeng", "云枫 · 男声", "yunfeng nan sheng"),
    ]
}

// MARK: - 演示页声明

@MainActor
private func demoLaunchAtLoginSource() -> EDSSettingSource<Bool> {
    let system = EDSSettingKitDemoSystem.shared
    return EDSSettingSource<Bool>.computed(
        id: "demo.system.launchAtLogin",
        read: { system.launchAtLogin },
        write: { system.launchAtLogin = $0 }
    )
}

@MainActor
private func demoGeneralSection() -> EDSSettingSection {
    let palette = EDSSettingItem(
        id: "palette",
        title: demoText("当前配色"),
        icon: EDSSettingIcon(systemName: "paintpalette", role: .brand),
        control: .readOnly(demoText("默认主题")),
        accessory: .swatches([.brand, .success, .warning, .danger])
    )
    let autoUpdate = EDSSettingItem(
        id: "autoUpdate",
        title: demoText("自动更新"),
        subtitle: demoText("启动后检查新版本"),
        icon: EDSSettingIcon(systemName: "arrow.triangle.2.circlepath", role: .brand),
        control: .toggle(.stored(DemoPrefs.autoUpdate))
    )
    let language = EDSSettingItem(
        id: "language",
        title: demoText("显示语言"),
        icon: EDSSettingIcon(systemName: "globe", role: .neutral),
        control: .choice(
            .stored(DemoPrefs.language),
            style: .segmented,
            options: [
                EDSSettingOption(value: "system", title: demoText("跟随系统")),
                EDSSettingOption(value: "zh", title: demoText("中文")),
                EDSSettingOption(value: "en", title: demoText("English")),
            ]
        )
    )
    let quality = EDSSettingItem(
        id: "quality",
        title: demoText("导出质量"),
        subtitle: demoText("数值类设置"),
        icon: EDSSettingIcon(systemName: "slider.horizontal.3", role: .neutral),
        control: .number(.stored(DemoPrefs.quality), range: 0...1, step: 0.05, style: .slider)
    )
    let outputDir = EDSSettingItem(
        id: "outputDir",
        title: demoText("导出目录"),
        icon: EDSSettingIcon(systemName: "folder", role: .neutral),
        control: .text(.stored(DemoPrefs.outputDir), placeholder: demoText("~/Documents"), kind: .path)
    )
    return EDSSettingSection(
        id: "general",
        header: demoText("通用"),
        style: .plain,
        items: [autoUpdate, language, quality, palette, outputDir]
    )
}

private func demoPipelineSection() -> EDSSettingSection {
    EDSSettingSection(
        id: "pipeline",
        header: demoText("流程配置"),
        footer: demoText("三个阶段都填写后，点“应用”才会一次性生效。"),
        style: .carded,
        items: [
            EDSSettingItem(
                id: "stageBefore",
                title: demoText("流程前"),
                control: .text(.stored(DemoPrefs.stageBefore), placeholder: demoText("流程开始前做什么"), kind: .plain)
            ),
            EDSSettingItem(
                id: "stageDuring",
                title: demoText("流程中"),
                control: .text(.stored(DemoPrefs.stageDuring), placeholder: demoText("流程执行中做什么"), kind: .plain)
            ),
            EDSSettingItem(
                id: "stageAfter",
                title: demoText("流程后"),
                control: .text(.stored(DemoPrefs.stageAfter), placeholder: demoText("流程结束后做什么"), kind: .plain)
            ),
        ],
        commit: .staged(scope: .section),
        validator: PipelineValidator()
    )
}

private func demoConditionalSection() -> EDSSettingSection {
    let advanced = EDSSettingItem(
        id: "advancedMode",
        title: demoText("高级模式"),
        icon: EDSSettingIcon(systemName: "gearshape.2", role: .brand),
        control: .toggle(.stored(DemoPrefs.advancedMode))
    )
    let qualityDetail = EDSSettingItem(
        id: "qualityDetail",
        title: demoText("画质细节"),
        subtitle: demoText("高级模式打开后才显示"),
        icon: EDSSettingIcon(systemName: "sparkles", role: .success),
        control: .number(.stored(DemoPrefs.advancedQuality), range: 0...1, step: 0.05, style: .slider),
        visibility: .shownWhen(.equals(DemoPrefs.advancedMode, true))
    )
    let expertNote = EDSSettingItem(
        id: "expertNote",
        title: demoText("专家备注"),
        subtitle: demoText("未开启高级模式时禁用，但仍然可见"),
        icon: EDSSettingIcon(systemName: "text.bubble", role: .neutral),
        control: .text(.stored(DemoPrefs.expertNote), placeholder: demoText("仅高级模式可编辑"), kind: .plain),
        visibility: .disabledWhen(.equals(DemoPrefs.advancedMode, false))
    )
    return EDSSettingSection(
        id: "conditional",
        header: demoText("条件显示"),
        footer: demoText("打开“高级模式”后画质才出现；“备注”在关闭时会禁用但仍然可见。"),
        style: .plain,
        items: [advanced, qualityDetail, expertNote]
    )
}

private func demoPickerSection() -> EDSSettingSection {
    let voice = EDSSettingItem(
        id: "voice",
        title: demoText("音色"),
        icon: EDSSettingIcon(systemName: "waveform", role: .brand),
        control: .choice(.stored(DemoPrefs.voice), style: .page, options: demoVoiceOptions())
    )
    return EDSSettingSection(
        id: "picker",
        header: demoText("长列表选择"),
        footer: demoText("点进去是可搜索列表；选中即写回同一个 source，返回后行上就是新值。"),
        style: .carded,
        items: [voice]
    )
}

private func demoCustomSection() -> EDSSettingSection {
    let custom = EDSSettingItem(
        id: "folderPermission",
        title: demoText("授权目录"),
        subtitle: demoText("下载目录"),
        icon: EDSSettingIcon(systemName: "folder.badge.plus", role: .brand),
        control: .custom(id: "folderPermission")
    )
    return EDSSettingSection(
        id: "custom",
        header: demoText("自定义行"),
        footer: demoText("声明里只写 id，控件由宿主注册表提供。"),
        style: .carded,
        items: [custom]
    )
}

@MainActor
private func demoSystemSection() -> EDSSettingSection {
    let launchAtLogin = EDSSettingItem(
        id: "launchAtLogin",
        title: demoText("开机自启"),
        subtitle: demoText("computed 源：读系统状态、写系统 API"),
        icon: EDSSettingIcon(systemName: "power", role: .warning),
        control: .toggle(demoLaunchAtLoginSource()),
        refreshesOnActivate: true
    )
    return EDSSettingSection(
        id: "system",
        header: demoText("系统"),
        style: .carded,
        items: [launchAtLogin]
    )
}

@MainActor
private func demoMaintenanceSection() -> EDSSettingSection {
    let action = EDSSettingAction(
        confirmation: EDSSettingConfirmation(
            title: demoText("确认清理？"),
            message: demoText("会删除已删除项目残留的音频目录。"),
            confirmTitle: demoText("清理"),
            isDestructive: true
        ),
        run: { progress in
            progress(0.2)
            try await Task.sleep(nanoseconds: 200_000_000)
            progress(1.0)
        }
    )
    let cleanup = EDSSettingItem(
        id: "cleanup",
        title: demoText("清理历史文件"),
        subtitle: demoText("带二次确认的异步动作"),
        icon: EDSSettingIcon(systemName: "trash", role: .danger),
        control: .action(action)
    )
    return EDSSettingSection(
        id: "maintenance",
        header: demoText("维护"),
        style: .carded,
        items: [cleanup]
    )
}

@MainActor
private func makeDemoPage() -> EDSSettingPage {
    EDSSettingPage(
        id: "settingkit.demo",
        title: demoText("EDSSettingKit 演示"),
        subtitle: demoText("即时项、暂存组、系统状态源、动作、两种分组样式"),
        sections: [
            demoGeneralSection(),
            demoPipelineSection(),
            demoConditionalSection(),
            demoPickerSection(),
            demoCustomSection(),
            demoSystemSection(),
            demoMaintenanceSection(),
        ]
    )
}

// MARK: - 自定义行

@MainActor
private func makeRowRegistry() -> EDSSettingRowRegistry {
    var registry = EDSSettingRowRegistry()
    registry.register(id: "folderPermission") { _, _ in
        DemoPermissionControl()
    }
    return registry
}

private struct DemoPermissionControl: View {
    @Environment(\.edsTheme) private var theme
    @State private var granted = false

    var body: some View {
        HStack(spacing: theme.spacing.sm) {
            Text(verbatim: granted ? "已授权" : "未授权")
                .edsFont(.caption, tokens: theme.typography)
                .foregroundStyle(granted ? theme.colors.success : theme.colors.warning)
                .padding(.horizontal, theme.spacing.sm)
                .padding(.vertical, theme.spacing.xxs)
                .background(
                    (granted ? theme.colors.success : theme.colors.warning).opacity(0.12),
                    in: Capsule(style: .continuous)
                )

            Button {
                granted.toggle()
            } label: {
                Text(verbatim: granted ? "重新授权…" : "授权…")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}

// MARK: - Gallery

public struct EDSSettingKitGallery: View {
    public init() {}

    public var body: some View {
        NavigationStack {
            EDSSettingPageView(
                page: makeDemoPage(),
                store: EDSInMemoryStore(),
                registry: makeRowRegistry(),
                navigation: .hostProvided,
                searchEnabled: true
            )
        }
    }
}

#Preview {
    EDSSettingKitGallery()
        .frame(minWidth: 720, minHeight: 640)
}

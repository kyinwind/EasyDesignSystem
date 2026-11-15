//
//  EDSSettingPageView.swift
//  EDSSettingKit
//
//  页面入口。两种所有权：
//  A. 库内部创建 session（一次性页面）
//  B. 宿主持有 session（`.hidden` 提交条、跨页读草稿、取消动作）
//

import SwiftUI
import EasyDesignSystem

public struct EDSSettingPageView: View {
    @Environment(\.edsTheme) private var theme

    public enum CommitBarPlacement {
        case automatic
        case hidden
    }

    /// 子页面所需导航栈的声明。SwiftUI 无法探测外层有没有 `NavigationStack`，
    /// 所以由宿主显式声明；缺失时 DEBUG 断言 + 页面顶部诊断行。
    public enum NavigationSupport {
        case unavailable
        case hostProvided
    }

    /// 内容列数。`.two` 只在 macOS 生效，其它平台回落为单列。
    public enum Columns {
        case one
        case two
    }

    /// 离开页面时如何处理未提交草稿。
    public enum LeaveBehavior {
        /// 默认：丢弃草稿。可预测，不会让用户下次进来看到半截配置。
        case discard
        /// 保留草稿（只有宿主持有 session 时才有意义；库创建的 session 会随视图销毁）。
        case keep
    }

    @State private var ownedSession: EDSSettingSession?
    @State private var pending: PendingConfirmation?

    private let injectedSession: EDSSettingSession?
    private let commitBarPlacement: CommitBarPlacement
    private let registry: EDSSettingRowRegistry
    private let navigationSupport: NavigationSupport
    private let leaveBehavior: LeaveBehavior
    private let searchEnabled: Bool
    private let columns: Columns
    @State private var searchQuery = ""
    @State private var didReportNavigationIssue = false

    // MARK: 入口 A：库创建 session

    @MainActor
    public init(
        page: EDSSettingPage,
        store: any EDSSettingStore = EDSUserDefaultsStore(),
        commitBar: CommitBarPlacement = .automatic,
        registry: EDSSettingRowRegistry = .init(),
        navigation: NavigationSupport = .unavailable,
        leaveBehavior: LeaveBehavior = .discard,
        searchEnabled: Bool = false,
        columns: Columns = .one,
        onChange: ((EDSSettingChangeSet) -> Void)? = nil
    ) {
        self.injectedSession = nil
        self.commitBarPlacement = commitBar
        self.registry = registry
        self.navigationSupport = navigation
        self.leaveBehavior = leaveBehavior
        self.searchEnabled = searchEnabled
        self.columns = columns
        _ownedSession = State(initialValue: EDSSettingSession(page: page, store: store, onChange: onChange))
    }

    // MARK: 入口 B：宿主持有 session

    @MainActor
    public init(
        session: EDSSettingSession,
        commitBar: CommitBarPlacement = .automatic,
        registry: EDSSettingRowRegistry = .init(),
        navigation: NavigationSupport = .unavailable,
        leaveBehavior: LeaveBehavior = .discard,
        searchEnabled: Bool = false,
        columns: Columns = .one
    ) {
        self.injectedSession = session
        self.commitBarPlacement = commitBar
        self.registry = registry
        self.navigationSupport = navigation
        self.leaveBehavior = leaveBehavior
        self.searchEnabled = searchEnabled
        self.columns = columns
        _ownedSession = State(initialValue: nil)
    }

    public var body: some View {
        if let session = injectedSession ?? ownedSession {
            content(session)
        }
    }

    // MARK: 页面

    @ViewBuilder
    private func content(_ session: EDSSettingSession) -> some View {
        EDSPage(maxWidth: 880) {
            pageHeader(session)
            navigationDiagnostic(session)
            banners(session)

            if searchEnabled {
                searchField
            }

            let hits = searchEnabled ? EDSSettingSearch.itemIDs(page: session.page, query: searchQuery) : []
            let rendered = renderedSections(session: session, searchHits: hits)

            if columns == .two {
                #if os(macOS)
                twoColumnBody(rendered, session: session)
                #else
                singleColumnBody(rendered, session: session)
                #endif
            } else {
                singleColumnBody(rendered, session: session)
            }
        }
        .safeAreaInset(edge: .bottom) {
            pageCommitBar(session)
        }
        .onAppear {
            wire(session)
            reportNavigationIssueIfNeeded(session)
        }
        .onDisappear {
            if leaveBehavior == .discard {
                session.discardAllDrafts()
            }
        }
        .edsSettingReloadOnActivate {
            guard session.page.allItems.contains(where: \.refreshesOnActivate) else { return }
            if session.isAsyncStore {
                Task { try? await session.reload() }
            } else {
                try? session.reload()
            }
        }
        .alert(
            pending?.confirmation.title.resolved() ?? Text(verbatim: ""),
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { resolvePending(false) } }
            )
        ) {
            Button {
                resolvePending(true)
            } label: {
                pending?.confirmation.confirmTitle.resolved() ?? Text(verbatim: "")
            }
            Button(role: .cancel) {
                resolvePending(false)
            } label: {
                EDSSettingBuiltIn.cancel
            }
        } message: {
            pending?.confirmation.message?.resolved()
        }
    }

    @ViewBuilder
    private func pageHeader(_ session: EDSSettingSession) -> some View {
        if let title = session.page.title {
            VStack(alignment: .leading, spacing: theme.spacing.xs) {
                title.resolved()
                    .edsFont(.pageTitle, tokens: theme.typography)
                    .foregroundStyle(theme.colors.textPrimary)

                if let subtitle = session.page.subtitle {
                    subtitle.resolved()
                        .edsFont(.body, tokens: theme.typography)
                        .foregroundStyle(theme.colors.textSecondary)
                }
            }
            .padding(.bottom, theme.spacing.sm)
        }
    }

    @ViewBuilder
    private func navigationDiagnostic(_ session: EDSSettingSession) -> some View {
        if session.page.requiresNavigationStack, navigationSupport == .unavailable {
            banner(
                text: EDSSettingBuiltIn.text("settingkit.navigation.required"),
                tone: theme.colors.danger
            )
        }
    }

    private func reportNavigationIssueIfNeeded(_ session: EDSSettingSession) {
        guard !didReportNavigationIssue,
              session.page.requiresNavigationStack,
              navigationSupport == .unavailable else { return }
        didReportNavigationIssue = true
        #if DEBUG
        assertionFailure("该设置页包含 .choice(.page) 子页面，但外层没有 NavigationStack；请包一层并传入 navigation: .hostProvided")
        #endif
    }

    @ViewBuilder
    private func banners(_ session: EDSSettingSession) -> some View {
        if let reconciliation = session.reconciliation {
            banner(
                text: Text(verbatim: reconciliation.message),
                tone: theme.colors.warning
            )
        }

        if let failure = session.lastFailure {
            banner(
                text: Text(verbatim: failure.error.localizedDescription),
                tone: theme.colors.danger,
                onDismiss: { session.clearFailure() }
            )
        }
    }

    private func banner(text: Text, tone: Color, onDismiss: (() -> Void)? = nil) -> some View {
        HStack(alignment: .top, spacing: theme.spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(tone)
                .font(.caption)
            text
                .edsFont(.caption, tokens: theme.typography)
                .foregroundStyle(theme.colors.textPrimary)
            Spacer(minLength: 0)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundStyle(theme.colors.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(theme.spacing.sm)
        .background(tone.opacity(0.10), in: RoundedRectangle(cornerRadius: theme.radius.sm, style: .continuous))
    }

    // MARK: 分组

    private var searchField: some View {
        HStack(spacing: theme.spacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.colors.textSecondary)
                .font(.caption)
            TextField(text: $searchQuery, prompt: EDSSettingBuiltIn.text("settingkit.search")) { EmptyView() }
                .labelsHidden()
                .textFieldStyle(.plain)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.colors.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, theme.spacing.sm)
        .padding(.vertical, theme.spacing.xs)
        .background(
            theme.colors.subtleFill,
            in: RoundedRectangle(cornerRadius: theme.radius.sm, style: .continuous)
        )
    }

    private struct RenderedSection: Identifiable {
        let section: EDSSettingSection
        let items: [EDSSettingItem]
        var id: String { section.id }
    }

    private func renderedSections(
        session: EDSSettingSession,
        searchHits: Set<String>
    ) -> [RenderedSection] {
        session.page.sections.compactMap { section in
            let items = filteredItems(section, session: session, searchHits: searchHits)
            guard searchHits.isEmpty || !items.isEmpty else { return nil }
            return RenderedSection(section: section, items: items)
        }
    }

    @ViewBuilder
    private func singleColumnBody(
        _ sections: [RenderedSection],
        session: EDSSettingSession
    ) -> some View {
        ForEach(sections) { rendered in
            sectionBody(rendered.section, session: session, items: rendered.items)
        }
    }

    #if os(macOS)
    @ViewBuilder
    private func twoColumnBody(
        _ sections: [RenderedSection],
        session: EDSSettingSession
    ) -> some View {
        let ranges = EDSSettingColumnLayout.split(count: sections.count, columns: 2)
        HStack(alignment: .top, spacing: theme.spacing.xl) {
            ForEach(Array(ranges.enumerated()), id: \.offset) { _, range in
                VStack(alignment: .leading, spacing: theme.spacing.xl) {
                    ForEach(Array(sections[range])) { rendered in
                        sectionBody(rendered.section, session: session, items: rendered.items)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
    #endif

    @ViewBuilder
    private func sectionBody(
        _ section: EDSSettingSection,
        session: EDSSettingSession,
        items: [EDSSettingItem]
    ) -> some View {
        switch section.style {
        case .carded:
            EDSGroup {
                VStack(alignment: .leading, spacing: theme.spacing.md) {
                    sectionHeader(section)
                    rows(section, session: session, items: items, showDividers: false)
                    sectionFooter(section, session: session)
                }
            }
        case .plain:
            VStack(alignment: .leading, spacing: theme.spacing.md) {
                sectionHeader(section)
                rows(section, session: session, items: items, showDividers: true)
                sectionFooter(section, session: session)
            }
        }
    }

    @ViewBuilder
    private func sectionHeader(_ section: EDSSettingSection) -> some View {
        if section.header != nil {
            section.header?.resolved()
                .edsFont(.sectionTitle, tokens: theme.typography)
                .foregroundStyle(theme.colors.textPrimary)
        }
    }

    @ViewBuilder
    private func sectionFooter(_ section: EDSSettingSection, session: EDSSettingSession) -> some View {
        if let footer = section.footer {
            footer.resolved()
                .edsFont(.caption, tokens: theme.typography)
                .foregroundStyle(theme.colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        if commitBarPlacement == .automatic,
           let target = session.page.commitTarget(forSectionID: section.id),
           case .section = target {
            EDSSettingCommitBarView(target: target, session: session)
                .padding(.top, theme.spacing.xs)
        }
    }

    private func filteredItems(
        _ section: EDSSettingSection,
        session: EDSSettingSession,
        searchHits: Set<String>
    ) -> [EDSSettingItem] {
        section.items.filter { item in
            let matchesSearch = searchHits.isEmpty || searchHits.contains(item.id)
            return matchesSearch && session.isVisible(itemID: item.id)
        }
    }

    @ViewBuilder
    private func rows(
        _ section: EDSSettingSection,
        session: EDSSettingSession,
        items visibleItems: [EDSSettingItem],
        showDividers: Bool
    ) -> some View {
        let target = session.page.commitTarget(forSectionID: section.id)
        // 隐藏项 / 不匹配搜索的项不渲染；分隔线按**可见项**重算。
        ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
            EDSSettingRowView(
                item: item,
                conflict: conflict(for: item, target: target, session: session),
                readFailed: session.failedItemIDs.contains(item.id),
                onReload: {
                    if session.isAsyncStore {
                        Task { try? await session.reload() }
                    } else {
                        try? session.reload()
                    }
                },
                onResolveConflict: { resolution in
                    try? session.resolveConflict(itemID: item.id, with: resolution)
                }
            ) {
                EDSSettingControlView(item: item, session: session, registry: registry)
            }

            .disabled(!session.isEnabled(itemID: item.id))

            if showDividers, index < visibleItems.count - 1 {
                Divider()
            }
        }
    }

    private func conflict(
        for item: EDSSettingItem,
        target: EDSCommitTarget?,
        session: EDSSettingSession
    ) -> EDSSettingConflict? {
        guard let target else { return nil }
        return session.conflicts(for: target).first { $0.itemID == item.id }
    }

    // MARK: 页级提交条

    @ViewBuilder
    private func pageCommitBar(_ session: EDSSettingSession) -> some View {
        if commitBarPlacement == .automatic,
           session.page.sections.contains(where: { session.page.commitTarget(forSectionID: $0.id) == .page }) {
            EDSSettingCommitBarView(target: .page, session: session)
                .padding(.horizontal, theme.spacing.xl)
                .padding(.vertical, theme.spacing.md)
                .background(.bar)
        }
    }

    // MARK: 确认弹窗接线

    private func wire(_ session: EDSSettingSession) {
        session.confirmHandler = { confirmation in
            await withCheckedContinuation { continuation in
                pending = PendingConfirmation(confirmation: confirmation) { approved in
                    continuation.resume(returning: approved)
                }
            }
        }
    }

    private func resolvePending(_ approved: Bool) {
        guard let request = pending else { return }
        pending = nil
        request.resume(approved)
    }
}

// MARK: - 确认请求

private struct PendingConfirmation: Identifiable {
    let id = UUID()
    let confirmation: EDSSettingConfirmation
    let resume: (Bool) -> Void
}

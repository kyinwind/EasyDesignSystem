# Changelog

本项目遵循语义化版本管理。`1.0.0` 前，patch 版本用于向后兼容的新增、可见性提升和 Bug 修复；minor 版本用于有架构意义的节点、行为变更或新的对外模型。`1.0.0` 后，新增公开 API 按标准语义化版本管理进入 minor 版本。

## 0.6.3 — 2026-12-02

### Added

- 圆环进度与圆环进度按钮：`EDSCircularProgress`、`EDSCircularProgressButton`、样式、状态和数值位置配置；进度和任务状态由调用方管理。
- `EDSValuePicker` / `EDSDurationPicker`：compact、ruler、popover 三种展示方式，支持绑定、范围、步长、单位、预设、拖动及精确输入。
- `EDSRulerConfiguration`：standard、compact、minimal 布局预设及独立元素、尺寸、主刻度、渐隐配置。
- `EDSComponentsShowcase` 交互预览及进度、数值边界、刻度测试。

### Compatibility

- 保留既有 API、target 和 iOS 17 / macOS 14 最低平台；无新增依赖。
- Apple 平台构建及测试结果尚待确认。

## 0.6.2 — 2026-11-29

### Added

- `EDSBreadcrumbItem` / `EDSBreadcrumb`：通用面包屑导航，稳定节点 ID、可选图标、当前节点、禁用状态及点击回调，使用主题字体与颜色，窄空间按节点换行；路由与确认由宿主负责。
- `EDSProgressStatusBar`：全宽比例进度填充（默认 alpha 0.20），居中状态文字、长文案换行、可选 tint；nil 或非有限值显示不确定进度，有限值限制在 0...1。取消与任务生命周期由宿主负责。
- Catalog 增加导航、确定/不确定进度及可调进度示例；README 增加调用示例。
- 新增进度归一化与面包屑节点默认值单元测试（尚待 Apple 平台执行）。

### Compatibility

- 仅新增 API，不改变既有组件及最低平台（iOS 17 / macOS 14），不引入依赖。

## 0.6.1 — 2026-11-18

### Added

- 新增可缩放文本编辑器组件：
  - `EDSFontScale`：字号策略值类型（默认 13pt，范围 11–40pt，步长 1pt，含 `clamp` / `increased` / `decreased`）。
  - `EDSFontZoomController`：可独立接到宿主 `NSTextView` 上，支持 `⌘+` / `⌘-` / `⌘0`；只改 `.font` 属性，
    保留颜色、下划线、自定义富文本属性；输入法组合中跳过重排；字号变化不进撤销栈。
  - `EDSTextEditor`：通用多行编辑器（macOS / iOS），默认字号可配，可选 `fontSize` 绑定供宿主持久化。
  - `EDSFontZoomCommands`：「格式」菜单（放大 / 缩小 / 实际大小），仅 macOS；通过通知只作用于当前聚焦的编辑器。
  - 新增中英文文案与 8 条字号策略/控制器单元测试。

## 0.6.0 — 2026-11-15

### Added

- 新增 `EDSSettingKit` target / product：配置驱动的设置页（P0 / P1 均已交付）。
  - 声明层：`EDSSettingPage` / `EDSSettingSection` / `EDSSettingItem`、文案（延迟解析 / 立即求值两种）、图标语义角色、状态徽标。
  - 值源层：`EDSSettingSource<Value>` 的 `stored` 与 `computed`（稳定 id、可抛错读写、可选默认值与 reset）。
  - 存储层：`EDSSettingStore` 协议、`EDSUserDefaultsStore`（standard + App Group suite）、`EDSInMemoryStore`。
  - 会话层：即时与暂存提交、草稿、还原 / 恢复默认、冲突检测与解决、写入管线（`onWillChange` 补偿 → 写入 → 更新镜像 → `onChange` → `onDidApply`）、动作三阶段（prepare → 确认 → run(progress)）、声明热更新（displayOnly / structural）。
  - 校验：声明期 D1–D10（P0 覆盖 D1/D2/D4/D5/D6/D7/D9/D10）。
  - 资源：`en` / `zh-Hans` 内置文案。
- 渲染层：`EDSSettingPageView`（库建 / 宿主建 session 两种入口）、行渲染（图标、徽标、冲突与读取失败态）、八种控件、`.plain`/`.carded` 分组、分组级与页级提交条、确认弹窗、`.edsSettingReloadOnActivate()`。
- Catalog 新增 `EDSSettingKitGallery` 演示页（接入 PlatformCatalog 第五个 tab）。
- 新增 VideoHero 通用页迁移演练 `EDSSettingKitMigrationDrill`：5/5 项可声明化，含 computed 源、主题副作用补偿与诊断动作。
- 新增 SettingKit 页面的无障碍审计用例（`EDSPlatformCatalogUITests`）。
- macOS 快捷键与双列布局（P1）：页级提交条支持 `⌘⏎` 应用 / `⌘⇧⏎` 还原；`columns: .two` 按分节均分双列（仅 macOS，其它平台回落单列）。
- 整页搜索（P1）：`EDSSettingSearch` + `EDSSettingPageView(searchEnabled:)`，按标题 / 副标题 / item id 过滤行并隐藏空分组。
- 声明版本与迁移（P1）：`schemaVersion` + `migrations` 链；缺少步骤或迁移抛错时记录 `migrationFailure` 且不前进版本；基线版本不写元数据。
- 诊断面板（P1）：`session.diagnostics()` 快照 + `EDSSettingDiagnosticsView`，展示值来源、脏标记、可见性、冲突、读失败、迁移失败。
- 异步存储（P1）：`EDSSettingAsyncStore`；会话支持 `init(page:asyncStore:)`、`apply`/`set`/`reload` 的 async 重载、乐观即时写入（`setOptimistically`，失败回滚并广播 `.reverted`）、`flushPendingWrites`、`isApplying`。
- 离页行为（P1）：`leaveBehavior: .discard`（默认）/ `.keep`，以及公开的 `discardAllDrafts()`。
- Keychain 参考实现（P1）：`EDSKeychainStore`（service + account、access group、数据保护 keychain、四种值类型编码、`throws` 错误契约），可参与暂存提交；测试使用可替换后端，不触碰真实钥匙串。
- 注册表与色块 accessory（P1）：`EDSSettingRowRegistry`（页面级、builder 拿到 item + session、last-wins；未注册时 Debug 诊断 / Release 隐藏）；`.swatches` 语义色预览落地。
- 子页面与选择页搜索（P1）：`.choice(.page)` 打开内建可搜索列表，选中写回同一 source（暂存模式写草稿）；`EDSSettingOption.keywords` 让 `.key` 文案也能被搜索；`EDSSettingPage.requiresNavigationStack` + `navigation: .hostProvided` 声明与诊断。
- 条件显隐（P1）：`EDSSettingCondition`（equals / contains / all / any / not）+ 四种效果（hidden / shown / disabled / enabled）；求值草稿优先并回落到默认值；`EDSSettingDraftReading.isVisible/isEnabled` 供校验器判断；声明期 D8a/b/c。
- 单测 98 项，覆盖存储、声明校验、即时 / 暂存提交、补偿与回滚、冲突、动作状态机、提交条状态、条件显隐。

### Compatibility

- 不改变任何既有公开 API；不引入第三方依赖（Keychain 用系统 Security 框架）。
- 最低平台保持 iOS 17 / macOS 14；`EDSSettingKit` 与 `EasyDesignSystem` 同版本发布。
- 新增独立 product，宿主不引入时零影响；回滚只需移除依赖。

## 0.5.5 — 2026-10-05

### Fixed
- EDSActionBar 的鼠标悬停提示现在会在标题后显示已配置的键盘快捷键，例如“保存（⌘S）”。


## 0.5.4 — 2026-10-05

### Fixed

- 修复 `edsFont` 忽略 `EDSTypographyTokens` 数值字号的问题。此前字体角色只映射为系统 `.headline` / `.subheadline` / `.body` 等语义样式，导致 `sectionTitleSize = 15` 等配置不参与渲染，并在 macOS 上出现区块标题小于正文的反向层级。
- 字体角色现在以对应 `*Size` token 为基准构造系统字体，并通过 `@ScaledMetric(relativeTo:)` 保留动态字体缩放；字号、字重和字体设计统一由主题 token 驱动。
- 修正 `.normal` 按钮在 0.5.1 改为 `medium + neutral` 后遗留的旧注释和旧测试；本项仅校准既有契约，不改变运行时视觉行为。

### Compatibility

- 不改变公开 API、主题 JSON 结构及默认字号；已有自定义 Typography token 会恢复为实际生效。
- 最低平台保持 iOS 17 / macOS 14，不新增第三方依赖。

## 0.5.3 — 2026-10-04

### Added

- `EDSActionItem.custom` 新增按钮三维原语重载，可直接指定 `Emphasis / Tone / Size`；`size` 省略时跟随 `EDSActionBar(size:)`，显式传入时覆盖单个按钮。原有 `role` 重载保持兼容。
- `EDSButton.Role` 新增 `.dangerSoft` 预设，等价于 `soft + danger + regular`，可直接用于 `EDSButton` 与 `EDSActionItem.custom(role:)`。

## 0.5.1 — 2026-10-04

### Added

- 新增命令编排层 `EDSActionItem` / `EDSActionShortcut` / `EDSActionBar`：调用方描述命令意图，由组件负责翻译成 `EDSButton`、决定默认图标与角色、排布，并在宽度不足时自动降级。
- 语义 case 收敛为六个 `add / edit / delete / save / cancel / custom`，各自携带默认 SF Symbol 与默认 `EDSButton.Role`；标题默认走 EDS 内置中英文案，调用方可覆盖。
- `EDSActionShortcut` 用 `isValid` 显式表达"是否存在快捷键"，取代旧实现依赖空格哨兵值的写法；`displayString` 的修饰键顺序修正为 macOS 惯例 `⌃ ⌥ ⇧ ⌘`。
- `EDSFlowLayout` 新增带 `alignment` 的初始化重载，支持逐行 leading / center / trailing 对齐；原初始化签名保持不变，源码零破坏。

### Changed

- 命令编排层的视觉 100% 由 `EDSThemeData` 驱动，不再有任何硬编码颜色或魔法数字（对照 `MySwiftAppTools.ActionBar` 的橙色硬编码问题）。
- 快捷键不再写进按钮标题，改由 `keyboardShortcut` 生效、`.help()` 与 `accessibilityHint` 表达，符合 macOS 原生惯例。

### Fixed

- 修复中性按钮灰度层级：`normal`（`soft + neutral`）在浅色外观下恢复可见的浅灰底，`medium + neutral` 使用独立的中灰底，不再与 soft 共用白色背景。

### Compatibility

- 仅新增公开 API，`EDSFlowLayout` 原初始化签名与既有组件行为不变；公开 API 基线已更新至 767 个符号。
- 最低平台保持 iOS 17 / macOS 14，不新增第三方依赖。
- Catalog 侧边栏新增「命令编排」页。

## 0.5.0 — 2026-10-02

### Changed

- 同步 Flutter `EDS_ColorScheme_2.0`：主题颜色从直接色值升级为五个种子色，经 HCT 色调盘解析为完整语义颜色。
- 新增浅色/深色中性色基础、43 个语义角色、按外观独立的语义覆盖，以及 layer/interaction 解析器。
- `EDSThemeData` 现在统一承载 `seeds`、`semanticOverrides` 和非颜色 tokens；SwiftUI 环境与内置组件使用自适应语义颜色。
- `EDSDefaultTheme.json` 的 Seeds 与非颜色 Token 和 Flutter 包保持一致，并增加 Swift 侧的 `colors.style` 选择。
- 新增 JSON 驱动的 `.default`、`.vivid`、`.elegant` 三套色彩风格；同一组 Seed 可选择平衡、浓烈或淡雅的 tonal mapping，调用者也可加载自定义风格 JSON。
- Color Style JSON 新增可选 `contentColors.light/dark`，可随风格覆盖正文和 `onStrong` 前景色；未配置角色继续使用自动生成结果。
- Catalog 顶部新增 Color Style 选择器，可将默认、浓烈、淡雅风格与不同 Seed 组合，并实时刷新全部组件预览。
- 主题编辑器预览统一改用解析后的语义颜色，Seed、Color Style、明暗外观与其他 Catalog 页面保持一致；导出和应用主题时保留当前风格及语义覆盖。
- 主题 JSON 改用 `colors.seeds.*`；旧 `colors.primary/accent/...` 结构会返回带迁移提示的解码错误。

### Implementation

- 内置官方 Material Color Utilities 的最小 Swift HCT 实现，固定上游提交 `5b3618b16fdc3825e21d5679bafd144662088ea1`，许可证为 Apache-2.0。
- Swift tools 最低版本保持 6.1，平台最低版本保持 iOS 17 / macOS 14。

## 0.4.3 — 2026-09-24

### Added

- 新增 `EDSCommandGroup`：为同一任务域中的相邻命令提供统一的背景、描边、间距与圆角，适合桌面端密集工具栏。
- 新增 `EDSSplitButton`：保留一键主操作，并通过独立下拉段收纳同类替代命令；主操作与菜单支持分别禁用。
- 新增 `EDSCommandPopover`：使用明确的命令域名称打开结构化浮层，适合页面操作、插入和格式设置等可扩展命令集合。
- Catalog 新增“命令组合”示例，README 增加三个组件的组合用法。

### Compatibility

- 仅新增公开 API，没有删除或改变既有组件及初始化方法。
- 最低平台保持 iOS 17 / macOS 14，不新增第三方依赖。
- 公共 API 基线已更新，单元测试共 27 项通过。

## 0.4.2 — 2026-09-22

### Changed

- **`Emphasis.outline` 恢复为一等档位**（0.4.0 曾废弃），并按 Material Design 3 outlined
  配方重做视觉：**透明底 + 1pt 中性浅边框（`colors.border`）+ tone 色文字**。
  边框不再染主题色（0.4.0 前 1.5pt 实色描边“太实”的根源），强调全靠文字色；
  `success` 与 `soft` 档同规则改用 `textPrimary` 保证可读。移除 `@available(deprecated)`，
  `allCases` 恢复编译器合成。`medium`（25% 色底）与 `plain`（无底无框）不受影响，
  档位强度序：`filled` → `medium` → `outline` → `soft` → `plain`。

## 0.4.1 — 2026-09-22

### Added

- **`Role.normal`**：灰底次级操作快捷方式，等价于 `soft + neutral + regular`。
  灰底按钮是最常见的重复场景（工具栏"检测对话/导出/打开目录"一类），收进 Role 表。

### Changed

- **`filled` 彩色档文字统一白色**：`success` / `warning` 实心档从 `textPrimary` 改为
  白色，与 `accent` / `danger` 实心档观感一致（`.done` 随之为白字）。
  白字在 #27B15A / #F9B135 上对比度 2.8:1 / 1.9:1，不达 WCAG AA——杨哥目视定版取舍。
- **`medium` 底色 50% → 25%**（`outline` 废弃别名同步）。
- **`medium` 文字改为"深一档的同色系"**：`tone` 色 RGB×0.7（`neutral` 维持 `textPrimary`），
  色彩身份贯穿 filled/medium/soft/plain 四档，且与 soft 拉开文字深浅层次。

## 0.4.0 — 2026-09-21

### Changed（行为变更）

- **按钮描边退役，新增 `Emphasis.medium`（50% 中底档）**：四档 emphasis 统一为
  **底色深浅梯度**——`filled` 100% 实心 → `medium` 50% 色底 → `soft` 12% 浅底 →
  `plain` 无底。medium 文字用 `textPrimary`（同色字在 50% 彩底上对比度不达 WCAG）。
- **`Emphasis.outline` 废弃**：保留为废弃别名，渲染与 `medium` 完全一致；已用
  `emphasis: .outline` 的源码照常编译（仅废弃告警），视觉随包升级自动切换。
- **`Role.secondary` 视觉跟随**：别名从 `outline + accent` 改指 `medium + accent`，
  调用方源码零改动，取消/工具键由"白底描边"变"主题色 50% 中底"。
- `CaseIterable` 合成无法处理废弃 case，`Emphasis.allCases` 改为手动实现
  （含全部 5 个 case，outline 排最后）；Catalog 矩阵页 outline 行标注废弃。
- **需要随包重新目视的调用方**：VideoHero 44 处已迁移按钮（P2/B1–B7）中所有
  `role: .secondary` / `soft + neutral` 调用点视觉改变。

### Fixed

- **`EDSButton` 不再被容器压缩变形**：标签补 `.lineLimit(1)` + `.fixedSize(horizontal: true, vertical: false)`，
  按钮宽度永远由内容决定。此前标签 `Text` 默认可换行——父容器（HStack 等）横向空间不足时
  文字被压成多行，按钮纵向鼓胀（实例：VideoHero 场景卡「设置选中文字音色」窄窗口下折成三行）。
  修复后空间不足时整颗按钮保持胶囊形状，宁可溢出不折行。

### Changed（工具链）

- `Scripts/check-api-compatibility.sh` 的判据由 **mangled name** 换成**符号路径**（symbolgraph 的
  `pathComponents` 拼接，形如 `EDSButton.init(_:role:systemImage:action:)`）。
  mangled name 会把**外部模块名**编进去（`7SwiftUI18LocalizedStringKeyV`、`7SwiftUI4ViewRz`），
  而 Apple 在 Xcode 16 → 27 之间把 SwiftUI 拆出了 SwiftUICore，同一个 commit 在两台机器上
  会算出不同的 identifier。实测 CI（Swift 6.1.2 / Xcode 16.4）因此误报 3 条 `EDSButton`
  符号被删除，而那 3 个符号的代码一行未动。
- 基线文件随之重建为路径口径（451 条，含 medium 新符号）。跨模块扩展符号（本模块对 SwiftUI 类型所做
  extension 的成员）带 `@` 前缀，其**缺失降级为告警**而不判失败：这批符号的产出数量受
  Apple 模块拆分影响（同一 commit 本机 17 条、CI 15 条），计入失败等于把"Apple 调整了
  模块组织"变成红灯。真正的删除仍会出现在日志与 annotation 里。
- 新增 `--update-baseline` 选项，用于显式重建基线。
- `Scripts/check-api-compatibility.sh` 新增**崩溃自证**：`EXIT` trap 捕获任何非 0 退出
  （包括被 signal 打断），把"死在哪个阶段 + 之前的输出 + 工具链版本"写进 `::error::`；
  启动时先发一条 `::notice::` 心跳。所有外部命令调用都显式兜底，不再让 `set -o pipefail`
  把某个命令的 signal 退出码传播成脚本自身的失败。
  起因：一次 CI 上脚本以 **exit 134（SIGABRT）** 结束且没有留下任何 annotation，
  唯一的线索是"相比上一版只多了一处 `xcodebuild -version` 调用"。
- `Scripts/check-api-compatibility.sh` 在 GitHub Actions 下把诊断结论写入 **annotation**。
  本仓库的 job 日志接口需要 admin 权限（`/actions/jobs/{id}/logs` 返回 403），公开可读的
  只有 annotations —— 此前 CI 失败只能看到一句 `Process completed with exit code 1`，
  拿不到任何有用信息。现在失败时会带上"哪几条符号消失了"与工具链版本，成功时也会发一条
  `notice` 记录 core / external 计数。

## 0.3.1

### Added

- `EDSButton` 新增两个 `String` 标题初始化（预设角色版与三维原语版）。此前标题参数只接受
  `LocalizedStringKey`，自带本地化函数（返回 `String`）的 App 只能退回 `label:` 闭包写法。
  现在 `EDSButton(L("button.cancel"), role: .secondary) {}` 可直接编译。`String` 与
  `LocalizedStringKey` 重载并存安全：字面量调用稳定命中后者，不产生歧义。
- `EDSColorTokens` 新增派生色 `primarySoft`（`primary` 的 12% 透明版本）。包内"主题色浅底"
  统一改读它。

### Changed

- **行为变更 · 主题色收敛为单一来源 `primary`。**
  这是对既有缺陷的修复：包内对"主题色"的读取此前是**分裂**的——浅底档按钮的**底色**读
  `accentSoft`（→ `accent`），**文字**读 `primary`；`EDSSidebarItemButton` 选中态与
  `EDSEasyDesign` 的全局 `.tint()` 也读 `accent`。后果是 App 只设置 `primary` 时，浅底档
  按钮渲染成"12% 蓝底 + 橙字"，侧边栏选中项与全局 tint 停留在蓝色。
  0.3.1 起以下读取点全部改为 `primary`：
  - `EDSColorTokens.accentSoft` → 等价于 `primarySoft`（不再跟随 `accent`）
  - `EDSSidebarItemButton` 的选中底色与选中字色
  - `EDSEasyDesign` 的全局 `.tint()`
  - 按钮浅底档（`emphasis: .soft`）在 `tone: .accent` 下的底色
- `Scripts/check-api-compatibility.sh` 加固两处：
  - 对非本模块符号做前缀归一化（`s:<len><外部模块名>` → `s:EXTERNAL_`）。跨模块扩展符号的
    标识符首段是被扩展类型所属的外部模块，Xcode 16.4 → 27 之间 SwiftUI 拆出 SwiftUICore
    会改变该前缀——业务代码一字未改却被判"公开 API 被删"，是此前 CI 与本地结论不一致的根源。
    归一化后其余部分仍严格比对。
  - 基线缺失/符号图未生成时明确报根因（附 symbolgraph 清单），不再把整份基线误报成"已删除"。
- `Scripts/run-ui-tests.sh` 去掉 `-quiet`：此前失败时 CI 日志只剩一句 `Failing tests:`，
  连审计报的问题描述都看不到，无从定位。
- `Examples/PlatformCatalog/UITests/EDSPlatformCatalogUITests.swift` 的无障碍审计改用带
  handler 的重载，把问题类型与**出问题的元素**一起打印（`EDS_A11Y_AUDIT_ISSUE | …`）。

### Deprecated

- `EDSColorTokens.accent`：**包内不再读取，写它不会有任何效果。** 保留字段仅为兼容既有主题
  JSON 与 `init(primary:accent:…)` 调用方，删除会造成 API 断裂。**要变更主题色请改 `primary`。**
- `EDSColorTokens.accentSoft`：保留为 `primarySoft` 的别名，新代码请用 `primarySoft`。

### Fixed

- 修复 `EDSThemeBar`（Examples 主题预览栏）导致 iPhone 侧 UI 测试
  `testAdaptiveCatalogPassesSystemAccessibilityAudit` 确定性失败的问题（`2c554e04` 之后的 CI 红灯）：
  - 栏内文字由 `typography.captionStrong` / `monoCaption` 改用 `edsFont(...)`。前者返回
    `.system(size:)` 固定字号，**不参与 Dynamic Type 缩放**，会被 `.dynamicType` 审计判为
    "Dynamic Type font sizes are unsupported"。
  - 栏内不再使用 `ViewThatFits`。实测只要内容被包进 `ViewThatFits`，栏内**每一个** Text
    （包括完全不加字号修饰的裸 `Text`）都会被判 "partially unsupported"；换成普通
    `HStack` / `VStack` 后同样内容 0 问题。属审计误判，与字体无关。
  - 移除 `entry.detail` 详情行（`monoCaption` + `lineLimit(1)` 稳定被判 `Text clipped`）。
    主题名 Picker 与语义色色块已足够表达当前主题。
  - iPad 组审计项不含 `.dynamicType`，所以此前"iPhone 必挂、iPad 通过"。

### Compatibility

- 无破坏性变更，无公开符号被移除（`accent` 字段与四个旧 `ButtonStyle` 均保留）。
- 使用 `applyPreset(_:)` 或内置预设的 App：**零视觉变化**。三个预设的 `primary` 与 `accent`
  本来同值（`#3185FF` / `#FF6B00` / `#8B5CF6`），收敛读取点不改变它们的外观。
- 只设置 `primary` 的 App：蓝色残留被修正为跟随 `primary`，属缺陷修复。
- ⚠️ 只设置 `accent` 的 App：**该改动会静默失效**，需把赋值改到 `primary`。

### Docs

- 新增 `docs/20260921CI失败排查与修复.md`：CI 历史对照、根因对照实验、复现命令与
  `-only-testing` 三段式陷阱。
- 新增 `docs/20260921EDS0.3.1修复方案与开发计划.md`。

## 0.3.0

### Added

- `EDSButton` 新增 `Emphasis`、`Tone`、`Size` 三个正交维度：外观由视觉分量、语义色调、尺寸档位三者自由组合决定，此前一维 `Role` 无法表达的组合（如"次要但危险"、"纯文字"、"成功语义"、"小尺寸工具栏"）现已可用。
- 新增 `EDSButtonAppearance` 值对象与 `EDSButton.Role.appearance` 别名表，供上层以三维组合自封装预设。
- `EDSButton.Role` 新增 `.done`：实心成功色底 + 自适应正文色 + `checkmark` 图标，用于表达"已完成 / 点击查看"。
- `EDSButton.Role` / `Emphasis` / `Tone` / `Size` 均实现 `CaseIterable`、`Hashable`、`Sendable`。
- 新增三维原语初始化 `EDSButton(_:emphasis:tone:size:systemImage:action:)`。`emphasis` 无默认值，用于与既有一维初始化在编译期区分。
- `EDSColorTokens` 新增派生色 `successSoft`、`warningSoft`、`dangerSoft`（各为该语义色的 12% 透明版本，与既有 `accentSoft` 对称）。
- `EDSButton.Size` 提供 `.small`（28pt）/ `.regular`（34pt，读取 `controlSize.buttonHeight`）/ `.large`（44pt）三档。

### Changed

- 按钮视觉实现收敛为单一 `EDSButtonVisualBody`，四个旧 `ButtonStyle` 改为转发，消除原有四份近似重复实现。
- `.default` 预设补齐此前缺失的语义色：`success` = `#27B15A`、`warning` = `#F9B135`、`danger` = `#E54444`，与 `.orange` / `.purple` 预设一致。**此前 `.default` 的语义色会落到动态系统色。此改动会使使用 `.default` 主题的 App 中语义色发生变化**（例如危险按钮的红色由系统红变为 `#E54444`）。
- 实心档文字色按背景亮度选取：`accent` / `danger` 保持历史值 `.white`；`success` / `warning` 因白字对比度不足（约 2.8:1 / 1.9:1）改用自适应正文色。

### Compatibility

- 无破坏性变更。既有 `EDSButton(role:)`、`EDSButton(_:role:systemImage:action:)`、`EDSButton(action:label:)` 三个初始化签名与行为保持不变；四个旧 `ButtonStyle` 类型保留。
- 公开 API 兼容性检查通过（无任何公开符号被移除）。
- `.regular` 档复用 `controlSize.buttonHeight`，描边宽度与内边距沿用历史值，因此现有按钮的尺寸与描边视觉不变。

### Docs

- 新增 `docs/20260920按钮组件技术方案设计.md`、`docs/20260920按钮组件开发计划.md`。
- 新增 `Examples/Catalog/EDSButtonShowcase.swift`，展示三维组合矩阵、尺寸档位、`.done` 与 `EDSBadge` 的可点击性对照、别名等价性；Gallery 新增对应分组。

## 0.2.1

### Added

- 公开 `EDSInteractionProfile.resolved`，供上层读取按平台解析后的交互档案。
- 公开 `EDSResolvedMetrics`、`resolve(tokens:profile:horizontalSizeClass:)` 和 `interactiveHeight(for:)`，供上层复用自适应度量。
- 公开 `EDSFontRole` 和 `View.edsFont(_:tokens:)`，并新增跟随当前主题的 `View.edsFont(_:)`。

### Docs

- 说明 pointer 档案的 `minimumInteractiveDimension` 为零，行高应通过 `interactiveHeight(for:)` 计算。

### Fixed

- 将 Swift tools 最低版本从误设的 6.3 调整为 6.1，使包与 GitHub Actions `macos-15` 工具链及 Swift 6.1 宿主兼容。
- 兼容 Swift 6.1 符号图工具对 SwiftPM 临时测试模块的已知失败，确保公开 API 检查只验证主库符号图。

## 0.2.0

### Added

- 支持 iOS 17、iPadOS 17、macOS 14 和 Mac Catalyst 17。
- 新增 Touch、Pointer、Hybrid 自动交互档案及局部覆盖 API。
- 新增自适应页面边距、可读内容宽度和最小触控目标 Token。
- 新增真实多平台 Catalog 宿主工程和四平台构建检查脚本。
- 新增旧主题 Fixture、跨平台 Recipe 测试和公开 API 兼容检查。
- `EDSMultilineSubtitleRow` 新增跨平台 SwiftUI `Image` 初始化方式。

### Changed

- Page、PageStack、按钮、设置行和 Pill 根据平台能力与宽度自动调整。
- Pill 删除入口在 Touch/Hybrid 环境持续可见，并增加选择和删除无障碍语义。
- Token 编辑器在原生 macOS 使用 `NSColorWell`，在 iOS/iPadOS/Catalyst 使用 SwiftUI `ColorPicker`。
- 动态系统颜色导出为 JSON 时统一按浅色外观解析为静态 RGB。

### Compatibility

- 保留现有 Easy API、精细组件 API、预设主题 ID 和原生 macOS `NSImage` 初始化方法。
- 旧版完整和部分主题 JSON 缺少新增字段时使用兼容默认值。

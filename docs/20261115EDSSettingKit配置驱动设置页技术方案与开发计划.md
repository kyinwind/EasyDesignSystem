# EDSSettingKit：配置驱动的设置页 技术方案与开发计划

> 创建日期：2026-11-15
> 状态：**P0 / P1 均已完成**；0.6.0 待发布准备（README、版本、API 基线、无障碍审计）
> 目标包：EasyDesignSystem（新增 target / product `EDSSettingKit`）
> 目标版本：**0.6.0**（新增对外模块，按仓库语义化版本约定进 minor）
> 关联文档：`docs/20261004EDSActionBar命令编排层需求分析与技术方案.md`（同类"组件层"落地范式）

**已拍板的前置结论**（来自 2026-11-15 讨论）：

| # | 结论 | 影响 |
|---|---|---|
| 1 | 只接受 **Swift 值类型**声明；JSON 解码由宿主自己做，再翻译成值类型传入 | 库内不出现 JSON 解析、不出现字符串化 schema |
| 2 | 必须同时支持 **即时保存** 与 **整组 / 整页暂存提交** | 需要草稿缓冲区、原子提交、组级校验（§8） |
| 3 | 归属：EDS 仓库内新增 target `EDSSettingKit`，保留可剥离性 | §15 列出架构约束 |
| 4 | **已用三个存量 App 的通用设置页做过兼容性验证**，并据此补强设计 | §18，R1–R13 |
| 5 | **P0 采用方案 A**：包含 §18.6 的 R1–R4、R7–R9、R12、R10、R13 补强 | §14 的 P0 范围随之扩大 |

---

## 1. 背景与目标

### 1.1 问题

三个事实叠加，导致每个 App 都在重复付同一笔成本：

1. **设置页结构同构**。分组标题、说明文字、开关行、选择行、数值行、跳转行、危险操作，几乎每个 App 都是同样的排布。
2. **真正容易写错的不是布局，是"这一整页的行为"**：默认值漏写、key 拼错或改名后漂移、改了设置宿主没收到、重置语义混乱（"还原"和"恢复默认"混成一个按钮）、危险操作没有确认、暂存类设置被拆成多次写入导致宿主看到中间态。
3. **EDS 已经统一了视觉，但没有统一设置页的行为契约**。README 第 4 章的 Easy API 解决的是"长什么样"，设置页"怎么存、什么时候生效、怎么通知宿主"目前没有任何抽象。

结果是：视觉一致、行为不一致；每新增一个设置项，边际成本仍然很高（改声明 + 改绑定 + 改持久化 + 改同步，四处）。

### 1.2 目标

| 编号 | 目标 | 可验证形式 |
|---|---|---|
| G1 | 一份声明生成整页 | 宿主只写 `EDSSettingPage`，不写行、不写绑定 |
| G2 | 读写、默认值、类型转换由库负责 | 宿主代码里不出现 `UserDefaults.standard.bool(forKey:)` |
| G3 | 两种生效模型并存，同页可混用 | 同一页里即时项与暂存组互不干扰 |
| G4 | 变更可靠同步宿主；同一批次对 **session 观察者** 一次可见 | 一次 Apply 只产生一次 `onChange`；**不承诺**绕过 session 直接读 `UserDefaults` 的观察者也看不到中间态（§7.2） |
| G5 | 视觉与无障碍自动继承 EDS | 换主题 / 换平台 / 大字号下无需改设置页代码 |
| G6 | 渐进采用 | 老 App 可逐页迁移，未迁移页面不受影响 |

### 1.3 非目标

- **不做** JSON / plist 解析。宿主自己解码，翻译成 `EDSSettingPage`（已拍板）。
- **不做** 通用表单引擎。校验只覆盖"组级不变量 + 单字段可用性"，不提供正则 DSL、不提供跨页面表达式。
- **不做** 云同步 / 账号同步。只定义 `EDSSettingStore` 协议，iCloud / CloudKit 后端留给宿主或 P2。
- **不做** 设置页搜索排序算法研究。P1 搜索只做标题 / 标签的包含匹配。
- **不引入** 任何第三方依赖（沿用仓库现状，`Package.swift` 零外部依赖）。
- **不改变** 现有公开 API 的任何行为。

---

## 2. 现状盘点

### 2.1 EDS 里可以直接复用的资产

| 资产 | 位置 | 在 SettingKit 里的角色 |
|---|---|---|
| `EDSPage` / `EDSPageStack` | `EDSLayouts.swift:19` / `:81` | 页面骨架：标题、最大宽度、`pagePadding`、section 间距 |
| `EDSPageSection` | `EDSSurfaces.swift:344` | 一级分组标题（无背景）+ 可选分隔线 |
| `EDSGroup` | `EDSSurfaces.swift:222` | 卡片式内容分组（`filled / subtle / plain`），带 header/subtitle |
| `EDSSettingRow` | `EDSRows.swift:5` | 通用行：标题 + 副标题 + trailing，**已处理 accessibilitySize 竖排** |
| `EDSValueRow` | `EDSRows.swift:66` | 只读值行（含 `tone`） |
| `EDSInlineField` | `EDSRows.swift:121` | 标签 + 输入控件（文本行用） |
| `EDSToggle` | `EDSButtons.swift` | 开关（已有主题色 `SwitchToggleStyle`） |
| `EDSButton.Role` | `EDSButtons.swift:214` | 提交 / 还原 / 危险操作的语义角色（`primary / normal / danger …`） |
| `EDSActionBar` | `EDSActionBar.swift` | 页级提交条可复用的命令编排（P1 可选） |
| `edsTheme` + `EDSResolvedMetrics` | `EDSThemeEnvironment.swift` / `EDSAdaptiveEnvironment.swift` | 间距、控件高度、主题色，保证与页面其它部分一致 |
| `EDSEmptyState` / `EDSErrorState` | `EDSStates.swift` | 空页 / store 读取失败时的兜底展示 |

### 2.2 缺口（SettingKit 要补的正是这些）

- 没有 **键抽象**：`UserDefaults` 的字符串 key 散落在各 App。
- 没有 **存储层协议**：换后端（用户域 / suite / 文件 / 测试内存）需要改所有调用点。
- 没有 **声明模型**：行是手写 `View`，无法被遍历、被搜索、被序列化、被统一校验。
- 没有 **草稿 / 事务**：无法表达"三个字段都选好才生效"。
- 没有 **组级校验**：`EDSSettingRow` 只是布局，不知道"这一组是否构成有效配置"。
- 没有 **显隐联动 / 重置 / 子页 / 搜索**。

---

## 3. 参考实现调研（设计借鉴来源）

> 本章是**设计依据**，不是选型结论：我们不打算引入这些库，但明确列出借鉴了哪些机制、以及为什么拒绝某些做法。

### 3.1 调研方法与局限

调研对象覆盖三条线：Apple 官方范式、Swift 生态、以及跨平台（Android / Flutter / RN / Rust / Web）。信息主要来自各项目 README、架构文档与官方文档，**未逐个跑通**；因此本章只讨论机制与职责划分，不评价其代码质量或维护状态。凡是"借鉴"，都在 §3.3 映射到本文档的具体设计点，可逐条追溯。

### 3.2 逐项分析

#### 3.2.1 Apple `Settings.bundle`（`Root.plist`）

- **形态**：在 Settings Bundle 里用 plist 声明 specifier 列表（`PSGroupSpecifier` / `PSToggleSwitchSpecifier` / `PSSliderSpecifier` / `PSMultiValueSpecifier` / `PSChildPaneSpecifier` / `PSTextFieldSpecifier` / `PSTitleValueSpecifier`），系统"设置"App 负责渲染，值落在 App 的 `NSUserDefaults` 域里。
- **优点**：把"控件类型 + key + 默认值 + 标题"压缩成一条声明，是"配置驱动设置页"的原始形态；持久化完全免费。
- **借鉴**：`控件类型 + key + 默认值` 三件套的声明粒度，直接成为 `EDSSettingItem` 的字段构成（§6.1）。
- **不借鉴**：只能出现在系统"设置"里、控件集合固定、无法表达动态逻辑、外观不可控（且 [iOS 18 起出现过 specifier 不被识别的问题](https://developer.apple.com/forums/thread/764519)）。这恰恰说明**渲染必须由自己掌控**，否则连视觉统一都做不到。

#### 3.2.2 [InAppSettingsKit](https://github.com/futuretap/InAppSettingsKit)（IASK）

- **形态**：App 仍用 `Settings.bundle` 的 plist 声明设置，IASK 把**同一份 plist 在 App 内**渲染成设置页；内部模型 `IASKSpecifier` 提供 `key / title / type / defaultValue`；支持 `PSChildPaneSpecifier` 子页面、自定义 cell、以及一组 delegate 方法做局部定制。
- **优点**：这是"配置文件驱动 + 自动读写 + 宿主内渲染"最完整的现成实现，证明我们在 §1 的定位是成立的、不是空想。
- **借鉴**：
  1. **同一份声明渲染成宿主内页面**——这条确立了 SettingKit 的核心承诺（声明一次，页内渲染）。
  2. **specifier 抽象**——`EDSSettingItem` 对应思路。
  3. **delegate 逃生舱**——对应我们的"自定义行注册表 + 页级钩子"（§12）。
- **不借鉴**：plist 表达力不足（无法表达泛型值、本地化、闭包动作），最终免不了用 delegate 补；这正好是纯配置文件驱动的天花板，也印证了"值类型声明 + 宿主自行解码"的选型（已拍板结论 1）。
- **可借鉴的坑**：IASK 的定制点是围绕 delegate 方法铺开的，越用越依赖"外部协议方法命名的隐式契约"。我们选择**显式的注册表 + 显式的类型**，而不是一堆可选协议方法。

#### 3.2.3 [AndroidX Preference](https://developer.android.com/develop/ui/views/components/settings)

- **形态**：XML 声明 `PreferenceScreen / PreferenceCategory / SwitchPreferenceCompat / ListPreference / EditTextPreference`；每个 preference 带 `key`，**自动持久化到 SharedPreferences**；`android:dependency` 表达"父项打开才显示子项"；自定义控件通过继承 `Preference` 实现。
- **优点**：
  1. **"声明即持久化"的承诺**——宿主永远不碰存储 API。
  2. **`key + defaultValue`** 是设置项的最小完备信息。
  3. **`dependency`** 证明"条件显隐"可以用一个很小的原语表达，不需要表达式引擎。
- **借鉴**：§6.2 的 `EDSSettingKey<T>`（`name` + `defaultValue` + `store` 三元组）、§10 的受限显隐规则。
- **不借鉴**：XML 字符串键（改名不报错）、弱类型（`getString` 与 `getBoolean` 混用导致运行期崩溃）。我们坚持泛型键，把类型错误提前到编译期。

#### 3.2.4 [AutomaticSettings](https://github.com/krzysztofzablocki/AutomaticSettings)（krzysztofzablocki）

- **形态**：宿主写一个遵循 `AutomaticSettings` 的 Swift 结构体（纯值类型、`Codable`），用 Sourcery 生成设置 UI；支持 `range`、分组、footer 注入；**改动被收集成一次事务，可以先审阅再应用**；设置项可被标记为"需要重启"或"触发副作用"。
- **优点**：
  1. **值类型声明而不是外部配置文件**——和我们拍板结论 1 同路，且证明了它的可行性。
  2. **事务式改动 + 应用前审阅**——这是"整组暂存提交"的最佳实践形态，直接支撑 §8。
  3. **副作用 / 重启标记**——设置项除了值，还有"生效时机"这一维元数据。
- **借鉴**：§8 的草稿-提交模型、§4.1 的两种生效模型、§6.1 的 item 附带元数据（`requiresRestart` 预留位，P2）。
- **不借鉴**：**代码生成**。Sourcery 会引入构建步骤、调试断点落在生成代码里、CI 需要额外配置。EDS 坚持"纯 SwiftPM 库、零构建步骤"，所以改为运行期声明。

#### 3.2.5 [Aeastr/SettingsKit](https://github.com/Aeastr/SettingsKit)

- **形态**：声明式 SwiftUI 设置页库（`SettingsGroup` + `.indexed()`），支持导航页、按标题/标签搜索、主题定制。其 [架构文档](https://github.com/Aeastr/SettingsKit/blob/main/docs/Architecture.md) 描述了两层：**元数据节点树**（只有标题、图标、标签、层级，用于索引和搜索）+ **视图注册表**（把 id 映射到真正的 SwiftUI 视图）；`SettingsHost` 接管导航栏与布局。
- **优点**：
  1. **元数据与视图分离**——声明层可遍历、可搜索、可测试，不必被 `AnyView` 污染。
  2. **视图注册表**——自定义行不必进入声明模型，声明只留 id。
  3. **宿主接管外壳**——库不霸占页面容器，宿主决定导航方式。
- **借鉴**：§5 的"声明模型只放元数据 + `custom(id:)` 走注册表"、§12 的扩展点、§9 的外壳策略（SettingKit 只输出 `View`，不接管 `NavigationStack`）。
- **不借鉴**：首版就上搜索与多层导航带来的复杂度。我们把搜索放 P1（§14），因为它的数据结构依赖 P0 的节点树，但不反向影响 P0 接口。

#### 3.2.6 [Flutter `settings_ui`](https://pub.dev/packages/settings_ui)

- **形态**：`SettingsList(sections: [SettingsSection(tiles: [SettingsTile])])` 一个入口出页；同一套 API 按平台自动切换 Material / Cupertino / 卡片式 Web 外观。
- **优点**：**入口极简**（三层嵌套结构，且默认值齐全）；平台外观自适应对调用方不可见。
- **借鉴**：§6.4 的入口设计——`EDSSettingPageView(page:)` 一个视图搞定，平台差异由 EDS 组件吸收，调用方不写 `#if os(...)`。
- **不借鉴**：它不管持久化，所以"改完要不要保存"完全靠调用方在 `onToggle` 里自己写——这正是我们要消灭的那部分重复。

#### 3.2.7 [react-native-prefs-screen](https://www.npmjs.com/package/react-native-prefs-screen) 与 [@mmomtchev/react-native-settings](https://www.npmjs.com/package/%40mmomtchev/react-native-settings)

- **形态**：前者传一个 `items` 配置对象（每项 `type: SWITCH / TEXTINPUT / ...`）；后者强调"**可以接任意 getter / setter**"，异步时自动显示 spinner。
- **优点**：
  1. **配置数组 + 类型枚举**——最小可用的声明形态，和 §6.1 的 `EDSSettingControl` 枚举同构。
  2. **存储后端可插拔**（任意 getter/setter）——这是比"绑定死 `UserDefaults`"更强的设计。
  3. **异步提交的加载态**——提交可能耗时（未来的 iCloud / 文件后端），UI 要能表现"正在提交"。
- **借鉴**：§7.1 的 `EDSSettingStore` 协议（读/写/批量提交三个能力，而不是直接暴露 `UserDefaults`）、§8.6 的异步提交与失败回滚。
- **不借鉴**：动态类型下的隐式字符串化；Swift 侧一律泛型 + 编译期检查。

#### 3.2.8 [ratconfig](https://github.com/luccahuguet/ratconfig)（Rust / ratatui）

- **形态**：可复用的配置编辑器外壳。宿主提供 schema、默认值、校验、保存策略、保存后的 apply 行为；库负责 tabs、可见行、搜索、选中态、编辑态、诊断面板与渲染。
- **优点**：**职责边界划得最干净的一组**——"机制归库，策略归宿主"。它还显式拥有"诊断（diagnostics）"这一层，把"配置读到脏数据"当成一等公民来呈现，而不是静默吞掉。
- **借鉴**：§7 的边界（SettingKit 只管如何读写与如何提交，**不替宿主决定何时保存业务语义**）、§11 的容错与诊断收集、§4.1 的"保存策略由声明表达"。
- **不借鉴**：终端交互模型（键盘焦点、多选编辑）不适用于触摸 / 指针平台。

#### 3.2.9 [JSON Forms](https://jsonforms.io/docs/uischema/rules)（Web，schema 驱动表单）

- **形态**：数据 schema + UI schema 双份声明，UI schema 元素可挂 `rule`：`{ effect: HIDE | SHOW | ENABLE | DISABLE, condition: { scope, schema } }`。
- **优点**：**用"受限规则"而不是通用表达式**——条件被限定为"某个 scope 的值满足某个 schema 约束"，因此可校验、可静态分析、可解释给用户。
- **借鉴**：§10 的 `EDSSettingVisibilityRule`（`equals / contains / all / any / not`）。JSON Forms 把 `SHOW/HIDE` 与 `ENABLE/DISABLE` 收在同一个 `rule` 抽象下——我们 P0 只做显隐、把 `isDisabled` 留成静态布尔，P1 再评估是否也规则化。
- **不借鉴**：双 schema 的复杂度。我们只有一套 Swift 声明，UI schema 就是声明本身。

#### 3.2.10 Sindre Sorhus 的 macOS 设置窗口系（[Preferences](https://github.com/sindresorhus/Preferences) / [Defaults](https://github.com/sindresorhus/Defaults)）

- **形态**：`Preferences` 负责 macOS 设置窗口脚手架（`PreferencePane` + SwiftUI），`Defaults` 提供类型安全、带默认值、可观察的属性包装器。
- **优点**：**键的类型化访问器 + 默认值内建**，以及"设置窗口只是一个 Shell，内容是可换的"这一分层。
- **借鉴**：§7.3 与 `@AppStorage` / `Defaults` 的互操作策略；macOS 设置场景（独立窗口）留到 P2（§14）。
- **不借鉴**：`Preferences` 只解决窗口陈列，不解决页面生成；`Defaults` 只解决存储，不解决声明。两者组合起来仍缺"声明 → 页面"这一层，这正是 SettingKit 的位置。

### 3.3 借鉴映射表（设计决策 ← 来源）

| 我们的设计决策 | 出处 | 落在本文档 |
|---|---|---|
| 声明粒度 = 控件类型 + key + 默认值 + 标题 | Settings.bundle、AndroidX Preference | §6.1、§6.2 |
| 一份声明在宿主内渲染成页（而非塞进系统设置） | InAppSettingsKit | §6.4 |
| 用 Swift 值类型声明，不用外部配置文件 | AutomaticSettings（+ 拍板结论 1） | §5、§6.1 |
| 元数据与视图分离；自定义行走注册表，声明只存 id | Aeastr/SettingsKit | §5、§12 |
| 草稿 + 事务式提交 + 应用前校验 | AutomaticSettings | §8 |
| 声明里预留"生效时机"元数据（重启 / 副作用） | AutomaticSettings | §6.1（P2） |
| 存储后端可插拔（read / write / commitBatch） | react-native-settings | §7.1 |
| 异步提交的加载态与失败回滚 | react-native-settings | §8.6 |
| 显隐用受限规则，不做表达式引擎 | AndroidX `dependency`、JSON Forms `rule` | §10 |
| 机制归库、策略归宿主 | ratconfig | §7、§4.1 |
| 诊断 / 容错作为一等公民呈现 | ratconfig `diagnostics` | §11 |
| 入口极简：一个视图出页，平台差异由库吸收 | Flutter settings_ui | §6.4 |
| 与 `@AppStorage` / 属性包装器互操作，支持渐进迁移 | Sindre Sorhus `Defaults` | §7.3 |
| 库不接管导航外壳 | Aeastr/SettingsKit `SettingsHost` | §9.2 |

### 3.4 我们刻意不照抄的三件事

1. **不做代码生成**（拒绝 AutomaticSettings 的 Sourcery 路线）。理由：EDS 是纯 SwiftPM 库，引入构建步骤会污染所有宿主工程的 CI；且生成代码无法参与 API 兼容性基线。
2. **不接受"配置文件是唯一来源"**（拒绝 Settings.bundle / IASK 的 plist 路线）。理由：plist/JSON 无法承载本地化 key、闭包动作、泛型值与编译期检查；最终一定要开一个逃生舱，不如一开始就把声明放在 Swift 侧。
3. **不做通用表达式 / 通用表单引擎**（拒绝 JSON Forms 双 schema 路线的复杂度）。理由：设置页的联动 90% 是"某开关打开才显示"，把它做成图灵完备的规则系统，收益远小于调试成本。

---

## 4. 需求定义

### 4.1 两种生效模型

**模型 A：即时生效（immediate）**
值一改就写值源（store 或系统 API），并立即广播给宿主。适用于绝大多数外观 / 行为开关。

**模型 B：暂存提交（staged）**
编辑先写入**草稿缓冲区**，不触碰值源；用户点"应用"后，边界内所有值**原子写入**并只广播一次。

> 用户给的真实例子：某个设置要表达业务流程的「流程前 / 流程中 / 流程后」三个阶段配置，三个都选定后整组才有意义，单选任何一个都不能即时生效。这里的关键不是"延迟保存"，而是**"把一组字段当作一个复合值来编辑"**。

由此推出的设计结论（都是硬约束）：

1. 两种模型**不是两套机制**，而是"提交边界"位置不同：即时 = 每个控件一个边界；暂存 = section 或 page 一个边界（§8.2）。
2. **同一页可以混用**。不得强迫用户为了保存语义拆页。
3. 暂存项的控件读的是**草稿**，不是值源；外部对值源的修改不得静默覆盖草稿（§8.1）。
4. 校验必须能表达**组级不变量**（"三个都选好才算完成"），Apply 由组级校验门控（§8.3）。
5. 提交必须**原子**，宿主只收到**一次**变更通知（§7.2）。否则宿主会看到"前=新、中=旧、后=旧"的中间态并触发错误的重算。

### 4.2 宿主同步

宿主必须能在两个层次拿到值：

| 层次 | 方式 | 典型用途 |
|---|---|---|
| 拉取 | `EDSSettings.value(_:in:)` 或注入的 session | 页面渲染时读当前值 |
| 推送 | `onChange: (EDSSettingChangeSet) -> Void` | 主题色变化立即重绘、改语言立即刷新文案 |

约束：
- 即时项的每次修改 → 一次 `ChangeSet`（含单个 change）。
- 暂存 Apply → **一次** `ChangeSet`（含该边界内所有 change），`trigger = .applied`。
- `ChangeSet` 必须携带 `pageID` 与每个 change 的地址（store + key / computed id），宿主据此决定是否响应（多页共存时避免无关重算）。
- **"通知一次"不等于"事务成立"**：`UserDefaults` 每次 `set` 都会产生系统变更通知，因此绕过 session 的观察者（直接读 defaults、`@AppStorage`、`UserDefaults.didChangeNotification`）**可能看到中间态**。保证范围与边界见 §7.2。

### 4.3 三个语义必须分开命名

| 操作 | 语义 | 即时模式行为 | 暂存模式行为 |
|---|---|---|---|
| **还原**（revert） | 放弃本次修改，回到 store 当前值 | 无意义（没有草稿） | 草稿回填为 store 值，不写库、不广播 |
| **恢复默认**（resetToDefaults） | 值回到 schema 里的 `defaultValue` | 立即写库并广播 | 草稿改成默认值，**仍需 Apply** |
| **应用**（apply） | 提交草稿 | 无意义 | 原子写库并广播一次 |

> 这是设置页最常见的体验事故：把"还原"和"恢复默认"做成一个按钮。API 命名上从第一天就分开。

### 4.4 显隐联动（P1）

只支持受限原语：`equals` / `contains` / `all` / `any` / `not`，求值对象是"同一 store 内的某个 key"，取值时**草稿优先**。不支持字符串表达式、不支持跨页引用、不支持脚本。

### 4.5 校验

- **字段级**：类型、范围（`range` 自带）、必填（文本非空）。
- **组级**：section 可挂 `EDSSettingSectionValidating`，对整份草稿求值，返回带 `itemID` 的问题列表（`blocking` / `warning`）。
- 阻塞项存在时 Apply 禁用，并把问题显示在对应行下方；warning 不阻塞但可见。
- 校验器必须是**纯函数**（无副作用、可单测）。

### 4.6 容错

见 §11：未知 key、类型漂移、schema 版本演进、store 读取失败。

### 4.7 非功能需求

| 项 | 要求 |
|---|---|
| 依赖 | 零第三方依赖；只依赖 `EasyDesignSystem` |
| 平台 | 与 EDS 一致：iOS 17+ / macOS 14+ / Catalyst 17+；Swift 6 语言模式 |
| 并发 | 会话与渲染在 `@MainActor`；`EDSSettingKey` / 值 / `ChangeSet` 为 `Sendable` |
| 性能 | 单页 100 项以内无可见卡顿；显隐求值 O(规则数)，不引入全局重算 |
| 资源 | 新增 `Resources/{en,zh-Hans}.lproj/Localizable.strings`（内置文案：应用/还原/冲突/错误）。这是对首版"不新增资源文件"的修正——不新增资源就只能硬编码中文，与仓库的双语要求冲突 |
| 包体 | 可执行代码增量目标 < 100 KB；资源仅两份 strings 表 |
| 可测试性 | 默认提供内存 store，全部语义可在 `swift test` 中覆盖 |
| 兼容性 | 新增 target，不改动任何既有公开 API（§15） |

---

## 5. 领域模型

```mermaid
flowchart LR
    Page["EDSSettingPage<br/>整页声明"] --> Section["EDSSettingSection<br/>样式 + 提交策略 + 校验器"]
    Section --> Item["EDSSettingItem<br/>行元数据 + 图标 + 控件"]
    Item --> Source["EDSSettingSource<br/>stored / computed"]
    Source --> Key["EDSSettingKey(Value)<br/>name + default + store"]
    Source --> HostAPI["宿主 API<br/>系统状态 / 授权 / 扩展"]
    Key --> Store["EDSSettingStore<br/>read / write / commitBatch"]
    Session["EDSSettingSession<br/>统一读写入口"] --> Store
    Session --> Source
    Session --> Draft["Draft<br/>暂存草稿"]
    Session --> Sync["EDSSettingChangeSet<br/>批次变更广播"]
    Sync --> Host["宿主 App"]
```

五层职责：

| 层 | 类型 | 职责 | 不负责 |
|---|---|---|---|
| 声明层 | `EDSSettingPage / Section / Item / Text / Icon / Accessory` | 描述"有什么设置、怎么显示" | 不持有可变状态 |
| 值源层 | `EDSSettingSource` + `EDSSettingKey` | 值从哪来、写到哪去（存储 / 计算 / 系统 API） | 不知道 UI |
| 存储层 | `EDSSettingStore` | 物理读写、类型转换、默认值兜底 | 不知道 UI |
| 运行层 | `EDSSettingSession` | 草稿、校验门控、提交顺序、变更广播、动作状态 | 不负责排版 |
| 渲染层 | `EDSSettingPageView` + 内部 row 构建器 | item → EDS 组件 | 不直接读写存储 |

> 关键约定：**声明是不可变的、可共享的、可测试的**。所有可变状态集中在 session 里。这条约定让"页面声明"可以像配置一样被缓存、被单元测试反复使用。
>
> §18 的宿主验证给值源层追加了硬需求：三 App 的开机自启、目录授权、扩展状态都**不是** `UserDefaults` 里的值，而是"读系统状态 + 写系统 API + 失败回读"。只靠 `EDSSettingKey` 撑不住，所以值源被提升为独立一层（`EDSSettingSource`）。

---

## 6. 公开 API 设计（草图，非最终签名）

> 以下是设计意图的表达，签名以实施时为准；`public` 边界和类型关系按此收敛。

### 6.1 声明模型

```swift
// MARK: 文案与图标（R2 / R3）

/// 文案。两种求值时机不同，选错会导致"切语言不刷新"。
public enum EDSSettingText {
    /// 延迟解析：由 SwiftUI 按系统语言解析，切系统语言自动跟随。
    case key(LocalizedStringKey, bundle: Bundle? = nil)
    /// 立即求值：宿主已本地化好的字符串（App 内自管语言时使用）。
    case string(String)
}

/// 图标语义角色，映射到 EDS 语义色。**不接受裸 Color**（现有代码硬编码 .blue/.orange，迁移时收敛掉）。
public enum EDSSettingIconRole: Sendable, Hashable {
    case brand, success, warning, danger, neutral
}

public struct EDSSettingIcon {
    public let systemName: String
    public let role: EDSSettingIconRole
}

// MARK: 声明

public struct EDSSettingPage: Identifiable {
    public let id: String
    public let title: EDSSettingText?
    public let subtitle: EDSSettingText?
    public let sections: [EDSSettingSection]
    public let commit: EDSCommitPolicy            // 页级默认，可被 section 覆盖
    public let validator: (any EDSSettingPageValidating)?
}

public enum EDSSettingSectionStyle: Sendable {
    case plain      // 无背景：EDSSectionTitle + 行 + Divider（RightClickMate / VideoHero 形态）
    case carded     // 卡片：EDSGroup（TTSMate 形态）
}

public struct EDSSettingSection: Identifiable {
    public let id: String
    public let header: EDSSettingText?
    public let footer: EDSSettingText?
    public let style: EDSSettingSectionStyle
    public let items: [EDSSettingItem]
    public let commit: EDSCommitPolicy?           // nil = 继承页面
    public let validator: (any EDSSettingSectionValidating)?
}

public struct EDSSettingItem: Identifiable {
    public let id: String
    public let title: EDSSettingText
    public let subtitle: EDSSettingText?
    public let icon: EDSSettingIcon?              // R2
    public let control: EDSSettingControl
    public let accessory: EDSSettingAccessory?    // R7：徽标 / 色块
    public let visibility: EDSSettingVisibilityRule?   // P1
    public let isDisabled: Bool
    public let requiresRestart: Bool              // P2，先留位
    public let refreshesOnActivate: Bool          // R8：窗口回到前台时重读
}

public enum EDSSettingAccessory {
    case badge(EDSSettingText, role: EDSSettingIconRole)   // 状态徽标：已授权 / 未授权（P0）
    case swatches([EDSSettingIconRole])                    // 语义色预览块（P1 渲染；P0 出现时渲染占位）
}

public enum EDSSettingControl {
    case toggle(EDSSettingSource<Bool>)
    case choice(EDSSettingSource<String>, style: EDSChoiceStyle, options: [EDSSettingOption])
    case number(EDSSettingSource<Double>, range: ClosedRange<Double>, step: Double, style: EDSNumberStyle)
    case integer(EDSSettingSource<Int>, range: ClosedRange<Int>, step: Int)
    case text(EDSSettingSource<String>, placeholder: EDSSettingText?, kind: EDSTextKind)
    case readOnly(EDSSettingText)
    case navigation(destinationID: String)         // P1
    case action(EDSSettingAction)                  // R4：异步 + 二次确认 + 进度
    case custom(id: String)                        // 走 §12 注册表
}
```

**设计说明（几处非显然的取舍）**：

1. **`EDSSettingItem` 是 struct，不是泛型 enum**。Swift 枚举不支持泛型关联值（`case toggle<Value>(...)` 不合法），所以 item 保持非泛型、内部 `control` 也非泛型；**类型安全保留在值源上**（`EDSSettingSource<Bool>` 只能配 `.toggle`）。
2. **值源是 `EDSSettingSource`，不是 `EDSSettingKey`**（R1）。三个宿主的开机自启、目录授权、扩展状态都是系统状态，`key` 表达不了；`.stored(key)` 只是最常用的简写（§6.2）。
3. **`choice` 的值统一为 `String`**。存储形态是字符串（rawValue），选项由 `EDSSettingOption(value: String, title: EDSSettingText, symbol: String?)` 声明。强类型枚举访问器留到 P1（§16 Q5）。
4. **文案是 `EDSSettingText`，不是裸 `String` 或裸 `LocalizedStringKey`**（R3）。这两种的求值时机相反：`.key` 延迟解析、跟随系统语言；`.string` 立即求值、切语言不刷新。宿主用哪种取决于它的语言策略（§6.1 末尾有对照表）。
5. **动作是 `EDSSettingAction`**（R4）。`run` 是 `async throws`，可带 `confirmation`，状态由 session 的 `actionState` 承载——这样才能表达"扫描 → 确认弹窗 → 删除 → toast"与模型下载进度。
6. **`accessory` 只放三种最小装饰**（R7）：状态徽标与语义色块。任意组合的附加控件走 `custom(id:)`，不让声明模型变成视图容器。
7. **声明模型不标 `Sendable`**。`LocalizedStringKey` 的插值存储在 SDK 各版本里对 `Sendable` 的支持不一致，强行标注会逼我们放弃本地化能力。**需要跨线程传递的只有键、值与变更集**，它们都标 `Sendable`。

**文案求值时机对照（R3 的实际写法）**：

| 宿主语言策略 | 声明写法 | 切语言后的行为 |
|---|---|---|
| 跟随系统语言 | `.key("settings.title")` | 自动跟随 |
| App 内自管语言（本仓库三个宿主都是） | `.string(L("settings.title"))` | **不自动跟随**；必须让声明在每次渲染时重建（在 `body` 里构造，或对页面挂 `.id(languageToken)`） |

这条约束必须写进宿主接入文档——否则宿主一定会踩"切完语言，页面文字不变"的坑。

### 6.2 键与值

```swift
public protocol EDSSettingValue: Hashable, Sendable { }
extension Bool:   EDSSettingValue { }
extension Int:    EDSSettingValue { }
extension Double: EDSSettingValue { }
extension String: EDSSettingValue { }

public struct EDSSettingKey<Value: EDSSettingValue>: Hashable, Sendable {
    public let name: String
    public let defaultValue: Value
    public let store: EDSSettingStoreID

    public init(_ name: String,
                default defaultValue: Value,
                store: EDSSettingStoreID = .standard)
}

public struct EDSSettingStoreID: Hashable, Sendable, ExpressibleByStringLiteral {
    public static let standard: Self
    public static func suite(_ name: String) -> Self
}

/// 值源（R1）：控件挂在什么上面。
public enum EDSSettingSource<Value: EDSSettingValue> {
    case stored(EDSSettingKey<Value>)
    case computed(EDSSettingComputedSource<Value>)
}

/// 计算型值源。**有稳定 id、读取可抛错、可声明是否支持"恢复默认"**。
public struct EDSSettingComputedSource<Value: EDSSettingValue> {
    public let id: String                 // 全局唯一，用于 ChangeSet / 冲突 / 动作状态索引
    public let read: () throws -> Value
    public let write: (Value) throws -> Void
    public let defaultValue: Value?       // nil = 不支持"恢复默认"
    public let reset: (() throws -> Void)?  // 优先于 defaultValue
}
```

为什么要有 `store` 这一维：EDS 系的 App 普遍有"主 App 域 + App Group 共享域 + 调试写死域"三种需求。把 store 变成 key 的一部分，才能让一张页面里混用不同域（例如"共享域里的开关 + 本地域里的外观偏好"）而不用写两个 session。VideoHero 已经在用 `@AppStorage(..., store: UserDefaults(suiteName: appGroup))`，这条设计被真实代码验证过（§18.3）。

为什么需要 `computed`：开机自启（`SMAppService`）、目录授权（security-scoped bookmark）、Finder 扩展状态都是"读系统 → 写系统 → **可能失败 → 回读真实状态**"。`write` 抛错时，session 会重新 `read` 一次并回滚 UI（§7.2 第 7 条）。**库不内建任何系统 API 封装**：`SMAppService`、授权书签属于宿主业务（§18.9 Q10）。

**Keychain 不是 computed 的典型用例**（这是对首版文档的修正）：Keychain 需要参与暂存提交（TTSMate 一次保存 apiKey + region + ttsType），而 P0 的 computed 源**不支持暂存**（§8.2）。正确接法是**自定义 `EDSSettingStore`**（`stored` 地址），复用同一套键、草稿与批次语义。computed 只用于"系统状态"这类天然即时、无草稿语义的值。

### 6.2b 身份与地址（实现前必须定死）

三个概念分开，否则草稿、冲突、`ChangeSet` 会互相打架：

```swift
/// 设置项身份：声明期唯一，草稿 / 冲突 / 动作状态都按它索引
// 即 EDSSettingItem.id

/// 存储地址：值实际落在哪里
public enum EDSSettingAddress: Hashable, Sendable {
    case stored(store: EDSSettingStoreID, name: String)
    case computed(id: String)
}

/// 提交边界
public enum EDSCommitTarget: Hashable, Sendable {
    case section(String)   // 必须带 sectionID：一页可以有多个暂存 section
    case page
}
```

| 规则 | 说明 | 违反时 |
|---|---|---|
| item id 在页内唯一 | 用于草稿与 UI 身份 | 声明期错误 D1 |
| address 在页内唯一 | 同一地址不得被两个 item 声明 | 声明期错误 D2 |
| 同一 stored address 的类型与默认值必须一致 | 跨页/跨声明共享同一 key 时 | 声明期错误 D3 |
| computed 的 `id` 全局唯一且稳定 | 不能是 UUID 临时生成 | 声明期错误 D9 |
| 同一 address 不得跨两个提交边界 | 否则草稿归属不明 | 声明期错误 D6 |

完整的声明期校验清单见 §19。

### 6.3 存储协议

```swift
public protocol EDSSettingStore: AnyObject {
    /// 读取可失败：不要用一个会崩或静默吞错的 getter 假装成功
    func read<Value: EDSSettingValue>(_ key: EDSSettingKey<Value>) throws -> EDSSettingRead<Value>
    func write<Value: EDSSettingValue>(_ value: Value, for key: EDSSettingKey<Value>) throws
    /// 批量写：对 session 观察者一次可见；**不承诺存储层事务**（§7.2）
    func commitBatch(_ changes: [EDSSettingErasedChange]) throws
    /// 按地址移除；需要 store 信息，且可失败
    func remove(at address: EDSSettingAddress) throws
}

public struct EDSSettingRead<Value: EDSSettingValue> {
    public let value: Value
    public let source: EDSSettingValueSource   // .stored / .defaulted / .repaired
}
```

**回滚快照必须区分"不存在"与"显式存了默认值"**：快照类型是 `[EDSSettingAddress: EDSSettingStoredValue?]`，`nil` 表示当时没有这个值，回滚时执行 `remove(at:)` 而不是写回默认值。否则"用户从未设置过"会被回滚成"显式设置成了默认值"——行为上无感，但后续"恢复默认"和冲突检测都会错。

`EDSSettingRead.source` 是诊断信息的入口：宿主可以据此判断"这个值其实没存过，读的是默认值"，避免"用户以为改过、其实是默认"的错觉（§11）。

内置实现：

| 实现 | 用途 |
|---|---|
| `EDSUserDefaultsStore` | 默认；`standard` 与 `suite(_:)` 都支持 |
| `EDSInMemoryStore` | 测试与预览；无持久化 |
| 宿主自定义 | 实现协议即可接入，例如 CloudKit、文件、远程配置 |

### 6.4 页面入口

```swift
public struct EDSSettingPageView: View {
    public enum CommitBarPlacement {
        case automatic      // 默认：section footer / 页底 safeAreaInset
        case hidden         // 宿主自放按钮，直接调 session.apply(_:)
    }

    /// 入口 A：库内部创建并持有 session。适合一次性页面。
    public init(
        page: EDSSettingPage,
        store: any EDSSettingStore = EDSUserDefaultsStore(),
        commitBar: CommitBarPlacement = .automatic,
        onChange: ((EDSSettingChangeSet) -> Void)? = nil
    )

    /// 入口 B：宿主持有 session。`.hidden` 提交条、跨页读草稿、取消动作都必须走这里。
    public init(
        session: EDSSettingSession,
        commitBar: CommitBarPlacement = .automatic
    )
}
```

- 只输出 `View`，**不接管** `NavigationStack` / 窗口 / 工具栏（沿用 Aeastr/SettingsKit 的"库不霸占外壳"原则）。
- 平台差异由 EDS 组件吸收，调用方不写 `#if os(...)`。
- `commitBar: .hidden`（R13）给宿主自定义提交按钮位置的自由：TTSMate 语音页把保存按钮放在 toolbar（`TTSSettingView.swift:284-300`），SettingKit 不该把它绑死在页底。
- **两种所有权的差别必须写清**：

| | 入口 A（库创建） | 入口 B（宿主创建） |
|---|---|---|
| session 生命周期 | 跟随视图身份 | 宿主管理（可跨视图存活） |
| 语言切换 | 重建视图 = 重建 session，**草稿会丢** | `session.update(page:)` 更新文案，**草稿保留**（§6.5） |
| `.hidden` 提交条 | 拿不到 session，不可用 | 可用 |
| 取消动作 | 随视图销毁 | `session.cancelAction(id:)` |

- **P0 不提供 `registry` 参数**：`EDSSettingRowRegistry` 属 P1；P0 里 `.custom(id:)` 一律渲染占位行，并在 Debug 下输出诊断。避免"入口有参数、实现没有"的悬空引用（§14 范围清单同步）。

### 6.5 会话状态

**动作与异步状态（R4）**——历史清理、导出导入、模型下载都要这些：

```swift
public struct EDSSettingConfirmation {
    public let title: EDSSettingText
    public let message: EDSSettingText?
    public let confirmTitle: EDSSettingText
    public let isDestructive: Bool
}

public struct EDSSettingAction {
    /// 静态确认：不需要准备阶段时直接给
    public let confirmation: EDSSettingConfirmation?
    /// 动态确认：先执行准备阶段（如扫描），再按结果决定提示与文案；返回 nil = 无需确认
    public let prepare: (() async throws -> EDSSettingConfirmation?)?
    /// 执行体。progress 用于驱动 running(progress:)
    public let run: (@escaping @Sendable (Double?) -> Void) async throws -> Void
    /// 页面离开时是否取消。默认 false——历史清理这类应继续跑完
    public let cancelsOnDisappear: Bool
}

public enum EDSAsyncState: Sendable, Equatable {
    case idle
    case preparing                                        // 准备阶段（扫描中）
    case awaitingConfirmation(EDSSettingConfirmation)
    case running(progress: Double?)                       // nil = 不确定进度（转圈）
    case succeeded
    case failed(message: String)
    case cancelled
}
```

**流程**：`prepare` → 确认弹窗（动态结果优先于静态）→ `run(progress)`。这个三阶段是 TTSMate 历史清理（扫描 → 展示统计并确认 → 删除）的直接映射；只有静态确认的动作把 `prepare` 留空即可。

```swift
@MainActor @Observable
public final class EDSSettingSession {
    public private(set) var page: EDSSettingPage

    // 写入管线钩子（顺序见 §7.2）
    public var onWillChange: ((EDSSettingChangeSet, _ registerCompensation: (@escaping () -> Void) -> Void) throws -> Void)?
    public var onChange: ((EDSSettingChangeSet) -> Void)?
    public var onDidApply: ((EDSSettingApplyResult) -> Void)?

    public func value<Value: EDSSettingValue>(for key: EDSSettingKey<Value>) throws -> Value
    public func value<Value: EDSSettingValue>(from source: EDSSettingSource<Value>) throws -> Value
    public func set<Value: EDSSettingValue>(_ value: Value, for source: EDSSettingSource<Value>) throws

    public func apply(_ target: EDSCommitTarget) throws
    public func revert(_ target: EDSCommitTarget)
    public func resetToDefaults(_ target: EDSCommitTarget) throws
    public func reload() throws                                   // R8：重读 store 与 computed 源，并检测冲突

    /// 声明热更新：语言切换只更新文案，不丢草稿（§6.4 所有权表）
    public func update(page: EDSSettingPage, policy: EDSSettingPageUpdatePolicy) throws

    public func conflicts(for target: EDSCommitTarget) -> [EDSSettingConflict]
    public func resolveConflict(itemID: String, with resolution: EDSConflictResolution) throws

    public func performAction(id: String, _ action: EDSSettingAction) async
    public func cancelAction(id: String)
    public func actionState(for id: String) -> EDSAsyncState

    public func issues(for target: EDSCommitTarget) -> [EDSSettingIssue]
    public var dirtyTargets: Set<EDSSettingCommitTarget>
    public private(set) var reconciliation: EDSReconciliation?      // 回滚失败时的可查询状态
}
```

- `reload()`（R8）解决三个宿主的 `onAppear` + `didBecomeActive` 重读需求（RCM :252-264、VH :367-373、TTSM :482-485）：页面级用 `.edsSettingReloadOnActivate()`，或对 `refreshesOnActivate == true` 的行单独重读。**它同时负责检测外部修改**（§8.1 冲突规则）。
- `performAction`（R4）负责准备阶段、确认弹窗、running 态与失败信息；渲染层据此禁用行、显示进度或错误。
- `EDSSettingSession` 也让"页面外"能读同一份状态：宿主把 session 注入 environment，其他页面即可读到**草稿态**（而不是只有已提交值）——比如暂存模式下实时预览（P2）。
- 读写 API 都是 `throws`：读取可能失败（§11），**不能用一个会崩或静默吞错的 getter 假装成功**。

配套类型：

```swift
/// 声明热更新策略（§6.4 所有权表）
public enum EDSSettingPageUpdatePolicy {
    case displayOnly   // 只允许文案/图标/选项/校验器变化；结构不同则抛错。草稿与动作状态全部保留
    case structural    // 允许结构变化：保留存活 id 的草稿、丢弃消失项的草稿；
                       // 若消失项属于脏边界或正在跑的动作 → 抛错，要求宿主先处理
}

/// 外部修改导致的冲突（reload 检测，apply 前复查）
public struct EDSSettingConflict: Identifiable {
    public let itemID: String
    public let address: EDSSettingAddress
    public let baseline: EDSSettingStoredValue?   // 草稿所基于的值；nil = 当时不存在
    public let current: EDSSettingStoredValue?    // 存储现值；nil = 已被移除
}

public enum EDSConflictResolution {
    case keepDraft    // 保留草稿，把 baseline 更新为当前值（下次 Apply 会覆盖外部修改）
    case loadLatest   // 丢弃该项草稿，载入最新值
}

/// apply 的结果（onDidApply 的参数）
public enum EDSSettingApplyResult {
    case success(EDSSettingChangeSet)
    case failure(EDSSettingApplyFailure)
}

public struct EDSSettingApplyFailure {
    public let error: Error
    public let committedStores: [EDSSettingStoreID]     // 失败前已写入的域
    public let rolledBackStores: [EDSSettingStoreID]    // 成功回滚的域
    public let needsReconciliation: Bool
}

/// 回滚失败后的可查询状态（对应 state machine 的 Reconciliation 态）
public struct EDSReconciliation {
    public let failedAddresses: [EDSSettingAddress]
    public let message: String
}
```

### 6.6 提交策略

```swift
/// 声明期：只能表达"我这一节"或"整页"，因为此刻还没有 section id
public enum EDSCommitPolicy: Sendable, Equatable {
    case immediate
    case staged(scope: EDSCommitScope)
}

public enum EDSCommitScope: Sendable, Equatable {
    case section   // 边界 = 声明它的那个 section（id 在运行期才知道）
    case page      // 边界 = 整页（多个 page-scope section 共享一份草稿）
}
```

**声明期用 `EDSCommitScope`，运行期用 `EDSCommitTarget`**（§6.2b）——后者带 section id，这样 `apply` 才能指定"到底提交哪一节"：

| 声明 | 运行期 target |
|---|---|
| `section.commit = .staged(scope: .section)` | `.section(section.id)` |
| `section.commit = .staged(scope: .page)` | `.page` |

默认 `.immediate`，简单页面零配置。暂存必须显式声明——这个默认值很重要：**"忘了写"应该得到最常见的正确行为**。

### 6.7 宿主同步

```swift
public struct EDSSettingChangeSet: Sendable {
    public let pageID: String
    public let target: EDSCommitTarget?
    public let trigger: EDSChangeTrigger   // .initial / .immediate(itemID:) / .applied(target) / .reverted
    public let changes: [EDSSettingChange]
}

public struct EDSSettingChange: Sendable {
    public let itemID: String              // 设置项身份
    public let address: EDSSettingAddress  // 存储地址（含 store / computed id）
    public let oldValue: EDSSettingStoredValue?   // nil = 原本不存在
    public let newValue: EDSSettingStoredValue?   // nil = 被移除
}
```

**写入管线顺序（R12，硬约束）**：

```
1. 校验：字段级 + 组级 + 冲突复查（§8.1）
2. onWillChange(changeSet) { registerCompensation }
       ← 唯一允许副作用的钩子；每个副作用必须注册对应的补偿
3. 写存储：按 store 分组批量写；computed 逐项写
4. 更新 session 的已提交镜像 + 草稿 baseline
5. onChange(changeSet)      ← 唯一一次广播；此时宿主在回调里读 session 已是新值
6. onDidApply(.success(changeSet))
```

**失败分支**：

```
3 失败 → 逆序执行已注册的补偿 → 回滚已成功写入的域（尽力）
       → 从存储重读已提交镜像（保证 UI 显示真实值）
       → onDidApply(.failure(...))；不调用 onChange
回滚也失败 → 置 reconciliation 状态（§6.5）+ onDidApply(.failure(needsReconciliation: true))
```

**为什么第 4 步必须在第 5 步之前**：`onChange` 回调是最自然的"读新值"时机。如果镜像还没更新，宿主在回调里调 `session.value(...)` 会拿到旧值——这比不同步更糟，因为它看起来像"改了但没生效"。

**为什么第 2 步要注册补偿**：TTSMate 的注释要求"先改 EDS 单例再落 UserDefaults"（`SettingsView.swift:337-339`）。但先改了主题、存储却写失败时，界面主题会停在新值、存储停在旧值。补偿机制让这个顺序**既可满足、又能回滚**：

```swift
session.onWillChange = { changeSet, registerCompensation in
    guard changeSet.touches(styleAddress) || changeSet.touches(brandAddress) else { return }
    let old = (style: TTSMateTheme.style, brand: TTSMateTheme.brand)
    registerCompensation { TTSMateTheme.apply(style: old.style, brand: old.brand) }  // 失败时恢复
    TTSMateTheme.apply(style: newStyle, brand: newBrand)
}
```

（`touches(_:)` 是示意写法，实施时用 `changeSet.changes.contains { $0.address == ... }`。）

补偿本身抛错或失败，直接进入 reconciliation 状态，不再假装一致。

宿主也可以完全不订阅，改用拉取式 API：

```swift
public enum EDSSettings {
    public static func value<Value: EDSSettingValue>(
        _ key: EDSSettingKey<Value>,
        in store: any EDSSettingStore = EDSUserDefaultsStore()
    ) -> Value
}
```

### 6.8 调用示例

```swift
enum Prefs {
    static let autoUpdate   = EDSSettingKey("general.autoUpdate", default: true)
    static let language     = EDSSettingKey("general.language", default: "system")
    static let stageBefore  = EDSSettingKey("pipeline.stage.before", default: "")
    static let stageDuring  = EDSSettingKey("pipeline.stage.during", default: "")
    static let stageAfter   = EDSSettingKey("pipeline.stage.after", default: "")
}

// R1：系统状态值源。写失败时由 session 回读真实状态并回滚 UI。
let launchAtLogin = EDSSettingSource<Bool>.computed(
    read:  { AutoLaunchManager.shared.isEnabled },
    write: { try AutoLaunchManager.shared.setEnabled($0) }
)

// R3：宿主自管语言 → 用 .string，且声明必须在每次渲染时重建
let t = { (key: String) in EDSSettingText.string(L(key)) }

let page = EDSSettingPage(
    id: "settings.general",
    title: t("settings.page.title"),
    sections: [
        EDSSettingSection(
            id: "general",
            header: t("settings.general.header"),
            style: .plain,
            items: [
                EDSSettingItem(
                    id: "autoUpdate",
                    title: t("settings.general.autoUpdate"),
                    subtitle: t("settings.general.autoUpdate.subtitle"),
                    icon: .init(systemName: "arrow.triangle.2.circlepath", role: .brand),
                    control: .toggle(.stored(Prefs.autoUpdate))
                ),
                EDSSettingItem(
                    id: "launchAtLogin",
                    title: t("settings.general.launchAtLogin"),
                    icon: .init(systemName: "power", role: .warning),
                    control: .toggle(launchAtLogin),
                    refreshesOnActivate: true
                ),
            ]
        ),
        // 暂存：三阶段都选定才生效（用户原例）
        EDSSettingSection(
            id: "pipeline",
            header: t("settings.pipeline.header"),
            footer: t("settings.pipeline.footer"),
            style: .carded,
            items: [...],
            commit: .staged(scope: .section),
            validator: PipelineValidator()
        ),
    ]
)

EDSSettingPageView(page: page, commitBar: .automatic) { change in
    if change.changes.contains(where: { $0.name == Prefs.autoUpdate.name }) {
        Scheduler.shared.reload()
    }
}
```

> 省略的字段（`subtitle` / `icon` / `accessory` / `visibility` / `isDisabled` / `requiresRestart` / `refreshesOnActivate` / `style` / `commit` / `validator`）在最终实现里都有默认值，`EDSSettingItem` 与 `EDSSettingSection` 提供带默认参数的 `init`，让"只写必要信息"成立。示例聚焦**声明形态**，不是最终签名。

---

## 7. 存储与同步

### 7.1 默认后端：`EDSUserDefaultsStore`

- `read`：按 `key.store` 选 `UserDefaults(suiteName:)`，按 `Value` 类型调用对应 getter；不存在时返回 `defaultValue` 且 `source == .defaulted`。
- `write`：单值写。
- `commitBatch`：**同一个 `UserDefaults` 域内的批量写**。`UserDefaults` 本身没有事务，但我们可以做到"宿主可见的一次性通知"：先在一次 `dictionaryRepresentation` 快照上算 diff，再批量 `set`，最后**只广播一次** `ChangeSet`。这里的"原子"是**观察语义上的原子**（对宿主而言），不是磁盘层面的原子——文档里必须写清楚，避免误解。
- 跨域（多个 suite）的暂存提交：逐个域提交，但**广播仍只有一次**（回滚语义见 §7.4）。
- **Keychain 提供参考实现**（R6，P1 已落地）：`EDSKeychainStore`（实例配置、支持 access group 与数据保护 keychain、四种值类型编码、`throws` 错误契约）。它只承载 `.stored` 地址，**参与暂存提交**；需要更复杂的密钥策略时仍可自定义 `EDSSettingStore`。系统状态（`SMAppService`、security-scope）仍不封在库里。

### 7.2 批次原子性契约（保证范围，别过度承诺）

**保证**：

> 通过 `session` 的已提交快照与 `onChange` 观察时，一个批次只会以**完整形态**出现：要么全部变更都可见，要么一个都不可见；不存在"部分变更"的回调。

**不保证**：

> **直接观察底层存储的途径不在保证范围内**——`UserDefaults` 直读、`@AppStorage`、`UserDefaults.didChangeNotification` 都可能看到中间态。Apple 的文档明确说明：写入或移除 defaults 值会产生变更通知，即逐 key 写入 = 逐 key 通知，无法原子。

**因此"只广播一次"≠"事务成立"**。前者是 SettingKit 自己的通知契约，后者需要存储层事务。P0 的存储层是 `UserDefaults`，没有事务可言。宿主需要批次一致性时，读 session 或等 `onChange`，不要在 `@AppStorage` 回调里做依赖批次完整性的业务。

实现要点：

1. 校验：字段级 + 组级 + **冲突复查**（§8.1），全部通过才进入写入。
2. **`onWillChange` 先于任何写入执行**（§6.7）。它允许副作用，但必须注册补偿；无副作用的准备直接忽略 `registerCompensation` 即可。
3. 在内存里构造完整的新值映射，再按 store 分组落盘；computed 逐项写。
4. **写入成功后先更新 session 的已提交镜像与草稿 baseline，再广播**——保证宿主在 `onChange` 里读 session 拿到的是新值。
5. 广播：组装单个 `ChangeSet` 调用 `onChange`（**只调一次**），随后 `onDidApply(.success)`。
6. 失败：任一写入抛错 → **逆序执行补偿** → 已写入的域回滚到旧值（用写入前快照，`nil` 表示"原本不存在"，回滚时执行 remove 而不是写默认值）→ 从存储重读镜像 → `onDidApply(.failure)`，**不触发 `onChange`**。
7. `computed` 源写入抛错（R1/R12）：**回读一次真实值** → 更新镜像 → 把错误交给调用方，**不进入广播**。这正是"开机自启写入失败后开关自动弹回"的实现方式。
8. 补偿或回滚失败：置 `reconciliation` 状态（§6.5），UI 明确提示"部分设置已生效，请核对"，不假装一致。

### 7.3 与 `@AppStorage` 的互操作（迁移桥）

因为默认后端就是 `UserDefaults`，所以：

- 宿主里仍在用 `@AppStorage("general.autoUpdate")` 的旧代码，在 SettingKit 提交后**能读到新值**（同域同 key）。
- 反向：宿主用 `@AppStorage` 改了值，SettingKit 下次 `read` 能看到；但**即时项的控件不会自动刷新**，除非宿主显式调 `session.reload()`。

这条桥的意义：老 App 可以**逐页迁移**，不需要一次性改完所有页面。P0 必须保证这条路径可用，并在文档里写清它的边界（单向自动刷新不存在，需显式 reload）。

### 7.4 多 store

- 一张页面内可以混用不同 store 的 key（§6.2）。
- **跨 store 的暂存边界允许存在**（R5，原设计为拒绝），但语义降级：

| 情形 | 语义 |
|---|---|
| 同一 store 内批量提交 | 观察语义原子：全部成功或全部回滚，一次广播 |
| 跨 store 批量提交 | 逐域提交 + **一次广播**；失败时**尽力回滚**已成功的域 |
| 跨 store 且回滚失败 | 进入 `reconciliation` 状态（`session.reconciliation` 可查询）：**回读真实存储值**、保留草稿、提示"部分设置已生效，请核对"，并在 `onDidApply(.failure(needsReconciliation: true))` 上报 |

- 为什么允许：TTSMate 语音页一次保存同时写 Keychain（apiKey/region）与 UserDefaults（ttsType）（`TTSSettingView.swift:514-532`）。P0 直接拒绝会挡住真实用例。
- 文档与 UI 措辞都**不得**承诺跨域强原子。这是一条有意的取舍，不是遗漏。

### 7.5 异步存储（P1，已实现）

文件 / CloudKit / 远程配置这类后端不能走同步 `EDSSettingStore`，因此提供并行协议：

```swift
public protocol EDSSettingAsyncStore: AnyObject, Sendable {
    func readRaw(_ address: EDSSettingAddress) async throws -> EDSSettingStoredValue?
    func writeRaw(_ value: EDSSettingStoredValue, to address: EDSSettingAddress) async throws
    func remove(at address: EDSSettingAddress) async throws
    func commitBatch(_ changes: [EDSSettingErasedChange]) async throws
}
```

会话的两种构造：

```swift
EDSSettingSession(page: page, store: syncStore)          // 同步
EDSSettingSession(page: page, asyncStore: asyncStore)    // 异步
```

**语义差异（必须写清）**：

| 场景 | 同步存储 | 异步存储 |
|---|---|---|
| 即时写入（`try await set`） | 写库成功后广播 | 写库成功后广播 |
| 即时写入（UI 绑定，`setOptimistically`） | 不适用 | **乐观**：先更新镜像并广播 `.immediate`，再异步落盘；失败回滚镜像并广播 `.reverted` + `onDidApply(.failure)` |
| 暂存提交（`try await apply`） | — | 成功后才广播；提交期间 `isApplying == true`，UI 禁用按钮 |
| 初始化 | 同步读满镜像 | 不阻塞；后台加载，宿主也可在 `.task` 里 `await reload()` |
| 同步 API | 可用 | 抛 `unsupported`，强制走 async 版本 |

**为什么即时写入是乐观的**：SwiftUI 的 `Binding` 是同步的，不能在 setter 里 `await`；不乐观就会出现"开关弹回再弹过去"的抖动。代价是宿主必须把 `.reverted` 广播当成撤销信号处理（例如恢复主题）。

**退出前落盘**：`await session.flushPendingWrites()` 等待所有乐观写入完成。

---

## 8. 草稿与提交（暂存模式）

### 8.1 状态机

```mermaid
stateDiagram-v2
    [*] --> Clean
    Clean --> Dirty: 编辑暂存项
    Dirty --> Dirty: 继续编辑
    Dirty --> Clean: 还原
    Dirty --> Conflict: reload 发现外部修改
    Conflict --> Dirty: 保留草稿（baseline 更新为当前值）
    Conflict --> Clean: 载入最新值
    Dirty --> Validating: 点击应用
    Validating --> Clean: 校验通过并提交
    Validating --> Dirty: 有阻塞项，拒绝提交
    Validating --> Conflict: 提交前复查发现冲突，拒绝提交
    Validating --> Reconciliation: 跨域回滚失败
    Reconciliation --> Clean: 用户核对后确认
```

规则：

1. **草稿懒创建**：边界内第一次编辑时才创建，`Clean` 状态零开销。
2. **草稿是值类型快照**，不是对存储的引用。避免"边改边写"。
3. **读优先级**：草稿 > session 的已提交镜像 > 默认值。注意不是每次都直读 store——那样会和批次语义打架。
4. **外部修改**：`reload()` 把 baseline 与存储当前值比较，不一致即产生 `EDSSettingConflict`；行上显示提示，提供「保留草稿」/「载入最新值」两个操作，**不静默覆盖**。
5. **冲突阻塞提交**：`apply` 执行前**必须复查**冲突；仍有未解决的 → 抛 `EDSSettingError.conflictUnresolved`，不写任何值。
6. **保留草稿**：把 baseline 更新为当前值（草稿值不动），下次 apply 会覆盖外部修改——这是用户的明确选择。
7. **载入最新值**：丢弃该项草稿，回到 Clean。
8. **脏判定**：草稿与 baseline 逐值比较，而不是"是否点过控件"。

### 8.2 边界与作用域

| 声明 | 边界 | 应用按钮位置 |
|---|---|---|
| `section.commit = .staged(scope: .section)` | 该 section | 该 section 的 footer 区（右对齐） |
| `section.commit = .staged(scope: .page)` | 整页（所有 page-scope section 共享一份草稿） | 页底工具条 |
| 未声明 | 即时 | 无 |

混合规则：

- 页内同时存在 `.immediate` 项与暂存组：即时项照常直接写值源，只有暂存作用的地址进草稿。
- **`computed` 源不得出现在暂存边界内**（这是对首版"立即生效 + 调试警告"的修正）：P0 直接把这种声明视为**声明错误 D4**，加载时抛错，要求宿主把该项移到即时分组。理由——用户看到"应用"按钮就会认为所有改动都等到点按钮才生效；让某一项偷偷即时生效，是在破坏这个心智。
- **需要参与批量保存的非 UserDefaults 值（如 Keychain）走自定义 `EDSSettingStore`**，而不是 computed 源（§6.2）。这样它们能以 `stored` 地址进入暂存边界，复用同一套草稿与批次语义。
- **嵌套暂存边界不支持**：page-scope 与 section-scope 不得嵌套（page-scope 覆盖其所在页）。声明校验期报错。
- 提交 API 必须带 section id：`apply(.section("pipeline"))` / `apply(.page)`。一页有多个暂存 section 时，`apply(.section)` 不能含糊。

### 8.3 组级校验门槛

```
apply 前置条件 = 该边界内所有 key 的字段级校验通过
              ∧ 该边界的 section/page validator 不返回 blocking issue
```

- `blocking` → Apply 禁用（`EDSButton` 置灰）并显示原因；
- `warning` → Apply 可用，但问题以 `tone: warning` 的文案展示；
- 校验器签名：`(EDSSettingDraftReading) -> [EDSSettingIssue]`，`DraftReading` 只读，避免校验器改状态。

### 8.4 Apply 按钮的落位与状态

| 状态 | 表现 |
|---|---|
| 无改动 | 不显示（或禁用 + 灰字"无修改"），避免制造"没生效"的错觉 |
| 有改动且校验通过 | 主按钮可点，附"还原"次按钮 |
| 有改动但有阻塞项 | 主按钮禁用，行内红字说明缺什么 |
| 正在提交 | 主按钮进 loading，行控件禁用（防重入） |
| 提交失败 | 保留草稿 + 错误提示 + 可重试 |

按钮角色：应用 = `EDSButton.Role.primary`，还原 = `.normal`，清除类危险操作 = `.danger` + 二次确认。

### 8.5 离开页面

已实现（P1）：

| 行为 | 说明 |
|---|---|
| `.discard`（默认） | 离开页面丢弃所有草稿、baseline 与冲突；下次进来是干净状态 |
| `.keep` | 保留草稿（仅宿主持有 session 时有意义；库创建的 session 会随视图销毁） |
| `.ask` | **未做**：需要与会话生命周期耦合的弹窗，留到后续 |

`sessions.discardAllDrafts()` 也是公开 API，宿主可以自己决定何时丢弃。

### 8.6 异步提交与失败回滚

```swift
public protocol EDSSettingStore {
    // P0 同步版本
    func commitBatch(_ changes: [EDSSettingErasedChange]) throws
}
```

- P0 只用同步 `throws`：UserDefaults 不会失败，越界与类型问题在校验期拦截。
- P1 增加 `async throws` 变体（含 `progress`），供未来的文件 / CloudKit 后端；内存 store 与 UserDefaults store 直接 bridge 到同步实现。
- 失败回滚：写入前对涉及的 key 做快照（内存字典），失败时按快照逆序写回；写回本身失败则进入"不可恢复"提示，并保留草稿供人工核对。

**动作（R4）与提交是两条独立的异步路径**：`performAction` 不进提交事务，自己管理 `preparing / awaitingConfirmation / running / failed / cancelled` 状态。动作内部若要改设置，必须走 `session.set` / `session.apply`，这样才会进入 §6.7 的顺序契约与广播——保证"导出配置"这类动作改了设置时，宿主照样收到通知。

动作的生命周期规则（P0 定死，不留模糊）：

| 问题 | P0 行为 |
|---|---|
| 三阶段 | `prepare` → 确认 → `run(progress)`；动态确认优先于静态 |
| 进度 | `run` 收到的 `progress` 回调驱动 `running(progress:)`；传 `nil` = 不确定进度（转圈） |
| 取消 | `session.cancelAction(id:)`；取消后状态 `.cancelled`，不产生 toast 级错误 |
| 离开页面 | `cancelsOnDisappear: false`（默认）继续执行；`true` 则取消。理由是历史清理这类"跑了就别中断" |
| 会话销毁 | 所有动作随 session 取消；不跨 session 存活 |
| 重入 | `running`/`preparing` 期间再次触发 → 直接拒绝 |
| 结果 | `.succeeded` / `.failed(message)` / `.cancelled`；成功提示由宿主处理（toast 属宿主 UI） |

---

## 9. 渲染映射

### 9.1 item → EDS 组件

| 声明 | 承载组件 | 说明 |
|---|---|---|
| 任意带 `icon` 的行 | `EDSMultilineSubtitleRow`（图标 + 标题/副标题 + trailing） | 三个宿主已有同形状的行（`SKBaseRow` / `EDSMultilineSubtitleRow`） |
| `.toggle` | `EDSSettingRow` / `EDSMultilineSubtitleRow` + `EDSToggle` | 行整体可点（P1） |
| `.choice(.menu)` | 行 + `Menu`/`Picker(.menu)` | 右侧显示当前选项标题 + chevron |
| `.choice(.segmented)` | 行 + `Picker(.segmented)` | 宽度不足（或大字号）时降级为 menu |
| `.choice(.inlineList)` | `EDSGroup` 内多行勾选 | 选项 > 5 或含图标时用 |
| `.number(.slider)` | 行 + `Slider` + 数值文本 | macOS 额外显示 `Stepper` |
| `.number(.stepper)` / `.integer` | 行 + `Stepper` | 步进明确时用 |
| `.text` | `EDSInlineField` + `TextField` / `SecureField` | `kind == .secure` 时用 `SecureField` |
| `.readOnly` | `EDSValueRow` | 支持 tone（成功/警告色） |
| `.navigation` | 行 + chevron | P1；用宿主的 `navigationDestination` |
| `.action` | `EDSButton(role:)` 右对齐 + 行内状态 | 有 `confirmation` 时先弹确认；`running` 时禁用并显示进度；`failed` 时行内红字 |
| `.custom(id:)` | **P0：诊断占位行**（Debug 红字提示"未注册的 custom 行"，Release 隐藏） | 注册表属 P1，P0 不实现（§14） |
| 读取失败 | 行内错误态（`EDSSettingRow` + danger 文案）+ 重试 | `read` / computed `read` 抛错时（§11） |
| 冲突 | 行内提示 + 「保留草稿」「载入最新值」两个操作 | `session.conflicts` 驱动（§8.1） |
| `reconciliation` | 页面顶部警示条 | 回滚失败时；用现有 `EDSGroup` + warning 语义色，不新增组件 |
| `accessory: .badge` | `EDSBadge` | 目录授权 / 扩展状态（"已授权 / 未授权"） |
| `accessory: .swatches` | 语义色小圆点（**已实现**） | 语义色预览（`VideoHeroSettingsView.swift:306-315`、`SettingsView.swift:383-390`） |
| `style: .plain` | `EDSSectionTitle` + 行 + `Divider` | RightClickMate / VideoHero 形态 |
| `style: .carded` | `EDSGroup` | TTSMate 形态 |
| 组级提交条 | `EDSButton(.primary)` + `EDSButton(.normal)` | section footer 内右对齐 |
| 页级提交条 | `.safeAreaInset(edge: .bottom)` + 按钮组 | 有脏才出现；`commitBar: .hidden` 时由宿主自放 |

### 9.2 外壳策略

- 用 `EDSPage` / `EDSPageStack` 作滚动外壳；分组按 `EDSSettingSectionStyle` 二选一：`.plain` → `EDSSectionTitle` + 行 + `Divider`，`.carded` → `EDSGroup`。**不用 SwiftUI `Form` / `List`**。
- 理由：`Form` 的行样式、内边距、分隔线不受 EDS token 控制，在 macOS 与 Catalyst 上表现差异大，会直接破坏"换主题整页一致"的承诺。
- 代价：滚动、键盘避让、行点击态需要自己处理（`EDSSettingRow` 已有 `minHeight` 与 `accessibilitySize` 分支，可直接复用）。

### 9.3 平台差异

| 项 | iOS / iPadOS | macOS | Catalyst |
|---|---|---|---|
| 分组视觉 | 卡片（`EDSGroup`） | 同左 | 同左 |
| 选择器 | `.menu` 默认；少量选项用 `.segmented` | 优先 `.menu`（原生下拉） | 同 iOS |
| 文本编辑 | `TextField` 行内编辑 | 行内编辑 + 提交按钮 | 同 iOS |
| 快捷键 | 无 | 页级提交条：Apply `⌘⏎`、还原 `⌘⇧⏎`（**不用 `⌘Z`**，留给文本框撤销） | 无 |
| 窗口宽度 | 单列（`maxWidth` 880） | `columns: .two` 按分节均分双列；默认 `.one` | `.two` 回落为单列 |

### 9.4 无障碍与动态字体

- 每个控件：`.accessibilityLabel(title)` + `.accessibilityValue(当前值)` + `.accessibilityHint(subtitle)`。
- 分组：`.accessibilityElement(children: .contain)` + 组标题，保证 VoiceOver 读得出"第几组、几项"。
- 动态字体：`EDSSettingRow` 在 accessibility size 下已改竖排；`.segmented` 在大字号下降级为 `.menu`；自绘控件（勾选行）不得固定行高。
- 减少动态效果：提交条出现/消失不做位移动画。

---

## 10. 显隐与联动（P1，已实现）

> 定位：**A 项的当前取值决定 B / C 出不出现**。只做这一件事，不做表达式引擎、不做跨页联动。
> 状态：**已实现并测试**（2026-11-15，见 §21.5）；子页面部分见 §10.6。

### 10.1 模型：条件与效果分开

```swift
/// 条件只回答"满不满足"，不知道自己是用来显隐还是禁用。
public struct EDSSettingCondition: Sendable {
    public static func equals<Value: EDSSettingValue>(_ key: EDSSettingKey<Value>, _ value: Value) -> Self
    public static func contains(_ key: EDSSettingKey<String>, _ token: String) -> Self
    public static func all([Self]) -> Self
    public static func any([Self]) -> Self
    public static func not(Self) -> Self
}

/// 效果决定"满足条件之后发生什么"。四种效果共用同一条求值路径。
public enum EDSSettingConditionEffect: Sendable {
    case hidden      // 满足 → 隐藏
    case shown       // 满足 → 显示（用于"仅当……才显示"）
    case disabled    // 满足 → 禁用（仍然显示）
    case enabled     // 满足 → 可用
}

public struct EDSSettingVisibility: Sendable {
    public let condition: EDSSettingCondition
    public let effect: EDSSettingConditionEffect
}
```

**为什么拆成两层**：你确认了"当前没有禁用需求，但未来会有"。条件求值逻辑与效果无关，拆开后加禁用是零成本；反之如果只做 `isHidden: Bool`，将来要改公开 API。四种效果 P1 一并交付——共用一条求值路径，多写的是 4 行 `switch`。

### 10.2 求值语义（七条硬约束）

| # | 规则 | 说明 |
|---|---|---|
| 1 | **只回答"当前值是否满足"** | 纯函数、O(规则数)，不建依赖图、不缓存 |
| 2 | **草稿优先** | 某 key 属于草稿边界且有草稿则用草稿值，否则用已提交值；这样"前两阶段选好，第三阶段说明才出现"成立 |
| 3 | **条件只读值，不读可见性** | 因此不可能成环——A 的显隐不参与 B 的求值。不需要环检测 |
| 4 | **只能引用同一 store 的 key** | `store` 是运行时字段，类型系统拦不住，属运行期校验 D8（§19） |
| 5 | **不做表达式引擎** | 只有 `all / any / not` 的组合，不提供字符串表达式 |
| 6 | **隐藏不等于不提交** | 隐藏项的草稿值仍然写库（你已拍板"保留"） |
| 7 | **隐藏不等于禁用** | 隐藏：不渲染；禁用：渲染但不可交互、仍然参与校验 |

### 10.3 隐藏项的值与校验

- **值**：保留。切走再切回来，之前填的内容还在。不静默清空。
- **字段级校验**：隐藏项跳过（不给用户看不见的红字）。
- **组级校验**：校验器拿到**完整草稿**，通过新增的只读查询自己决定要不要看隐藏值：

```swift
public struct EDSSettingDraftReading {
    public func value<Value: EDSSettingValue>(_ key: EDSSettingKey<Value>) -> Value
    public func isVisible(itemID: String) -> Bool
    public func isEnabled(itemID: String) -> Bool
}
```

> 这是对首版"隐藏项不参与校验"的修正：那句话在组级校验里无法执行——校验器看不到可见性。现在把可见性显式交给校验器，由它决定语义（"三个阶段都填"是否只在三阶段都可见时才要求，属于业务判断，不该由库替它猜）。

### 10.4 整节显隐归宿主

VideoHero 那种"未购买则整个分节不出现"留在宿主，用 `if` 拼 `sections`。理由（已拍板）：分节的存在性影响 id、布局与提交边界；塞进规则系统会让草稿归属变复杂，收益为零。

### 10.5 声明期校验（补充 D8）

D8 扩展为三条：

| 子项 | 检查 | 失败处理 |
|---|---|---|
| D8a | 条件引用的 key 必须在同一页声明过 | 声明错误 |
| D8b | 引用方与被引用方必须在同一 `store` | 声明错误 |
| D8c | 被引用的 key 若属于**另一个暂存边界** | 允许，但求值时用**已提交值**；Debug 警告（宿主容易误以为会看到草稿） |

### 10.6 子页面（P1，已实现）

**范围刻意收窄：只有 `.choice(.page)`。**

| 需求 | 做法 |
|---|---|
| 展示信息（版本号 / 许可 / 开源声明） | **宿主自理**：自己放行 + `NavigationLink`，不进 SettingKit |
| 长列表选择（放下拉框不好搜索） | `.choice(.stored(key), style: .page, options:)`：行显示当前值 + chevron，点进去是**内建可搜索列表页**，选中即写回同一 source |

```swift
EDSSettingItem(
    id: "voice",
    title: "音色",
    control: .choice(.stored(Prefs.voice), style: .page, options: voiceOptions)
)
```

**为什么不需要"返回值"**：子页读写的是同一个 source。即时模式选中即落库；暂存模式写进同一份草稿，返回父页时行上显示的就是新值。草稿不会丢，只是还没提交。

**导航容器**：宿主必须在外层提供 `NavigationStack`。SwiftUI 没有公开 API 能探测"当前是否在栈里"，所以用显式声明 + 构造期诊断：

```swift
EDSSettingPageView(page: page, store: store, navigation: .hostProvided)
```

| 情形 | 行为 |
|---|---|
| 页面含 `.choice(.page)` 但未声明 `.hostProvided` | DEBUG 断言失败 + 渲染红色诊断行「子页面需要宿主提供 NavigationStack」；RELEASE 渲染诊断行但不崩 |
| 声明了 `.hostProvided` 但实际没加栈 | 库无法验证；由 README 的使用要求兜住（点了没反应，开发期靠上面的诊断提前暴露） |
| 页面不含子页 | 参数可省略，行为不变 |

**P1 不做**：`navigation(id:)` 注册表导航、多层子页（父→子→孙）、子页独立提交边界、`.sheet` 兜底。

**实现状态（2026-11-15）**：`EDSChoiceStyle.page` + `EDSSettingChoiceListPage`（搜索框、选中态、空态）已落地；`EDSSettingPage.requiresNavigationStack` 检测 + `navigation: .hostProvided` 诊断已落地。见 §21.6。

### 10.7 渲染与测试（已落地）

- 渲染：`plain` 分组的 `Divider` 按**可见项**重算；`disabled` 用 `.disabled` 作用到整行。
- 单测：14 项（条件原语、四种效果、草稿优先、隐藏仍提交、校验器可见性、D8a/b/c 各一反例）。
- Catalog：`EDSSettingKitGallery` 新增「条件显示」分节（显示 + 禁用两种效果）。

---

## 11. 容错与迁移

| 情况 | 行为 | 可见性 |
|---|---|---|
| 地址从未写过 | 返回 `defaultValue`，`source == .defaulted` | Debug 日志；可开关的诊断面板 |
| 类型漂移（存的是 `Int`，声明为 `Double`） | 尽力转换（整数 → 浮点）；不可转换则回落默认值 + `source == .repaired` | 诊断面板列出 |
| 存的是已废弃 key | 声明层不再引用即天然忽略；提供 `migrate(from:to:)` 钩子在页面加载时搬值 | Debug 日志 |
| `read` 抛错（store 或 computed） | 该行进入**读取失败态**（danger 文案 + 重试），页面其余部分照常可用；不静默用默认值冒充 | 用户可见 |
| session 加载期多处读取失败 | 页面级 `EDSErrorState` + 重试；已成功的行仍可用 | 用户可见 |
| 外部修改导致冲突 | `reload()` 产出 `EDSSettingConflict`；行内提示两个操作；**阻塞 apply** 直到解决 | 用户可见 |
| 回滚失败 | `session.reconciliation` 可查询 + 页面顶部警示条 | 用户可见 |
| schema 版本变更 | `schemaVersion` + `migrations` 链；缺少某一步或迁移闭包抛错 → `session.migrationFailure`，版本号不前进 | 诊断面板可见 |
| 未知的 `custom` id | Release 隐藏，Debug 渲染红色诊断行 | 仅 Debug |

**错误类型（P0 至少这些 case）**：

```swift
public enum EDSSettingError: Error {
    case readFailed(EDSSettingAddress, underlying: Error)
    case writeFailed(EDSSettingAddress, underlying: Error)
    case conflictUnresolved([EDSSettingConflict])
    case validationFailed([EDSSettingIssue])
    case rollbackFailed(EDSSettingApplyFailure)          // 含 needsReconciliation
    case declarationInvalid([EDSSettingDeclarationIssue]) // §19
    case actionCancelled(String)
}
```

**原则**：**宁可让问题可见，不要用默认值掩盖问题**。设置页最隐蔽的 bug 是"用户以为自己的配置生效了"。

---

## 12. 扩展点

| 扩展点 | 形态 | 典型用途 |
|---|---|---|
| 自定义行 | `EDSSettingRowRegistry.register(id:) { item, session in ... }`（**已实现**：页面级、last-wins；未注册时 Debug 诊断 / Release 隐藏） | 目录授权、引导图、富预览 |
| 自定义 store | 实现 `EDSSettingStore` | CloudKit、文件、远程配置 |
| 页级钩子 | `onWillChange`、`onChange`、`onDidApply` | 埋点、先切主题再落盘、业务重算、失败上报 |
| 自定义动作 | `EDSSettingAction(run:confirmation:)` | 导出导入、历史清理、模型加载 |
| 自定义值源 | `EDSSettingSource.computed(read:write:)` | 用户授权、系统偏好、Keychain、远程配置 |
| 自定义校验器 | 实现 `EDSSettingSectionValidating` / `EDSSettingPageValidating` | 跨字段不变量 |
| 自定义外壳 | 直接用 `EDSSettingSession` + 自己的 `View` | 完全接管排版 |
| 诊断 | `session.diagnostics()` + `EDSSettingDiagnosticsView` | 排查值来源、冲突、读失败、迁移失败 |

`custom(id:)` 的设计沿用 Aeastr/SettingsKit 的"视图注册表"思路：声明模型里**只存 id**，不存 `AnyView`。原因：一旦声明里出现 `AnyView`，声明就不可缓存、不可比较、不可测试，也会把 SwiftUI 的视图身份混进数据层。

**作用域边界（2026-11-15 拍板）**：`.custom` 只替换行的 trailing 控件区；标题 / 副标题 / 图标 / 徽标 / 分隔线仍由标准行渲染。**整块自定义内容**（引导图、富预览等）不进 SettingKit，宿主直接写普通 SwiftUI——整块内容本质上不是"一行设置"，套行外壳反而别扭，也会让行布局规则（大字号竖排、分隔线）失效。同理，信息类子页面（版本号 / 许可 / 开源声明）也归宿主（§10.6）。

---

## 13. 测试与验收

### 13.1 单元测试（`Tests/EDSSettingKitTests`）

| 测试 | 断言 |
|---|---|
| 默认值兜底 | 未写过的地址读 `defaultValue`，`source == .defaulted` |
| 类型漂移 | `Int` 存、`Double` 读 → 转换成功；不可转换 → 默认值 + `.repaired` |
| 读取失败 | store 抛错 → 行进入失败态；**不返回默认值冒充成功** |
| 即时写 | `set` 后 store 立即被写，`ChangeSet` 只含该项 |
| 草稿隔离 | 暂存 `set` 后 store **未变**；`value(for:)` 返回草稿值 |
| 批次可见性 | 用 spy store 断言 `commitBatch` **只被调用一次**，`onChange` **只触发一次** |
| 提交失败回滚 | 注入抛错 store → 旧值全部还原、草稿保留、`onDidApply(.failure)` |
| **回滚区分 absent** | 原本不存在的地址 → 回滚后执行 `remove`，而不是写入默认值 |
| **补偿顺序** | `onWillChange` 注册两个补偿 → 失败时逆序执行 |
| **镜像先于广播** | `onChange` 回调内读 `session.value` 已是新值 |
| 组级校验门槛 | 三阶段缺一 → `apply` 抛错、store 不变 |
| 冲突阻塞 apply | 外部改动后未解决冲突 → `apply` 抛 `conflictUnresolved`，store 不变 |
| 冲突解决 | `keepDraft` 保留草稿并更新 baseline；`loadLatest` 丢弃草稿 |
| 还原 | 草稿回到已提交镜像值，store 不变 |
| 恢复默认 | 即时模式写库一次；暂存模式只改草稿；computed 无 default 时跳过并给诊断 |
| 显隐求值 | 草稿优先；隐藏项仍被提交 |
| 多 store | 混用 `standard` 与 `suite` 可读；跨 store 提交**只广播一次** |
| 跨 store 失败回滚 | 第二个域抛错 → 第一个域回滚；回滚也失败 → `reconciliation` 非空 + 回读真实值 |
| computed 源读取 | `read` 闭包被调用；值变化后 `reload()` 能拿到新值 |
| computed 源写失败 | `write` 抛错 → **回读一次** → 镜像回到真实值，且**不广播** |
| 顺序契约 | spy 记录调用顺序：`onWillChange` → 写入 → 更新镜像 → `onChange` → `onDidApply` |
| **声明期校验** | D1–D10 每条各一个反例，`validate()` 各报对应错误（§19） |
| **声明热更新** | `update(.displayOnly)` 换文案后草稿仍在；结构变化走 `.structural` 时丢弃消失项草稿 |
| 动作：三阶段 | `prepare` 返回确认 → 确认后才 `run`；`prepare` 返回 nil → 直接执行 |
| 动作：进度 | `run` 回调进度 → `running(progress:)`；回调 nil → 转圈 |
| 动作：取消 | `cancelAction` → `.cancelled`；`cancelsOnDisappear` 生效 |
| 动作：异步失败 | `run` 抛错 → `.failed`，行可用、可重试 |
| 动作：防重入 | `preparing`/`running` 期间再次触发 → 直接拒绝 |
| 图标角色 | `.brand/.success/.warning/.danger/.neutral` 映射到对应语义色，不接受任意 Color |
| 内置文案 | 应用/还原/冲突/错误四类文案在 en 与 zh-Hans 资源里都存在（§15.4） |
| `@AppStorage` 互操作 | SettingKit 提交后，`UserDefaults.standard` 立即读到新值；**不作为批次一致性依据** |

### 13.2 集成 / UI 测试

- Catalog 新增 `EDSSettingKitGallery`：即时页 + 暂存页 + 混合页 + 系统状态源页 + 动作页（含动态确认）。`.custom` 只用占位行，不建注册表（P1）。
- 复用 `Examples/PlatformCatalog/UITests` 的 `performAccessibilityAudit`，验证设置页无无障碍告警。
- 动态字体最大档下，`segmented` 降级、行不截断。
- **App 内切语言**：Gallery 提供切换按钮，验证整页文案全部更新、无中英混排、无遗漏 key。
- **端到端迁移演练（P0 必做）**：把 VideoHero 通用设置页（最小、5 项）在一个临时分支上真做一遍，记录实际改动行数与仍走 custom 的项，用真实数据替换 §18.7 的估算。

### 13.3 平台与基线

- `Scripts/validate-platform-builds.sh`：`swift build` / `swift test` 纳入新 target；Catalog 在 iOS / iPad / macOS / Catalyst 四目标仍能编译。
- `Scripts/check-api-compatibility.sh`：新增 target 无"符号被删"风险，但**要把 `EDSSettingKit` 纳入基线采集**，避免后续迭代悄悄改签名。

### 13.4 验收清单（P0）

- [ ] 一份 30 行的声明能出完整设置页，宿主代码里没有 `UserDefaults`
- [ ] 即时项改动后，宿主 `onChange` 收到 1 次；**回调内读 session 已是新值**
- [ ] 暂存组三字段缺一 → Apply 禁用且说明缺什么
- [ ] 三字段齐全 → 点 Apply 后宿主收到 **1 次**通知，包含 3 条 change，每条带 `itemID` + `address`
- [ ] 批次中途失败 → 补偿已执行、存储已回滚（含 absent 情况）、镜像已回读、`onDidApply(.failure)`、**`onChange` 未触发**
- [ ] 外部修改 → `reload()` 标记冲突 → `apply` 被拒 → 「保留草稿」与「载入最新值」两种解决都正确
- [ ] **系统状态开关**（computed 源）：写入失败后开关回到真实值，并显示行内错误
- [ ] **动作三阶段**：`prepare` 扫出统计 → 确认弹窗显示统计 → 执行删除；取消后状态为 `.cancelled`
- [ ] **动作生命周期**：`cancelsOnDisappear` 两种取值行为符合 §8.6 的表
- [ ] **顺序契约**：宿主在 `onWillChange` 里切主题，页面看不到旧 token 的一帧；写库失败时主题被补偿回去
- [ ] **文案**：宿主自持 session 时，切语言调用 `update(.displayOnly)` 后整页文案更新且**草稿仍在**；`.key` 声明跟随系统语言
- [ ] **分组样式**：`.plain` 与 `.carded` 各渲染一次，视觉分别对齐 RightClickMate 与 TTSMate
- [ ] **徽标 / 色块**：`accessory` 在窄窗口与大字号下不挤压标题
- [ ] **国际化**：内置文案（应用/还原/冲突/错误）在 en 与 zh-Hans 下都有、无遗漏、无中英混排
- [ ] **迁移演练**：VideoHero 通用页真做一遍，记录实际改动与覆盖率（替换 §18.7 估算）
- [ ] 换主题（浅色/深色/自定义 Seed）设置页视觉跟随，无需改代码
- [ ] macOS 与 iOS 上同一份声明渲染合理，无 `Form` 默认样式残留
- [ ] `swift test` 全绿；四平台 Catalog 编译通过；无障碍审计通过

---

## 14. 分期计划

> 2026-11-15 拍板：方案 A。**本节是本项目唯一的权威范围清单**——§18.8、R7 等其他章节若与本节冲突，以本节为准。实施时逐项勾选。
> 已知并有意排除在 P0 之外的项，用 `（P1）` 显式标注，避免"文档里写了、实现里没有"的悬空承诺。

### P0：核心（勾选式实施清单）

> 状态：**进行中**。A–E 已落地，D 渲染层与 Gallery 已通过本机 `swift build` 与 32 项单测；四平台编译与迁移演练待验证。实施记录见 §21。

**A. 模型与值源** ✅
- [x] 声明模型：`EDSSettingPage / Section / Item / Text / Icon / Accessory / SectionStyle`
- [x] 标识与地址：`EDSSettingKey / EDSSettingStoreID / EDSSettingAddress / EDSCommitTarget / EDSCommitScope / EDSCommitPolicy`
- [x] 值源：`EDSSettingSource` 的 `stored` 与 `computed`（含稳定 `id`、`read throws`、`default`、`reset`）
- [x] 动作：`EDSSettingAction`（`prepare` / 静态确认 / `run(progress)` / `cancelsOnDisappear`）
- [x] 声明期校验 D1–D10（D3/D8 依赖跨页与显隐规则，P0 只做页内部分）+ `EDSSettingDeclarationIssue`

**B. 存储** ✅
- [x] `EDSSettingStore`（`readRaw` / `writeRaw` / `remove(at:)` / `commitBatch`；泛型便利方法见协议扩展）
- [x] `EDSUserDefaultsStore`（`standard` + `suite`）
- [x] `EDSInMemoryStore`
- [x] 跨 store 批次 + 尽力回滚 + `reconciliation`
- [x] 回滚快照区分"不存在"与"显式默认值"

**C. 会话** ✅
- [x] 草稿 / 即时 / 暂存 / 还原 / 恢复默认
- [x] `apply(_ target:)` / `revert(_ target:)` / `resetToDefaults(_ target:)`
- [x] `reload()`（含冲突检测）/ `conflicts(for:)` / `resolveConflict(itemID:with:)`
- [x] `update(page:policy:)` 声明热更新（`.displayOnly` / `.structural`）
- [x] 写入管线：`onWillChange(registerCompensation:)` → 写入 → 更新镜像 → `onChange` → `onDidApply(result)`
- [x] 动作状态：`performAction` / `cancelAction` / `actionState`（见 §21 的签名偏差）
- [x] `reconciliation` 公开状态

**D. 渲染** ✅
- [x] 控件：toggle / choice(.menu, .segmented) / number / integer / text（含 `secure`）/ readOnly / action
- [x] 图标：语义角色 → EDS 语义色
- [x] 状态徽标 `accessory: .badge`（语义色块 `.swatches` 属 **P1**，P0 渲染占位）
- [x] 分组样式 `.plain` / `.carded`
- [x] 提交条 `.automatic` / `.hidden`（页级 + 分组级）
- [x] 读取失败态 / 冲突提示（保留草稿、载入最新值）/ reconciliation 与失败警示条
- [x] `.custom(id:)` 占位行（Debug 诊断，不做注册表）
- [x] `.edsSettingReloadOnActivate()`

> P0 偏差：`.choice(.inlineList)` 降级为 menu（内联列表与 EDS 行排版冲突，留 P1）；`action` 用普通 `Button` 而非 `EDSButton`，因为内置文案来自 target 资源包，`EDSButton` 又只接受 `LocalizedStringKey`/`String`。

**E. 资源与文案**
- [x] `Sources/EDSSettingKit/Resources/{en,zh-Hans}.lproj/Localizable.strings`
- [x] 内置文案接入渲染层（提交条 / 冲突 / 读取失败 / 回滚提示）

**F. 验证**
- [x] 单测覆盖 §13.1 已实现部分（28 项全绿；渲染相关测试随 D 补）
- [x] Catalog Gallery（`Examples/Catalog/EDSSettingKitGallery.swift`：即时 / 暂存 / computed / 动作 / 两种分组）
- [x] 四平台编译：macOS / iOS Simulator / Mac Catalyst（`swift build --triple` 验证）；iPad 与 iOS 同产物
- [x] 无障碍审计用例已加（Catalog 第五个 tab + `performAccessibilityAudit`），**受环境限制未在本机执行**，见 §21.4
- [x] VideoHero 通用页迁移演练（`Examples/Catalog/EDSSettingKitMigrationDrill.swift`，数据见 §21.4）

### P0 明确不做
设置搜索、子页面导航、条件显隐、`EDSSettingRowRegistry`、Keychain store、语义色块 `accessory`、macOS 双列与快捷键、跨进程通知、JSON 解码示例、`schemaVersion` 迁移。

### P1：交互完备（勾选式）

- [x] 条件显隐：四种效果（hidden / shown / disabled / enabled）+ 草稿优先求值 + `isVisible` / `isEnabled` 校验查询 + D8a/b/c
- [x] 子页面：仅 `.choice(.page)`（内建可搜索列表 + 同一 source）；宿主必须提供 `NavigationStack` 并传 `navigation: .hostProvided`，缺失时 DEBUG 断言 + 诊断行
- [x] 选择页搜索（标题明文 + 关键词，`.key` 文案靠 `keywords`）
- [x] 整页搜索（`EDSSettingSearch` + `searchEnabled`；按标题 / 副标题 / item id 匹配）
- [x] `EDSSettingRowRegistry`（自定义行；页面级、last-wins、未注册给诊断）
- [x] 语义色块 `accessory`（4 个语义圆点，带无障碍标签）
- [x] `schemaVersion` + 迁移钩子（缺失步骤/迁移失败可诊断，基线不写元数据）
- [x] macOS 快捷键（页级 `⌘⏎` / `⌘⇧⏎`）与双列布局（`columns: .two`，按分节均分）
- [x] `leaveBehavior`（`.discard` / `.keep`）
- [x] 诊断面板（`EDSSettingDiagnosticsView` + 可单测的快照）
- [x] 异步 store 变体（`EDSSettingAsyncStore` + 乐观即时写入 + `apply` async）
- [x] Keychain store 参考实现（R6）：`EDSKeychainStore` + 8 项测试

### P2：生态与迁移

设置页模板库（把各 App 的重复页面收敛成可复用声明）、`requiresRestart` / 副作用标记、JSON → 值类型的**宿主侧参考解码器**（示例代码，不进库）、远程配置 / A-B、CloudKit store、`Preferences` 窗口场景封装。

### 建议的版本落点

| 版本 | 内容 |
|---|---|
| 0.6.0 | P0（新 target + 首个可用版本） |
| 0.7.0 | P1 |
| 0.8.0 | P2（按需） |

---

## 15. 兼容性与回滚

### 15.1 影响面

| 文件 | 变更 |
|---|---|
| `Package.swift` | 新增 target `EDSSettingKit`（依赖 `EasyDesignSystem`，`resources: [.process("Resources")]`）+ product；`EasyDesignSystemCatalog` 增加对该 target 的依赖 |
| `Sources/EDSSettingKit/**` | 新增 |
| `Sources/EDSSettingKit/Resources/**` | 新增 `en.lproj` / `zh-Hans.lproj` 的 `Localizable.strings` |
| `Examples/Catalog/**` | 新增展示页（建议加） |
| `Tests/EDSSettingKitTests/**` | 新增 |
| `Scripts/validate-platform-builds.sh` | 无需改（`swift build` / `swift test` 覆盖全 package 与全部 target） |
| `Scripts/check-api-compatibility.sh` | 基线采集范围加入新 target |
| `README.md` | 新增一章（安装与最小用法） |
| `CHANGELOG.md` | 0.6.0 `### Added` |

**不改动**：`Sources/EasyDesignSystem/**` 内任何既有类型与方法签名。

### 15.2 兼容性承诺

- 不引入第三方依赖，最低平台与 EDS 一致（iOS 17 / macOS 14 / Catalyst 17），Swift 6 语言模式不变。
- 现有 App 不引入新 product 时**零影响**。
- `EDSSettingKit` 的公开 API 从 0.6.0 起遵循仓库既有规矩：`1.0.0` 前 patch 只做向后兼容新增与修复，minor 用于有架构意义的变更。

### 15.3 回滚

- 宿主侧：删除对 `EDSSettingKit` 的依赖，页面回到手写 `EDSSettingRow` 即可；**已写入 `UserDefaults` 的值不需要迁移**（key 是宿主自己命名的）。
- 库侧：删除 `Sources/EDSSettingKit` + `Package.swift` 中的 target/product + Catalog 引用，即完全回到 0.5.5 状态（因为没有任何 EDS 既有文件被改动）。
- 这条"回滚零残留"是选择"新增 target 而非改 EDS 核心"的直接收益。

### 15.4 可剥离性约束（为将来独立成仓留后门）

1. `EDSSettingKit` **不得** import `EDSMaterialColorUtilities` 或任何 EDS internal 符号。
2. 不得定义对 `EasyDesignSystem` 的扩展（`extension` 只能在自己的类型上）。
3. 不新增跨模块的全局状态。
4. 满足以上三条时，`Sources/EDSSettingKit` + 一个独立 `Package.swift` 即可单独发版。

### 15.5 持久化与数据格式（无数据库变更）

**明确写死：本功能不涉及任何数据库迁移、不新增 Core Data / SwiftData 实体、不修改 EDS 现有存储。**

| 项 | 约定 |
|---|---|
| 存储介质 | 默认 `UserDefaults`（`standard` 或指定 suite）；库不落文件、不建目录 |
| 值类型 | 只存 `Bool / Int / Double / String`（`EDSSettingValue` 四种）。枚举以 rawValue 字符串存 |
| key 归属 | 宿主 key **完全由宿主命名**，库不加前缀、不做命名空间隔离。**唯一例外**：迁移版本号用库保留 key `settingkit.schema.<pageID>`（只存 Int，且基线版本不写） |
| 旧 key 兼容 | 库不迁移、不重命名、不删除旧值。宿主改用 SettingKit 时沿用原 key 即天然兼容；换 key 由宿主自己写迁移钩子（P1 `schemaVersion`） |
| 写入时机 | 即时项每次交互写一次；暂存项 Apply 时批量写。**不存在后台写入**，库不订阅任何系统事件 |
| 回滚 | 删除 target + product 即可；`UserDefaults` 里的值原样保留，宿主可继续用 `@AppStorage` 读 |
| 审计 | 不做值级审计日志（P2 若需要，走宿主 `onChange` 记录） |

---

## 16. 开放问题（决策状态）

> Q8 已于 2026-11-15 拍板：**方案 A**，P0 含 §18.6 的补强项。Q9–Q11 是方案 A 落地的必要前提，**暂按建议值执行，如有异议随时可推翻**（推翻会改 §6/§7 的契约表述）。

| # | 问题 | 结论 | 状态 |
|---|---|---|---|
| Q1 | 页面级与 section 级暂存混用时，Apply 放哪？ | 各自边界各放一处：section 级在 footer，page 级在页底 `safeAreaInset`；**不合并**成一个"全局应用" | 建议（待确认） |
| Q2 | 有未提交草稿时离开页面 | **已定**：默认 `.discard`；提供 `.keep`；`.ask` 未做 | 已实现（2026-11-15） |
| Q3 | 暂存模式是否需要"预览应用" | 不做。暂存组的值只在组内互相影响，跨页预览会引入未提交状态的传播问题 | 建议（P2 再评估） |
| Q4 | `custom(id:)` 注册表的作用域 | 页面级（`EDSSettingPageView(registry:)` 传入），不做全局单例 | 建议（待确认） |
| Q5 | 枚举选择是否要强类型 key | P0 用 `EDSSettingKey<String>` + options；P1 视需求决定是否加 `EDSSettingEnumKey` | 建议（待确认） |
| Q6 | 首版是否包含设置搜索 | **已定**：选择页搜索 + 整页搜索均在 P1 交付 | 已实现（2026-11-15） |
| Q7 | 是否要"分组折叠" | 不做折叠，用 section 分隔 + 文案提示 | 建议（待确认） |
| **Q8** | P0 是否包含 R1–R4、R7–R9、R12 补强 | **包含**。P0 变重，但出来就能替换真实页面；补充项见 §14 | ✅ **已定（方案 A）** |
| Q9 | 跨 store 暂存是否接受"尽力回滚"（R5） | 接受，并在文档显著标注非强原子 | 暂按建议执行 |
| Q10 | 是否随包提供 Keychain store / 系统状态封装 | **Keychain：提供参考实现**（`EDSKeychainStore`，可选用）；**系统状态封装仍不提供**（`SMAppService`、security-scope 属宿主业务） | 已调整（2026-11-15，§21.8） |
| Q11 | 是否接受"`.string` 文案要求声明每次渲染重建"（R3） | 接受，并在 Catalog 放一个切语言演示页做验收 | 暂按建议执行 |

---

## 17. 风险

| 风险 | 概率 | 影响 | 缓解 |
|---|---|---|---|
| **方案 A 让 P0 变大，迟迟出不了可用版本** | 高 | 长期无法验证价值 | 按依赖顺序分里程碑落地：① Model + 值源 + Store + Session（可单测）② Renderer 基础控件 ③ 图标/徽标/分组样式 ④ 动作与确认。每个里程碑都可编译、可验收 |
| 声明层变成"第二种 UI 框架"，宿主还是要写自定义行 | 中 | 抽象漏气，迁移成本高 | P1 就把注册表做掉；Catalog 里覆盖 3 类真实自定义行 |
| 暂存边界的原子语义在 UserDefaults 上做不到真事务 | 中 | 宿主观感与文档承诺不符 | §7.2 明确"观察语义原子"；用 spy store 单测钉死"只广播一次" |
| 跨 store 提交退化为尽力回滚 | 中 | 极端情况下"部分生效" | §7.4 明示；`needsReconciliation` 状态 + 文档措辞不承诺强原子 |
| 页面声明过于灵活，导致每页都在写自定义 item | 中 | 退化成手写 | P0 控件集合固定；新增控件类型要走设计评审 |
| 与 `@AppStorage` 双写导致值回跳 | 低 | 难查的 bug | §7.3 明确单向自动刷新不存在，需显式 reload |
| 大字号 / 窄窗口下 `segmented` 与行布局破损 | 中 | 无障碍缺陷 | 复用 `EDSSettingRow` 的 accessibilitySize 分支 + 降级规则 |
| 新增 target 拖慢 `swift test` | 低 | CI 变慢 | 单测不依赖 SwiftUI 快照，纯值语义测试 |

---

**一句话**：EDSSettingKit 的价值不在"少写几个 `Toggle`"，而在**把设置页的生效时机、原子性、宿主同步这三件容易做错的事变成库的契约**，让每个 App 的设置页在行为上也可预测。

---

## 18. 宿主兼容性验证：三个既有 App 的通用设置页

> 验证日期：2026-11-15　验证方式：读代码，不改宿主
> 对象：RightClickMate / VideoHero / TTSMate_MacOS 的「通用设置页」
> **结论先行**：**骨架成立，细节不够**。按当前设计，三个通用页里能"纯声明化"的只有语言、主题/风格这几项；占多数的**系统状态行**（开机自启、目录授权、扩展状态）和**带副作用的动作行**（导出/导入/清理）需要 §18.6 的补强。补强后约 70–80% 的行可声明化。

### 18.1 已经被真实代码验证成立的设计

先记好消息——以下取舍在三个 App 里都得到了印证：

| 设计点 | 印证 |
|---|---|
| 把 `store` 放进 key（§6.2） | VideoHero 用 `@AppStorage(..., store: UserDefaults(suiteName: appGroup))` 读共享域（`VideoHeroAutomationSettingsView.swift` 约 :52-56） |
| 两种生效模型（§4.1） | RightClickMate 菜单页有 `saveConfiguration()` 显式提交（`MenuSettingsView.swift:138-153,184`）；TTSMate 语音页有 toolbar 保存按钮 + `save()`（`TTSSettingView.swift:284-300,514-532`） |
| 库不接管外壳（§9.2） | 三 App 的设置窗口都是 `NavigationSplitView` + 侧栏，内容区才是页面；SettingKit 只出单页正好嵌入 |
| 渲染复用 EDS 组件（§9） | 三 App 已在用 `EDSSectionTitle` / `EDSGroup` / `EDSMultilineSubtitleRow` / `EDSBadge`，迁移不需要换视觉语言 |
| 显隐规则刻意收窄（§10） | 三个通用页**没有**字段级联动；唯一的动态是 VideoHero 按 `hasPurchasedPro` 隐藏整个分节，属于"结构级显隐"，本来就该归宿主。P1 再上字段级规则是对的 |

### 18.2 RightClickMate 通用设置页

`RightClickMate/View/GeneralSettingsView.swift`（575 行）。结构是 `ScrollView + VStack + EDSSectionTitle + 行`，**无卡片背景**。

| 区块 | 行号 | 元素 | 元素类型 | 值来源 |
|---|---|---|---|---|
| 核心目录权限 | :92-107 | 3 × 目录授权行（图标 + 标题/路径 + 状态徽标 + 授权按钮） | 自定义行 | security-scoped bookmark + 文件系统可访问性（:336-359） |
| Finder 扩展 | :116-125 | 状态徽标 + 打开系统设置按钮；下方 2 张引导图（:124） | 自定义行 | `FinderExtensionStatusManager` 系统状态 |
| 帮助 | :134-148 | 可折叠区 + 3 个动作行 + 未读红点 | 结构化自定义 | `SHCHelpCenterManager` |
| 数据备份 | :157-190 | 导出 / 导入 / 重置用量（3 个动作横排） | 动作 | — |
| 重置用量确认 | :236-248 | destructive 弹窗 + toast | 动作附件 | — |
| 开机自启 | :196-207 | 开关 | **系统状态** | `AutoLaunchManager`，写失败回读 |
| 显示语言 | :217-231 | segmented 选择器 | **系统状态** | `SHCAppLanguageManager` |
| 状态刷新型 | :252-264 | `onAppear` + `didBecomeActive` 重读 | 页面级 | 系统状态会变 |

### 18.3 VideoHero 通用设置页

`VideoHero/VideoHero/View/Settings/VideoHeroSettingsView.swift`，通用页是 :224 起的 `VideoHeroGeneralSettingsView`。

| 区块 | 行号 | 元素 | 元素类型 | 值来源 |
|---|---|---|---|---|
| 开机自启 | :232-256 | 开关 + `power` 图标 | **系统状态** | AutoLaunchManager |
| 语言 | :252-266 | segmented | **系统状态** | SHCAppLanguageManager |
| 主题色 | :268-315 | menu picker + 4 个语义色块（:306-315） | 存储 + 装饰 | `VideoHeroThemeController` |
| 显示风格 | :317-338 | segmented | 存储 | 同上 |
| 诊断日志 | :340-360 | 打开目录按钮 | 动作 | — |
| 外壳 | :140-200 | `NavigationSplitView` + `EDSSidebarGroupView` + 8 个分节，`automation`/`myVoice` 按 `hasPurchasedPro` 显隐 | 结构 | 购买状态 |

### 18.4 TTSMate 通用设置页

`TTSmate/View/Setting/SettingsView.swift`，通用页是 :418 起的 `GeneralSettingsView`。

| 区块 | 行号 | 元素 | 元素类型 | 值来源 |
|---|---|---|---|---|
| 外观 | :340-405 | 品牌色 menu + 颜色风格 menu + 4 色点预览（:383-390） | 存储 + 装饰 | `@AppStorage` + `TTSMateTheme.apply` |
| 开机自启 | :435-448 | 开关 | **系统状态** | AutoLaunchManager |
| 语言 | :458-475 | segmented | **系统状态** | SHCAppLanguageManager |
| 历史清理 | :275-335 | 按钮 → 异步扫描 → 确认弹窗（带宽高统计）→ 删除 → toast | 动作 | 文件系统 |
| 外壳 | :186-246 | `NavigationSplitView` + List 侧栏 + 4 个分节 | 结构 | — |
| 语音页保存 | `TTSSettingView.swift:284-300,514-532` | toolbar 保存按钮；`save()` 一次写 **Keychain + UserDefaults** | 暂存 + 跨后端 | Keychain + DefaultsTools |

### 18.5 五类元素的跨 App 统计

| 类别 | RightClickMate | VideoHero | TTSMate | 当前设计 |
|---|---|---|---|---|
| 存储型标量 | 0 | 2（主题色、显示风格） | 2（品牌色、风格） | ✅ 完整 |
| 系统状态（读系统 / 写系统 / 失败回读） | 5（3 目录 + 扩展 + 自启） | 1（自启） | 1（自启） | ❌ 无值源抽象 |
| 动作（含确认 / 异步 / 进度） | 4（导出、导入、重置、帮助 3 项） | 1（打开目录） | 1（历史清理，异步） | 🟡 只有同步闭包 |
| 自定义视图 | 3 目录行 + 2 引导图 | 色块组 | 色点组 | 🟡 需 P1 注册表 |
| 结构容器 | plain 分组 | 侧栏 + 购买门控 | carded 分组 | 🟡 分组样式未区分 |

一句话：**三个通用页里真正"存个值"的只有语言和主题；占大头的是系统状态与动作。** SettingKit 的成败不在"能不能渲染开关"，而在"能不能表达非 `UserDefaults` 的值源与带副作用的动作"。

### 18.6 设计缺口与修订建议

按严重度排序。每条：现象 → 与当前设计的冲突 → 修订 → 建议期次。

#### R1（阻断）值源只有存储型，缺"计算型 / 系统型"

- **现象**：三个 App 的开机自启都是 `AutoLaunchManager.shared.isEnabled` + `setEnabled()`，且**写失败后回读系统值**（RCM :196-207、VH :232-256、TTSM :435-448）。
- **冲突**：`EDSSettingKey<Value>` 只能指向 `EDSSettingStore`，无法表达"get/set 走任意 API"。
- **修订**：控制项接受 `EDSSettingSource` 而不是 key：

```swift
public enum EDSSettingSource<Value: EDSSettingValue> {
    case stored(EDSSettingKey<Value>)                       // 常用简写
    case computed(get: () -> Value, set: (Value) throws -> Void)
}
```

- **期次**：**P0**。没有它，三个 App 迁移的第一个开关就卡住。

#### R2（阻断）行缺图标与语义色

- **现象**：RCM 几乎每行都是 `icon + iconColor`（硬编码 `.blue/.orange/.green`）；`SKBaseRow` / `SKToggleRow` / `SKActionRow` 的公开签名就是 `icon/iconColor/title/subtitle`。
- **冲突**：`EDSSettingItem` 只有 title/subtitle，**没有图标字段**。
- **修订**：`icon: EDSSettingIcon?`，`EDSSettingIcon(systemName: String, role: EDSSettingIconRole)`，role 映射到 EDS 语义色（brand / success / warning / danger / neutral），**不接受裸 `Color`**——顺手把现有硬编码色收敛掉。
- **期次**：**P0**（否则迁移后视觉倒退）。

#### R3（高）文案类型：`String` 与 `LocalizedStringKey` 的求值时机完全不同

- **现象**：三个 App 的文案都由 `L()` 返回 `String`，并明确"按用户选择的显示语言查表，而非始终跟随系统语言"（`TTSmate/Components/L10n.swift:6-8`、`RightClickMate/ViewModel/L10n.swift:12-14`）；切语言靠 `refreshToken` 强制重建视图（`SettingsView.swift:192,198`）。
- **冲突**：`LocalizedStringKey` 由 SwiftUI 按系统 locale 解析，**不跟随 App 内语言选择**；`String` 在构造声明时求值，**切语言不刷新**。两者都不能直接满足"运行时切语言 + 自定义 bundle"。
- **修订**：`EDSSettingText` 支持 `.key(LocalizedStringKey)` / `.string(String)`，并写死两种用法的约束：

| 宿主语言策略 | 声明写法 | 刷新机制 |
|---|---|---|
| 跟随系统语言 | `.key("settings.title")` | SwiftUI 自动 |
| App 内自管语言（本仓库三 App 都是） | `.string(L("settings.title"))` | **声明必须每次渲染重建**（在 `body` 里构造，或 `.id(languageToken)`） |

- **期次**：**P0**。这条不写进文档，宿主一定会踩"切语言后页面文字不变"的坑。

#### R4（高）动作需要 async / 确认 / 进度 / 错误

- **现象**：历史清理 = 扫描（耗时）+ 带统计的确认弹窗 + 删除 + toast（TTSM :275-335）；模型加载有 `ProgressView`（`TTSSettingView`）；重置用量是 destructive 确认（RCM :236-248）。
- **冲突**：修订前的 `case button(action: () -> Void)` 无法表达异步、确认与失败。
- **修订**：

```swift
public struct EDSSettingAction {
    public let run: () async throws -> Void
    public let confirmation: EDSSettingConfirmation?   // title/message/confirmTitle/destructive
}
```

session 暴露 `actionState: [String: EDSAsyncState]`（idle / running(progress?) / failed(message)），行在 running 时禁用并显示进度。危险操作必须声明 `confirmation` 才允许 `.danger` 角色。
- **期次**：**P0**（"危险操作二次确认"是本项目的既定原则）。

#### R5（高）"跨 store 暂存边界禁止"挡住真实用例

- **现象**：TTSMate 语音页一次保存同时写 Keychain（apiKey/region）与 UserDefaults（ttsType）（`TTSSettingView.swift:514-532`）。
- **冲突**：§7.4 规定"跨 store 的暂存边界在 P0 直接拒绝"。
- **修订**：改为允许，但**语义降级**——逐 store 提交 + 一次广播 + 失败时**尽力回滚**（记录已成功的 store，逆序回滚；回滚失败进入"需人工核对"状态）。文档必须写明：**跨 store 不具备强原子性**。
- **期次**：**P0** 语义调整（改 §7.2 / §7.4）。

#### R6（中）敏感值需要 Keychain 后端（或明确不做）

- **现象**：`KeychainTools.save(apiKey/region)`（`TTSSettingView.swift:522-523`），输入用 `SecureField`。
- **冲突**：§7.1 只列了 UserDefaults / 内存 / 自定义。
- **修订**：文档明确边界——**Keychain 不在库内**，提供 `text(kind: .secure)` 的渲染能力与 `EDSSettingStore` 的接入示例；是否随包提供 `EDSKeychainStore` 由 Q10 决定。
- **期次**：P1（P0 可用 custom 行过渡）。

#### R7（中）行内附加内容：徽标 / 色块组 / 双按钮

- **现象**：目录行 = 徽标 + 按钮（RCM :413-440）；主题行 = picker + 4 色块（VH :306-315）；TTSM 外观 = 2 picker + 4 色点（:383-390）；菜单行 = picker + toggle + 2 个排序按钮 + 计数徽标（`MenuSettingsView` 约 :290-320）。
- **冲突**：`.readOnly` 只支持一段文本，无法承载"值 + 状态 + 附加控件"。
- **修订**：P0 增加 `accessory: EDSSettingAccessory?`（`.badge(EDSSettingText, tone:)` / `.swatches([EDSSettingColorRole])`）；任意组合走 `custom(id:)`（P1）。
- **期次**：徽标 **P0**；色块与组合 P1。

#### R8（中）外部状态刷新

- **现象**：`onAppear` + `didBecomeActive` 重读系统状态（RCM :252-264、VH :367-373、TTSM :482-485）。
- **冲突**：设计只有"store 变更广播"，没有"重新从系统读"的入口。
- **修订**：`session.reload()`（重读所有 `computed` 源与 store 值）+ 页面修饰器 `.edsSettingReloadOnActivate()`。
- **期次**：**P0**（否则窗口重开后自启状态是陈旧的）。

#### R9（中）分组样式未区分 plain / carded

- **现象**：RCM 用 `EDSSectionTitle + 行 + Divider`（无卡片）；TTSM 用 `EDSGroup`（卡片）；VH 用 `EDSSectionTitle + 行`。
- **冲突**：§9.1 只映射到 `EDSPageSection`，没有 plain/carded 之分。
- **修订**：`EDSSettingSection.style: .plain / .carded`，分别映射到 `EDSSectionTitle + VStack(+Divider)` 与 `EDSGroup`。
- **期次**：**P0**（直接关系视觉一致性）。

#### R10（低）footer 需要动态文本

- **现象**：统计类 footer，如 `EDSBadge("Total : 3/8")`（`MenuSettingsView.swift` 约 :203-212）。
- **修订**：footer 类型改为 `EDSSettingText?`（同时支持 String 与 Key）。
- **期次**：**P0**（成本极低）。

#### R11（低）跨进程同步：明确不做

- **现象**：VH 用 App Group suite；RCM 的 Widget / Finder 扩展读共享域。
- **修订**：文档写清边界——**共享域的读写由 store 负责，跨进程刷新由宿主自行处理**（DistributedNotification / `WidgetCenter.reloadAllTimelines()`）。P2 再评估内建。
- **期次**：文档补充。

#### R12（低）写入与宿主副作用的顺序契约

- **现象**：TTSM 注释明确要求"先改 EDS 单例再落 UserDefaults，否则 `EDSThemeRoot` 先重绘、读到旧 token 且不再触发第二次刷新"（`SettingsView.swift:337-339`）。
- **冲突**：设计默认顺序是"写 store → 广播"，与它正好相反。
- **修订**（已落进 §6.5 / §6.7）：会话提供 `onWillChange` / `onChange` / `onDidApply` 三个钩子，顺序写死为：

```
onWillChange → 写 store（批量）→ onChange（一次广播）→ onDidApply
```

> 实施时的命名演进：最初议过 `onWillApply`，最终统一为 `onWillChange`——它对即时项（单值提交）和暂存项（批量提交）都能覆盖，不必区分两套钩子。

- **期次**：**P0**（把顺序契约写进 §7.2）。

#### R13（低）页级 Apply 按钮位置需要可换

- **现象**：TTSMate 语音页的保存放在 toolbar（`TTSSettingView.swift:284-300`），不在页底。
- **修订**：`EDSSettingPageView(commitBar: .automatic / .hidden)`；`.hidden` 时宿主自放按钮，直接调 `session.apply(.page)`。
- **期次**：**P0**（低成本，别把宿主绑死在页底）。

### 18.7 迁移可行性（项级判定）

| App | 通用页元素数 | 补强后可声明化 | 仍需 custom |
|---|---|---|---|
| RightClickMate | 11 | 语言、开机自启、导出/导入/重置（action）、帮助 3 项 | 3 目录授权行、Finder 扩展行、2 张引导图 |
| VideoHero | 5 | **实测 5/5 可声明化**（见 §21.4；色块预览仍缺渲染） | 侧栏与购买门控留在宿主 |
| TTSMate | 4 | 外观（色点预览 P1）、自启、语言、历史清理（异步 + 确认） | 无 |

**结论修正**：VideoHero 一页已用真实代码走通，从"估算 70–80%"改为"最小页 5/5，复杂页仍约 70–80%"。剩余 custom 集中在授权、引导图、色块预览三类——正好是 §12 注册表要接的 20–30%。

### 18.8 对 §14 分期的影响（✅ 已按方案 A 定稿）

> 2026-11-15 拍板：**方案 A**——P0 直接包含下列补强。§14 的 P0 表已同步更新。

| 修订 | §14 原定 | 定稿 | 理由 |
|---|---|---|---|
| R1 值源 | 未覆盖 | **P0** | 3/3 App 的开关都靠它 |
| R2 图标 | 未覆盖 | **P0** | 迁移后视觉不能倒退 |
| R3 文案 | 未覆盖 | **P0** | 每行都用 |
| R4 动作 | 未覆盖 | **P0** | 危险操作确认 |
| R5 跨 store | P0 禁止 | **P0 改为允许（尽力回滚）** | 真实用例 |
| R7 徽标 | 未覆盖 | **P0**；色块 P1 | 目录状态需要 |
| R8 刷新 | 未覆盖 | **P0** | 自启状态会陈旧 |
| R9 分组样式 | 未覆盖 | **P0** | 视觉一致性 |
| R12 顺序 | 未覆盖 | **P0** | 主题类设置会闪旧值 |
| R10 / R13 | — | **P0**（低成本） | — |
| R6 Keychain | 未覆盖 | P1 | P0 可用 custom 过渡 |
| R11 跨进程 | — | 文档补充 | 不内建 |

> 代价：P0 从"9 项"变成"9 项 + 约 8 项补强"，工作量明显变大。备选路径（只做纯存储、先迁 VideoHero 主题类页面、R1/R4 推 P1）已放弃。

### 18.9 新增待拍板问题

| # | 问题 | 我的建议 | 影响 |
|---|---|---|---|
| Q8 | P0 是否包含 R1–R4、R7–R9、R12 的补强？ | **包含**。不含则 P0 产不出能替换任何真实页面的版本；但要接受 P0 变重 | 直接决定 P0 范围与工期 |
| Q9 | 跨 store 暂存是否接受"尽力回滚"（R5）？ | **接受**，并在文档显著标注非强原子 | 影响 §7.2 契约表述 |
| Q10 | 是否随包提供 Keychain store / 系统状态封装？ | **都不提供**：只给 `computed` 值源原语与 store 协议，`SMAppService`、security-scope 属宿主业务 | 影响 R1/R6 的落点 |
| Q11 | 是否接受"`.string` 文案要求声明每次渲染重建"（R3）？ | **接受**，并在 Catalog 放一个切语言演示页做验收 | 影响宿主写法约定 |

---

## 19. 声明期校验与身份规则（实现前置）

> 这一章把散落在 §6.2b、§8.2、§10 的约束收成一份清单。**实施第一步就要把 `validate()` 写出来**，否则后面所有"草稿归属""冲突检测"都没有可靠前提。

```swift
public struct EDSSettingDeclarationIssue: Error, Hashable {
    public let code: String            // "D1"…"D10"
    public let itemID: String?
    public let sectionID: String?
    public let message: String
}

extension EDSSettingPage {
    /// 纯函数，无副作用；DEBUG 下由 EDSSettingPageView 自动调用并 fail-fast
    public func validate() -> [EDSSettingDeclarationIssue]
}
```

| 编号 | 规则 | 为什么 |
|---|---|---|
| **D1** | `item.id` 页内唯一 | 草稿、冲突、动作状态都按 item id 索引 |
| **D2** | `address` 页内唯一（同一 store+name 或同一 computed id 不得被两个 item 声明） | 否则同一地址有两份草稿，谁赢说不清 |
| **D3** | 同一 `stored` address 的类型与默认值必须一致（跨页/跨声明比对） | 两个页面用同一个 key 却声明不同类型，会互相写坏 |
| **D4** | 暂存边界内不得出现 `computed` 源 | 见 §8.2：不能让暂存组里的项偷偷即时生效 |
| **D5** | `page` 与 `section` 两种暂存边界不得嵌套 | 边界归属不明；混用只允许"不同 section 各自 staged" |
| **D6** | 同一 `address` 不得出现在两个不同的提交边界 | 草稿归属唯一性 |
| **D7** | `action.id` 页内唯一 | `actionState` 按 id 索引 |
| **D8** | 显隐规则引用的 key 必须存在且与引用方同 `store` | `store` 是运行时字段，类型系统拦不住（§10） |
| **D9** | `computed.id` 全局唯一且稳定（不得用临时 UUID） | 它是 computed 源的唯一身份，用于 ChangeSet / 冲突 / 动作状态 |
| **D10** | `page.id` 非空且全局唯一 | `ChangeSet.pageID`、多页共存时的宿主分发 |

**失败策略**：

| 构建配置 | 行为 |
|---|---|
| DEBUG | `EDSSettingPageView` 初始化时调用 `validate()`；有 issue → `assertionFailure` 并渲染红色诊断页（把 D 编号与 itemID 打出来） |
| RELEASE | 不崩溃；渲染错误页并打印一次日志。**绝不静默丢弃非法声明**——那会让宿主以为页面正常 |

---

## 20. 修订记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v1 | 2026-11-15 | 初稿：背景、调研、领域模型、API、两种生效模型、渲染映射（17 章） |
| v2 | 2026-11-15 | 追加 §18：三个存量 App 的通用设置页逐行验证，产出缺口 R1–R13 |
| v3 | 2026-11-15 | 拍板方案 A：R1–R4、R7–R9、R12、R10、R13 进 P0；同步 §5/§6/§7/§14 |
| v4 | 2026-11-15 | 按外部评审修订：收窄批次承诺（§7.2）、副作用补偿（§6.7）、session 所有权与声明热更新（§6.4/§6.5）、computed 禁止暂存（§8.2）、身份与地址规则（§6.2b）、错误契约（§11）、动作三阶段（§6.5/§8.6）、i18n 资源（§4.7/§15.1）、P0 清单唯一化（§14）、迁移演练（§13.2）、新增 §19 声明期校验 |

---

## 21. 实施记录

### 21.1 第一刀（2026-11-15）：A–C 与资源落地

| 目录 | 文件 | 说明 |
|---|---|---|
| `Package.swift` | — | 新增 target / product `EDSSettingKit`（依赖 `EasyDesignSystem`，`resources: [.process("Resources")]`）与 test target |
| `Sources/EDSSettingKit/Model/` | `EDSSettingValue.swift` | 值协议、擦除值、种类、修复策略 |
| | `EDSSettingText.swift` | 文案（`.key` / `.string`）、图标语义角色、徽标 / 色块、文本输入类型、选项 |
| | `EDSSettingSource.swift` | 存储域、地址、键、computed 源、擦除源 |
| | `EDSSettingControl.swift` | 控件枚举、确认、动作（prepare / run(progress) / cancelsOnDisappear） |
| | `EDSSettingDeclaration.swift` | 页面 / 分组 / 行 / 提交策略与目标 / 校验器协议 / 只读草稿视图 |
| | `EDSSettingValidation.swift` | §19 声明期校验（P0 覆盖 D1/D2/D4/D5/D6/D7/D9/D10） |
| `Sources/EDSSettingKit/Store/` | `EDSSettingStore.swift` | 存储协议、读取结果、擦除变更、错误契约 |
| | `EDSUserDefaultsStore.swift` | 默认后端（standard + suite）、NSNumber 反解 |
| | `EDSInMemoryStore.swift` | 测试 / 预览后端、可注入写失败 |
| `Sources/EDSSettingKit/Session/` | `EDSSettingSessionTypes.swift` | 变更集、补偿登记器、应用结果、冲突、动作状态、热更新策略 |
| | `EDSSettingSession.swift` | 草稿、提交管线、冲突、reload、动作、声明热更新 |
| `Sources/EDSSettingKit/Resources/` | `en.lproj` / `zh-Hans.lproj` | 应用 / 还原 / 冲突 / 读取失败 / 回滚提示 |
| `Tests/EDSSettingKitTests/` | `EDSSettingKitTests.swift` | 28 项：存储、声明校验、会话、动作 |

**验证**：`swift build` 通过；`swift test` 60 项全绿（原有 32 项 + 新增 28 项）。测试全部是纯值语义，不依赖 SwiftUI 渲染。

### 21.2 与设计文档的偏差（均为实施中的收紧或等价替换）

| # | 文档写法 | 实施写法 | 原因 |
|---|---|---|---|
| 1 | `performAction(id:_:) async` | `performAction(id:_:) -> Task<Void, Never>` | 只有返回 Task 才能让 `cancelAction(id:)` 真正取消正在执行的动作 |
| 2 | 进度回调未标隔离 | `EDSSettingProgressHandler = @MainActor (Double?) -> Void` | Swift 6 严格并发下，非隔离闭包写 MainActor 状态会报错 |
| 3 | `item.onWillChange`（R12 初稿） | 会话级 `onWillChange(changeSet, collector)` | 统一即时与暂存两条路径；命名最终为 `onWillChange` |
| 4 | `EDSSettingItem` 含 `visibility` / `requiresRestart` | P0 不含，P1/P2 加性补 | 避免死字段；`visibility` 属 P1，`requiresRestart` 属 P2 |
| 5 | `control.source` 公开返回存在性 | 只公开 `control.address / kind / isComputed` | 公开 existential 会把内部擦除类型拖进 public API |
| 6 | `EDSSettingConfirmation` 可 Hashable | 只能 `Equatable` | `LocalizedStringKey` 不满足 `Hashable` |
| 7 | D1–D10 全部 P0 | D3（跨页类型一致性）与 D8（显隐引用）P1 | 需要跨页 ledger 与显隐规则，P0 只做页内部分 |
| 8 | D6 独立规则 | 由 D2 保证，另保留跨边界集合检查 | 地址唯一即天然保证一个地址只属于一个边界 |

### 21.3 第二刀（2026-11-15）：渲染层与 Gallery

| 文件 | 说明 |
|---|---|
| `Renderer/EDSSettingRendering.swift` | 文案解析（`.key` 延迟 / `.string` 原文）、图标语义色、内置文案 |
| `Renderer/EDSSettingRowView.swift` | 行布局（图标 + 标题/副标题 + 徽标 + trailing）、大字号竖排、冲突 / 读取失败态 |
| `Renderer/EDSSettingControlView.swift` | 八种控件、Binding 接线、动作三阶段状态、`.custom` 占位 |
| `Renderer/EDSSettingCommitBar.swift` | `EDSSettingCommitBarState` 纯状态 + 提交条（应用 / 还原 / 恢复默认） |
| `Renderer/EDSSettingPageView.swift` | 两个入口、分组样式、页级 / 分组级提交条、警示条、确认弹窗接线 |
| `Renderer/EDSSettingReloadModifier.swift` | `.edsSettingReloadOnActivate()`（iOS scenePhase / macOS didBecomeActive） |
| `Examples/Catalog/EDSSettingKitGallery.swift` | 演示页：即时项、暂存组、computed 源、动作、两种分组 |
| `Tests/…` | 追加 4 项提交条状态测试（共 32 项） |

**验证**：`swift build`（macOS，含 Catalog）与 `swift build --triple arm64-apple-ios17.0-simulator` 均通过；`swift test` 32 项全绿（包内共 92 项）。Catalyst 与无障碍审计待跑。

**渲染层偏差**：

| # | 文档写法 | 实施写法 | 原因 |
|---|---|---|---|
| 1 | `.choice(.inlineList)` | P0 降级为 menu | 内联列表与 EDS 行排版冲突，属 P1 |
| 2 | 复用 `EDSBadge` | 用 token 自绘胶囊 | `EDSBadge` 只接受 `LocalizedStringKey` / `String`，而文案是 `EDSSettingText`（可能是延迟解析的 key） |
| 3 | 提交按钮用 `EDSButton` | 用 `EDSButton(EDSSettingBuiltIn.string(...))` | 内置文案在 target 资源包；`EDSButton` 对 `String` 会再查主 bundle，未命中就原样显示，结果正确 |
| 4 | 动作行用 `EDSButton` | 用普通 `Button` + `.bordered` | 同上：避免内置文案二次查表 |
| 5 | 页面标题交给 `EDSPage` | 用 `EDSPage` 作外壳，标题自绘 | `EDSPage` 标题只接受 `LocalizedStringKey` |
| 6 | `confirmHandler` 未规定呈现 | `.alert` + `CheckedContinuation` 注入 | 动作的确认弹窗必须由渲染层提供；session 只等一个 Bool |
| 7 | 未规定失败展示 | 新增 `session.lastFailure` + 页面顶部警示条 | 提交失败需要可见，且不改 `onDidApply` 契约 |

### 21.4 迁移演练与四平台验证（2026-11-15）

**演练对象**：VideoHero 通用设置页（`VideoHeroSettingsView.swift:224-403`，约 180 行）。
**演练产物**：`Examples/Catalog/EDSSettingKitMigrationDrill.swift`（181 行，其中声明部分 50–140 约 91 行，其余是宿主假实现与注释）。

| 原页元素 | 原实现 | 演练实现 | 判定 |
|---|---|---|---|
| 开机自启 | `@State` + `AutoLaunchManager` + `onAppear`/`didBecomeActive` 回读 | `.toggle(computed 源)` + `refreshesOnActivate` | ✅ 声明化 |
| 显示语言 | `Picker(.segmented)` + `SHCAppLanguageManager` | `.choice(.segmented)` | ✅ 声明化 |
| 主题色 + 4 色块 | `Picker(.menu)` + 自绘色块 | `.choice(.menu)` + `accessory: .swatches` | ✅ 声明化（色块渲染见 §21.7） |
| 显示风格 | `Picker(.segmented)` | `.choice(.segmented)` | ✅ 声明化 |
| 打开诊断日志目录 | `EDSButton` + `NSWorkspace` | `.action` | ✅ 声明化 |
| 主题副作用顺序（先改 EDS 单例再落盘） | 手工保证 | `onWillChange` + 补偿 | ✅ 契约化 |

**结论**：VideoHero 通用页 **5/5 项可声明化**，声明约 91 行 vs 原页约 180 行。色块预览已在 P1 补齐（§21.7），该页现在没有缺口。宿主的"系统状态回读"和"先改主题再落盘"两个隐性约定，都被收敛成框架契约而不是页面代码。

**四平台**：

| 平台 | 方式 | 结果 |
|---|---|---|
| macOS | `swift build --disable-sandbox` | ✅ |
| iOS Simulator | `swift build --triple arm64-apple-ios17.0-simulator` | ✅ |
| Mac Catalyst | `swift build --triple arm64-apple-ios17.0-macabi` | ✅ |
| iPad | 与 iOS 同产物（TARGETED_DEVICE_FAMILY=2 需 xcodebuild） | 未单独验证 |

**环境限制**：本机 `xcodebuild` 触发 SwiftPM 的 `sandbox-exec`，被 DSH 文件沙箱拒绝（`sandbox_apply: Operation not permitted`），因此 `Scripts/validate-platform-builds.sh` 与 `Scripts/run-ui-tests.sh` 无法在此环境执行。已把 Gallery 挂进 Catalog 第五个 tab，并在 `EDSPlatformCatalogUITests` 增加 `testSettingKitGalleryPassesAccessibilityAudit`，留待本地/CI 跑。

### 21.5 第三刀（2026-11-15）：P1 条件显隐

| 文件 | 变更 |
|---|---|
| `Model/EDSSettingCondition.swift` | 新增：`EDSSettingCondition`（equals / contains / all / any / not）、四种效果、`EDSSettingVisibility` |
| `Model/EDSSettingDeclaration.swift` | `EDSSettingItem.visibility`；`EDSSettingDraftReading.isVisible/isEnabled` |
| `Model/EDSSettingValidation.swift` | D8a（未声明 key）/ D8b（跨 store）/ D8c（跨暂存边界，warning）；`EDSSettingDeclarationIssue.severity` |
| `Session/EDSSettingSession.swift` | `isVisible(itemID:)` / `isEnabled(itemID:)`；`currentValue` 增加默认值兜底 |
| `Renderer/EDSSettingPageView.swift` | 隐藏项不渲染、分隔线按可见项重算、`.disabled` 应用禁用效果 |
| `Examples/Catalog/EDSSettingKitGallery.swift` | 新增「条件显示」分节（显示 + 禁用两种效果） |
| `Tests/EDSSettingKitTests/EDSSettingVisibilityTests.swift` | 14 项：条件原语、四种效果、草稿优先、隐藏仍提交、校验器可见性、D8a/b/c |

**验证**：`swift build` 通过；`swift test` 46 项全绿（包内共 106 项）。

**实施中修的三个问题**：

| # | 问题 | 处置 |
|---|---|---|
| 1 | 条件求值只用草稿/已提交值，**从未写过的 key 返回 nil，导致条件永不成立** | `currentValue` 增加第三层兜底：声明里的默认值。由 `testDisabledEffectKeepsRowVisible` 抓到 |
| 2 | D8c 原本会对"引用即时项"也报警 | 收窄为"两边都是暂存且边界不同"才警告；引用即时项读已提交值本就是预期 |
| 3 | `validate()` 返回混有 warning，session 直接 `assert` 会误伤 | `EDSSettingDeclarationIssue` 增加 `severity`；session 只对 `.error` 断言，warning 打日志 |

### 21.6 第四刀（2026-11-15）：`.choice(.page)` 与选择页搜索

| 文件 | 变更 |
|---|---|
| `Model/EDSSettingText.swift` | `EDSChoiceStyle.page`；`EDSSettingOption.keywords`（`.key` 文案拿不到明文，靠它参与搜索） |
| `Model/EDSSettingDeclaration.swift` | `EDSSettingPage.requiresNavigationStack` |
| `Renderer/EDSSettingChoiceListPage.swift` | 新增：纯函数搜索 `EDSSettingOptionSearch.filter`、搜索框、选中态、空态 |
| `Renderer/EDSSettingControlView.swift` | `.page` 渲染成 `NavigationLink`（当前值 + chevron） |
| `Renderer/EDSSettingPageView.swift` | `navigation: .unavailable / .hostProvided`；缺失时 DEBUG 断言 + 顶部诊断行 |
| `Examples/Catalog/EDSSettingKitGallery.swift` | 外层 `NavigationStack` + 12 个音色的可搜索选择页 |
| `Tests/EDSSettingKitTests/EDSSettingChoicePageTests.swift` | 8 项：搜索（空查询 / 标题 / 关键词 / 无匹配 / `.key` 靠 keywords）、导航栈检测、暂存草稿写入 |

**验证**：`swift build`（macOS）与 iOS Simulator triple 通过；`swift test` 54 项全绿（包内共 114 项）。

**两个设计点的落实**：

1. **不需要"返回值"**：子页与父页读写同一个 source，`testPageSelectionWritesSameSourceInStagedBoundary` 钉死了"暂存模式下选中只写草稿、返回父页即可见、点应用才落库"。
2. **导航栈无法探测**：SwiftUI 没有公开 API，所以用显式声明 + 诊断；`requiresNavigationStack` 让"忘了声明"在打开页面时就暴露，而不是点了没反应。

### 21.7 第五刀（2026-11-15）：注册表与色块 accessory

| 文件 | 变更 |
|---|---|
| `Renderer/EDSSettingRowRegistry.swift` | 新增：页面级注册表，builder 拿到 `(item, session)`；last-wins；未注册返回 nil |
| `Renderer/EDSSettingControlView.swift` | `.custom` 走注册表；未注册时 Debug 红字诊断 / Release 隐藏 |
| `Renderer/EDSSettingRowView.swift` | `.swatches` 真正渲染（4 个语义圆点 + 无障碍标签） |
| `Renderer/EDSSettingPageView.swift` | 两个入口新增 `registry:` 参数 |
| `Examples/Catalog/EDSSettingKitGallery.swift` | 新增「自定义行」分节（授权按钮 + 状态徽标）与「当前配色」色块行 |
| `Tests/EDSSettingKitTests/EDSSettingRowRegistryTests.swift` | 4 项：空注册表 / 已注册 / 非 custom 不解析 / last-wins |

**验证**：`swift build`（macOS）与 iOS Simulator triple 通过；`swift test` 58 项全绿（包内共 118 项）。

**两个设计点**：

1. **注册表是页面级值类型**，不做全局单例——避免跨页面污染与测试互相干扰；重复注册 last-wins，方便宿主按条件覆盖。
2. **builder 拿到 session**：自定义行往往要读当前值或写回值（目录授权、颜色选择），只给 item 会逼宿主自己再传一次 store。

### 21.8 第六刀（2026-11-15）：Keychain 参考实现

参考 `MySwiftAppTools/Sources/MySwiftAppTools/KeychainTools.swift`，取其形状、改其短板。

**沿用**：`service + account` 寻址；删除时把 `errSecItemNotFound` 当成功；默认 `kSecAttrAccessibleAfterFirstUnlock`。

**刻意改掉**：

| 原实现 | 本实现 | 原因 |
|---|---|---|
| 返回 `Bool` / `String?` | `throws` + `EDSKeychainError(status:operation:)` | 必须区分"没有值"和"读失败"，否则冲突检测与回滚都会被掩盖 |
| 先 `delete` 再 `add` | 先 `SecItemUpdate`，仅 `errSecItemNotFound` 才 `SecItemAdd` | 避免"先删再存"造成的短暂缺失与写失败丢值 |
| `nonisolated(unsafe) static var defaultService` | 实例级 `Configuration` | 去掉全局可变状态，可多实例、可测试 |
| 无 access group / 数据保护 keychain | `accessGroup` + `kSecUseDataProtectionKeychain` | macOS / Catalyst 上避免旧登录钥匙串交互 |
| 只支持 `String` | 四种值类型前缀编码（`b:` / `i:` / `d:` / `s:`） | 与 `EDSSettingValue` 对齐，且能参与暂存提交 |
| 无错误码 | `OSStatus` + `SecCopyErrorMessageString` | 可定位 |

| 文件 | 变更 |
|---|---|
| `Store/EDSKeychainStore.swift` | 新增：`EDSKeychainStore`、`EDSKeychainError`、可替换的 `EDSKeychainBackend` |
| `Tests/EDSSettingKitTests/EDSKeychainStoreTests.swift` | 8 项：四种类型往返、缺失即 absent、移除、suite 不撞名、computed 拒绝、写失败传播、损坏值抛错、与 session 的暂存集成 |

**验证**：`swift build`（macOS）与 iOS Simulator triple 通过；`swift test` 66 项全绿（包内共 126 项）。

> 测试全部走假后端，不触碰真实钥匙串——未签名的测试 bundle 访问 Keychain 会弹窗或失败，不能进 CI。

**未做**：异步 store 变体。它需要 `apply` 的 async 表面（目前提交管线是同步 `throws`），属于一次接口级改动，留到下一块单独做。

### 21.9 第七刀（2026-11-15）：异步存储与离页行为

| 文件 | 变更 |
|---|---|
| `Store/EDSSettingStore.swift` | 新增 `EDSSettingAsyncStore`（`Sendable`，四个 async 方法） |
| `Session/EDSSettingSession.swift` | 存储改为可选双模式；新增 `init(page:asyncStore:)`、`apply`/`set`/`reload` 的 async 重载、`setOptimistically`、`flushPendingWrites`、`isApplying`、`discardAllDrafts` |
| `Renderer/EDSSettingControlView.swift` | 异步存储的绑定走乐观写入 |
| `Renderer/EDSSettingCommitBar.swift` | 异步 `apply` + 提交中禁用与进度 |
| `Renderer/EDSSettingPageView.swift` | 重试 / 回前台重读走 async；新增 `leaveBehavior: .discard / .keep` |
| `Tests/EDSSettingKitTests/EDSSettingAsyncSessionTests.swift` | 8 项：异步初始化、同步 API 拒绝、暂存提交、失败回滚、乐观写入与回滚、失败不广播 |
| `Tests/EDSSettingKitTests/EDSSettingLeaveBehaviorTests.swift` | 2 项：丢弃清空草稿与冲突、保留不动草稿 |

**验证**：`swift build`（macOS）与 iOS Simulator triple 通过；`swift test` 76 项全绿（包内共 136 项）。

**实施中的两个坑**：

1. **`any EDSSettingAsyncStore` 必须 `Sendable`**：Swift 6 把跨 `await` 传递非 Sendable 值判为 data race 风险。协议加 `Sendable` 后，测试用 `actor` 做假后端正合适。
2. **异步冲突检测曾走错路径**：`refreshConflicts` 内部同步读存储，在异步会话上会直接抛 `unsupported`。补了 `refreshConflictsAsync` / `refreshAllConflictsAsync`，异步 `reload` 与 `apply` 都改走它们。

### 21.10 第八刀（2026-11-15）：schemaVersion 与诊断面板

| 文件 | 变更 |
|---|---|
| `Model/EDSSettingMigration.swift` | 新增：`EDSSettingMigration`、`EDSSettingMigrationError`、库保留版本地址 |
| `Model/EDSSettingDeclaration.swift` | `EDSSettingPage.schemaVersion` / `migrations` |
| `Session/EDSSettingSession.swift` | 同步 / 异步两套迁移执行；`migrationFailure`；`diagnostics()` 快照 |
| `Session/EDSSettingDiagnostics.swift` | 新增：诊断快照数据类型 |
| `Renderer/EDSSettingDiagnosticsView.swift` | 新增：诊断面板视图 |
| `Store/EDSInMemoryStore.swift` | 新增读失败注入（测试读取失败态） |
| `Tests/…/EDSSettingMigrationTests.swift` | 6 项：基线不写元数据、单步升级、链式迁移、缺步骤、已最新、闭包失败 |
| `Tests/…/EDSSettingDiagnosticsTests.swift` | 4 项：全量行、脏标记、冲突与读失败、迁移失败与声明警告 |

**验证**：`swift build`（macOS）与 iOS Simulator triple 通过；`swift test` 86 项全绿（包内共 146 项）。

**一个被测试逼出来的设计修正**：最初"每次初始化都写一次版本号（含基线 1）"，结果把 `KeychainStore` 的存储条数从 0 变成 1，直接打挂了 Keychain 集成测试。改成**基线版本不写任何元数据**——只有真的需要迁移时才写。这个规则比"总是记录"更干净，也不会在宿主存储里留垃圾。

### 21.11 第九刀（2026-11-15）：整页搜索

| 文件 | 变更 |
|---|---|
| `Renderer/EDSSettingSearch.swift` | 新增：`EDSSettingSearch.hits` / `itemIDs`（标题 / 副标题 / item id，不区分大小写） |
| `Renderer/EDSSettingPageView.swift` | `searchEnabled`（默认 false）；搜索框；按命中过滤行、隐藏空分组；分隔线按过滤后重算 |
| `Examples/Catalog/EDSSettingKitGallery.swift` | 打开 `searchEnabled` 作演示 |
| `Tests/…/EDSSettingSearchTests.swift` | 5 项：空查询、标题/副标题、id、`.key` 不可按文案搜、itemIDs |

**验证**：`swift build`（macOS）与 iOS Simulator triple 通过；`swift test` 91 项全绿（包内共 151 项）。

**边界（刻意）**：`.key` 文案拿不到明文，所以**不可按文案搜索**；要可搜就给 `.string` 或让 item id 带可搜词。`.choice(.page)` 的选项搜索则走 `EDSSettingOption.keywords`（§21.6）。

**Catalog 的 Preview 编译预算**：Xcode Preview 的 JIT thunk 对单个表达式的类型检查时间比普通 `swift build` 严。Gallery 最初把整页声明写成一个大表达式，Preview 直接报 "unable to type-check this expression in reasonable time"。处置：按分节拆成 `demoGeneralSection()` 等小函数，音色列表从"元组数组 + map"改成逐个 `demoVoice(...)`；迁移演练同样拆分。**结论：声明本身不要求拆，但 Catalog 演示页要拆**，否则 Xcode 里看不了预览。

### 21.12 第十刀（2026-11-15）：macOS 快捷键与双列布局

| 文件 | 变更 |
|---|---|
| `Renderer/EDSSettingColumnLayout.swift` | 新增：按分节数量均分的纯函数 `split(count:columns:)` |
| `Renderer/EDSSettingPageView.swift` | `columns: .one / .two`；先算可见分节再排布；`.two` 仅 macOS，其它平台回落单列 |
| `Renderer/EDSSettingCommitBar.swift` | 页级提交条挂 `⌘⏎`（应用）/ `⌘⇧⏎`（还原） |
| `Tests/…/EDSSettingColumnLayoutTests.swift` | 7 项：空、单列、单节、均分、奇数偏左、三列余数、列数钳制 |

**验证**：`swift build`（macOS）与 iOS Simulator / Mac Catalyst triple 通过；`swift test` 98 项全绿（包内共 158 项）。

**四条决定**：

1. **还原用 `⌘⇧⏎` 而不是 `⌘Z`**：`⌘Z` 在文本框里是文本撤销，抢了会让用户莫名其妙。
2. **快捷键只挂在页级提交条**：多个分组提交条同时挂 `⌘⏎` 会互相抢；分组级仍靠点击。
3. **双列按分节数量均分，不做高度平衡**：高度测量会让布局在滚动中抖动，确定性的均分更好预测。
4. **`.two` 只 macOS 生效**：iPad 的多列属于导航分栏（宿主外壳）范畴，不在单页内容布局里做。

### 21.13 下一步

P1 全部完成。剩下的是发布准备：
1. README 增加 EDSSettingKit 章节（安装、最小用法、两种入口、宿主同步）。
2. 版本号 0.6.0、API 基线采集、`CHANGELOG` 定稿。
3. 无障碍审计实际执行（需本地 / CI）。
4. P2（按需）：模板库、`requiresRestart`、JSON 参考解码器、远程配置、CloudKit store。

---

## 附录 A：调研来源

| 项目 | 形态 | 链接 |
|---|---|---|
| Apple Settings.bundle | plist 声明，系统渲染 | 官方文档（Settings Application Schema）；[相关讨论](https://developer.apple.com/forums/thread/764519) |
| InAppSettingsKit | plist 声明，宿主内渲染 | https://github.com/futuretap/InAppSettingsKit |
| AndroidX Preference | XML 声明，自动持久化 + dependency | https://developer.android.com/develop/ui/views/components/settings |
| AutomaticSettings | Swift 值类型 + Sourcery，事务式提交 | https://github.com/krzysztofzablocki/AutomaticSettings |
| Aeastr/SettingsKit | SwiftUI 声明式，节点树 + 视图注册表 + 搜索 | https://github.com/Aeastr/SettingsKit ／ [架构](https://github.com/Aeastr/SettingsKit/blob/main/docs/Architecture.md) |
| Flutter settings_ui | 单入口 API，平台自适应外观 | https://pub.dev/packages/settings_ui |
| react-native-prefs-screen | 配置数组 + 控件类型枚举 | https://www.npmjs.com/package/react-native-prefs-screen |
| @mmomtchev/react-native-settings | 可插拔 getter/setter + 异步加载态 | https://www.npmjs.com/package/%40mmomtchev/react-native-settings |
| ratconfig | 宿主出策略、库出机制 + 诊断 | https://github.com/luccahuguet/ratconfig |
| JSON Forms | 受限 rule（scope + condition + effect） | https://jsonforms.io/docs/uischema/rules |
| Preferences (Sindre Sorhus) | macOS 设置窗口脚手架 | https://github.com/sindresorhus/Preferences |
| Defaults (Sindre Sorhus) | 类型安全、带默认值的属性包装器 | https://github.com/sindresorhus/Defaults |

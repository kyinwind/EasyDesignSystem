//
//  EDSTextEditor.swift
//  EasyDesignSystem
//
//  可缩放文本编辑器：提供字号策略、缩放控制器、通用编辑框与「格式」菜单命令。
//

import Foundation
import Observation
import SwiftUI

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

// MARK: - EDSFontScale

/// 字号策略：默认字号、上下限与步长。
///
/// 纯值类型，不依赖 UI，便于单测；`EDSFontZoomController` 与 `EDSTextEditor` 都基于它。
public struct EDSFontScale: Equatable, Sendable {
  public var defaultSize: CGFloat
  public var minimumSize: CGFloat
  public var maximumSize: CGFloat
  public var step: CGFloat

  public init(
    defaultSize: CGFloat = 13,
    minimumSize: CGFloat = 11,
    maximumSize: CGFloat = 40,
    step: CGFloat = 1
  ) {
    self.defaultSize = defaultSize
    self.minimumSize = minimumSize
    self.maximumSize = maximumSize
    self.step = step
  }

  /// 与 EDS `bodySize` 对齐的默认策略：13pt，11–40pt，步长 1pt。
  public static let body = EDSFontScale()

  /// 把字号收进有效区间；上下限倒挂时回落到默认字号。
  public func clamp(_ size: CGFloat) -> CGFloat {
    guard minimumSize <= maximumSize else { return defaultSize }
    return min(max(size, minimumSize), maximumSize)
  }

  public func increased(_ size: CGFloat) -> CGFloat {
    clamp(size + step)
  }

  public func decreased(_ size: CGFloat) -> CGFloat {
    clamp(size - step)
  }
}

// MARK: - 通知

extension Notification.Name {
  /// 菜单「放大」触发；由当前聚焦的编辑器响应。
  public static let edsTextEditorZoomIn = Notification.Name("EDS.textEditor.zoomIn")
  /// 菜单「缩小」触发。
  public static let edsTextEditorZoomOut = Notification.Name("EDS.textEditor.zoomOut")
  /// 菜单「实际大小」触发。
  public static let edsTextEditorZoomReset = Notification.Name("EDS.textEditor.zoomReset")
}

// MARK: - EDSFontZoomController

/// 字号缩放控制器：宿主可以把它接到自己的 `NSTextView` 上（保留自定义富文本属性），
/// 也可以交给 `EDSTextEditor` 使用。
@MainActor
@Observable
public final class EDSFontZoomController {
  public let scale: EDSFontScale
  public private(set) var fontSize: CGFloat

  /// 字号变化回调；宿主可借此持久化。
  @ObservationIgnored
  public var onChange: ((CGFloat) -> Void)?

  public init(scale: EDSFontScale = .body, fontSize: CGFloat? = nil) {
    self.scale = scale
    self.fontSize = scale.clamp(fontSize ?? scale.defaultSize)
  }

  public func increase() {
    setFontSize(scale.increased(fontSize))
  }

  public func decrease() {
    setFontSize(scale.decreased(fontSize))
  }

  public func reset() {
    setFontSize(scale.defaultSize)
  }

  /// 设置字号（自动 clamp）。同一字号重复设置不会触发回调。
  public func setFontSize(_ size: CGFloat) {
    let clamped = scale.clamp(size)
    guard clamped != fontSize else { return }
    fontSize = clamped
    applyToAttachedTextView()
    onChange?(clamped)
  }

  // MARK: macOS

  #if os(macOS)
  private weak var textView: NSTextView?
  private var eventMonitor: Any?
  private var notificationObservers: [NSObjectProtocol] = []

  /// 接到一个文本视图：安装 `⌘+` / `⌘-` / `⌘0` 监听，并应用当前字号。
  public func attach(to textView: NSTextView) {
    detach()
    self.textView = textView
    installEventMonitor()
    installNotificationObservers()
    applyFont(to: textView, size: fontSize)
  }

  /// 解除监听；编辑器销毁时必须调用。
  public func detach() {
    if let eventMonitor {
      NSEvent.removeMonitor(eventMonitor)
      self.eventMonitor = nil
    }
    notificationObservers.forEach(NotificationCenter.default.removeObserver)
    notificationObservers.removeAll()
    textView = nil
  }

  /// 只改 `.font` 属性，保留颜色、下划线、自定义标记等其它属性。
  public func applyFont(to textView: NSTextView, size: CGFloat) {
    let resolved = fontSize == size ? self.fontSize : scale.clamp(size)
    guard !textView.hasMarkedText() else { return } // 输入法组合中不重排，避免丢字
    let font = Self.resolvedFont(size: resolved, familyName: fontFamilyName)
    textView.font = font
    textView.typingAttributes[.font] = font

    guard let storage = textView.textStorage, storage.length > 0 else { return }
    let range = NSRange(location: 0, length: storage.length)
    let selection = textView.selectedRanges

    let undoManager = textView.undoManager
    undoManager?.disableUndoRegistration()
    storage.addAttribute(.font, value: font, range: range)
    undoManager?.enableUndoRegistration()

    textView.selectedRanges = selection
    textView.needsDisplay = true
  }

  /// 系统字体或指定字体族；字体族缺失时回落系统字体。
  public static func resolvedFont(size: CGFloat, familyName: String?) -> NSFont {
    if let familyName,
       let font = NSFont(name: familyName, size: size) {
      return font
    }
    return NSFont.systemFont(ofSize: size)
  }

  private func applyToAttachedTextView() {
    guard let textView else { return }
    applyFont(to: textView, size: fontSize)
  }

  private func installEventMonitor() {
    guard eventMonitor == nil else { return }
    eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      // NSEvent 非 Sendable：只把基本值带进主线程闭包，事件本身留在外面返回。
      let probe = EDSKeyProbe(
        characters: event.charactersIgnoringModifiers ?? "",
        modifiers: event.modifierFlags.rawValue,
        windowNumber: event.windowNumber
      )
      let consumed = MainActor.assumeIsolated { self?.consume(probe) ?? false }
      return consumed ? nil : event
    }
  }

  private func installNotificationObservers() {
    guard notificationObservers.isEmpty else { return }
    let center = NotificationCenter.default
    let names: [Notification.Name] = [
      .edsTextEditorZoomIn,
      .edsTextEditorZoomOut,
      .edsTextEditorZoomReset,
    ]
    for name in names {
      let action = EDSZoomAction(name: name)
      let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self, self.isFocused else { return }
          switch action {
          case .increase: self.increase()
          case .decrease: self.decrease()
          case .reset: self.reset()
          }
        }
      }
      notificationObservers.append(observer)
    }
  }

  /// 只有该文本视图是第一响应者时才消费按键，避免抢其它控件或输入法的键。
  private func consume(_ probe: EDSKeyProbe) -> Bool {
    guard let textView,
          let window = textView.window,
          window.windowNumber == probe.windowNumber,
          window.firstResponder === textView else {
      return false
    }

    let flags = NSEvent.ModifierFlags(rawValue: probe.modifiers)
    guard flags.contains(.command),
          !flags.contains(.control),
          !flags.contains(.option) else {
      return false
    }

    switch probe.characters {
    case "=", "+":
      increase()
      return true
    case "-", "_":
      decrease()
      return true
    case "0":
      reset()
      return true
    default:
      return false
    }
  }

  private var isFocused: Bool {
    guard let textView, let window = textView.window else { return false }
    return window.firstResponder === textView
  }

  /// 编辑器字体族；`nil` 表示系统字体。
  public var fontFamilyName: String?
  #endif
}

#if os(macOS)
/// 从 NSEvent 提取的可跨隔离域传递的按键信息。
private struct EDSKeyProbe {
  let characters: String
  let modifiers: UInt
  let windowNumber: Int
}

private enum EDSZoomAction: Sendable {
  case increase
  case decrease
  case reset

  init(name: Notification.Name) {
    switch name {
    case .edsTextEditorZoomIn: self = .increase
    case .edsTextEditorZoomOut: self = .decrease
    default: self = .reset
    }
  }
}
#endif

// MARK: - EDSTextEditorConfiguration

/// 编辑器外观与行为配置。
public struct EDSTextEditorConfiguration: Equatable, Sendable {
  public var isEditable: Bool
  public var showsFindBar: Bool
  public var textInsets: CGSize
  public var fontFamilyName: String?
  public var scale: EDSFontScale

  public init(
    isEditable: Bool = true,
    showsFindBar: Bool = true,
    textInsets: CGSize = CGSize(width: 8, height: 8),
    fontFamilyName: String? = nil,
    scale: EDSFontScale = .body
  ) {
    self.isEditable = isEditable
    self.showsFindBar = showsFindBar
    self.textInsets = textInsets
    self.fontFamilyName = fontFamilyName
    self.scale = scale
  }
}

// MARK: - EDSTextEditor

/// 通用多行文本编辑器：默认字号可配，macOS 支持 `⌘+` / `⌘-` / `⌘0`。
///
/// 宿主也可以只取 `EDSFontZoomController` 接到自己的文本视图上（例如需要保留
/// 自定义富文本属性的场景）。
public struct EDSTextEditor: View {
  @Binding private var text: String
  private let configuration: EDSTextEditorConfiguration
  private let fontSize: Binding<CGFloat>?
  private let onReady: ((EDSPlatformTextView) -> Void)?

  /// - Parameters:
  ///   - text: 文本绑定。
  ///   - configuration: 外观与行为配置。
  ///   - fontSize: 可选的字号绑定；传入后由宿主持久化，编辑器内部只负责 clamp。
  ///   - onReady: 文本视图创建后回调，便于宿主追加 delegate 或富文本属性。
  public init(
    text: Binding<String>,
    configuration: EDSTextEditorConfiguration = .init(),
    fontSize: Binding<CGFloat>? = nil,
    onReady: ((EDSPlatformTextView) -> Void)? = nil
  ) {
    _text = text
    self.configuration = configuration
    self.fontSize = fontSize
    self.onReady = onReady
  }

  public var body: some View {
    #if os(macOS)
    EDSTextEditorMac(
      text: $text,
      configuration: configuration,
      fontSize: fontSize,
      onReady: onReady
    )
    #elseif os(iOS)
    EDSTextEditorIOS(
      text: $text,
      configuration: configuration,
      fontSize: fontSize
    )
    #else
    EmptyView()
    #endif
  }
}

#if os(macOS)
/// 宿主可拿到的原生文本视图类型。
public typealias EDSPlatformTextView = NSTextView
#elseif os(iOS)
/// 宿主可拿到的原生文本视图类型。
public typealias EDSPlatformTextView = UITextView
#endif

// MARK: - macOS 实现

#if os(macOS)
private struct EDSTextEditorMac: NSViewRepresentable {
  @Binding var text: String
  let configuration: EDSTextEditorConfiguration
  let fontSize: Binding<CGFloat>?
  let onReady: ((NSTextView) -> Void)?

  func makeCoordinator() -> Coordinator {
    Coordinator(parent: self)
  }

  func makeNSView(context: Context) -> NSScrollView {
    let scrollView = NSTextView.scrollableTextView()
    guard let textView = scrollView.documentView as? NSTextView else { return scrollView }

    let controller = EDSFontZoomController(
      scale: configuration.scale,
      fontSize: fontSize?.wrappedValue
    )
    controller.fontFamilyName = configuration.fontFamilyName
    context.coordinator.controller = controller

    textView.delegate = context.coordinator
    textView.isRichText = false
    textView.allowsUndo = true
    textView.usesFindBar = configuration.showsFindBar
    textView.textContainerInset = configuration.textInsets
    textView.backgroundColor = .clear
    textView.textColor = .labelColor
    textView.string = text

    controller.attach(to: textView)
    controller.onChange = { [weak coordinator = context.coordinator] size in
      coordinator?.parent.fontSize?.wrappedValue = size
    }

    onReady?(textView)
    return scrollView
  }

  func updateNSView(_ scrollView: NSScrollView, context: Context) {
    guard let textView = scrollView.documentView as? NSTextView else { return }
    context.coordinator.parent = self
    textView.isEditable = configuration.isEditable

    if let fontSize {
      context.coordinator.controller?.setFontSize(fontSize.wrappedValue)
    }

    // 编辑期间以 NSTextView 为准，避免打断输入法组合输入。
    if !textView.hasMarkedText(),
       textView.string != text,
       textView.window?.firstResponder !== textView {
      textView.string = text
    }
  }

  static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
    coordinator.controller?.detach()
    (nsView.documentView as? NSTextView)?.delegate = nil
  }

  @MainActor
  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: EDSTextEditorMac
    var controller: EDSFontZoomController?

    init(parent: EDSTextEditorMac) {
      self.parent = parent
    }

    func textDidChange(_ notification: Notification) {
      guard let textView = notification.object as? NSTextView else { return }
      parent.text = textView.string
    }
  }
}
#endif

// MARK: - iOS 实现

#if os(iOS)
private struct EDSTextEditorIOS: UIViewRepresentable {
  @Binding var text: String
  let configuration: EDSTextEditorConfiguration
  let fontSize: Binding<CGFloat>?

  func makeUIView(context: Context) -> UITextView {
    let textView = UITextView()
    textView.delegate = context.coordinator
    textView.isEditable = configuration.isEditable
    textView.font = UIFont.systemFont(
      ofSize: configuration.scale.clamp(fontSize?.wrappedValue ?? configuration.scale.defaultSize)
    )
    textView.textContainerInset = configuration.textInsets
    textView.backgroundColor = .clear
    textView.text = text
    return textView
  }

  func updateUIView(_ textView: UITextView, context: Context) {
    context.coordinator.parent = self
    textView.isEditable = configuration.isEditable
    textView.font = UIFont.systemFont(
      ofSize: configuration.scale.clamp(fontSize?.wrappedValue ?? configuration.scale.defaultSize)
    )
    if textView.text != text, textView.markedTextRange == nil {
      textView.text = text
    }
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(parent: self)
  }

  @MainActor
  final class Coordinator: NSObject, UITextViewDelegate {
    var parent: EDSTextEditorIOS

    init(parent: EDSTextEditorIOS) {
      self.parent = parent
    }

    func textViewDidChange(_ textView: UITextView) {
      parent.text = textView.text
    }
  }
}
#endif

// MARK: - 菜单命令

/// 「格式」菜单：放大 / 缩小 / 实际大小。
///
/// 用法：在 App 场景的 `.commands { }` 里挂一次。动作通过通知转发，
/// 只对当前获得焦点的编辑器生效。仅 macOS 有菜单栏。
#if os(macOS)
public struct EDSFontZoomCommands: Commands {
  public init() {}

  public var body: some Commands {
    CommandMenu(edsZoomLocalized("EDSTextEditor.menu.format")) {
      Button(edsZoomLocalized("EDSTextEditor.zoom.in")) {
        NotificationCenter.default.post(name: .edsTextEditorZoomIn, object: nil)
      }
      .keyboardShortcut("+", modifiers: .command)

      Button(edsZoomLocalized("EDSTextEditor.zoom.out")) {
        NotificationCenter.default.post(name: .edsTextEditorZoomOut, object: nil)
      }
      .keyboardShortcut("-", modifiers: .command)

      Divider()

      Button(edsZoomLocalized("EDSTextEditor.zoom.reset")) {
        NotificationCenter.default.post(name: .edsTextEditorZoomReset, object: nil)
      }
      .keyboardShortcut("0", modifiers: .command)
    }
  }
}

private func edsZoomLocalized(_ key: String) -> String {
  Bundle.module.localizedString(forKey: key, value: nil, table: nil)
}
#endif

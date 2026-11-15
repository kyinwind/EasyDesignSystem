//
//  EDSSettingReloadModifier.swift
//  EDSSettingKit
//
//  回到前台时重读：三个存量宿主都用 onAppear + didBecomeActive 手动重读系统状态，
//  这里收敛成一个修饰器。
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

public struct EDSSettingReloadOnActivate: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { action() }
            }
            #if os(macOS)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                action()
            }
            #endif
    }
}

public extension View {
    /// 窗口 / App 回到前台时执行一次重读。用于系统状态类设置（开机自启、授权、扩展状态）。
    func edsSettingReloadOnActivate(_ action: @escaping () -> Void) -> some View {
        modifier(EDSSettingReloadOnActivate(action: action))
    }
}

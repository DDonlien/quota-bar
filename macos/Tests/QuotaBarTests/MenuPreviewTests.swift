import AppKit
import SwiftUI
import Testing
@testable import QuotaBar

@MainActor
@Test("深浅色面板可离屏布局，停用按钮有明确名称、足够的点击区域和原生菜单入口")
func dashboardActions() throws {
    let now = Date()
    let snapshot = ProviderSnapshot(kind: .codex, availability: .subscriptionExpired(plan: "Pro", expiredAt: nil),
                                    quotas: [], monthlyPrice: nil, fetchedAt: now)
    let state = DashboardState(snapshots: [snapshot], refreshState: .idle, lastUpdated: now)
    for scheme in [ColorScheme.light, .dark] {
        let view = ReadyStateView(state: state, isRefreshing: false, onHideKind: nil)
            .padding(.horizontal, 14)
            .frame(width: 340)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.colorScheme, scheme)
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        host.setFrameSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let button = try #require(StatusBarController.dashboardButtons(in: host).first)
        #expect(button.commandTitle == "停止刷新并隐藏 Codex")
        #expect(button.frame.height >= 20)
        #expect(button.frame.width >= 20)
    }
}

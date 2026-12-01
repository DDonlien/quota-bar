import AppKit
import Foundation
import SwiftUI
import Testing
@testable import QuotaBar

@Suite("StatusBarController")
struct StatusBarControllerTests {
    @Test("needsConfiguration 不绘制菜单栏占位 bar")
    @MainActor
    func needsConfigurationIsNotDrawable() {
        let snapshots = [
            ProviderSnapshot(
                kind: .antigravity,
                availability: .needsConfiguration(reason: "找不到 language_server"),
                quotas: [],
                monthlyPrice: nil,
                fetchedAt: Date()
            ),
            ProviderSnapshot(
                kind: .codex,
                availability: .available,
                quotas: [
                    QuotaWindow(title: "5 小时额度", remainingFraction: 0.8, refreshDescription: "4h")
                ],
                monthlyPrice: "¥136/月",
                fetchedAt: Date()
            ),
        ]

        let drawable = StatusBarController.drawableSnapshots(from: snapshots)
        #expect(drawable.map { $0.kind } == [ProviderKind.codex])
    }

    @Test("measureDashboardHeight 准确反映空状态与多 Provider 视图高度，避免首帧压扁裁切")
    @MainActor
    func measureDashboardHeightTracksContentGrowth() throws {
        let dir1 = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("quota-bar-menu-height-empty-\(UUID().uuidString)", isDirectory: true)
        let dir2 = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("quota-bar-menu-height-filled-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: dir1)
            try? FileManager.default.removeItem(at: dir2)
        }

        let emptyCoordinator = RefreshCoordinator(
            providers: [],
            sourceIndexStore: ProviderSourceIndexStore(directoryURL: dir1),
            snapshotCacheStore: ProviderSnapshotCacheStore(directoryURL: dir1)
        )
        let emptyHost = NSHostingView(rootView: MenuView(coordinator: emptyCoordinator))
        emptyHost.sizingOptions = [.minSize, .intrinsicContentSize]
        let emptyHeight = StatusBarController.measureDashboardHeight(for: emptyHost)
        #expect(emptyHeight >= 120)

        let cache = ProviderSnapshotCacheStore(directoryURL: dir2)
        cache.store(
            ProviderSnapshot(
                kind: .codex,
                subscriptionTier: "Pro",
                availability: .available,
                quotas: [
                    QuotaWindow(title: "", remainingFraction: 0.66, refreshDescription: "4d22h", periodSeconds: 7 * 86400)
                ],
                monthlyPrice: "¥1334/月",
                fetchedAt: Date()
            ),
            sourceKind: .configFile,
            sourceId: "codex-auth"
        )
        cache.store(
            ProviderSnapshot(
                kind: .antigravity,
                subscriptionTier: "Pro",
                availability: .available,
                quotas: [
                    QuotaWindow(title: "All Models", remainingFraction: 1.0, refreshDescription: "已重置", periodSeconds: 7 * 86400)
                ],
                monthlyPrice: "¥136/月",
                fetchedAt: Date()
            ),
            sourceKind: .rpc,
            sourceId: "antigravity-rpc"
        )

        let twoProviderCoordinator = RefreshCoordinator(
            providers: [],
            sourceIndexStore: ProviderSourceIndexStore(directoryURL: dir2),
            snapshotCacheStore: cache
        )
        let twoHost = NSHostingView(rootView: MenuView(coordinator: twoProviderCoordinator))
        twoHost.sizingOptions = [.minSize, .intrinsicContentSize]
        let twoHeight = StatusBarController.measureDashboardHeight(for: twoHost)
        // 至少有 1 条启用订阅（codex/antigravity）时，高度应完整覆盖头部汇总 + 订阅块，而不是被压到 1pt 或裁剪高度。
        #expect(twoHeight > emptyHeight, "多订阅内容高度 (\(twoHeight)) 应大于空状态高度 (\(emptyHeight))")
    }
}

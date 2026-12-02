import Foundation
import os
import SwiftUI
import Testing
@testable import QuotaBar

@Suite("额度维度查看与隐藏")
@MainActor
struct QuotaDimensionVisibilityTests {

    private func makeAntigravitySnapshot() -> ProviderSnapshot {
        ProviderSnapshot(
            kind: .antigravity,
            subscriptionTier: "Pro",
            availability: .available,
            quotas: [
                QuotaWindow(
                    title: "Gemini Models",
                    remainingFraction: 0.76,
                    refreshDescription: "5d23h",
                    periodSeconds: 7 * 86400,
                    subscriptionGroup: "Gemini Models"
                ),
                QuotaWindow(
                    title: "Gemini Models",
                    remainingFraction: 1.0,
                    refreshDescription: "4h59m",
                    periodSeconds: 5 * 3600,
                    subscriptionGroup: "Gemini Models"
                ),
                QuotaWindow(
                    title: "Claude and GPT models",
                    remainingFraction: 0.2,
                    refreshDescription: "重置时间未知",
                    periodSeconds: 7 * 86400,
                    subscriptionGroup: "Claude and GPT models"
                ),
                QuotaWindow(
                    title: "Claude and GPT models",
                    remainingFraction: 0.0,
                    refreshDescription: "重置时间未知",
                    periodSeconds: 5 * 3600,
                    subscriptionGroup: "Claude and GPT models"
                ),
            ],
            monthlyPrice: "¥145/月",
            fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }

    // MARK: - PreferencesStore 持久化

    @Test("隐藏与恢复额度维度可落盘往返，并保持向后兼容")
    func hiddenQuotaItemsRoundTripAndBackwardCompatibility() throws {
        let dir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("preferences.json")

        // 1. 旧版 JSON 缺少 hiddenQuotaItems 字段时应平滑解码为空字典
        let legacyJSON = """
        {
          "providerOverrides": [],
          "refreshIntervalSeconds": 300
        }
        """
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(legacyJSON.utf8).write(to: fileURL)

        let store = PreferencesStore(fileURL: fileURL)
        #expect(store.hiddenQuotaItemKeys(for: .antigravity).isEmpty)

        // 2. 隐藏两个维度，重复隐藏不产生重复项
        let key5h = "Claude and GPT models|18000"
        let key7d = "Claude and GPT models|604800"
        store.setQuotaItemHidden(true, key: key5h, for: .antigravity)
        store.setQuotaItemHidden(true, key: key5h, for: .antigravity)
        store.setQuotaItemHidden(true, key: key7d, for: .antigravity)
        #expect(store.isQuotaItemHidden(key5h, for: .antigravity))
        #expect(store.hiddenQuotaItemKeys(for: .antigravity) == [key5h, key7d])

        // 3. 重新从磁盘加载，验证持久化完整保留
        let reloaded = PreferencesStore(fileURL: fileURL)
        #expect(reloaded.hiddenQuotaItemKeys(for: .antigravity) == [key5h, key7d])
        #expect(reloaded.hiddenQuotaItemKeys(for: .codex).isEmpty)

        // 4. 单个恢复与一键恢复全部
        reloaded.setQuotaItemHidden(false, key: key5h, for: .antigravity)
        #expect(reloaded.hiddenQuotaItemKeys(for: .antigravity) == [key7d])

        reloaded.resetHiddenQuotaItems(for: .antigravity)
        #expect(reloaded.hiddenQuotaItemKeys(for: .antigravity).isEmpty)

        let reloadedAfterReset = PreferencesStore(fileURL: fileURL)
        #expect(reloadedAfterReset.hiddenQuotaItemKeys(for: .antigravity).isEmpty)
    }

    // MARK: - ProviderSnapshot 过滤与排序

    @Test("隐藏整组订阅维度后，订阅组列表、状态灯与主组最差额度切换至剩余可见组")
    func hidingEntireFirstGroupPromotesNextVisibleGroup() {
        let snapshot = makeAntigravitySnapshot()
        let hiddenGemini: Set<String> = [
            "Gemini Models|18000",
            "Gemini Models|604800",
        ]

        let visible = snapshot.visibleQuotas(excluding: hiddenGemini)
        #expect(visible.count == 2)
        #expect(visible.allSatisfy { $0.title == "Claude and GPT models" })

        let groups = snapshot.subscriptionGroups(customOrder: [], excluding: hiddenGemini)
        #expect(groups.count == 1)
        #expect(groups[0].groupKey == "Claude and GPT models")
        #expect(groups[0].items.map(\.stableKey) == [
            "Claude and GPT models|18000",
            "Claude and GPT models|604800",
        ])

        let worst = snapshot.primarySubscriptionGroupWorstQuota(itemOrder: [], excluding: hiddenGemini)
        #expect(worst?.stableKey == "Claude and GPT models|18000")
        #expect(worst?.remainingFraction == 0.0)
        #expect(snapshot.statusColor(itemOrder: [], excluding: hiddenGemini) == Color.red)
    }

    @Test("仅隐藏主组最短周期时，次短周期自动成为剩余唯一维度")
    func hidingShortestWindowLeavesWeeklyOnly() {
        let snapshot = makeAntigravitySnapshot()
        let hidden: Set<String> = ["Gemini Models|18000"]

        let pair = snapshot.primarySubscriptionGroupTopTwoQuotasByPeriod(itemOrder: [], excluding: hidden)
        #expect(pair?.shortest.stableKey == "Gemini Models|604800")
        #expect(pair?.shortest.remainingFraction == 0.76)
        #expect(pair?.secondShortest == nil)
    }

    @Test("隐藏全部维度后，visibleQuotas 为空且状态灯退化为灰色")
    func hidingAllQuotasReturnsEmptyAndNeutralColor() {
        let snapshot = makeAntigravitySnapshot()
        let allHidden = Set(snapshot.quotas.map(\.stableKey))

        #expect(snapshot.visibleQuotas(excluding: allHidden).isEmpty)
        #expect(snapshot.subscriptionGroups(customOrder: [], excluding: allHidden).isEmpty)
        #expect(snapshot.primarySubscriptionGroupWorstQuota(itemOrder: [], excluding: allHidden) == nil)
        #expect(snapshot.statusColor(itemOrder: [], excluding: allHidden) == Color(hex: "#8E8E93"))
    }

    @Test("displayOrderedQuotas 按订阅组顺序与周期升序排列，便于设置页与下拉面板对齐")
    func displayOrderedQuotasMatchesDropdownOrder() {
        let snapshot = makeAntigravitySnapshot()
        let ordered = snapshot.displayOrderedQuotas(
            subscriptionGroupOrder: ["Claude and GPT models", "Gemini Models"],
            quotaItemOrder: []
        )
        #expect(ordered.map(\.stableKey) == [
            "Claude and GPT models|18000",
            "Claude and GPT models|604800",
            "Gemini Models|18000",
            "Gemini Models|604800",
        ])
    }

    // MARK: - StatusBarController 联动

    @Test("菜单栏 drawableSnapshots 与 layeredFractions 遵循隐藏维度设置")
    func statusBarRespectsHiddenQuotaKeys() {
        let snapshot = makeAntigravitySnapshot()

        // 仅隐藏 5h 窗口：bar 退化为单层周额度（0.76, nil）
        let partialHidden: Set<String> = ["Gemini Models|18000"]
        let drawablePartial = StatusBarController.drawableSnapshots(
            from: [snapshot],
            hiddenQuotaKeys: { _ in partialHidden }
        )
        #expect(drawablePartial.count == 1)
        let (primary, secondary) = StatusBarController.layeredFractions(
            for: snapshot,
            hiddenQuotaKeys: partialHidden
        )
        #expect(primary == 0.76)
        #expect(secondary == nil)

        // 全部维度都隐藏时，不再在菜单栏绘制空白 bar
        let allHidden = Set(snapshot.quotas.map(\.stableKey))
        let drawableAllHidden = StatusBarController.drawableSnapshots(
            from: [snapshot],
            hiddenQuotaKeys: { _ in allHidden }
        )
        #expect(drawableAllHidden.isEmpty)
    }

    // MARK: - ProviderSnapshotCacheStore 变更通知

    @Test("ProviderSnapshotCacheStore 写入和移除快照时会发送 providerSnapshotCacheDidChange 通知")
    func snapshotCachePostsNotificationOnSave() {
        let dir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let notificationCount = OSAllocatedUnfairLock(initialState: 0)
        let observer = NotificationCenter.default.addObserver(
            forName: .providerSnapshotCacheDidChange,
            object: nil,
            queue: nil
        ) { _ in
            notificationCount.withLock { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        let store = ProviderSnapshotCacheStore(directoryURL: dir)
        store.store(makeAntigravitySnapshot(), sourceKind: .rpc, sourceId: "antigravity-rpc")
        #expect(notificationCount.withLock { $0 } == 1)

        store.remove(kind: .antigravity)
        #expect(notificationCount.withLock { $0 } == 2)
    }

    private static func makeTempDirectory() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("quota-bar-visibility-tests-\(UUID().uuidString)", isDirectory: true)
    }
}

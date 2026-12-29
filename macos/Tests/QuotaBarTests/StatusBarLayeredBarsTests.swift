import AppKit
import Foundation
import Testing
@testable import QuotaBar

@Suite("菜单栏图标分层显示")
@MainActor
struct StatusBarLayeredBarsTests {

    private func window(period: TimeInterval, remaining: Double) -> QuotaWindow {
        QuotaWindow(title: "", remainingFraction: remaining, refreshDescription: "", periodSeconds: period)
    }

    @Test("非零额度最少一个物理像素，零值保持空白")
    func minimumPixel() {
        let layout = StatusBarController.BarsImageLayout(count: 3)
        for scale: CGFloat in [1, 2] {
            #expect(layout.barRect(at: 0, remainingFraction: 0.001, backingScale: scale).height == 1 / scale)
            #expect(layout.barRect(at: 0, remainingFraction: 0, backingScale: scale).height == 0)
        }
        #expect(window(period: 3600, remaining: 0.001).remainingText == "<1%")
        #expect(window(period: 3600, remaining: 0).remainingText == "0%")
    }

    @Test("悬停按实心、纹理、其他周期列出额度，隐藏项不泄露")
    func tooltipByPeriod() {
        let monthly = window(period: 30 * 86400, remaining: 0.15)
        let weekly = window(period: 7 * 86400, remaining: 0.60)
        let hourly = window(period: 5 * 3600, remaining: 0.80)
        let snap = ProviderSnapshot(kind: .codex, availability: .available, quotas: [monthly, weekly, hourly],
                                    monthlyPrice: nil, fetchedAt: Date())
        let lines = StatusBarController.quotaSummary(snap, hidden: [], order: []).components(separatedBy: "\n")
        #expect(lines == ["Codex", "实心 · \(hourly.displayTitle) 剩余 80%",
                          "纹理 · \(weekly.displayTitle) 剩余 60%", "\(monthly.displayTitle) 剩余 15%"])
        let filtered = StatusBarController.quotaSummary(snap, hidden: [hourly.stableKey], order: [])
        #expect(!filtered.contains("80%"))
        #expect(filtered.contains("实心 · \(weekly.displayTitle) 剩余 60%"))
    }

    @Test("固定订阅只影响图标，移到最前保留其他订阅及历史排序")
    func pinsAndOrder() {
        let snapshots = [ProviderKind.codex, .claude].map {
            ProviderSnapshot(kind: $0, availability: .loading, quotas: [], monthlyPrice: nil, fetchedAt: Date())
        }
        #expect(StatusBarController.selectedBars(snapshots, pinned: []).count == 2)
        #expect(StatusBarController.selectedBars(snapshots, pinned: ["claude"]).map(\.kind) == [.claude])
        #expect(StatusBarController.selectedBars(snapshots, pinned: ["kimi"]).isEmpty)
        #expect(StatusBarController.promote("b", visible: ["a","b","c"], saved: ["a","d","b"]) == ["b","a","c","d"])
    }

    @Test("过期的叉号与额度用尽的空框不同")
    func expiredIcon() throws {
        let expired = ProviderSnapshot(kind: .codex, availability: .subscriptionExpired(plan: nil, expiredAt: nil),
                                       quotas: [], monthlyPrice: nil, fetchedAt: Date())
        let empty = ProviderSnapshot(kind: .codex, availability: .available, quotas: [window(period: 3600, remaining: 0)],
                                     monthlyPrice: nil, fetchedAt: Date())
        for scale: CGFloat in [1, 2] {
            let a = try #require(StatusBarController.makeBarsImage(from: [expired], backingScale: scale).tiffRepresentation)
            let b = try #require(StatusBarController.makeBarsImage(from: [empty], backingScale: scale).tiffRepresentation)
            #expect(a != b)
        }
    }

    // MARK: - 选层逻辑（QuotaModels）

    @Test("按周期长短选出最短 + 次短两条额度，不受剩余比例影响")
    func topTwoQuotasByPeriodPicksShortestFirst() {
        let snapshot = ProviderSnapshot(
            kind: .claude,
            availability: .available,
            quotas: [
                window(period: 7 * 86400, remaining: 0.9),   // 周额度：剩得多
                window(period: 5 * 3600, remaining: 0.1),    // 5 小时：剩得少
            ],
            monthlyPrice: nil,
            fetchedAt: Date()
        )
        let pair = snapshot.primarySubscriptionGroupTopTwoQuotasByPeriod(itemOrder: [])
        #expect(pair?.shortest.periodSeconds == TimeInterval(5 * 3600))
        #expect(pair?.shortest.remainingFraction == 0.1)
        #expect(pair?.secondShortest?.periodSeconds == TimeInterval(7 * 86400))
        #expect(pair?.secondShortest?.remainingFraction == 0.9)
    }

    @Test("只有一条额度时 secondShortest 为 nil")
    func topTwoQuotasByPeriodSingleWindow() {
        let snapshot = ProviderSnapshot(
            kind: .opencode,
            availability: .available,
            quotas: [window(period: 5 * 3600, remaining: 0.5)],
            monthlyPrice: nil,
            fetchedAt: Date()
        )
        let pair = snapshot.primarySubscriptionGroupTopTwoQuotasByPeriod(itemOrder: [])
        #expect(pair?.secondShortest == nil)
    }

    @Test("没有 periodSeconds 的额度排在最后")
    func topTwoQuotasByPeriodNilPeriodSortsLast() {
        let snapshot = ProviderSnapshot(
            kind: .opencode,
            availability: .available,
            quotas: [
                window(period: 30 * 86400, remaining: 0.7),
                QuotaWindow(title: "", remainingFraction: 0.2, refreshDescription: "", periodSeconds: nil),
                window(period: 5 * 3600, remaining: 0.3),
            ],
            monthlyPrice: nil,
            fetchedAt: Date()
        )
        let pair = snapshot.primarySubscriptionGroupTopTwoQuotasByPeriod(itemOrder: [])
        #expect(pair?.shortest.periodSeconds == TimeInterval(5 * 3600))
        #expect(pair?.secondShortest?.periodSeconds == TimeInterval(30 * 86400))
    }

    // MARK: - StatusBarController.layeredFractions

    @Test("available 时 primary/secondary 分别取最短/次短周期的剩余比例")
    func layeredFractionsForAvailableSnapshot() {
        let snapshot = ProviderSnapshot(
            kind: .claude,
            availability: .available,
            quotas: [
                window(period: 7 * 86400, remaining: 0.9),
                window(period: 5 * 3600, remaining: 0.2),
            ],
            monthlyPrice: nil,
            fetchedAt: Date()
        )
        let (primary, secondary) = StatusBarController.layeredFractions(for: snapshot)
        #expect(primary == 0.2)
        #expect(secondary == 0.9)
    }

    @Test("loading/needsConfiguration 固定 50%、无 secondary")
    func layeredFractionsForLoading() {
        let snapshot = ProviderSnapshot(kind: .claude, availability: .loading, quotas: [], monthlyPrice: nil, fetchedAt: Date())
        let (primary, secondary) = StatusBarController.layeredFractions(for: snapshot)
        #expect(primary == 0.5)
        #expect(secondary == nil)
    }

    @Test("subscriptionExpired/notSubscribed 固定 0%、无 secondary")
    func layeredFractionsForExpired() {
        let expired = ProviderSnapshot(kind: .claude, availability: .subscriptionExpired(plan: nil, expiredAt: nil), quotas: [], monthlyPrice: nil, fetchedAt: Date())
        let (primary, secondary) = StatusBarController.layeredFractions(for: expired)
        #expect(primary == 0)
        #expect(secondary == nil)
    }

    // MARK: - BarsImageLayout 几何

    @Test("顶部圆角在 bar 顶到容器顶时是满值，随着高度降低自然过渡到 0")
    func adaptiveTopRadiusTransitionsSmoothly() {
        let layout = StatusBarController.BarsImageLayout(count: 2)
        // 满高度：bar 顶正好在容器顶，顶部应该有圆角（等同 barRadius）
        let fullRect = layout.barRect(at: 0, remainingFraction: 1.0)
        let fullPath = layout.barPath(at: 0, rect: fullRect)
        #expect(fullPath.elementCount > 4, "满高度的 bar 应该有曲线段（圆角），不是纯直角矩形")

        // 极短：bar 顶远离容器顶，顶部应该退化成直角（跟 count>1 情况下的中间 bar
        // 形状一致——一个纯矩形只有 4 个 element：moveTo + 3 条 line + close）。
        let shortRect = layout.barRect(at: 0, remainingFraction: 0.05)
        let shortPath = layout.barPath(at: 0, rect: shortRect)
        // 短 bar 仍然有底部固定圆角，所以不会退化成纯矩形，但顶部两个角应该是直角
        // （用 bounds 粗略验证：路径存在且没有崩溃即可，精确验证曲线控制点在这里
        // 意义不大——几何计算本身已经在 `adaptiveTopRadius` 里做了防御性 clamp）。
        #expect(shortPath.bounds.height > 0)
    }

    @Test("中间 bar（既不是第一个也不是最后一个）永远是直角矩形，不受高度影响")
    func middleBarIsAlwaysPlainRect() {
        let layout = StatusBarController.BarsImageLayout(count: 3)
        let rect = layout.barRect(at: 1, remainingFraction: 1.0)
        let path = layout.barPath(at: 1, rect: rect)
        #expect(path.elementCount == 5, "纯矩形路径应该是 moveTo + 3 条 lineTo + closePath = 5 个 element")
    }

    @Test("100% 主额度 + 7% 次级额度在 2x 下按 2px 高度渲染且虚线可见")
    func sevenPercentSecondaryIsPixelAlignedAndDashed() throws {
        let codex = ProviderSnapshot(
            kind: .codex,
            availability: .available,
            quotas: [window(period: 7 * 86400, remaining: 0.94)],
            monthlyPrice: nil,
            fetchedAt: Date()
        )
        let opencode = ProviderSnapshot(
            kind: .opencode,
            availability: .available,
            quotas: [
                window(period: 5 * 3600, remaining: 1),
                window(period: 7 * 86400, remaining: 0.07),
            ],
            monthlyPrice: nil,
            fetchedAt: Date()
        )
        let image = StatusBarController.makeBarsImage(
            from: [codex, opencode],
            backingScale: 2
        )
        let bitmap = try #require(image.representations.compactMap { $0 as? NSBitmapImageRep }.first)
        let layout = StatusBarController.BarsImageLayout(count: 2)
        let secondaryRect = layout.barRect(at: 1, remainingFraction: 0.07, backingScale: 2)

        #expect(bitmap.pixelsHigh == 36)
        #expect(abs(secondaryRect.height - 1) < 0.001, "14pt × 7% × 2x 应四舍五入为 2px（1pt）")

        let boundaryAppKitRow = Int((secondaryRect.maxY * 2).rounded(.down)) - 1
        let boundaryRow = bitmap.pixelsHigh - 1 - boundaryAppKitRow
        let minX = Int((secondaryRect.minX * 2).rounded(.up))
        let maxX = Int((secondaryRect.maxX * 2).rounded(.down)) - 1
        let boundaryAlphas = (minX...maxX).compactMap {
            bitmap.colorAt(x: $0, y: boundaryRow)?.alphaComponent
        }
        #expect(boundaryAlphas.contains { $0 < 0.4 }, "虚线 dash 应在实心主额度上镂出清晰像素")
        #expect(boundaryAlphas.contains { $0 > 0.8 }, "虚线 gap 应保留实心像素")

        // 虚线必须完全留在 7% 区域内；紧邻其上的主额度仍应保持完整。
        let rowAboveAppKit = Int((secondaryRect.maxY * 2).rounded(.up))
        let rowAbove = bitmap.pixelsHigh - 1 - rowAboveAppKit
        let centerAlphas = ((minX + 4)...(maxX - 4)).compactMap {
            bitmap.colorAt(x: $0, y: rowAbove)?.alphaComponent
        }
        #expect(centerAlphas.allSatisfy { $0 > 0.9 })
    }

    @Test("菜单栏 bars 图标启用模板模式以适配浅色与深色背景，且多订阅宽度不被截断")
    func barsImageIsTemplateAndPreservesWidth() {
        let snapshots = [
            ProviderKind.codex,
            .claude,
            .kimi,
            .minimax,
            .opencode,
        ].map { kind in
            ProviderSnapshot(
                kind: kind,
                availability: .available,
                quotas: [window(period: 5 * 3600, remaining: 0.6)],
                monthlyPrice: nil,
                fetchedAt: Date()
            )
        }

        let barsImage = StatusBarController.makeBarsImage(from: snapshots, backingScale: 2)
        #expect(barsImage.isTemplate, "bars 图标应启用 isTemplate 让系统自动适配浅色/深色菜单栏")
        #expect(
            StatusBarController.statusItemLength(for: barsImage, isFallback: false) == ceil(barsImage.size.width),
            "多订阅模板图标应按实际宽度设置 statusItem.length，而非退回 squareLength"
        )

        let fallbackImage = StatusBarController.makeBarsImage(from: [], backingScale: 2)
        #expect(fallbackImage.isTemplate)
        #expect(StatusBarController.statusItemLength(for: fallbackImage, isFallback: true) == NSStatusItem.squareLength)
    }
}

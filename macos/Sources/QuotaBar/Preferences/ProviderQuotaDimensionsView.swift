import SwiftUI

/// 「模型」页每个 provider 行展开后的「检测到的额度维度」区：
/// 展示该 provider 最近一次缓存快照中检测到的所有额度维度、剩余比例与重置信息，
/// 并提供逐项开关让用户隐藏不想在下拉面板中查看的维度。
///
/// 数据来自本地持久化缓存（`ProviderSnapshotCacheStore` + `PreferencesStore`），
/// 展开或切换显隐不会触发额外网络请求；后台刷新写回新快照时通过
/// `.providerSnapshotCacheDidChange` 自动同步。
struct ProviderQuotaDimensionsList: View {
    let kind: ProviderKind

    @State private var store = PreferencesStore.shared
    @State private var snapshot: ProviderSnapshot?

    private var hiddenKeys: Set<String> {
        store.hiddenQuotaItemKeys(for: kind)
    }

    private var orderedQuotas: [QuotaWindow] {
        guard let snapshot, snapshot.availability == .available else { return [] }
        return snapshot.displayOrderedQuotas(
            subscriptionGroupOrder: store.subscriptionGroupOrder(for: kind),
            quotaItemOrder: store.quotaItemOrder(for: kind)
        )
    }

    private var detectedHiddenCount: Int {
        orderedQuotas.filter { hiddenKeys.contains($0.stableKey) }.count
    }

    private var headerTitle: String {
        if detectedHiddenCount > 0 {
            return "检测到的额度维度（已隐藏 \(detectedHiddenCount)/\(orderedQuotas.count)）"
        }
        return "检测到的额度维度"
    }

    private var emptyStateMessage: String {
        if let snapshot {
            switch snapshot.availability {
            case .subscriptionExpired:
                return "当前订阅已过期，暂无可用额度维度。"
            case .notSubscribed:
                return "当前账号未订阅，暂无可用额度维度。"
            default:
                break
            }
        }
        if !store.isEnabled(kind: kind) {
            return "启用该 Provider 并完成刷新后，可在此查看并隐藏额度维度。"
        }
        return "暂未检测到可用额度维度（完成一次刷新后显示）。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(headerTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if !hiddenKeys.isEmpty {
                    Button("恢复全部显示") {
                        store.resetHiddenQuotaItems(for: kind)
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.accentColor)
                } else if !orderedQuotas.isEmpty {
                    Text("下拉显示")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 9)
            .padding(.bottom, 4)

            if orderedQuotas.isEmpty {
                Text(emptyStateMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                    .padding(.bottom, 9)
            } else {
                ForEach(Array(orderedQuotas.enumerated()), id: \.element.id) { index, quota in
                    if index > 0 { SettingsDivider() }
                    let isHidden = hiddenKeys.contains(quota.stableKey)
                    ProviderQuotaDimensionRow(
                        quota: quota,
                        isHidden: isHidden,
                        onToggleVisibility: { isVisible in
                            store.setQuotaItemHidden(!isVisible, key: quota.stableKey, for: kind)
                        }
                    )
                }
            }
        }
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .providerSnapshotCacheDidChange)) { _ in
            reload()
        }
    }

    private func reload() {
        snapshot = ProviderSnapshotCacheStore.shared.snapshot(for: kind)
    }
}

private struct ProviderQuotaDimensionRow: View {
    let quota: QuotaWindow
    let isHidden: Bool
    let onToggleVisibility: (Bool) -> Void

    private var remainingPercentText: String {
        "\(Int((quota.remainingFraction * 100).rounded()))%"
    }

    private var statusColor: Color {
        if isHidden {
            return Color.secondary.opacity(0.35)
        }
        if quota.remainingFraction == 0 {
            return .red
        } else if quota.remainingFraction <= 0.3 {
            return .orange
        } else {
            return .green
        }
    }

    var body: some View {
        if let resetsAt = quota.resetsAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                rowView(resetText: Self.resetSubtitle(resetsAt: resetsAt, fallback: quota.refreshDescription, now: context.date))
            }
        } else {
            rowView(resetText: Self.resetSubtitle(resetsAt: nil, fallback: quota.refreshDescription, now: Date()))
        }
    }

    private func rowView(resetText: String?) -> some View {
        SettingsRow(
            label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                    Text(quota.displayTitle)
                        .font(.system(size: 12))
                        .foregroundStyle(isHidden ? .secondary : .primary)
                }
            },
            subtitle: subtitleText(resetText: resetText),
            subtitleLeading: 14,
            horizontalPadding: 16,
            verticalPadding: 7,
            trailing: {
                HStack(spacing: 10) {
                    Text(remainingPercentText)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(isHidden ? .tertiary : .secondary)

                    Toggle("", isOn: Binding(
                        get: { !isHidden },
                        set: { onToggleVisibility($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help(isHidden ? "在下拉面板中显示此额度维度" : "在下拉面板中隐藏此额度维度")
                }
            }
        )
    }

    private func subtitleText(resetText: String?) -> String? {
        var parts: [String] = []
        if let resetText, !resetText.isEmpty {
            parts.append(resetText)
        }
        if isHidden {
            parts.append("已在下拉面板隐藏")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func resetSubtitle(resetsAt: Date?, fallback: String, now: Date) -> String? {
        if let resetsAt {
            let countdown = QuotaResetText.description(for: resetsAt, relativeTo: now)
            return countdown == "已重置" ? countdown : "重置 \(countdown)"
        }
        let trimmed = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

#Preview("Provider Quota Dimensions") {
    ProviderQuotaDimensionsList(kind: .antigravity)
        .frame(width: 500)
        .background(Color.primary.opacity(0.03))
        .padding()
}

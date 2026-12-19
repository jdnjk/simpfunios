//
//  InstanceRow.swift
//  simpfun
//

import SwiftUI
import UIKit

struct InstanceRow: View {
    let instance: Instance

    @Environment(AppModel.self) private var model
    @State private var statsSession = TerminalSession(requestsLogs: false)
    @State private var copiedUUID: String?
    @State private var copyFeedbackTrigger = 0
    @State private var copyTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(instance.displayName)
                    .font(.headline)
                    .lineLimit(1)

                Spacer(minLength: 12)

                Text(verbatim: "ID \(instance.id)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack(spacing: 16) {
                Label {
                    Text(verbatim: "\(instance.cpu) 核")
                } icon: {
                    Image(systemName: "cpu")
                }

                Label {
                    Text(verbatim: "\(instance.ram) GB")
                } icon: {
                    Image(systemName: "memorychip")
                }

                Label {
                    Text(verbatim: "\(instance.disk) GB")
                } icon: {
                    Image(systemName: "internaldrive")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)

            if let uuid = instance.uuid, !uuid.isEmpty {
                Divider()
                uuidRow(uuid)
            }

            if let stats = liveStats {
                Divider()
                liveStatsView(stats)
            }
        }
        .padding(.vertical, 4)
        .task {
            await statsSession.connectToInstanceStats(serverID: instance.id, model: model)
        }
        .onDisappear {
            statsSession.disconnect()
            copyTask?.cancel()
        }
        .sensoryFeedback(.success, trigger: copyFeedbackTrigger)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAction(named: "复制 UUID") {
            copyUUID()
        }
    }

    // MARK: - UUID

    private func uuidRow(_ uuid: String) -> some View {
        let isCopied = copiedUUID == uuid

        return Button {
            copyUUID()
        } label: {
            HStack(spacing: 6) {
                Text("UUID")
                    .foregroundStyle(.secondary)

                Text(isCopied ? "已复制" : uuid)
                    .monospaced()
                    .foregroundStyle(isCopied ? Color.green : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 0)

                Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.footnote)
                    .foregroundStyle(isCopied ? Color.green : Color.accentColor)
            }
            .font(.caption)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(isCopied ? "UUID 已复制" : "UUID \(uuid)")
        .accessibilityHint(isCopied ? "" : "点按复制到剪贴板")
    }

    private func copyUUID() {
        guard let uuid = instance.uuid, !uuid.isEmpty else { return }

        UIPasteboard.general.string = uuid
        copiedUUID = uuid
        copyFeedbackTrigger += 1

        copyTask?.cancel()
        copyTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            if copiedUUID == uuid {
                copiedUUID = nil
            }
        }
    }

    // MARK: - Live stats

    /// 实例离线时隐藏动态数据，避免展示全 0 的统计。
    private var liveStats: TerminalStats? {
        guard let stats = statsSession.stats else { return nil }
        switch stats.state.lowercased() {
        case "offline", "stopped", "suspended":
            return nil
        default:
            return stats
        }
    }

    private func liveStatsView(_ stats: TerminalStats) -> some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(minimum: 0), spacing: 8, alignment: .leading),
                GridItem(.flexible(minimum: 0), spacing: 8, alignment: .leading)
            ],
            alignment: .leading,
            spacing: 6
        ) {
            metric("cpu", "CPU", cpuText(stats.cpuAbsolute))
            metric("memorychip", "内存", memoryText(stats))
            metric("arrow.up.arrow.down", "网速", networkText)
            metric("clock", "运行", uptimeText(stats.uptime))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metric(_ systemImage: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)

            Text(title)
                .foregroundStyle(.secondary)

            Text(value)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cpuText(_ cpu: Double) -> String {
        String(format: "%.0f%%", cpu)
    }

    private func memoryText(_ stats: TerminalStats) -> String {
        let limit = stats.memoryLimitBytes > 0
            ? bytesText(stats.memoryLimitBytes)
            : "\(instance.ram) GB"
        return "\(bytesText(stats.memoryBytes)) / \(limit)"
    }

    /// 相邻两条 stats 消息的累计字节数之差。
    private var networkText: String {
        guard let rx = statsSession.networkRxDelta,
              let tx = statsSession.networkTxDelta else {
            return "—"
        }
        return "↑\(bytesText(tx))/s ↓\(bytesText(rx))/s"
    }

    private func bytesText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func uptimeText(_ seconds: Double) -> String {
        let total = Int(seconds)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60

        if days > 0 {
            return "\(days) 天 \(hours) 小时"
        }
        if hours > 0 {
            return "\(hours) 小时 \(minutes) 分钟"
        }
        return "\(minutes) 分钟"
    }

    private var accessibilityText: String {
        var parts = [
            instance.displayName,
            "ID \(instance.id)",
            "配置 \(instance.cpu) 核",
            "内存 \(instance.ram) GB",
            "储存 \(instance.disk) GB"
        ]
        if let uuid = instance.uuid, !uuid.isEmpty {
            parts.append("UUID \(uuid)")
        }
        if let stats = liveStats {
            parts.append("CPU \(cpuText(stats.cpuAbsolute))")
            parts.append("内存使用 \(memoryText(stats))")
            parts.append("网速 \(networkText)")
            parts.append("运行时间 \(uptimeText(stats.uptime))")
        }
        return parts.joined(separator: "，")
    }
}

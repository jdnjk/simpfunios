//
//  BackupRollbackView.swift
//  simpfun
//

import SwiftUI

/// 回档管理：展示可用回档时间段并提交回档请求。
struct BackupRollbackView: View {
    let serverID: Int
    let isServerOffline: Bool
    var onRefreshStatus: () async -> Void = {}
    var onCompleted: () async -> Void = {}

    @Environment(AppModel.self) private var model

    @State private var times: [RollbackTimeSlot] = []
    @State private var rollbackMessage: String?
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?
    @State private var pendingSlot: RollbackTimeSlot?
    @State private var isSubmitting = false
    @State private var alert: RollbackAlert?

    private struct RollbackAlert: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    var body: some View {
        List {
            if let rollbackMessage {
                Section {
                    Label(rollbackMessage, systemImage: "info.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            if !isServerOffline {
                Section {
                    Label(
                        "当前实例未处于离线（offline）状态，暂时无法执行回档。请先返回实例概览页关闭服务器。",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.footnote)
                    .foregroundStyle(.orange)
                }
            }

            Section {
                if isLoading && times.isEmpty {
                    loadingRow("正在获取可用回档时间…")
                } else if let errorMessage, times.isEmpty {
                    errorRow(errorMessage) {
                        Task { await load(force: true) }
                    }
                } else if times.isEmpty && hasLoaded {
                    Text("暂无可用回档时间段")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(times) { slot in
                        Button {
                            select(slot)
                        } label: {
                            HStack(spacing: 8) {
                                Text(slot.displayText)
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.primary)

                                Spacer(minLength: 8)

                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSubmitting || !isServerOffline)
                        .opacity(isServerOffline ? 1 : 0.45)
                    }
                }
            } header: {
                Text("可用回档时间")
            } footer: {
                Text("执行回档要求实例处于离线（offline）状态，回档后该时间点之后的数据可能会丢失。")
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if isSubmitting {
                ProgressView("正在提交回档…")
                    .padding(18)
                    .background(
                        .regularMaterial,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
            }
        }
        .refreshable {
            await onRefreshStatus()
            await load(force: true)
        }
        .task {
            await load()
        }
        .alert(
            alert?.title ?? "",
            isPresented: Binding(
                get: { alert != nil },
                set: { isPresented in
                    if !isPresented { alert = nil }
                }
            ),
            presenting: alert
        ) { _ in
            Button("好", role: .cancel) {}
        } message: { item in
            Text(item.message)
        }
        .confirmationDialog(
            "确认回档？",
            isPresented: Binding(
                get: { pendingSlot != nil },
                set: { isPresented in
                    if !isPresented { pendingSlot = nil }
                }
            ),
            titleVisibility: .visible,
            presenting: pendingSlot
        ) { slot in
            Button("确认回档", role: .destructive) {
                Task { await execute(slot) }
            }
            Button("取消", role: .cancel) {}
        } message: { slot in
            Text("将把实例回档到 \(slot.displayText)。\n执行回档可能丢失该时间点之后的数据，且要求实例处于离线（offline）状态。")
        }
    }

    private func loadingRow(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text)
                .foregroundStyle(.secondary)
        }
    }

    private func errorRow(_ message: String, retry: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button("重试", action: retry)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private func load(force: Bool = false) async {
        guard (force || !hasLoaded) && !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let result = try await model.loadRollbackTimes(serverID: serverID)
            times = result.times.map(RollbackTimeSlot.init(raw:))
            let trimmed = result.msg?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            rollbackMessage = trimmed.isEmpty ? nil : trimmed
            errorMessage = nil
            hasLoaded = true
        } catch let error as APIError {
            errorMessage = error.message
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func select(_ slot: RollbackTimeSlot) {
        guard !isSubmitting else { return }
        guard isServerOffline else {
            alert = RollbackAlert(
                title: "无法回档",
                message: "执行回档前服务器必须处于离线（offline）状态，请先关闭服务器。"
            )
            return
        }
        pendingSlot = slot
    }

    private func execute(_ slot: RollbackTimeSlot) async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let latest = try await model.loadInstanceDetail(serverID: serverID)
            guard latest.status.lowercased() == "offline" else {
                alert = RollbackAlert(
                    title: "无法回档",
                    message: "请先关闭服务器，待状态变为离线（offline）后再执行回档。"
                )
                return
            }

            try await model.executeRollback(serverID: serverID, rollbackTime: slot.raw)
            await onCompleted()
            alert = RollbackAlert(
                title: "回档请求已提交",
                message: "已将实例回档至 \(slot.displayText)，请稍后留意实例状态。"
            )
        } catch let error as APIError {
            alert = RollbackAlert(title: "回档失败", message: error.message)
        } catch {
            alert = RollbackAlert(title: "回档失败", message: error.localizedDescription)
        }
    }
}

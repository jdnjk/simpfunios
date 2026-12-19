//
//  ReinstallFlow.swift
//  simpfun
//

import SwiftUI

/// 重装流程：复用创建实例的镜像选择步骤，跳过规格选择，最后确认重装选项。
struct ReinstallFlow: View {
    let serverID: Int
    let availablePoints: Int
    let isServerOffline: Bool
    var onFinished: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var path: [CreateInstanceStep] = []

    var body: some View {
        if isServerOffline {
            flowContent
        } else {
            serverMustStopView
        }
    }

    private var flowContent: some View {
        NavigationStack(path: $path) {
            MirrorSelectionView(path: $path)
                .navigationTitle("重装实例")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            dismiss()
                        }
                    }
                }
                .navigationDestination(for: CreateInstanceStep.self) { step in
                    destination(for: step)
                }
        }
    }

    private var serverMustStopView: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("请先关闭服务器", systemImage: "power.circle")
            } description: {
                Text("重装前服务器必须处于离线（offline）状态。请返回实例概览页，关闭服务器并等待状态变为离线后再进行重装。")
            } actions: {
                Button("关闭") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .navigationTitle("重装实例")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func destination(for step: CreateInstanceStep) -> some View {
        switch step {
        case .game(let mirror):
            GameSelectionView(mirror: mirror)
        case .kind(let mirror, let game):
            KindSelectionView(mirror: mirror, game: game)
        case .version(let mirror, let kind):
            VersionSelectionView(mirror: mirror, kind: kind, nextStep: .reinstall)
        case .reinstallOptions(let mirror, let kind, let version):
            ReinstallOptionsView(
                serverID: serverID,
                mirror: mirror,
                kind: kind,
                version: version,
                availablePoints: availablePoints,
                onFinished: {
                    dismiss()
                    self.onFinished()
                }
            )
        case .spec, .confirmation:
            EmptyView()
        }
    }
}

private struct ReinstallOptionsView: View {
    let serverID: Int
    let mirror: MirrorType
    let kind: GameKind
    let version: GameVersion
    let availablePoints: Int
    let onFinished: () -> Void

    @Environment(AppModel.self) private var model

    @State private var diffUpdate = false
    @State private var backupData = true
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var isShowingConfirm = false

    var body: some View {
        List {
            Section("镜像") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(version.name)
                        .font(.headline)

                    Text(verbatim: "\(mirror.title) · \(kind.name)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)

                if let description = version.description?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !description.isEmpty {
                    Text(MarkdownText.attributed(description, limit: 300))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .tint(Color.accentColor)
                }
            }

            Section {
                Toggle(isOn: $diffUpdate) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("差异更新")
                        Text("开启后按差异方式更新镜像，默认关闭。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if diffUpdate {
                    Label("差异更新可能会丢失数据，且不保证成功，请谨慎选择。", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("更新选项")
            } footer: {
                Text("选择差异更新可能会丢失数据，且不保证成功；默认不选中。")
            }

            Section {
                Toggle(isOn: $backupData) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("备份当前数据")
                        Text(backupData ? "花费 30 积分备份当前数据。" : "不备份当前数据，重装后原数据可能无法恢复。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("数据备份")
            } footer: {
                Text("默认选中备份当前数据，将花费 30 积分。当前积分：\(availablePoints)。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("重装实例")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            submitBar
        }
        .alert(
            "重装失败",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { isPresented in
                    if !isPresented { errorMessage = nil }
                }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog(
            "确认重装实例？",
            isPresented: $isShowingConfirm,
            titleVisibility: .visible
        ) {
            Button("确认重装", role: .destructive) {
                Task { await submit() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    private var submitBar: some View {
        VStack(spacing: 0) {
            Divider()

            Button {
                isShowingConfirm = true
            } label: {
                Group {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Text("重装实例")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 22)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isSubmitting)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }

    private var confirmMessage: String {
        var lines = ["将使用「\(version.name)」重装当前实例。"]
        lines.append("差异更新：\(diffUpdate ? "开启" : "关闭")")
        lines.append("备份当前数据：\(backupData ? "开启（30 积分）" : "关闭")")
        if diffUpdate {
            lines.append("注意：差异更新可能会丢失数据，且不保证成功。")
        }
        lines.append("重装会替换当前实例镜像，请确认后继续。")
        return lines.joined(separator: "\n")
    }

    private func submit() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let latest = try await model.loadInstanceDetail(serverID: serverID)
            guard latest.status.lowercased() == "offline" else {
                errorMessage = "请先关闭服务器，待状态变为离线（offline）后再重装。"
                return
            }

            try await model.reinstallInstance(
                serverID: serverID,
                versionID: version.id,
                diff: diffUpdate,
                save: backupData,
                custom: mirror.isCustom
            )
            onFinished()

            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                await model.refreshInstances(force: true)
            }
        } catch let error as APIError {
            errorMessage = error.message
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

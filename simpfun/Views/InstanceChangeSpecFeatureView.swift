//
//  InstanceChangeSpecFeatureView.swift
//  simpfun
//

import SwiftUI

/// 功能 - 变配：选择当前镜像版本下的新配置并提交变更。
struct InstanceChangeSpecFeatureView: View {
    let serverID: Int
    let detail: InstanceDetail
    let isServerOffline: Bool
    var onBack: () -> Void = {}
    var onFinished: () -> Void = {}

    @Environment(AppModel.self) private var model

    @State private var items: [ShopItem] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?
    @State private var selectedItem: ShopItem?
    @State private var isSubmitting = false
    @State private var submitErrorMessage: String?

    private var versionID: Int? {
        detail.gameInfo?.versionID
    }

    private var isCustomMirror: Bool {
        detail.gameInfo?.custom ?? false
    }

    private var sections: [SpecGradeSection] {
        Dictionary(grouping: items) { $0.areaGrade }
            .map { grade, items in
                SpecGradeSection(
                    grade: grade,
                    items: items.sorted { lhs, rhs in
                        if lhs.point == rhs.point {
                            return lhs.id < rhs.id
                        }
                        return lhs.point < rhs.point
                    }
                )
            }
            .sorted { lhs, rhs in
                let lhsRank = gradeRank(lhs.grade)
                let rhsRank = gradeRank(rhs.grade)
                if lhsRank == rhsRank {
                    return lhs.grade < rhs.grade
                }
                return lhsRank < rhsRank
            }
    }

    var body: some View {
        Group {
            if !isServerOffline {
                serverMustOfflineView
            } else if versionID == nil {
                ContentUnavailableView {
                    Label("无法变配", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("当前实例缺少镜像版本信息，暂时无法变配。")
                }
            } else if !items.isEmpty {
                listContent
            } else if isLoading {
                ProgressView("正在加载配置…")
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("无法加载配置", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") {
                        Task { await load(force: true) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if hasLoaded {
                ContentUnavailableView(
                    "暂无可选配置",
                    systemImage: "square.stack.3d.up",
                    description: Text("当前镜像没有可用于变配的配置。")
                )
            } else {
                ProgressView()
            }
        }
        .overlay {
            if isSubmitting {
                ZStack {
                    Color.black.opacity(0.2)
                        .ignoresSafeArea()

                    ProgressView("正在变配…")
                        .padding(20)
                        .background(
                            .regularMaterial,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                }
            }
        }
        .alert(
            "变配失败",
            isPresented: Binding(
                get: { submitErrorMessage != nil },
                set: { isPresented in
                    if !isPresented { submitErrorMessage = nil }
                }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(submitErrorMessage ?? "")
        }
        .confirmationDialog(
            "确认变配？",
            isPresented: Binding(
                get: { selectedItem != nil },
                set: { isPresented in
                    if !isPresented { selectedItem = nil }
                }
            ),
            titleVisibility: .visible,
            presenting: selectedItem
        ) { item in
            Button("确认变配") {
                Task { await submit(item) }
            }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text(confirmMessage(for: item))
        }
        .task(id: isServerOffline) {
            if isServerOffline {
                await load()
            }
        }
    }

    private var serverMustOfflineView: some View {
        ContentUnavailableView {
            Label("请先关闭服务器", systemImage: "power.circle")
        } description: {
            Text("变配前服务器必须处于离线（offline）状态。请返回实例概览页，关闭服务器并等待状态变为离线后再进行变配。")
        } actions: {
            Button("返回实例概览") {
                onBack()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var listContent: some View {
        List {
            Section("当前配置") {
                LabeledContent("配置") {
                    value(Text(detail.areaGrade.isEmpty ? "—" : detail.areaGrade).monospacedDigit())
                }

                LabeledContent("规格") {
                    value(Text(verbatim: "\(detail.cpu) 核 · \(detail.ram) GB 内存 · \(detail.disk) GB 存储"))
                }
            }

            ForEach(sections) { section in
                Section {
                    ForEach(section.items) { item in
                        if item.id == detail.shopID {
                            row(item, isCurrent: true)
                        } else if item.creatable {
                            Button {
                                selectedItem = item
                            } label: {
                                row(item, isCurrent: false)
                            }
                            .buttonStyle(.plain)
                            .disabled(isSubmitting)
                        } else {
                            row(item, isCurrent: false)
                        }
                    }
                } header: {
                    Text(verbatim: "区域等级 \(section.grade)")
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await load(force: true)
        }
    }

    private func row(_ item: ShopItem, isCurrent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.displayCode)
                    .font(.headline)
                    .monospacedDigit()

                if isCurrent {
                    Text("当前配置")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.12), in: Capsule())
                }

                Spacer(minLength: 12)

                Text(verbatim: "\(item.point) 积分")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Text(verbatim: "\(item.cpu) 核 · \(item.ram) GB 内存 · \(item.disk) GB 存储 · \(item.traffic) GB 流量")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if !item.creatable && !isCurrent {
                Text("暂不可变配")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            if let description = item.description?.trimmingCharacters(in: .whitespacesAndNewlines),
               !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private func value<Content: View>(_ content: Content) -> some View {
        content.foregroundStyle(.secondary)
    }

    private func confirmMessage(for item: ShopItem) -> String {
        """
        将把实例变更为以下配置：
        \(item.displayCode)
        \(item.cpu) 核 · \(item.ram) GB 内存 · \(item.disk) GB 存储 · \(item.traffic) GB 流量

        变配成功后返回主界面。
        """
    }

    private func gradeRank(_ grade: String) -> Int {
        let upper = grade.uppercased()
        let base: Int
        switch upper.first {
        case "S":
            base = 50
        case "A":
            base = 40
        case "B":
            base = 30
        case "C":
            base = 20
        case "D":
            base = 10
        default:
            base = 0
        }
        return base + upper.filter { $0 == "+" }.count
    }

    private func load(force: Bool = false) async {
        guard (force || !hasLoaded) && !isLoading else { return }
        guard isServerOffline, let versionID else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            items = try await model.loadShopItems(versionID: versionID, custom: isCustomMirror)
            errorMessage = nil
            hasLoaded = true
        } catch let error as APIError {
            errorMessage = error.message
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submit(_ item: ShopItem) async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            let latest = try await model.loadInstanceDetail(serverID: serverID)
            guard latest.status.lowercased() == "offline" else {
                submitErrorMessage = "请先关闭服务器，待状态变为离线（offline）后再变配。"
                return
            }

            try await model.changeInstanceSpec(serverID: serverID, itemID: item.id)
            onFinished()
        } catch let error as APIError {
            submitErrorMessage = error.message
        } catch {
            submitErrorMessage = error.localizedDescription
        }
    }
}

private struct SpecGradeSection: Identifiable {
    let grade: String
    let items: [ShopItem]

    var id: String { grade }
}

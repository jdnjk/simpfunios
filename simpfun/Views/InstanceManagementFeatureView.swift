//
//  InstanceManagementFeatureView.swift
//  simpfun
//

import SwiftUI
import UIKit

/// 功能 - 管理：SFTP 信息、端口管理与钻石补贴。
struct InstanceManagementFeatureView: View {
    let detail: InstanceDetail
    var onRefreshDetail: () async -> Void = {}

    @Environment(AppModel.self) private var model

    @State private var sftp: InstanceSFTPInfo?
    @State private var isLoadingSFTP = false
    @State private var sftpErrorMessage: String?
    @State private var isResettingPassword = false
    @State private var isPasswordVisible = false

    @State private var copiedField: CopyField?
    @State private var copyFeedbackTrigger = 0
    @State private var copyTask: Task<Void, Never>?

    @State private var primaryBusyPortID: Int?
    @State private var isPurchasingPort = false

    @State private var plans: [InstanceDiamondPlan] = []
    @State private var diamondBalance: Int?
    @State private var isLoadingPlans = false
    @State private var plansErrorMessage: String?
    @State private var activatingPlanID: Int?

    @State private var trafficBusyAction: InstanceTrafficAction?
    @State private var isPurchasingTraffic: Int?
    @State private var isShowingResetIntervalAlert = false
    @State private var resetIntervalText = ""
    @State private var lineSwitchRequest: TrafficLineSwitchRequest?

    @State private var confirmation: ManagementConfirmation?
    @State private var feedback: Feedback?

    private let portLimit = 50
    private let trafficPacks: [TrafficPack] = [
        TrafficPack(gb: 1, point: 10),
        TrafficPack(gb: 3, point: 30),
        TrafficPack(gb: 10, point: 100),
        TrafficPack(gb: 30, point: 300)
    ]

    private struct TrafficPack: Identifiable, Hashable {
        let gb: Int
        let point: Int

        var id: Int { gb }
        var proPoint: Int { point / 2 }

        func price(isPro: Bool) -> Int {
            isPro ? proPoint : point
        }
    }

    private struct TrafficLineSwitchRequest: Identifiable {
        let id = UUID()
        let action: InstanceTrafficAction
    }

    private enum CopyField: Hashable {
        case ip
        case port
        case userName
        case password
    }

    private struct Feedback: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    private enum ManagementConfirmation: Identifiable {
        case resetPassword
        case purchasePort
        case activatePlan(InstanceDiamondPlan)
        case purchaseTraffic(TrafficPack)

        var id: String {
            switch self {
            case .resetPassword:
                return "reset-password"
            case .purchasePort:
                return "purchase-port"
            case .activatePlan(let plan):
                return "activate-plan-\(plan.id)"
            case .purchaseTraffic(let pack):
                return "purchase-traffic-\(pack.gb)"
            }
        }
    }

    var body: some View {
        List {
            sftpSection
            portSection
            trafficSection
            trafficPurchaseSection
            diamondPlanSection
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await onRefreshDetail()
            await loadSFTP()
            await loadDiamondPlans()
        }
        .task {
            await loadSFTP()
            await loadDiamondPlans()
        }
        .confirmationDialog(
            confirmationTitle,
            isPresented: Binding(
                get: { confirmation != nil },
                set: { isPresented in
                    if !isPresented { confirmation = nil }
                }
            ),
            titleVisibility: .visible,
            presenting: confirmation
        ) { item in
            switch item {
            case .resetPassword:
                Button("重置密码", role: .destructive) {
                    Task { await resetSFTPPassword() }
                }
            case .purchasePort:
                Button("确认购买（\(portCost) 积分）") {
                    Task { await purchasePort() }
                }
            case .activatePlan(let plan):
                Button("确认激活（\(plan.diamond) 钻石）") {
                    Task { await activatePlan(plan) }
                }
            case .purchaseTraffic(let pack):
                Button("确认购买（\(pack.price(isPro: detail.isPro)) 积分）") {
                    Task { await purchaseTraffic(pack) }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text(confirmationMessage(for: item))
        }
        .alert(
            feedback?.title ?? "",
            isPresented: Binding(
                get: { feedback != nil },
                set: { isPresented in
                    if !isPresented { feedback = nil }
                }
            ),
            presenting: feedback
        ) { _ in
            Button("好", role: .cancel) {}
        } message: { item in
            Text(item.message)
        }
        .sheet(item: $lineSwitchRequest) { request in
            TrafficLineSwitchSheet(
                action: request.action,
                isSubmitting: trafficBusyAction == request.action,
                onCancel: {
                    lineSwitchRequest = nil
                },
                onConfirm: {
                    await switchTrafficLine(request.action)
                }
            )
        }
        .sensoryFeedback(.success, trigger: copyFeedbackTrigger)
        .onDisappear {
            copyTask?.cancel()
        }
    }

    // MARK: - SFTP

    @ViewBuilder
    private var sftpSection: some View {
        Section {
            if let sftp {
                LabeledContent("IP") {
                    copyButton(sftp.ip, field: .ip)
                }
                LabeledContent("端口") {
                    copyButton(sftp.port, field: .port)
                }
                LabeledContent("用户名") {
                    copyButton(sftp.userName, field: .userName)
                }
                LabeledContent("密码") {
                    HStack(spacing: 10) {
                        copyButton(
                            sftp.password,
                            field: .password,
                            masked: !isPasswordVisible
                        )

                        Button {
                            isPasswordVisible.toggle()
                        } label: {
                            Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                .font(.footnote)
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isPasswordVisible ? "隐藏密码" : "显示密码")
                    }
                }

                Button {
                    confirmation = .resetPassword
                } label: {
                    HStack(spacing: 8) {
                        Label("重置 SFTP 密码", systemImage: "key.rotate")

                        Spacer(minLength: 8)

                        if isResettingPassword {
                            ProgressView()
                        }
                    }
                }
                .disabled(isResettingPassword)
            } else if isLoadingSFTP {
                loadingRow("正在获取 SFTP 信息…")
            } else if let sftpErrorMessage {
                errorRow(sftpErrorMessage) {
                    Task { await loadSFTP() }
                }
            } else {
                loadingRow("正在获取 SFTP 信息…")
            }
        } header: {
            Text("SFTP")
        } footer: {
            Text("点按 IP、端口、用户名或密码即可复制到剪贴板。密码默认隐藏，可点眼睛图标切换显示。")
        }
    }

    private func copyButton(_ value: String, field: CopyField, masked: Bool = false) -> some View {
        let isCopied = copiedField == field
        let displayValue = masked ? String(repeating: "•", count: 8) : value

        return Button {
            copy(value, as: field)
        } label: {
            HStack(spacing: 6) {
                Text(isCopied ? "已复制" : displayValue)
                    .font(.callout.monospaced())
                    .foregroundStyle(isCopied ? Color.green : Color.secondary)
                    .multilineTextAlignment(.trailing)

                Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.footnote)
                    .foregroundStyle(isCopied ? Color.green : Color.accentColor)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isCopied ? "已复制" : (masked ? "密码，点按复制" : "\(value)，点按复制"))
        .accessibilityAddTraits(.isButton)
    }

    private func copy(_ value: String, as field: CopyField) {
        guard !value.isEmpty else { return }

        UIPasteboard.general.string = value
        copiedField = field
        copyFeedbackTrigger += 1

        copyTask?.cancel()
        copyTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            if copiedField == field {
                copiedField = nil
            }
        }
    }

    private func loadSFTP() async {
        guard !isLoadingSFTP else { return }
        isLoadingSFTP = true
        defer { isLoadingSFTP = false }

        do {
            sftp = try await model.loadInstanceSFTP(serverID: detail.id)
            sftpErrorMessage = nil
        } catch let error as APIError {
            sftpErrorMessage = error.message
        } catch {
            sftpErrorMessage = error.localizedDescription
        }
    }

    private func resetSFTPPassword() async {
        guard !isResettingPassword else { return }
        isResettingPassword = true
        defer { isResettingPassword = false }

        do {
            let newPassword = try await model.resetInstanceSFTPPassword(serverID: detail.id)
            copyTask?.cancel()
            copiedField = nil
            isPasswordVisible = false
            if let current = sftp {
                sftp = current.replacingPassword(newPassword)
            } else {
                await loadSFTP()
            }
            feedback = Feedback(title: "密码已重置", message: "新的 SFTP 密码已更新，点按上方密码即可复制。")
        } catch let error as APIError {
            feedback = Feedback(title: "重置失败", message: error.message)
        } catch {
            feedback = Feedback(title: "重置失败", message: error.localizedDescription)
        }
    }

    // MARK: - 端口

    private var portCost: Int {
        detail.isPro ? 50 : 100
    }

    private var portSection: some View {
        Section {
            if detail.allocations.isEmpty {
                Text("暂无可用端口")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(detail.allocations) { allocation in
                    portRow(allocation)
                }
            }

            Button {
                confirmation = .purchasePort
            } label: {
                HStack(spacing: 8) {
                    Label("新建端口", systemImage: "plus.circle")

                    Spacer(minLength: 8)

                    if isPurchasingPort {
                        ProgressView()
                    } else {
                        Text("\(portCost) 积分")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(isPortActionBusy || detail.allocations.count >= portLimit)
        } header: {
            Text("端口（\(detail.allocations.count)/\(portLimit)）")
        } footer: {
            Text(portFooter)
        }
    }

    private var isPortActionBusy: Bool {
        isPurchasingPort || primaryBusyPortID != nil
    }

    private var portFooter: String {
        var lines: [String] = []
        if detail.allocations.count >= portLimit {
            lines.append("已达到单实例端口上限（\(portLimit) 个）。")
        }
        lines.append("新建端口一次性收取 100 积分（Pro 为 50 积分），单实例上限 50 个。当前积分：\(detail.point)。")
        lines.append("请注意：我们不支持搭建代理类应用，包括但不限于 FRP，一经发现，将会按照服务条款处理。")
        return lines.joined(separator: "\n")
    }

    private func portRow(_ allocation: InstanceAllocation) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(allocation.endpoint)
                        .font(.callout.monospaced())
                        .foregroundStyle(.primary)

                    if allocation.isDefault {
                        tag("主端口", tint: .green)
                    }
                }

                if let serverID = allocation.serverID {
                    Text(verbatim: "端口 ID \(serverID)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            Spacer(minLength: 8)

            if !allocation.isDefault {
                if primaryBusyPortID == allocation.serverID {
                    ProgressView()
                } else {
                    Button("设为主端口") {
                        Task { await setPrimaryAllocation(allocation) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isPortActionBusy || allocation.serverID == nil)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func setPrimaryAllocation(_ allocation: InstanceAllocation) async {
        guard let portID = allocation.serverID, !isPortActionBusy else { return }
        primaryBusyPortID = portID
        defer { primaryBusyPortID = nil }

        do {
            try await model.setPrimaryAllocation(serverID: detail.id, portID: String(portID))
            await onRefreshDetail()
            feedback = Feedback(title: "已设置", message: "已将 \(allocation.endpoint) 设置为主端口。")
        } catch let error as APIError {
            feedback = Feedback(title: "设置失败", message: error.message)
        } catch {
            feedback = Feedback(title: "设置失败", message: error.localizedDescription)
        }
    }

    private func purchasePort() async {
        guard !isPortActionBusy else { return }
        guard detail.allocations.count < portLimit else {
            feedback = Feedback(title: "无法新建端口", message: "单个实例最多只能拥有 \(portLimit) 个端口。")
            return
        }

        isPurchasingPort = true
        defer { isPurchasingPort = false }

        do {
            try await model.purchaseAllocation(serverID: detail.id)
            await onRefreshDetail()
            feedback = Feedback(title: "新建成功", message: "已购买新的端口，可在端口列表中查看。")
        } catch let error as APIError {
            feedback = Feedback(title: "购买失败", message: error.message)
        } catch {
            feedback = Feedback(title: "购买失败", message: error.localizedDescription)
        }
    }

    // MARK: - 流量

    private var isTrafficBusy: Bool {
        trafficBusyAction != nil || isPurchasingTraffic != nil
    }

    @ViewBuilder
    private var trafficSection: some View {
        Section {
            if let traffic = detail.traffic {
                LabeledContent("流量套餐") {
                    value(Text(verbatim: "\(traffic.plan) GB"))
                }

                LabeledContent("剩余流量") {
                    value(Text(verbatim: bytesText(traffic.remainBytes)))
                }

                LabeledContent("补充方式") {
                    value(Text(traffic.autoReset ? "自动补充" : "手动补充"))
                }

                if traffic.cd > 0 {
                    LabeledContent("重置间隔") {
                        value(Text(verbatim: "\(traffic.cd) 分钟"))
                    }
                }

                LabeledContent("当前线路") {
                    value(Text(traffic.moreTraffic ? "普通线路" : "精品线路"))
                }

                if traffic.multiplier > 0 {
                    LabeledContent("流量倍率") {
                        value(Text(verbatim: "x\(traffic.multiplier)"))
                    }
                }

                Button {
                    resetIntervalText = String(traffic.cd > 0 ? traffic.cd : 60)
                    isShowingResetIntervalAlert = true
                } label: {
                    actionRowLabel(
                        "设置重置间隔",
                        systemImage: "timer",
                        busy: trafficBusyAction == .setResetCD
                    )
                }
                .disabled(isTrafficBusy)
                .alert("设置重置间隔", isPresented: $isShowingResetIntervalAlert) {
                    TextField("分钟数", text: $resetIntervalText)
                        .keyboardType(.numberPad)
                    Button("取消", role: .cancel) {}
                    Button("确定") {
                        Task { await setTrafficResetInterval() }
                    }
                } message: {
                    Text("请输入不小于 1 的整数分钟数，不支持小数。")
                }

                Button {
                    let target: InstanceTrafficAction = traffic.autoReset ? .manualReset : .autoReset
                    Task {
                        await performTrafficAction(
                            target,
                            successMessage: target == .autoReset ? "已启用自动补充。" : "已切换为手动补充。"
                        )
                    }
                } label: {
                    actionRowLabel(
                        traffic.autoReset ? "切换为手动补充" : "启用自动补充",
                        systemImage: traffic.autoReset ? "hand.raised.fill" : "arrow.triangle.2.circlepath",
                        busy: trafficBusyAction == .manualReset || trafficBusyAction == .autoReset
                    )
                }
                .disabled(isTrafficBusy)

                Button {
                    let action: InstanceTrafficAction = traffic.moreTraffic
                        ? .disableMoreTraffic
                        : .enableMoreTraffic
                    lineSwitchRequest = TrafficLineSwitchRequest(action: action)
                } label: {
                    actionRowLabel(
                        traffic.moreTraffic ? "切换到精品线路" : "切换到普通线路",
                        systemImage: "arrow.left.arrow.right",
                        busy: trafficBusyAction == .enableMoreTraffic || trafficBusyAction == .disableMoreTraffic
                    )
                }
                .disabled(isTrafficBusy)
            } else {
                Text("暂无流量信息")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("流量")
        } footer: {
            Text("支持设置自动/手动补充、重置间隔，以及切换普通线路与精品线路。")
        }
    }

    private var trafficPurchaseSection: some View {
        Section {
            ForEach(trafficPacks) { pack in
                trafficPackRow(pack)
            }
        } header: {
            Text("购买流量包")
        } footer: {
            Text("变更 Pro 后购买流量费用减半。当前积分：\(detail.point)。")
        }
    }

    private func trafficPackRow(_ pack: TrafficPack) -> some View {
        let isBusy = isPurchasingTraffic == pack.gb

        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "\(pack.gb) GB")
                    .font(.subheadline.weight(.semibold))

                HStack(spacing: 4) {
                    Text(verbatim: "\(pack.point) 积分")
                        .foregroundStyle(detail.isPro ? Color.secondary : Color.primary)

                    Text("·")
                        .foregroundStyle(.secondary)

                    Text(verbatim: "Pro 用户：\(pack.proPoint) 积分")
                        .foregroundStyle(detail.isPro ? Color.primary : Color.secondary)
                }
                .font(.caption)
            }

            Spacer(minLength: 8)

            if isBusy {
                ProgressView()
            } else {
                Button {
                    confirmation = .purchaseTraffic(pack)
                } label: {
                    Text("购买")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isTrafficBusy)
            }
        }
        .padding(.vertical, 2)
    }

    private func actionRowLabel(_ title: String, systemImage: String, busy: Bool) -> some View {
        HStack(spacing: 8) {
            Label(title, systemImage: systemImage)

            Spacer(minLength: 8)

            if busy {
                ProgressView()
            }
        }
    }

    private func value<Content: View>(_ content: Content) -> some View {
        content.foregroundStyle(.secondary)
    }

    private func bytesText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func setTrafficResetInterval() async {
        let trimmed = resetIntervalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.range(of: "^[0-9]+$", options: .regularExpression) != nil,
              let minutes = Int(trimmed),
              minutes >= 1 else {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                feedback = Feedback(
                    title: "间隔无效",
                    message: "重置间隔必须是不小于 1 的整数分钟，不支持小数。"
                )
            }
            return
        }
        guard minutes != detail.traffic?.cd else { return }
        await performTrafficAction(
            .setResetCD,
            cd: minutes,
            successMessage: "重置间隔已设置为 \(minutes) 分钟。"
        )
    }

    private func performTrafficAction(
        _ action: InstanceTrafficAction,
        cd: Int? = nil,
        successMessage: String
    ) async {
        guard trafficBusyAction == nil else { return }
        trafficBusyAction = action
        defer { trafficBusyAction = nil }

        do {
            try await model.updateInstanceTraffic(serverID: detail.id, action: action, cd: cd)
            await onRefreshDetail()
            feedback = Feedback(title: "已更新", message: successMessage)
        } catch let error as APIError {
            feedback = Feedback(title: "操作失败", message: error.message)
        } catch {
            feedback = Feedback(title: "操作失败", message: error.localizedDescription)
        }
    }

    private func switchTrafficLine(_ action: InstanceTrafficAction) async {
        guard trafficBusyAction == nil else { return }
        trafficBusyAction = action
        defer { trafficBusyAction = nil }

        let result: Feedback
        do {
            try await model.updateInstanceTraffic(serverID: detail.id, action: action)
            await onRefreshDetail()
            result = Feedback(
                title: "已切换",
                message: action == .enableMoreTraffic
                    ? "已切换到普通线路。"
                    : "已切换到精品线路。"
            )
        } catch let error as APIError {
            result = Feedback(title: "切换失败", message: error.message)
        } catch {
            result = Feedback(title: "切换失败", message: error.localizedDescription)
        }

        lineSwitchRequest = nil
        try? await Task.sleep(for: .milliseconds(300))
        feedback = result
    }

    private func purchaseTraffic(_ pack: TrafficPack) async {
        guard !isTrafficBusy else { return }
        isPurchasingTraffic = pack.gb
        defer { isPurchasingTraffic = nil }

        do {
            try await model.purchaseTrafficPack(serverID: detail.id, traffic: pack.gb)
            await onRefreshDetail()
            feedback = Feedback(title: "购买成功", message: "已购买 \(pack.gb) GB 流量包。")
        } catch let error as APIError {
            feedback = Feedback(title: "购买失败", message: error.message)
        } catch {
            feedback = Feedback(title: "购买失败", message: error.localizedDescription)
        }
    }

    // MARK: - 钻石补贴

    @ViewBuilder
    private var diamondPlanSection: some View {
        Section {
            if isLoadingPlans && plans.isEmpty {
                loadingRow("正在加载钻石补贴…")
            } else if let plansErrorMessage, plans.isEmpty {
                errorRow(plansErrorMessage) {
                    Task { await loadDiamondPlans() }
                }
            } else if plans.isEmpty {
                Text("暂无可用的钻石补贴")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(plans) { plan in
                    diamondPlanRow(plan)
                }
            }
        } header: {
            HStack(spacing: 8) {
                Text("钻石补贴")

                Spacer(minLength: 8)

                Text(verbatim: "钻石余额 \(diamondBalance ?? detail.diamond?.left ?? 0)")
                    .monospacedDigit()
            }
        } footer: {
            Text("需要与当前实例配置相同才能使用该优惠。激活后将扣除对应钻石，并按优惠价计算积分。")
        }
    }

    private func diamondPlanRow(_ plan: InstanceDiamondPlan) -> some View {
        let eligible = isPlanEligible(plan)
        let isCurrent = activePlanID == plan.id
        let isBusy = activatingPlanID == plan.id

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(plan.displayTitle)
                    .font(.subheadline.weight(.semibold))

                Spacer(minLength: 8)

                if isCurrent {
                    tag("使用中", tint: .green)
                } else if eligible {
                    tag("配置匹配", tint: .green)
                } else {
                    tag("配置不符", tint: .gray)
                }
            }

            Text(verbatim: "CPU \(plan.cpu) 核 · 内存 \(plan.ram) GB · 磁盘 \(plan.disk) GB · 流量 \(plan.traffic) GB")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 4) {
                Image(systemName: "diamond.fill")
                    .foregroundStyle(Color.accentColor)

                Text(verbatim: "\(plan.diamond) 钻石")
                    .foregroundStyle(.primary)

                Text("·")
                    .foregroundStyle(.secondary)

                Text(verbatim: "\(plan.pointDiscount) 积分")
                    .foregroundStyle(.primary)

                if plan.originalPoint > plan.pointDiscount {
                    Text(verbatim: "原价 \(plan.originalPoint)")
                        .strikethrough()
                        .foregroundStyle(.secondary)
                }
            }
            .font(.footnote)

            if let description = plan.description?.trimmingCharacters(in: .whitespacesAndNewlines),
               !description.isEmpty {
                Text(description)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if !isCurrent {
                if isBusy {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在激活…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        confirmation = .activatePlan(plan)
                    } label: {
                        Text("激活使用")
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!eligible || activatingPlanID != nil)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var activePlanID: Int? {
        detail.diamond?.activePlanID
    }

    private func isPlanEligible(_ plan: InstanceDiamondPlan) -> Bool {
        // 服务端通过 shop_id 标识完全相同的商品配置。
        if detail.shopID > 0, plan.shopID > 0 {
            return plan.shopID == detail.shopID
        }

        guard plan.cpu == detail.cpu,
              plan.ram == detail.ram,
              plan.disk == detail.disk else {
            return false
        }
        if let traffic = detail.traffic, plan.traffic != traffic.plan {
            return false
        }
        return true
    }

    private func loadDiamondPlans() async {
        guard !isLoadingPlans else { return }
        isLoadingPlans = true
        defer { isLoadingPlans = false }

        do {
            let result = try await model.loadDiamondPlans(serverID: detail.id)
            plans = result.list
            diamondBalance = result.diamond
            plansErrorMessage = nil
        } catch let error as APIError {
            plansErrorMessage = error.message
        } catch {
            plansErrorMessage = error.localizedDescription
        }
    }

    private func activatePlan(_ plan: InstanceDiamondPlan) async {
        guard activatingPlanID == nil else { return }
        activatingPlanID = plan.id
        defer { activatingPlanID = nil }

        do {
            try await model.activateDiamondPlan(serverID: detail.id, planID: plan.id)
            await onRefreshDetail()
            await loadDiamondPlans()
            feedback = Feedback(title: "激活成功", message: "已激活「\(plan.displayTitle)」钻石补贴。")
        } catch let error as APIError {
            feedback = Feedback(title: "激活失败", message: error.message)
        } catch {
            feedback = Feedback(title: "激活失败", message: error.localizedDescription)
        }
    }

    // MARK: - Shared views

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

    private func tag(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
    }

    // MARK: - Confirmation

    private var confirmationTitle: String {
        switch confirmation {
        case .resetPassword:
            return "重置 SFTP 密码？"
        case .purchasePort:
            return "新建端口"
        case .activatePlan:
            return "激活钻石补贴"
        case .purchaseTraffic(let pack):
            return "确认购买 \(pack.gb) GB 流量包？"
        case .none:
            return ""
        }
    }

    private func confirmationMessage(for item: ManagementConfirmation) -> String {
        switch item {
        case .resetPassword:
            return "重置后旧密码将立即失效，正在使用旧密码的 SFTP 客户端需要重新连接。"
        case .purchasePort:
            return "新建端口一次性收取 100 积分（Pro 为 50 积分），当前将扣除 \(portCost) 积分，单实例上限 \(portLimit) 个。\n\n请注意：我们不支持搭建代理类应用，包括但不限于 FRP，一经发现，将会按照服务条款处理。"
        case .activatePlan(let plan):
            return "将消耗 \(plan.diamond) 钻石，按优惠价 \(plan.pointDiscount) 积分激活「\(plan.displayTitle)」方案。\n\n该优惠仅适用于与当前实例配置相同的方案。"
        case .purchaseTraffic(let pack):
            let price = pack.price(isPro: detail.isPro)
            return "将扣除 \(price) 积分购买 \(pack.gb) GB 流量包（普通用户 \(pack.point) 积分，Pro 用户 \(pack.proPoint) 积分）。\n\n当前积分：\(detail.point)。变更 Pro 后购买流量费用减半。"
        }
    }
}

// MARK: - 切换线路警告

private struct TrafficLineSwitchSheet: View {
    let action: InstanceTrafficAction
    let isSubmitting: Bool
    let onCancel: () -> Void
    let onConfirm: () async -> Void

    @State private var remainingSeconds = 15
    @State private var isConfirming = false

    private var targetTitle: String {
        action == .enableMoreTraffic ? "普通线路" : "精品线路"
    }

    private var comparisonRows: [(String, String, String?)] {
        [
            ("防护能力/稳定性", "一般，可能出现长时间断线", "更稳定，尽力保证高可用"),
            ("高峰期质量", "不保证，可能出现严重卡顿", "更稳定"),
            ("每日流量", "x3", "x1（标准）"),
            ("流量包流量", "x3", "x1（标准）"),
            ("自动补充流量", "x3", "x1（标准）"),
            ("*.9666.fun域名", "不提供", "支持自定义"),
            ("切换后剩余流量", "从精品切入后按 x3 计算", "从普通切回后按 /3 计算"),
            ("适用群体", "大流量、预算有限，有技术能力", "求稳省心，对网络质量要求更高"),
            ("实例性能及其他", "无差异", nil)
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("您即将切换到 \(targetTitle)。")
                        .font(.headline)

                    if action == .enableMoreTraffic {
                        Text("普通线路并不适合大多数用户，请先做好调研。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("精品线路更稳定，但每日流量、流量包流量与自动补充流量均按标准 x1 计算。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Text("请确认您已认真阅读并理解以下差异：")
                        .font(.subheadline.weight(.medium))

                    comparisonTable

                    Text("切换后需等待 72 小时，才可再次切换。")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.orange)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("切换线路")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                bottomBar
            }
            .task {
                await runCountdown()
            }
        }
        .interactiveDismissDisabled(isSubmitting || isConfirming)
        .presentationDetents([.large])
    }

    private var comparisonTable: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text("线路")
                    .frame(width: 78, alignment: .leading)
                Text("普通线路")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("精品线路")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption.weight(.semibold))

            Divider()

            ForEach(comparisonRows.indices, id: \.self) { index in
                let row = comparisonRows[index]

                HStack(alignment: .top, spacing: 8) {
                    Text(row.0)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 78, alignment: .leading)

                    if let bgp = row.2 {
                        Text(row.1)
                            .font(.caption2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(bgp)
                            .font(.caption2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(row.1)
                            .font(.caption2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if index != comparisonRows.count - 1 {
                    Divider()
                }
            }
        }
        .padding(12)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button("取消") {
                onCancel()
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(isSubmitting || isConfirming)

            Button {
                guard remainingSeconds == 0, !isSubmitting, !isConfirming else { return }
                isConfirming = true
                Task {
                    await onConfirm()
                    isConfirming = false
                }
            } label: {
                Group {
                    if isSubmitting || isConfirming {
                        ProgressView()
                    } else if remainingSeconds > 0 {
                        Text("我已了解并继续（\(remainingSeconds)s）")
                    } else {
                        Text("我已了解并继续")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(remainingSeconds > 0 || isSubmitting || isConfirming)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func runCountdown() async {
        while remainingSeconds > 0 && !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            remainingSeconds = max(0, remainingSeconds - 1)
        }
    }
}

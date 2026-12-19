//
//  InstanceScheduledTasksView.swift
//  simpfun
//

import SwiftUI

/// 功能 - 任务 - 计划任务：列出、新建、删除 `delaysend` 计划任务。
struct InstanceScheduledTasksView: View {
    let serverID: Int

    @Environment(AppModel.self) private var model

    @State private var tasks: [ScheduledTask] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?
    @State private var isShowingCreate = false
    @State private var deletingTaskID: Int?
    @State private var activeAlert: ScheduledTaskAlert?

    var body: some View {
        Group {
            if !hasLoaded && isLoading && tasks.isEmpty {
                ProgressView("正在加载计划任务…")
            } else if hasLoaded || !tasks.isEmpty {
                content
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("无法加载计划任务", systemImage: "calendar.badge.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") {
                        Task { await load(force: true) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView()
            }
        }
        .task {
            await load()
        }
        .sheet(isPresented: $isShowingCreate) {
            ScheduledTaskCreateSheet(serverID: serverID) {
                await load(force: true)
            }
        }
        .alert(
            activeAlert?.title ?? "",
            isPresented: Binding(
                get: { activeAlert != nil },
                set: { isPresented in
                    if !isPresented { activeAlert = nil }
                }
            ),
            presenting: activeAlert
        ) { alert in
            switch alert {
            case .delete(let task):
                Button("取消", role: .cancel) {}
                Button("确认删除", role: .destructive) {
                    Task { await delete(task) }
                }
            case .error:
                Button("好", role: .cancel) {}
            }
        } message: { alert in
            Text(alert.message)
        }
    }

    private var content: some View {
        List {
            Section {
                Button {
                    isShowingCreate = true
                } label: {
                    Label("新建计划任务", systemImage: "plus.circle.fill")
                }
            } footer: {
                Text("支持定时执行开机、关机、重启或自定义命令，可设置重复间隔。")
            }

            Section {
                if let errorMessage, !tasks.isEmpty {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                if tasks.isEmpty {
                    Text("暂无计划任务")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(tasks) { task in
                        taskRow(task)
                    }
                }
            } header: {
                Text("计划任务")
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await load(force: true)
        }
    }

    private func taskRow(_ task: ScheduledTask) -> some View {
        let isDeleting = deletingTaskID == task.id

        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: task.commandSystemImage)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 4) {
                Text(task.commandDisplayName)
                    .font(.subheadline)
                    .lineLimit(2)

                Label(task.scheduledDisplayTime, systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                if task.repeated {
                    Label(
                        task.interval > 0 ? task.intervalDisplayText : "循环执行",
                        systemImage: "repeat"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Text(verbatim: "任务 ID \(task.id)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }

            Spacer(minLength: 8)

            Button(role: .destructive) {
                activeAlert = .delete(task)
            } label: {
                if isDeleting {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text("删除")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.red)
            .disabled(deletingTaskID != nil)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Actions

    private func load(force: Bool = false) async {
        guard (force || !hasLoaded) && !isLoading else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            tasks = try await model.loadScheduledTasks(serverID: serverID)
            errorMessage = nil
            hasLoaded = true
        } catch let error as APIError {
            errorMessage = error.message
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ task: ScheduledTask) async {
        guard deletingTaskID == nil else { return }

        deletingTaskID = task.id
        defer { deletingTaskID = nil }

        do {
            try await model.deleteScheduledTask(serverID: serverID, schedulerID: task.id)
            await load(force: true)
        } catch let error as APIError {
            activeAlert = .error(error.message)
        } catch {
            activeAlert = .error(error.localizedDescription)
        }
    }
}

private enum ScheduledTaskAlert: Identifiable {
    case delete(ScheduledTask)
    case error(String)

    var id: String {
        switch self {
        case .delete(let task):
            return "delete-\(task.id)"
        case .error(let message):
            return "error-\(message)"
        }
    }

    var title: String {
        switch self {
        case .delete:
            return "删除计划任务？"
        case .error:
            return "操作失败"
        }
    }

    var message: String {
        switch self {
        case .delete(let task):
            return "将删除任务「\(task.commandDisplayName)」（\(task.scheduledDisplayTime)），删除后无法恢复。"
        case .error(let message):
            return message
        }
    }
}

// MARK: - 新建计划任务

private struct ScheduledTimeEntry: Identifiable {
    let id = UUID()
    var date: Date
}

private struct ScheduledTaskCreateSheet: View {
    let serverID: Int
    var onCreated: () async -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var commandOption: CommandOption = .powerOn
    @State private var customCommand = ""
    @State private var times: [ScheduledTimeEntry] = [
        ScheduledTimeEntry(date: Date().addingTimeInterval(3600))
    ]
    @State private var isRepeated = false
    @State private var intervalText = "3600"
    @State private var isSubmitting = false
    @State private var submissionProgress = ""
    @State private var errorMessage: String?

    private enum CommandOption: String, CaseIterable, Identifiable {
        case powerOn
        case powerOff
        case restart
        case custom

        var id: String { rawValue }

        var title: String {
            switch self {
            case .powerOn:
                return "开机"
            case .powerOff:
                return "关机"
            case .restart:
                return "重启"
            case .custom:
                return "自定义命令"
            }
        }

        var command: String? {
            switch self {
            case .powerOn:
                return "<POWER_ON>"
            case .powerOff:
                return "<POWER_OFF>"
            case .restart:
                return "<RESTART>"
            case .custom:
                return nil
            }
        }

        var systemImage: String {
            switch self {
            case .powerOn:
                return "play.circle.fill"
            case .powerOff:
                return "stop.circle.fill"
            case .restart:
                return "arrow.clockwise.circle.fill"
            case .custom:
                return "terminal.fill"
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("执行命令") {
                    Picker("命令", selection: $commandOption) {
                        ForEach(CommandOption.allCases) { option in
                            Label(option.title, systemImage: option.systemImage)
                                .tag(option)
                        }
                    }

                    if commandOption == .custom {
                        TextField("输入要执行的命令", text: $customCommand)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                Section {
                    ForEach($times) { $entry in
                        HStack(spacing: 8) {
                            DatePicker(
                                timeLabel(for: entry),
                                selection: $entry.date,
                                displayedComponents: [.date, .hourAndMinute]
                            )

                            if times.count > 1 {
                                Button(role: .destructive) {
                                    removeTime(entry)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.borderless)
                                .disabled(isSubmitting)
                                .accessibilityLabel("删除该执行时间")
                            }
                        }
                    }

                    Button {
                        addTime()
                    } label: {
                        Label("添加执行时间", systemImage: "plus.circle")
                    }
                    .disabled(isSubmitting)

                    Toggle("重复执行", isOn: $isRepeated)
                        .disabled(isSubmitting)

                    if isRepeated {
                        HStack {
                            TextField("间隔秒数", text: $intervalText)
                                .keyboardType(.numberPad)
                                .monospacedDigit()

                            Text("秒")
                                .foregroundStyle(.secondary)
                        }
                        .disabled(isSubmitting)
                    }
                } header: {
                    Text("执行时间")
                } footer: {
                    Text("可添加多个执行时间，提交后会为每个时间分别创建一个计划任务。执行时间以 UTC+08:00 提交，且必须晚于当前时间。")
                }

                if isSubmitting {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(submissionProgress.isEmpty ? "正在创建计划任务…" : submissionProgress)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("新建计划任务")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isSubmitting)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }

                ToolbarItem(placement: .confirmationAction) {
                    if isSubmitting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button(times.count > 1 ? "创建（\(times.count) 个）" : "创建") {
                            Task { await submit() }
                        }
                    }
                }
            }
        }
    }

    private func timeLabel(for entry: ScheduledTimeEntry) -> String {
        guard let index = times.firstIndex(where: { $0.id == entry.id }) else {
            return "执行时间"
        }
        return times.count > 1 ? "执行时间 \(index + 1)" : "执行时间"
    }

    private func addTime() {
        let base = times.last?.date ?? Date()
        times.append(ScheduledTimeEntry(date: base.addingTimeInterval(3600)))
    }

    private func removeTime(_ entry: ScheduledTimeEntry) {
        guard times.count > 1 else { return }
        times.removeAll { $0.id == entry.id }
    }

    private func submit() async {
        guard !isSubmitting else { return }

        let command: String
        if let preset = commandOption.command {
            command = preset
        } else {
            let trimmed = customCommand.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                errorMessage = "请输入要执行的命令。"
                return
            }
            command = trimmed
        }

        var interval: Int?
        if isRepeated {
            let trimmed = intervalText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  trimmed.range(of: "^[0-9]+$", options: .regularExpression) != nil,
                  let seconds = Int(trimmed),
                  seconds > 0 else {
                errorMessage = "重复间隔必须是大于 0 的整数秒。"
                return
            }
            interval = seconds
        }

        guard !times.isEmpty else {
            errorMessage = "请至少添加一个执行时间。"
            return
        }

        let now = Date()
        if let invalidIndex = times.firstIndex(where: { $0.date <= now }) {
            errorMessage = times.count > 1
                ? "第 \(invalidIndex + 1) 个执行时间必须晚于当前时间。"
                : "只能设置当前之后时间。"
            return
        }

        isSubmitting = true
        errorMessage = nil
        defer {
            isSubmitting = false
            submissionProgress = ""
        }

        let entries = times
        var createdCount = 0
        var failureMessage: String?
        var remainingEntries: [ScheduledTimeEntry] = []

        for (index, entry) in entries.enumerated() {
            submissionProgress = "正在创建第 \(index + 1)/\(entries.count) 个计划任务…"

            let time = ScheduledTaskTime.apiString(from: entry.date)
            do {
                try await model.createScheduledTask(
                    serverID: serverID,
                    command: command,
                    time: time,
                    interval: interval
                )
                createdCount += 1
            } catch let error as APIError {
                failureMessage = "第 \(index + 1) 个执行时间（\(ScheduledTaskTime.apiString(from: entry.date))）创建失败：\(error.message)"
                remainingEntries = Array(entries[index...])
                break
            } catch {
                failureMessage = "第 \(index + 1) 个执行时间（\(ScheduledTaskTime.apiString(from: entry.date))）创建失败：\(error.localizedDescription)"
                remainingEntries = Array(entries[index...])
                break
            }
        }

        if createdCount > 0 {
            await onCreated()
        }

        if let failureMessage {
            // 保留失败及尚未提交的时间，方便修改后重试，避免重复创建已成功的任务。
            if !remainingEntries.isEmpty {
                times = remainingEntries
            }
            errorMessage = createdCount > 0
                ? "已成功创建 \(createdCount) 个，\(failureMessage)"
                : failureMessage
        } else {
            dismiss()
        }
    }
}

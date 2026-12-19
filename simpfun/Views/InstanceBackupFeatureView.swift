//
//  InstanceBackupFeatureView.swift
//  simpfun
//

import SwiftUI
import UIKit

/// 功能 - 备份：查看、创建、恢复、重命名、删除与下载实例备份。
struct InstanceBackupFeatureView: View {
    let serverID: Int
    let isServerOffline: Bool
    var onRefreshDetail: () async -> Void = {}

    @Environment(AppModel.self) private var model

    @State private var mode: BackupMode = .backups
    @State private var backups: [InstanceBackup] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?
    @State private var isCreating = false
    @State private var busyBackupID: Int?
    @State private var downloadingBackupID: Int?
    @State private var activeAlert: ActiveAlert?
    @State private var tagText = ""
    @State private var confirmation: BackupConfirmation?
    @State private var downloadRequest: BackupDownloadRequest?

    private let maxBackupCount = 15
    private let maxTagLength = 7

    private enum BackupMode: Hashable {
        case backups
        case rollback

        var title: String {
            switch self {
            case .backups:
                return "备份"
            case .rollback:
                return "回档"
            }
        }
    }

    private enum TagMode {
        case create
        case rename(InstanceBackup)

        var title: String {
            switch self {
            case .create:
                return "创建备份"
            case .rename:
                return "重命名备份"
            }
        }

        var confirmTitle: String {
            switch self {
            case .create:
                return "创建"
            case .rename:
                return "保存"
            }
        }
    }

    private enum ActiveAlert: Identifiable {
        case tag(TagMode)
        case feedback(title: String, message: String)

        var id: String {
            switch self {
            case .tag(.create):
                return "tag-create"
            case .tag(.rename(let backup)):
                return "tag-rename-\(backup.id)"
            case .feedback(let title, let message):
                return "feedback-\(title)-\(message)"
            }
        }
    }

    private enum BackupConfirmation: Identifiable {
        case restore(InstanceBackup)
        case delete(InstanceBackup)

        var id: String {
            switch self {
            case .restore(let backup):
                return "restore-\(backup.id)"
            case .delete(let backup):
                return "delete-\(backup.id)"
            }
        }
    }

    private struct BackupDownloadRequest: Identifiable {
        let id = UUID()
        let url: URL
        let fileName: String
        let backupTag: String
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("备份与回档", selection: $mode) {
                ForEach([BackupMode.backups, .rollback], id: \.self) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.systemGroupedBackground))

            switch mode {
            case .backups:
                backupsList
            case .rollback:
                BackupRollbackView(
                    serverID: serverID,
                    isServerOffline: isServerOffline,
                    onRefreshStatus: {
                        await onRefreshDetail()
                    },
                    onCompleted: {
                        await onRefreshDetail()
                        await load(force: true)
                    }
                )
            }
        }
        .background(Color(.systemGroupedBackground))
    }

    private var backupsList: some View {
        List {
            createSection
            listSection
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await onRefreshDetail()
            await load(force: true)
        }
        .task {
            await load()
        }
        .alert(
            activeAlertTitle,
            isPresented: Binding(
                get: { activeAlert != nil },
                set: { isPresented in
                    if !isPresented { activeAlert = nil }
                }
            ),
            presenting: activeAlert
        ) { item in
            switch item {
            case .tag(let mode):
                TextField("备份名称（最多 7 个字）", text: $tagText)
                Button("取消", role: .cancel) {}
                Button(mode.confirmTitle) {
                    Task { await submitTag(mode) }
                }
            case .feedback:
                Button("好", role: .cancel) {}
            }
        } message: { item in
            Text(alertMessage(for: item))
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
            case .restore(let backup):
                Button("确认恢复", role: .destructive) {
                    Task { await restore(backup) }
                }
            case .delete(let backup):
                Button("确认删除", role: .destructive) {
                    Task { await delete(backup) }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text(confirmationMessage(for: item))
        }
        .sheet(item: $downloadRequest) { request in
            BackupDownloadSheet(
                url: request.url,
                fileName: request.fileName,
                backupTag: request.backupTag
            )
        }
    }

    // MARK: - Content

    private var createSection: some View {
        Section {
            Button {
                beginCreateBackup()
            } label: {
                HStack(spacing: 8) {
                    Label("创建备份", systemImage: "plus.circle")

                    Spacer(minLength: 8)

                    if isCreating {
                        ProgressView()
                    }
                }
            }
            .disabled(isBusy || isLoading || !hasLoaded || backups.count >= maxBackupCount)
        } header: {
            HStack(spacing: 8) {
                Text("备份")

                Spacer(minLength: 8)

                Text(verbatim: "\(backups.count)/\(maxBackupCount)")
                    .monospacedDigit()
            }
        } footer: {
            Text(createFooter)
        }
    }

    @ViewBuilder
    private var listSection: some View {
        Section {
            if backups.isEmpty {
                if isLoading {
                    loadingRow("正在加载备份…")
                } else if let errorMessage {
                    errorRow(errorMessage) {
                        Task { await load(force: true) }
                    }
                } else if hasLoaded {
                    Text("暂无备份")
                        .foregroundStyle(.secondary)
                } else {
                    loadingRow("正在加载备份…")
                }
            } else {
                ForEach(backups) { backup in
                    backupRow(backup)
                }
            }
        } header: {
            if !backups.isEmpty {
                Text("备份列表")
            }
        } footer: {
            if let errorMessage, !backups.isEmpty {
                Text(errorMessage)
            }
            if !backups.isEmpty {
                Text("恢复备份与回档要求实例处于离线（offline）状态。")
            }
        }
    }

    private var createFooter: String {
        if backups.count >= maxBackupCount {
            return "账户拥有的备份已达 \(maxBackupCount) 个上限，请先删除不需要的备份后再创建。"
        }
        return "备份名称最多 \(maxTagLength) 个字；账户最多可拥有 \(maxBackupCount) 个备份。"
    }

    private func backupRow(_ backup: InstanceBackup) -> some View {
        let isRowBusy = busyBackupID == backup.id || downloadingBackupID == backup.id

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(backup.tag.isEmpty ? "未命名备份" : backup.tag)
                    .font(.headline)
                    .lineLimit(2)
                    .truncationMode(.middle)

                Spacer(minLength: 8)

                if backup.status != 0 {
                    Text(verbatim: "状态 \(backup.status)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.12), in: Capsule())
                }
            }

            HStack(spacing: 6) {
                Label(sizeText(backup.size), systemImage: "externaldrive")

                if let validTime = backup.validTime {
                    Text("·")
                    Label {
                        Text(validTime, format: .dateTime.year().month().day().hour().minute())
                    } icon: {
                        Image(systemName: "calendar")
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("恢复") {
                    confirmation = .restore(backup)
                }
                .disabled(isBusy || isRowBusy || !isServerOffline)
                .opacity(isServerOffline ? 1 : 0.4)

                Button {
                    Task { await beginDownload(backup) }
                } label: {
                    if downloadingBackupID == backup.id {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Text("下载")
                    }
                }
                .disabled(isBusy || isRowBusy)

                Button("重命名") {
                    beginRename(backup)
                }
                .disabled(isBusy || isRowBusy)

                Spacer(minLength: 0)

                Button("删除", role: .destructive) {
                    confirmation = .delete(backup)
                }
                .tint(.red)
                .disabled(isBusy || isRowBusy)
            }
            .font(.footnote)
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.vertical, 4)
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

    private func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private var isBusy: Bool {
        isCreating || busyBackupID != nil || downloadingBackupID != nil
    }

    // MARK: - Alert / Confirmation copy

    private var activeAlertTitle: String {
        switch activeAlert {
        case .tag(let mode):
            return mode.title
        case .feedback(let title, _):
            return title
        case .none:
            return ""
        }
    }

    private func alertMessage(for item: ActiveAlert) -> String {
        switch item {
        case .tag(.create):
            return "请输入备份名称（最多 \(maxTagLength) 个字）。"
        case .tag(.rename):
            return "请输入新的备份名称（最多 \(maxTagLength) 个字）。"
        case .feedback(_, let message):
            return message
        }
    }

    private var confirmationTitle: String {
        switch confirmation {
        case .restore:
            return "确认恢复备份？"
        case .delete:
            return "确认删除备份？"
        case .none:
            return ""
        }
    }

    private func confirmationMessage(for item: BackupConfirmation) -> String {
        switch item {
        case .restore(let backup):
            return "将使用备份「\(backup.tag)」覆盖当前实例数据，当前未备份的数据可能会丢失。"
        case .delete(let backup):
            return "删除后备份「\(backup.tag)」将无法恢复，确定要删除吗？"
        }
    }

    // MARK: - Loading

    private func load(force: Bool = false) async {
        guard (force || !hasLoaded) && !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            backups = try await model.loadInstanceBackups(serverID: serverID)
            errorMessage = nil
            hasLoaded = true
        } catch let error as APIError {
            errorMessage = error.message
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Actions

    private func beginCreateBackup() {
        guard hasLoaded else {
            showFeedbackAfterDismiss(title: "无法创建备份", message: "备份列表尚未加载完成，请稍后重试。")
            return
        }
        guard backups.count < maxBackupCount else {
            showFeedbackAfterDismiss(
                title: "无法创建备份",
                message: "账户拥有的备份已达 \(maxBackupCount) 个上限，请先删除不需要的备份。"
            )
            return
        }
        tagText = ""
        activeAlert = .tag(.create)
    }

    private func beginRename(_ backup: InstanceBackup) {
        tagText = backup.tag
        activeAlert = .tag(.rename(backup))
    }

    /// 输入型 Alert 关闭后再展示提示，避免紧接着的反馈弹窗被系统丢弃。
    private func showFeedbackAfterDismiss(title: String, message: String) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            activeAlert = .feedback(title: title, message: message)
        }
    }

    private func submitTag(_ mode: TagMode) async {
        let tag = tagText.trimmingCharacters(in: .whitespacesAndNewlines)

        if case .rename(let backup) = mode, tag == backup.tag {
            return
        }

        guard !tag.isEmpty else {
            showFeedbackAfterDismiss(title: "名称无效", message: "备份名称不能为空。")
            return
        }
        guard tag.count <= maxTagLength else {
            showFeedbackAfterDismiss(
                title: "名称过长",
                message: "备份名称最多 \(maxTagLength) 个字，当前为 \(tag.count) 个字。"
            )
            return
        }

        switch mode {
        case .create:
            guard backups.count < maxBackupCount else {
                showFeedbackAfterDismiss(
                    title: "无法创建备份",
                    message: "账户拥有的备份已达 \(maxBackupCount) 个上限，请先删除不需要的备份。"
                )
                return
            }
            await createBackup(tag: tag)
        case .rename(let backup):
            await renameBackup(backup, newTag: tag)
        }
    }

    private func createBackup(tag: String) async {
        guard !isBusy else { return }
        isCreating = true
        defer { isCreating = false }

        do {
            try await model.createInstanceBackup(serverID: serverID, tag: tag)
            await load(force: true)
            activeAlert = .feedback(title: "创建成功", message: "备份「\(tag)」已创建。")
        } catch let error as APIError {
            activeAlert = .feedback(title: "创建失败", message: error.message)
        } catch {
            activeAlert = .feedback(title: "创建失败", message: error.localizedDescription)
        }
    }

    private func renameBackup(_ backup: InstanceBackup, newTag: String) async {
        guard !isBusy else { return }
        busyBackupID = backup.id
        defer { busyBackupID = nil }

        do {
            try await model.renameInstanceBackup(serverID: serverID, backupID: backup.id, newTag: newTag)
            await load(force: true)
            activeAlert = .feedback(title: "重命名成功", message: "备份已重命名为「\(newTag)」。")
        } catch let error as APIError {
            activeAlert = .feedback(title: "重命名失败", message: error.message)
        } catch {
            activeAlert = .feedback(title: "重命名失败", message: error.localizedDescription)
        }
    }

    private func restore(_ backup: InstanceBackup) async {
        guard !isBusy else { return }
        busyBackupID = backup.id
        defer { busyBackupID = nil }

        do {
            let latest = try await model.loadInstanceDetail(serverID: serverID)
            guard latest.status.lowercased() == "offline" else {
                activeAlert = .feedback(
                    title: "无法恢复备份",
                    message: "覆盖备份前服务器必须处于离线（offline）状态，请先关闭服务器后再试。"
                )
                return
            }

            try await model.restoreInstanceBackup(serverID: serverID, backupID: backup.id)
            await onRefreshDetail()
            await load(force: true)
            activeAlert = .feedback(
                title: "恢复请求已提交",
                message: "已提交从备份「\(backup.tag)」恢复实例的请求，请稍后留意实例状态。"
            )
        } catch let error as APIError {
            activeAlert = .feedback(title: "恢复失败", message: error.message)
        } catch {
            activeAlert = .feedback(title: "恢复失败", message: error.localizedDescription)
        }
    }

    private func delete(_ backup: InstanceBackup) async {
        guard !isBusy else { return }
        busyBackupID = backup.id
        defer { busyBackupID = nil }

        do {
            try await model.deleteInstanceBackup(serverID: serverID, backupID: backup.id)
            await load(force: true)
            activeAlert = .feedback(title: "已删除备份", message: "备份「\(backup.tag)」已删除。")
        } catch let error as APIError {
            activeAlert = .feedback(title: "删除失败", message: error.message)
        } catch {
            activeAlert = .feedback(title: "删除失败", message: error.localizedDescription)
        }
    }

    private func beginDownload(_ backup: InstanceBackup) async {
        guard downloadingBackupID == nil else { return }
        downloadingBackupID = backup.id
        defer { downloadingBackupID = nil }

        do {
            let uuid = try await model.loadBackupDownloadKey(serverID: serverID, backupID: backup.id)
            var components = URLComponents(string: "https://sfe4-connect.simpfun.cn:1000/download")
            components?.queryItems = [URLQueryItem(name: "uuid", value: uuid)]
            guard let url = components?.url else {
                activeAlert = .feedback(title: "下载失败", message: "下载链接生成失败，请稍后重试。")
                return
            }

            let trimmedTag = backup.tag.trimmingCharacters(in: .whitespacesAndNewlines)
            let baseName = trimmedTag.isEmpty ? "backup-\(backup.id)" : trimmedTag
            downloadRequest = BackupDownloadRequest(
                url: url,
                fileName: "\(baseName).tar.gz",
                backupTag: trimmedTag.isEmpty ? "备份 #\(backup.id)" : trimmedTag
            )
        } catch let error as APIError {
            activeAlert = .feedback(title: "下载失败", message: error.message)
        } catch {
            activeAlert = .feedback(title: "下载失败", message: error.localizedDescription)
        }
    }
}

// MARK: - 下载备份

private struct BackupDownloadSheet: View {
    let url: URL
    let fileName: String
    let backupTag: String

    @Environment(\.dismiss) private var dismiss
    @State private var downloader = FileDownloader()
    @State private var downloadedFile: DownloadedFile?
    @State private var downloadErrorMessage: String?
    @State private var isCopied = false
    @State private var copyTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(backupTag)
                            .font(.headline)

                        Text("下载链接")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(url.absoluteString)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(
                        Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )

                    if let progress = downloader.progress {
                        VStack(alignment: .leading, spacing: 6) {
                            if let fraction = progress.fraction {
                                ProgressView(value: fraction)
                            } else {
                                ProgressView()
                            }

                            Text(progressText(progress))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }

                    if let downloadErrorMessage {
                        Label(downloadErrorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        copyLink()
                    } label: {
                        Label(
                            isCopied ? "已复制链接" : "复制链接",
                            systemImage: isCopied ? "checkmark" : "doc.on.doc"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Button {
                        Task { await download() }
                    } label: {
                        Group {
                            if downloader.isDownloading {
                                ProgressView()
                            } else {
                                Label("下载到手机", systemImage: "arrow.down.circle")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(downloader.isDownloading)

                    Text("提示：下载服务器 HTTPS 证书可能已过期。如无法直接下载，请点击「复制链接」后在浏览器或其他下载工具中下载。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("下载备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(item: $downloadedFile) { file in
            FileDownloadSheet(file: file)
        }
        .onDisappear {
            copyTask?.cancel()
        }
    }

    private func copyLink() {
        UIPasteboard.general.string = url.absoluteString
        isCopied = true

        copyTask?.cancel()
        copyTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            isCopied = false
        }
    }

    private func download() async {
        guard !downloader.isDownloading else { return }
        downloadErrorMessage = nil

        do {
            let localURL = try await downloader.download(from: url, fileName: fileName)
            let size = (try? FileManager.default.attributesOfItem(atPath: localURL.path)[.size] as? Int64) ?? 0
            downloadedFile = DownloadedFile(url: localURL, bytes: size)
        } catch let error as DownloadError {
            if case .network(let urlError) = error, Self.isCertificateError(urlError) {
                downloadErrorMessage = "下载失败：HTTPS 证书可能已过期或不受信任，系统无法建立安全连接。请点击「复制链接」后使用浏览器或其他下载工具下载。\n（\(urlError.localizedDescription)）"
            } else {
                downloadErrorMessage = error.errorDescription ?? error.localizedDescription
            }
        } catch {
            downloadErrorMessage = error.localizedDescription
        }
    }

    private static func isCertificateError(_ error: URLError) -> Bool {
        switch error.code {
        case .serverCertificateUntrusted,
             .serverCertificateHasBadDate,
             .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot,
             .clientCertificateRejected,
             .clientCertificateRequired,
             .secureConnectionFailed,
             .appTransportSecurityRequiresSecureConnection:
            return true
        default:
            return false
        }
    }

    private func progressText(_ progress: FileDownloader.Progress) -> String {
        let received = ByteCountFormatter.string(fromByteCount: progress.received, countStyle: .file)
        if progress.total > 0, let fraction = progress.fraction {
            let total = ByteCountFormatter.string(fromByteCount: progress.total, countStyle: .file)
            return "\(received) / \(total)（\(Int((fraction * 100).rounded()))%）"
        }
        return "已下载 \(received)"
    }
}

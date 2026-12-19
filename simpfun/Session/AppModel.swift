//
//  AppModel.swift
//  simpfun
//

import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum AuthState: Equatable {
        case restoring
        case signedOut
        case signedIn
    }

    enum ActiveSheet: Identifiable, Equatable {
        case announcement(Announcement)
        case wechatVerification(message: String)

        var id: String {
            switch self {
            case .announcement(let announcement):
                return "announcement-\(announcement.signature)"
            case .wechatVerification:
                return "wechat-verification"
            }
        }
    }

    struct Notice: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let message: String
    }

    private(set) var authState: AuthState = .restoring
    private(set) var user: UserInfo?
    private(set) var instances: [Instance] = []
    private(set) var isLoadingUser = false
    private(set) var isLoadingInstances = false
    private(set) var hasLoadedUser = false
    private(set) var hasLoadedInstances = false
    private(set) var userErrorMessage: String?
    private(set) var instancesErrorMessage: String?

    var activeSheet: ActiveSheet?
    var notice: Notice?

    private let api: APIClient
    private let tokenStore: TokenStore
    private let defaults: UserDefaults
    private var token: String?
    private var presentedAnnouncement: Announcement?

    private static let dismissedAnnouncementKey = "dismissedAnnouncementSignature"

    init(
        api: APIClient? = nil,
        tokenStore: TokenStore? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.api = api ?? .shared
        self.tokenStore = tokenStore ?? .shared
        self.defaults = defaults
    }

    // MARK: - Session

    func restoreSession() async {
        guard authState == .restoring else { return }

        guard let storedToken = tokenStore.read() else {
            authState = .signedOut
            return
        }

        token = storedToken
        authState = .signedIn
        await refreshAll()
    }

    func login(username: String, password: String) async throws {
        let newToken = try await api.login(username: username, password: password)
        try tokenStore.save(newToken)

        token = newToken
        authState = .signedIn
        await refreshAll()
    }

    func signOut() {
        tokenStore.delete()
        token = nil
        user = nil
        instances = []
        hasLoadedUser = false
        hasLoadedInstances = false
        userErrorMessage = nil
        instancesErrorMessage = nil
        activeSheet = nil
        notice = nil
        authState = .signedOut
    }

    /// 登录失败时调用，返回需要就地展示的提示；需要弹窗处理的错误返回 nil。
    @discardableResult
    func handleLoginError(_ error: APIError) -> String? {
        switch error {
        case .ipNotVerified(let message), .verificationRequired(let message):
            activeSheet = .wechatVerification(message: message)
            return nil
        case .networkRestricted(let message):
            notice = Notice(title: "网络环境受限", message: message)
            return nil
        default:
            return error.message
        }
    }

    func handleSheetDismissed() {
        guard let announcement = presentedAnnouncement else { return }
        defaults.set(announcement.signature, forKey: Self.dismissedAnnouncementKey)
        presentedAnnouncement = nil
    }

    // MARK: - Data

    func refreshAll() async {
        async let userInfo: Void = refreshUserInfo(force: true)
        async let instanceList: Void = refreshInstances(force: true)
        _ = await (userInfo, instanceList)
    }

    func refreshUserInfo(force: Bool = false) async {
        guard let requestToken = token, !isLoadingUser else { return }
        guard force || !hasLoadedUser else { return }

        isLoadingUser = true
        defer { isLoadingUser = false }

        do {
            let info = try await api.fetchUserInfo(token: requestToken)
            guard token == requestToken else { return }
            user = info
            userErrorMessage = nil
            hasLoadedUser = true
            presentAnnouncementIfNeeded(info.announcement)
        } catch let error as APIError {
            userErrorMessage = handle(error) ?? error.message
        } catch {
            userErrorMessage = error.localizedDescription
        }
    }

    func refreshInstances(force: Bool = false) async {
        guard let requestToken = token, !isLoadingInstances else { return }
        guard force || !hasLoadedInstances else { return }

        isLoadingInstances = true
        defer { isLoadingInstances = false }

        do {
            let list = try await api.fetchInstances(token: requestToken)
            guard token == requestToken else { return }
            instances = list
            instancesErrorMessage = nil
            hasLoadedInstances = true
        } catch let error as APIError {
            instancesErrorMessage = handle(error) ?? error.message
        } catch {
            instancesErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Account actions

    func bindQQ(_ qq: String) async throws {
        try await authorized { token in
            try await api.bindQQ(qq, token: token)
        }
        await refreshUserInfo(force: true)
    }

    func markAnnouncementsRead() async throws {
        try await authorized { token in
            try await api.markAnnouncementsRead(token: token)
        }
    }

    func loadAnnouncements() async throws -> [Announcement] {
        try await api.fetchAnnouncements()
    }

    func loadInviteInfo() async throws -> InviteInfo {
        try await authorized { token in
            try await api.fetchInviteInfo(token: token)
        }
    }

    func loadPointHistory() async throws -> [PointRecord] {
        try await authorized { token in
            try await api.fetchPointHistory(token: token)
        }
    }

    func loadDiamondHistory() async throws -> [DiamondRecord] {
        try await authorized { token in
            try await api.fetchDiamondHistory(token: token)
        }
    }

    // MARK: - Create instance

    func loadGames(custom: Bool) async throws -> [Game] {
        try await authorized { token in
            try await api.fetchGames(custom: custom, token: token)
        }
    }

    func loadGameKinds(gameID: Int, custom: Bool) async throws -> [GameKind] {
        try await authorized { token in
            try await api.fetchGameKinds(gameID: gameID, custom: custom, token: token)
        }
    }

    func loadGameVersions(kindID: Int, custom: Bool) async throws -> [GameVersion] {
        try await authorized { token in
            try await api.fetchGameVersions(kindID: kindID, custom: custom, token: token)
        }
    }

    func loadShopItems(versionID: Int, custom: Bool) async throws -> [ShopItem] {
        try await authorized { token in
            try await api.fetchShopItems(versionID: versionID, custom: custom, token: token)
        }
    }

    func loadConfirmation(
        versionID: Int,
        itemID: Int,
        custom: Bool
    ) async throws -> InstanceConfirmation {
        try await authorized { token in
            try await api.fetchConfirmation(
                versionID: versionID,
                itemID: itemID,
                custom: custom,
                token: token
            )
        }
    }

    func createInstance(versionID: Int, itemID: Int, custom: Bool) async throws {
        try await authorized { token in
            try await api.createInstance(
                versionID: versionID,
                itemID: itemID,
                custom: custom,
                token: token
            )
        }
    }

    // MARK: - Instance detail and tasks

    func loadInstanceDetail(serverID: Int) async throws -> InstanceDetail {
        try await authorized { token in
            try await api.fetchInstanceDetail(serverID: serverID, token: token)
        }
    }

    func renameInstance(serverID: Int, name: String) async throws {
        try await authorized { token in
            try await api.renameInstance(serverID: serverID, name: name, token: token)
        }
        // 同步实例列表里的名称，返回主页后立即生效。
        await refreshInstances(force: true)
    }

    func reinstallInstance(
        serverID: Int,
        versionID: Int,
        diff: Bool,
        save: Bool,
        custom: Bool
    ) async throws {
        try await authorized { token in
            try await api.reinstallInstance(
                serverID: serverID,
                versionID: versionID,
                diff: diff,
                save: save,
                custom: custom,
                token: token
            )
        }
    }

    func changeInstanceSpec(serverID: Int, itemID: Int) async throws {
        try await authorized { token in
            try await api.changeInstanceSpec(serverID: serverID, itemID: itemID, token: token)
        }
        // 变配成功后同步实例列表中的配置信息。
        await refreshInstances(force: true)
    }

    func loadInstanceTasks(serverID: Int) async throws -> InstanceTasks {
        try await authorized { token in
            try await api.fetchInstanceTasks(serverID: serverID, token: token)
        }
    }

    func powerInstance(serverID: Int, action: InstancePowerAction) async throws {
        try await authorized { token in
            try await api.powerAction(action, serverID: serverID, token: token)
        }
    }

    func promoteInstanceTasks(serverID: Int, taskID: Int) async throws {
        try await authorized { token in
            try await api.promoteInstanceTasks(serverID: serverID, taskID: taskID, token: token)
        }
    }

    func cancelInstanceTask(serverID: Int, taskID: Int) async throws {
        try await authorized { token in
            try await api.cancelInstanceTask(serverID: serverID, taskID: taskID, token: token)
        }
    }

    func loadTerminalConnection(serverID: Int) async throws -> TerminalConnection {
        try await authorized { token in
            try await api.fetchTerminalConnection(serverID: serverID, token: token)
        }
    }

    // MARK: - 实例管理

    func loadInstanceSFTP(serverID: Int) async throws -> InstanceSFTPInfo {
        try await authorized { token in
            try await api.fetchInstanceSFTP(serverID: serverID, token: token)
        }
    }

    func resetInstanceSFTPPassword(serverID: Int) async throws -> String {
        try await authorized { token in
            try await api.resetInstanceSFTPPassword(serverID: serverID, token: token)
        }
    }

    func setPrimaryAllocation(serverID: Int, portID: String) async throws {
        try await authorized { token in
            try await api.setPrimaryAllocation(serverID: serverID, portID: portID, token: token)
        }
    }

    func purchaseAllocation(serverID: Int) async throws {
        try await authorized { token in
            try await api.purchaseAllocation(serverID: serverID, token: token)
        }
    }

    func loadDiamondPlans(serverID: Int) async throws -> InstanceDiamondPlanList {
        try await authorized { token in
            try await api.fetchDiamondPlans(serverID: serverID, token: token)
        }
    }

    func activateDiamondPlan(serverID: Int, planID: Int) async throws {
        try await authorized { token in
            try await api.activateDiamondPlan(serverID: serverID, planID: planID, token: token)
        }
    }

    func updateInstanceTraffic(
        serverID: Int,
        action: InstanceTrafficAction,
        cd: Int? = nil
    ) async throws {
        try await authorized { token in
            try await api.updateInstanceTraffic(serverID: serverID, action: action, cd: cd, token: token)
        }
    }

    func purchaseTrafficPack(serverID: Int, traffic: Int) async throws {
        try await authorized { token in
            try await api.purchaseTrafficPack(serverID: serverID, traffic: traffic, token: token)
        }
    }

    // MARK: - 备份

    func loadInstanceBackups(serverID: Int) async throws -> [InstanceBackup] {
        try await authorized { token in
            try await api.fetchInstanceBackups(serverID: serverID, token: token)
        }
    }

    func loadBackupDownloadKey(serverID: Int, backupID: Int) async throws -> String {
        try await authorized { token in
            try await api.fetchBackupDownloadKey(serverID: serverID, backupID: backupID, token: token)
        }
    }

    func createInstanceBackup(serverID: Int, tag: String) async throws {
        try await authorized { token in
            try await api.createInstanceBackup(serverID: serverID, tag: tag, token: token)
        }
    }

    func restoreInstanceBackup(serverID: Int, backupID: Int) async throws {
        try await authorized { token in
            try await api.restoreInstanceBackup(serverID: serverID, backupID: backupID, token: token)
        }
    }

    func renameInstanceBackup(serverID: Int, backupID: Int, newTag: String) async throws {
        try await authorized { token in
            try await api.renameInstanceBackup(
                serverID: serverID,
                backupID: backupID,
                newTag: newTag,
                token: token
            )
        }
    }

    func deleteInstanceBackup(serverID: Int, backupID: Int) async throws {
        try await authorized { token in
            try await api.deleteInstanceBackup(serverID: serverID, backupID: backupID, token: token)
        }
    }

    func loadRollbackTimes(serverID: Int) async throws -> InstanceRollbackTimes {
        try await authorized { token in
            try await api.fetchRollbackTimes(serverID: serverID, token: token)
        }
    }

    func executeRollback(serverID: Int, rollbackTime: String) async throws {
        try await authorized { token in
            try await api.executeRollback(serverID: serverID, rollbackTime: rollbackTime, token: token)
        }
    }

    // MARK: - 计划任务

    func loadScheduledTasks(serverID: Int) async throws -> [ScheduledTask] {
        try await authorized { token in
            try await api.fetchScheduledTasks(serverID: serverID, token: token)
        }
    }

    func createScheduledTask(
        serverID: Int,
        command: String,
        time: String,
        interval: Int?
    ) async throws {
        try await authorized { token in
            try await api.createScheduledTask(
                serverID: serverID,
                command: command,
                time: time,
                interval: interval,
                token: token
            )
        }
    }

    func deleteScheduledTask(serverID: Int, schedulerID: Int) async throws {
        try await authorized { token in
            try await api.deleteScheduledTask(serverID: serverID, schedulerID: schedulerID, token: token)
        }
    }

    // MARK: - 统计

    func loadInstanceStats(serverID: Int) async throws -> [InstanceStatPoint] {
        try await authorized { token in
            try await api.fetchInstanceStats(serverID: serverID, token: token)
        }
    }

    // MARK: - 文件管理

    func loadFileList(serverID: Int, path: String) async throws -> [RemoteFile] {
        try await authorized { token in
            try await api.fetchFileList(serverID: serverID, path: path, token: token)
        }
    }

    func unarchiveFile(serverID: Int, root: String, file: String) async throws {
        try await authorized { token in
            try await api.unarchiveFile(serverID: serverID, root: root, file: file, token: token)
        }
    }

    func archiveFiles(
        serverID: Int,
        root: String,
        files: [String],
        format: ArchiveFormat
    ) async throws {
        try await authorized { token in
            try await api.archiveFiles(
                serverID: serverID,
                root: root,
                files: files,
                format: format,
                token: token
            )
        }
    }

    func deleteFiles(serverID: Int, paths: [String]) async throws {
        try await authorized { token in
            try await api.deleteFiles(serverID: serverID, paths: paths, token: token)
        }
    }

    func fixFilePermissionAndCharset(serverID: Int) async throws {
        try await authorized { token in
            try await api.fixFilePermissionAndCharset(serverID: serverID, token: token)
        }
    }

    func fileDownloadURL(serverID: Int, path: String) async throws -> URL {
        try await authorized { token in
            try await api.fetchFileDownloadLink(serverID: serverID, path: path, token: token)
        }
    }

    func fileContent(serverID: Int, path: String) async throws -> String {
        try await authorized { token in
            try await api.fetchFileContent(serverID: serverID, path: path, token: token)
        }
    }

    func saveFileContent(serverID: Int, path: String, content: String) async throws {
        try await authorized { token in
            try await api.saveFileContent(serverID: serverID, path: path, content: content, token: token)
        }
    }

    func pasteFiles(serverID: Int, paths: [String], target: String) async throws {
        try await authorized { token in
            try await api.pasteFiles(serverID: serverID, paths: paths, target: target, token: token)
        }
    }

    func copyFile(serverID: Int, location: String) async throws {
        try await authorized { token in
            try await api.copyFile(serverID: serverID, location: location, token: token)
        }
    }

    func renameFile(serverID: Int, origin: String, target: String) async throws {
        try await authorized { token in
            try await api.renameFile(serverID: serverID, origin: origin, target: target, token: token)
        }
    }

    func createFileEntry(
        serverID: Int,
        mode: FileCreateMode,
        root: String,
        name: String
    ) async throws {
        try await authorized { token in
            try await api.createFileEntry(
                serverID: serverID,
                mode: mode,
                root: root,
                name: name,
                token: token
            )
        }
    }

    // MARK: - Private

    /// 为需要登录的请求注入 token，并统一处理登录态失效等错误。
    private func authorized<Value>(_ operation: (String) async throws -> Value) async throws -> Value {
        guard let token else {
            throw APIError.notSignedIn("未登录")
        }

        do {
            return try await operation(token)
        } catch let error as APIError {
            _ = handle(error)
            throw error
        }
    }

    /// 处理需要全局提示的登录态错误；返回需要就地展示的提示。
    private func handle(_ error: APIError) -> String? {
        switch error {
        case .ipNotVerified(let message):
            activeSheet = .wechatVerification(message: message)
            return nil
        case .verificationRequired(let message):
            signOut()
            activeSheet = .wechatVerification(message: message)
            return nil
        case .networkRestricted(let message):
            notice = Notice(title: "网络环境受限", message: message)
            return nil
        case .notSignedIn, .invalidToken:
            signOut()
            notice = Notice(title: "登录已失效", message: error.message)
            return nil
        default:
            return error.message
        }
    }

    private func presentAnnouncementIfNeeded(_ announcement: Announcement) {
        guard announcement.show else { return }
        guard announcement.signature != defaults.string(forKey: Self.dismissedAnnouncementKey) else { return }
        guard activeSheet == nil else { return }

        presentedAnnouncement = announcement
        activeSheet = .announcement(announcement)
    }
}

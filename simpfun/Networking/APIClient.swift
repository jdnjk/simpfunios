//
//  APIClient.swift
//  simpfun
//

import Foundation

final class APIClient {
    static let shared = APIClient()

    private let baseURL: URL
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(baseURL: URL = URL(string: "https://api.simpfun.cn")!, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    func login(username: String, password: String) async throws -> String {
        var form = MultipartFormData()
        form.append(username, for: "username")
        form.append(password, for: "passwd")

        let response: LoginResponse = try await sendForm(path: "/api/auth/login", form: form)
        guard response.code == 200, let token = response.token, !token.isEmpty else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return token
    }

    func fetchUserInfo(token: String) async throws -> UserInfo {
        let request = makeRequest(path: "/api/auth/info", method: "GET", token: token)
        let response: UserInfoResponse = try await send(request)
        guard response.code == 200, let info = response.info else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return info
    }

    func fetchInstances(token: String) async throws -> [Instance] {
        let request = makeRequest(path: "/api/ins/list", method: "GET", token: token)
        let response: InstanceListResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return list
    }

    func bindQQ(_ qq: String, token: String) async throws {
        var form = MultipartFormData()
        form.append(qq, for: "qq")

        let response: ActionResponse = try await sendForm(path: "/api/bindqq", form: form, token: token)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    func fetchAnnouncements() async throws -> [Announcement] {
        let request = makeRequest(path: "/api/announcement", method: "GET")
        let response: AnnouncementListResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return list
    }

    func markAnnouncementsRead(token: String) async throws {
        let request = makeRequest(path: "/api/announcement_read", method: "POST", token: token)
        let response: ActionResponse = try await send(request)

        if response.code == 200 { return }
        if response.code == 400, response.msg == "已经阅读过公告了" { return }
        throw APIError.make(code: response.code, message: response.msg)
    }

    func fetchInviteInfo(token: String) async throws -> InviteInfo {
        let request = makeRequest(path: "/api/invite", method: "GET", token: token)
        let response: InviteResponse = try await send(request)
        guard response.code == 200, let data = response.data else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return data
    }

    func fetchPointHistory(token: String) async throws -> [PointRecord] {
        let request = makeRequest(path: "/api/pointhistory", method: "GET", token: token)
        let response: PointHistoryResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return list
    }

    func fetchDiamondHistory(token: String) async throws -> [DiamondRecord] {
        let request = makeRequest(path: "/api/diamondhistory", method: "GET", token: token)
        let response: DiamondHistoryResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return list
    }

    // MARK: - 创建实例

    func fetchGames(custom: Bool, token: String) async throws -> [Game] {
        var query: [URLQueryItem] = []
        if custom {
            query.append(URLQueryItem(name: "custom", value: "true"))
        }
        let request = makeRequest(path: "/api/games/list", method: "GET", token: token, query: query)
        let response: GameListResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return list
    }

    func fetchGameKinds(gameID: Int, custom: Bool, token: String) async throws -> [GameKind] {
        let path = custom ? "/api/games/customlist" : "/api/games/kindlist"
        let request = makeRequest(
            path: path,
            method: "GET",
            token: token,
            query: [URLQueryItem(name: "game_id", value: String(gameID))]
        )
        let response: GameKindListResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return list
    }

    func fetchGameVersions(kindID: Int, custom: Bool, token: String) async throws -> [GameVersion] {
        let path = custom ? "/api/games/custom_versionlist" : "/api/games/versionlist"
        let request = makeRequest(
            path: path,
            method: "GET",
            token: token,
            query: [URLQueryItem(name: "kind_id", value: String(kindID))]
        )
        let response: GameVersionListResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return list
    }

    func fetchShopItems(versionID: Int, custom: Bool, token: String) async throws -> [ShopItem] {
        var query = [URLQueryItem(name: "version_id", value: String(versionID))]
        if custom {
            query.append(URLQueryItem(name: "custom", value: "true"))
        }
        let request = makeRequest(path: "/api/shop/list", method: "GET", token: token, query: query)
        let response: ShopItemListResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return list
    }

    func fetchConfirmation(
        versionID: Int,
        itemID: Int,
        custom: Bool,
        token: String
    ) async throws -> InstanceConfirmation {
        var query = [
            URLQueryItem(name: "version_id", value: String(versionID)),
            URLQueryItem(name: "item_id", value: String(itemID))
        ]
        if custom {
            query.append(URLQueryItem(name: "custom", value: "true"))
        }
        let request = makeRequest(path: "/api/shop/confirmation", method: "GET", token: token, query: query)
        let response: ConfirmationResponse = try await send(request)
        guard response.code == 200, let data = response.data else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return data
    }

    func createInstance(
        versionID: Int,
        itemID: Int,
        custom: Bool,
        token: String
    ) async throws {
        var form = MultipartFormData()
        form.append(String(itemID), for: "item_id")
        form.append(String(versionID), for: "version_id")
        if custom {
            form.append("true", for: "custom")
        }

        let response: ActionResponse = try await sendForm(path: "/api/ins/create", form: form, token: token)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    // MARK: - 实例详情与任务

    func fetchInstanceDetail(serverID: Int, token: String) async throws -> InstanceDetail {
        let request = makeRequest(path: "/api/ins/\(serverID)/detail", method: "GET", token: token)
        let response: InstanceDetailResponse = try await send(request)
        guard response.code == 200, let data = response.data else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return data
    }

    /// 修改实例名称：`POST /api/ins/{id}/rename`，multipart 表单字段 `name`。
    func renameInstance(serverID: Int, name: String, token: String) async throws {
        var form = MultipartFormData()
        form.append(name, for: "name")

        let response: ActionResponse = try await sendForm(
            path: "/api/ins/\(serverID)/rename",
            form: form,
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 重装实例：`POST /api/ins/{id}/reinstall`。
    /// `custom` 仅在第三方镜像时为 true 并携带该字段，官方镜像不发送。
    func reinstallInstance(
        serverID: Int,
        versionID: Int,
        diff: Bool,
        save: Bool,
        custom: Bool,
        token: String
    ) async throws {
        var form = MultipartFormData()
        form.append(String(versionID), for: "version_id")
        form.append(diff ? "true" : "false", for: "diff")
        form.append(save ? "true" : "false", for: "save")
        if custom {
            form.append("true", for: "custom")
        }

        let response: ActionResponse = try await sendForm(
            path: "/api/ins/\(serverID)/reinstall",
            form: form,
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 变配：`POST /api/ins/{id}/change`，表单字段 `item_id` 为新配置 ID。
    func changeInstanceSpec(serverID: Int, itemID: Int, token: String) async throws {
        var form = MultipartFormData()
        form.append(String(itemID), for: "item_id")

        let response: ActionResponse = try await sendForm(
            path: "/api/ins/\(serverID)/change",
            form: form,
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 电源操作：`GET /api/ins/{id}/power?action=start|stop|restart|kill`。
    /// 成功时服务端返回 `{"code": 200, "status": true, "msg": "成功开启服务器"}`。
    func powerAction(_ action: InstancePowerAction, serverID: Int, token: String) async throws {
        let request = makeRequest(
            path: "/api/ins/\(serverID)/power",
            method: "GET",
            token: token,
            query: [URLQueryItem(name: "action", value: action.rawValue)]
        )

        let response: PowerResponse = try await send(request)
        if response.code == 200, response.status != false {
            return
        }
        if response.code == 200 {
            let message = response.msg ?? "操作未成功，请稍后重试。"
            // code 是 200 但 status 为 false，同样属于"指令没被接受"，一并打日志。
            APILog.unexpectedResponse(request, status: 200, note: "status = false · msg: \(message)")
            throw APIError.requestRejected(message)
        }
        throw APIError.make(code: response.code, message: response.msg)
    }

    func fetchInstanceTasks(serverID: Int, token: String) async throws -> InstanceTasks {
        let request = makeRequest(path: "/api/ins/\(serverID)/tasks", method: "GET", token: token)
        let response: InstanceTasksResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return InstanceTasks(
            list: list,
            running: response.running ?? 0,
            waiting: response.waiting ?? 0,
            numFirstWaiting: response.numFirstWaiting ?? 0,
            runningPro: response.runningPro ?? 0,
            waitingPro: response.waitingPro ?? 0,
            numFirstWaitingPro: response.numFirstWaitingPro ?? -1,
            isPro: response.isPro ?? false
        )
    }

    func promoteInstanceTasks(serverID: Int, taskID: Int, token: String) async throws {
        var form = MultipartFormData()
        form.append(String(taskID), for: "task_id")

        let response: ActionResponse = try await sendForm(
            path: "/api/ins/\(serverID)/tasks",
            method: "PUT",
            form: form,
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    func cancelInstanceTask(serverID: Int, taskID: Int, token: String) async throws {
        var form = MultipartFormData()
        form.append(String(taskID), for: "task_id")

        let response: ActionResponse = try await sendForm(
            path: "/api/ins/\(serverID)/tasks",
            form: form,
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    func fetchTerminalConnection(serverID: Int, token: String) async throws -> TerminalConnection {
        let request = makeRequest(path: "/api/ins/\(serverID)/ws", method: "GET", token: token)
        let response: TerminalConnectionResponse = try await send(request)
        guard response.code == 200, let data = response.data else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return data
    }

    // MARK: - 实例管理

    /// 获取 SFTP 连接信息：`GET /api/ins/{id}/sftp`。
    func fetchInstanceSFTP(serverID: Int, token: String) async throws -> InstanceSFTPInfo {
        let request = makeRequest(path: "/api/ins/\(serverID)/sftp", method: "GET", token: token)
        let response: SFTPInfoResponse = try await send(request)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        guard let data = response.data else {
            throw APIError.invalidResponse
        }
        return data
    }

    /// 重置 SFTP 密码：`POST /api/ins/{id}/sftp`，返回新密码。
    func resetInstanceSFTPPassword(serverID: Int, token: String) async throws -> String {
        let request = makeRequest(path: "/api/ins/\(serverID)/sftp", method: "POST", token: token)
        let response: SFTPResetResponse = try await send(request)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        guard let newPassword = response.data?.newPasswd, !newPassword.isEmpty else {
            throw APIError.invalidResponse
        }
        return newPassword
    }

    /// 设置主端口：`PUT /api/ins/{id}/allocation`，表单字段 `port_id`。
    func setPrimaryAllocation(serverID: Int, portID: String, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/allocation",
            method: "PUT",
            values: [("port_id", portID)],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 购买新端口：`POST /api/ins/{id}/allocation`。
    func purchaseAllocation(serverID: Int, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/allocation",
            method: "POST",
            values: [],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 获取钻石补贴方案：`GET /api/ins/{id}/diamond_plan`。
    func fetchDiamondPlans(serverID: Int, token: String) async throws -> InstanceDiamondPlanList {
        let request = makeRequest(path: "/api/ins/\(serverID)/diamond_plan", method: "GET", token: token)
        let response: DiamondPlanResponse = try await send(request)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return InstanceDiamondPlanList(
            list: response.list ?? [],
            diamond: response.diamond ?? 0
        )
    }

    /// 激活钻石补贴：`POST /api/ins/{id}/diamond_plan`，表单字段 `plan`。
    /// 成功返回 200，不符合条件时服务端返回 403。
    func activateDiamondPlan(serverID: Int, planID: Int, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/diamond_plan",
            method: "POST",
            values: [("plan", String(planID))],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 修改流量设置：`PATCH /api/ins/{id}/traffic`，表单字段 `action`；
    /// 仅 `set_reset_cd` 时携带整数分钟数 `cd`。
    func updateInstanceTraffic(
        serverID: Int,
        action: InstanceTrafficAction,
        cd: Int? = nil,
        token: String
    ) async throws {
        var values: [(String, String)] = [("action", action.rawValue)]
        if action == .setResetCD, let cd {
            values.append(("cd", String(cd)))
        }

        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/traffic",
            method: "PATCH",
            values: values,
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 购买流量包：`PUT /api/ins/{id}/traffic`，表单字段 `traffic`（1/3/10/30）。
    func purchaseTrafficPack(serverID: Int, traffic: Int, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/traffic",
            method: "PUT",
            values: [("traffic", String(traffic))],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    // MARK: - 备份

    /// 备份列表：`GET /api/ins/{id}/backup`。
    func fetchInstanceBackups(serverID: Int, token: String) async throws -> [InstanceBackup] {
        let request = makeRequest(path: "/api/ins/\(serverID)/backup", method: "GET", token: token)
        let response: BackupListResponse = try await send(request)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return response.list ?? []
    }

    /// 获取备份下载密钥：`GET /api/ins/{id}/backup?down_id={backupID}`。
    func fetchBackupDownloadKey(serverID: Int, backupID: Int, token: String) async throws -> String {
        let request = makeRequest(
            path: "/api/ins/\(serverID)/backup",
            method: "GET",
            token: token,
            query: [URLQueryItem(name: "down_id", value: String(backupID))]
        )
        let response: BackupDownloadKeyResponse = try await send(request)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        guard let uuid = response.uuid, !uuid.isEmpty else {
            throw APIError.invalidResponse
        }
        return uuid
    }

    /// 创建备份：`POST /api/ins/{id}/backup`，表单字段 `tag`。
    func createInstanceBackup(serverID: Int, tag: String, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/backup",
            method: "POST",
            values: [("tag", tag)],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 恢复备份：`PATCH /api/ins/{id}/backup`，表单字段 `backup_id`。
    func restoreInstanceBackup(serverID: Int, backupID: Int, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/backup",
            method: "PATCH",
            values: [("backup_id", String(backupID))],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 重命名备份：`PUT /api/ins/{id}/backup`，表单字段 `backup_id`、`new_tag`。
    func renameInstanceBackup(
        serverID: Int,
        backupID: Int,
        newTag: String,
        token: String
    ) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/backup",
            method: "PUT",
            values: [("backup_id", String(backupID)), ("new_tag", newTag)],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 删除备份：`DELETE /api/ins/{id}/backup`，表单字段 `backup_id`。
    func deleteInstanceBackup(serverID: Int, backupID: Int, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/backup",
            method: "DELETE",
            values: [("backup_id", String(backupID))],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 获取可用回档时间段：`GET /api/ins/{id}/rollback`。
    func fetchRollbackTimes(serverID: Int, token: String) async throws -> InstanceRollbackTimes {
        let request = makeRequest(path: "/api/ins/\(serverID)/rollback", method: "GET", token: token)
        let response: RollbackTimesResponse = try await send(request)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return InstanceRollbackTimes(times: response.list ?? [], msg: response.msg)
    }

    /// 执行回档：`POST /api/ins/{id}/rollback`，表单字段 `rollback_time`。
    func executeRollback(serverID: Int, rollbackTime: String, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/rollback",
            method: "POST",
            values: [("rollback_time", rollbackTime)],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 统计数据：`GET /api/ins/{id}/stat`。
    func fetchInstanceStats(serverID: Int, token: String) async throws -> [InstanceStatPoint] {
        let request = makeRequest(path: "/api/ins/\(serverID)/stat", method: "GET", token: token)
        let response: StatListResponse = try await send(request)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return (response.list ?? []).sorted { $0.timestamp < $1.timestamp }
    }

    // MARK: - 计划任务

    /// 列出计划任务：`GET /api/ins/{id}/delaysend`。
    func fetchScheduledTasks(serverID: Int, token: String) async throws -> [ScheduledTask] {
        let request = makeRequest(path: "/api/ins/\(serverID)/delaysend", method: "GET", token: token)
        let response: ScheduledTaskListResponse = try await send(request)
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return response.list ?? []
    }

    /// 创建计划任务：`POST /api/ins/{id}/delaysend`，表单字段 `command`、`time`（UTC+08:00）、
    /// `interval`（仅循环执行时携带，单位秒）。业务错误时 HTTP 仍为 200，需要按 `code` 判断。
    func createScheduledTask(
        serverID: Int,
        command: String,
        time: String,
        interval: Int?,
        token: String
    ) async throws {
        var values: [(String, String)] = [
            ("command", command),
            ("time", time)
        ]
        if let interval, interval > 0 {
            values.append(("interval", String(interval)))
        }

        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/delaysend",
            method: "POST",
            values: values,
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 删除计划任务：`DELETE /api/ins/{id}/delaysend`，表单字段 `scheduler_id`。
    func deleteScheduledTask(serverID: Int, schedulerID: Int, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/delaysend",
            method: "DELETE",
            values: [("scheduler_id", String(schedulerID))],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    // MARK: - 文件管理

    /// 列出目录内容：`GET /api/ins/{id}/file/list?path=/`。
    func fetchFileList(serverID: Int, path: String, token: String) async throws -> [RemoteFile] {
        let request = makeRequest(
            path: "/api/ins/\(serverID)/file/list",
            method: "GET",
            token: token,
            query: [URLQueryItem(name: "path", value: path)]
        )
        let response: FileListResponse = try await send(request)
        guard response.code == 200, let list = response.list else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return list
    }

    /// 解压：`root` 为所在目录，`file` 为该目录下的文件名（不带路径）。
    func unarchiveFile(serverID: Int, root: String, file: String, token: String) async throws {
        try await sendFileAction(
            path: "/api/ins/\(serverID)/file/unarchive",
            values: [("root", root), ("file", file)],
            token: token
        )
    }

    /// 压缩：`files` 为目录内的名称数组，`root` 为它们所在的目录。
    func archiveFiles(
        serverID: Int,
        root: String,
        files: [String],
        format: ArchiveFormat,
        token: String
    ) async throws {
        try await sendFileAction(
            path: "/api/ins/\(serverID)/file/archive",
            values: [
                ("root", root),
                ("files", Self.jsonArray(files)),
                ("format", format.rawValue)
            ],
            token: token
        )
    }

    /// 删除：`list` 为绝对路径的 JSON 数组。
    func deleteFiles(serverID: Int, paths: [String], token: String) async throws {
        try await sendFileAction(
            path: "/api/ins/\(serverID)/file/delete",
            values: [("list", Self.jsonArray(paths))],
            token: token
        )
    }

    /// 修复中文乱码与文件权限。
    func fixFilePermissionAndCharset(serverID: Int, token: String) async throws {
        try await sendFileAction(
            path: "/api/ins/\(serverID)/toolbox",
            values: [("action", "fix_permission_and_charset")],
            token: token
        )
    }

    /// 下载：先取临时直链，再由界面交给浏览器/分享。
    func fetchFileDownloadLink(serverID: Int, path: String, token: String) async throws -> URL {
        let request = makeRequest(
            path: "/api/ins/\(serverID)/file/download",
            method: "GET",
            token: token,
            query: [URLQueryItem(name: "path", value: path)]
        )
        let response: FileDownloadResponse = try await send(request)
        guard response.code == 200,
              let link = response.link,
              let url = URL(string: link) else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return url
    }

    /// 读取文本文件内容：`/api/ins/{id}/file/fetch?path=/start.sh`。
    func fetchFileContent(serverID: Int, path: String, token: String) async throws -> String {
        let request = makeRequest(
            path: "/api/ins/\(serverID)/file/fetch",
            method: "GET",
            token: token,
            query: [URLQueryItem(name: "path", value: path)]
        )
        let response: FileContentResponse = try await send(request)
        guard response.code == 200, let content = response.content else {
            throw APIError.make(code: response.code, message: response.msg)
        }
        return content
    }

    /// 保存文本文件：表单 `path` + `content`，成功返回 `{"code":200,"msg":"success"}`。
    func saveFileContent(serverID: Int, path: String, content: String, token: String) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: "/api/ins/\(serverID)/file/save",
            values: [("path", path), ("content", content)],
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    /// 粘贴（剪切后的移动）：`list` 为绝对路径，`target` 为目标目录。
    ///
    /// 官方 curl 写的是 `GET` + 表单体（`--request GET --data-urlencode`），
    /// 但服务端未必会解析 GET 的请求体，所以先按查询参数发 GET；
    /// 若网关明确不认这个方法（404/405/HTML 页面），再用 POST 表单补一次。
    func pasteFiles(serverID: Int, paths: [String], target: String, token: String) async throws {
        let path = "/api/ins/\(serverID)/file/paste"
        let list = Self.jsonArray(paths)

        let request = makeRequest(
            path: path,
            method: "GET",
            token: token,
            query: [
                URLQueryItem(name: "list", value: list),
                URLQueryItem(name: "target", value: target)
            ]
        )

        do {
            let response: ActionResponse = try await send(request)
            guard response.code == 200 else {
                throw APIError.make(code: response.code, message: response.msg)
            }
        } catch {
            guard Self.isMethodMismatch(error) else { throw error }
            try await sendFileAction(
                path: path,
                values: [("list", list), ("target", target)],
                token: token
            )
        }
    }

    /// 判断错误是否更像「这个路径/方法不存在」，而不是业务拒绝。
    private static func isMethodMismatch(_ error: Error) -> Bool {
        guard let apiError = error as? APIError else { return false }
        switch apiError {
        case .server(let code, _):
            return code == 404 || code == 405
        case .invalidResponse:
            return true
        default:
            return false
        }
    }

    /// 创建副本（仅文件）。
    func copyFile(serverID: Int, location: String, token: String) async throws {
        try await sendFileAction(
            path: "/api/ins/\(serverID)/file/copy",
            values: [("location", location)],
            token: token
        )
    }

    /// 重命名，`origin` 与 `target` 都是绝对路径。
    func renameFile(serverID: Int, origin: String, target: String, token: String) async throws {
        try await sendFileAction(
            path: "/api/ins/\(serverID)/file/rename",
            values: [("origin", origin), ("target", target)],
            token: token
        )
    }

    /// 新建文件或文件夹。
    func createFileEntry(
        serverID: Int,
        mode: FileCreateMode,
        root: String,
        name: String,
        token: String
    ) async throws {
        try await sendFileAction(
            path: "/api/ins/\(serverID)/file/create",
            values: [("mode", mode.rawValue), ("root", root), ("name", name)],
            token: token
        )
    }

    /// 文件类接口统一使用 `application/x-www-form-urlencoded`（与官方 curl 示例一致），
    /// 只关心 `code`，其余提示交给界面。
    private func sendFileAction(
        path: String,
        method: String = "POST",
        values: [(String, String)],
        token: String
    ) async throws {
        let response: ActionResponse = try await sendFormValues(
            path: path,
            method: method,
            values: values,
            token: token
        )
        guard response.code == 200 else {
            throw APIError.make(code: response.code, message: response.msg)
        }
    }

    private static func jsonArray(_ values: [String]) -> String {
        let encoder = JSONEncoder()
        // 服务端示例是原样斜杠（`["/plugins/a.jar"]`），不做 `\/` 转义。
        encoder.outputFormatting = [.withoutEscapingSlashes]

        guard let data = try? encoder.encode(values),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    private func makeRequest(
        path: String,
        method: String,
        token: String? = nil,
        query: [URLQueryItem] = []
    ) -> URLRequest {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query
        }

        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if let token {
            request.setValue(token, forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func sendForm<Response: Decodable>(
        path: String,
        method: String = "POST",
        form: MultipartFormData,
        token: String? = nil
    ) async throws -> Response {
        var request = makeRequest(path: path, method: method, token: token)
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.encoded()
        return try await send(request)
    }

    /// 以 `application/x-www-form-urlencoded` 提交，部分接口（文件管理、工具箱）只接受这种格式。
    private func sendFormValues<Response: Decodable>(
        path: String,
        method: String = "POST",
        values: [(String, String)],
        token: String? = nil,
        query: [URLQueryItem] = []
    ) async throws -> Response {
        var request = makeRequest(path: path, method: method, token: token, query: query)
        request.setValue(
            "application/x-www-form-urlencoded; charset=utf-8",
            forHTTPHeaderField: "Content-Type"
        )
        request.httpBody = Self.formEncoded(values)
        return try await send(request)
    }

    private static func formEncoded(_ values: [(String, String)]) -> Data {
        // RFC 3986 未保留字符之外一律百分号编码；空格用 %20，服务端同样能解析。
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")

        let text = values.map { name, value in
            let key = name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
            let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(key)=\(encoded)"
        }
        .joined(separator: "&")

        return Data(text.utf8)
    }

    /// 与 Android 端保持一致的标识：SimpfunAPP/版本号。
    private static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "SimpfunAPP/\(version)"
    }

    private func send<Response: Decodable>(_ request: URLRequest) async throws -> Response {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            Self.log(request, status: nil, note: "请求失败：\(error.localizedDescription)")
            throw APIError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            Self.log(request, status: nil, body: data, note: "响应不是 HTTP 响应")
            throw APIError.invalidResponse
        }

        do {
            let value = try decoder.decode(Response.self, from: data)
            // 业务错误也是 HTTP 200 + `{"code": 403, ...}`，解码能通过，
            // 真正抛错发生在调用方，所以这里先按业务码兜一次日志。
            let businessCode = APILog.envelope(from: data)?.code
            if http.statusCode != 200 || (businessCode != nil && businessCode != 200) {
                Self.log(request, status: http.statusCode, body: data)
            }
            return value
        } catch {
            Self.log(
                request,
                status: http.statusCode,
                body: data,
                note: "响应无法解码：\(error.localizedDescription)"
            )
            // 业务错误同样以 JSON 返回，尽量把服务端的提示展示给用户。
            if let envelope = try? decoder.decode(ErrorEnvelope.self, from: data) {
                throw APIError.make(code: envelope.code, message: envelope.msg)
            }
            // 网关或反向代理异常时会返回 HTML（例如 404 Not Found 页面）或空响应体。
            if http.statusCode >= 400 {
                throw APIError.server(
                    code: http.statusCode,
                    message: "服务器返回异常（HTTP \(http.statusCode)），请稍后重试。"
                )
            }
            throw APIError.invalidResponse
        }
    }

    /// 只打印非 200 的响应，正常请求不打扰控制台。
    private static func log(
        _ request: URLRequest,
        status: Int?,
        body: Data? = nil,
        note: String? = nil
    ) {
        APILog.unexpectedResponse(request, status: status, body: body, note: note)
    }
}

private struct LoginResponse: Decodable {
    let code: Int
    let msg: String?
    let token: String?
}

private struct UserInfoResponse: Decodable {
    let code: Int
    let msg: String?
    let info: UserInfo?
}

private struct InstanceListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [Instance]?
}

private struct ActionResponse: Decodable {
    let code: Int
    let msg: String?
}

/// 电源接口额外返回 `status` 表示指令是否被接受。
private struct PowerResponse: Decodable {
    let code: Int
    let status: Bool?
    let msg: String?
}

private struct SFTPInfoResponse: Decodable {
    let code: Int
    let msg: String?
    let data: InstanceSFTPInfo?
}

private struct SFTPResetResponse: Decodable {
    let code: Int
    let msg: String?
    let data: SFTPPasswordReset?
}

private struct DiamondPlanResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [InstanceDiamondPlan]?
    let diamond: Int?
}

private struct BackupListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [InstanceBackup]?
}

private struct BackupDownloadKeyResponse: Decodable {
    let code: Int
    let msg: String?
    let uuid: String?
}

private struct ScheduledTaskListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [ScheduledTask]?
}

private struct RollbackTimesResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [String]?
}

private struct StatListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [InstanceStatPoint]?
}

private struct AnnouncementListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [Announcement]?
}

private struct InviteResponse: Decodable {
    let code: Int
    let msg: String?
    let data: InviteInfo?
}

private struct PointHistoryResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [PointRecord]?
}

private struct DiamondHistoryResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [DiamondRecord]?
}

private struct GameListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [Game]?
}

private struct GameKindListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [GameKind]?
}

private struct GameVersionListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [GameVersion]?
}

private struct ShopItemListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [ShopItem]?
}

private struct ConfirmationResponse: Decodable {
    let code: Int
    let msg: String?
    let data: InstanceConfirmation?
}

private struct InstanceDetailResponse: Decodable {
    let code: Int
    let msg: String?
    let data: InstanceDetail?
}

private struct InstanceTasksResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [InstanceTask]?
    let running: Int?
    let waiting: Int?
    let numFirstWaiting: Int?
    let runningPro: Int?
    let waitingPro: Int?
    let numFirstWaitingPro: Int?
    let isPro: Bool?

    private enum CodingKeys: String, CodingKey {
        case code
        case msg
        case list
        case running
        case waiting
        case isPro = "is_pro"
        case numFirstWaiting = "num_first_waiting"
        case runningPro = "running_pro"
        case waitingPro = "waiting_pro"
        case numFirstWaitingPro = "num_first_waiting_pro"
    }
}

private struct TerminalConnectionResponse: Decodable {
    let code: Int
    let msg: String?
    let data: TerminalConnection?
}

private struct ErrorEnvelope: Decodable {
    let code: Int
    let msg: String?
}

private struct FileListResponse: Decodable {
    let code: Int
    let msg: String?
    let list: [RemoteFile]?
}

private struct FileDownloadResponse: Decodable {
    let code: Int
    let msg: String?
    let link: String?
}

private struct FileContentResponse: Decodable {
    let code: Int
    let msg: String?
    let content: String?
}

//
//  ScheduledTaskModels.swift
//  simpfun
//

import Foundation

/// 计划任务：`GET /api/ins/{id}/delaysend` 返回的列表项。
struct ScheduledTask: Decodable, Identifiable, Hashable {
    let id: Int
    let command: String
    /// 服务端返回的 UTC 时间字符串，如 `2026-12-30T16:00:00Z`。
    let scheduledTime: String
    let repeated: Bool
    /// 重复间隔，单位秒；不循环时为 0。
    let interval: Int

    /// 常用内置指令对应的展示名称。
    var commandDisplayName: String {
        switch command.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "<POWER_ON>":
            return "开机"
        case "<POWER_OFF>":
            return "关机"
        case "<RESTART>":
            return "重启"
        default:
            return command
        }
    }

    var commandSystemImage: String {
        switch command.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "<POWER_ON>":
            return "play.circle.fill"
        case "<POWER_OFF>":
            return "stop.circle.fill"
        case "<RESTART>":
            return "arrow.clockwise.circle.fill"
        default:
            return "terminal.fill"
        }
    }

    /// 将 UTC 时间解析为 `Date`，转为 UTC+08:00 展示。
    var scheduledDisplayTime: String {
        guard let date = ScheduledTaskTime.parseUTC(scheduledTime) else {
            return scheduledTime
        }
        return ScheduledTaskTime.displayFormatter.string(from: date)
    }

    var intervalDisplayText: String {
        guard repeated, interval > 0 else { return "" }
        if interval % 3600 == 0 {
            return "每 \(interval / 3600) 小时重复"
        }
        if interval % 60 == 0 {
            return "每 \(interval / 60) 分钟重复"
        }
        return "每 \(interval) 秒重复"
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case command
        case scheduledTime = "scheduled_time"
        case repeated
        case interval
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = ScheduledTaskDecoding.flexibleInt(container, .id)
        command = (try? container.decode(String.self, forKey: .command)) ?? ""
        scheduledTime = (try? container.decode(String.self, forKey: .scheduledTime)) ?? ""
        repeated = ScheduledTaskDecoding.flexibleBool(container, .repeated)
        interval = ScheduledTaskDecoding.flexibleInt(container, .interval)
    }
}

enum ScheduledTaskTime {
    /// 展示与服务端 `time` 参数统一使用 UTC+08:00。
    static let timeZone = TimeZone(secondsFromGMT: 8 * 3600) ?? .current

    /// 展示格式：`yyyy-MM-dd HH:mm`。
    static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    /// 提交给 `POST /api/ins/{id}/delaysend` 的 `time` 参数格式：`yyyy-MM-dd HH:mm`（UTC+08:00），
    /// 对应接口说明中的 `1970-01-01 00:00(UTC+08:00)`。
    static let apiFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private static let isoFormatterWithFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func parseUTC(_ value: String) -> Date? {
        if let date = isoFormatterWithFraction.date(from: value) {
            return date
        }
        return isoFormatter.date(from: value)
    }

    static func apiString(from date: Date) -> String {
        apiFormatter.string(from: date)
    }
}

private enum ScheduledTaskDecoding {
    static func flexibleInt<K: CodingKey>(
        _ container: KeyedDecodingContainer<K>,
        _ key: K
    ) -> Int {
        if let value = try? container.decode(Int.self, forKey: key) {
            return value
        }
        if let string = try? container.decode(String.self, forKey: key),
           let value = Int(string) {
            return value
        }
        if let double = try? container.decode(Double.self, forKey: key) {
            return Int(double)
        }
        return 0
    }

    static func flexibleBool<K: CodingKey>(
        _ container: KeyedDecodingContainer<K>,
        _ key: K
    ) -> Bool {
        if let value = try? container.decode(Bool.self, forKey: key) {
            return value
        }
        if let int = try? container.decode(Int.self, forKey: key) {
            return int != 0
        }
        if let string = try? container.decode(String.self, forKey: key) {
            return string == "true" || string == "1"
        }
        return false
    }
}

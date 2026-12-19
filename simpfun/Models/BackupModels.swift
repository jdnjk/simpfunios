//
//  BackupModels.swift
//  simpfun
//

import Foundation

struct InstanceBackup: Decodable, Hashable, Identifiable {
    let id: Int
    let status: Int
    let size: Int
    let validTime: Date?
    let tag: String
    let isWindows: Bool

    private enum CodingKeys: String, CodingKey {
        case id
        case status
        case size
        case tag
        case validTime = "valid_time"
        case isWindows = "is_windows"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = Self.int(container, .id)
        status = Self.int(container, .status)
        size = Self.int(container, .size)
        tag = (try? container.decodeIfPresent(String.self, forKey: .tag)) ?? ""
        if let raw = try? container.decodeIfPresent(String.self, forKey: .validTime) {
            validTime = ISO8601Date.parse(raw)
        } else {
            validTime = nil
        }
        if let value = try? container.decodeIfPresent(Bool.self, forKey: .isWindows) {
            isWindows = value
        } else if let value = try? container.decodeIfPresent(Int.self, forKey: .isWindows) {
            isWindows = value != 0
        } else {
            isWindows = false
        }
    }

    private static func int(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Int {
        if let value = try? container.decode(Int.self, forKey: key) {
            return value
        }
        if let string = try? container.decode(String.self, forKey: key),
           let value = Int(string) {
            return value
        }
        return 0
    }
}

struct InstanceRollbackTimes: Hashable {
    let times: [String]
    let msg: String?
}

struct RollbackTimeSlot: Identifiable, Hashable {
    let raw: String
    let date: Date?

    var id: String { raw }

    init(raw: String) {
        self.raw = raw
        self.date = ISO8601Date.parse(raw)
    }

    var displayText: String {
        guard let date else { return raw }
        return Self.formatter.string(from: date)
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        return formatter
    }()
}

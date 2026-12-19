//
//  ManagementModels.swift
//  simpfun
//

import Foundation

struct InstanceSFTPInfo: Decodable, Hashable {
    let ip: String
    let port: String
    let userName: String
    let password: String

    init(ip: String, port: String, userName: String, password: String) {
        self.ip = ip
        self.port = port
        self.userName = userName
        self.password = password
    }

    func replacingPassword(_ newPassword: String) -> InstanceSFTPInfo {
        InstanceSFTPInfo(ip: ip, port: port, userName: userName, password: newPassword)
    }

    private enum CodingKeys: String, CodingKey {
        case ip
        case port
        case userName = "user_name"
        case password
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ip = Self.flexibleString(container, forKey: .ip)
        port = Self.flexibleString(container, forKey: .port)
        userName = Self.flexibleString(container, forKey: .userName)
        password = Self.flexibleString(container, forKey: .password)
    }

    private static func flexibleString(
        _ container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> String {
        if let value = try? container.decode(String.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return String(value)
        }
        if let value = try? container.decode(Double.self, forKey: key) {
            return String(value)
        }
        return ""
    }
}

struct SFTPPasswordReset: Decodable, Hashable {
    let newPasswd: String

    private enum CodingKeys: String, CodingKey {
        case newPasswd = "new_passwd"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? container.decode(String.self, forKey: .newPasswd) {
            newPasswd = value
        } else if let value = try? container.decode(Int.self, forKey: .newPasswd) {
            newPasswd = String(value)
        } else {
            newPasswd = ""
        }
    }
}

struct InstanceDiamondPlan: Decodable, Hashable, Identifiable {
    let id: Int
    let pointDiscount: Int
    let diamond: Int
    let shopID: Int
    let grade: String
    let vendor: String
    let spec: String
    let isWindows: Bool
    let cpu: Int
    let ram: Int
    let disk: Int
    let originalPoint: Int
    let description: String?
    let traffic: Int

    var displayTitle: String {
        "\(grade) · \(vendor) · \(spec) · \(isWindows ? "Windows" : "Linux")"
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case diamond
        case grade
        case vendor
        case spec
        case cpu
        case ram
        case disk
        case traffic
        case description
        case pointDiscount = "point_discount"
        case shopID = "shop_id"
        case isWindows = "is_windows"
        case originalPoint = "original_point"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = Self.int(container, .id)
        pointDiscount = Self.int(container, .pointDiscount)
        diamond = Self.int(container, .diamond)
        shopID = Self.int(container, .shopID)
        cpu = Self.int(container, .cpu)
        ram = Self.int(container, .ram)
        disk = Self.int(container, .disk)
        originalPoint = Self.int(container, .originalPoint)
        traffic = Self.int(container, .traffic)
        grade = Self.string(container, .grade)
        vendor = Self.string(container, .vendor)
        spec = Self.string(container, .spec)
        description = try? container.decodeIfPresent(String.self, forKey: .description)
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

    private static func string(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> String {
        if let value = try? container.decode(String.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return String(value)
        }
        return ""
    }
}

struct InstanceDiamondPlanList: Hashable {
    let list: [InstanceDiamondPlan]
    let diamond: Int
}

enum InstanceTrafficAction: String, Hashable {
    case setResetCD = "set_reset_cd"
    case autoReset = "auto_reset"
    case manualReset = "manual_reset"
    case disableMoreTraffic = "disable_more_traffic"
    case enableMoreTraffic = "enable_more_traffic"
}

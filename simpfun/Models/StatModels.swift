//
//  StatModels.swift
//  simpfun
//

import Foundation

struct InstanceStatPoint: Decodable, Hashable, Identifiable {
    let uptime: Double
    let inBytes: Int
    let outBytes: Int
    let outRemainBytes: Int
    let cpuPercent: Double
    let memUsedBytes: Int
    let timestamp: Int

    var id: String {
        "\(timestamp)-\(uptime)"
    }

    var date: Date {
        Date(timeIntervalSince1970: TimeInterval(timestamp))
    }

    private enum CodingKeys: String, CodingKey {
        case uptime
        case inBytes = "in_bytes"
        case outBytes = "out_bytes"
        case outRemainBytes = "out_remain_bytes"
        case cpuPercent = "cpu_percent"
        case memUsedBytes = "mem_used_bytes"
        case timestamp = "create_time_timestamp"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uptime = Self.double(container, .uptime)
        inBytes = Self.int(container, .inBytes)
        outBytes = Self.int(container, .outBytes)
        outRemainBytes = Self.int(container, .outRemainBytes)
        cpuPercent = Self.double(container, .cpuPercent)
        memUsedBytes = Self.int(container, .memUsedBytes)
        timestamp = Self.int(container, .timestamp)
    }

    private static func double(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Double {
        if let value = try? container.decode(Double.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return Double(value)
        }
        if let string = try? container.decode(String.self, forKey: key),
           let value = Double(string) {
            return value
        }
        return 0
    }

    private static func int(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Int {
        if let value = try? container.decode(Int.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Double.self, forKey: key) {
            return Int(value)
        }
        if let string = try? container.decode(String.self, forKey: key),
           let value = Int(string) {
            return value
        }
        return 0
    }
}

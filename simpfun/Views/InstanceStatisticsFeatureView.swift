//
//  InstanceStatisticsFeatureView.swift
//  simpfun
//

import Charts
import SwiftUI

/// 功能 - 统计：按时间范围展示实例监控折线图。
struct InstanceStatisticsFeatureView: View {
    let serverID: Int

    @Environment(AppModel.self) private var model

    @State private var points: [InstanceStatPoint] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var errorMessage: String?
    @State private var range: StatRange = .hour1
    @State private var customStart = Date().addingTimeInterval(-6 * 3600)
    @State private var customEnd = Date()
    @State private var hasInitializedCustomRange = false

    private enum StatRange: Hashable, CaseIterable {
        case hour1
        case hour12
        case days3
        case custom

        var title: String {
            switch self {
            case .hour1:
                return "1 时"
            case .hour12:
                return "12 时"
            case .days3:
                return "3 天"
            case .custom:
                return "自定义"
            }
        }

        var interval: TimeInterval? {
            switch self {
            case .hour1:
                return 3600
            case .hour12:
                return 12 * 3600
            case .days3:
                return 3 * 24 * 3600
            case .custom:
                return nil
            }
        }
    }

    var body: some View {
        Group {
            if points.isEmpty {
                if isLoading {
                    ProgressView("正在加载统计数据…")
                } else if let errorMessage {
                    ContentUnavailableView {
                        Label("无法加载统计数据", systemImage: "chart.xyaxis.line")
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
                        "暂无统计数据",
                        systemImage: "chart.xyaxis.line",
                        description: Text("当前实例暂时没有可展示的统计记录。")
                    )
                } else {
                    ProgressView()
                }
            } else {
                content
            }
        }
        .task {
            await load()
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("时间范围", selection: $range) {
                    ForEach(StatRange.allCases, id: \.self) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                if range == .custom {
                    customRangeCard
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                if !(range == .custom && customStart >= customEnd) {
                    if filteredPoints.isEmpty {
                        emptyRangeCard
                    } else {
                        MetricChartCard(
                            title: "CPU 使用率",
                            systemImage: "cpu",
                            color: .blue,
                            samples: cpuSamples,
                            format: .percent,
                            axisFormatter: xAxisFormatter
                        )

                        MetricChartCard(
                            title: "内存使用",
                            systemImage: "memorychip",
                            color: .purple,
                            samples: memorySamples,
                            format: .bytes,
                            axisFormatter: xAxisFormatter
                        )

                        NetworkChartCard(samples: networkSamples, axisFormatter: xAxisFormatter)

                        MetricChartCard(
                            title: "剩余流量（出站）",
                            systemImage: "internaldrive",
                            color: .green,
                            samples: remainSamples,
                            format: .bytes,
                            axisFormatter: xAxisFormatter
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await load(force: true)
        }
    }

    /// 根据所选时间范围选择足够短的 X 轴标签格式，避免标签在卡片边缘被截断。
    private var xAxisFormatter: DateFormatter {
        switch range {
        case .hour1:
            return hourMinuteAxisFormatter
        case .hour12:
            return dayHourMinuteAxisFormatter
        case .days3:
            return monthDayAxisFormatter
        case .custom:
            return statAxisFormatter
        }
    }

    private var customRangeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker(
                "开始时间",
                selection: $customStart,
                displayedComponents: [.date, .hourAndMinute]
            )

            Divider()

            DatePicker(
                "结束时间",
                selection: $customEnd,
                displayedComponents: [.date, .hourAndMinute]
            )

            if customStart >= customEnd {
                Label("开始时间必须早于结束时间。", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .font(.subheadline)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var emptyRangeCard: some View {
        ContentUnavailableView(
            "所选时间范围内暂无数据",
            systemImage: "chart.xyaxis.line",
            description: Text("请调整时间范围后重试。")
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Data

    private var filteredPoints: [InstanceStatPoint] {
        guard !points.isEmpty else { return [] }

        if let interval = range.interval {
            let reference = points.last?.date ?? Date()
            let start = reference.addingTimeInterval(-interval)
            return points.filter { $0.date >= start && $0.date <= reference }
        }

        guard customStart < customEnd else { return [] }
        return points.filter { $0.date >= customStart && $0.date <= customEnd }
    }

    private var cpuSamples: [ChartSample] {
        filteredPoints.map {
            ChartSample(id: "cpu-\($0.id)", date: $0.date, value: $0.cpuPercent)
        }
    }

    private var memorySamples: [ChartSample] {
        filteredPoints.map {
            ChartSample(id: "mem-\($0.id)", date: $0.date, value: Double($0.memUsedBytes))
        }
    }

    private var remainSamples: [ChartSample] {
        filteredPoints.map {
            ChartSample(id: "remain-\($0.id)", date: $0.date, value: Double($0.outRemainBytes))
        }
    }

    private var networkSamples: [NetworkChartSample] {
        filteredPoints.flatMap { point in
            [
                NetworkChartSample(
                    id: "in-\(point.id)",
                    date: point.date,
                    direction: "入站",
                    value: Double(point.inBytes)
                ),
                NetworkChartSample(
                    id: "out-\(point.id)",
                    date: point.date,
                    direction: "出站",
                    value: Double(point.outBytes)
                )
            ]
        }
    }

    private func load(force: Bool = false) async {
        guard (force || !hasLoaded) && !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            points = try await model.loadInstanceStats(serverID: serverID)
            errorMessage = nil
            hasLoaded = true
            initializeCustomRangeIfNeeded()
        } catch let error as APIError {
            errorMessage = error.message
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func initializeCustomRangeIfNeeded() {
        guard !hasInitializedCustomRange,
              let first = points.first,
              let last = points.last else {
            return
        }
        customStart = first.date
        customEnd = max(last.date, first.date.addingTimeInterval(60))
        hasInitializedCustomRange = true
    }
}

// MARK: - Chart models & helpers

private struct ChartSample: Identifiable {
    let id: String
    let date: Date
    let value: Double
}

private struct NetworkChartSample: Identifiable {
    let id: String
    let date: Date
    let direction: String
    let value: Double
}

private enum StatValueFormat {
    case percent
    case bytes
}

private func statFormatted(_ value: Double, format: StatValueFormat) -> String {
    switch format {
    case .percent:
        return String(format: "%.2f%%", value)
    case .bytes:
        return bytesText(value)
    }
}

private func bytesText(_ value: Double) -> String {
    ByteCountFormatter.string(
        fromByteCount: Int64(max(0, value)),
        countStyle: .file
    )
}

private let statAxisFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "MM/dd HH:mm"
    return formatter
}()

/// 1 小时范围内：只显示时分，避免标签过宽被截断。
private let hourMinuteAxisFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "HH:mm"
    return formatter
}()

/// 12 小时范围内：显示「日 时:分」。
private let dayHourMinuteAxisFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "dd日 HH:mm"
    return formatter
}()

/// 3 天范围内：只显示「月/日」。
private let monthDayAxisFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "MM/dd"
    return formatter
}()

private func chartYDomain(_ values: [Double]) -> ClosedRange<Double> {
    guard let maxValue = values.max(),
          let minValue = values.min(),
          maxValue > 0 else {
        return 0...1
    }

    if minValue > 0, (maxValue - minValue) < maxValue * 0.2 {
        let padding = max((maxValue - minValue) * 0.75, maxValue * 0.05)
        let lower = max(0, minValue - padding)
        let upper = maxValue + padding
        return lower...upper
    }

    return 0...(maxValue * 1.1)
}

// MARK: - Chart cards

private struct MetricChartCard: View {
    let title: String
    let systemImage: String
    let color: Color
    let samples: [ChartSample]
    let format: StatValueFormat
    let axisFormatter: DateFormatter

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(title, systemImage: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 8)

                if let latest = samples.last {
                    Text(verbatim: statFormatted(latest.value, format: format))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(color)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                }
            }

            Chart {
                ForEach(samples) { sample in
                    AreaMark(
                        x: .value("时间", sample.date),
                        y: .value(title, sample.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [color.opacity(0.25), color.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("时间", sample.date),
                        y: .value(title, sample.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2))

                    if samples.count == 1 {
                        PointMark(
                            x: .value("时间", sample.date),
                            y: .value(title, sample.value)
                        )
                        .foregroundStyle(color)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .chartYScale(domain: chartYDomain(samples.map(\.value)))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(verbatim: axisFormatter.string(from: date))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let raw = value.as(Double.self) {
                            Text(verbatim: statFormatted(raw, format: format))
                        }
                    }
                }
            }
            .frame(height: 180)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct NetworkChartCard: View {
    let samples: [NetworkChartSample]
    let axisFormatter: DateFormatter

    private var latestIn: Double? {
        samples.last(where: { $0.direction == "入站" })?.value
    }

    private var latestOut: Double? {
        samples.last(where: { $0.direction == "出站" })?.value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Label("网络流量（累计）", systemImage: "arrow.up.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                if let latestIn, let latestOut {
                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.blue)
                                .frame(width: 6, height: 6)
                            Text(verbatim: "入站 \(bytesText(latestIn))")
                                .monospacedDigit()
                        }

                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6, height: 6)
                            Text(verbatim: "出站 \(bytesText(latestOut))")
                                .monospacedDigit()
                        }

                        Spacer(minLength: 0)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
            }

            Chart {
                ForEach(samples) { sample in
                    LineMark(
                        x: .value("时间", sample.date),
                        y: .value("流量", sample.value)
                    )
                    .foregroundStyle(by: .value("方向", sample.direction))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2))

                    if samples.count <= 2 {
                        PointMark(
                            x: .value("时间", sample.date),
                            y: .value("流量", sample.value)
                        )
                        .foregroundStyle(by: .value("方向", sample.direction))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .chartForegroundStyleScale(["入站": Color.blue, "出站": Color.orange])
            .chartLegend(position: .top, alignment: .leading)
            .chartYScale(domain: chartYDomain(samples.map(\.value)))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(verbatim: axisFormatter.string(from: date))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let raw = value.as(Double.self) {
                            Text(verbatim: bytesText(raw))
                        }
                    }
                }
            }
            .frame(height: 180)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

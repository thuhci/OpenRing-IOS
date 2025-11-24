//
//  HistoryView.swift
//  OpenRing-iOS
//
//  完全对齐 Android HistoryViewActivity.java
//  历史数据查看界面：显示过去7天的趋势图和详细记录
//

import SwiftUI
import DGCharts
import Combine

/// 历史数据查看界面（对齐Android HistoryViewActivity line 1-285）
struct HistoryView: View {
    @StateObject private var viewModel = HistoryViewModel()
    @Environment(\.presentationMode) var presentationMode

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 标题栏
                HStack {
                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16))
                            Text("Back")
                                .font(.system(size: 16))
                        }
                        .foregroundColor(Color.primary)
                    }
                    Spacer()
                    Text("History")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Color.textPrimary)
                    Spacer()
                    Color.clear.frame(width: 60) // 占位符保持标题居中
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                // Week Overview Charts（对齐Android line 48-66, 121-124）
                WeekOverviewSection(viewModel: viewModel)

                // Daily Records List（对齐Android line 67-73, 81-127）
                DailyRecordsSection(viewModel: viewModel)
            }
            .padding(.bottom, 16)
        }
        .navigationBarHidden(true)
        .onAppear {
            viewModel.loadHistory()
        }
    }
}

// MARK: - Week Overview Section（对齐Android line 48-66）
struct WeekOverviewSection: View {
    @ObservedObject var viewModel: HistoryViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("Past 7 Days Overview")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                // HR Chart
                VStack(alignment: .leading, spacing: 4) {
                    Text("Heart Rate (BPM)")
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)
                    SimpleLineChartView(data: viewModel.weekHrData, color: .red, height: 80)
                }

                // BP Chart (Dual Line)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Blood Pressure (SYS/DIA mmHg)")
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)
                    DualLineChartView(
                        data1: viewModel.weekBpSysData,
                        data2: viewModel.weekBpDiaData,
                        color1: .red,
                        color2: .orange,
                        height: 80
                    )
                }

                // SpO2 Chart
                VStack(alignment: .leading, spacing: 4) {
                    Text("Blood Oxygen (%)")
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)
                    SimpleLineChartView(data: viewModel.weekSpo2Data, color: .blue, height: 80)
                }

                // RR Chart
                VStack(alignment: .leading, spacing: 4) {
                    Text("Respiration Rate (brpm)")
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)
                    SimpleLineChartView(data: viewModel.weekRrData, color: .purple, height: 80)
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Daily Records Section（对齐Android line 67-73）
struct DailyRecordsSection: View {
    @ObservedObject var viewModel: HistoryViewModel

    var body: some View {
        VStack(spacing: 12) {
            ForEach(viewModel.dayItems) { dayItem in
                DayCard(dayItem: dayItem, viewModel: viewModel)
            }
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Day Card（对齐Android ViewHolder line 162-283）
struct DayCard: View {
    let dayItem: DayItem
    @ObservedObject var viewModel: HistoryViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                // Header（对齐Android line 207-253）
                Button(action: {
                    if !dayItem.records.isEmpty {
                        viewModel.toggleExpand(for: dayItem.id)
                    }
                }) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(displayDate)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(Color.textPrimary)
                            Spacer()
                            if !dayItem.records.isEmpty {
                                Image(systemName: dayItem.isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 14))
                                    .foregroundColor(Color.textSecondary)
                            }
                        }

                        if dayItem.records.isEmpty {
                            Text("No records")
                                .font(.system(size: 14))
                                .foregroundColor(Color.textSecondary)
                        } else {
                            Text(averageText)
                                .font(.system(size: 12))
                                .foregroundColor(Color.textSecondary)
                        }
                    }
                }
                .buttonStyle(PlainButtonStyle())

                // Details（对齐Android line 240-254, 256-282）
                if dayItem.isExpanded && !dayItem.records.isEmpty {
                    VStack(spacing: 12) {
                        // HR Chart
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Heart Rate (BPM)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color.textSecondary)
                            SimpleLineChartView(data: hrData, color: .red, height: 80)
                        }

                        // BP Chart
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Blood Pressure (SYS/DIA mmHg)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color.textSecondary)
                            DualLineChartView(
                                data1: bpSysData,
                                data2: bpDiaData,
                                color1: .red,
                                color2: .orange,
                                height: 80
                            )
                        }

                        // SpO2 Chart
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Blood Oxygen (%)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color.textSecondary)
                            SimpleLineChartView(data: spo2Data, color: .blue, height: 80)
                        }

                        // RR Chart
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Respiration Rate (brpm)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color.textSecondary)
                            SimpleLineChartView(data: rrData, color: .purple, height: 80)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    // 计算属性（对齐Android line 208-233）
    private var displayDate: String {
        if dayItem.date == VitalSignsHistoryManager.getTodayDate() {
            return "\(dayItem.date) (Today)"
        }
        return dayItem.date
    }

    private var averageText: String {
        guard let avg = VitalSignsHistoryManager.calculateAverage(dayItem.records) else {
            return "No valid data"
        }
        return String(format: "%d measurements - Average: HR=%d BP=%d/%d SpO2=%d%% RR=%d",
                     dayItem.records.count,
                     avg.hr, avg.bp_sys, avg.bp_dia, avg.spo2, avg.rr)
    }

    // 提取图表数据（对齐Android line 256-282）
    private var hrData: [Int] {
        dayItem.records.map { $0.hr }.filter { $0 > 0 }
    }

    private var bpSysData: [Int] {
        dayItem.records.map { $0.bp_sys }.filter { $0 > 0 }
    }

    private var bpDiaData: [Int] {
        dayItem.records.map { $0.bp_dia }.filter { $0 > 0 }
    }

    private var spo2Data: [Int] {
        dayItem.records.map { $0.spo2 }.filter { $0 > 0 }
    }

    private var rrData: [Int] {
        dayItem.records.map { $0.rr }.filter { $0 > 0 }
    }
}

// MARK: - HistoryViewModel（对齐Android line 76-128）
class HistoryViewModel: ObservableObject {
    @Published var dayItems: [DayItem] = []
    @Published var weekHrData: [Int] = []
    @Published var weekBpSysData: [Int] = []
    @Published var weekBpDiaData: [Int] = []
    @Published var weekSpo2Data: [Int] = []
    @Published var weekRrData: [Int] = []

    private let historyManager = VitalSignsHistoryManager()

    func loadHistory() {
        // 获取过去7天的数据（对齐Android line 78）
        let weekData = historyManager.getRecordsForPastWeek()

        // 准备日期列表（降序排列，对齐Android line 81-84）
        var items: [DayItem] = []
        let calendar = Calendar.current
        var date = Date()

        // 周概览数据列表（反序以显示从旧到新，对齐Android line 86-90）
        var weekHr: [Int] = []
        var weekBpSys: [Int] = []
        var weekBpDia: [Int] = []
        var weekSpo2: [Int] = []
        var weekRr: [Int] = []

        // 遍历过去7天（对齐Android line 92-117）
        for _ in 0..<7 {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: date)

            let records = weekData[dateString] ?? []

            let item = DayItem(
                id: dateString,
                date: dateString,
                records: records,
                isExpanded: false
            )
            items.append(item)

            // 计算当天平均值用于周概览（对齐Android line 104-114）
            if !records.isEmpty {
                if let avg = VitalSignsHistoryManager.calculateAverage(records) {
                    // 过滤掉0值，避免显示无效数据
                    if avg.hr > 0 { weekHr.insert(avg.hr, at: 0) }
                    if avg.bp_sys > 0 { weekBpSys.insert(avg.bp_sys, at: 0) }
                    if avg.bp_dia > 0 { weekBpDia.insert(avg.bp_dia, at: 0) }
                    if avg.spo2 > 0 { weekSpo2.insert(avg.spo2, at: 0) }
                    if avg.rr > 0 { weekRr.insert(avg.rr, at: 0) }
                }
            }

            date = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        }

        // 更新数据（对齐Android line 120-127）
        DispatchQueue.main.async {
            self.dayItems = items
            self.weekHrData = weekHr
            self.weekBpSysData = weekBpSys
            self.weekBpDiaData = weekBpDia
            self.weekSpo2Data = weekSpo2
            self.weekRrData = weekRr
        }
    }

    func toggleExpand(for id: String) {
        if let index = dayItems.firstIndex(where: { $0.id == id }) {
            dayItems[index].isExpanded.toggle()
        }
    }
}

// MARK: - DayItem Model（对齐Android line 130-134）
struct DayItem: Identifiable {
    let id: String
    let date: String
    var records: [VitalSignsRecord]
    var isExpanded: Bool
}

// MARK: - Simple Line Chart（完全对齐Android PlotView实现）
struct SimpleLineChartView: View {
    let data: [Int]
    let color: Color
    let height: CGFloat

    var body: some View {
        if data.isEmpty {
            Text("No data")
                .font(.system(size: 12))
                .foregroundColor(Color.textSecondary)
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .background(Color.background.opacity(0.3))
                .cornerRadius(8)
        } else {
            ZStack(alignment: .leading) {
                Canvas { context, size in
                    // 布局参数（对齐Android PlotView line 22, 199-201）
                    let axisPadding: CGFloat = 35
                    let labelPadding: CGFloat = 60  // 为Y轴标签留出空间
                    let rightPadding: CGFloat = 20  // 右侧预留空间防止标签截断
                    let axisWidth = size.width - axisPadding - labelPadding - rightPadding
                    let axisHeight = size.height - 2 * axisPadding  // 使用size.height而不是height参数

                    let maxValue = data.max() ?? 1
                    let minValue = data.min() ?? 0
                    var actualMaxValue = maxValue
                    var actualMinValue = minValue

                    // 动态调整Y轴范围（对齐Android line 185-191）
                    let minYRange = 10
                    if (maxValue - minValue) < minYRange {
                        let range = minYRange - (maxValue - minValue)
                        actualMaxValue += range
                        actualMinValue -= range
                    }

                    let yScale = axisHeight / CGFloat(actualMaxValue - actualMinValue)

                    // 计算数据点坐标
                    let effectiveSize = max(data.count, 2)
                    var points: [(x: CGFloat, y: CGFloat, value: Int)] = []

                    for (index, value) in data.enumerated() {
                        let x = axisPadding + labelPadding + CGFloat(index) * (axisWidth / CGFloat(effectiveSize - 1))
                        let y = size.height - axisPadding - CGFloat(value - actualMinValue) * yScale
                        points.append((x: x, y: y, value: value))
                    }

                    // 绘制折线（对齐Android line 278-287）
                    var path = Path()
                    for (index, point) in points.enumerated() {
                        if index == 0 {
                            path.move(to: CGPoint(x: point.x, y: point.y))
                        } else {
                            path.addLine(to: CGPoint(x: point.x, y: point.y))
                        }
                    }
                    context.stroke(path, with: .color(color), lineWidth: 2)

                    // 绘制数据点和数值标签（对齐Android line 289-305）
                    for point in points {
                        // 绘制数据点圆圈
                        let circlePath = Path(ellipseIn: CGRect(
                            x: point.x - 4,
                            y: point.y - 4,
                            width: 8,
                            height: 8
                        ))
                        context.fill(circlePath, with: .color(color))

                        // 绘制数值标签，智能调整位置避免超出边界（对齐Android line 297-303）
                        var labelY = point.y - 10
                        if labelY < axisPadding + 5 {
                            // 标签会超出顶部，移到点下方
                            labelY = point.y + 20
                        }

                        let valueText = Text("\(point.value)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(color)
                        context.draw(context.resolve(valueText), at: CGPoint(x: point.x, y: labelY))
                    }
                }

                // Y轴刻度标签放在最上层（确保可见）
                YAxisLabelsView(data: data)
                    .allowsHitTesting(false)  // 允许点击穿透到下层
            }
            .frame(height: height)
            .background(Color.background.opacity(0.3))
            .cornerRadius(8)
        }
    }
}

// MARK: - Dual Line Chart（完全对齐Android PlotView双线模式）
struct DualLineChartView: View {
    let data1: [Int]
    let data2: [Int]
    let color1: Color
    let color2: Color
    let height: CGFloat

    var body: some View {
        if data1.isEmpty && data2.isEmpty {
            Text("No data")
                .font(.system(size: 12))
                .foregroundColor(Color.textSecondary)
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .background(Color.background.opacity(0.3))
                .cornerRadius(8)
        } else {
            ZStack(alignment: .leading) {
                Canvas { context, size in
                    // 布局参数（对齐Android PlotView line 22, 199-201）
                    let axisPadding: CGFloat = 35
                    let labelPadding: CGFloat = 60  // 为Y轴标签留出空间
                    let axisWidth = size.width - axisPadding - labelPadding
                    let axisHeight = size.height - 2 * axisPadding  // 使用size.height而不是height参数

                    // 计算两条线的共同Y轴范围（对齐Android line 163-182）
                    var maxY = Int.min
                    var minY = Int.max

                    for value in data1 {
                        maxY = max(maxY, value)
                        minY = min(minY, value)
                    }

                    for value in data2 {
                        maxY = max(maxY, value)
                        minY = min(minY, value)
                    }

                    // 动态调整Y轴范围（对齐Android line 185-191）
                    let minYRange = 10
                    if (maxY - minY) < minYRange {
                        let range = minYRange - (maxY - minY)
                        maxY += range
                        minY -= range
                    }

                    // 打印调试信息
                    print("=== DualLineChart Debug ===")
                    print("data1 (SYS): \(data1)")
                    print("data2 (DIA): \(data2)")
                    print("maxY: \(maxY), minY: \(minY)")
                    print("size.height: \(size.height), axisPadding: \(axisPadding)")
                    print("axisHeight: \(axisHeight)")

                    let yScale = axisHeight / CGFloat(maxY - minY)
                    print("yScale: \(yScale)")

                    // 绘制第一条线 - SYS收缩压（对齐Android line 278-307）
                    if !data1.isEmpty {
                        let dataSize = data1.count
                        let effectiveSize = max(dataSize, 2)
                        var points: [(x: CGFloat, y: CGFloat, value: Int)] = []

                        for i in 0..<data1.count {
                            let value = data1[i]
                            let x = axisPadding + labelPadding + CGFloat(i) * (axisWidth / CGFloat(effectiveSize - 1))
                            let y = size.height - axisPadding - CGFloat(value - minY) * yScale
                            points.append((x: x, y: y, value: value))
                            print("SYS[\(i)]: value=\(value), y=\(y)")
                        }

                        // 绘制折线
                        var path = Path()
                        for (index, point) in points.enumerated() {
                            if index == 0 {
                                path.move(to: CGPoint(x: point.x, y: point.y))
                            } else {
                                path.addLine(to: CGPoint(x: point.x, y: point.y))
                            }
                        }
                        context.stroke(path, with: .color(color1), lineWidth: 3)

                        // 绘制数据点和数值标签（对齐Android line 289-305）
                        for point in points {
                            // 数据点圆圈
                            let circlePath = Path(ellipseIn: CGRect(
                                x: point.x - 5,
                                y: point.y - 5,
                                width: 10,
                                height: 10
                            ))
                            context.fill(circlePath, with: .color(color1))

                            // SYS标签位置：点上方10像素（对齐Android line 297）
                            var labelY = point.y - 10
                            // 边界检测（对齐Android line 298-303）
                            if labelY < axisPadding + 5 {  // 标签会超出顶部
                                labelY = point.y + 20  // 移到点下方
                            }

                            let valueText = Text("\(point.value)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(color1)
                            context.draw(context.resolve(valueText), at: CGPoint(x: point.x, y: labelY))
                        }
                    }

                    // 绘制第二条线 - DIA舒张压（对齐Android line 310-377）
                    if !data2.isEmpty {
                        let dataSize2 = data2.count
                        let effectiveSize2 = max(dataSize2, 2)
                        var points: [(x: CGFloat, y: CGFloat, value: Int)] = []

                        for i in 0..<data2.count {
                            let value = data2[i]
                            let x = axisPadding + labelPadding + CGFloat(i) * (axisWidth / CGFloat(effectiveSize2 - 1))
                            let y = size.height - axisPadding - CGFloat(value - minY) * yScale
                            points.append((x: x, y: y, value: value))
                            print("DIA[\(i)]: value=\(value), y=\(y)")
                        }

                        // 绘制折线
                        var path = Path()
                        for (index, point) in points.enumerated() {
                            if index == 0 {
                                path.move(to: CGPoint(x: point.x, y: point.y))
                            } else {
                                path.addLine(to: CGPoint(x: point.x, y: point.y))
                            }
                        }
                        context.stroke(path, with: .color(color2), lineWidth: 3)

                        // 绘制数据点和数值标签（对齐Android line 358-374）
                        for point in points {
                            // 数据点圆圈
                            let circlePath = Path(ellipseIn: CGRect(
                                x: point.x - 5,
                                y: point.y - 5,
                                width: 10,
                                height: 10
                            ))
                            context.fill(circlePath, with: .color(color2))

                            // DIA标签位置：点下方25像素（对齐Android line 366）
                            var labelY = point.y + 25
                            // 边界检测（对齐Android line 367-372）
                            if labelY > size.height - axisPadding {  // 标签会超出底部
                                labelY = size.height - axisPadding - 5  // 固定在底部边界内
                            }
                            if labelY < axisPadding + 20 {  // 标签会超出顶部
                                labelY = axisPadding + 20  // 固定在顶部边界内
                            }

                            let valueText = Text("\(point.value)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(color2)
                            context.draw(context.resolve(valueText), at: CGPoint(x: point.x, y: labelY))
                        }
                    }
                }

                // Y轴刻度标签放在最上层（确保可见）
                YAxisLabelsDualView(data1: data1, data2: data2)
                    .allowsHitTesting(false)  // 允许点击穿透到下层
            }
            .frame(height: height)
            .background(Color.background.opacity(0.3))
            .cornerRadius(8)
        }
    }
}

// MARK: - Y轴标签辅助View（单线图表）
struct YAxisLabelsView: View {
    let data: [Int]

    var body: some View {
        let maxValue = data.max() ?? 1
        let minValue = data.min() ?? 0
        let minYRange = 10

        let actualMaxValue = (maxValue - minValue) < minYRange ? maxValue + (minYRange - (maxValue - minValue)) : maxValue
        let actualMinValue = (maxValue - minValue) < minYRange ? minValue - (minYRange - (maxValue - minValue)) : minValue
        let midValue = (actualMaxValue + actualMinValue) / 2

        VStack {
            Spacer()
                .frame(height: 35)

            HStack(spacing: 0) {
                Text("\(actualMaxValue)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(width: 50, alignment: .trailing)
                    .padding(.trailing, 5)
                Spacer()
            }

            Spacer()

            HStack(spacing: 0) {
                Text("\(midValue)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(width: 50, alignment: .trailing)
                    .padding(.trailing, 5)
                Spacer()
            }

            Spacer()

            HStack(spacing: 0) {
                Text("\(actualMinValue)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(width: 50, alignment: .trailing)
                    .padding(.trailing, 5)
                Spacer()
            }

            Spacer()
                .frame(height: 35)
        }
    }
}

// MARK: - Y轴标签辅助View（双线图表）
struct YAxisLabelsDualView: View {
    let data1: [Int]
    let data2: [Int]

    // 计算Y轴范围（完全对齐Canvas中的计算逻辑，Android line 163-191）
    private var yAxisRange: (maxY: Int, minY: Int, midValue: Int) {
        var maxY = Int.min
        var minY = Int.max

        for value in data1 {
            maxY = max(maxY, value)
            minY = min(minY, value)
        }

        for value in data2 {
            maxY = max(maxY, value)
            minY = min(minY, value)
        }

        // 动态调整Y轴范围
        let minYRange = 10
        if (maxY - minY) < minYRange {
            let range = minYRange - (maxY - minY)
            maxY += range
            minY -= range
        }

        let midValue = (maxY + minY) / 2
        return (maxY, minY, midValue)
    }

    var body: some View {
        let range = yAxisRange

        VStack {
            Spacer()
                .frame(height: 35)

            HStack(spacing: 0) {
                Text("\(range.maxY)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(width: 50, alignment: .trailing)
                    .padding(.trailing, 5)
                Spacer()
            }

            Spacer()

            HStack(spacing: 0) {
                Text("\(range.midValue)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(width: 50, alignment: .trailing)
                    .padding(.trailing, 5)
                Spacer()
            }

            Spacer()

            HStack(spacing: 0) {
                Text("\(range.minY)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(width: 50, alignment: .trailing)
                    .padding(.trailing, 5)
                Spacer()
            }

            Spacer()
                .frame(height: 35)
        }
    }
}

#Preview {
    HistoryView()
}

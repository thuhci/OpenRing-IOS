//
//  RealtimeChartView.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  实时数据图表 - 使用DGCharts复刻Android PlotView
//

import SwiftUI
import DGCharts

/// 实时数据图表组件
struct RealtimeChartView: UIViewRepresentable {
    @Binding var dataPoints: [Double]
    var title: String
    var lineColor: UIColor
    var maxDataPoints: Int = 5120  // 默认缓冲区大小（对齐Android bufferSize的10倍）

    func makeUIView(context: Context) -> LineChartView {
        let chartView = LineChartView()

        // 基础配置
        chartView.backgroundColor = .clear
        chartView.legend.enabled = false
        chartView.chartDescription.enabled = false

        // 对齐Android：禁用缩放和拖动，显示完整数据
        chartView.setScaleEnabled(false)
        chartView.pinchZoomEnabled = false
        chartView.doubleTapToZoomEnabled = false
        chartView.dragEnabled = false

        // 关键：重置所有缩放，确保显示所有数据（对齐Android PlotView）
        chartView.resetZoom()
        chartView.fitScreen()

        // X轴配置
        chartView.xAxis.labelPosition = .bottom
        chartView.xAxis.drawGridLinesEnabled = true
        chartView.xAxis.gridColor = UIColor(white: 0.5, alpha: 0.2)
        chartView.xAxis.labelTextColor = .gray
        chartView.xAxis.labelFont = .systemFont(ofSize: 10)
        chartView.xAxis.granularityEnabled = false  // 允许显示所有标签

        // 左Y轴配置
        chartView.leftAxis.drawGridLinesEnabled = true
        chartView.leftAxis.gridColor = UIColor(white: 0.5, alpha: 0.2)
        chartView.leftAxis.labelTextColor = .gray
        chartView.leftAxis.labelFont = .systemFont(ofSize: 10)

        // 右Y轴禁用
        chartView.rightAxis.enabled = false

        // 触摸事件禁用
        chartView.isUserInteractionEnabled = false

        return chartView
    }

    func updateUIView(_ uiView: LineChartView, context: Context) {
        // 避免空数据导致CGAffineTransformInvert错误
        guard !dataPoints.isEmpty else {
            uiView.data = nil
            return
        }

        var entries: [ChartDataEntry] = []

        // 转换数据点为图表Entry
        for (index, value) in dataPoints.enumerated() {
            entries.append(ChartDataEntry(x: Double(index), y: value))
        }

        let dataSet = LineChartDataSet(entries: entries, label: title)

        // 线条样式
        dataSet.setColor(lineColor)
        dataSet.lineWidth = 1.5
        dataSet.drawCirclesEnabled = false  // 不绘制数据点圆圈
        dataSet.drawValuesEnabled = false   // 不显示数值

        // 填充样式
        dataSet.drawFilledEnabled = false
        dataSet.mode = .linear  // 线性模式

        let data = LineChartData(dataSet: dataSet)
        uiView.data = data

        // 自动缩放Y轴
        uiView.leftAxis.resetCustomAxisMin()
        uiView.leftAxis.resetCustomAxisMax()

        // 关键：确保显示所有累积的数据点，不自动缩放到部分数据（对齐Android PlotView）
        // 显示实际的数据点数量，而不是滚动窗口
        uiView.fitScreen()

        // 确保X轴范围能容纳所有数据
        let dataCount = Double(dataPoints.count)
        if dataCount > 0 {
            uiView.setVisibleXRangeMaximum(max(dataCount, Double(maxDataPoints)))
            uiView.setVisibleXRangeMinimum(1)
            // 重置zoom确保显示完整数据范围
            uiView.zoom(scaleX: 1.0, scaleY: 1.0, x: 0, y: 0)
        }

        // 动画效果（首次加载）
        if !context.coordinator.hasAnimated {
            uiView.animate(xAxisDuration: 0.3)
            context.coordinator.hasAnimated = true
        } else {
            uiView.notifyDataSetChanged()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator {
        var hasAnimated = false
    }
}

/// SwiftUI预览
#Preview {
    struct PreviewWrapper: View {
        @State private var data: [Double] = (0..<100).map { _ in Double.random(in: -1000...1000) }

        var body: some View {
            VStack {
                Text("PPG Green")
                    .font(.caption)
                RealtimeChartView(
                    dataPoints: $data,
                    title: "PPG Green",
                    lineColor: .green
                )
                .frame(height: 150)
                .padding()
            }
        }
    }

    return PreviewWrapper()
}

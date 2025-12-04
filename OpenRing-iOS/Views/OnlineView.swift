//
//  OnlineView.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  复刻自 Android activity_main.xml - Online部分
//

import SwiftUI

struct OnlineView: View {
    @ObservedObject var viewModel: MainTabViewModel
    @State private var measurementDuration = "30"
    @State private var showHistory = false
    @State private var showModelSelection = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    // 标题
                    HStack(spacing: 8) {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 20))
                            .foregroundColor(Color.primary)

                        Text("Online Measurement")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(Color.textPrimary)

                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)

                    // 测量控制卡片
                    MeasurementControlCard(
                        viewModel: viewModel,
                        measurementDuration: $measurementDuration,
                        showModelSelection: $showModelSelection
                    )

                    // 实时生命体征卡片
                    RealTimeVitalSignsCard(viewModel: viewModel)

                    // 血压和血氧卡片
                    BPAndSpO2Card(viewModel: viewModel)

                    // PPG数据图表卡片（3通道）
                    PPGChartsCard(viewModel: viewModel)

                    // 加速度计图表卡片（3轴）
                    AccelerometerChartsCard(viewModel: viewModel)

                    // 陀螺仪图表卡片（3轴）
                    GyroscopeChartsCard(viewModel: viewModel)

                    // 温度图表卡片（3通道）
                    TemperatureChartsCard(viewModel: viewModel)

                    // 历史记录卡片（对齐Android line 1388-1429）
                    HistoryRecordCard(showHistory: $showHistory)
                }
                .padding(.bottom, 16)
            }
            .onTapGesture {
                // ✅ 点击空白区域收起键盘
                hideKeyboard()
            }
            .background(
                NavigationLink(
                    destination: HistoryView(),
                    isActive: $showHistory
                ) {
                    EmptyView()
                }
                .hidden()
            )
            .sheet(isPresented: $showModelSelection) {
                ModelSelectionView(config: viewModel.getCurrentModelConfig()) { newConfig in
                    viewModel.applyModelConfig(newConfig)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - Measurement Control Card
struct MeasurementControlCard: View {
    @ObservedObject var viewModel: MainTabViewModel
    @Binding var measurementDuration: String
    @Binding var showModelSelection: Bool

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("Measurement Settings")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                Text("Measurement Duration (seconds)")
                    .font(.system(size: 14))
                    .foregroundColor(Color.textSecondary)

                TextField("30", text: $measurementDuration)
                    .keyboardType(.numberPad)
                    .textFieldStyle(CustomTextFieldStyle())

                // 动态状态显示（对齐Android line 106, measurementStatusText）
                HStack {
                    Text("Status:")
                        .font(.system(size: 14))
                        .foregroundColor(Color.textSecondary)

                    Text(viewModel.measurementStatus)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(getMeasurementStatusColor())
                }

                HStack(spacing: 16) {
                    Button(action: {
                        if let duration = Int(measurementDuration) {
                            viewModel.startMeasurement(duration: duration)
                        }
                    }) {
                        Text("Start Measurement")
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 70)
                            .background(Color.statusConnected)
                            .cornerRadius(6)
                    }

                    Button(action: {
                        viewModel.stopMeasurement()
                    }) {
                        Text("Stop")
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 70)
                            .background(Color.textSecondary)
                            .cornerRadius(6)
                    }
                }

                // Model Selection 按钮（对齐Android line 666-674）
                Button(action: {
                    showModelSelection = true
                }) {
                    Text("Model Selection")
                        .font(.system(size: 14))
                        .foregroundColor(Color.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.gray.opacity(0.2))
                        .cornerRadius(6)
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
        .alert(isPresented: $viewModel.showMeasurementCompleteAlert) {
            Alert(
                title: Text("Measurement Complete"),
                message: Text("The measurement has been completed successfully."),
                dismissButton: .default(Text("OK"))
            )
        }
    }

    // 根据状态文本返回不同的颜色
    private func getMeasurementStatusColor() -> Color {
        if viewModel.measurementStatus.contains("Measuring...") {
            return Color.statusConnected  // 测量中显示绿色
        } else if viewModel.measurementStatus.contains("completed") {
            return Color.blue  // 完成显示蓝色
        } else if viewModel.measurementStatus.contains("Failed") || viewModel.measurementStatus.contains("stopped") {
            return Color.red  // 失败或停止显示红色
        } else {
            return Color.textSecondary  // 默认灰色
        }
    }
}

// MARK: - Real Time Vital Signs Card
struct RealTimeVitalSignsCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 16) {
                Text("Real-time Vital Signs")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                HStack(spacing: 16) {
                    // 心率显示
                    VStack(spacing: 8) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 32))
                            .foregroundColor(Color.heartRate)

                        Text(viewModel.vitalSigns.heartRate.map { "\($0)" } ?? "--")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(Color.heartRate)

                        Text("BPM")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)

                        Text("Heart Rate")
                            .font(.system(size: 10))
                            .foregroundColor(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(Color.background)
                    .cornerRadius(8)

                    // PPG 波形显示 - 实时图表
                    VStack(spacing: 8) {
                        Text("PPG Waveform")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)

                        RealtimeChartView(
                            dataPoints: .constant(viewModel.sensorData.ppgGreen),
                            title: "",
                            lineColor: UIColor.systemGreen
                        )
                        .frame(height: 120)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(Color.background)
                    .cornerRadius(8)
                }

                // 信号质量和最后更新时间
                HStack {
                    Text("Signal Quality:")
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)

                    Text(viewModel.vitalSigns.signalQuality.rawValue)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(hex: viewModel.vitalSigns.signalQuality.color))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(hex: viewModel.vitalSigns.signalQuality.color).opacity(0.2))
                        .cornerRadius(4)

                    Spacer()

                    Text("Last Update:")
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)

                    Text(formatTime(viewModel.vitalSigns.lastUpdate))
                        .font(.system(size: 12))
                        .foregroundColor(Color.textSecondary)
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }

    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}

// MARK: - BP & SpO2 Card
struct BPAndSpO2Card: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("BP & SpO2")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                HStack(spacing: 16) {
                    // 血压
                    VStack(spacing: 8) {
                        Text("SYS / DIA")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)

                        Text(viewModel.vitalSigns.bloodPressureSys.map { "\($0)" } ?? "--")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(Color.bloodPressureSys)

                        Text(viewModel.vitalSigns.bloodPressureDia.map { "\($0)" } ?? "--")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(Color.bloodPressureDia)

                        Text("mmHg")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(Color.background)
                    .cornerRadius(8)

                    // 血氧
                    VStack(spacing: 8) {
                        Text("SpO2")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)

                        Text(viewModel.vitalSigns.spo2.map { "\($0)" } ?? "--")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(Color.spo2)

                        Text("%")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(Color.background)
                    .cornerRadius(8)

                    // 呼吸率
                    VStack(spacing: 8) {
                        Text("RR")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)

                        Text(viewModel.vitalSigns.respiratoryRate.map { "\($0)" } ?? "--")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundColor(Color.respiratoryRate)

                        Text("brpm")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(Color.background)
                    .cornerRadius(8)
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - PPG Charts Card
struct PPGChartsCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("PPG Real-time Charts")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                // PPG Green
                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.ppgGreen),
                    title: "Green",
                    lineColor: UIColor.systemGreen
                )
                .frame(height: 100)

                // PPG IR
                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.ppgIR),
                    title: "IR",
                    lineColor: UIColor.systemRed
                )
                .frame(height: 100)

                // PPG Red
                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.ppgRed),
                    title: "Red",
                    lineColor: UIColor.systemOrange
                )
                .frame(height: 100)
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Accelerometer Charts Card
struct AccelerometerChartsCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("3-Axis Accelerometer Charts")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.accelX),
                    title: "AccelX",
                    lineColor: UIColor.systemBlue
                )
                .frame(height: 80)

                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.accelY),
                    title: "AccelY",
                    lineColor: UIColor.systemTeal
                )
                .frame(height: 80)

                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.accelZ),
                    title: "AccelZ",
                    lineColor: UIColor.systemCyan
                )
                .frame(height: 80)
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Gyroscope Charts Card
struct GyroscopeChartsCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("3-Axis Gyroscope Charts")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.gyroX),
                    title: "GyroX",
                    lineColor: UIColor.systemPurple
                )
                .frame(height: 80)

                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.gyroY),
                    title: "GyroY",
                    lineColor: UIColor.systemPink
                )
                .frame(height: 80)

                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.gyroZ),
                    title: "GyroZ",
                    lineColor: UIColor.systemIndigo
                )
                .frame(height: 80)
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Temperature Charts Card
struct TemperatureChartsCard: View {
    @ObservedObject var viewModel: MainTabViewModel

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("Temperature Charts")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.temp0),
                    title: "Temp0",
                    lineColor: UIColor.systemYellow
                )
                .frame(height: 80)

                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.temp1),
                    title: "Temp1",
                    lineColor: UIColor.systemOrange
                )
                .frame(height: 80)

                RealtimeChartView(
                    dataPoints: .constant(viewModel.sensorData.temp2),
                    title: "Temp2",
                    lineColor: UIColor.systemRed
                )
                .frame(height: 80)
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - History Record Card（对齐Android line 1388-1429）
struct HistoryRecordCard: View {
    @Binding var showHistory: Bool

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text("History Records")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color.textPrimary)

                Text("View your past measurement records")
                    .font(.system(size: 14))
                    .foregroundColor(Color.textSecondary)

                Button(action: {
                    showHistory = true
                }) {
                    Text("View History")
                        .font(.system(size: 14))
                        .foregroundColor(Color.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.gray.opacity(0.2))
                        .cornerRadius(6)
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

#Preview {
    OnlineView(viewModel: MainTabViewModel())
}

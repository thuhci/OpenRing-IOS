//
//  NotificationHandler.swift
//  OpenRing-iOS
//
//  完全对齐Android NotificationHandler.java（1200+行）
//  功能：数据解析 + 命令处理 + 测量控制 + 运动测试 + 图表更新 + 状态管理
//

import Foundation
import DGCharts

/// 通知处理器（完全对齐Android NotificationHandler）
class NotificationHandler {
    static let shared = NotificationHandler()

    // MARK: - 配置类（对齐Android line 59-97）

    /// 测量参数配置
    class MeasurementConfig {
        var collectTime: Int = 30           // 采集时间，默认30秒
        var collectFreq: Int = 25           // 采集频率，默认25Hz（保留）
        var ledGreenCurrent: Int = 20       // Green LED电流，默认20（392uA * 20 = 7.84mA）
        var ledIrCurrent: Int = 20          // IR LED电流，默认20
        var ledRedCurrent: Int = 20         // Red LED电流，默认20
        var progressResponse: Bool = true   // 进度响应，默认上传
        var waveformResponse: Bool = true   // 波形响应，默认上传

        // 电流范围验证（0-50档）
        func setLedCurrents(green: Int, ir: Int, red: Int) {
            self.ledGreenCurrent = max(0, min(50, green))
            self.ledIrCurrent = max(0, min(50, ir))
            self.ledRedCurrent = max(0, min(50, red))
        }

        func getCurrentDescription() -> String {
            let greenMA = Double(ledGreenCurrent) * 0.392
            let irMA = Double(ledIrCurrent) * 0.392
            let redMA = Double(ledRedCurrent) * 0.392
            return String(format: "Green: %.2fmA, IR: %.2fmA, Red: %.2fmA", greenMA, irMA, redMA)
        }
    }

    /// 运动测试配置
    class ExerciseConfig {
        var totalDuration: Int = 300        // 总运动时长，默认5分钟（秒）
        var segmentTime: Int = 60           // 分段时间，默认60秒
        var autoStart: Bool = false         // 是否自动开始
        var enableRest: Bool = true         // 是否启用休息间隔
        var restTime: Int = 30              // 休息时间，默认30秒

        func getTotalSegments() -> Int {
            return (totalDuration + segmentTime - 1) / segmentTime  // 向上取整
        }

        func getExerciseDescription() -> String {
            let minutes = totalDuration / 60
            let seconds = totalDuration % 60
            return String(format: "Total: %dmin%dsec, Segment: %dsec, %d segments",
                         minutes, seconds, segmentTime, getTotalSegments())
        }
    }

    // MARK: - 回调接口（对齐Android line 21-51）

    /// 文件操作回调
    protocol FileResponseCallback: AnyObject {
        func onFileListReceived(data: Data)
        func onFileInfoReceived(data: Data)
        func onFileDownloadEndReceived(data: Data)
        func onDownloadStatusReceived(data: Data)
        func onFileDataReceived(data: Data)
    }

    /// 时间同步回调
    protocol TimeSyncCallback: AnyObject {
        func onTimeSyncResponse(data: Data)
        func onTimeUpdateResponse(data: Data)
    }

    /// 设备命令回调
    protocol DeviceCommandCallback: AnyObject {
        func sendCommand(commandData: Data)
        func onMeasurementStarted()
        func onMeasurementStopped()
        func onExerciseStarted(duration: Int, segmentTime: Int)
        func onExerciseStopped()
    }

    /// 运动状态回调
    protocol ExerciseStatusCallback: AnyObject {
        func onExerciseProgress(currentSegment: Int, totalSegments: Int, progressPercent: Int)
        func onSegmentCompleted(segmentNumber: Int, totalSegments: Int)
        func onExerciseCompleted()
    }

    /// 日志记录回调
    protocol LogRecorder: AnyObject {
        func recordLog(message: String)
    }

    /// 电池电量回调
    protocol BatteryLevelCallback: AnyObject {
        func onBatteryLevelReceived(level: Int)
    }

    // MARK: - 回调实例
    weak var fileResponseCallback: FileResponseCallback?
    weak var timeSyncCallback: TimeSyncCallback?
    weak var deviceCommandCallback: DeviceCommandCallback?
    weak var exerciseStatusCallback: ExerciseStatusCallback?
    weak var logRecorder: LogRecorder?
    weak var batteryLevelCallback: BatteryLevelCallback?

    // MARK: - 图表引用（对齐Android line 12-18, 111-127）
    weak var chartViewGreen: LineChartView?
    weak var chartViewIR: LineChartView?
    weak var chartViewRed: LineChartView?
    weak var chartViewAccX: LineChartView?
    weak var chartViewAccY: LineChartView?
    weak var chartViewAccZ: LineChartView?
    weak var chartViewGyroX: LineChartView?
    weak var chartViewGyroY: LineChartView?
    weak var chartViewGyroZ: LineChartView?
    weak var chartViewTemp0: LineChartView?
    weak var chartViewTemp1: LineChartView?
    weak var chartViewTemp2: LineChartView?
    weak var chartViewHRWave: LineChartView?  // 滤波后的PPG用于心率显示

    // MARK: - 状态跟踪（对齐Android line 99-108）
    private var isMeasuring = false
    private var isExercising = false
    private var isMeasurementOngoing = false
    private var currentSegment = 0

    // 测量开始时间（用于计算相对时间）
    private var measurementStartTime: TimeInterval = 0

    // MARK: - 配置实例
    var measurementConfig = MeasurementConfig()
    var exerciseConfig = ExerciseConfig()

    // MARK: - Timer
    private var exerciseTimer: Timer?
    private var measurementTimer: Timer?

    // MARK: - 集成组件（对齐Android line 134-147）
    weak var vitalSignsProcessor: VitalSignsProcessor?
    weak var inferenceManager: ModelInferenceManager?

    private init() {}

    // MARK: - 设置方法

    func setVitalSignsProcessor(_ processor: VitalSignsProcessor) {
        self.vitalSignsProcessor = processor
        recordLog("VitalSignsProcessor connected to NotificationHandler")
    }

    func setInferenceManager(_ manager: ModelInferenceManager) {
        self.inferenceManager = manager
        recordLog("InferenceManager connected to NotificationHandler")
    }

    // MARK: - 主入口：处理通知数据（对齐Android handleNotification line 655-680）

    // MARK: - 数据接收监控
    private var lastDataTimestamp: TimeInterval = 0
    private var dataPacketCount: Int = 0
    private var waveformPacketCount: Int = 0
    private var lastDataRateLog: TimeInterval = 0

    /// 处理来自蓝牙的原始数据包
    func handleNotification(data: Data) {
        guard data.count >= 4 else {
            print("⚠️ [DEBUG] Invalid data packet: length=\(data.count), expected >= 4")
            return
        }

        let frameType = data[0]
        let frameId = data[1]
        let cmd = data[2]
        let subcmd = data[3]

        // 更新数据接收统计
        let now = Date().timeIntervalSince1970
        dataPacketCount += 1
        lastDataTimestamp = now

        // 每5秒输出一次数据率统计（仅在测量期间）
        if isMeasuring && (now - lastDataRateLog) >= 5.0 {
            let rate = Double(waveformPacketCount) / 5.0
            print("📊 [DEBUG] Data rate: \(String(format: "%.1f", rate)) waveform pkt/s (expected: 25 pkt/s)")
            if rate < 20.0 {
                print("⚠️ [DEBUG] Data rate is low! Expected 25Hz, got \(String(format: "%.1f", rate))Hz")
            }
            waveformPacketCount = 0
            lastDataRateLog = now
        }

        // 详细的数据包日志（用于诊断）- 仅显示非波形数据包
        if cmd != 0x3C || (subcmd != 0x01 && subcmd != 0x02) {
            let hexData = data.prefix(min(20, data.count)).map { String(format: "%02X", $0) }.joined(separator: " ")
            print("📦 [DEBUG] RX: Cmd=0x\(String(format: "%02X", cmd)) Sub=0x\(String(format: "%02X", subcmd)) Len=\(data.count) Data=[\(hexData)...]")
        }

        // 时间同步响应（Cmd = 0x10，对齐Android line 667-668）
        if cmd == 0x10 {
            handleTimeSyncResponse(data: data, frameId: frameId, subcmd: subcmd)
            return
        }

        // 运动命令响应（Cmd = 0x38，对齐Android line 672-673）
        if cmd == 0x38 {
            handleExerciseResponse(data: data, frameId: frameId, subcmd: subcmd)
            return
        }

        // 实时数据响应（Cmd = 0x3C，对齐Android line 676-677）
        if cmd == 0x3C {
            handleRealtimeDataResponse(data: data, frameId: frameId, subcmd: subcmd)
            return
        }

        // 文件操作响应（Cmd = 0x36，对齐Android line 679-680）
        if cmd == 0x36 {
            handleFileOperationResponse(data: data, frameId: frameId, subcmd: subcmd)
            return
        }

        // 0x12 命令 - 电池电量响应（对齐Android MainActivity.java line 1969-1971, 2285-2324）
        if cmd == 0x12 {
            if subcmd == 0x00 && data.count >= 5 {
                let batteryLevel = Int(data[4])
                print("🔋 [DEBUG] Battery level: \(batteryLevel)%")
                // ✅ 修复：通过回调通知UI更新电池显示
                DispatchQueue.main.async {
                    self.batteryLevelCallback?.onBatteryLevelReceived(level: batteryLevel)
                }
            } else {
                print("ℹ️ [DEBUG] Received battery cmd (0x12), subcmd=0x\(String(format: "%02X", subcmd))")
            }
            return
        }

        print("⚠️ [DEBUG] Unknown cmd: 0x\(String(format: "%02X", cmd)) (frameType=0x\(String(format: "%02X", frameType)), frameId=0x\(String(format: "%02X", frameId)))")
    }

    // MARK: - 时间同步响应处理（对齐Android line 795-857）

    private func handleTimeSyncResponse(data: Data, frameId: UInt8, subcmd: UInt8) {
        switch subcmd {
        case 0x00:  // 时间更新响应
            timeSyncCallback?.onTimeUpdateResponse(data: data)
            recordLog("Time update response received")

        case 0x02:  // 时间校准响应
            timeSyncCallback?.onTimeSyncResponse(data: data)
            recordLog("Time calibration response received")

        default:
            recordLog("Unknown time sync subcmd: 0x\(String(format: "%02X", subcmd))")
        }
    }

    // MARK: - 运动命令响应处理（对齐Android line 672-673）

    private func handleExerciseResponse(data: Data, frameId: UInt8, subcmd: UInt8) {
        switch subcmd {
        case 0x01:  // 运动开始响应
            recordLog("Exercise start confirmed")

        case 0x02:  // 运动数据响应
            recordLog("Exercise data received")

        case 0x03:  // 运动停止响应
            recordLog("Exercise stop confirmed")

        default:
            recordLog("Unknown exercise subcmd: 0x\(String(format: "%02X", subcmd))")
        }
    }

    // MARK: - 实时数据响应处理（对齐Android line 676-677, 859-1110）

    private func handleRealtimeDataResponse(data: Data, frameId: UInt8, subcmd: UInt8) {
        switch subcmd {
        case 0x00:  // 测量开始响应
            if data.count >= 5 {
                let result = data[4]
                if result == 0x00 {
                    recordLog("Measurement start confirmed successfully")
                } else {
                    recordLog("Measurement start failed with code: \(result)")
                }
            }

        case 0x01:  // 测量开始时间戳或实时数据（对齐Android line 894-910）
            if data.count == 13 {
                // 13字节包：测量开始时间戳确认
                let timestamp = data.withUnsafeBytes { ptr in
                    ptr.loadUnaligned(fromByteOffset: 4, as: UInt64.self)
                }
                let timezone = data[12]
                print("✅ [DEBUG] Measurement start timestamp: \(timestamp), timezone: \(timezone)")
            } else if data.count >= 14 {
                // 实时波形数据包
                waveformPacketCount += 1
                handleRealtimeWaveformData(data: data)
            } else {
                print("⚠️ [DEBUG] Invalid packet length for subcmd 0x01: \(data.count)")
            }

        case 0x02:  // 标准波形响应包
            waveformPacketCount += 1
            handleRealtimeWaveformData(data: data)

        case 0x03:  // 测量停止响应（对齐Android case 0x03 line 915）
            print("🛑 [DEBUG] Received STOP response (0x03) from device")

            // 设备发送停止响应时，重置测量状态
            isMeasuring = false
            isMeasurementOngoing = false

            // 停止测量定时器
            if let timer = measurementTimer {
                timer.invalidate()
                measurementTimer = nil
            }

            // 通知回调
            deviceCommandCallback?.onMeasurementStopped()

            print("✅ [DEBUG] Measurement result received - device stopped measurement")
            if data.count >= 5 {
                // 可以在这里解析最终的测量结果
                let hexData = data.map { String(format: "%02X", $0) }.joined(separator: " ")
                print("📋 [DEBUG] Measurement result data (\(data.count) bytes): [\(hexData)]")
            }

            // 注意：不再在这里启动下一个分段
            // 分段切换由 exerciseTimer 统一管理，避免重复触发

        case 0x04:  // 测量停止响应（对齐Android handleStopCollectionResponse line 953-970）
            print("🛑 [DEBUG] Received STOP response (0x04) from device")

            // 设备发送停止响应时，重置测量状态
            isMeasuring = false
            isMeasurementOngoing = false

            // 停止测量定时器
            if let timer = measurementTimer {
                timer.invalidate()
                measurementTimer = nil
            }

            // 通知回调
            deviceCommandCallback?.onMeasurementStopped()

            if data.count >= 5 {
                let result = data[4]
                if result == 0x00 {
                    print("✅ [DEBUG] Measurement stop confirmed - device auto-stopped after collectTime")
                } else {
                    print("⚠️ [DEBUG] Measurement stop response code: 0x\(String(format: "%02X", result))")
                }
                let hexData = data.map { String(format: "%02X", $0) }.joined(separator: " ")
                print("📋 [DEBUG] Stop response data: [\(hexData)]")
            } else {
                print("✅ [DEBUG] Measurement stopped by device (no result data)")
            }

            // 注意：不再在这里启动下一个分段
            // 分段切换由 exerciseTimer 统一管理，避免重复触发

        case 0xFF:  // 进度响应包（对齐Android line 921）
            handleMeasurementProgress(data: data)

        default:
            recordLog("Unknown realtime subcmd: 0x\(String(format: "%02X", subcmd))")
        }
    }

    // MARK: - 文件操作响应处理（对齐Android line 679-680, 648-793）

    private func handleFileOperationResponse(data: Data, frameId: UInt8, subcmd: UInt8) {
        switch subcmd {
        case 0x10:  // 文件列表响应
            fileResponseCallback?.onFileListReceived(data: data)
            recordLog("File list received")

        case 0x11:  // 文件下载响应
            fileResponseCallback?.onFileInfoReceived(data: data)
            recordLog("File info received")

        case 0x12:  // 文件数据响应
            fileResponseCallback?.onFileDataReceived(data: data)

        case 0x13:  // 格式化响应
            recordLog("File system format response received")

        case 0x18:  // 文件传输状态响应（新增）
            handleFileTransferStatus(data: data)

        case 0x19:  // 文件传输确认响应（新增）
            handleFileTransferConfirm(data: data)

        case 0x1A:  // 下载全部响应
            fileResponseCallback?.onDownloadStatusReceived(data: data)
            recordLog("Download all status received")

        case 0x1B:  // 文件下载结束
            fileResponseCallback?.onFileDownloadEndReceived(data: data)
            recordLog("File download completed")

        default:
            recordLog("Unknown file operation subcmd: 0x\(String(format: "%02X", subcmd))")
        }
    }

    // MARK: - 文件传输状态处理（新增支持0x18）

    /// 处理文件传输状态响应（Subcmd = 0x18）
    private func handleFileTransferStatus(data: Data) {
        guard data.count >= 5 else {
            recordLog("File transfer status data too short")
            return
        }

        let status = data[4]

        switch status {
        case 0x01:  // 传输开始
            if data.count >= 13 {
                let startTime = readUInt32LE(data, offset: 5)
                let endTime = readUInt32LE(data, offset: 9)
                recordLog("File transfer started - Start: \(startTime), End: \(endTime)")
            } else {
                recordLog("File transfer started")
            }

        case 0x02:  // 传输完成
            if data.count >= 13 {
                let startTime = readUInt32LE(data, offset: 5)
                let endTime = readUInt32LE(data, offset: 9)
                recordLog("File transfer completed - Start: \(startTime), End: \(endTime)")
            } else {
                recordLog("File transfer completed")
            }
            // 通知下载结束
            fileResponseCallback?.onFileDownloadEndReceived(data: data)

        default:
            recordLog("File transfer status: 0x\(String(format: "%02X", status))")
        }
    }

    /// 处理文件传输确认响应（Subcmd = 0x19）
    private func handleFileTransferConfirm(data: Data) {
        guard data.count >= 5 else {
            recordLog("File transfer confirm data too short")
            return
        }

        let confirmValue = data[4]
        recordLog("File transfer confirm received: \(confirmValue)")

        // 如果是100，可能表示传输100%完成
        if confirmValue == 100 || confirmValue == 0x64 {
            recordLog("File transfer 100% confirmed")
        }
    }

    // MARK: - Helper Methods

    private func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return data[offset..<(offset + 4)].enumerated().reduce(0) { result, item in
            result | (UInt32(item.element) << (item.offset * 8))
        }
    }

    // MARK: - 文件操作处理（旧版，保留兼容）

    private func handleFileOperations(data: Data, frameId: UInt8) {
        switch frameId {
        case 0x70:  // 文件列表响应
            fileResponseCallback?.onFileListReceived(data: data)
            recordLog("File list received")

        case 0x71:  // 文件信息响应
            fileResponseCallback?.onFileInfoReceived(data: data)
            recordLog("File info received")

        case 0x72:  // 文件数据响应
            fileResponseCallback?.onFileDataReceived(data: data)

        case 0x73:  // 文件下载结束
            fileResponseCallback?.onFileDownloadEndReceived(data: data)
            recordLog("File download completed")

        case 0x74:  // 下载状态响应
            fileResponseCallback?.onDownloadStatusReceived(data: data)

        default:
            break
        }
    }

    // MARK: - 时间同步处理（对齐Android line 795-857）

    private func handleTimeSyncOperations(data: Data, frameId: UInt8) {
        switch frameId {
        case 0x30:  // 时间校准响应
            timeSyncCallback?.onTimeSyncResponse(data: data)
            recordLog("Time sync response received")

        case 0x31:  // 时间更新响应
            timeSyncCallback?.onTimeUpdateResponse(data: data)
            recordLog("Time update response received")

        default:
            break
        }
    }

    // MARK: - 测量进度处理（对齐Android handleProgressResponse line 1209-1225）

    private func handleMeasurementProgress(data: Data) {
        guard data.count >= 5 else {
            recordLog("Invalid progress response packet length: \(data.count)")
            return
        }

        let progress = data[4]  // 进度百分比（对齐Android line 1214）
        recordLog("Measurement progress: \(progress)%")

        // 通知运动进度（如果处于运动模式）
        if isExercising, let callback = exerciseStatusCallback {
            let totalSegments = exerciseConfig.getTotalSegments()
            callback.onExerciseProgress(
                currentSegment: currentSegment,
                totalSegments: totalSegments,
                progressPercent: Int(progress)
            )
        }

        // 注意：不要在这里设置 isMeasurementOngoing = false
        // 应该等待设备发送 0x03/0x04 停止响应
    }

    // MARK: - 实时波形数据处理（对齐Android line 1008-1110）

    // MARK: - 波形数据统计
    private var totalWaveformPoints: Int = 0
    private var lastWaveformLog: TimeInterval = 0

    private func handleRealtimeWaveformData(data: Data) {
        guard let frame = RawBLEDataParser.parseRealtimeWaveformData(data) else {
            print("⚠️ [DEBUG] Failed to parse realtime waveform data (length=\(data.count))")
            return
        }

        // 统计波形数据点
        totalWaveformPoints += frame.sensorData.count

        // 每10秒输出一次统计（用于诊断）
        let now = Date().timeIntervalSince1970
        if (now - lastWaveformLog) >= 10.0 {
            let rate = Double(totalWaveformPoints) / 10.0
            print("📊 [DEBUG] Waveform data: \(totalWaveformPoints) points in 10s = \(String(format: "%.1f", rate)) points/s")
            print("   [DEBUG] Last frame contained \(frame.sensorData.count) data points")
            totalWaveformPoints = 0
            lastWaveformLog = now
        }

        // 对齐Android：不记录每个波形包的详细信息，避免日志过多

        // 更新图表（对齐Android line 1080-1103）
        for sensorData in frame.sensorData {
            updateRealtimeCharts(data: sensorData)

            // 集成生命体征处理（对齐Android line 1095）
            vitalSignsProcessor?.addDataPoint(
                green: Int(sensorData.green),
                ir: Int(sensorData.ir),
                accX: sensorData.accX,
                accY: sensorData.accY,
                accZ: sensorData.accZ,
                timestamp: sensorData.timestamp
            )

            // 集成AI推理（对齐Android line 1097）
            inferenceManager?.onSensorData(
                green: Int(sensorData.green),
                red: Int(sensorData.red),
                ir: Int(sensorData.ir),
                accX: sensorData.accX,
                accY: sensorData.accY,
                accZ: sensorData.accZ,
                timestampMs: sensorData.timestamp
            )
        }
    }

    // MARK: - 图表更新（对齐Android line 1080-1103）

    private func updateRealtimeCharts(data: RawBLEDataParser.FullSensorData) {
        // 使用相对时间（从测量开始的秒数），对齐Android显示方式（0.0, 0.7, 1.4...）
        let relativeTime = Date().timeIntervalSince1970 - measurementStartTime

        // PPG通道
        addChartEntry(chartViewGreen, value: Double(data.green), timestamp: relativeTime)
        addChartEntry(chartViewIR, value: Double(data.ir), timestamp: relativeTime)
        addChartEntry(chartViewRed, value: Double(data.red), timestamp: relativeTime)

        // 加速度计通道
        addChartEntry(chartViewAccX, value: Double(data.accX), timestamp: relativeTime)
        addChartEntry(chartViewAccY, value: Double(data.accY), timestamp: relativeTime)
        addChartEntry(chartViewAccZ, value: Double(data.accZ), timestamp: relativeTime)

        // 陀螺仪通道
        addChartEntry(chartViewGyroX, value: Double(data.gyroX), timestamp: relativeTime)
        addChartEntry(chartViewGyroY, value: Double(data.gyroY), timestamp: relativeTime)
        addChartEntry(chartViewGyroZ, value: Double(data.gyroZ), timestamp: relativeTime)

        // 温度通道
        addChartEntry(chartViewTemp0, value: Double(data.temp0) / 100.0, timestamp: relativeTime)
        addChartEntry(chartViewTemp1, value: Double(data.temp1) / 100.0, timestamp: relativeTime)
        addChartEntry(chartViewTemp2, value: Double(data.temp2) / 100.0, timestamp: relativeTime)
    }

    private func addChartEntry(_ chartView: LineChartView?, value: Double, timestamp: Double) {
        guard let chartView = chartView else { return }

        DispatchQueue.main.async {
            var dataSet = chartView.data?.dataSets.first as? LineChartDataSet

            if dataSet == nil {
                let newDataSet = LineChartDataSet(entries: [], label: "Sensor Data")
                newDataSet.drawCirclesEnabled = false
                newDataSet.lineWidth = 1.0
                chartView.data = LineChartData(dataSet: newDataSet)
                dataSet = newDataSet
            }

            let entry = ChartDataEntry(x: timestamp, y: value)
            _ = chartView.data?.appendEntry(entry, toDataSet: 0)

            // 严格对齐Android PlotView：保留更多数据点以显示完整测量过程
            // Android bufferSize=512，我们设为5120（10倍）以容纳更多信息
            let maxDataPoints = 5120
            if let dataSet = dataSet, dataSet.entries.count > maxDataPoints {
                _ = chartView.data?.removeEntry(xValue: dataSet.entries[0].x, dataSetIndex: 0)
            }

            chartView.notifyDataSetChanged()
        }
    }

    /// 清空所有图表数据（对齐Android PlotView.clearPlot()）
    func clearAllCharts() {
        DispatchQueue.main.async {
            self.clearChart(self.chartViewGreen)
            self.clearChart(self.chartViewIR)
            self.clearChart(self.chartViewRed)
            self.clearChart(self.chartViewAccX)
            self.clearChart(self.chartViewAccY)
            self.clearChart(self.chartViewAccZ)
            self.clearChart(self.chartViewGyroX)
            self.clearChart(self.chartViewGyroY)
            self.clearChart(self.chartViewGyroZ)
            self.clearChart(self.chartViewTemp0)
            self.clearChart(self.chartViewTemp1)
            self.clearChart(self.chartViewTemp2)
            self.clearChart(self.chartViewHRWave)
        }
        recordLog("All charts cleared")
    }

    private func clearChart(_ chartView: LineChartView?) {
        guard let chartView = chartView else { return }
        chartView.data?.clearValues()
        chartView.notifyDataSetChanged()
    }

    // MARK: - 测量控制（对齐Android line 195-326）

    /// 启动主动测量（对齐Android line 195-277）
    func startActiveMeasurement(config: MeasurementConfig? = nil, completion: @escaping (Bool) -> Void) {
        if isMeasuring {
            recordLog("Measurement already in progress")
            completion(false)
            return
        }

        // 使用提供的配置或默认配置
        if let config = config {
            self.measurementConfig = config
        }

        // 清空所有图表数据，准备新的测量（对齐Android clearPlot()）
        clearAllCharts()

        // 记录测量开始时间（用于计算相对时间）
        measurementStartTime = Date().timeIntervalSince1970

        isMeasuring = true
        isMeasurementOngoing = true

        // 构建测量命令（对齐Android line 236-251）
        let command = RawBLEDataParser.buildStartMeasurementCommand(
            duration: measurementConfig.collectTime,
            ledGreen: measurementConfig.ledGreenCurrent,
            ledIR: measurementConfig.ledIrCurrent,
            ledRed: measurementConfig.ledRedCurrent,
            collectFreq: measurementConfig.collectFreq
        )

        // 详细日志：显示命令的完整内容
        let cmdHex = command.map { String(format: "%02X", $0) }.joined(separator: " ")
        print("📤 [DEBUG] TX: Start Measurement Command (\(command.count) bytes): [\(cmdHex)]")
        print("   [DEBUG] Duration: \(measurementConfig.collectTime)s, LEDs: G=\(measurementConfig.ledGreenCurrent) IR=\(measurementConfig.ledIrCurrent) R=\(measurementConfig.ledRedCurrent)")

        recordLog("Starting active measurement: \(measurementConfig.collectTime)s")
        recordLog("LED currents: \(measurementConfig.getCurrentDescription())")

        // 重置数据率统计
        waveformPacketCount = 0
        lastDataRateLog = Date().timeIntervalSince1970
        totalWaveformPoints = 0
        lastWaveformLog = Date().timeIntervalSince1970

        deviceCommandCallback?.sendCommand(commandData: command)
        deviceCommandCallback?.onMeasurementStarted()

        // 启动测量超时定时器（对齐Android line 263-275）
        let timeoutDuration = Double(measurementConfig.collectTime + 10)  // 额外10秒缓冲
        measurementTimer = Timer.scheduledTimer(withTimeInterval: timeoutDuration, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if self.isMeasurementOngoing {
                self.recordLog("Measurement timeout after \(timeoutDuration)s")
                self.stopMeasurement()
            }
        }

        completion(true)
    }

    /// 停止测量（对齐Android line 279-326）
    func stopMeasurement() {
        guard isMeasuring else { return }

        isMeasuring = false
        isMeasurementOngoing = false

        // 取消定时器
        measurementTimer?.invalidate()
        measurementTimer = nil

        // 构建停止命令（使用RawBLEDataParser，对齐Android）
        let command = RawBLEDataParser.buildStopMeasurementCommand()

        recordLog("Stopping measurement")
        deviceCommandCallback?.sendCommand(commandData: command)
        deviceCommandCallback?.onMeasurementStopped()
    }


    // MARK: - 运动测试控制（对齐Android line 328-439）

    /// 启动运动测试（对齐Android line 328-394）
    func startExercise(config: ExerciseConfig? = nil, completion: @escaping (Bool) -> Void) {
        if isExercising {
            recordLog("Exercise already in progress")
            completion(false)
            return
        }

        // 使用提供的配置或默认配置
        if let config = config {
            self.exerciseConfig = config
        }

        isExercising = true
        currentSegment = 0  // 🔧 对齐Android：从0开始（对齐Android line 346）

        // 构建运动测试命令
        let command = RawBLEDataParser.buildStartExerciseCommand(
            totalDuration: exerciseConfig.totalDuration,
            segmentDuration: exerciseConfig.segmentTime
        )

        // 详细日志：显示命令的完整内容
        let cmdHex = command.map { String(format: "%02X", $0) }.joined(separator: " ")
        print("📤 [DEBUG] TX: Start Exercise Command (\(command.count) bytes): [\(cmdHex)]")
        print("   [DEBUG] Total: \(exerciseConfig.totalDuration)s, Segment: \(exerciseConfig.segmentTime)s")

        recordLog("Starting exercise: \(exerciseConfig.getExerciseDescription())")

        // 发送运动开始命令（对齐Android line 349-357）
        deviceCommandCallback?.sendCommand(commandData: command)
        deviceCommandCallback?.onExerciseStarted(
            duration: exerciseConfig.totalDuration,
            segmentTime: exerciseConfig.segmentTime
        )

        // 运动模式工作机制：
        // 1. 设备自动按segmentTime切片存储到Flash（离线数据）
        // 2. 同时通过0x3C命令获取实时数据（用于UI显示 + 保持连接活跃）
        //
        // 关键修复：
        // - 之前iOS定时器和设备停止时间不同步，导致"Measurement already in progress"
        // - 现在通过设备停止响应（0x3C 0x03/0x04）触发下一个分段
        // - 这样确保与设备的实际测量时间完全同步

        // 第一个分段（currentSegment=0，显示为 1/5）
        recordLog("Starting first segment (\(currentSegment + 1)/\(exerciseConfig.getTotalSegments()))")

        // 创建第一个分段的测量配置
        let firstSegmentConfig = MeasurementConfig()
        firstSegmentConfig.collectTime = exerciseConfig.segmentTime
        firstSegmentConfig.ledGreenCurrent = measurementConfig.ledGreenCurrent
        firstSegmentConfig.ledIrCurrent = measurementConfig.ledIrCurrent
        firstSegmentConfig.ledRedCurrent = measurementConfig.ledRedCurrent
        firstSegmentConfig.progressResponse = measurementConfig.progressResponse
        firstSegmentConfig.waveformResponse = measurementConfig.waveformResponse

        // 启动第一个分段的实时测量
        startActiveMeasurement(config: firstSegmentConfig) { success in
            if success {
                self.recordLog("First segment started successfully")
            }
        }

        // 启动分段定时器（对齐Android line 352）
        // 定时器用于UI进度更新，实际分段切换由设备停止响应触发
        startExerciseTimer()

        completion(true)
    }

    /// 停止运动测试（对齐Android line 396-439）
    func stopExercise() {
        guard isExercising else { return }

        // 先停止当前测量（如果有）
        if isMeasuring {
            stopMeasurement()
        }

        // 构建停止运动命令
        let command = RawBLEDataParser.buildStopExerciseCommand()

        recordLog("Stopping exercise")
        deviceCommandCallback?.sendCommand(commandData: command)

        // 调用完成流程（对齐Android）
        completeExercise()
    }

    /// 运动分段定时器（严格对齐Android line 409-451）
    private func startExerciseTimer() {
        let totalSegments = exerciseConfig.getTotalSegments()
        let segmentDuration = TimeInterval(exerciseConfig.segmentTime)

        // 对齐Android line 413-450：定时器在每个分段结束时触发
        // 第一次触发在60秒后（第1个分段结束），然后每60秒触发一次
        exerciseTimer = Timer.scheduledTimer(withTimeInterval: segmentDuration, repeats: true) { [weak self] _ in
            guard let self = self, self.isExercising else { return }

            // 🔧 对齐Android：先递增分段索引（对齐Android line 416）
            self.currentSegment += 1

            // 然后回调进度（对齐Android line 420-423）
            let completedSegment = self.currentSegment
            let progressPercent = (completedSegment * 100) / totalSegments

            self.recordLog("Exercise segment \(completedSegment)/\(totalSegments) completed (\(progressPercent)%)")

            self.exerciseStatusCallback?.onSegmentCompleted(
                segmentNumber: completedSegment,
                totalSegments: totalSegments
            )

            self.exerciseStatusCallback?.onExerciseProgress(
                currentSegment: completedSegment,
                totalSegments: totalSegments,
                progressPercent: progressPercent
            )

            // 对齐Android line 426-444：定时器触发时主动启动下一个分段
            if completedSegment < totalSegments {
                // 如果不是最后一个分段，启动下一个分段
                // 注意：Android在这里会检查是否需要休息间隔，iOS暂不支持休息
                self.startNextSegment()
            } else {
                // 所有分段完成
                self.completeExercise()
            }
        }
    }

    /// 启动下一个分段（对齐Android startNextSegment line 454-467）
    /// ⚠️ 重要修复：运动测试模式下，设备会自己管理所有分段，App不需要发送额外命令
    private func startNextSegment() {
        guard isExercising else { return }

        // 🔧 注意：currentSegment已经在定时器中递增过了，这里不再递增
        // 直接检查是否超过总分段数
        guard currentSegment < exerciseConfig.getTotalSegments() else {
            // 所有分段完成
            completeExercise()
            return
        }

        // ✅ 核心修复：运动测试（离线测量）的正确实现
        // 根据Android实现和协议文档：
        // 1. 运动测试命令（Cmd=0x38, Subcmd=0x01）发送后，设备会自己处理整个运动过程
        // 2. 设备会自动在每个segmentTime时间点保存数据为独立的bin文件
        // 3. App端的定时器仅用于UI进度更新，不需要发送任何额外的测量命令
        // 4. 发送额外的测量命令（Cmd=0x3C）会干扰设备的自动运行流程

        recordLog("📊 Segment \(currentSegment + 1)/\(exerciseConfig.getTotalSegments()) - Device is auto-managing this segment")
        print("✅ [EXERCISE] Segment \(currentSegment + 1) in progress (device-managed, no command needed)")
        print("   [EXERCISE] Device will auto-save data to bin file at segment end")

        // 不发送任何命令！设备已经在运行中，会自己处理分段切换
        // 这个方法只是更新UI状态，实际的分段管理由设备完成
    }

    /// 完成运动测试（对齐Android completeExercise line 470-487）
    private func completeExercise() {
        // 取消定时器
        if let timer = exerciseTimer {
            timer.invalidate()
            exerciseTimer = nil
        }

        isExercising = false

        // 回调完成
        exerciseStatusCallback?.onExerciseCompleted()
        deviceCommandCallback?.onExerciseStopped()

        recordLog("Exercise completed")
    }

    // MARK: - 状态查询

    func isMeasuringActive() -> Bool {
        return isMeasuring
    }

    func isExercisingActive() -> Bool {
        return isExercising
    }

    func getCurrentExerciseSegment() -> Int {
        return currentSegment
    }

    func getTotalSegments() -> Int {
        return exerciseConfig.getTotalSegments()
    }

    // MARK: - 日志记录（对齐Android line 149-151）

    func recordLog(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let logMessage = "[\(timestamp)] NotificationHandler: \(message)"

        print(logMessage)
        logRecorder?.recordLog(message: logMessage)
    }

    // MARK: - 清理

    func cleanup() {
        stopMeasurement()
        stopExercise()

        // 清空图表引用
        chartViewGreen = nil
        chartViewIR = nil
        chartViewRed = nil
        chartViewAccX = nil
        chartViewAccY = nil
        chartViewAccZ = nil
        chartViewGyroX = nil
        chartViewGyroY = nil
        chartViewGyroZ = nil
        chartViewTemp0 = nil
        chartViewTemp1 = nil
        chartViewTemp2 = nil
        chartViewHRWave = nil

        recordLog("NotificationHandler cleanup completed")
    }
}

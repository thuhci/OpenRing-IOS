//
//  VitalSignsProcessor.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  从Android VitalSignsProcessor.java翻译
//  实时心率和呼吸率处理
//

import Foundation
import Accelerate

/// 实时生命体征处理器
class VitalSignsProcessor {
    // MARK: - Configuration
    private let sampleRate = 25 // Hz
    private let hrWindowSize: Int
    private let hrUpdateInterval: Int
    private let minPeaksForHR = 2

    // 心率范围约束 (BPM)
    private let minHRBPM = 40
    private let maxHRBPM = 200

    // SpO2范围约束 (%)
    private let minSpO2 = 70
    private let maxSpO2 = 100

    // MARK: - Data Buffers
    private var ppgGreenBuffer: [Int] = []
    private var ppgIrBuffer: [Int] = []
    private var accXBuffer: [Int16] = []
    private var accYBuffer: [Int16] = []
    private var accZBuffer: [Int16] = []
    private var timestampBuffer: [Int64] = []

    // MARK: - Current Vital Signs
    private var currentHeartRate: Int = -1
    private var currentSignalQuality: SignalQuality = .poor
    private var lastUpdateTime: Int64 = 0

    // MARK: - History for Smoothing
    private var hrHistory: [Int] = []
    private var spo2History: [Int] = []
    private let hrHistorySize = 5
    private let spo2HistorySize = 5
    private let maxHRChangeBPM = 10
    private let outlierThresholdBPM = 30
    private let minConfirmations = 3

    // MARK: - Sample Counter
    private var samplesSinceLastHRUpdate = 0

    // MARK: - Callback
    var onHeartRateUpdate: ((Int) -> Void)?
    var onSignalQualityUpdate: ((SignalQuality) -> Void)?

    init() {
        self.hrWindowSize = sampleRate * 5 // 5秒滑动窗口
        self.hrUpdateInterval = sampleRate * 1 // 每1秒更新
    }

    // MARK: - 添加数据点
    func addDataPoint(green: Int, ir: Int, accX: Int16, accY: Int16, accZ: Int16, timestamp: Int64) {
        // 添加到缓冲区
        ppgGreenBuffer.append(green)
        ppgIrBuffer.append(ir)
        accXBuffer.append(accX)
        accYBuffer.append(accY)
        accZBuffer.append(accZ)
        timestampBuffer.append(timestamp)

        // 维护窗口大小
        if ppgGreenBuffer.count > hrWindowSize {
            ppgGreenBuffer.removeFirst()
            ppgIrBuffer.removeFirst()
            timestampBuffer.removeFirst()
        }

        if accXBuffer.count > hrWindowSize {
            accXBuffer.removeFirst()
            accYBuffer.removeFirst()
            accZBuffer.removeFirst()
        }

        samplesSinceLastHRUpdate += 1

        // 每1秒更新心率
        if ppgGreenBuffer.count >= hrWindowSize && samplesSinceLastHRUpdate >= hrUpdateInterval {
            processHeartRate()
            samplesSinceLastHRUpdate = 0
        }

        // 更新信号质量
        updateSignalQuality()

        lastUpdateTime = Int64(Date().timeIntervalSince1970 * 1000)
    }

    // MARK: - 处理心率
    private func processHeartRate() {
        guard ppgGreenBuffer.count >= hrWindowSize else { return }

        // 转换为Double数组
        let ppgData = ppgGreenBuffer.map { Double($0) }

        // 应用带通滤波 (0.5-4Hz = 30-240 BPM)
        let filteredPPG = applyBandpassFilter(ppgData, lowFreq: 0.5, highFreq: 4.0)

        // 检测峰值
        let peaks = detectPeaks(filteredPPG, threshold: 0.5)

        if peaks.count >= minPeaksForHR {
            // 计算峰值间隔
            var intervals: [Double] = []
            for i in 1..<peaks.count {
                let interval = Double(peaks[i] - peaks[i-1]) / Double(sampleRate)
                // 过滤不合理的间隔 (< 0.3s or > 2.0s)
                if interval >= 0.3 && interval <= 2.0 {
                    intervals.append(interval)
                }
            }

            if !intervals.isEmpty {
                // ✅ 对齐Android line 156-158：使用中位数（median）而非平均值，对异常值更鲁棒
                let sortedIntervals = intervals.sorted()
                let medianInterval = sortedIntervals[sortedIntervals.count / 2]
                // 转换为BPM
                let rawHR = Int(60.0 / medianInterval)

                // 验证心率范围
                if rawHR >= minHRBPM && rawHR <= maxHRBPM {
                    let smoothedHR = smoothHeartRate(rawHR)

                    if smoothedHR != currentHeartRate {
                        currentHeartRate = smoothedHR
                        onHeartRateUpdate?(smoothedHR)
                    }
                }
            }
        }
    }

    // MARK: - 带通滤波器（完全对齐Android line 293-315）
    private func applyBandpassFilter(_ data: [Double], lowFreq: Double, highFreq: Double) -> [Double] {
        guard data.count > 0 else { return [] }

        // ✅ 对齐Android line 297：windowSize = SAMPLE_RATE / 5 = 25/5 = 5（不是3！）
        let windowSize = max(1, sampleRate / 5)  // 0.2 second window

        var filtered: [Double] = []

        // ✅ 对齐Android line 299-312：简单移动平均滤波
        for i in 0..<data.count {
            var sum = 0.0
            var count = 0

            let start = max(0, i - windowSize/2)
            let end = min(data.count, i + windowSize/2 + 1)

            for j in start..<end {
                sum += data[j]
                count += 1
            }

            filtered.append(sum / Double(count))
        }

        return filtered
    }

    // MARK: - 峰值检测（完全对齐Android line 320-346）
    private func detectPeaks(_ data: [Double], threshold: Double) -> [Int] {
        var peaks: [Int] = []

        guard data.count >= 3 else { return peaks }

        // ✅ 对齐Android line 326-328：计算动态阈值基于数据范围（不是标准差！）
        guard let minValue = data.min(),
              let maxValue = data.max() else {
            return peaks
        }
        let dynamicThreshold = minValue + (maxValue - minValue) * threshold

        // ✅ 对齐Android line 331-343：找峰值
        for i in 1..<(data.count - 1) {
            let current = data[i]
            let prev = data[i - 1]
            let next = data[i + 1]

            // ✅ Peak criteria: local maximum above threshold（对齐Android line 337）
            if current > prev && current > next && current > dynamicThreshold {
                // ✅ 对齐Android line 339-341：避免峰值太接近（最小距离 = SAMPLE_RATE / 4）
                if peaks.isEmpty || i - peaks[peaks.count - 1] > sampleRate / 4 {
                    peaks.append(i)
                }
            }
        }

        return peaks
    }

    // MARK: - 心率平滑（完全对齐Android line 223-287）
    private func smoothHeartRate(_ rawHR: Int) -> Int {
        // ✅ 对齐Android line 224-228：添加到历史记录
        hrHistory.append(rawHR)
        if hrHistory.count > hrHistorySize {
            hrHistory.removeFirst()
        }

        // ✅ 对齐Android line 230-234：First reading - accept it
        if currentHeartRate == -1 {
            print("VitalSignsProcessor: HR: First reading \(rawHR) BPM")
            return rawHR
        }

        // ✅ 对齐Android line 236：计算变化
        let hrChange = abs(rawHR - currentHeartRate)

        // ✅ 对齐Android line 238-247：Level 1: Reject extreme outliers (>30 BPM change in 1 second)
        if hrChange > outlierThresholdBPM {
            print("VitalSignsProcessor: HR: Outlier rejected \(currentHeartRate)->\(rawHR) (\(hrChange) BPM)")
            // Remove outlier from history
            if !hrHistory.isEmpty {
                hrHistory.removeLast()
            }
            return currentHeartRate  // Keep current value
        }

        // ✅ 对齐Android line 249-257：Level 2: Limit large changes (>10 BPM)
        if hrChange > maxHRChangeBPM {
            let limitedHR = rawHR > currentHeartRate
                ? currentHeartRate + maxHRChangeBPM
                : currentHeartRate - maxHRChangeBPM
            print("VitalSignsProcessor: HR: Limited \(currentHeartRate)->\(rawHR) to \(limitedHR) BPM")
            return limitedHR
        }

        // ✅ 对齐Android line 259-275：Level 3: Smooth with 5-second history (weighted average)
        if hrHistory.count >= 3 {
            // Calculate weighted average: more weight on recent values
            var smoothedHR = 0
            var totalWeight = 0

            for (i, hr) in hrHistory.enumerated() {
                let weight = i + 1  // Linear weights: 1, 2, 3, 4, 5 (newer values have more weight)
                smoothedHR += hr * weight
                totalWeight += weight
            }
            smoothedHR = Int(Float(smoothedHR) / Float(totalWeight) + 0.5)  // Round

            print("VitalSignsProcessor: HR: Smoothed \(rawHR)->\(smoothedHR) BPM (history size: \(hrHistory.count))")
            return smoothedHR
        }

        // ✅ 对齐Android line 277-284：Not enough history - simple average
        if hrHistory.count >= 2 {
            let sum = hrHistory.reduce(0, +)
            return sum / hrHistory.count
        }

        // ✅ 对齐Android line 286：Return raw value
        return rawHR
    }

    // MARK: - 更新信号质量（完全对齐Android VitalSignsProcessor line 351-383）
    private func updateSignalQuality() {
        var quality: SignalQuality = .noSignal

        // ✅ 对齐Android line 354：只要buffer不为空就计算
        if !ppgGreenBuffer.isEmpty {
            // ✅ 对齐Android line 356-359：使用整个buffer计算，不是只用最近25个样本
            guard let minValue = ppgGreenBuffer.min(),
                  let maxValue = ppgGreenBuffer.max() else {
                quality = .noSignal
                if quality != currentSignalQuality {
                    currentSignalQuality = quality
                    onSignalQualityUpdate?(quality)
                }
                return
            }

            let range = Double(maxValue - minValue)
            // ✅ 对齐Android line 359：计算mean
            let sum = ppgGreenBuffer.reduce(0, +)
            let mean = Double(sum) / Double(ppgGreenBuffer.count)

            // ✅ 完全对齐Android line 362-374：必须同时满足 mean > 1000 AND range > 500
            if mean > 1000 && range > 500 {
                // 根据range分级（对齐Android line 363-371）
                if range > 2000 {
                    quality = .excellent
                } else if range > 1500 {
                    quality = .good
                } else if range > 1000 {
                    quality = .fair
                } else {
                    quality = .poor
                }
            } else {
                // ✅ 对齐Android line 373：不满足最低要求直接POOR
                quality = .poor
            }
        }

        // ✅ 对齐Android line 377-382：只在质量变化时通知
        if currentSignalQuality != quality {
            currentSignalQuality = quality
            onSignalQualityUpdate?(quality)
        }
    }

    // MARK: - 重置
    func reset() {
        ppgGreenBuffer.removeAll()
        ppgIrBuffer.removeAll()
        accXBuffer.removeAll()
        accYBuffer.removeAll()
        accZBuffer.removeAll()
        timestampBuffer.removeAll()

        hrHistory.removeAll()
        spo2History.removeAll()

        currentHeartRate = -1
        currentSignalQuality = .poor
        samplesSinceLastHRUpdate = 0
    }

    // MARK: - 获取当前值
    func getCurrentHeartRate() -> Int? {
        return currentHeartRate > 0 ? currentHeartRate : nil
    }

    func getCurrentSignalQuality() -> SignalQuality {
        return currentSignalQuality
    }
}

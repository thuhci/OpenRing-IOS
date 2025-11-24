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
                // 计算平均间隔
                let avgInterval = intervals.reduce(0.0, +) / Double(intervals.count)
                // 转换为BPM
                let rawHR = Int(60.0 / avgInterval)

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

    // MARK: - 带通滤波器
    private func applyBandpassFilter(_ data: [Double], lowFreq: Double, highFreq: Double) -> [Double] {
        guard data.count > 0 else { return [] }

        // 简化版带通滤波器实现（对齐Android实现）
        var filtered = data

        // 移除DC分量 (高通)
        let mean = data.reduce(0.0, +) / Double(data.count)
        filtered = data.map { $0 - mean }

        // 简单的移动平均低通滤波
        let windowSize = 3
        var lowpassed: [Double] = []
        for i in 0..<filtered.count {
            let start = max(0, i - windowSize/2)
            let end = min(filtered.count, i + windowSize/2 + 1)
            let sum = filtered[start..<end].reduce(0.0, +)
            lowpassed.append(sum / Double(end - start))
        }

        return lowpassed
    }

    // MARK: - 峰值检测
    private func detectPeaks(_ data: [Double], threshold: Double) -> [Int] {
        guard data.count > 2 else { return [] }

        var peaks: [Int] = []

        // 计算信号的标准差用于自适应阈值
        let mean = data.reduce(0.0, +) / Double(data.count)
        let variance = data.map { pow($0 - mean, 2) }.reduce(0.0, +) / Double(data.count)
        let stdDev = sqrt(variance)

        let adaptiveThreshold = mean + threshold * stdDev

        // 检测峰值
        for i in 1..<(data.count - 1) {
            if data[i] > data[i-1] && data[i] > data[i+1] && data[i] > adaptiveThreshold {
                peaks.append(i)
            }
        }

        return peaks
    }

    // MARK: - 心率平滑
    private func smoothHeartRate(_ rawHR: Int) -> Int {
        // 添加到历史记录
        hrHistory.append(rawHR)
        if hrHistory.count > hrHistorySize {
            hrHistory.removeFirst()
        }

        // 如果历史记录不足，直接返回
        if hrHistory.count < 2 {
            return rawHR
        }

        // 检查变化幅度
        let lastHR = hrHistory[hrHistory.count - 2]
        let change = abs(rawHR - lastHR)

        // 如果变化太大，可能是异常值
        if change > outlierThresholdBPM {
            // 检查是否有连续确认
            let recentSimilar = hrHistory.suffix(minConfirmations).filter {
                abs($0 - rawHR) <= maxHRChangeBPM
            }

            if recentSimilar.count < minConfirmations {
                // 不足确认，使用上一个值
                return lastHR
            }
        }

        // 使用移动平均平滑
        let recentValues = Array(hrHistory.suffix(3))
        let smoothed = recentValues.reduce(0, +) / recentValues.count

        return smoothed
    }

    // MARK: - 更新信号质量（完全对齐Android VitalSignsProcessor line 351-372）
    private func updateSignalQuality() {
        guard ppgGreenBuffer.count >= 25 else {
            currentSignalQuality = .noSignal
            return
        }

        // 取最近25个样本（对齐Android）
        let recentSamples = Array(ppgGreenBuffer.suffix(25))

        // 计算信号幅度范围 (max - min) - 对齐Android line 358-361
        guard let maxValue = recentSamples.max(),
              let minValue = recentSamples.min() else {
            currentSignalQuality = .noSignal
            return
        }

        let range = maxValue - minValue

        // 根据range确定信号质量（完全对齐Android line 364-372）
        let newQuality: SignalQuality
        if range > 2000 {
            newQuality = .excellent
        } else if range > 1500 {
            newQuality = .good
        } else if range > 1000 {
            newQuality = .fair
        } else {
            newQuality = .poor
        }

        if newQuality != currentSignalQuality {
            currentSignalQuality = newQuality
            onSignalQualityUpdate?(newQuality)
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

//
//  SignalFilters.swift
//  OpenRing-iOS
//
//  完全对齐Android SignalFilters.java
//  提供生理信号的带通滤波功能
//

import Foundation
import Accelerate

/// 信号处理滤波器
class SignalFilters {

    /// 呼吸率滤波器 (0.067-0.5 Hz，对应4-30次/分)
    class RespiratoryRateFilter {
        private static let WINDOW_SIZE = 300  // 3秒 @ 100Hz

        /// 应用呼吸率带通滤波
        static func filter(_ signal: [Float]) -> [Float] {
            guard signal.count >= WINDOW_SIZE else { return signal }

            var filtered = [Float](repeating: 0, count: signal.count)

            // 第一遍：移动平均（低通）
            for i in 0..<signal.count {
                let startIdx = max(0, i - WINDOW_SIZE/2)
                let endIdx = min(signal.count, i + WINDOW_SIZE/2)

                var sum: Float = 0
                for j in startIdx..<endIdx {
                    sum += signal[j]
                }
                filtered[i] = sum / Float(endIdx - startIdx)
            }

            // 第二遍：去除DC分量（高通）
            var mean: Float = 0
            for value in filtered {
                mean += value
            }
            mean /= Float(filtered.count)

            for i in 0..<filtered.count {
                filtered[i] -= mean
            }

            return filtered
        }
    }

    /// 生理信号滤波器 (0.5-3 Hz，对应30-180次/分)
    /// 用于 HR/BP/SpO2 信号
    class PhysiologicalSignalFilter {
        private static let WINDOW_SIZE = 50  // 0.5秒 @ 100Hz

        /// 应用HR/BP/SpO2带通滤波
        static func filter(_ signal: [Float]) -> [Float] {
            guard signal.count >= WINDOW_SIZE else { return signal }

            var filtered = [Float](repeating: 0, count: signal.count)

            // 第一遍：移动平均（低通，去除高频噪声）
            for i in 0..<signal.count {
                let startIdx = max(0, i - WINDOW_SIZE/2)
                let endIdx = min(signal.count, i + WINDOW_SIZE/2)

                var sum: Float = 0
                for j in startIdx..<endIdx {
                    sum += signal[j]
                }
                filtered[i] = sum / Float(endIdx - startIdx)
            }

            // 第二遍：去除DC和低频趋势（高通 @ 0.5 Hz）
            let trendWindow = 200  // 2秒 @ 100Hz
            var trend = [Float](repeating: 0, count: signal.count)

            for i in 0..<signal.count {
                let startIdx = max(0, i - trendWindow/2)
                let endIdx = min(signal.count, i + trendWindow/2)

                var sum: Float = 0
                for j in startIdx..<endIdx {
                    sum += filtered[j]
                }
                trend[i] = sum / Float(endIdx - startIdx)
            }

            // 减去趋势得到带通滤波结果
            for i in 0..<signal.count {
                filtered[i] -= trend[i]
            }

            return filtered
        }
    }
}

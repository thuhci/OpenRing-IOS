//
//  VitalSignsRecord.swift
//  OpenRing-iOS
//
//  完全对齐 Android VitalSignsRecord.java
//  单次生理指标测量记录
//

import Foundation

/// 单次生理指标测量记录（对齐Android line 1-76）
struct VitalSignsRecord: Codable {
    var timestamp: String   // 时间戳 "yyyy-MM-dd'T'HH:mm:ss" 格式
    var hr: Int            // 心率 (BPM)
    var bp_sys: Int        // 收缩压 (mmHg)
    var bp_dia: Int        // 舒张压 (mmHg)
    var spo2: Int          // 血氧 (%)
    var rr: Int            // 呼吸率 (brpm)

    /// 初始化器（对齐Android line 16-26）
    init(timestamp: String, hr: Int, bp_sys: Int, bp_dia: Int, spo2: Int, rr: Int) {
        self.timestamp = timestamp
        self.hr = hr
        self.bp_sys = bp_sys
        self.bp_dia = bp_dia
        self.spo2 = spo2
        self.rr = rr
    }

    /// 空初始化器
    init() {
        self.timestamp = ""
        self.hr = 0
        self.bp_sys = 0
        self.bp_dia = 0
        self.spo2 = 0
        self.rr = 0
    }

    /// 格式化显示
    var displayText: String {
        return "HR=\(hr) BP=\(bp_sys)/\(bp_dia) SpO2=\(spo2)% RR=\(rr)"
    }
}

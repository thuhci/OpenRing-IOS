//
//  Colors.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//

import SwiftUI

extension Color {
    // 主色调
    static let primary = Color(hex: "0288D1")
    static let secondary = Color(hex: "FF4081")
    static let background = Color(hex: "F5F5F5")

    // 状态颜色
    static let statusConnected = Color(hex: "4CAF50")
    static let statusDisconnected = Color(hex: "FF5722")

    // 信号质量颜色
    static let excellent = Color(hex: "4CAF50")
    static let good = Color(hex: "8BC34A")
    static let fair = Color(hex: "FFC107")
    static let poor = Color(hex: "FF5722")
    static let noSignal = Color(hex: "9E9E9E")

    // 生命体征颜色
    static let heartRate = Color(hex: "FF4444")
    static let bloodPressureSys = Color(hex: "E53935")
    static let bloodPressureDia = Color(hex: "FB8C00")
    static let spo2 = Color(hex: "1E88E5")
    static let respiratoryRate = Color(hex: "9C27B0")

    // PPG颜色
    static let ppgGreen = Color(hex: "4CAF50")
    static let ppgIR = Color(hex: "FF9800")
    static let ppgRed = Color(hex: "F44336")

    // 加速度计颜色
    static let accelX = Color(hex: "2196F3")
    static let accelY = Color(hex: "9C27B0")
    static let accelZ = Color(hex: "00BCD4")

    // 陀螺仪颜色
    static let gyroX = Color(hex: "FF6B6B")
    static let gyroY = Color(hex: "4ECDC4")
    static let gyroZ = Color(hex: "45B7D1")

    // 温度颜色
    static let temp0 = Color(hex: "FFA726")
    static let temp1 = Color(hex: "FF7043")
    static let temp2 = Color(hex: "FF5722")

    // 通用颜色
    static let textPrimary = Color(hex: "333333")
    static let textSecondary = Color(hex: "666666")
    static let textTertiary = Color(hex: "999999")
    static let darkGray = Color(hex: "424242")

    // 初始化hex颜色
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

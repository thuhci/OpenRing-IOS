//
//  ModelArchitecture.swift
//  OpenRing-iOS
//
//  完全对齐 Android ModelArchitecture.java
//  模型架构枚举
//

import Foundation

/// 模型架构枚举（对齐Android line 1-53）
enum ModelArchitecture: String, CaseIterable, Codable {
    case resnet = "ResNet"
    case transformer = "Transformer"
    case inception = "Inception"
    case classicHrPeak = "Classic Peak (HR)"
    case classicHrFFT = "Classic FFT (HR)"
    case classicRrFFT = "Classic FFT (RR)"
    case classicRrPeak = "Classic Peak (RR)"

    /// 显示名称（对齐Android line 25-27）
    var displayName: String {
        return self.rawValue
    }

    /// 路径前缀（对齐Android line 29-31）
    var pathPrefix: String? {
        switch self {
        case .resnet:
            return "resnet"
        case .transformer:
            return "transformer"
        case .inception:
            return "inception"
        case .classicHrPeak, .classicHrFFT, .classicRrFFT, .classicRrPeak:
            return nil  // 经典算法不需要路径
        }
    }

    /// 是否为经典算法（对齐Android line 33-35）
    var isClassicAlgorithm: Bool {
        return classicType != .none
    }

    /// 经典算法类型（对齐Android line 37-39）
    var classicType: ClassicAlgorithmType {
        switch self {
        case .classicHrPeak:
            return .hrPeak
        case .classicHrFFT:
            return .hrFFT
        case .classicRrFFT:
            return .rrFFT
        case .classicRrPeak:
            return .rrPeak
        default:
            return .none
        }
    }

    /// 经典算法类型枚举（对齐Android line 46-52）
    enum ClassicAlgorithmType {
        case none
        case hrPeak
        case hrFFT
        case rrFFT
        case rrPeak
    }
}

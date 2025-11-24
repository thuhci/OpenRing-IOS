//
//  ModelSelectionConfig.swift
//  OpenRing-iOS
//
//  完全对齐 Android ModelSelectionConfig.java
//  模型选择配置：管理每个任务使用的模型架构
//

import Foundation

/// 模型选择配置（对齐Android line 1-120）
class ModelSelectionConfig: Codable {
    private var missionArchitectures: [String: ModelArchitecture]
    private var customModelPaths: [String: String]
    private var useCustomModels: Bool = false

    /// 初始化器（对齐Android line 16-21）
    init() {
        self.missionArchitectures = [:]
        self.customModelPaths = [:]
        setDefaults()
    }

    /// 设置默认模型架构配置（对齐Android line 26-32）
    private func setDefaults() {
        missionArchitectures["hr"] = .transformer
        missionArchitectures["BP_sys"] = .transformer
        missionArchitectures["BP_dia"] = .transformer
        missionArchitectures["spo2"] = .transformer
        missionArchitectures["resp_rr"] = .resnet
    }

    /// 获取指定任务的模型架构（对齐Android line 37-39）
    func getArchitecture(for mission: String) -> ModelArchitecture {
        return missionArchitectures[mission] ?? .transformer
    }

    /// 设置指定任务的模型架构（对齐Android line 44-61）
    func setArchitecture(for mission: String, architecture: ModelArchitecture) {
        // 验证经典算法与任务的兼容性（对齐Android line 48-59）
        if architecture.isClassicAlgorithm {
            let type = architecture.classicType
            let isSupported = (
                ((type == .hrPeak || type == .hrFFT) && mission == "hr") ||
                ((type == .rrFFT || type == .rrPeak) && mission == "resp_rr")
            )

            if !isSupported {
                print("⚠️ Architecture \(architecture.displayName) is not compatible with mission \(mission)")
                return
            }
        }

        missionArchitectures[mission] = architecture
    }

    /// 获取所有任务的架构配置（对齐Android line 66-68）
    func getAllArchitectures() -> [String: ModelArchitecture] {
        return missionArchitectures
    }

    /// 设置所有任务使用相同的架构（对齐Android line 73-77）
    func setAllArchitectures(_ architecture: ModelArchitecture) {
        let missions = ["hr", "BP_sys", "BP_dia", "spo2", "resp_rr"]
        for mission in missions {
            setArchitecture(for: mission, architecture: architecture)
        }
    }

    /// 设置自定义模型路径（对齐Android line 82-84）
    func setCustomModelPath(for mission: String, path: String) {
        customModelPaths[mission] = path
    }

    /// 获取自定义模型路径（对齐Android line 89-91）
    func getCustomModelPath(for mission: String) -> String? {
        return customModelPaths[mission]
    }

    /// 检查任务是否有自定义模型（对齐Android line 96-98）
    func hasCustomModel(for mission: String) -> Bool {
        guard let path = customModelPaths[mission] else { return false }
        return !path.isEmpty
    }

    /// 启用或禁用自定义模型（对齐Android line 103-105）
    func setUseCustomModels(_ use: Bool) {
        self.useCustomModels = use
    }

    /// 检查是否使用自定义模型（对齐Android line 110-112）
    func isUseCustomModels() -> Bool {
        return useCustomModels
    }

    /// 清空所有自定义模型路径（对齐Android line 117-119）
    func clearCustomModels() {
        customModelPaths.removeAll()
    }

    // MARK: - 持久化支持
    /// 保存配置到 UserDefaults
    func save() {
        if let encoded = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(encoded, forKey: "ModelSelectionConfig")
            print("✅ [ModelConfig] Configuration saved")
        }
    }

    /// 从 UserDefaults 加载配置
    static func load() -> ModelSelectionConfig {
        if let data = UserDefaults.standard.data(forKey: "ModelSelectionConfig"),
           let config = try? JSONDecoder().decode(ModelSelectionConfig.self, from: data) {
            print("📂 [ModelConfig] Configuration loaded")
            return config
        }
        print("📂 [ModelConfig] Using default configuration")
        return ModelSelectionConfig()
    }
}

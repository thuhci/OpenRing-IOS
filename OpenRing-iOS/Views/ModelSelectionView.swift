//
//  ModelSelectionView.swift
//  OpenRing-iOS
//
//  完全对齐 Android ModelSelectionActivity.java
//  模型架构选择界面：允许用户为不同生理指标选择不同的AI模型
//

import SwiftUI
import Combine

/// 模型选择界面（对齐Android ModelSelectionActivity line 1-185）
struct ModelSelectionView: View {
    @StateObject private var viewModel: ModelSelectionViewModel
    @Environment(\.presentationMode) var presentationMode

    let onConfigSaved: (ModelSelectionConfig) -> Void

    init(config: ModelSelectionConfig?, onConfigSaved: @escaping (ModelSelectionConfig) -> Void) {
        _viewModel = StateObject(wrappedValue: ModelSelectionViewModel(config: config))
        self.onConfigSaved = onConfigSaved
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    // 标题（对齐Android line 49-50）
                    Text("Model Architecture Selection")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Color.textPrimary)
                        .padding(.top, 16)

                    // 任务选择器列表（对齐Android line 53-62）
                    VStack(spacing: 16) {
                        MissionSelector(
                            title: "Heart Rate (HR)",
                            mission: "hr",
                            selectedArchitecture: $viewModel.config.hrArchitecture,
                            availableArchitectures: viewModel.getAvailableArchitectures(for: "hr")
                        )

                        MissionSelector(
                            title: "Systolic BP (SYS)",
                            mission: "BP_sys",
                            selectedArchitecture: $viewModel.config.bpSysArchitecture,
                            availableArchitectures: viewModel.getAvailableArchitectures(for: "BP_sys")
                        )

                        MissionSelector(
                            title: "Diastolic BP (DIA)",
                            mission: "BP_dia",
                            selectedArchitecture: $viewModel.config.bpDiaArchitecture,
                            availableArchitectures: viewModel.getAvailableArchitectures(for: "BP_dia")
                        )

                        MissionSelector(
                            title: "Blood Oxygen (SpO2)",
                            mission: "spo2",
                            selectedArchitecture: $viewModel.config.spo2Architecture,
                            availableArchitectures: viewModel.getAvailableArchitectures(for: "spo2")
                        )

                        MissionSelector(
                            title: "Respiration Rate (RR)",
                            mission: "resp_rr",
                            selectedArchitecture: $viewModel.config.rrArchitecture,
                            availableArchitectures: viewModel.getAvailableArchitectures(for: "resp_rr")
                        )
                    }
                    .padding(.horizontal, 16)

                    // 快捷设置按钮（对齐Android line 65-74）
                    VStack(spacing: 12) {
                        Text("Quick Settings")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(Color.textPrimary)

                        Button(action: {
                            viewModel.setAllToDefaults()
                        }) {
                            Text("Set All to Defaults (Transformer/ResNet)")
                                .font(.system(size: 14))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.primary)
                                .cornerRadius(6)
                        }
                    }
                    .padding(.horizontal, 16)

                    // 按钮组（对齐Android line 77-82）
                    HStack(spacing: 12) {
                        Button(action: {
                            presentationMode.wrappedValue.dismiss()
                        }) {
                            Text("Cancel")
                                .font(.system(size: 14))
                                .foregroundColor(Color.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.gray.opacity(0.2))
                                .cornerRadius(6)
                        }

                        Button(action: {
                            confirmSelection()
                        }) {
                            Text("Confirm")
                                .font(.system(size: 14))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.green)
                                .cornerRadius(6)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    /// 确认选择（对齐Android line 176-184）
    private func confirmSelection() {
        let config = viewModel.buildConfig()
        onConfigSaved(config)
        presentationMode.wrappedValue.dismiss()
    }
}

// MARK: - Mission Selector（对齐Android setupMissionSpinner line 85-120）
struct MissionSelector: View {
    let title: String
    let mission: String
    @Binding var selectedArchitecture: ModelArchitecture
    let availableArchitectures: [ModelArchitecture]

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color.textPrimary)

                Menu {
                    ForEach(availableArchitectures, id: \.self) { arch in
                        Button(action: {
                            selectedArchitecture = arch
                        }) {
                            HStack {
                                Text(arch.displayName)
                                if arch == selectedArchitecture {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(selectedArchitecture.displayName)
                            .font(.system(size: 14))
                            .foregroundColor(Color.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12))
                            .foregroundColor(Color.textSecondary)
                    }
                    .padding(12)
                    .background(Color.background)
                    .cornerRadius(6)
                }
            }
            .padding(12)
        }
    }
}

// MARK: - ViewModel
class ModelSelectionViewModel: ObservableObject {
    @Published var config: ModelSelectionConfigData

    init(config: ModelSelectionConfig?) {
        if let provided = config {
            self.config = ModelSelectionConfigData(from: provided)
        } else {
            self.config = ModelSelectionConfigData()
        }
    }

    /// 获取任务可用的架构列表（对齐Android line 129-154）
    func getAvailableArchitectures(for mission: String) -> [ModelArchitecture] {
        var available: [ModelArchitecture] = []

        for arch in ModelArchitecture.allCases {
            if !arch.isClassicAlgorithm {
                available.append(arch)
                continue
            }

            // 检查经典算法兼容性
            let type = arch.classicType
            switch type {
            case .hrPeak, .hrFFT:
                if mission == "hr" {
                    available.append(arch)
                }
            case .rrFFT, .rrPeak:
                if mission == "resp_rr" {
                    available.append(arch)
                }
            default:
                break
            }
        }

        return available
    }

    /// 设置所有为默认模型（对齐Android line 156-174）
    func setAllToDefaults() {
        config.hrArchitecture = .transformer
        config.bpSysArchitecture = .transformer
        config.bpDiaArchitecture = .transformer
        config.spo2Architecture = .transformer
        config.rrArchitecture = .resnet
    }

    /// 构建配置对象（对齐Android line 176-181）
    func buildConfig() -> ModelSelectionConfig {
        let newConfig = ModelSelectionConfig()
        newConfig.setArchitecture(for: "hr", architecture: config.hrArchitecture)
        newConfig.setArchitecture(for: "BP_sys", architecture: config.bpSysArchitecture)
        newConfig.setArchitecture(for: "BP_dia", architecture: config.bpDiaArchitecture)
        newConfig.setArchitecture(for: "spo2", architecture: config.spo2Architecture)
        newConfig.setArchitecture(for: "resp_rr", architecture: config.rrArchitecture)
        return newConfig
    }
}

// MARK: - Config Data（用于@Published绑定）
struct ModelSelectionConfigData {
    var hrArchitecture: ModelArchitecture = .transformer
    var bpSysArchitecture: ModelArchitecture = .transformer
    var bpDiaArchitecture: ModelArchitecture = .transformer
    var spo2Architecture: ModelArchitecture = .transformer
    var rrArchitecture: ModelArchitecture = .resnet

    init() {}

    init(from config: ModelSelectionConfig) {
        self.hrArchitecture = config.getArchitecture(for: "hr")
        self.bpSysArchitecture = config.getArchitecture(for: "BP_sys")
        self.bpDiaArchitecture = config.getArchitecture(for: "BP_dia")
        self.spo2Architecture = config.getArchitecture(for: "spo2")
        self.rrArchitecture = config.getArchitecture(for: "resp_rr")
    }
}

#Preview {
    ModelSelectionView(config: nil, onConfigSaved: { _ in })
}

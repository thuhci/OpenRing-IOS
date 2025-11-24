//
//  MainTabViewModel+InferenceListener.swift
//  OpenRing-iOS
//
//  AI推理结果回调（完全对齐Android MainActivity line 487-578）
//

import Foundation

extension MainTabViewModel: ModelInferenceManager.Listener {

    /// 检查当前信号质量是否良好（对齐Android isSignalQualityGood() line 1826-1829）
    /// - Returns: true 如果信号质量为 EXCELLENT、GOOD 或 FAIR
    private func isSignalQualityGood() -> Bool {
        return vitalSigns.signalQuality != .poor &&
               vitalSigns.signalQuality != .noSignal
    }

    func onHrPredicted(bpm: Int) {
        DispatchQueue.main.async {
            // 对齐Android line 492-502：只在信号质量良好时更新显示
            if self.isSignalQualityGood() {
                self.vitalSigns.heartRate = bpm
                self.vitalSigns.lastUpdate = Date()
                // 写入日志文件（对齐Android recordLog）
                self.recordDataLog("[Model] HR: \(bpm) BPM")
                // 对齐Android line 496-499：累积测量数据用于历史记录
                if self.isMeasuring() {
                    self.measurementHrValues.append(bpm)
                }
            } else {
                // 信号质量差时只写入日志文件，带标注
                self.recordDataLog("[Model] HR: \(bpm) BPM (not displayed - signal quality poor)")
            }
        }
    }

    func onBpSysPredicted(mmHg: Int) {
        DispatchQueue.main.async {
            // 对齐Android line 510-519：只在信号质量良好时更新显示
            if self.isSignalQualityGood() {
                self.vitalSigns.bloodPressureSys = mmHg
                // 写入日志文件（对齐Android recordLog）
                self.recordDataLog("[Model] BP_SYS: \(mmHg) mmHg")
                // 对齐Android line 513-516：累积测量数据用于历史记录
                if self.isMeasuring() {
                    self.measurementBpSysValues.append(mmHg)
                }
            } else {
                self.recordDataLog("[Model] BP_SYS: \(mmHg) mmHg (not displayed - signal quality poor)")
            }
        }
    }

    func onBpDiaPredicted(mmHg: Int) {
        DispatchQueue.main.async {
            // 对齐Android line 527-536：只在信号质量良好时更新显示
            if self.isSignalQualityGood() {
                self.vitalSigns.bloodPressureDia = mmHg
                // 写入日志文件（对齐Android recordLog）
                self.recordDataLog("[Model] BP_DIA: \(mmHg) mmHg")
                // 对齐Android line 530-533：累积测量数据用于历史记录
                if self.isMeasuring() {
                    self.measurementBpDiaValues.append(mmHg)
                }
            } else {
                self.recordDataLog("[Model] BP_DIA: \(mmHg) mmHg (not displayed - signal quality poor)")
            }
        }
    }

    func onSpo2Predicted(percent: Int) {
        DispatchQueue.main.async {
            // 对齐Android line 544-553：只在信号质量良好时更新显示
            if self.isSignalQualityGood() {
                self.vitalSigns.spo2 = percent
                // 写入日志文件（对齐Android recordLog）
                self.recordDataLog("[Model] SpO2: \(percent) %")
                // 对齐Android line 547-550：累积测量数据用于历史记录
                if self.isMeasuring() {
                    self.measurementSpo2Values.append(percent)
                }
            } else {
                self.recordDataLog("[Model] SpO2: \(percent) % (not displayed - signal quality poor)")
            }
        }
    }

    func onRrPredicted(brpm: Int) {
        DispatchQueue.main.async {
            // 对齐Android line 561-570：只在信号质量良好时更新显示
            if self.isSignalQualityGood() {
                self.vitalSigns.respiratoryRate = brpm
                // 写入日志文件（对齐Android recordLog）
                self.recordDataLog("[Model] RR: \(brpm) brpm")
                // 对齐Android line 564-567：累积测量数据用于历史记录
                if self.isMeasuring() {
                    self.measurementRrValues.append(brpm)
                }
            } else {
                self.recordDataLog("[Model] RR: \(brpm) brpm (not displayed - signal quality poor)")
            }
        }
    }

    func onDebugLog(message: String) {
        // 注释掉模型推理日志，避免影响蓝牙连接debug
        // print("ModelInference: \(message)")
    }
}

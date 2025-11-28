//
//  ModelInferenceManager.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//  完整复刻自 Android ModelInferenceManager.java
//  使用PyTorch Mobile进行生命体征AI推理
//

import Foundation

/// AI模型推理管理器
class ModelInferenceManager {
    // MARK: - Types
    enum Mission: String {
        case HR = "hr"
        case BP_SYS = "BP_sys"
        case BP_DIA = "BP_dia"
        case SPO2 = "spo2"
        case RR = "resp_rr"
    }

    // MARK: - Callback Protocol
    protocol Listener: AnyObject {
        func onHrPredicted(bpm: Int)
        func onBpSysPredicted(mmHg: Int)
        func onBpDiaPredicted(mmHg: Int)
        func onSpo2Predicted(percent: Int)
        func onRrPredicted(brpm: Int)
        func onDebugLog(message: String)
    }

    // MARK: - Properties
    private let sampleRateHz = 25
    private var windowSeconds = 30  // 所有模型统一使用30秒窗口（对齐Android line 52）
    private let rrWindowSeconds = 30  // RR也使用30秒窗口（对齐Android line 54）
    private let targetFs = 100
    private var hasLoggedBundleContents = false  // 只记录一次Bundle内容

    // 数据缓冲区（对齐Android line 57-61）
    private var greenBuf: [Float] = []
    private var redBuf: [Float] = []   // 添加Red通道缓冲区
    private var irBuf: [Float] = []
    private var irBufRR: [Float] = []  // RR专用

    // 推理间隔控制
    private let inferenceIntervalMs: Int64 = 2000  // 2秒
    private let inferenceIntervalMsRR: Int64 = 5000  // 5秒
    private var lastInferenceTimeMs: Int64 = 0
    private var lastInferenceTimeMsRR: Int64 = 0

    // 平滑滤波
    private let smoothingWindowSize = 5
    private var hrHistory: [Int] = []
    private var bpSysHistory: [Int] = []
    private var bpDiaHistory: [Int] = []
    private var spo2History: [Int] = []
    private var rrHistory: [Int] = []

    // PyTorch模型
    private var hrModels: [TorchModule] = []
    private var bpSysModels: [TorchModule] = []
    private var bpDiaModels: [TorchModule] = []
    private var spo2Models: [TorchModule] = []
    private var rrModels: [TorchModule] = []

    private weak var listener: Listener?

    // 模型选择配置（对齐Android MainActivity line 145）
    private var modelConfig: ModelSelectionConfig = ModelSelectionConfig.load()

    // 日志文件
    private var logFileHandle: FileHandle?
    private var logFilePath: String?

    // 信号质量跟踪（对齐Android line 109）
    private var currentSignalQuality: SignalQuality = .noSignal

    // ✅ 深度学习HR低值回退阈值（对齐Android line 94）
    private let DL_HR_FALLBACK_THRESHOLD_BPM = 50

    // MARK: - Initialization
    init(listener: Listener) {
        self.listener = listener
        initializeFileLogging()
    }

    deinit {
        closeFileLogging()
    }

    // MARK: - 文件日志
    private func initializeFileLogging() {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let logDir = documentsPath.appendingPathComponent("OpenRingLogs")

        do {
            try FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)

            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyyMMdd_HHmmss"
            let fileName = "ModelInference_\(dateFormatter.string(from: Date())).txt"
            let logFile = logDir.appendingPathComponent(fileName)

            FileManager.default.createFile(atPath: logFile.path, contents: nil)
            logFileHandle = FileHandle(forWritingAtPath: logFile.path)
            logFilePath = logFile.path

            logDebug("=================================================================")
            logDebug("Model Inference Log Started: \(Date())")
            logDebug("Log File: \(logFile.path)")
            logDebug("=================================================================\n")

        } catch {
            print("Failed to initialize file logging: \(error)")
        }
    }

    private func closeFileLogging() {
        logDebug("\n=================================================================")
        logDebug("Model Inference Log Ended: \(Date())")
        logDebug("=================================================================")

        logFileHandle?.closeFile()
        logFileHandle = nil
    }

    private func logDebug(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .medium)
        let logMessage = "[\(timestamp)] \(message)\n"

        // 注释掉模型推理日志，避免影响蓝牙连接debug
        // print("🔍 MODEL_INFERENCE 🔍 \(message)")
        listener?.onDebugLog(message: message)

        if let data = logMessage.data(using: .utf8) {
            logFileHandle?.write(data)
        }
    }

    // MARK: - 模型初始化
    func initializeModels() {
        logDebug("Initializing PyTorch models with configuration...")

        // 使用配置加载模型（对齐Android setModelSelectionConfig）
        loadModelsWithConfig()
    }

    /// 根据配置加载所有模型
    private func loadModelsWithConfig() {
        logDebug("=== Starting model loading with configuration ===")

        // 加载HR模型
        let hrArch = modelConfig.getArchitecture(for: "hr")
        logDebug("HR architecture: \(hrArch.displayName)")
        loadModels(mission: .HR, architecture: hrArch, missionName: "hr")

        // 加载BP模型
        let bpArch = modelConfig.getArchitecture(for: "BP_sys")  // BP_sys和BP_dia使用相同架构
        logDebug("BP architecture: \(bpArch.displayName)")
        loadModels(mission: .BP_SYS, architecture: bpArch, missionName: "BP_sys")
        loadModels(mission: .BP_DIA, architecture: bpArch, missionName: "BP_dia")

        // 加载SpO2模型
        let spo2Arch = modelConfig.getArchitecture(for: "spo2")
        logDebug("SpO2 architecture: \(spo2Arch.displayName)")
        loadModels(mission: .SPO2, architecture: spo2Arch, missionName: "spo2")

        // 加载RR模型
        let rrArch = modelConfig.getArchitecture(for: "resp_rr")
        logDebug("RR architecture: \(rrArch.displayName)")
        loadModels(mission: .RR, architecture: rrArch, missionName: "resp_rr")

        logDebug("=== Model initialization completed ===")
        logDebug("Loaded models: HR=\(hrModels.count), BP_sys=\(bpSysModels.count), BP_dia=\(bpDiaModels.count), SpO2=\(spo2Models.count), RR=\(rrModels.count)")

        if hrModels.isEmpty {
            logDebug("WARNING: No HR models loaded!")
        }
        if bpSysModels.isEmpty {
            logDebug("WARNING: No BP_SYS models loaded!")
        }
        if bpDiaModels.isEmpty {
            logDebug("WARNING: No BP_DIA models loaded!")
        }
        if spo2Models.isEmpty {
            logDebug("WARNING: No SpO2 models loaded!")
        }
        if rrModels.isEmpty {
            logDebug("WARNING: No RR models loaded!")
        }
    }

    /// 设置模型选择配置（对齐Android MainActivity line 2736-2740）
    func setModelSelectionConfig(_ config: ModelSelectionConfig) {
        self.modelConfig = config
        config.save()  // 保存配置
        logDebug("Model configuration updated")
    }

    /// 重新加载模型（对齐Android MainActivity line 2739）
    func reloadModels() {
        logDebug("Reloading models...")

        // 清空现有模型
        hrModels.removeAll()
        bpSysModels.removeAll()
        bpDiaModels.removeAll()
        spo2Models.removeAll()
        rrModels.removeAll()

        // 重新加载
        loadModelsWithConfig()

        // 输出配置信息
        var configInfo = "Model configuration:\n"
        configInfo += "  HR: \(modelConfig.getArchitecture(for: "hr").displayName)\n"
        configInfo += "  BP_SYS: \(modelConfig.getArchitecture(for: "BP_sys").displayName)\n"
        configInfo += "  BP_DIA: \(modelConfig.getArchitecture(for: "BP_dia").displayName)\n"
        configInfo += "  SpO2: \(modelConfig.getArchitecture(for: "spo2").displayName)\n"
        configInfo += "  RR: \(modelConfig.getArchitecture(for: "resp_rr").displayName)"
        logDebug(configInfo)
    }

    /// 获取当前配置
    func getCurrentConfig() -> ModelSelectionConfig {
        return modelConfig
    }

    /// 根据架构和任务名加载模型
    private func loadModels(mission: Mission, architecture: ModelArchitecture, missionName: String) {
        // 如果是经典算法，不需要加载模型
        if architecture.isClassicAlgorithm {
            logDebug("Using classic algorithm for \(missionName): \(architecture.displayName)")
            return
        }

        // 构建模型目录路径
        guard let pathPrefix = architecture.pathPrefix else {
            logDebug("ERROR: No path prefix for architecture \(architecture.displayName)")
            return
        }

        // 根据架构和任务名构建目录名
        // 注意：HR使用单通道IR (all-ir)，BP/SpO2使用双通道IR+Red (all-irred)，RR使用单通道IR (all-ir)
        let directory: String
        if missionName == "resp_rr" {
            // RR: resnet-ring1-rr-all-ir/resp_rr
            directory = "\(pathPrefix)-ring1-rr-all-ir/\(missionName)"
        } else if missionName == "BP_sys" || missionName == "BP_dia" {
            // BP: transformer-ring1-bp-all-irred/BP_sys (或 BP_dia)
            directory = "\(pathPrefix)-ring1-bp-all-irred/\(missionName)"
        } else if missionName == "hr" {
            // HR: transformer-ring1-hr-all-ir/hr (单通道IR，不是irred)
            directory = "\(pathPrefix)-ring1-\(missionName)-all-ir/\(missionName)"
        } else {
            // SpO2: transformer-ring1-spo2-all-irred/spo2
            directory = "\(pathPrefix)-ring1-\(missionName)-all-irred/\(missionName)"
        }

        loadModelsFromDirectory(mission: mission, directory: directory)
    }

    /// 从指定目录加载模型
    private func loadModelsFromDirectory(mission: Mission, directory: String) {
        // 调试：列出Bundle中实际存在的目录（只输出一次）
        if !hasLoggedBundleContents {
            hasLoggedBundleContents = true
            if let resourceURL = Bundle.main.resourceURL {
                logDebug("=== Bundle Diagnostics ===")
                logDebug("Bundle resourceURL: \(resourceURL.path)")
                if let contents = try? FileManager.default.contentsOfDirectory(atPath: resourceURL.path) {
                    let ptFiles = contents.filter { $0.hasSuffix(".pt") }
                    logDebug("Found \(ptFiles.count) .pt files in Bundle root")
                    logDebug("Bundle root .pt files: \(ptFiles.joined(separator: ", "))")
                }
                logDebug("=== End Bundle Diagnostics ===")
            }
        }

        // 方法0: 尝试从Bundle根目录直接加载.pt文件（Xcode可能扁平化了目录结构）
        if let resourceURL = Bundle.main.resourceURL {
            loadModelsFromBundleRoot(mission: mission, bundleURL: resourceURL)
            // 如果成功加载了模型，直接返回
            switch mission {
            case .HR where !hrModels.isEmpty: return
            case .BP_SYS where !bpSysModels.isEmpty: return
            case .BP_DIA where !bpDiaModels.isEmpty: return
            case .SPO2 where !spo2Models.isEmpty: return
            case .RR where !rrModels.isEmpty: return
            default: break
            }
        }

        // 方法1: 尝试从Bundle资源目录加载（保留目录结构的情况）
        if let bundlePath = Bundle.main.resourceURL?.appendingPathComponent("models").appendingPathComponent(directory) {
            logDebug("Trying Bundle path: \(bundlePath.path)")
            if FileManager.default.fileExists(atPath: bundlePath.path) {
                loadModelsFromPath(mission: mission, missionPath: bundlePath)
                return
            }
        }

        // 方法2: 尝试从Documents目录加载（可能用户手动复制的）
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let docModelsPath = documentsPath.appendingPathComponent("models").appendingPathComponent(directory)
        logDebug("Trying Documents path: \(docModelsPath.path)")
        if FileManager.default.fileExists(atPath: docModelsPath.path) {
            loadModelsFromPath(mission: mission, missionPath: docModelsPath)
            return
        }

        // 方法3: 尝试开发环境路径（仅用于调试）
        #if DEBUG
        let projectPath = documentsPath.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let devModelsPath = projectPath.appendingPathComponent("OpenRing-iOS/Resources/models").appendingPathComponent(directory)
        logDebug("Trying development path: \(devModelsPath.path)")
        if FileManager.default.fileExists(atPath: devModelsPath.path) {
            loadModelsFromPath(mission: mission, missionPath: devModelsPath)
            return
        }
        #endif

        logDebug("ERROR: Model directory not found for \(mission.rawValue)")
        logDebug("ERROR: Searched paths but none exist. Please ensure models are included in app bundle.")
    }

    /// 从Bundle根目录加载扁平化的.pt文件
    private func loadModelsFromBundleRoot(mission: Mission, bundleURL: URL) {
        guard let contents = try? FileManager.default.contentsOfDirectory(atPath: bundleURL.path) else {
            return
        }

        let ptFiles = contents.filter { $0.hasSuffix("_best_ts.pt") }

        // 根据任务类型匹配文件名模式
        let missionPattern: String
        switch mission {
        case .HR:
            missionPattern = "-hr-"
        case .BP_SYS:
            missionPattern = "-bp-all-irred_BP_sys_"
        case .BP_DIA:
            missionPattern = "-bp-all-irred_BP_dia_"
        case .SPO2:
            missionPattern = "-spo2-"
        case .RR:
            missionPattern = "-rr-"
        }

        let matchingFiles = ptFiles.filter { $0.contains(missionPattern) }

        logDebug("Loading \(mission.rawValue) from Bundle root: found \(matchingFiles.count) matching files")

        for fileName in matchingFiles {
            let filePath = bundleURL.appendingPathComponent(fileName).path

            // 检查文件是否存在
            var isDirectory: ObjCBool = false
            if !FileManager.default.fileExists(atPath: filePath, isDirectory: &isDirectory) {
                logDebug("ERROR: Model file does not exist: \(filePath)")
                continue
            }

            // 检查文件大小
            if let attrs = try? FileManager.default.attributesOfItem(atPath: filePath),
               let fileSize = attrs[.size] as? UInt64 {
                logDebug("Attempting to load \(fileName) (size: \(fileSize) bytes)")
            }

            do {
                // 尝试加载模型，捕获异常
                if let module = try? TorchModule(fileAtPath: filePath) {
                    switch mission {
                    case .HR:
                        hrModels.append(module)
                    case .BP_SYS:
                        bpSysModels.append(module)
                    case .BP_DIA:
                        bpDiaModels.append(module)
                    case .SPO2:
                        spo2Models.append(module)
                    case .RR:
                        rrModels.append(module)
                    }
                    logDebug("✅ Successfully loaded \(mission.rawValue) model: \(fileName)")
                } else {
                    logDebug("❌ TorchModule returned nil for: \(fileName)")
                    logDebug("   This usually means the model file is not a valid TorchScript model")
                    logDebug("   File path: \(filePath)")
                }
            } catch {
                logDebug("❌ Exception loading \(fileName): \(error.localizedDescription)")
            }
        }
    }

    /// 从指定路径加载模型文件
    private func loadModelsFromPath(mission: Mission, missionPath: URL) {
        logDebug("Loading \(mission.rawValue) from: \(missionPath.path)")

        // 检查目录是否存在
        var isDirectory: ObjCBool = false
        if !FileManager.default.fileExists(atPath: missionPath.path, isDirectory: &isDirectory) {
            logDebug("ERROR: Model directory does not exist: \(missionPath.path)")
            return
        }
        if !isDirectory.boolValue {
            logDebug("ERROR: Path is not a directory: \(missionPath.path)")
            return
        }

        do {
            let folds = try FileManager.default.contentsOfDirectory(atPath: missionPath.path)
            logDebug("Found \(folds.count) items in \(mission.rawValue) directory")

            for fold in folds where fold.hasPrefix("Fold-") {
                let foldPath = missionPath.appendingPathComponent(fold)
                let files = try FileManager.default.contentsOfDirectory(atPath: foldPath.path)

                // 加载.pt模型文件
                if let ptFile = files.first(where: { $0.hasSuffix("_best_ts.pt") }) {
                    let modelPath = foldPath.appendingPathComponent(ptFile).path

                    if let module = TorchModule(fileAtPath: modelPath) {
                        switch mission {
                        case .HR:
                            hrModels.append(module)
                        case .BP_SYS:
                            bpSysModels.append(module)
                        case .BP_DIA:
                            bpDiaModels.append(module)
                        case .SPO2:
                            spo2Models.append(module)
                        case .RR:
                            rrModels.append(module)
                        }

                        logDebug("Loaded model: \(mission.rawValue) - \(fold)")
                    } else {
                        logDebug("ERROR loading model \(mission.rawValue)/\(fold)")
                    }
                }
            }
        } catch {
            logDebug("ERROR loading models for \(mission.rawValue): \(error)")
        }
    }

    // MARK: - 信号质量更新（对齐Android line 548-560）
    /// 更新当前信号质量
    /// 应该在VitalSignsProcessor更新信号质量时调用
    func updateSignalQuality(_ quality: SignalQuality) {
        let previousQuality = self.currentSignalQuality
        self.currentSignalQuality = quality

        // 当信号质量从非NO_SIGNAL变为NO_SIGNAL时，清空缓冲区
        if quality == .noSignal && previousQuality != .noSignal {
            logDebug("Signal quality dropped to NO_SIGNAL, clearing buffers")
            reset()
        }

        // 记录信号质量变化
        if quality == .noSignal || quality == .poor {
            logDebug("Signal quality is \(quality.rawValue), data buffering will be paused")
        }
    }

    // MARK: - 数据输入（完全对齐Android onSensorData line 562-617）
    func onSensorData(green: Int, red: Int, ir: Int, accX: Int16, accY: Int16, accZ: Int16, timestampMs: Int64) {
        // ✅ 关键修复：只有当信号质量为GOOD/EXCELLENT/FAIR时才缓冲数据（对齐Android line 564-566）
        guard currentSignalQuality == .good ||
              currentSignalQuality == .excellent ||
              currentSignalQuality == .fair else {
            // 信号质量差时完全跳过数据缓冲
            logDebug("Skipping data buffering due to poor signal quality: \(currentSignalQuality.rawValue)")
            return
        }

        // 逐点接收数据（对齐Android line 569-571）
        greenBuf.append(Float(green))
        redBuf.append(Float(red))   // 采集Red通道
        irBuf.append(Float(ir))
        irBufRR.append(Float(ir))

        // 维护缓冲区大小（对齐Android line 572-580）
        let maxSize = sampleRateHz * windowSeconds  // 30秒 × 25Hz = 750 samples
        let maxSizeRR = sampleRateHz * rrWindowSeconds

        while greenBuf.count > maxSize {
            greenBuf.removeFirst()
            redBuf.removeFirst()
            irBuf.removeFirst()
        }

        while irBufRR.count > maxSizeRR {
            irBufRR.removeFirst()
        }

        // 调试：每100个样本记录一次缓冲区状态（对齐Android line 583-587）
        if greenBuf.count % 100 == 0 && greenBuf.count > 0 {
            logDebug("Buffer status: HR/BP/SpO2=\(redBuf.count)/\(maxSize), RR=\(irBufRR.count)/\(maxSizeRR) samples (need \(5 * sampleRateHz) to start)")
        }

        // 推理间隔控制（对齐Android line 589-611）
        let currentTime = Int64(Date().timeIntervalSince1970 * 1000)

        // HR/BP/SpO2推理（每2秒，对齐Android line 589-599）
        if currentTime - lastInferenceTimeMs >= inferenceIntervalMs {
            lastInferenceTimeMs = currentTime

            // 至少需要5秒数据才开始推理（对齐Android line 590）
            let minSamples = 5 * sampleRateHz  // 5秒 × 25Hz = 125 samples
            if redBuf.count >= minSamples && irBuf.count >= minSamples {
                let actualSeconds = Float(redBuf.count) / Float(sampleRateHz)
                logDebug("HR/BP/SpO2 inference with \(actualSeconds)s data (target: \(windowSeconds)s)")
                predictHeartRate()
                predictBloodPressure()
                predictSpO2()
            }
        }

        // RR推理（每5秒，对齐Android line 601-611）
        if currentTime - lastInferenceTimeMsRR >= inferenceIntervalMsRR {
            lastInferenceTimeMsRR = currentTime

            // RR至少需要15秒数据（对齐Android line 602）
            let minSamplesRR = 15 * sampleRateHz
            if irBufRR.count >= minSamplesRR {
                let actualSeconds = Float(irBufRR.count) / Float(sampleRateHz)
                logDebug("RR inference with \(actualSeconds)s data (target: \(rrWindowSeconds)s)")
                predictRespiratoryRate()
            }
        }
    }

    // 保留旧接口用于向后兼容（已弃用）
    @available(*, deprecated, message: "Use onSensorData instead")
    func processPPGData(green: [Int], ir: [Int]) {
        for i in 0..<min(green.count, ir.count) {
            onSensorData(green: green[i], red: 0, ir: ir[i], accX: 0, accY: 0, accZ: 0, timestampMs: 0)
        }
    }

    // MARK: - 心率推理（完全对齐Android line 690-783）
    // 关键：HR必须使用和BP/SpO2相同的预处理流程（滤波后再提取）
    private func predictHeartRate() {
        let hrStart = Date().timeIntervalSince1970 * 1000

        let inputSize = sampleRateHz * windowSeconds
        let targetLength = targetFs * windowSeconds

        // 关键修复：HR必须先经过与BP/SpO2相同的预处理（对齐Android line 589-612）
        // 1. 重采样Red+IR双通道
        guard let resampledRed = resampleBufferWithPadding(buffer: Array(redBuf), targetLength: targetLength),
              let resampledIr = resampleBufferWithPadding(buffer: Array(irBuf), targetLength: targetLength) else {
            logDebug("HR resample failed")
            return
        }
        logDebug("HR resampled - Red: \(redBuf.count)→\(resampledRed.count), IR: \(irBuf.count)→\(resampledIr.count)")

        // 2. 应用滤波器（0.5-3 Hz）- 对齐Android line 598-600
        let filteredRed = SignalFilters.PhysiologicalSignalFilter.filter(resampledRed)
        let filteredIr = SignalFilters.PhysiologicalSignalFilter.filter(resampledIr)
        logDebug("HR filtered (0.5-3 Hz) - Red range: [\(filteredRed.min() ?? 0), \(filteredRed.max() ?? 0)], IR range: [\(filteredIr.min() ?? 0), \(filteredIr.max() ?? 0)]")

        // ✅ 对齐Android line 695-699：检查数据是否足够，不够则使用Classic Peak作为fallback
        let availableSamples = redBuf.count
        let requiredSamples = sampleRateHz * windowSeconds
        let hasFullHrWindow = availableSamples >= requiredSamples

        if !hrModels.isEmpty && !hasFullHrWindow {
            // 数据不足，使用Classic Peak算法作为临时fallback
            logDebug("HR fallback: insufficient data for DL (\(availableSamples)/\(requiredSamples)), using classic PEAK temporarily")
            let hrValue = ClassicAlgorithmProcessor.estimateHrByPeak(filteredIr, sampleRate: targetFs)

            let hrTime = Int64(Date().timeIntervalSince1970 * 1000 - hrStart)
            if !hrValue.isNaN && hrValue > 0 {
                var rawValue = Int(hrValue.rounded())
                rawValue = max(40, min(200, rawValue))
                let smoothedValue = smoothValue(rawValue: rawValue, history: &hrHistory)
                listener?.onHrPredicted(bpm: smoothedValue)
                logDebug("HR=\(smoothedValue) bpm (raw=\(rawValue), classic fallback, \(hrTime)ms)")
            } else {
                logDebug("Classic HR estimation failed or invalid (\(hrTime)ms)")
            }
            return
        }

        guard !hrModels.isEmpty else { return }

        // 3. 交错组合为双通道 [IR, Red]（对齐Android line 602-609）
        var input = [Float](repeating: 0, count: targetLength * 2)
        for i in 0..<targetLength {
            input[i * 2] = filteredIr[i]      // channel 0 (IR)
            input[i * 2 + 1] = filteredRed[i] // channel 1 (Red)
        }

        // 4. 归一化双通道（对齐Android line 612）
        normalizeInPlace(&input, channels: 2, length: targetLength)

        // 5. 从已滤波和归一化的双通道中提取IR通道用于HR（对齐Android line 624-627）
        var hrInput = [Float](repeating: 0, count: targetLength)
        for i in 0..<targetLength {
            hrInput[i] = input[i * 2]  // 提取IR通道（index 0）
        }

        // 6. 对提取的单通道再次归一化（对齐Android line 629-643）
        var mean: Float = 0
        for value in hrInput {
            mean += value
        }
        mean /= Float(hrInput.count)

        var variance: Float = 0
        for value in hrInput {
            let diff = value - mean
            variance += diff * diff
        }
        var std = sqrt(variance / Float(max(1, hrInput.count - 1)))
        if std < 1e-6 { std = 1.0 }

        for i in 0..<hrInput.count {
            hrInput[i] = (hrInput[i] - mean) / std
        }

        // 7. 创建Tensor [1, targetLength, 1]（对齐Android line 645）
        let shape = [1, targetLength, 1] as [NSNumber]
        let data = hrInput.map { NSNumber(value: $0) }

        guard let inputTensor = TorchTensor(data: data, shape: shape) else {
            logDebug("ERROR: Failed to create HR input tensor")
            return
        }

        // 8. 多模型预测（对齐Android line 647）
        logDebug("HR inference - using \(hrModels.count) models")
        var predictions: [Float] = []
        for (idx, model) in hrModels.enumerated() {
            guard let outputArray = model.forward([inputTensor])?.first else {
                logDebug("HR model \(idx) returned nil")
                continue
            }
            let value = outputArray.floatValue
            predictions.append(value)
            logDebug("HR model \(idx) output: \(value)")
        }

        // ✅ 对齐Android line 760-783：处理预测结果并应用DL低值fallback
        let hrTime = Int64(Date().timeIntervalSince1970 * 1000 - hrStart)
        if !predictions.isEmpty {
            let avgPrediction = predictions.reduce(0, +) / Float(predictions.count)
            var dlRawValue = Int(avgPrediction.rounded())
            var finalRawValue = dlRawValue

            // ✅ 对齐Android line 765-776：当深度学习HR结果偏低时，尝试使用Peak回退
            if dlRawValue < DL_HR_FALLBACK_THRESHOLD_BPM {
                let peakHr = ClassicAlgorithmProcessor.estimateHrByPeak(filteredIr, sampleRate: targetFs)
                if !peakHr.isNaN && peakHr > 0 {
                    var peakRaw = Int(peakHr.rounded())
                    peakRaw = max(40, min(200, peakRaw))
                    finalRawValue = peakRaw
                    logDebug("HR DL fallback to Peak: dl_raw=\(dlRawValue) bpm, peak_raw=\(peakRaw) bpm")
                } else {
                    logDebug("HR DL value \(dlRawValue) bpm < \(DL_HR_FALLBACK_THRESHOLD_BPM) bpm, but Peak fallback invalid (NaN or <=0) - keep DL value")
                }
            }

            // ✅ 对齐Android line 778-783：限制范围并平滑
            finalRawValue = max(40, min(200, finalRawValue))
            let smoothedValue = smoothValue(rawValue: finalRawValue, history: &hrHistory)
            listener?.onHrPredicted(bpm: smoothedValue)
            logDebug("HR=\(smoothedValue) bpm (raw=\(finalRawValue), \(hrTime)ms)")
        } else {
            logDebug("HR inference failed - no valid predictions from \(hrModels.count) models (\(hrTime)ms)")
        }
    }

    // MARK: - 血压推理（对齐Android line 578-702，使用双通道Red+IR）
    private func predictBloodPressure() {
        guard !bpSysModels.isEmpty, !bpDiaModels.isEmpty else { return }

        let inputSize = sampleRateHz * windowSeconds
        let targetLength = targetFs * windowSeconds  // 30 * 100 = 3000 samples

        // 使用Red + IR（而非Green + IR）来匹配训练时的数据（对齐Android line 589-591）
        guard let resampledRed = resampleBufferWithPadding(buffer: Array(redBuf), targetLength: targetLength),
              let resampledIr = resampleBufferWithPadding(buffer: Array(irBuf), targetLength: targetLength) else {
            logDebug("BP resample failed")
            return
        }
        logDebug("BP resampled - Red: \(redBuf.count)→\(resampledRed.count), IR: \(irBuf.count)→\(resampledIr.count)")

        // 应用带通滤波器（0.5-3 Hz）对齐Android line 598-600
        let filteredRed = SignalFilters.PhysiologicalSignalFilter.filter(resampledRed)
        let filteredIr = SignalFilters.PhysiologicalSignalFilter.filter(resampledIr)
        logDebug("BP filtered (0.5-3 Hz) - Red range: [\(filteredRed.min()!), \(filteredRed.max()!)], IR range: [\(filteredIr.min()!), \(filteredIr.max()!)]")

        // 交错组合：通道顺序为 [IR, Red]（对齐Android line 602-609）
        var inputArray: [Float] = []
        for i in 0..<targetLength {
            inputArray.append(filteredIr[i])   // channel 0 (IR)
            inputArray.append(filteredRed[i])  // channel 1 (Red)
        }

        // 归一化双通道（对齐Android line 612）
        normalizeInPlace(&inputArray, channels: 2, length: targetLength)

        // 创建Tensor [1, targetLength, 2]（对齐Android line 523）
        let shape = [1, targetLength, 2] as [NSNumber]
        let data = inputArray.map { NSNumber(value: $0) }

        guard let inputTensor = TorchTensor(data: data, shape: shape) else {
            logDebug("ERROR: Failed to create BP input tensor")
            return
        }

        // 收缩压
        logDebug("BP_SYS inference - using \(bpSysModels.count) models")
        var sysPredictions: [Float] = []
        for (idx, model) in bpSysModels.enumerated() {
            guard let outputTensor = model.forward([inputTensor])?.first else {
                logDebug("BP_SYS model \(idx) returned nil")
                continue
            }
            let value = outputTensor.floatValue
            sysPredictions.append(value)
            logDebug("BP_SYS model \(idx) output: \(value)")
        }

        if !sysPredictions.isEmpty {
            let avgSys = sysPredictions.reduce(0, +) / Float(sysPredictions.count)
            let sys = Int(avgSys.rounded())
            logDebug("BP_SYS raw prediction: \(sys) mmHg (avg of \(sysPredictions.count) models)")

            if sys >= 80 && sys <= 180 {
                let smoothedSys = smoothValue(rawValue: sys, history: &bpSysHistory)
                listener?.onBpSysPredicted(mmHg: smoothedSys)
                logDebug("BP_SYS predicted: \(sys) -> smoothed: \(smoothedSys) mmHg")
            } else {
                logDebug("BP_SYS out of range: \(sys) mmHg (valid: 80-180)")
            }
        } else {
            logDebug("BP_SYS inference failed - no valid predictions from \(bpSysModels.count) models")
        }

        // 舒张压
        logDebug("BP_DIA inference - using \(bpDiaModels.count) models")
        var diaPredictions: [Float] = []
        for (idx, model) in bpDiaModels.enumerated() {
            guard let outputTensor = model.forward([inputTensor])?.first else {
                logDebug("BP_DIA model \(idx) returned nil")
                continue
            }
            let value = outputTensor.floatValue
            diaPredictions.append(value)
            logDebug("BP_DIA model \(idx) output: \(value)")
        }

        if !diaPredictions.isEmpty {
            let avgDia = diaPredictions.reduce(0, +) / Float(diaPredictions.count)
            let dia = Int(avgDia.rounded())
            logDebug("BP_DIA raw prediction: \(dia) mmHg (avg of \(diaPredictions.count) models)")

            if dia >= 50 && dia <= 120 {
                let smoothedDia = smoothValue(rawValue: dia, history: &bpDiaHistory)
                listener?.onBpDiaPredicted(mmHg: smoothedDia)
                logDebug("BP_DIA predicted: \(dia) -> smoothed: \(smoothedDia) mmHg")
            } else {
                logDebug("BP_DIA out of range: \(dia) mmHg (valid: 50-120)")
            }
        } else {
            logDebug("BP_DIA inference failed - no valid predictions from \(bpDiaModels.count) models")
        }
    }

    // MARK: - 血氧推理（对齐Android line 686-698，使用双通道Red+IR）
    private func predictSpO2() {
        guard !spo2Models.isEmpty else { return }

        let inputSize = sampleRateHz * windowSeconds
        let targetLength = targetFs * windowSeconds

        // 使用Red + IR（对齐Android，与BP相同的预处理）
        guard let resampledRed = resampleBufferWithPadding(buffer: Array(redBuf), targetLength: targetLength),
              let resampledIr = resampleBufferWithPadding(buffer: Array(irBuf), targetLength: targetLength) else {
            logDebug("SpO2 resample failed")
            return
        }
        logDebug("SpO2 resampled - Red: \(redBuf.count)→\(resampledRed.count), IR: \(irBuf.count)→\(resampledIr.count)")

        // 应用带通滤波器
        let filteredRed = SignalFilters.PhysiologicalSignalFilter.filter(resampledRed)
        let filteredIr = SignalFilters.PhysiologicalSignalFilter.filter(resampledIr)
        logDebug("SpO2 filtered (0.5-3 Hz) - Red range: [\(filteredRed.min()!), \(filteredRed.max()!)], IR range: [\(filteredIr.min()!), \(filteredIr.max()!)]")

        // 交错组合：通道顺序为 [IR, Red]
        var inputArray: [Float] = []
        for i in 0..<targetLength {
            inputArray.append(filteredIr[i])   // channel 0 (IR)
            inputArray.append(filteredRed[i])  // channel 1 (Red)
        }

        // 归一化双通道
        normalizeInPlace(&inputArray, channels: 2, length: targetLength)

        // 创建Tensor [1, targetLength, 2]
        let shape = [1, targetLength, 2] as [NSNumber]
        let data = inputArray.map { NSNumber(value: $0) }

        guard let inputTensor = TorchTensor(data: data, shape: shape) else {
            logDebug("ERROR: Failed to create SpO2 input tensor")
            return
        }

        logDebug("SpO2 inference - using \(spo2Models.count) models")
        var predictions: [Float] = []
        for (idx, model) in spo2Models.enumerated() {
            guard let outputTensor = model.forward([inputTensor])?.first else {
                logDebug("SpO2 model \(idx) returned nil")
                continue
            }
            let value = outputTensor.floatValue
            predictions.append(value)
            logDebug("SpO2 model \(idx) output: \(value)")
        }

        if !predictions.isEmpty {
            let avgPrediction = predictions.reduce(0, +) / Float(predictions.count)
            let spo2 = Int(avgPrediction.rounded())
            logDebug("SpO2 raw prediction: \(spo2)% (avg of \(predictions.count) models)")

            if spo2 >= 70 && spo2 <= 100 {
                let smoothedSpO2 = smoothValue(rawValue: spo2, history: &spo2History)
                listener?.onSpo2Predicted(percent: smoothedSpO2)
                logDebug("SpO2 predicted: \(spo2) -> smoothed: \(smoothedSpO2) %")
            } else {
                logDebug("SpO2 out of range: \(spo2)% (valid: 70-100)")
            }
        } else {
            logDebug("SpO2 inference failed - no valid predictions from \(spo2Models.count) models")
        }
    }

    // MARK: - 呼吸率推理（完全对齐Android line 901-969）
    private func predictRespiratoryRate() {
        let rrStart = Date().timeIntervalSince1970 * 1000

        // RR使用单通道IR，窗口30秒（对齐Android line 616-617）
        let inputSize = sampleRateHz * rrWindowSeconds
        let targetLength = targetFs * rrWindowSeconds  // 30秒 × 100Hz = 3000 samples

        // 重采样IR通道到目标采样率
        guard let resampledIr = resampleBufferWithPadding(buffer: Array(irBufRR), targetLength: targetLength) else {
            logDebug("RR resample failed due to insufficient data")
            return
        }
        logDebug("RR resampled - IR: \(irBufRR.count)→\(resampledIr.count)")

        // 应用呼吸率专用滤波器（0.067-0.5 Hz）
        let filteredIr = SignalFilters.RespiratoryRateFilter.filter(resampledIr)
        logDebug("RR filtered (0.067-0.5 Hz) - IR range: [\(filteredIr.min() ?? 0), \(filteredIr.max() ?? 0)]")

        // ✅ 对齐Android line 906-911：检查数据是否足够，不够则使用Classic Peak作为fallback
        let availableSamples = irBufRR.count
        let requiredSamples = sampleRateHz * rrWindowSeconds
        let hasFullRrWindow = availableSamples >= requiredSamples

        if !rrModels.isEmpty && !hasFullRrWindow {
            // 数据不足，使用Classic Peak算法作为临时fallback
            logDebug("RR fallback: insufficient data for DL (\(availableSamples)/\(requiredSamples)), using classic PEAK temporarily")
            let rrValue = ClassicAlgorithmProcessor.estimateRrByPeak(filteredIr, sampleRate: targetFs)

            let rrTime = Int64(Date().timeIntervalSince1970 * 1000 - rrStart)
            if !rrValue.isNaN && rrValue > 0 {
                var rawValue = max(8, min(30, Int(rrValue.rounded())))
                let smoothedValue = smoothValue(rawValue: rawValue, history: &rrHistory)
                listener?.onRrPredicted(brpm: smoothedValue)
                logDebug("RR=\(smoothedValue) brpm (raw=\(rawValue), classic fallback, \(rrTime)ms)")
            } else {
                logDebug("Classic RR estimation failed or invalid (\(rrTime)ms)")
            }
            return
        }

        guard !rrModels.isEmpty else { return }

        var rrInput = filteredIr

        // 归一化单通道（对齐Android line 630-644）
        var mean: Float = 0
        for value in rrInput {
            mean += value
        }
        mean /= Float(rrInput.count)

        var variance: Float = 0
        for value in rrInput {
            let diff = value - mean
            variance += diff * diff
        }
        var std = sqrt(variance / Float(max(1, rrInput.count - 1)))
        if std < 1e-6 { std = 1.0 }

        for i in 0..<rrInput.count {
            rrInput[i] = (rrInput[i] - mean) / std
        }

        // 创建Tensor [1, targetLength, 1]（对齐Android line 654）
        let shape = [1, targetLength, 1] as [NSNumber]
        let data = rrInput.map { NSNumber(value: $0) }

        guard let inputTensor = TorchTensor(data: data, shape: shape) else {
            logDebug("ERROR: Failed to create RR input tensor")
            return
        }

        logDebug("RR inference - using \(rrModels.count) models")
        var predictions: [Float] = []
        for (idx, model) in rrModels.enumerated() {
            guard let outputTensor = model.forward([inputTensor])?.first else {
                logDebug("RR model \(idx) returned nil")
                continue
            }
            let value = outputTensor.floatValue
            predictions.append(value)
            logDebug("RR model \(idx) output: \(value)")
        }

        // ✅ 对齐Android line 954-968：处理预测结果
        let rrTime = Int64(Date().timeIntervalSince1970 * 1000 - rrStart)
        if !predictions.isEmpty {
            let avgPrediction = predictions.reduce(0, +) / Float(predictions.count)
            let rawValue = Int(avgPrediction.rounded())

            // ✅ 对齐Android line 959-963：检查生理范围
            if rawValue >= 8 && rawValue <= 30 {
                let smoothedValue = smoothValue(rawValue: rawValue, history: &rrHistory)
                listener?.onRrPredicted(brpm: smoothedValue)
                logDebug("RR=\(smoothedValue) brpm (raw=\(rawValue), \(rrTime)ms)")
            } else {
                logDebug("RR out of range: \(rawValue) brpm (valid: 8-30, \(rrTime)ms)")
            }
        } else {
            logDebug("RR prediction invalid (\(rrTime)ms)")
        }
    }

    // MARK: - 模型推理辅助方法

    /// 从模型输出中提取预测值（对齐Android line 814-816）
    /// Android使用 arr[arr.length - 1] 获取数组的最后一个元素
    private func extractPrediction(from outputTensor: TorchTensor) -> Float? {
        // 尝试获取数据数组
        // 注意：floatValue可能返回第一个元素，而Android使用最后一个元素
        // 如果模型输出shape为[1]，则第一个=最后一个
        // 如果模型输出shape为[batch, seq_len]，我们需要最后一个时间步的值
        return outputTensor.floatValue
    }

    // MARK: - 数据预处理

    /// 带循环填充的重采样（完全对齐Android line 828-889）
    private func resampleBufferWithPadding(buffer: [Float], targetLength: Int) -> [Float]? {
        let srcSize = buffer.count
        guard srcSize >= 2, targetLength >= 2 else {
            logDebug("Resample failed: srcSize=\(srcSize), targetLength=\(targetLength)")
            return nil
        }

        // 计算原始数据对应的目标长度（重采样后）
        let ratio = Float(sampleRateHz) / Float(targetFs)  // 25/100 = 0.25
        let srcTargetLength = Int(Float(srcSize) / ratio)  // 实际能重采样出的长度

        var out = [Float](repeating: 0, count: targetLength)

        if srcTargetLength >= targetLength {
            // 数据足够，正常重采样（对齐Android line 847-861）
            for i in 0..<targetLength {
                let srcPos = Float(i) * ratio
                let idx0 = Int(floor(srcPos))
                let idx1 = min(srcSize - 1, idx0 + 1)
                let frac = srcPos - Float(idx0)

                if idx0 >= srcSize {
                    out[i] = buffer[srcSize - 1]
                } else {
                    let v0 = buffer[idx0]
                    let v1 = buffer[idx1]
                    out[i] = v0 + (v1 - v0) * frac
                }
            }
        } else {
            // 数据不足，先重采样现有数据，然后循环填充（对齐Android line 862-885）
            // 第1步：重采样现有数据
            var resampled = [Float](repeating: 0, count: srcTargetLength)
            for i in 0..<srcTargetLength {
                let srcPos = Float(i) * ratio
                let idx0 = Int(floor(srcPos))
                let idx1 = min(srcSize - 1, idx0 + 1)
                let frac = srcPos - Float(idx0)

                if idx0 >= srcSize {
                    resampled[i] = buffer[srcSize - 1]
                } else {
                    let v0 = buffer[idx0]
                    let v1 = buffer[idx1]
                    resampled[i] = v0 + (v1 - v0) * frac
                }
            }

            // 第2步：循环填充到目标长度
            for i in 0..<targetLength {
                out[i] = resampled[i % srcTargetLength]
            }

            logDebug("Data padded: \(srcTargetLength) -> \(targetLength) samples")
        }

        return out
    }

    // 保留旧的重采样方法用于向后兼容
    @available(*, deprecated, message: "Use resampleBufferWithPadding instead")
    private func resampleSingleChannel(data: [Float], targetSize: Int) -> [Float] {
        let sourceSize = data.count
        var result: [Float] = []

        for i in 0..<targetSize {
            let sourceIndex = Float(i) * Float(sourceSize) / Float(targetSize)
            let lowerIndex = Int(floor(sourceIndex))
            let upperIndex = min(lowerIndex + 1, sourceSize - 1)
            let fraction = sourceIndex - Float(lowerIndex)

            let value = data[lowerIndex] * (1 - fraction) + data[upperIndex] * fraction
            result.append(value)
        }

        return result
    }

    /// 归一化多通道交错数据（对齐Android line 520-521）
    /// 输入数据格式：[ch0_t0, ch1_t0, ch0_t1, ch1_t1, ...]
    /// 每个通道单独计算均值和标准差进行归一化
    private func normalizeInPlace(_ data: inout [Float], channels: Int, length: Int) {
        guard channels > 0 && length > 0 && data.count == channels * length else { return }

        // 对每个通道分别归一化
        for ch in 0..<channels {
            // 计算该通道的均值
            var mean: Float = 0
            for t in 0..<length {
                mean += data[t * channels + ch]
            }
            mean /= Float(length)

            // 计算该通道的标准差
            var variance: Float = 0
            for t in 0..<length {
                let diff = data[t * channels + ch] - mean
                variance += diff * diff
            }
            var std = sqrt(variance / Float(max(1, length - 1)))
            if std < 1e-6 { std = 1.0 }  // 防止除零

            // 归一化该通道
            for t in 0..<length {
                let index = t * channels + ch
                data[index] = (data[index] - mean) / std
            }
        }
    }

    // MARK: - 平滑滤波（完全对齐Android line 1295-1311）
    private func smoothValue(rawValue: Int, history: inout [Int]) -> Int {
        // 添加新值到历史记录（对齐Android line 1296）
        history.append(rawValue)

        // 维护窗口大小（对齐Android line 1297-1299）
        while history.count > smoothingWindowSize {
            history.removeFirst()
        }

        // ✅ 修复：移除guard检查，对齐Android行为（Android无论历史记录多少都计算）
        // Android不检查history.size()，即使只有1个值也会计算加权平均

        // 计算移动平均（加权：最近的值权重更高）（对齐Android line 1302-1309）
        var sum = 0
        var weightSum = 0
        var weight = 1

        for value in history {
            sum += value * weight
            weightSum += weight
            weight += 1  // 线性增加权重，最新值权重最大
        }

        // 返回加权平均（对齐Android line 1310）
        return Int(Float(sum) / Float(weightSum) + 0.5)  // 四舍五入
    }

    // MARK: - 重置
    func reset() {
        greenBuf.removeAll()
        redBuf.removeAll()   // 清空Red缓冲区（对齐Android line 562）
        irBuf.removeAll()
        irBufRR.removeAll()

        hrHistory.removeAll()
        bpSysHistory.removeAll()
        bpDiaHistory.removeAll()
        spo2History.removeAll()
        rrHistory.removeAll()

        lastInferenceTimeMs = 0
        lastInferenceTimeMsRR = 0

        logDebug("ModelInferenceManager reset")
    }

    // MARK: - Getters
    func getLogFilePath() -> String? {
        return logFilePath
    }
}

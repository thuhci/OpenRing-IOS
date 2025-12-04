//
//  MainTabViewModel.swift
//  OpenRing-iOS
//
//  Created by Claude Code
//

import Foundation
import Combine
import BCLRingSDK
import UIKit  // 🔧 DEBUG：用于内存警告监听

// MARK: - Main Tab ViewModel
class MainTabViewModel: ObservableObject {
    @Published var deviceInfo: DeviceInfo?
    @Published var vitalSigns = VitalSigns.initial
    @Published var sensorData = SensorData.empty
    @Published var cloudSyncStatus = CloudSyncStatus.initial
    @Published var userInfo = UserInfo.empty
    @Published var files: [FileInfo] = []
    @Published var logs = "Logs will be displayed here..."
    @Published var downloadProgress: Double = 0.0
    @Published var isDownloading = false
    @Published var showLoginView = false

    // MARK: - Alert Support（对齐Android Toast）
    @Published var showAlert = false
    @Published var alertTitle = ""
    @Published var alertMessage = ""

    // MARK: - Button State Tracking（对齐Android进度状态）
    private var isTimeUpdating = false
    private var isTimeSyncing = false

    // MARK: - Services
    private let bleManager = BLEManager.shared
    private let notificationHandler = NotificationHandler.shared
    private let cloudSync = CloudSyncService.shared
    private let vitalSignsProcessor = VitalSignsProcessor()
    private var modelInference: ModelInferenceManager?

    // MARK: - History Management（对齐Android MainActivity line 147-153）
    private let historyManager = VitalSignsHistoryManager()
    var measurementHrValues: [Int] = []
    var measurementBpSysValues: [Int] = []
    var measurementBpDiaValues: [Int] = []
    var measurementSpo2Values: [Int] = []
    var measurementRrValues: [Int] = []

    // MARK: - Measurement Progress Tracking（对齐Android MainActivity line 128-153）
    @Published var measurementStatus: String = "Ready"
    @Published var measurementElapsed: Int = 0
    @Published var totalMeasurementTime: Int = 0
    @Published var showMeasurementCompleteAlert: Bool = false
    private var measurementProgressTimer: Timer?

    // MARK: - Exercise Progress Tracking（对齐Android MainActivity line 177-178）
    @Published var exerciseStatus: String = "Ready"
    @Published var currentExerciseSegment: Int = 0
    @Published var totalExerciseSegments: Int = 0
    @Published var exerciseProgressPercent: Int = 0
    @Published var showExerciseCompleteAlert: Bool = false

    // MARK: - Combine
    private var cancellables = Set<AnyCancellable>()

    // MARK: - 文件下载状态
    private var processedFileKeys: Set<String> = []
    private var pendingDownloadFiles: [FileInfo] = []
    private var isDownloadingFiles: Bool = false
    private var currentDownloadIndex: Int = 0
    private var currentFilePackets: Int = 0
    private var receivedPackets: Int = 0
    private var downloadFileHandles: [String: FileHandle] = [:]

    init() {
        setupCallbacks()
        setupModelInference()
        loadSavedDeviceInfo()
        setupDeviceSelectionObserver()
        setupNotificationHandlerBridge()
        setupMemoryWarningObserver()  // 🔧 DEBUG：监听内存警告

        // 延迟设置绑定，避免属性包装器初始化时序问题
        DispatchQueue.main.async { [weak self] in
            self?.setupBindings()
        }
    }

    // 🔧 DEBUG：监听内存警告
    private func setupMemoryWarningObserver() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            print("⚠️⚠️⚠️ [MEMORY] 收到内存警告！可能导致蓝牙断开")
            print("📊 [MEMORY] 当前累积数据点: \(self?.sensorData.ppgGreen.count ?? 0)")
            print("📊 [MEMORY] 处理的帧数: \(self?.frameCount ?? 0)")
        }
    }

    // 监听设备选择变化
    private func setupDeviceSelectionObserver() {
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("DeviceSelected"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.loadSavedDeviceInfo()
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        downloadFileHandles.values.forEach { try? $0.close() }
    }

    private func setupNotificationHandlerBridge() {
        notificationHandler.exerciseStatusCallback = self
        notificationHandler.logRecorder = self
        notificationHandler.fileResponseCallback = self
        notificationHandler.setVitalSignsProcessor(vitalSignsProcessor)
        if let inference = modelInference {
            notificationHandler.setInferenceManager(inference)
        }
    }

    // MARK: - 加载已保存的设备信息（对齐Android line 1565-1576）
    private func loadSavedDeviceInfo() {
        let savedName = UserDefaults.standard.string(forKey: "device_name") ?? ""
        let savedMac = UserDefaults.standard.string(forKey: "mac_address") ?? ""
        let savedPeripheralUUID = UserDefaults.standard.string(forKey: "peripheral_uuid")

        if !savedMac.isEmpty {
            // 创建设备信息对象（未连接状态）
            deviceInfo = DeviceInfo(
                ringId: savedName.isEmpty ? "Unknown" : savedName,
                macAddress: savedMac,
                peripheralUUID: savedPeripheralUUID,
                version: "Unknown",
                batteryLevel: 0,
                connectionStatus: .disconnected
            )
            addLog("已加载保存的设备: \(savedName) (\(savedMac))")
        }
    }

    private func setupModelInference() {
        modelInference = ModelInferenceManager(listener: self)
        modelInference?.initializeModels()
        if let inference = modelInference {
            notificationHandler.setInferenceManager(inference)
        }
    }

    // MARK: - Setup
    private func setupBindings() {
        // 监听BLE Manager状态
        bleManager.$connectedDevice
            .sink { [weak self] device in
                self?.deviceInfo = device
            }
            .store(in: &cancellables)

        bleManager.$batteryLevel
            .sink { [weak self] battery in
                self?.deviceInfo?.batteryLevel = battery
            }
            .store(in: &cancellables)

        // 监听云端同步状态
        cloudSync.$syncStatus
            .sink { [weak self] status in
                self?.cloudSyncStatus = status
            }
            .store(in: &cancellables)

        cloudSync.$currentUser
            .sink { [weak self] user in
                if let user = user {
                    self?.userInfo = user
                }
            }
            .store(in: &cancellables)
    }

    // 🔧 DEBUG：性能监控变量
    private var lastFrameTime: Date?
    private var frameCount = 0
    private var totalProcessingTime: TimeInterval = 0

    private func setupCallbacks() {
        // 原始数据回调（对齐Android NotificationHandler）
        bleManager.onPPGDataReceived = { [weak self] frame in
            let receiveTime = Date()

            // 🔧 DEBUG：监控数据接收频率（注释掉日志，避免影响蓝牙连接debug）
            /*
            if let lastTime = self?.lastFrameTime {
                let interval = receiveTime.timeIntervalSince(lastTime)
                if interval > 0.5 {  // 超过500ms才打印
                    print("⚠️ [DATA] Frame interval: \(String(format: "%.3f", interval))s (should be ~0.04s at 25Hz)")
                }
            }
            */
            self?.lastFrameTime = receiveTime

            // 在主线程直接处理数据
            let startTime = Date()
            self?.processRawDataFrame(frame)
            let processingTime = Date().timeIntervalSince(startTime)

            self?.frameCount += 1
            self?.totalProcessingTime += processingTime
        }

        bleManager.onConnectionStatusChanged = { [weak self] status in
            print("🔵 [CONN] Status changed: \(status.rawValue) on thread: \(Thread.current.isMainThread ? "MAIN" : "BACKGROUND")")
            DispatchQueue.main.async {
                self?.deviceInfo?.connectionStatus = status
                self?.addLog("连接状态: \(status.rawValue)")
            }
        }

        // VitalSignsProcessor回调
        // ✅ 关键修复：禁用VitalSignsProcessor的HR回调（对齐Android MainActivity line 451-454）
        // Android中这个回调是空的，因为HR显示完全由ModelInferenceManager负责
        // VitalSignsProcessor仅用于信号质量检测，不用于HR显示
        vitalSignsProcessor.onHeartRateUpdate = { [weak self] hr in
            // ❌ 对齐Android：这里不更新UI！
            // Android注释：VitalSignsProcessor 的心率计算仅用于实时显示
            // 实际模型推理在 ModelInferenceManager 中进行
            //
            // 保留空回调以维持信号处理流程，但不更新UI
            // UI的HR显示完全由ModelInferenceManager.onHrPredicted负责
        }

        vitalSignsProcessor.onSignalQualityUpdate = { [weak self] quality in
            DispatchQueue.main.async {
                self?.vitalSigns.signalQuality = quality

                // ✅ 关键修复：将信号质量更新传递给ModelInferenceManager（对齐Android MainActivity）
                // Android在收到信号质量更新时会调用：inferenceManager.updateSignalQuality(quality)
                self?.modelInference?.updateSignalQuality(quality)

                // 对齐Android line 467-477：当信号质量为 POOR 或 NO_SIGNAL 时，清空所有生理指标显示
                if quality == .poor || quality == .noSignal {
                    self?.vitalSigns.heartRate = nil
                    self?.vitalSigns.bloodPressureSys = nil
                    self?.vitalSigns.bloodPressureDia = nil
                    self?.vitalSigns.spo2 = nil
                    self?.vitalSigns.respiratoryRate = nil
                    // 写入日志文件（对齐Android recordLog）
                    self?.recordDataLog("Signal Quality Poor - Clearing all vital signs display")
                }

                // 写入信号质量变化到日志文件（对齐Android recordLog）
                self?.recordDataLog("Signal Quality: \(quality.rawValue)")
            }
        }
    }

    // MARK: - 蓝牙连接功能
    func scanDevices() {
        addLog("开始扫描设备...")
        bleManager.startScan()
    }

    func connectToDevice() {
        guard let mac = deviceInfo?.macAddress else {
            addLog("错误: 无效的MAC地址")
            return
        }
        let peripheralUUID = deviceInfo?.peripheralUUID

        // 对齐Android：连接前先停止扫描和断开旧连接
        addLog("准备连接: 停止扫描...")
        bleManager.stopScan()

        // 如果有旧连接，先断开
        if bleManager.connectedPeripheral != nil {
            addLog("清理旧连接...")
            bleManager.disconnect()

            // 延迟1秒后开始连接（给断开时间完成）
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.addLog("正在连接设备: \(mac)")
                self?.bleManager.connect(macAddress: mac, peripheralUUID: peripheralUUID)
            }
        } else {
            addLog("正在连接设备: \(mac)")
            bleManager.connect(macAddress: mac, peripheralUUID: peripheralUUID)
        }
    }

    func disconnectDevice() {
        addLog("断开设备连接")
        bleManager.disconnect()
    }

    // MARK: - 时间管理功能（完全对齐Android line 1837-1920）
    func updateTime() {
        // ✅ 对齐Android line 1838-1841：检查连接状态
        guard let status = deviceInfo?.connectionStatus, status == .connected else {
            showAlertMessage(title: "Error", message: "Device not connected")
            return
        }

        // ✅ 对齐Android line 1843-1846：检查是否正在更新
        if isTimeUpdating {
            showAlertMessage(title: "Info", message: "Time update in progress, please wait")
            return
        }

        isTimeUpdating = true
        addLog("[Start Ring Time Update] Using custom command")

        bleManager.syncTime { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isTimeUpdating = false

                switch result {
                case .success:
                    self.addLog("[Time Update Complete] Ring time has been successfully updated")
                    // ✅ 对齐Android line 2345：简单的成功消息
                    self.showAlertMessage(title: "Success", message: "Ring time updated successfully")
                case .failure(let error):
                    self.addLog("Failed to send time update command: \(error.localizedDescription)")
                    self.showAlertMessage(title: "Error", message: "Failed to update time: \(error.localizedDescription)")
                }
            }
        }
    }

    func calibrate() {
        // ✅ 对齐Android line 1888-1891：检查连接状态
        guard let status = deviceInfo?.connectionStatus, status == .connected else {
            showAlertMessage(title: "Error", message: "Device not connected")
            return
        }

        // ✅ 对齐Android line 1893-1896：检查是否正在校准
        if isTimeSyncing {
            showAlertMessage(title: "Info", message: "Time calibration in progress, please wait")
            return
        }

        isTimeSyncing = true
        addLog("[Start Time Calibration Sync] Using custom command")

        // 记录请求时间用于计算往返延迟
        let requestTime = Date().timeIntervalSince1970

        bleManager.calibrate { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isTimeSyncing = false

                switch result {
                case .success:
                    // ✅ 对齐Android line 2391-2393：显示详细的校准信息
                    // 注意：实际的时间差和延迟需要从设备响应中解析
                    // 这里先显示简化消息，完整实现需要修改NotificationHandler
                    let roundTripTime = Int(Date().timeIntervalSince1970 - requestTime)
                    self.addLog("[Time Calibration Result]")
                    self.addLog("Round trip delay: \(roundTripTime) s")
                    self.showAlertMessage(
                        title: "Success",
                        message: "Time calibration complete\nDelay: \(roundTripTime) s"
                    )
                case .failure(let error):
                    self.addLog("Failed to parse time calibration response: \(error.localizedDescription)")
                    self.showAlertMessage(title: "Error", message: "Failed to calibrate: \(error.localizedDescription)")
                }
            }
        }
    }

    // ✅ Helper方法：显示alert（对齐Android Toast.makeText）
    private func showAlertMessage(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }

    // MARK: - 云端同步功能（对齐Android MainActivity line 2394-2399）
    func manualSync() {
        // 检查登录状态，如果未登录则弹出登录界面
        if !cloudSync.isLoggedIn {
            addLog("请先登录以同步数据到云端")
            showLoginView = true
            return
        }

        addLog("开始手动同步...")
        cloudSync.updateSyncStatus(text: "正在同步...")

        // 实际调用上传功能
        cloudSync.uploadAllFiles(
            userName: userInfo.userName,
            userDescription: userInfo.userDescription,
            onProgress: { [weak self] current, total, fileName in
                DispatchQueue.main.async {
                    self?.addLog("正在上传 \(current)/\(total): \(fileName)")
                    self?.cloudSync.updateSyncStatus(text: "正在同步 \(current)/\(total)...")
                }
            },
            onFileCompleted: { [weak self] fileName, success, message in
                DispatchQueue.main.async {
                    if success {
                        self?.addLog("✅ 上传成功: \(fileName)")
                    } else {
                        self?.addLog("❌ 上传失败: \(fileName) - \(message)")
                    }
                }
            },
            onAllCompleted: { [weak self] succeeded, failed in
                DispatchQueue.main.async {
                    self?.addLog("同步完成: 成功 \(succeeded), 失败 \(failed)")
                    self?.cloudSync.updateSyncStatus(text: "同步完成")
                    self?.cloudSync.refreshFileStatus()
                }
            }
        )
    }

    func viewCloudData() {
        // 云端数据查看功能不在iOS应用中实现
        // 用户可以通过浏览器访问服务器地址查看数据
        addLog("云端数据查看功能需要在浏览器中访问服务器地址")
    }

    // MARK: - 用户信息管理
    func saveUserInfo() {
        addLog("保存用户信息...")
        // 保存到本地
        UserDefaults.standard.set(userInfo.userName, forKey: "userName")
        UserDefaults.standard.set(userInfo.userDescription, forKey: "userDescription")
        addLog("用户信息已保存")
    }

    // MARK: - 在线测量功能
    func startMeasurement(duration: Int) {
        guard deviceInfo?.connectionStatus == .connected else {
            addLog("设备未连接，无法开始测量")
            return
        }

        addLog("开始在线测量 (\(duration)秒)...")

        // 清空传感器数据，准备新的测量（对齐Android clearPlot()）
        sensorData = SensorData.empty

        // 重置生命体征处理器
        vitalSignsProcessor.reset()

        // 初始化进度追踪（对齐Android MainActivity line 1500-1545）
        totalMeasurementTime = duration
        measurementElapsed = 0
        updateMeasurementStatus(elapsed: 0, total: duration)

        // 启动进度计时器（对齐Android line 1642-1665）
        startMeasurementProgressTimer()

        notificationHandler.measurementConfig.collectTime = duration
        notificationHandler.startActiveMeasurement { [weak self] success in
            DispatchQueue.main.async {
                if success {
                    self?.addLog("测量命令已下发")
                    // 写入测量开始事件到日志文件（对齐Android recordLog）
                    self?.recordDataLog("[Measurement Started]")
                } else {
                    self?.addLog("测量启动失败: 未能发送命令")
                    self?.stopMeasurementProgressTimer()
                    self?.measurementStatus = "Failed to start"
                }
            }
        }
    }

    func stopMeasurement() {
        addLog("停止测量")

        // 写入测量停止事件到日志文件（对齐Android recordLog）
        recordDataLog("[Measurement Stopped]")

        // 停止进度计时器（对齐Android line 1548-1575）
        stopMeasurementProgressTimer()

        // 对齐Android line 1558：保存测量历史（平均值）
        saveMeasurementToHistory()

        // 清空累积的数据
        measurementHrValues.removeAll()
        measurementBpSysValues.removeAll()
        measurementBpDiaValues.removeAll()
        measurementSpo2Values.removeAll()
        measurementRrValues.removeAll()

        // 更新状态
        measurementStatus = "Measurement stopped"
        measurementElapsed = 0
        totalMeasurementTime = 0

        notificationHandler.stopMeasurement()
    }

    // MARK: - 离线下载功能
    func startExercise(totalDuration: Int, segmentDuration: Int) {
        guard deviceInfo?.connectionStatus == .connected else {
            addLog("设备未连接，无法开始运动测试")
            return
        }

        addLog("开始运动记录 (总时长:\(totalDuration)秒, 分段:\(segmentDuration)秒)")
        notificationHandler.exerciseConfig.totalDuration = totalDuration
        notificationHandler.exerciseConfig.segmentTime = segmentDuration

        // 初始化运动进度追踪（对齐Android MainActivity line 1395-1399）
        totalExerciseSegments = totalDuration / segmentDuration
        currentExerciseSegment = 0
        exerciseProgressPercent = 0
        updateExerciseStatus(segment: 0, total: totalExerciseSegments)

        notificationHandler.startExercise { [weak self] success in
            DispatchQueue.main.async {
                if success {
                    self?.addLog("运动测试命令已下发")
                    // 写入运动开始事件到日志文件（对齐Android recordLog）
                    self?.recordDataLog(String(format: "[Exercise Started] Total: %d sec, Segment: %d sec", totalDuration, segmentDuration))
                } else {
                    self?.addLog("运动测试启动失败: 未能发送命令")
                    self?.exerciseStatus = "Failed to start"
                }
            }
        }
    }

    func stopExercise() {
        addLog("停止运动记录")

        // 写入运动停止事件到日志文件（对齐Android recordLog）
        recordDataLog("[Exercise Stopped]")

        // 重置运动状态
        exerciseStatus = "Exercise stopped"
        currentExerciseSegment = 0
        totalExerciseSegments = 0
        exerciseProgressPercent = 0

        notificationHandler.stopExercise()
    }

    func getFileList() {
        guard ensureDeviceConnected() else { return }

        addLog("请求指环返回文件列表...")
        processedFileKeys.removeAll()
        files.removeAll()

        // 文件列表需要多次回调，保持原来的CoreBluetooth实现
        // 通过NotificationHandler.FileResponseCallback接收多次回调（对齐Android）
        let command = RawBLEDataParser.buildFileListCommand()
        bleManager.sendCustomCommand(command) { [weak self] result in
            if case let .failure(error) = result {
                self?.addLog("文件列表命令发送失败: \(error.localizedDescription)")
            }
        }
    }

    func formatFileSystem() {
        guard ensureDeviceConnected() else { return }

        addLog("发送格式化文件系统命令 (不可撤销)...")

        // 使用原始命令发送（对齐Android LmAPI.CUSTOMIZE_CMD 0x3613）
        let command = RawBLEDataParser.buildFormatFileSystemCommand()
        bleManager.sendCustomCommand(command) { [weak self] result in
            switch result {
            case .success:
                self?.addLog("✅ 格式化命令已发送")
                self?.files.removeAll()
            case .failure(let error):
                self?.addLog("❌ 格式化失败: \(error.localizedDescription)")
            }
        }
    }

    func downloadSelected() {
        guard ensureDeviceConnected() else { return }

        let targets = files.filter { $0.isSelected }
        guard !targets.isEmpty else {
            addLog("没有选中的文件")
            return
        }

        startDownloadSequence(with: targets)
    }

    func downloadAll() {
        guard ensureDeviceConnected() else { return }

        guard !files.isEmpty else {
            addLog("没有可下载的文件")
            return
        }

        startDownloadSequence(with: files)
    }

    private func startDownloadSequence(with targets: [FileInfo]) {
        pendingDownloadFiles = targets
        currentDownloadIndex = 0
        currentFilePackets = 0
        receivedPackets = 0
        isDownloadingFiles = true
        isDownloading = true
        downloadProgress = 0
        addLog("准备下载 \(targets.count) 个文件...")
        sendDownloadCommandForCurrentFile()
    }

    private func sendDownloadCommandForCurrentFile() {
        guard currentDownloadIndex < pendingDownloadFiles.count else {
            finalizeDownloadSession()
            return
        }

        let file = pendingDownloadFiles[currentDownloadIndex]
        addLog("请求下载文件 (\(currentDownloadIndex + 1)/\(pendingDownloadFiles.count)): \(file.fileName)")

        // 文件下载需要多次回调接收数据包，保持原来的CoreBluetooth实现
        // 通过NotificationHandler.FileResponseCallback接收多个数据包（对齐Android）
        let command = RawBLEDataParser.buildDownloadFileCommand(fileName: file.fileName)
        bleManager.sendCustomCommand(command) { [weak self] result in
            if case let .failure(error) = result {
                self?.addLog("下载命令发送失败: \(error.localizedDescription)")
            }
        }
    }

    private func finalizeDownloadSession() {
        downloadFileHandles.values.forEach { try? $0.close() }
        downloadFileHandles.removeAll()
        pendingDownloadFiles.removeAll()
        isDownloadingFiles = false
        isDownloading = false
        downloadProgress = 1.0
        addLog("文件下载完成，保存目录: \(ensureDownloadDirectory().path)")

        // 刷新云同步状态（扫描新下载的离线测量文件）- 对齐Android
        print("MainTabViewModel: [DEBUG] Batch download completed, calling cloudSync.refreshFileStatus()")
        cloudSync.refreshFileStatus()
    }

    // MARK: - 日志功能（对齐Android MainActivity line 1356-1382）
    private var logFileHandle: FileHandle?
    private var logFilePath: String?

    func startLogRecording() {
        print("MainTabViewModel: [DEBUG] ========== startLogRecording() called ==========")
        addLog("开始记录日志")

        // 创建日志目录（对齐Android /Sample/RingLog/）
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        print("MainTabViewModel: [DEBUG] Documents path: \(documentsPath.path)")

        let logDir = documentsPath.appendingPathComponent("Sample/RingLog")
        print("MainTabViewModel: [DEBUG] Target log directory: \(logDir.path)")

        do {
            try FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
            print("MainTabViewModel: [DEBUG] ✅ Directory created/verified")

            // 创建日志文件（对齐Android格式 MainSession_*.txt）
            // ✅ 修复：使用Unix毫秒时间戳（对齐Android System.currentTimeMillis()）
            let timestamp = Int64(Date().timeIntervalSince1970 * 1000)  // 毫秒时间戳
            let fileName = "MainSession_\(timestamp).txt"
            let logFile = logDir.appendingPathComponent(fileName)

            print("MainTabViewModel: [DEBUG] Creating log file: \(fileName)")
            print("MainTabViewModel: [DEBUG] Full path: \(logFile.path)")

            // 创建文件
            let fileCreated = FileManager.default.createFile(atPath: logFile.path, contents: nil)
            print("MainTabViewModel: [DEBUG] createFile returned: \(fileCreated)")

            // 验证文件是否存在
            if FileManager.default.fileExists(atPath: logFile.path) {
                print("MainTabViewModel: [DEBUG] ✅ File exists after creation")
            } else {
                print("MainTabViewModel: [DEBUG] ❌ File does NOT exist after creation!")
            }

            logFileHandle = FileHandle(forWritingAtPath: logFile.path)
            if logFileHandle != nil {
                print("MainTabViewModel: [DEBUG] ✅ FileHandle opened successfully")
            } else {
                print("MainTabViewModel: [DEBUG] ❌ Failed to open FileHandle")
            }

            logFilePath = logFile.path
            print("MainTabViewModel: [DEBUG] logFilePath set to: \(logFilePath ?? "nil")")

            // 写入起始标记（对齐Android格式）
            let deviceName = deviceInfo?.ringId ?? "Unknown"
            let macAddress = deviceInfo?.macAddress ?? "Unknown"
            let separatorLine = String(repeating: "=", count: 50)

            // 直接写入文件，不通过recordDataLog（避免重复添加时间戳）
            let header = """
\(separatorLine)
[Start Log Recording Session] Time: \(getCurrentTimestamp())
Device: \(deviceName)
MAC: \(macAddress)
\(separatorLine)

"""
            if let data = header.data(using: .utf8) {
                logFileHandle?.write(data)
                print("MainTabViewModel: [DEBUG] ✅ Header written to file (\(data.count) bytes)")
            } else {
                print("MainTabViewModel: [DEBUG] ❌ Failed to convert header to data")
            }

            // 验证文件大小
            if let attrs = try? FileManager.default.attributesOfItem(atPath: logFile.path),
               let size = attrs[.size] as? Int64 {
                print("MainTabViewModel: [DEBUG] File size after header: \(size) bytes")
            }

            logs = header
            addLog("日志文件已创建: \(fileName)")
            print("MainTabViewModel: [DEBUG] ========== startLogRecording() completed ==========")
        } catch {
            print("MainTabViewModel: [DEBUG] ❌ Exception: \(error)")
            addLog("日志文件创建失败: \(error.localizedDescription)")
        }
    }

    func stopLogRecording() {
        addLog("停止记录日志")

        // 写入结束标记（对齐Android格式）
        let separatorLine = String(repeating: "=", count: 50)
        let footer = """

\(separatorLine)
[End Log Recording Session] Time: \(getCurrentTimestamp())
\(separatorLine)

"""
        if let data = footer.data(using: .utf8) {
            logFileHandle?.write(data)
        }

        logs += footer

        // 关闭文件
        logFileHandle?.closeFile()
        logFileHandle = nil

        if let path = logFilePath {
            addLog("日志已保存: \(path)")
            print("MainTabViewModel: [DEBUG] Log file saved at: \(path)")

            // 验证文件是否真实存在
            if FileManager.default.fileExists(atPath: path) {
                print("MainTabViewModel: [DEBUG] ✅ File exists at path")
                if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
                   let size = attrs[.size] as? Int64 {
                    print("MainTabViewModel: [DEBUG] File size: \(size) bytes")
                }
            } else {
                print("MainTabViewModel: [DEBUG] ❌ File does NOT exist at path!")
            }
        }
        logFilePath = nil

        // 刷新云同步状态（扫描新创建的文件）
        print("MainTabViewModel: [DEBUG] Calling cloudSync.refreshFileStatus()")
        cloudSync.refreshFileStatus()
    }

    // MARK: - 时间戳工具方法（对齐Android getCurrentTimestamp）
    private func getCurrentTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date())
    }

    // MARK: - Helper Methods
    private func ensureDeviceConnected() -> Bool {
        guard let status = deviceInfo?.connectionStatus, status == .connected else {
            addLog("设备未连接")
            return false
        }
        return true
    }

    // MARK: - 日志记录方法（对齐Android双日志系统）

    /// UI显示和Console调试日志（不写入文件）
    func addLog(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let logMessage = "[\(timestamp)] \(message)\n"
        logs += logMessage
        print("MainTabViewModel: \(message)")
        // 不写入文件！只用于UI显示和debug
    }

    /// 测量数据日志（写入文件 - 对齐Android recordLog）
    func recordDataLog(_ message: String) {
        // ✅ 修复：使用完整的时间戳格式（对齐Android "yyyy-MM-dd HH:mm:ss.SSS"）
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let timestamp = dateFormatter.string(from: Date())
        let logMessage = "[\(timestamp)] \(message)\n"

        // UI显示带时间戳
        logs += logMessage
        // 注释掉print，避免数据日志刷屏影响蓝牙连接debug
        // print("MainTabViewModel: \(message)")

        // ✅ 修复：写入文件时同时包含时间戳和[NH]前缀（对齐Android MainActivity line 2426）
        // 格式：[2023-11-24 14:30:22.123] [NH] Realtime data point: ...
        if logFileHandle != nil, let data = "[\(timestamp)] [NH] \(message)\n".data(using: .utf8) {
            logFileHandle?.write(data)
        }
    }

    private func handleFileListResponse(_ data: Data) {
        guard data.count >= 16 else {
            addLog("文件列表响应长度不足")
            return
        }

        let totalFiles = Int(readUInt32LE(data, offset: 4))
        let seqNum = Int(readUInt32LE(data, offset: 8))
        let fileSize = Int(readUInt32LE(data, offset: 12))
        let nameData = data.suffix(from: 16)
        guard let fileName = String(data: nameData, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters.union(.whitespacesAndNewlines)),
              !fileName.isEmpty else {
            addLog("文件列表项文件名为空")
            return
        }

        let key = "\(fileName)|\(fileSize)"
        guard !processedFileKeys.contains(key) else { return }
        processedFileKeys.insert(key)

        var info = FileInfo(fileName: fileName, fileSize: fileSize)
        DispatchQueue.main.async {
            self.files.append(info)
            self.addLog("文件: \(info.fileName) (\(info.formattedSize)) [\(seqNum + 1)/\(totalFiles)]")
        }
    }

    private func handleFileDataPacket(_ data: Data) {
        guard data.count >= 4 else {
            addLog("文件数据包长度不足")
            return
        }

        guard data[2] == 0x36, data[3] == 0x11 else {
            return
        }

        var offset = 4
        guard data.count >= offset + 25 else {
            addLog("文件数据头长度不足")
            return
        }

        let fileStatus = Int(data[offset]); offset += 1
        let fileSize = Int(readUInt32LE(data, offset: offset)); offset += 4
        let totalPackets = Int(readUInt32LE(data, offset: offset)); offset += 4
        let currentPacket = Int(readUInt32LE(data, offset: offset)); offset += 4
        let packetLength = Int(readUInt32LE(data, offset: offset)); offset += 4
        let timestamp = readUInt64LE(data, offset: offset); offset += 8

        currentFilePackets = totalPackets
        receivedPackets = currentPacket

        guard isDownloadingFiles, currentDownloadIndex < pendingDownloadFiles.count else { return }
        let file = pendingDownloadFiles[currentDownloadIndex]

        let payloadEnd = min(data.count, offset + packetLength)
        let payload = data.subdata(in: offset..<payloadEnd)
        if payload.count < packetLength {
            addLog("文件数据长度不足: 实际 \(payload.count)/\(packetLength)")
        }

        appendFilePayload(payload,
                          for: file,
                          currentPacket: currentPacket,
                          totalPackets: totalPackets,
                          packetLength: packetLength,
                          fileStatus: fileStatus,
                          timestamp: timestamp)

        let totalFiles = pendingDownloadFiles.count
        let completedFiles = Double(currentDownloadIndex)
        let perFileProgress = totalPackets > 0 ? Double(currentPacket) / Double(totalPackets) : 0
        DispatchQueue.main.async {
            self.downloadProgress = (completedFiles + perFileProgress) / Double(max(totalFiles, 1))
        }

        if currentPacket >= totalPackets {
            completeCurrentDownload(success: true)
        }
    }

    private func appendFilePayload(_ payload: Data,
                                   for file: FileInfo,
                                   currentPacket: Int,
                                   totalPackets: Int,
                                   packetLength: Int,
                                   fileStatus: Int,
                                   timestamp: UInt64) {
        let directory = ensureDownloadDirectory()
        let safeName = sanitizeFileName(file.fileName)
        // 对齐Android：文件名保留.bin，但保存为文本格式（hex字符串）
        let fileURL = directory.appendingPathComponent(safeName)

        if currentPacket == 1 {
            // 第一个数据包：创建新文件并写入文件头（对齐Android MainActivity.java line 2220-2227）
            try? FileManager.default.removeItem(at: fileURL)

            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            let currentTime = dateFormatter.string(from: Date())

            let header = """
            # ========== Hardware Batch Download File ==========
            # File name: \(file.fileName)
            # File index: \(currentPacket - 1)
            # Start timestamp: \(timestamp)
            # End timestamp: 0
            # Download time: \(currentTime)
            # Total packets: \(totalPackets)
            # ==================================================


            """

            try? header.write(to: fileURL, atomically: true, encoding: .utf8)
        }

        // 对齐Android：写入Packet信息和hex数据（MainActivity.java line 2230-2234）
        let hexString = payload.map { String(format: "%02X", $0) }.joined()
        let packetText = """
        # Packet \(currentPacket)/\(totalPackets):
        # Raw data: \(hexString)


        """

        // 追加到文件（文本模式）
        if let handle = FileHandle(forWritingAtPath: fileURL.path) {
            handle.seekToEndOfFile()
            if let data = packetText.data(using: .utf8) {
                handle.write(data)
            }
            handle.closeFile()
        }
    }

    private func completeCurrentDownload(success: Bool) {
        guard currentDownloadIndex < pendingDownloadFiles.count else {
            finalizeDownloadSession()
            return
        }

        let file = pendingDownloadFiles[currentDownloadIndex]
        // 不再需要closeDownloadFileHandle，每次写入都直接close了
        addLog(success ? "文件下载完成: \(file.fileName)" : "文件下载失败: \(file.fileName)")

        DispatchQueue.main.async {
            if let idx = self.files.firstIndex(where: { $0.fileName == file.fileName }) {
                self.files[idx].uploadStatus = success ? .uploaded : .failed
            }
        }

        currentDownloadIndex += 1
        currentFilePackets = 0
        receivedPackets = 0

        if currentDownloadIndex < pendingDownloadFiles.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.sendDownloadCommandForCurrentFile()
            }
        } else {
            finalizeDownloadSession()
        }
    }

    private func ensureDownloadDirectory() -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        // 对齐Android /Sample/RingLog/BatchDownloads/ (离线数据下载目录)
        let dir = documents.appendingPathComponent("Sample/RingLog/BatchDownloads")
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func sanitizeFileName(_ name: String) -> String {
        return name.replacingOccurrences(of: ":", with: "_")
    }

    private func closeDownloadFileHandle(named name: String) {
        if let handle = downloadFileHandles[name] {
            try? handle.close()
        }
        downloadFileHandles.removeValue(forKey: name)
    }

    private func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return data[offset..<(offset + 4)].enumerated().reduce(0) { result, item in
            result | (UInt32(item.element) << (item.offset * 8))
        }
    }

    private func readUInt64LE(_ data: Data, offset: Int) -> UInt64 {
        guard offset + 8 <= data.count else { return 0 }
        return data[offset..<(offset + 8)].enumerated().reduce(0) { result, item in
            result | (UInt64(item.element) << (item.offset * 8))
        }
    }

    /// 处理原始数据帧（完全对齐Android NotificationHandler）
    private func processRawDataFrame(_ frame: RawBLEDataParser.RealtimeWaveformFrame) {
        // 注释掉线程检查和内存检查日志，避免影响蓝牙连接debug日志的观察
        /*
        // 🔧 DEBUG：检查线程（应该在后台线程）
        if Thread.current.isMainThread {
            print("⚠️⚠️⚠️ [THREAD] processRawDataFrame running on MAIN thread! This may cause UI freeze!")
        }
        */

        // 累积传感器数据（对齐Android PlotView.addValue），而不是替换
        var newSensorData = sensorData

        /*
        // 🔧 DEBUG：检查数据累积量（防止内存爆炸）
        let currentSize = newSensorData.ppgGreen.count
        if currentSize > 4000 {
            print("⚠️ [MEMORY] 数据累积量较大: \(currentSize) points (接近限制5120)")
        }
        */

        // 追加新数据点（对齐Android addValue逻辑）
        newSensorData.ppgGreen.append(contentsOf: frame.sensorData.map { Double($0.green) })
        newSensorData.ppgRed.append(contentsOf: frame.sensorData.map { Double($0.red) })
        newSensorData.ppgIR.append(contentsOf: frame.sensorData.map { Double($0.ir) })
        newSensorData.accelX.append(contentsOf: frame.sensorData.map { Double($0.accX) })
        newSensorData.accelY.append(contentsOf: frame.sensorData.map { Double($0.accY) })
        newSensorData.accelZ.append(contentsOf: frame.sensorData.map { Double($0.accZ) })
        newSensorData.gyroX.append(contentsOf: frame.sensorData.map { Double($0.gyroX) })
        newSensorData.gyroY.append(contentsOf: frame.sensorData.map { Double($0.gyroY) })
        newSensorData.gyroZ.append(contentsOf: frame.sensorData.map { Double($0.gyroZ) })
        newSensorData.temp0.append(contentsOf: frame.sensorData.map { Double($0.temp0) })
        newSensorData.temp1.append(contentsOf: frame.sensorData.map { Double($0.temp1) })
        newSensorData.temp2.append(contentsOf: frame.sensorData.map { Double($0.temp2) })

        // 记录原始数据点到日志文件（对齐Android NotificationHandler line 1102-1106）
        // 云端需要这些数据来渲染波形图！
        // ✅ 修复：循环记录所有数据点，而不是只记录第一个

        // 保持数据写入文件的功能，只是不打印到控制台
        for dataPoint in frame.sensorData {
            let dataLog = String(format: "Realtime data point: Green=%d, Red=%d, IR=%d, AccX=%d, AccY=%d, AccZ=%d, GyroX=%d, GyroY=%d, GyroZ=%d, Temp0=%d, Temp1=%d, Temp2=%d",
                dataPoint.green, dataPoint.red, dataPoint.ir,
                dataPoint.accX, dataPoint.accY, dataPoint.accZ,
                dataPoint.gyroX, dataPoint.gyroY, dataPoint.gyroZ,
                dataPoint.temp0, dataPoint.temp1, dataPoint.temp2)
            recordDataLog(dataLog)  // 继续写入文件，供云端解析
        }

        // 限制数据点数量（对齐Android bufferSize=512，我们设为5120以容纳更多信息）
        let maxDataPoints = 5120
        if newSensorData.ppgGreen.count > maxDataPoints {
            newSensorData.ppgGreen.removeFirst(newSensorData.ppgGreen.count - maxDataPoints)
            newSensorData.ppgRed.removeFirst(newSensorData.ppgRed.count - maxDataPoints)
            newSensorData.ppgIR.removeFirst(newSensorData.ppgIR.count - maxDataPoints)
            newSensorData.accelX.removeFirst(newSensorData.accelX.count - maxDataPoints)
            newSensorData.accelY.removeFirst(newSensorData.accelY.count - maxDataPoints)
            newSensorData.accelZ.removeFirst(newSensorData.accelZ.count - maxDataPoints)
            newSensorData.gyroX.removeFirst(newSensorData.gyroX.count - maxDataPoints)
            newSensorData.gyroY.removeFirst(newSensorData.gyroY.count - maxDataPoints)
            newSensorData.gyroZ.removeFirst(newSensorData.gyroZ.count - maxDataPoints)
            newSensorData.temp0.removeFirst(newSensorData.temp0.count - maxDataPoints)
            newSensorData.temp1.removeFirst(newSensorData.temp1.count - maxDataPoints)
            newSensorData.temp2.removeFirst(newSensorData.temp2.count - maxDataPoints)
        }

        // 直接更新sensorData（已经在主线程）
        sensorData = newSensorData
    }
}

// MARK: - NotificationHandler Bridges
extension MainTabViewModel: NotificationHandler.LogRecorder {
    func recordLog(message: String) {
        addLog(message)
    }
}

extension MainTabViewModel: NotificationHandler.ExerciseStatusCallback {
    func onExerciseProgress(currentSegment: Int, totalSegments: Int, progressPercent: Int) {
        // 更新运动进度状态（对齐Android MainActivity line 1395-1399）
        DispatchQueue.main.async {
            self.currentExerciseSegment = currentSegment
            self.totalExerciseSegments = totalSegments
            self.exerciseProgressPercent = progressPercent
            self.updateExerciseStatus(segment: currentSegment, total: totalSegments)
        }
        addLog("运动进度: 第 \(currentSegment)/\(totalSegments) 段, \(progressPercent)%")
    }

    func onSegmentCompleted(segmentNumber: Int, totalSegments: Int) {
        addLog("分段完成: \(segmentNumber)/\(totalSegments)")
    }

    func onExerciseCompleted() {
        // 显示完成提示（对齐Android Toast）
        DispatchQueue.main.async {
            self.exerciseStatus = "Exercise completed"
            self.showExerciseCompleteAlert = true
            self.currentExerciseSegment = 0
            self.totalExerciseSegments = 0
            self.exerciseProgressPercent = 0
        }
        addLog("运动测试已完成")
    }
}

extension MainTabViewModel: NotificationHandler.FileResponseCallback {
    func onFileListReceived(data: Data) {
        handleFileListResponse(data)
    }

    func onFileInfoReceived(data: Data) {
        addLog("收到文件信息推送 (\(data.count) 字节)")
        // 处理文件数据包（设备使用subcmd=0x11发送文件数据）
        handleFileDataPacket(data)
    }

    func onFileDownloadEndReceived(data: Data) {
        completeCurrentDownload(success: true)
    }

    func onDownloadStatusReceived(data: Data) {
        addLog("下载状态更新: \(data.map { String(format: "%02X", $0) }.joined())")
    }

    func onFileDataReceived(data: Data) {
        handleFileDataPacket(data)
    }
}

// MARK: - History Management Methods（对齐Android MainActivity line 1577-1627）
extension MainTabViewModel {

    /// 检查是否正在测量（用于数据累积）
    func isMeasuring() -> Bool {
        return notificationHandler.isMeasuringActive()
    }

    /// 保存测量历史到文件（对齐Android line 1577-1606）
    private func saveMeasurementToHistory() {
        // 检查是否有数据需要保存
        if measurementHrValues.isEmpty && measurementBpSysValues.isEmpty &&
           measurementBpDiaValues.isEmpty && measurementSpo2Values.isEmpty &&
           measurementRrValues.isEmpty {
            addLog("[History] No data to save - measurement too short or no valid readings")
            return
        }

        // 计算平均值（对齐Android line 1586-1591）
        let avgHr = calculateAverage(measurementHrValues)
        let avgBpSys = calculateAverage(measurementBpSysValues)
        let avgBpDia = calculateAverage(measurementBpDiaValues)
        let avgSpo2 = calculateAverage(measurementSpo2Values)
        let avgRr = calculateAverage(measurementRrValues)

        // 创建记录（对齐Android line 1593-1595）
        let record = VitalSignsRecord(
            timestamp: VitalSignsHistoryManager.getCurrentTimestamp(),
            hr: avgHr,
            bp_sys: avgBpSys,
            bp_dia: avgBpDia,
            spo2: avgSpo2,
            rr: avgRr
        )

        // 保存到历史（对齐Android line 1598）
        historyManager.saveRecord(record)

        // 记录日志（对齐Android line 1601-1604）
        addLog(String(format: "[History] Saved: HR=%d, BP=%d/%d, SpO2=%d%%, RR=%d (samples: %d,%d,%d,%d,%d)",
                     avgHr, avgBpSys, avgBpDia, avgSpo2, avgRr,
                     measurementHrValues.count, measurementBpSysValues.count,
                     measurementBpDiaValues.count, measurementSpo2Values.count, measurementRrValues.count))
    }

    /// 计算平均值（对齐Android line 1609-1627）
    private func calculateAverage(_ values: [Int]) -> Int {
        guard !values.isEmpty else { return 0 }

        // 过滤掉0值（无效数据）
        let validValues = values.filter { $0 > 0 }
        guard !validValues.isEmpty else { return 0 }

        let sum = validValues.reduce(0, +)
        return sum / validValues.count
    }

    /// 打开历史查看界面
    func openHistoryView() {
        addLog("查看历史数据...")
        // 在 View 中通过 NavigationLink 触发导航
    }
}

// MARK: - Model Selection Methods（对齐Android MainActivity line 1629-1635, 2725-2754）
extension MainTabViewModel {

    /// 获取当前模型配置
    func getCurrentModelConfig() -> ModelSelectionConfig? {
        return modelInference?.getCurrentConfig()
    }

    /// 应用新的模型配置（对齐Android line 2730-2754）
    func applyModelConfig(_ config: ModelSelectionConfig) {
        guard let inference = modelInference else {
            addLog("模型推理管理器未初始化")
            return
        }

        // 设置配置
        inference.setModelSelectionConfig(config)

        // 重新加载模型
        inference.reloadModels()

        // 显示配置信息（对齐Android line 2742-2753）
        addLog("Model configuration updated:")
        addLog("  HR: \(config.getArchitecture(for: "hr").displayName)")
        addLog("  BP_SYS: \(config.getArchitecture(for: "BP_sys").displayName)")
        addLog("  BP_DIA: \(config.getArchitecture(for: "BP_dia").displayName)")
        addLog("  SpO2: \(config.getArchitecture(for: "spo2").displayName)")
        addLog("  RR: \(config.getArchitecture(for: "resp_rr").displayName)")
    }
}

// MARK: - Measurement Progress Timer Methods（对齐Android MainActivity line 1642-1665）
extension MainTabViewModel {

    /// 启动测量进度计时器
    private func startMeasurementProgressTimer() {
        // 先停止现有计时器
        stopMeasurementProgressTimer()

        // 创建新的计时器，每1秒触发一次（对齐Android scheduleAtFixedRate(1000, 1000)）
        measurementProgressTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }

            self.measurementElapsed += 1

            // 更新UI显示（对齐Android updateMeasurementStatus）
            self.updateMeasurementStatus(elapsed: self.measurementElapsed, total: self.totalMeasurementTime)

            // 检查是否到达预设时间
            if self.measurementElapsed >= self.totalMeasurementTime {
                // ✅ 修复：测量时间到达后自动停止测量
                // 停止进度计时器（避免继续触发）
                self.stopMeasurementProgressTimer()

                // 设置状态为已完成
                self.measurementStatus = "Measurement completed"
                self.addLog("测量时间已到达: \(self.totalMeasurementTime)秒，自动停止测量")

                // 调用停止测量（发送停止命令、保存数据等）
                self.stopMeasurement()

                // 显示完成提示（只显示一次，因为已经停止了计时器）
                self.showMeasurementCompleteAlert = true
            }
        }
    }

    /// 停止测量进度计时器
    private func stopMeasurementProgressTimer() {
        measurementProgressTimer?.invalidate()
        measurementProgressTimer = nil
    }

    /// 更新测量状态文本（对齐Android updateMeasurementStatus）
    private func updateMeasurementStatus(elapsed: Int, total: Int) {
        // 对齐Android显示格式: "Measuring... (5/30s)"
        measurementStatus = "Measuring... (\(elapsed)/\(total)s)"
    }
}

// MARK: - Exercise Progress Methods（对齐Android MainActivity line 1395-1399）
extension MainTabViewModel {

    /// 更新运动状态文本（对齐Android updateExerciseStatus）
    private func updateExerciseStatus(segment: Int, total: Int) {
        if segment == 0 {
            // 刚开始，还没有分段完成
            exerciseStatus = "Exercise starting..."
        } else if segment < total {
            // 正在进行中，对齐Android显示格式
            exerciseStatus = "Exercise: Segment \(segment)/\(total) (\(exerciseProgressPercent)%)"
        } else {
            // 全部完成
            exerciseStatus = "Exercise completed"
        }
    }
}
